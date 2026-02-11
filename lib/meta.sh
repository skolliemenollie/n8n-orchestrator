#!/bin/bash
# =============================================================================
# Meta Cloud API Functions
# =============================================================================
# Functions for interacting with Meta's WhatsApp Business API
# =============================================================================

# Meta Graph API base URL
META_API_BASE="https://graph.facebook.com/v21.0"

# -----------------------------------------------------------------------------
# Helper: Make authenticated API request
# -----------------------------------------------------------------------------
meta_api_request() {
    local method="${1:-GET}"
    local endpoint="$2"
    local data="${3:-}"

    local url="${META_API_BASE}${endpoint}"

    if [[ "$method" == "GET" ]]; then
        curl -s -X GET "$url" \
            -H "Authorization: Bearer ${META_ACCESS_TOKEN}"
    elif [[ -n "$data" ]]; then
        curl -s -X "$method" "$url" \
            -H "Authorization: Bearer ${META_ACCESS_TOKEN}" \
            -H "Content-Type: application/json" \
            -d "$data"
    else
        curl -s -X "$method" "$url" \
            -H "Authorization: Bearer ${META_ACCESS_TOKEN}"
    fi
}

# -----------------------------------------------------------------------------
# meta_status - Check API connectivity and token validity
# -----------------------------------------------------------------------------
meta_status() {
    log_info "Checking Meta API status..."

    # Check token debug info
    local response
    response=$(curl -s "https://graph.facebook.com/debug_token?input_token=${META_ACCESS_TOKEN}&access_token=${META_ACCESS_TOKEN}")

    local is_valid
    is_valid=$(echo "$response" | jq -r '.data.is_valid // false')

    if [[ "$is_valid" == "true" ]]; then
        log_success "Token is valid"
        echo ""
        echo -e "${BLUE}${BOLD}=== Token Info ===${NC}"
        echo "$response" | jq -r '.data | "App ID: \(.app_id)\nType: \(.type)\nExpires: \(if .expires_at == 0 then "Never" else (.expires_at | todate) end)\nScopes: \(.scopes | join(", "))"'
    else
        log_error "Token is invalid or expired"
        echo "$response" | jq -r '.data.error.message // "Unknown error"'
        return 1
    fi

    echo ""

    # Check WABA info
    log_info "Checking WhatsApp Business Account..."
    local waba_response
    waba_response=$(meta_api_request "GET" "/${META_WABA_ID}?fields=id,name,currency,timezone_id,message_template_namespace")

    if echo "$waba_response" | jq -e '.error' > /dev/null 2>&1; then
        log_error "Failed to fetch WABA info"
        echo "$waba_response" | jq -r '.error.message'
    else
        echo -e "${BLUE}${BOLD}=== WhatsApp Business Account ===${NC}"
        echo "$waba_response" | jq -r '"ID: \(.id)\nName: \(.name // "N/A")\nCurrency: \(.currency // "N/A")\nTimezone: \(.timezone_id // "N/A")\nTemplate Namespace: \(.message_template_namespace // "N/A")"'
    fi
}

# -----------------------------------------------------------------------------
# meta_numbers - List WhatsApp phone numbers
# -----------------------------------------------------------------------------
meta_numbers() {
    log_info "Fetching WhatsApp phone numbers..."

    local response
    response=$(meta_api_request "GET" "/${META_WABA_ID}/phone_numbers?fields=id,display_phone_number,verified_name,quality_rating,status,name_status,code_verification_status")

    if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
        log_error "Failed to fetch phone numbers"
        echo "$response" | jq -r '.error.message'
        return 1
    fi

    echo ""
    echo -e "${BLUE}${BOLD}=== WhatsApp Phone Numbers ===${NC}"
    echo ""

    # Table header
    printf "%-20s %-20s %-15s %-12s %-15s\n" "PHONE NUMBER" "VERIFIED NAME" "QUALITY" "STATUS" "NAME STATUS"
    printf "%-20s %-20s %-15s %-12s %-15s\n" "------------" "-------------" "-------" "------" "-----------"

    echo "$response" | jq -r '.data[] | "\(.display_phone_number)\t\(.verified_name // "N/A")\t\(.quality_rating // "N/A")\t\(.status // "N/A")\t\(.name_status // "N/A")"' | \
    while IFS=$'\t' read -r phone name quality status name_status; do
        printf "%-20s %-20s %-15s %-12s %-15s\n" "$phone" "${name:0:18}" "$quality" "$status" "$name_status"
    done

    echo ""
    log_info "Total numbers: $(echo "$response" | jq '.data | length')"
}

