#!/bin/bash
# workflow.sh - n8n workflow management via REST API

# Source common functions if not already loaded
if [[ -z "${ORCHESTRATOR_DIR:-}" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    source "${SCRIPT_DIR}/common.sh"
fi

# Source VM functions
source "${LIB_DIR}/vm.sh"

SCRIPT_NAME="workflow"

# =============================================================================
# API Helper Functions
# =============================================================================

workflow_get_api_url() {
    # Check if running in local mode
    if [[ "${DEPLOY_MODE:-gcp}" == "local" ]]; then
        echo "${N8N_LOCAL_URL:-http://localhost:5678}/api/v1"
        return 0
    fi

    # GCP mode - get VM external IP
    local external_ip
    external_ip=$(vm_get_external_ip)

    if [[ -z "$external_ip" ]]; then
        log_error "Could not get VM external IP"
        return 1
    fi

    echo "http://${external_ip}:${N8N_PORT:-5678}/api/v1"
}

workflow_check_api_key() {
    if [[ -z "${N8N_API_KEY:-}" ]]; then
        log_error "N8N_API_KEY is not set in secrets.conf"
        echo ""
        log_info "To get an API key:"
        echo "  1. Log into n8n web UI"
        echo "  2. Go to Settings > n8n API"
        echo "  3. Create a new API key"
        echo "  4. Add it to config/secrets.conf as N8N_API_KEY"
        return 1
    fi
}

workflow_api_call() {
    local method="$1"
    local endpoint="$2"
    local data="${3:-}"

    workflow_check_api_key || return 1

    local base_url
    base_url=$(workflow_get_api_url) || return 1
    local url="${base_url}${endpoint}"

    local curl_opts=(-s -X "$method")
    curl_opts+=(-H "X-N8N-API-KEY: ${N8N_API_KEY}")
    curl_opts+=(-H "Content-Type: application/json")
    curl_opts+=(-H "Accept: application/json")

    if [[ -n "$data" ]]; then
        curl_opts+=(-d "$data")
    fi

    local response
    local http_code

    # Make request and capture both body and status code
    response=$(curl "${curl_opts[@]}" -w "\n%{http_code}" "$url" 2>/dev/null)
    http_code=$(echo "$response" | tail -n1)
    response=$(echo "$response" | sed '$d')

    # Check for errors
    case "$http_code" in
        200|201)
            echo "$response"
            ;;
        401)
            log_error "Authentication failed. Check your API key."
            return 1
            ;;
        404)
            log_error "Resource not found"
            return 1
            ;;
        *)
            log_error "API request failed with status $http_code"
            log_debug "Response: $response"
            return 1
            ;;
    esac
}

# =============================================================================
# Workflow CRUD Operations
# =============================================================================

workflow_list() {
    print_header "Workflows"

    local response
    response=$(workflow_api_call GET "/workflows") || return 1

    # Check if we got valid JSON
    if ! echo "$response" | jq -e . &>/dev/null; then
        log_error "Invalid response from API"
        return 1
    fi

    # Format and display workflows
    echo "$response" | jq -r '
        .data |
        if length == 0 then
            "No workflows found"
        else
            ["ID", "NAME", "ACTIVE", "UPDATED"],
            (.[] | [.id, .name[0:40], (if .active then "Yes" else "No" end), .updatedAt[0:10]]) |
            @tsv
        end
    ' | column -t -s $'\t'

    echo ""
    local count
    count=$(echo "$response" | jq '.data | length')
    log_info "Total workflows: $count"
}

workflow_get() {
    local workflow_id="$1"

    if [[ -z "$workflow_id" ]]; then
        log_error "Workflow ID is required"
        log_info "Usage: ./orchestrator.sh workflow get <id>"
        return 1
    fi

    local response
    response=$(workflow_api_call GET "/workflows/${workflow_id}") || return 1

    # Pretty print the workflow
    echo "$response" | jq '.'
}

