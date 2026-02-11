#!/bin/bash
# =============================================================================
# Standalone SalesIQ Conversation Creation Test
# Account: iahub (.com region)
# URL: https://salesiq.zoho.com/iahub/
# =============================================================================

set -e

# --- iahub Account Credentials ---
CLIENT_ID="1000.FTDUE683ZLIBB5KCC7J5QUHNUJPXPL"
CLIENT_SECRET="34a58354fba7e02708d31cedbbd147771c65fa549f"
REFRESH_TOKEN="1000.4f072dffefbb1add7ffb88345b5319a8.c2c75c0db7895eb5910031f41399a98f"

# --- iahub Account Details ---
SCREEN_NAME="iahub"
APP_ID="1068208000000002238"
DEPT_ID="1068208000000002022"        # iAhub department
DEPT_ID_CS="1068208000000015001"     # Customer Support department
ORG_ID="1068208"

# --- Zoho .com endpoints ---
ACCOUNTS_URL="https://accounts.zoho.com"
SALESIQ_URL="https://salesiq.zoho.com"

# Colors
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

echo -e "${CYAN}========================================${NC}"
echo -e "${CYAN} SalesIQ iahub - Conversation Test${NC}"
echo -e "${CYAN}========================================${NC}"
echo ""

# =============================================================================
# Step 1: Get fresh tokens
# =============================================================================
echo -e "${YELLOW}[1] Getting fresh access token via refresh_token...${NC}"
REFRESH_RESULT=$(curl -s -X POST "$ACCOUNTS_URL/oauth/v2/token" \
  -d "grant_type=refresh_token" \
  -d "client_id=$CLIENT_ID" \
  -d "client_secret=$CLIENT_SECRET" \
  -d "refresh_token=$REFRESH_TOKEN")

USER_TOKEN=$(echo "$REFRESH_RESULT" | python3 -c "import sys,json; print(json.load(sys.stdin).get('access_token',''))" 2>/dev/null)
SCOPES=$(echo "$REFRESH_RESULT" | python3 -c "import sys,json; print(json.load(sys.stdin).get('scope',''))" 2>/dev/null)

if [ -z "$USER_TOKEN" ]; then
  echo -e "${RED}FAILED to get token: $REFRESH_RESULT${NC}"
  exit 1
fi
echo -e "${GREEN}OK - Token: ${USER_TOKEN:0:20}...${NC}"
echo -e "   Scopes: $SCOPES"
echo ""

# =============================================================================
# Step 2: Get client_credentials token
# =============================================================================
echo -e "${YELLOW}[2] Getting client_credentials token...${NC}"
CC_RESULT=$(curl -s -X POST "$ACCOUNTS_URL/oauth/v2/token" \
  -d "grant_type=client_credentials" \
  -d "client_id=$CLIENT_ID" \
  -d "client_secret=$CLIENT_SECRET" \
  -d "scope=SalesIQ.Conversations.CREATE,SalesIQ.visitors.ALL,SalesIQ.conversations.ALL,SalesIQ.operators.READ")

CC_TOKEN=$(echo "$CC_RESULT" | python3 -c "import sys,json; print(json.load(sys.stdin).get('access_token',''))" 2>/dev/null)
echo -e "${GREEN}OK - Token: ${CC_TOKEN:0:20}...${NC}"
echo ""

# =============================================================================
# Step 3: Get client_credentials token WITH soid
# =============================================================================
echo -e "${YELLOW}[3] Getting client_credentials token with soid=SalesIQ.$ORG_ID...${NC}"
SOID_RESULT=$(curl -s -X POST "$ACCOUNTS_URL/oauth/v2/token" \
  -d "grant_type=client_credentials" \
  -d "client_id=$CLIENT_ID" \
  -d "client_secret=$CLIENT_SECRET" \
  -d "scope=SalesIQ.Conversations.CREATE,SalesIQ.visitors.ALL,SalesIQ.conversations.ALL" \
  -d "soid=SalesIQ.$ORG_ID")

SOID_TOKEN=$(echo "$SOID_RESULT" | python3 -c "import sys,json; print(json.load(sys.stdin).get('access_token',''))" 2>/dev/null)
echo -e "${GREEN}OK - Token: ${SOID_TOKEN:0:20}...${NC}"
echo ""

