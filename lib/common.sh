#!/bin/bash
# common.sh - Shared utility functions for n8n orchestrator
# This file should be sourced by other scripts, not executed directly

# Strict mode
set -euo pipefail

# Get the directory where the orchestrator is installed
ORCHESTRATOR_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Default paths
CONFIG_DIR="${ORCHESTRATOR_DIR}/config"
LIB_DIR="${ORCHESTRATOR_DIR}/lib"
SCRIPTS_DIR="${ORCHESTRATOR_DIR}/scripts"
WORKFLOWS_DIR="${ORCHESTRATOR_DIR}/workflows"
LOGS_DIR="${ORCHESTRATOR_DIR}/logs"
BACKUPS_DIR="${ORCHESTRATOR_DIR}/backups"

# Default log file
LOG_FILE="${LOGS_DIR}/orchestrator.log"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color
BOLD='\033[1m'

# Current script name for logging
SCRIPT_NAME="${SCRIPT_NAME:-orchestrator}"

# =============================================================================
# Logging Functions
# =============================================================================

log_info() {
    local message="$*"
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo -e "${GREEN}[INFO]${NC} ${message}"
    echo "[${timestamp}] [INFO] [${SCRIPT_NAME}] ${message}" >> "${LOG_FILE}" 2>/dev/null || true
}

log_warn() {
    local message="$*"
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo -e "${YELLOW}[WARN]${NC} ${message}" >&2
    echo "[${timestamp}] [WARN] [${SCRIPT_NAME}] ${message}" >> "${LOG_FILE}" 2>/dev/null || true
}

log_error() {
    local message="$*"
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo -e "${RED}[ERROR]${NC} ${message}" >&2
    echo "[${timestamp}] [ERROR] [${SCRIPT_NAME}] ${message}" >> "${LOG_FILE}" 2>/dev/null || true
}

log_debug() {
    if [[ "${LOG_LEVEL:-INFO}" == "DEBUG" ]]; then
        local message="$*"
        local timestamp
        timestamp=$(date '+%Y-%m-%d %H:%M:%S')
        echo -e "${CYAN}[DEBUG]${NC} ${message}"
        echo "[${timestamp}] [DEBUG] [${SCRIPT_NAME}] ${message}" >> "${LOG_FILE}" 2>/dev/null || true
    fi
}

log_success() {
    local message="$*"
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo -e "${GREEN}${BOLD}[SUCCESS]${NC} ${message}"
    echo "[${timestamp}] [SUCCESS] [${SCRIPT_NAME}] ${message}" >> "${LOG_FILE}" 2>/dev/null || true
}

# Print a header/title
print_header() {
    local title="$1"
    echo ""
    echo -e "${BLUE}${BOLD}=== ${title} ===${NC}"
    echo ""
}

# Print a step indicator
print_step() {
    local step="$1"
    echo -e "${CYAN}→${NC} ${step}"
}

# =============================================================================
# Configuration Functions
# =============================================================================

load_config() {
    local config_file="${CONFIG_DIR}/orchestrator.conf"
    local secrets_file="${CONFIG_DIR}/secrets.conf"

    # Check if config file exists
    if [[ ! -f "$config_file" ]]; then
        log_error "Configuration file not found: $config_file"
        log_info "Please copy orchestrator.conf.example to orchestrator.conf and edit it"
        return 1
    fi

    # Source the config file
    # shellcheck source=/dev/null
    source "$config_file"
    log_debug "Loaded configuration from $config_file"

    # Source secrets file if it exists
    if [[ -f "$secrets_file" ]]; then
        # shellcheck source=/dev/null
        source "$secrets_file"
        log_debug "Loaded secrets from $secrets_file"
    else
        log_warn "Secrets file not found: $secrets_file"
        log_warn "Some features may not work without secrets configured"
    fi

    # Validate required configuration
    validate_config
}

