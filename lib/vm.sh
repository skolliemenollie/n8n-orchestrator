#!/bin/bash
# vm.sh - VM management functions for n8n orchestrator

# Source common functions if not already loaded
if [[ -z "${ORCHESTRATOR_DIR:-}" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    source "${SCRIPT_DIR}/common.sh"
fi

# Source gcloud functions
source "${LIB_DIR}/gcloud.sh"

SCRIPT_NAME="vm"

# =============================================================================
# VM Creation
# =============================================================================

vm_create() {
    print_header "Creating VM Instance"

    local vm_name="${VM_NAME:-n8n-server}"
    local zone="${GCP_ZONE:-us-central1-a}"
    local machine_type="${VM_MACHINE_TYPE:-e2-small}"
    local disk_size="${VM_DISK_SIZE:-20}"
    local disk_type="${VM_DISK_TYPE:-pd-standard}"
    local image_family="${VM_IMAGE_FAMILY:-ubuntu-2404-lts}"
    local image_project="${VM_IMAGE_PROJECT:-ubuntu-os-cloud}"
    local tags="${VM_TAGS:-http-server,https-server,n8n-server}"
    local network="${VM_NETWORK:-default}"

    # Check if VM already exists
    if vm_exists "$vm_name"; then
        log_error "VM '$vm_name' already exists"
        log_info "Use './orchestrator.sh vm delete' to remove it first"
        return 1
    fi

    log_info "Creating VM with the following settings:"
    echo "  Name:         $vm_name"
    echo "  Zone:         $zone"
    echo "  Machine Type: $machine_type"
    echo "  Disk Size:    ${disk_size}GB"
    echo "  Disk Type:    $disk_type"
    echo "  OS:           $image_family ($image_project)"
    echo ""

    if ! confirm "Proceed with VM creation?"; then
        log_info "VM creation cancelled"
        return 0
    fi

    # Setup firewall rules first
    gcloud_setup_firewall || return 1

    # Get startup script path
    local startup_script="${SCRIPTS_DIR}/vm-startup.sh"
    if [[ ! -f "$startup_script" ]]; then
        log_error "Startup script not found: $startup_script"
        return 1
    fi

    print_step "Creating VM instance..."

    # Create the VM
    if ! gcloud compute instances create "$vm_name" \
        --zone="$zone" \
        --machine-type="$machine_type" \
        --boot-disk-size="${disk_size}GB" \
        --boot-disk-type="$disk_type" \
        --image-family="$image_family" \
        --image-project="$image_project" \
        --tags="$tags" \
        --network="$network" \
        --metadata-from-file="startup-script=$startup_script" \
        --scopes="default" \
        2>&1; then
        log_error "Failed to create VM"
        return 1
    fi

    log_success "VM created successfully"

    # Wait for VM to be ready
    vm_wait_for_ready "$vm_name" || return 1

    # Get and display external IP
    local external_ip
    external_ip=$(vm_get_external_ip "$vm_name")

    echo ""
    log_success "VM is ready!"
    echo ""
    echo "  VM Name:     $vm_name"
    echo "  External IP: $external_ip"
    echo "  SSH:         gcloud compute ssh $vm_name --zone=$zone"
    echo ""
    log_info "The startup script is installing Docker. This may take a few minutes."
    log_info "Run './orchestrator.sh deploy' to deploy n8n once Docker is ready."
}

vm_exists() {
    local vm_name="${1:-$VM_NAME}"
    local zone="${GCP_ZONE:-us-central1-a}"

    gcloud compute instances describe "$vm_name" --zone="$zone" &>/dev/null
}

vm_wait_for_ready() {
    local vm_name="${1:-$VM_NAME}"
    local zone="${GCP_ZONE:-us-central1-a}"
    local timeout="${2:-300}"  # 5 minutes default

    print_step "Waiting for VM to be ready..."

    local start_time
    start_time=$(date +%s)

    while true; do
        local current_time
        current_time=$(date +%s)
        local elapsed=$((current_time - start_time))

        if [[ $elapsed -ge $timeout ]]; then
            log_error "Timeout waiting for VM to be ready"
            return 1
        fi

        # Check if VM is running
        local status
        status=$(gcloud compute instances describe "$vm_name" \
            --zone="$zone" \
            --format="value(status)" 2>/dev/null || echo "UNKNOWN")

        if [[ "$status" == "RUNNING" ]]; then
            # Try to connect via SSH
            if gcloud compute ssh "$vm_name" \
                --zone="$zone" \
                --command="echo ready" \
                --quiet \
                --ssh-flag="-o ConnectTimeout=5" \
                --ssh-flag="-o StrictHostKeyChecking=no" \
                &>/dev/null; then
                log_debug "VM is ready and SSH is accessible"
                return 0
            fi
        fi

        echo -n "."
        sleep 5
    done
}

# =============================================================================
# VM Lifecycle Management
# =============================================================================

vm_start() {
    local vm_name="${VM_NAME:-n8n-server}"
    local zone="${GCP_ZONE:-us-central1-a}"

    print_header "Starting VM"

    if ! vm_exists "$vm_name"; then
        log_error "VM '$vm_name' does not exist"
        return 1
    fi

    local status
    status=$(vm_get_status "$vm_name")

    if [[ "$status" == "RUNNING" ]]; then
        log_info "VM '$vm_name' is already running"
        return 0
    fi

    log_info "Starting VM: $vm_name"

    if ! gcloud compute instances start "$vm_name" --zone="$zone" 2>&1; then
        log_error "Failed to start VM"
        return 1
    fi

    # Wait for VM to be ready
    vm_wait_for_ready "$vm_name" || return 1

    local external_ip
    external_ip=$(vm_get_external_ip "$vm_name")

    log_success "VM started successfully"
    echo "  External IP: $external_ip"
}

vm_stop() {
    local vm_name="${VM_NAME:-n8n-server}"
    local zone="${GCP_ZONE:-us-central1-a}"

    print_header "Stopping VM"

    if ! vm_exists "$vm_name"; then
        log_error "VM '$vm_name' does not exist"
        return 1
    fi

    local status
    status=$(vm_get_status "$vm_name")

    if [[ "$status" == "TERMINATED" || "$status" == "STOPPED" ]]; then
        log_info "VM '$vm_name' is already stopped"
        return 0
    fi

    log_info "Stopping VM: $vm_name"
    log_warn "n8n will be unavailable while the VM is stopped"

    if ! confirm "Stop the VM?"; then
        log_info "Cancelled"
        return 0
    fi

    if ! gcloud compute instances stop "$vm_name" --zone="$zone" 2>&1; then
        log_error "Failed to stop VM"
        return 1
    fi

    log_success "VM stopped successfully"
    log_info "Your data is preserved. Run './orchestrator.sh vm start' to restart."
}

vm_delete() {
    local vm_name="${VM_NAME:-n8n-server}"
    local zone="${GCP_ZONE:-us-central1-a}"

    print_header "Delete VM"

    if ! vm_exists "$vm_name"; then
        log_info "VM '$vm_name' does not exist"
        return 0
    fi

    log_warn "This will permanently delete the VM and all its data!"
    log_warn "VM: $vm_name"

    if ! confirm "Are you SURE you want to delete this VM?" "n"; then
        log_info "Cancelled"
        return 0
    fi

    # Double confirmation
    echo ""
    log_warn "This action cannot be undone!"
    if ! confirm "Type 'yes' to confirm deletion" "n"; then
        log_info "Cancelled"
        return 0
    fi

    log_info "Deleting VM: $vm_name"

    if ! gcloud compute instances delete "$vm_name" \
        --zone="$zone" \
        --quiet \
        2>&1; then
        log_error "Failed to delete VM"
        return 1
    fi

    log_success "VM deleted successfully"

    # Optionally delete firewall rule
    if confirm "Delete the n8n firewall rule as well?"; then
        gcloud_delete_firewall_rule "${FIREWALL_RULE_NAME:-allow-n8n}"
    fi
}

# =============================================================================
# VM Information
# =============================================================================

vm_status() {
    local vm_name="${VM_NAME:-n8n-server}"
    local zone="${GCP_ZONE:-us-central1-a}"

    print_header "VM Status"

    if ! vm_exists "$vm_name"; then
        log_info "VM '$vm_name' does not exist"
        echo ""
        echo "Run './orchestrator.sh vm create' to create a new VM"
        return 0
    fi

    # Get detailed VM info
    local info
    info=$(gcloud compute instances describe "$vm_name" \
        --zone="$zone" \
        --format="yaml(name,status,machineType,zone,networkInterfaces[0].accessConfigs[0].natIP,disks[0].diskSizeGb,creationTimestamp)" \
        2>/dev/null)

    local status
    status=$(echo "$info" | grep "status:" | awk '{print $2}')

    local external_ip
    external_ip=$(echo "$info" | grep "natIP:" | awk '{print $2}')

    local machine_type
    machine_type=$(echo "$info" | grep "machineType:" | sed 's|.*/||')

    local disk_size
    disk_size=$(echo "$info" | grep "diskSizeGb:" | awk '{print $2}')

    local created
    created=$(echo "$info" | grep "creationTimestamp:" | awk '{print $2}')

    echo "VM Name:      $vm_name"
    echo "Status:       $status"
    echo "External IP:  ${external_ip:-N/A}"
    echo "Machine Type: $machine_type"
    echo "Disk Size:    ${disk_size}GB"
    echo "Zone:         $zone"
    echo "Created:      $created"

    if [[ "$status" == "RUNNING" && -n "$external_ip" ]]; then
        echo ""
        echo "n8n URL:      http://${external_ip}:${N8N_PORT:-5678}"
    fi
}

vm_get_status() {
    local vm_name="${1:-$VM_NAME}"
    local zone="${GCP_ZONE:-us-central1-a}"

    gcloud compute instances describe "$vm_name" \
        --zone="$zone" \
        --format="value(status)" \
        2>/dev/null || echo "UNKNOWN"
}

vm_get_external_ip() {
    local vm_name="${1:-$VM_NAME}"
    local zone="${GCP_ZONE:-us-central1-a}"

    gcloud compute instances describe "$vm_name" \
        --zone="$zone" \
        --format="value(networkInterfaces[0].accessConfigs[0].natIP)" \
        2>/dev/null
}

# =============================================================================
# VM SSH Functions
# =============================================================================

vm_ssh() {
    local vm_name="${VM_NAME:-n8n-server}"
    local zone="${GCP_ZONE:-us-central1-a}"

    if ! vm_exists "$vm_name"; then
        log_error "VM '$vm_name' does not exist"
        return 1
    fi

    local status
    status=$(vm_get_status "$vm_name")

    if [[ "$status" != "RUNNING" ]]; then
        log_error "VM is not running (status: $status)"
        log_info "Start the VM with: ./orchestrator.sh vm start"
        return 1
    fi

    log_info "Connecting to VM: $vm_name"

    gcloud compute ssh "$vm_name" \
        --zone="$zone" \
        --ssh-flag="-o StrictHostKeyChecking=no"
}

vm_run_command() {
    local command="$1"
    local vm_name="${VM_NAME:-n8n-server}"
    local zone="${GCP_ZONE:-us-central1-a}"

    if ! vm_exists "$vm_name"; then
        log_error "VM '$vm_name' does not exist"
        return 1
    fi

    log_debug "Running command on VM: $command"

    gcloud compute ssh "$vm_name" \
        --zone="$zone" \
        --command="$command" \
        --ssh-flag="-o StrictHostKeyChecking=no" \
        --quiet
}

vm_copy_file_to() {
    local local_path="$1"
    local remote_path="$2"
    local vm_name="${VM_NAME:-n8n-server}"
    local zone="${GCP_ZONE:-us-central1-a}"

    log_debug "Copying $local_path to VM:$remote_path"

    gcloud compute scp "$local_path" \
        "${vm_name}:${remote_path}" \
        --zone="$zone" \
        --ssh-flag="-o StrictHostKeyChecking=no" \
        --quiet
}

vm_copy_file_from() {
    local remote_path="$1"
    local local_path="$2"
    local vm_name="${VM_NAME:-n8n-server}"
    local zone="${GCP_ZONE:-us-central1-a}"

    log_debug "Copying VM:$remote_path to $local_path"

    gcloud compute scp "${vm_name}:${remote_path}" \
        "$local_path" \
        --zone="$zone" \
        --ssh-flag="-o StrictHostKeyChecking=no" \
        --quiet
}

# =============================================================================
# Docker Status Check (on VM)
# =============================================================================

vm_check_docker_ready() {
    local vm_name="${VM_NAME:-n8n-server}"

    log_debug "Checking if Docker is ready on VM..."

    if vm_run_command "docker --version" &>/dev/null; then
        return 0
    fi
    return 1
}

vm_wait_for_docker() {
    local timeout="${1:-300}"  # 5 minutes default
    local vm_name="${VM_NAME:-n8n-server}"

    print_step "Waiting for Docker to be installed on VM..."

    local start_time
    start_time=$(date +%s)

    while true; do
        local current_time
        current_time=$(date +%s)
        local elapsed=$((current_time - start_time))

        if [[ $elapsed -ge $timeout ]]; then
            log_error "Timeout waiting for Docker installation"
            return 1
        fi

        if vm_check_docker_ready; then
            log_success "Docker is ready on VM"
            return 0
        fi

        echo -n "."
        sleep 10
    done
}