# -----------------------------------------------------------------------------
# meta_subscriptions - Check webhook subscriptions
# -----------------------------------------------------------------------------
meta_subscriptions() {
    log_info "Fetching webhook subscriptions..."

    # App subscriptions endpoint requires app access token (app_id|app_secret)
    local app_token="${META_APP_ID}|${META_APP_SECRET}"

    local response
    response=$(curl -s "https://graph.facebook.com/v21.0/${META_APP_ID}/subscriptions" \
        -H "Authorization: Bearer ${app_token}")

    if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
        log_error "Failed to fetch subscriptions"
        echo "$response" | jq -r '.error.message'
        return 1
    fi

    echo ""
    echo -e "${BLUE}${BOLD}=== Webhook Subscriptions ===${NC}"
    echo ""

    local count
    count=$(echo "$response" | jq '.data | length')

    if [[ "$count" == "0" ]]; then
        log_warn "No webhook subscriptions found"
    else
        echo "$response" | jq -r '.data[] | "Object: \(.object)\nCallback URL: \(.callback_url // "N/A")\nFields: \(.fields | map(.name) | join(", "))\nActive: \(.active)\n---"'
    fi

    log_info "Total subscriptions: $count"
}

# -----------------------------------------------------------------------------
# meta_templates - List message templates
# -----------------------------------------------------------------------------
meta_templates() {
    local status_filter="${1:-}"

    log_info "Fetching message templates..."

    local url="/${META_WABA_ID}/message_templates?fields=id,name,status,category,language,components&limit=100"
    if [[ -n "$status_filter" ]]; then
        url="${url}&status=${status_filter}"
    fi

    local response
    response=$(meta_api_request "GET" "$url")

    if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
        log_error "Failed to fetch templates"
        echo "$response" | jq -r '.error.message'
        return 1
    fi

    echo ""
    echo -e "${BLUE}${BOLD}=== Message Templates ===${NC}"
    echo ""

    # Table header
    printf "%-35s %-12s %-15s %-10s\n" "NAME" "STATUS" "CATEGORY" "LANGUAGE"
    printf "%-35s %-12s %-15s %-10s\n" "----" "------" "--------" "--------"

    echo "$response" | jq -r '.data[] | "\(.name)\t\(.status)\t\(.category)\t\(.language)"' | \
    while IFS=$'\t' read -r name status category language; do
        printf "%-35s %-12s %-15s %-10s\n" "${name:0:33}" "$status" "$category" "$language"
    done

    echo ""
    log_info "Total templates: $(echo "$response" | jq '.data | length')"
}