# =============================================================================
# Step 4: Verify tokens work (operators endpoint)
# =============================================================================
echo -e "${YELLOW}[4] Verifying tokens work (operators API)...${NC}"
for label_token in "user_token:$USER_TOKEN" "cc_token:$CC_TOKEN" "soid_token:$SOID_TOKEN"; do
  label="${label_token%%:*}"
  token="${label_token#*:}"
  result=$(curl -s "$SALESIQ_URL/api/v2/$SCREEN_NAME/operators" \
    -H "Authorization: Zoho-oauthtoken $token")
  count=$(echo "$result" | python3 -c "import sys,json; d=json.load(sys.stdin); print(len(d.get('data',[])))" 2>/dev/null || echo "ERROR")
  echo -e "   $label: ${GREEN}$count operators found${NC}"
done
echo ""

# =============================================================================
# Step 5: Test ALL conversation creation approaches
# =============================================================================
echo -e "${CYAN}========================================${NC}"
echo -e "${CYAN} Testing Conversation Creation${NC}"
echo -e "${CYAN}========================================${NC}"
echo ""

VISITOR_JSON='{
  "app_id": "'$APP_ID'",
  "department_id": "'$DEPT_ID'",
  "question": "Test conversation from API",
  "visitor": {
    "user_id": "wa-test-user-001",
    "name": "Test WhatsApp User",
    "email": "test@example.com"
  }
}'

# --- Test each token x endpoint x auth-header combination ---
ENDPOINTS=(
  "POST|/api/visitor/v1/$SCREEN_NAME/conversations|Visitor API v1"
  "POST|/api/visitor/v2/$SCREEN_NAME/conversations|Visitor API v2 (guess)"
  "POST|/visitor/v2/$SCREEN_NAME/conversations|Visitor v2 no-api prefix"
)

AUTH_HEADERS=(
  "Zoho-oauthtoken|Zoho-oauthtoken"
  "Oauth|Oauth"
  "Bearer|Bearer"
)

TOKENS=(
  "user_token|$USER_TOKEN"
  "cc_token|$CC_TOKEN"
  "soid_token|$SOID_TOKEN"
)

test_num=1
for endpoint_info in "${ENDPOINTS[@]}"; do
  method="${endpoint_info%%|*}"
  rest="${endpoint_info#*|}"
  path="${rest%%|*}"
  desc="${rest#*|}"

  echo -e "${YELLOW}--- $desc ($path) ---${NC}"

  for token_info in "${TOKENS[@]}"; do
    token_label="${token_info%%|*}"
    token_val="${token_info#*|}"

    for auth_info in "${AUTH_HEADERS[@]}"; do
      auth_label="${auth_info%%|*}"
      auth_prefix="${auth_info#*|}"

      result=$(curl -s -X POST "$SALESIQ_URL$path" \
        -H "Authorization: $auth_prefix $token_val" \
        -H "Content-Type: application/json" \
        -d "$VISITOR_JSON" 2>/dev/null)

      # Check for success or specific error
      error_code=$(echo "$result" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('error',{}).get('code','none'))" 2>/dev/null || echo "parse_error")
      error_msg=$(echo "$result" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('error',{}).get('message',''))" 2>/dev/null || echo "")

      if [ "$error_code" = "none" ]; then
        echo -e "  ${GREEN}[$test_num] SUCCESS! token=$token_label auth=$auth_label${NC}"
        echo -e "  ${GREEN}Response: ${result:0:200}${NC}"
      elif [ "$error_code" = "parse_error" ]; then
        echo -e "  ${RED}[$test_num] HTML/non-JSON response | token=$token_label auth=$auth_label${NC}"
      else
        echo -e "  ${RED}[$test_num] Error $error_code: $error_msg | token=$token_label auth=$auth_label${NC}"
      fi

      test_num=$((test_num + 1))
    done
  done
  echo ""
done

# =============================================================================
# Step 6: Try Leave Message endpoint
# =============================================================================
echo -e "${YELLOW}--- Leave Message Endpoints ---${NC}"

LEAVE_MSG_JSON='{
  "app_id": "'$APP_ID'",
  "department_id": "'$DEPT_ID'",
  "message": "Test leave message from API",
  "visitor": {
    "user_id": "wa-test-user-002",
    "name": "Test User Leave Msg"
  }
}'