workflow_create() {
    local json_file="$1"

    if [[ -z "$json_file" ]]; then
        log_error "JSON file is required"
        log_info "Usage: ./orchestrator.sh workflow create <file.json>"
        return 1
    fi

    if [[ ! -f "$json_file" ]]; then
        log_error "File not found: $json_file"
        return 1
    fi

    # Validate JSON
    if ! jq -e . "$json_file" &>/dev/null; then
        log_error "Invalid JSON in file: $json_file"
        return 1
    fi

    local workflow_name
    workflow_name=$(jq -r '.name // "Unnamed"' "$json_file")

    log_info "Creating workflow: $workflow_name"

    # Remove read-only fields before sending to API
    local data
    data=$(jq 'del(.active, .tags, .id, .versionId, .createdAt, .updatedAt)' "$json_file")

    local response
    response=$(workflow_api_call POST "/workflows" "$data") || return 1

    local new_id
    new_id=$(echo "$response" | jq -r '.id')

    log_success "Workflow created successfully"
    echo "  ID:   $new_id"
    echo "  Name: $workflow_name"
    echo ""
    log_info "Activate with: ./orchestrator.sh workflow activate $new_id"
}

workflow_update() {
    local workflow_id="$1"
    local json_file="$2"

    if [[ -z "$workflow_id" || -z "$json_file" ]]; then
        log_error "Workflow ID and JSON file are required"
        log_info "Usage: ./orchestrator.sh workflow update <id> <file.json>"
        return 1
    fi

    if [[ ! -f "$json_file" ]]; then
        log_error "File not found: $json_file"
        return 1
    fi

    # Validate JSON
    if ! jq -e . "$json_file" &>/dev/null; then
        log_error "Invalid JSON in file: $json_file"
        return 1
    fi

    log_info "Updating workflow: $workflow_id"

    # Keep only API-accepted fields (strip read-only/internal fields)
    # Also clean settings to remove internal-only properties
    local data
    data=$(jq '{name, nodes, connections, settings: (.settings | {executionOrder})}' "$json_file")

    local response
    response=$(workflow_api_call PUT "/workflows/${workflow_id}" "$data") || return 1

    local workflow_name
    workflow_name=$(echo "$response" | jq -r '.name')

    log_success "Workflow updated successfully"
    echo "  ID:   $workflow_id"
    echo "  Name: $workflow_name"
}

workflow_delete() {
    local workflow_id="$1"

    if [[ -z "$workflow_id" ]]; then
        log_error "Workflow ID is required"
        log_info "Usage: ./orchestrator.sh workflow delete <id>"
        return 1
    fi

    # Get workflow info first
    local workflow_info
    workflow_info=$(workflow_api_call GET "/workflows/${workflow_id}" 2>/dev/null)

    if [[ -n "$workflow_info" ]]; then
        local workflow_name
        workflow_name=$(echo "$workflow_info" | jq -r '.name')
        log_warn "Deleting workflow: $workflow_name (ID: $workflow_id)"
    else
        log_warn "Deleting workflow ID: $workflow_id"
    fi

    if ! confirm "Are you sure you want to delete this workflow?" "n"; then
        log_info "Cancelled"
        return 0
    fi

    workflow_api_call DELETE "/workflows/${workflow_id}" || return 1

    log_success "Workflow deleted"
}

# =============================================================================
# Workflow Activation
# =============================================================================

workflow_activate() {
    local workflow_id="$1"

    if [[ -z "$workflow_id" ]]; then
        log_error "Workflow ID is required"
        log_info "Usage: ./orchestrator.sh workflow activate <id>"
        return 1
    fi

    log_info "Activating workflow: $workflow_id"

    local response
    response=$(workflow_api_call POST "/workflows/${workflow_id}/activate") || return 1

    local workflow_name
    workflow_name=$(echo "$response" | jq -r '.name')
    local active
    active=$(echo "$response" | jq -r '.active')

    if [[ "$active" == "true" ]]; then
        log_success "Workflow activated"
        echo "  ID:   $workflow_id"
        echo "  Name: $workflow_name"
    else
        log_warn "Workflow may not have been activated"
    fi
}

workflow_deactivate() {
    local workflow_id="$1"

    if [[ -z "$workflow_id" ]]; then
        log_error "Workflow ID is required"
        log_info "Usage: ./orchestrator.sh workflow deactivate <id>"
        return 1
    fi

    log_info "Deactivating workflow: $workflow_id"

    local response
    response=$(workflow_api_call POST "/workflows/${workflow_id}/deactivate") || return 1

    local workflow_name
    workflow_name=$(echo "$response" | jq -r '.name')
    local active
    active=$(echo "$response" | jq -r '.active')

    if [[ "$active" == "false" ]]; then
        log_success "Workflow deactivated"
        echo "  ID:   $workflow_id"
        echo "  Name: $workflow_name"
    else
        log_warn "Workflow may not have been deactivated"
    fi
}