# -----------------------------------------------------------------------------
# meta_template_get - Get details of a specific template
# -----------------------------------------------------------------------------
meta_template_get() {
    local template_name="$1"

    if [[ -z "$template_name" ]]; then
        log_error "Usage: ./orchestrator.sh meta template-get <template_name>"
        return 1
    fi

    log_info "Fetching template: $template_name"

    local response
    response=$(meta_api_request "GET" "/${META_WABA_ID}/message_templates?name=${template_name}&fields=id,name,status,category,language,components,quality_score")

    if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
        log_error "Failed to fetch template"
        echo "$response" | jq -r '.error.message'
        return 1
    fi

    local count
    count=$(echo "$response" | jq '.data | length')

    if [[ "$count" == "0" ]]; then
        log_error "Template not found: $template_name"
        return 1
    fi

    echo ""
    echo -e "${BLUE}${BOLD}=== Template: $template_name ===${NC}"
    echo ""

    # Save to temp file for Python parsing
    echo "$response" > /tmp/template_detail.json

    python3 << 'PYEOF'
import json

with open('/tmp/template_detail.json', 'r') as f:
    data = json.load(f)

for t in data.get('data', []):
    print(f"ID: {t.get('id')}")
    print(f"Status: {t.get('status')}")
    print(f"Category: {t.get('category')}")
    print(f"Language: {t.get('language')}")
    print(f"Quality Score: {t.get('quality_score', 'N/A')}")
    print()
    print("COMPONENTS:")
    print("-" * 40)
    for c in t.get('components', []):
        ctype = c.get('type', 'UNKNOWN')
        if ctype == 'HEADER':
            fmt = c.get('format', 'N/A')
            print(f"  [{ctype}] Format: {fmt}")
            if fmt == 'TEXT':
                print(f"    Text: {c.get('text', '')}")
        elif ctype == 'BODY':
            print(f"  [{ctype}]")
            text = c.get('text', '')
            for line in text.split('\n'):
                print(f"    {line}")
            example = c.get('example', {}).get('body_text', [[]])
            if example and example[0]:
                print(f"  Example Variables:")
                for i, var in enumerate(example[0], 1):
                    display = var[:60] + "..." if len(var) > 60 else var
                    print(f"    {{{{{i}}}}} = \"{display}\"")
        elif ctype == 'FOOTER':
            print(f"  [{ctype}]")
            print(f"    {c.get('text', '')}")
        elif ctype == 'BUTTONS':
            print(f"  [{ctype}]")
            for btn in c.get('buttons', []):
                btn_type = btn.get('type')
                if btn_type == 'QUICK_REPLY':
                    print(f"    - QUICK_REPLY: \"{btn.get('text')}\"")
                elif btn_type == 'URL':
                    print(f"    - URL: \"{btn.get('text')}\" -> {btn.get('url')}")
                elif btn_type == 'PHONE_NUMBER':
                    print(f"    - PHONE: \"{btn.get('text')}\" -> {btn.get('phone_number')}")
                elif btn_type == 'COPY_CODE':
                    print(f"    - COPY_CODE: \"{btn.get('example', [''])[0]}\"")
                else:
                    print(f"    - {btn_type}: {btn}")
    print()
PYEOF
}

# -----------------------------------------------------------------------------
# meta_template_create - Create a new message template
# -----------------------------------------------------------------------------
meta_template_create() {
    local json_file="$1"

    if [[ -z "$json_file" ]]; then
        log_error "Usage: ./orchestrator.sh meta template-create <json_file>"
        echo ""
        echo "JSON file format:"
        echo '{'
        echo '  "name": "template_name",'
        echo '  "language": "en",'
        echo '  "category": "UTILITY",'
        echo '  "components": ['
        echo '    {"type": "HEADER", "format": "TEXT", "text": "Header text"},'
        echo '    {"type": "BODY", "text": "Body with {{1}} variable"},'
        echo '    {"type": "BUTTONS", "buttons": [{"type": "QUICK_REPLY", "text": "Yes"}]}'
        echo '  ]'
        echo '}'
        return 1
    fi

    if [[ ! -f "$json_file" ]]; then
        log_error "File not found: $json_file"
        return 1
    fi

    log_info "Creating template from: $json_file"

    local template_data
    template_data=$(cat "$json_file")

    local response
    response=$(meta_api_request "POST" "/${META_WABA_ID}/message_templates" "$template_data")

    if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
        log_error "Failed to create template"
        echo "$response" | jq -r '.error.message'
        echo ""
        echo "Details:"
        echo "$response" | jq '.error'
        return 1
    fi

    log_success "Template created!"
    echo "$response" | jq -r '"Template ID: \(.id)\nStatus: \(.status // "PENDING")"'
    log_info "Note: Templates require Meta approval before they can be used."
}

# -----------------------------------------------------------------------------
# meta_template_delete - Delete a message template
# -----------------------------------------------------------------------------
meta_template_delete() {
    local template_name="$1"

    if [[ -z "$template_name" ]]; then
        log_error "Usage: ./orchestrator.sh meta template-delete <template_name>"
        return 1
    fi

    log_warn "This will delete template: $template_name"
    read -p "Are you sure? [y/N] " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_info "Cancelled"
        return 0
    fi

    log_info "Deleting template: $template_name"

    local response
    response=$(meta_api_request "DELETE" "/${META_WABA_ID}/message_templates?name=${template_name}")

    if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
        log_error "Failed to delete template"
        echo "$response" | jq -r '.error.message'
        return 1
    fi

    if echo "$response" | jq -e '.success' > /dev/null 2>&1; then
        log_success "Template deleted: $template_name"
    else
        log_warn "Unexpected response:"
        echo "$response" | jq '.'
    fi
}

