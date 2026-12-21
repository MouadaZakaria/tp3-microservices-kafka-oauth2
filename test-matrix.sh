#!/usr/bin/env bash
set -euo pipefail

AUTH_URL="http://localhost:9000"
FILIERE_URL="http://localhost:8081"
ETUDIANT_URL="http://localhost:8082"

PASS=0
FAIL=0
BODY_FILE=$(mktemp)
trap 'rm -f "$BODY_FILE"' EXIT

pass() {
  PASS=$((PASS + 1))
  printf "[PASS] %s\n" "$1"
}

fail() {
  FAIL=$((FAIL + 1))
  printf "[FAIL] %s\n" "$1"
}

check_status() {
  local id="$1"
  local expected="$2"
  local actual="$3"
  local detail="${4:-}"
  if [ "$actual" = "$expected" ]; then
    pass "$id — HTTP $actual${detail:+ ($detail)}"
    return 0
  else
    fail "$id — expected HTTP $expected, got HTTP $actual${detail:+ ($detail)} | body: $(cat "$BODY_FILE")"
    return 1
  fi
}

req() {
  curl -s -o "$BODY_FILE" -w "%{http_code}" "$@"
}

echo "=== TP3 Verification Matrix (T01–T16 + JWKS + Refresh Guard) ==="

# 1. JWKS endpoint (public key fields only)
CODE=$(req "$AUTH_URL/.well-known/jwks.json")
if [ "$CODE" = "200" ]; then
  HAS_PUB=$(jq -r '.keys[0] | select(.kty=="RSA" and .kid=="faculte-key-1" and (.n|length)>0 and (.e|length)>0) | "ok"' "$BODY_FILE")
  HAS_PRIV=$(jq -r '.keys[0] | has("d") or has("p") or has("q") or has("dp") or has("dq") or has("qi")' "$BODY_FILE")
  if [ "$HAS_PUB" = "ok" ] && [ "$HAS_PRIV" = "false" ]; then
    pass "JWKS — HTTP 200 (kty=RSA, kid=faculte-key-1, public fields only)"
  else
    fail "JWKS — invalid key payload: $(cat "$BODY_FILE")"
  fi
else
  fail "JWKS — expected HTTP 200, got HTTP $CODE"
fi

# 2. T01: POST /api/auth/login admin valid
CODE=$(req -X POST "$AUTH_URL/api/auth/login" \
  -H "Content-Type: application/json" \
  -d '{"username":"admin","password":"admin123"}')
ADMIN_ACCESS=$(jq -r '.accessToken // empty' "$BODY_FILE")
ADMIN_REFRESH=$(jq -r '.refreshToken // empty' "$BODY_FILE")
TOKEN_TYPE=$(jq -r '.tokenType // empty' "$BODY_FILE")
EXPIRES_IN=$(jq -r '.expiresIn // empty' "$BODY_FILE")
if [ "$CODE" = "200" ] && [ "$TOKEN_TYPE" = "Bearer" ] && [ "$EXPIRES_IN" = "900" ] \
   && [ -n "$ADMIN_ACCESS" ] && [ -n "$ADMIN_REFRESH" ] && [ "$ADMIN_ACCESS" != "$ADMIN_REFRESH" ]; then
  pass "T01 — HTTP 200 (POST /api/auth/login admin -> access + refresh, Bearer, expiresIn=900)"
else
  fail "T01 — HTTP $CODE | body: $(cat "$BODY_FILE")"
fi

# Obtain USER access token for authorization tests
CODE=$(req -X POST "$AUTH_URL/api/auth/login" \
  -H "Content-Type: application/json" \
  -d '{"username":"user","password":"user123"}')
USER_ACCESS=$(jq -r '.accessToken // empty' "$BODY_FILE")
if [ "$CODE" != "200" ] || [ -z "$USER_ACCESS" ]; then
  fail "SETUP-USER-LOGIN — expected HTTP 200, got HTTP $CODE | body: $(cat "$BODY_FILE")"
  exit 1
fi

# 3. T02: POST /api/auth/login bad password
CODE=$(req -X POST "$AUTH_URL/api/auth/login" \
  -H "Content-Type: application/json" \
  -d '{"username":"admin","password":"wrong-password"}')
check_status "T02" "401" "$CODE" "POST /api/auth/login bad password"

# 4. Refresh endpoint rejects access token with 401
CODE=$(req -X POST "$AUTH_URL/api/auth/refresh" \
  -H "Content-Type: application/json" \
  -d "{\"refreshToken\":\"$ADMIN_ACCESS\"}")
check_status "REFRESH-ACCESS" "401" "$CODE" "POST /api/auth/refresh with accessToken rejected"

# 5. T07: POST /api/filieres ADMIN -> 201 + CREATED event
CODE=$(req -X POST "$FILIERE_URL/api/filieres" \
  -H "Authorization: Bearer $ADMIN_ACCESS" \
  -H "Content-Type: application/json" \
  -d '{"code":"DCC","libelle":"DevOps et Cloud Computing"}')