LEAVE_PATHS=(
  "/api/visitor/v1/$SCREEN_NAME/conversations/leavemessage"
  "/visitor/v2/$SCREEN_NAME/conversations/leavemessage"
  "/api/visitor/v2/$SCREEN_NAME/conversations/leavemessage"
)

for lpath in "${LEAVE_PATHS[@]}"; do
  result=$(curl -s -X POST "$SALESIQ_URL$lpath" \
    -H "Authorization: Zoho-oauthtoken $SOID_TOKEN" \
    -H "Content-Type: application/json" \
    -d "$LEAVE_MSG_JSON" 2>/dev/null)

  error_code=$(echo "$result" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('error',{}).get('code','none'))" 2>/dev/null || echo "non-json")
  error_msg=$(echo "$result" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('error',{}).get('message',''))" 2>/dev/null || echo "")

  if [ "$error_code" = "none" ]; then
    echo -e "  ${GREEN}SUCCESS! $lpath${NC}"
    echo -e "  ${GREEN}Response: ${result:0:200}${NC}"
  else
    echo -e "  ${RED}$lpath -> Error $error_code: $error_msg${NC}"
  fi
done
echo ""

# =============================================================================
# Step 7: Try v2 REST API create message in a new context
# =============================================================================
echo -e "${YELLOW}--- v2 REST API Approaches ---${NC}"

# Try POST /api/v2/conversations with different payloads
V2_PAYLOADS=(
  '{"question":"Test from API","department_id":"'$DEPT_ID'","visitor":{"name":"Test","email":"test@test.com"}}|basic question'
  '{"message":"Test from API","department_id":"'$DEPT_ID'"}|message field'
)

for payload_info in "${V2_PAYLOADS[@]}"; do
  payload="${payload_info%%|*}"
  pdesc="${payload_info#*|}"

  result=$(curl -s -X POST "$SALESIQ_URL/api/v2/$SCREEN_NAME/conversations" \
    -H "Authorization: Zoho-oauthtoken $USER_TOKEN" \
    -H "Content-Type: application/json" \
    -d "$payload" 2>/dev/null)

  error_code=$(echo "$result" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('error',{}).get('code','none'))" 2>/dev/null || echo "non-json")
  error_msg=$(echo "$result" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('error',{}).get('message',''))" 2>/dev/null || echo "")

  if [ "$error_code" = "none" ]; then
    echo -e "  ${GREEN}SUCCESS ($pdesc)! Response: ${result:0:200}${NC}"
  else
    echo -e "  ${RED}$pdesc -> Error $error_code: $error_msg${NC}"
  fi
done
echo ""

# =============================================================================
# Step 8: Check existing conversations (to see if anything was created)
# =============================================================================
echo -e "${YELLOW}[8] Listing recent conversations...${NC}"
CONVOS=$(curl -s "$SALESIQ_URL/api/v2/$SCREEN_NAME/conversations?limit=5" \
  -H "Authorization: Zoho-oauthtoken $USER_TOKEN")
echo "$CONVOS" | python3 -m json.tool 2>/dev/null || echo "$CONVOS"

echo ""
echo -e "${CYAN}========================================${NC}"
echo -e "${CYAN} Test Complete${NC}"
echo -e "${CYAN}========================================${NC}"
echo ""
echo "If all conversation creation failed with 'Invalid OAuthScope' (1009),"
echo "you need an Org OAuth token. To get one:"
echo ""
echo "1. Go to https://api-console.zoho.com"
echo "2. Create a 'Server-based Application'"
echo "3. Set Homepage URL: https://wa.iahub.ai"
echo "4. Set Redirect URI: https://wa.iahub.ai/oauth-callback"
echo "5. Copy the Client ID, then visit:"
echo "   https://accounts.zoho.com/oauth/v2/org/auth?scope=SalesIQ.Conversations.CREATE,SalesIQ.visitors.ALL&client_id=YOUR_CLIENT_ID&response_type=code&redirect_uri=https://wa.iahub.ai/oauth-callback&access_type=offline&prompt=consent"
echo "6. Authorize and copy the code from the callback page"