# -----------------------------------------------------------------------------
# meta_template_preview - Preview a template with sample data
# -----------------------------------------------------------------------------
meta_template_preview() {
    local template_name="$1"
    shift || true
    local variables=("$@")

    if [[ -z "$template_name" ]]; then
        log_error "Usage: ./orchestrator.sh meta template-preview <template_name> [var1] [var2] ..."
        echo ""
        echo "Example: ./orchestrator.sh meta template-preview karri_payment_card_issues_v1 'Card Blocked' 'Please update...' 'Step 1, Step 2'"
        return 1
    fi

    log_info "Fetching template for preview: $template_name"

    local response
    response=$(meta_api_request "GET" "/${META_WABA_ID}/message_templates?name=${template_name}&fields=name,components")

    if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
        log_error "Failed to fetch template"
        echo "$response" | jq -r '.error.message'
        return 1
    fi

    local count
    count=$(echo "$response" | jq '.data | length')

    if [[ "$count" == "0" ]]; then
        log_error "Template not found: $template_name"
        return 1
    fi

    # Save for Python processing
    echo "$response" > /tmp/template_preview.json

    # Pass variables to Python
    printf '%s\n' "${variables[@]}" > /tmp/template_vars.txt

    echo ""
    echo -e "${BLUE}${BOLD}╔══════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${BLUE}${BOLD}║          WhatsApp Message Preview: $template_name${NC}"
    echo -e "${BLUE}${BOLD}╚══════════════════════════════════════════════════════════════╝${NC}"
    echo ""

    python3 << 'PYEOF'
import json

# Load template
with open('/tmp/template_preview.json', 'r') as f:
    data = json.load(f)

# Load variables
try:
    with open('/tmp/template_vars.txt', 'r') as f:
        variables = [line.strip() for line in f.readlines() if line.strip()]
except:
    variables = []

template = data['data'][0]
components = template.get('components', [])

def replace_vars(text, vars_list):
    result = text
    for i, var in enumerate(vars_list, 1):
        result = result.replace(f'{{{{{i}}}}}', var)
    # Mark unreplaced variables
    import re
    result = re.sub(r'\{\{(\d+)\}\}', r'[VAR_\1]', result)
    return result

print("┌" + "─" * 58 + "┐")

for c in components:
    ctype = c.get('type')

    if ctype == 'HEADER':
        fmt = c.get('format')
        if fmt == 'IMAGE':
            print("│ 🖼️  [IMAGE HEADER]" + " " * 39 + "│")
        elif fmt == 'VIDEO':
            print("│ 🎬 [VIDEO HEADER]" + " " * 39 + "│")
        elif fmt == 'DOCUMENT':
            print("│ 📄 [DOCUMENT HEADER]" + " " * 36 + "│")
        elif fmt == 'TEXT':
            text = replace_vars(c.get('text', ''), variables)
            print(f"│ 📌 {text[:54]}" + " " * max(0, 54 - len(text)) + "│")
        print("│" + " " * 58 + "│")

    elif ctype == 'BODY':
        text = replace_vars(c.get('text', ''), variables)
        lines = text.split('\n')
        for line in lines:
            # Word wrap at 56 chars
            while len(line) > 56:
                print(f"│ {line[:56]}" + " │")
                line = line[56:]
            print(f"│ {line}" + " " * max(0, 56 - len(line)) + " │")
        print("│" + " " * 58 + "│")

    elif ctype == 'FOOTER':
        text = c.get('text', '')
        print(f"│ _{text[:54]}_" + " " * max(0, 52 - len(text)) + "│")
        print("│" + " " * 58 + "│")

    elif ctype == 'BUTTONS':
        print("├" + "─" * 58 + "┤")
        buttons = c.get('buttons', [])
        for btn in buttons:
            btn_text = btn.get('text', 'Button')
            padding = (54 - len(btn_text)) // 2
            print(f"│  [" + " " * padding + btn_text + " " * (54 - padding - len(btn_text)) + "]  │")

print("└" + "─" * 58 + "┘")

if not variables:
    print()
    print("💡 Tip: Add variables to preview with actual content:")
    print("   ./orchestrator.sh meta template-preview", template['name'], "'value1' 'value2'")
PYEOF
}

