#!/bin/bash
# gcloud.sh - Google Cloud CLI functions for n8n orchestrator

# Source common functions if not already loaded
if [[ -z "${ORCHESTRATOR_DIR:-}" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    source "${SCRIPT_DIR}/common.sh"
fi

SCRIPT_NAME="gcloud"

# =============================================================================
# Authentication Functions
# =============================================================================

gcloud_check_installed() {
    if ! command -v gcloud &> /dev/null; then
        log_error "Google Cloud CLI (gcloud) is not installed"
        log_info "Install it from: https://cloud.google.com/sdk/docs/install"
        return 1
    fi
    log_debug "gcloud CLI found: $(command -v gcloud)"
}

gcloud_check_auth() {
    log_debug "Checking gcloud authentication status..."

    local account
    account=$(gcloud auth list --filter="status:ACTIVE" --format="value(account)" 2>/dev/null || true)

    if [[ -z "$account" ]]; then
        log_warn "No active gcloud account found"
        return 1
    fi

    log_debug "Authenticated as: $account"
    echo "$account"
}

gcloud_login() {
    print_header "Google Cloud Authentication"

    log_info "Opening browser for Google Cloud authentication..."
    log_info "Please select the account you want to use for this project"

    if ! gcloud auth login --no-launch-browser 2>&1; then
        log_error "Authentication failed"
        return 1
    fi

    log_success "Authentication successful"
}

gcloud_init() {
    print_header "Google Cloud Setup"

    # Check if gcloud is installed
    gcloud_check_installed || return 1

    # Check current auth status
    local current_account
    current_account=$(gcloud_check_auth 2>/dev/null || true)

    if [[ -n "$current_account" ]]; then
        log_info "Currently authenticated as: $current_account"
        if ! confirm "Do you want to switch to a different account?"; then
            log_info "Keeping current authentication"
        else
            gcloud_login || return 1
        fi
    else
        gcloud_login || return 1
    fi

    # Set up project
    gcloud_setup_project || return 1

    # Enable required APIs
    gcloud_enable_apis || return 1

    # Set default zone
    gcloud_set_defaults || return 1

    log_success "Google Cloud setup complete!"
}

# =============================================================================
# Project Functions
# =============================================================================

gcloud_list_projects() {
    log_debug "Listing available projects..."
    gcloud projects list --format="table(projectId,name,projectNumber)" 2>/dev/null
}

gcloud_get_current_project() {
    gcloud config get-value project 2>/dev/null
}

gcloud_set_project() {
    local project_id="$1"

    log_info "Setting active project to: $project_id"

    if ! gcloud config set project "$project_id" 2>/dev/null; then
        log_error "Failed to set project: $project_id"
        return 1
    fi

    log_success "Active project set to: $project_id"
}

gcloud_setup_project() {
    print_step "Setting up Google Cloud project"

    # Check if project is already configured
    if [[ -n "${GCP_PROJECT_ID:-}" ]]; then
        log_info "Project ID from config: $GCP_PROJECT_ID"

        # Verify project exists and we have access
        if gcloud projects describe "$GCP_PROJECT_ID" &>/dev/null; then
            gcloud_set_project "$GCP_PROJECT_ID"
            return 0
        else
            log_warn "Cannot access project: $GCP_PROJECT_ID"
            log_info "You may need to create the project or check permissions"
        fi
    fi

    # List available projects
    echo ""
    log_info "Available projects:"
    gcloud_list_projects
    echo ""

    # Prompt for project ID
    local project_id
    prompt_input "Enter the Project ID to use" "${GCP_PROJECT_ID:-}" project_id

    if [[ -z "$project_id" ]]; then
        log_error "Project ID is required"
        return 1
    fi

    # Check if project exists
    if ! gcloud projects describe "$project_id" &>/dev/null; then
        log_warn "Project '$project_id' not found"
        if confirm "Do you want to create a new project with this ID?"; then
            gcloud_create_project "$project_id" || return 1
        else
            return 1
        fi
    fi

    gcloud_set_project "$project_id"

    # Update config file reminder
    log_info "Remember to update GCP_PROJECT_ID in your orchestrator.conf"
}

gcloud_create_project() {
    local project_id="$1"
    local project_name

    prompt_input "Enter a display name for the project" "$project_id" project_name

    log_info "Creating project: $project_id"

    if ! gcloud projects create "$project_id" --name="$project_name"; then
        log_error "Failed to create project"
        return 1
    fi

    log_success "Project created: $project_id"

    # Check if billing is enabled
    log_warn "IMPORTANT: You need to enable billing for this project"
    log_info "Visit: https://console.cloud.google.com/billing/linkedaccount?project=$project_id"

    if ! confirm "Have you enabled billing for this project?"; then
        log_warn "Billing must be enabled before creating VMs"
    fi
}

# =============================================================================
# API Functions
# =============================================================================

gcloud_enable_apis() {
    print_step "Enabling required Google Cloud APIs"

    local apis=(
        "compute.googleapis.com"
    )

    for api in "${apis[@]}"; do
        log_info "Enabling API: $api"
        if ! gcloud services enable "$api" --quiet 2>/dev/null; then
            log_error "Failed to enable API: $api"
            log_info "You may need to enable billing for your project"
            return 1
        fi
    done

    log_success "All required APIs enabled"
}

gcloud_check_api_enabled() {
    local api="$1"
    gcloud services list --enabled --filter="name:$api" --format="value(name)" 2>/dev/null | grep -q "$api"
}

# =============================================================================
# Default Settings
# =============================================================================

gcloud_set_defaults() {
    print_step "Setting default zone and region"

    local zone="${GCP_ZONE:-us-central1-a}"
    local region="${GCP_REGION:-us-central1}"

    log_info "Setting default zone: $zone"
    gcloud config set compute/zone "$zone" 2>/dev/null

    log_info "Setting default region: $region"
    gcloud config set compute/region "$region" 2>/dev/null

    log_success "Default zone and region configured"
}

gcloud_get_zones() {
    gcloud compute zones list --format="value(name)" 2>/dev/null
}

# =============================================================================
# Firewall Functions
# =============================================================================

gcloud_create_firewall_rule() {
    local rule_name="$1"
    local port="$2"
    local tags="${3:-}"

    log_info "Creating firewall rule: $rule_name (port $port)"

    # Check if rule already exists
    if gcloud compute firewall-rules describe "$rule_name" &>/dev/null; then
        log_info "Firewall rule '$rule_name' already exists"
        return 0
    fi

    local cmd="gcloud compute firewall-rules create $rule_name"
    cmd+=" --direction=INGRESS"
    cmd+=" --priority=1000"
    cmd+=" --network=${VM_NETWORK:-default}"
    cmd+=" --action=ALLOW"
    cmd+=" --rules=tcp:$port"
    cmd+=" --source-ranges=0.0.0.0/0"

    if [[ -n "$tags" ]]; then
        cmd+=" --target-tags=$tags"
    fi

    if ! eval "$cmd" 2>/dev/null; then
        log_error "Failed to create firewall rule: $rule_name"
        return 1
    fi

    log_success "Firewall rule created: $rule_name"
}

gcloud_delete_firewall_rule() {
    local rule_name="$1"

    if ! gcloud compute firewall-rules describe "$rule_name" &>/dev/null; then
        log_debug "Firewall rule '$rule_name' does not exist"
        return 0
    fi

    log_info "Deleting firewall rule: $rule_name"

    if ! gcloud compute firewall-rules delete "$rule_name" --quiet 2>/dev/null; then
        log_error "Failed to delete firewall rule: $rule_name"
        return 1
    fi

    log_success "Firewall rule deleted: $rule_name"
}

gcloud_setup_firewall() {
    print_step "Configuring firewall rules"

    # Create rule for n8n port
    local n8n_rule="${FIREWALL_RULE_NAME:-allow-n8n}"
    local n8n_port="${N8N_PORT:-5678}"
    local tags="${VM_TAGS:-n8n-server}"

    gcloud_create_firewall_rule "$n8n_rule" "$n8n_port" "$tags" || return 1

    log_success "Firewall configured for n8n access"
}

# =============================================================================
# Status Functions
# =============================================================================

gcloud_status() {
    print_header "Google Cloud Status"

    # Check authentication
    local account
    account=$(gcloud_check_auth 2>/dev/null || echo "Not authenticated")
    echo "Account: $account"

    # Check project
    local project
    project=$(gcloud_get_current_project || echo "Not set")
    echo "Project: $project"

    # Check zone
    local zone
    zone=$(gcloud config get-value compute/zone 2>/dev/null || echo "Not set")
    echo "Zone: $zone"

    # Check if Compute API is enabled
    if gcloud_check_api_enabled "compute.googleapis.com"; then
        echo "Compute API: Enabled"
    else
        echo "Compute API: Not enabled"
    fi
}