validate_config() {
    local missing=()

    # Check required GCP settings
    [[ -z "${GCP_PROJECT_ID:-}" ]] && missing+=("GCP_PROJECT_ID")
    [[ -z "${GCP_ZONE:-}" ]] && missing+=("GCP_ZONE")

    # Check required VM settings
    [[ -z "${VM_NAME:-}" ]] && missing+=("VM_NAME")

    if [[ ${#missing[@]} -gt 0 ]]; then
        log_error "Missing required configuration values: ${missing[*]}"
        return 1
    fi

    log_debug "Configuration validation passed"
}

# =============================================================================
# Dependency Checking
# =============================================================================

check_dependency() {
    local cmd="$1"
    local name="${2:-$cmd}"

    if ! command -v "$cmd" &> /dev/null; then
        log_error "$name is not installed or not in PATH"
        return 1
    fi
    log_debug "$name found: $(command -v "$cmd")"
}

check_all_dependencies() {
    local deps=("gcloud" "jq" "curl" "ssh" "scp")
    local missing=()

    for dep in "${deps[@]}"; do
        if ! command -v "$dep" &> /dev/null; then
            missing+=("$dep")
        fi
    done

    if [[ ${#missing[@]} -gt 0 ]]; then
        log_error "Missing required dependencies: ${missing[*]}"
        log_info "Please install the missing tools and try again"
        return 1
    fi

    log_debug "All dependencies satisfied"
}

# =============================================================================
# User Interaction
# =============================================================================

confirm() {
    local prompt="${1:-Are you sure?}"
    local default="${2:-n}"

    local yn_prompt
    if [[ "$default" == "y" ]]; then
        yn_prompt="[Y/n]"
    else
        yn_prompt="[y/N]"
    fi

    echo -en "${YELLOW}${prompt} ${yn_prompt}${NC} "
    read -r response

    response="${response:-$default}"

    case "$response" in
        [yY][eE][sS]|[yY]) return 0 ;;
        *) return 1 ;;
    esac
}

prompt_input() {
    local prompt="$1"
    local default="${2:-}"
    local var_name="$3"

    if [[ -n "$default" ]]; then
        echo -en "${CYAN}${prompt}${NC} [${default}]: "
    else
        echo -en "${CYAN}${prompt}${NC}: "
    fi

    read -r input
    input="${input:-$default}"

    eval "$var_name=\"$input\""
}

prompt_password() {
    local prompt="$1"
    local var_name="$2"

    echo -en "${CYAN}${prompt}${NC}: "
    read -rs password
    echo ""

    eval "$var_name=\"$password\""
}

# =============================================================================
# File and Directory Utilities
# =============================================================================

ensure_dir() {
    local dir="$1"
    if [[ ! -d "$dir" ]]; then
        mkdir -p "$dir"
        log_debug "Created directory: $dir"
    fi
}

ensure_file_permissions() {
    local file="$1"
    local perms="${2:-600}"

    if [[ -f "$file" ]]; then
        chmod "$perms" "$file"
        log_debug "Set permissions $perms on $file"
    fi
}

# =============================================================================
# Error Handling
# =============================================================================

error_handler() {
    local exit_code=$1
    local line_number=$2
    log_error "Script failed at line ${line_number} with exit code ${exit_code}"
}

setup_error_trap() {
    trap 'error_handler $? $LINENO' ERR
}

# =============================================================================
# Utility Functions
# =============================================================================

# Check if running in a terminal
is_interactive() {
    [[ -t 0 ]]
}

# Generate a random string
generate_random_string() {
    local length="${1:-32}"
    openssl rand -hex "$((length / 2))"
}

# Wait with a spinner
wait_with_spinner() {
    local pid=$1
    local message="${2:-Waiting...}"
    local spin='-\|/'
    local i=0

    echo -n "$message "

    while kill -0 "$pid" 2>/dev/null; do
        i=$(( (i+1) % 4 ))
        printf "\r%s %s" "$message" "${spin:$i:1}"
        sleep 0.1
    done

    printf "\r%s done\n" "$message"
    wait "$pid"
}

# Format bytes to human readable
format_bytes() {
    local bytes=$1
    if [[ $bytes -lt 1024 ]]; then
        echo "${bytes}B"
    elif [[ $bytes -lt $((1024 * 1024)) ]]; then
        echo "$((bytes / 1024))KB"
    elif [[ $bytes -lt $((1024 * 1024 * 1024)) ]]; then
        echo "$((bytes / 1024 / 1024))MB"
    else
        echo "$((bytes / 1024 / 1024 / 1024))GB"
    fi
}

# Get timestamp for backups
get_timestamp() {
    date '+%Y%m%d-%H%M%S'
}

# =============================================================================
# Initialization
# =============================================================================

init_orchestrator() {
    # Ensure directories exist
    ensure_dir "$LOGS_DIR"
    ensure_dir "$BACKUPS_DIR"
    ensure_dir "$WORKFLOWS_DIR"

    # Setup error handling
    setup_error_trap

    log_debug "Orchestrator initialized"
}

# Initialize when sourced
init_orchestrator