# -----------------------------------------------------------------------------
# meta_template_export - Export template to JSON file
# -----------------------------------------------------------------------------
meta_template_export() {
    local template_name="$1"
    local output_file="${2:-}"

    if [[ -z "$template_name" ]]; then
        log_error "Usage: ./orchestrator.sh meta template-export <template_name> [output_file]"
        return 1
    fi

    log_info "Exporting template: $template_name"

    local response
    response=$(meta_api_request "GET" "/${META_WABA_ID}/message_templates?name=${template_name}&fields=name,language,category,components")

    if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
        log_error "Failed to fetch template"
        echo "$response" | jq -r '.error.message'
        return 1
    fi

    local count
    count=$(echo "$response" | jq '.data | length')

    if [[ "$count" == "0" ]]; then
        log_error "Template not found: $template_name"
        return 1
    fi

    # Extract just the template data needed for creation
    local template_json
    template_json=$(echo "$response" | jq '.data[0] | {name, language, category, components}')

    if [[ -z "$output_file" ]]; then
        output_file="${SCRIPT_DIR}/templates/${template_name}.json"
    fi

    # Ensure templates directory exists
    mkdir -p "$(dirname "$output_file")"

    echo "$template_json" | jq '.' > "$output_file"

    log_success "Template exported to: $output_file"
}

# -----------------------------------------------------------------------------
# meta_analytics - Get messaging analytics
# -----------------------------------------------------------------------------
meta_analytics() {
    local days="${1:-7}"

    log_info "Fetching analytics for last $days days..."

    # Calculate date range
    local end_date
    local start_date
    end_date=$(date +%s)
    start_date=$((end_date - (days * 86400)))

    local response
    response=$(meta_api_request "GET" "/${META_WABA_ID}/analytics?start=${start_date}&end=${end_date}&granularity=DAY&phone_numbers=${META_PHONE_NUMBER_ID}&country_codes=ZA&metric_types=sent,delivered,read")

    if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
        log_error "Failed to fetch analytics"
        echo "$response" | jq -r '.error.message'

        # Try conversation analytics as fallback
        log_info "Trying conversation analytics..."
        response=$(meta_api_request "GET" "/${META_WABA_ID}/conversation_analytics?start=${start_date}&end=${end_date}&granularity=DAILY&phone_numbers=${META_PHONE_NUMBER_ID}")

        if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
            log_error "Failed to fetch conversation analytics"
            echo "$response" | jq -r '.error.message'
            return 1
        fi
    fi

    echo ""
    echo -e "${BLUE}${BOLD}=== Messaging Analytics (Last $days days) ===${NC}"
    echo ""
    echo "$response" | jq '.'
}

# -----------------------------------------------------------------------------
# meta_health - Get phone number health status
# -----------------------------------------------------------------------------
meta_health() {
    log_info "Checking phone number health..."

    local response
    response=$(meta_api_request "GET" "/${META_PHONE_NUMBER_ID}?fields=id,display_phone_number,verified_name,quality_rating,status,name_status,messaging_limit_tier,is_official_business_account,account_mode")

    if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
        log_error "Failed to fetch health status"
        echo "$response" | jq -r '.error.message'
        return 1
    fi

    echo ""
    echo -e "${BLUE}${BOLD}=== Phone Number Health ===${NC}"
    echo ""
    echo "$response" | jq -r '"Phone: \(.display_phone_number)\nVerified Name: \(.verified_name // "N/A")\nQuality Rating: \(.quality_rating // "N/A")\nStatus: \(.status // "N/A")\nName Status: \(.name_status // "N/A")\nMessaging Limit Tier: \(.messaging_limit_tier // "N/A")\nOfficial Business: \(.is_official_business_account // false)\nAccount Mode: \(.account_mode // "N/A")"'
}