# =============================================================================
# Workflow Export
# =============================================================================

workflow_export() {
    local workflow_id="$1"
    local output_file="${2:-}"

    if [[ -z "$workflow_id" ]]; then
        log_error "Workflow ID is required"
        log_info "Usage: ./orchestrator.sh workflow export <id> [output-file]"
        return 1
    fi

    local response
    response=$(workflow_api_call GET "/workflows/${workflow_id}") || return 1

    local workflow_name
    workflow_name=$(echo "$response" | jq -r '.name' | tr ' ' '-' | tr '[:upper:]' '[:lower:]')

    # Generate output filename if not provided
    if [[ -z "$output_file" ]]; then
        output_file="${WORKFLOWS_DIR}/workflow-${workflow_id}-${workflow_name}.json"
    fi

    # Ensure workflows directory exists
    ensure_dir "$WORKFLOWS_DIR"

    # Write to file
    echo "$response" | jq '.' > "$output_file"

    log_success "Workflow exported"
    echo "  ID:   $workflow_id"
    echo "  File: $output_file"
}

workflow_export_all() {
    print_header "Export All Workflows"

    local response
    response=$(workflow_api_call GET "/workflows") || return 1

    local count
    count=$(echo "$response" | jq '.data | length')

    if [[ "$count" == "0" ]]; then
        log_info "No workflows to export"
        return 0
    fi

    log_info "Exporting $count workflow(s)..."

    ensure_dir "$WORKFLOWS_DIR"

    # Export each workflow
    echo "$response" | jq -c '.data[]' | while read -r workflow; do
        local id
        id=$(echo "$workflow" | jq -r '.id')
        local name
        name=$(echo "$workflow" | jq -r '.name' | tr ' ' '-' | tr '[:upper:]' '[:lower:]')

        local output_file="${WORKFLOWS_DIR}/workflow-${id}-${name}.json"

        # Get full workflow details
        local full_workflow
        full_workflow=$(workflow_api_call GET "/workflows/${id}") || continue

        echo "$full_workflow" | jq '.' > "$output_file"
        echo "  Exported: workflow-${id}-${name}.json"
    done

    echo ""
    log_success "All workflows exported to: $WORKFLOWS_DIR"
}

# =============================================================================
# Workflow Templates (for Claude Code integration)
# =============================================================================

workflow_new_template() {
    local template_name="${1:-new-workflow}"
    local output_file="${WORKFLOWS_DIR}/${template_name}.json"

    ensure_dir "$WORKFLOWS_DIR"

    # Create a basic workflow template
    cat > "$output_file" << 'EOF'
{
  "name": "New Workflow",
  "nodes": [
    {
      "parameters": {},
      "id": "start-node",
      "name": "Start",
      "type": "n8n-nodes-base.manualTrigger",
      "typeVersion": 1,
      "position": [250, 300]
    }
  ],
  "connections": {},
  "active": false,
  "settings": {
    "executionOrder": "v1"
  },
  "tags": []
}
EOF

    log_success "Workflow template created"
    echo "  File: $output_file"
    echo ""
    log_info "Edit this file and deploy with:"
    echo "  ./orchestrator.sh workflow create $output_file"
}

# =============================================================================
# Workflow Help
# =============================================================================

workflow_help() {
    echo "Workflow Management Commands:"
    echo ""
    echo "  list                    List all workflows"
    echo "  get <id>                Get workflow details by ID"
    echo "  create <file.json>      Create a new workflow from JSON file"
    echo "  update <id> <file.json> Update an existing workflow"
    echo "  delete <id>             Delete a workflow"
    echo "  activate <id>           Activate a workflow"
    echo "  deactivate <id>         Deactivate a workflow"
    echo "  export <id> [file]      Export a workflow to JSON"
    echo "  export-all              Export all workflows to ./workflows/"
    echo "  new-template [name]     Create a new workflow template"
    echo ""
    echo "Examples:"
    echo ""
    echo "  # List all workflows"
    echo "  ./orchestrator.sh workflow list"
    echo ""
    echo "  # Export workflow ID 5 to edit"
    echo "  ./orchestrator.sh workflow export 5"
    echo ""
    echo "  # Create a new workflow from JSON"
    echo "  ./orchestrator.sh workflow create ./workflows/my-workflow.json"
    echo ""
    echo "  # Activate workflow ID 5"
    echo "  ./orchestrator.sh workflow activate 5"
}