FILIERE_ID=$(jq -r '.id // empty' "$BODY_FILE")
if [ "$CODE" = "201" ] && [ -n "$FILIERE_ID" ]; then
  pass "T07 — HTTP 201 (POST /api/filieres ADMIN -> id=$FILIERE_ID, CREATED event)"
else
  fail "T07 — expected HTTP 201, got HTTP $CODE | body: $(cat "$BODY_FILE")"
  exit 1
fi

# 6. T08: POST /api/filieres duplicate code -> 409
CODE=$(req -X POST "$FILIERE_URL/api/filieres" \
  -H "Authorization: Bearer $ADMIN_ACCESS" \
  -H "Content-Type: application/json" \
  -d '{"code":"DCC","libelle":"Duplique"}')
check_status "T08" "409" "$CODE" "POST /api/filieres duplicate code"

# 7. T03: GET /api/filieres/{id} without Authorization -> 401
CODE=$(req "$FILIERE_URL/api/filieres/$FILIERE_ID")
check_status "T03" "401" "$CODE" "GET /api/filieres/$FILIERE_ID without Authorization"

# 8. T04: GET /api/filieres/{id} USER -> 200
CODE=$(req -H "Authorization: Bearer $USER_ACCESS" "$FILIERE_URL/api/filieres/$FILIERE_ID")
F_CODE=$(jq -r '.code // empty' "$BODY_FILE")
if [ "$CODE" = "200" ] && [ "$F_CODE" = "DCC" ]; then
  pass "T04 — HTTP 200 (GET /api/filieres/$FILIERE_ID USER -> code=DCC)"
else
  fail "T04 — expected HTTP 200 (code=DCC), got HTTP $CODE | body: $(cat "$BODY_FILE")"
fi

# 9. T05: GET /api/filieres list USER -> 403
CODE=$(req -H "Authorization: Bearer $USER_ACCESS" "$FILIERE_URL/api/filieres")
check_status "T05" "403" "$CODE" "GET /api/filieres list USER"

# 10. T06: POST /api/filieres USER -> 403
CODE=$(req -X POST "$FILIERE_URL/api/filieres" \
  -H "Authorization: Bearer $USER_ACCESS" \
  -H "Content-Type: application/json" \
  -d '{"code":"TMP","libelle":"Forbidden"}')
check_status "T06" "403" "$CODE" "POST /api/filieres USER"

# 11. Wait for async Kafka CREATED projection and create student (ADMIN)
ETUDIANT_ID=""
CODE=""
for i in $(seq 1 15); do
  CODE=$(req -X POST "$ETUDIANT_URL/api/etudiants" \
    -H "Authorization: Bearer $ADMIN_ACCESS" \
    -H "Content-Type: application/json" \
    -d "{\"nom\":\"EL AMRANI\",\"prenom\":\"Ali\",\"cne\":\"P123456789\",\"filiereId\":$FILIERE_ID}")
  if [ "$CODE" = "201" ]; then
    ETUDIANT_ID=$(jq -r '.id // empty' "$BODY_FILE")
    break
  fi
  sleep 1
done
if [ "$CODE" = "201" ] && [ -n "$ETUDIANT_ID" ]; then
  pass "SYNC-CREATE — HTTP 201 (Kafka CREATED synced, POST /api/etudiants -> id=$ETUDIANT_ID)"
else
  fail "SYNC-CREATE — expected HTTP 201 within 15s, got HTTP $CODE | body: $(cat "$BODY_FILE")"
  exit 1
fi

# 12. T09: GET /api/etudiants/{id} USER -> 200 + nested filiere object
CODE=$(req -H "Authorization: Bearer $USER_ACCESS" "$ETUDIANT_URL/api/etudiants/$ETUDIANT_ID")
MATCH=$(jq -r --argjson fid "$FILIERE_ID" \
  'select(.filiere.id==$fid and .filiere.code=="DCC" and .filiere.libelle=="DevOps et Cloud Computing" and .filiere.active==true) | "ok"' \
  "$BODY_FILE")
if [ "$CODE" = "200" ] && [ "$MATCH" = "ok" ]; then
  pass "T09 — HTTP 200 (GET /api/etudiants/$ETUDIANT_ID USER -> enriched filiere DCC, active=true)"
else
  fail "T09 — expected HTTP 200 with enriched filiere, got HTTP $CODE | body: $(cat "$BODY_FILE")"
fi

# 13. T10: PUT /api/filieres/{id} ADMIN -> 200 + wait for Kafka UPDATED propagation
CODE=$(req -X PUT "$FILIERE_URL/api/filieres/$FILIERE_ID" \
  -H "Authorization: Bearer $ADMIN_ACCESS" \
  -H "Content-Type: application/json" \
  -d '{"code":"DCC","libelle":"Cloud & DevOps"}')
check_status "T10" "200" "$CODE" "PUT /api/filieres/$FILIERE_ID ADMIN (UPDATED event)"