# -----------------------------------------------------------------------------
# meta_send_test - Send a test message
# -----------------------------------------------------------------------------
meta_send_test() {
    local to_number="$1"
    local message="${2:-Hello from n8n Orchestrator! This is a test message.}"

    if [[ -z "$to_number" ]]; then
        log_error "Usage: ./orchestrator.sh meta send-test <phone_number> [message]"
        log_info "Phone number should include country code (e.g., 27821234567)"
        return 1
    fi

    log_info "Sending test message to $to_number..."

    local payload
    payload=$(jq -n \
        --arg to "$to_number" \
        --arg body "$message" \
        '{
            messaging_product: "whatsapp",
            to: $to,
            type: "text",
            text: { body: $body }
        }')

    local response
    response=$(meta_api_request "POST" "/${META_PHONE_NUMBER_ID}/messages" "$payload")

    if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
        log_error "Failed to send message"
        echo "$response" | jq -r '.error.message'
        return 1
    fi

    log_success "Message sent!"
    echo "$response" | jq -r '"Message ID: \(.messages[0].id)"'
}

# -----------------------------------------------------------------------------
# meta_register_webhook - Register/update webhook URL
# -----------------------------------------------------------------------------
meta_register_webhook() {
    local webhook_url="$1"
    local verify_token="${2:-n8n_orchestrator_webhook}"

    if [[ -z "$webhook_url" ]]; then
        log_error "Usage: ./orchestrator.sh meta register-webhook <webhook_url> [verify_token]"
        return 1
    fi

    log_info "Registering webhook: $webhook_url"

    local response
    response=$(curl -s -X POST "https://graph.facebook.com/v21.0/${META_APP_ID}/subscriptions" \
        -H "Authorization: Bearer ${META_ACCESS_TOKEN}" \
        -H "Content-Type: application/x-www-form-urlencoded" \
        -d "object=whatsapp_business_account" \
        -d "callback_url=${webhook_url}" \
        -d "verify_token=${verify_token}" \
        -d "fields=messages,message_template_status_update")

    if echo "$response" | jq -e '.success' > /dev/null 2>&1; then
        log_success "Webhook registered successfully"
    else
        log_error "Failed to register webhook"
        echo "$response" | jq '.'
    fi
}

# -----------------------------------------------------------------------------
# Main meta command handler
# -----------------------------------------------------------------------------
meta_main() {
    local command="${1:-}"
    shift || true

    case "$command" in
        status)
            meta_status
            ;;
        numbers)
            meta_numbers
            ;;
        subscriptions|subs)
            meta_subscriptions
            ;;
        templates)
            meta_templates "$@"
            ;;
        template-get)
            meta_template_get "$@"
            ;;
        template-create)
            meta_template_create "$@"
            ;;
        template-delete)
            meta_template_delete "$@"
            ;;
        template-preview)
            meta_template_preview "$@"
            ;;
        template-export)
            meta_template_export "$@"
            ;;
        analytics)
            meta_analytics "$@"
            ;;
        health)
            meta_health
            ;;
        send-test)
            meta_send_test "$@"
            ;;
        register-webhook)
            meta_register_webhook "$@"
            ;;
        *)
            echo -e "${BLUE}${BOLD}=== Meta Cloud API Commands ===${NC}"
            echo ""
            echo "Usage: ./orchestrator.sh meta <command> [options]"
            echo ""
            echo "ACCOUNT & STATUS"
            echo "  status              Check API connectivity and token validity"
            echo "  numbers             List WhatsApp phone numbers"
            echo "  health              Check phone number health status"
            echo "  subscriptions       Check webhook subscriptions"
            echo "  analytics [days]    Get messaging analytics (default: 7 days)"
            echo ""
            echo "TEMPLATE MANAGEMENT"
            echo "  templates [status]  List all templates (optional: filter by status)"
            echo "  template-get <name> Get detailed info about a specific template"
            echo "  template-preview <name> [var1] [var2]..."
            echo "                      Preview template with sample variable values"
            echo "  template-export <name> [file]"
            echo "                      Export template to JSON file"
            echo "  template-create <json_file>"
            echo "                      Create new template from JSON file"
            echo "  template-delete <name>"
            echo "                      Delete a template (requires confirmation)"
            echo ""
            echo "MESSAGING"
            echo "  send-test <phone>   Send a test message"
            echo "  register-webhook    Register webhook URL"
            echo ""
            ;;
    esac
}
