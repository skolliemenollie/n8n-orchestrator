#!/bin/bash
# docker.sh - Docker management functions for n8n orchestrator

# Source common functions if not already loaded
if [[ -z "${ORCHESTRATOR_DIR:-}" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    source "${SCRIPT_DIR}/common.sh"
fi

# Source VM functions
source "${LIB_DIR}/vm.sh"

SCRIPT_NAME="docker"

# =============================================================================
# Docker Status Functions
# =============================================================================

docker_check_installed() {
    log_debug "Checking if Docker is installed on VM..."

    if vm_run_command "docker --version" &>/dev/null; then
        log_debug "Docker is installed on VM"
        return 0
    fi

    log_error "Docker is not installed on the VM"
    return 1
}

docker_get_version() {
    vm_run_command "docker --version 2>/dev/null | grep -oP 'Docker version \K[0-9.]+'" 2>/dev/null || echo "unknown"
}

docker_compose_get_version() {
    vm_run_command "docker compose version 2>/dev/null | grep -oP 'Docker Compose version v\K[0-9.]+'" 2>/dev/null || echo "unknown"
}

docker_status() {
    print_header "Docker Status"

    if ! vm_exists; then
        log_error "VM does not exist. Create it first with: ./orchestrator.sh vm create"
        return 1
    fi

    local vm_status
    vm_status=$(vm_get_status)

    if [[ "$vm_status" != "RUNNING" ]]; then
        log_error "VM is not running (status: $vm_status)"
        return 1
    fi

    # Check Docker
    if docker_check_installed; then
        local docker_version
        docker_version=$(docker_get_version)
        echo "Docker:         Installed (v${docker_version})"

        # Check Docker service
        if vm_run_command "systemctl is-active docker" &>/dev/null; then
            echo "Docker Service: Running"
        else
            echo "Docker Service: Not running"
        fi
    else
        echo "Docker:         Not installed"
        return 1
    fi

    # Check Docker Compose
    local compose_version
    compose_version=$(docker_compose_get_version)
    if [[ "$compose_version" != "unknown" ]]; then
        echo "Docker Compose: Installed (v${compose_version})"
    else
        echo "Docker Compose: Not installed"
    fi

    # List running containers
    echo ""
    echo "Running Containers:"
    vm_run_command "docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}'" 2>/dev/null || echo "  (none)"
}

# =============================================================================
# Docker Update Functions
# =============================================================================

docker_update() {
    print_header "Update Docker"

    if ! vm_exists; then
        log_error "VM does not exist"
        return 1
    fi

    local vm_status
    vm_status=$(vm_get_status)

    if [[ "$vm_status" != "RUNNING" ]]; then
        log_error "VM is not running (status: $vm_status)"
        return 1
    fi

    local current_version
    current_version=$(docker_get_version)
    log_info "Current Docker version: $current_version"

    log_warn "Updating Docker will restart the Docker service"
    log_warn "Running containers (including n8n) will be temporarily stopped"

    if ! confirm "Proceed with Docker update?"; then
        log_info "Update cancelled"
        return 0
    fi

    print_step "Updating Docker..."

    # Update Docker packages
    local update_cmd="sudo apt-get update && sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin"

    if ! vm_run_command "$update_cmd" 2>&1; then
        log_error "Failed to update Docker"
        return 1
    fi

    # Restart Docker service
    print_step "Restarting Docker service..."
    vm_run_command "sudo systemctl restart docker" 2>&1

    # Wait a moment for Docker to start
    sleep 5

    # Verify update
    local new_version
    new_version=$(docker_get_version)

    log_success "Docker updated successfully"
    echo "  Previous version: $current_version"
    echo "  New version:      $new_version"

    # Check if n8n container needs to be restarted
    if vm_run_command "docker ps -a --filter name=n8n --format '{{.Names}}'" 2>/dev/null | grep -q "n8n"; then
        print_step "Restarting n8n container..."
        vm_run_command "docker start n8n" 2>/dev/null || true
    fi
}

# =============================================================================
# Docker Container Management
# =============================================================================

docker_list_containers() {
    vm_run_command "docker ps -a --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'" 2>/dev/null
}

docker_container_logs() {
    local container_name="$1"
    local follow="${2:-false}"

    if [[ "$follow" == "true" || "$follow" == "-f" ]]; then
        vm_run_command "docker logs -f $container_name" 2>&1
    else
        vm_run_command "docker logs --tail 100 $container_name" 2>&1
    fi
}

docker_container_restart() {
    local container_name="$1"
    log_info "Restarting container: $container_name"
    vm_run_command "docker restart $container_name" 2>&1
}

docker_container_stop() {
    local container_name="$1"
    log_info "Stopping container: $container_name"
    vm_run_command "docker stop $container_name" 2>&1
}

docker_container_start() {
    local container_name="$1"
    log_info "Starting container: $container_name"
    vm_run_command "docker start $container_name" 2>&1
}

docker_container_remove() {
    local container_name="$1"
    log_info "Removing container: $container_name"
    vm_run_command "docker rm -f $container_name" 2>&1
}

# =============================================================================
# Docker Image Management
# =============================================================================

docker_pull_image() {
    local image="$1"
    log_info "Pulling Docker image: $image"
    vm_run_command "docker pull $image" 2>&1
}

docker_list_images() {
    vm_run_command "docker images --format 'table {{.Repository}}\t{{.Tag}}\t{{.Size}}\t{{.CreatedAt}}'" 2>/dev/null
}

docker_prune() {
    log_info "Cleaning up unused Docker resources..."

    if ! confirm "This will remove unused containers, networks, and images. Continue?"; then
        return 0
    fi

    vm_run_command "docker system prune -f" 2>&1
    log_success "Docker cleanup complete"
}

# =============================================================================
# Docker Compose Functions
# =============================================================================

docker_compose_up() {
    local compose_file="$1"
    local env_file="${2:-}"

    local cmd="cd /opt/n8n && docker compose"

    if [[ -n "$env_file" ]]; then
        cmd+=" --env-file $env_file"
    fi

    cmd+=" -f $compose_file up -d"

    vm_run_command "$cmd" 2>&1
}

docker_compose_down() {
    local compose_file="${1:-docker-compose.yml}"

    vm_run_command "cd /opt/n8n && docker compose -f $compose_file down" 2>&1
}

docker_compose_restart() {
    local compose_file="${1:-docker-compose.yml}"

    vm_run_command "cd /opt/n8n && docker compose -f $compose_file restart" 2>&1
}

docker_compose_logs() {
    local compose_file="${1:-docker-compose.yml}"
    local follow="${2:-false}"

    local cmd="cd /opt/n8n && docker compose -f $compose_file logs"

    if [[ "$follow" == "true" || "$follow" == "-f" ]]; then
        cmd+=" -f"
    else
        cmd+=" --tail 100"
    fi

    vm_run_command "$cmd" 2>&1
}