UPDATED_OK=""
for i in $(seq 1 15); do
  CODE=$(req -H "Authorization: Bearer $USER_ACCESS" "$ETUDIANT_URL/api/etudiants/$ETUDIANT_ID")
  LIB=$(jq -r '.filiere.libelle // empty' "$BODY_FILE")
  if [ "$CODE" = "200" ] && [ "$LIB" = "Cloud & DevOps" ]; then
    UPDATED_OK="ok"
    break
  fi
  sleep 1
done
if [ "$UPDATED_OK" = "ok" ]; then
  pass "T10-PROP — HTTP 200 (GET /api/etudiants/$ETUDIANT_ID -> filiere.libelle='Cloud & DevOps')"
else
  fail "T10-PROP — updated libelle did not propagate within 15s | last HTTP $CODE | body: $(cat "$BODY_FILE")"
fi

# 14. T11: DELETE /api/filieres/{id} ADMIN -> 204 + wait for Kafka DELETED (active=false)
CODE=$(req -X DELETE "$FILIERE_URL/api/filieres/$FILIERE_ID" \
  -H "Authorization: Bearer $ADMIN_ACCESS")
check_status "T11" "204" "$CODE" "DELETE /api/filieres/$FILIERE_ID ADMIN (DELETED event)"

DELETED_OK=""
for i in $(seq 1 15); do
  CODE=$(req -H "Authorization: Bearer $USER_ACCESS" "$ETUDIANT_URL/api/etudiants/$ETUDIANT_ID")
  ACTIVE=$(jq -r '.filiere.active' "$BODY_FILE")
  if [ "$CODE" = "200" ] && [ "$ACTIVE" = "false" ]; then
    DELETED_OK="ok"
    break
  fi
  sleep 1
done
if [ "$DELETED_OK" = "ok" ]; then
  pass "T11-PROP — HTTP 200 (existing student preserved, filiere.active=false)"
else
  fail "T11-PROP — filiere.active=false did not propagate within 15s | last HTTP $CODE | body: $(cat "$BODY_FILE")"
fi

# 15. T12: POST /api/etudiants with deleted/inactive filiere -> 409
CODE=$(req -X POST "$ETUDIANT_URL/api/etudiants" \
  -H "Authorization: Bearer $ADMIN_ACCESS" \
  -H "Content-Type: application/json" \
  -d "{\"nom\":\"BENALI\",\"prenom\":\"Sara\",\"cne\":\"P999999999\",\"filiereId\":$FILIERE_ID}")
check_status "T12" "409" "$CODE" "POST /api/etudiants inactive filiere"

# 16. T13: GET /api/etudiants/999999 -> 404
CODE=$(req -H "Authorization: Bearer $USER_ACCESS" "$ETUDIANT_URL/api/etudiants/999999")
check_status "T13" "404" "$CODE" "GET /api/etudiants/999999 missing student"

# 17. T14: Business API with refresh token -> 401
CODE=$(req -H "Authorization: Bearer $ADMIN_REFRESH" "$FILIERE_URL/api/filieres")
check_status "T14" "401" "$CODE" "GET /api/filieres with refresh token rejected"

# 18. T15: POST /api/auth/refresh valid -> 200 + new token pair works on API
CODE=$(req -X POST "$AUTH_URL/api/auth/refresh" \
  -H "Content-Type: application/json" \
  -d "{\"refreshToken\":\"$ADMIN_REFRESH\"}")
NEW_ACCESS=$(jq -r '.accessToken // empty' "$BODY_FILE")
NEW_REFRESH=$(jq -r '.refreshToken // empty' "$BODY_FILE")
if [ "$CODE" = "200" ] && [ -n "$NEW_ACCESS" ] && [ -n "$NEW_REFRESH" ]; then
  CODE2=$(req -H "Authorization: Bearer $NEW_ACCESS" "$FILIERE_URL/api/filieres")
  if [ "$CODE2" = "200" ]; then
    pass "T15 — HTTP 200 (refresh returns new pair; new accessToken accepted on GET /api/filieres)"
  else
    fail "T15 — refresh returned 200 but new accessToken got HTTP $CODE2 on GET /api/filieres"
  fi
else
  fail "T15 — expected HTTP 200 with new tokens, got HTTP $CODE | body: $(cat "$BODY_FILE")"
fi

# 19. T16: Business API with tampered access token -> 401
IFS='.' read -r JWT_HEADER JWT_PAYLOAD JWT_SIG <<< "$ADMIN_ACCESS"
SIG_LEN=${#JWT_SIG}
MID=$((SIG_LEN / 2))
ORIG_CHAR=${JWT_SIG:$MID:1}
if [ "$ORIG_CHAR" = "A" ]; then
  NEW_CHAR="B"
else
  NEW_CHAR="A"
fi
TAMPERED_SIG="${JWT_SIG:0:$MID}${NEW_CHAR}${JWT_SIG:$((MID + 1))}"
TAMPERED_TOKEN="${JWT_HEADER}.${JWT_PAYLOAD}.${TAMPERED_SIG}"
CODE=$(req -H "Authorization: Bearer $TAMPERED_TOKEN" "$FILIERE_URL/api/filieres")
check_status "T16" "401" "$CODE" "GET /api/filieres with tampered access token"

echo "=== Summary: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]
