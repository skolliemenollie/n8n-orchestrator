#!/bin/bash
# orchestrator.sh - Main entry point for n8n orchestrator
#
# Usage: ./orchestrator.sh <command> [options]
#
# Commands:
#   setup                 Set up Google Cloud authentication and project
#   vm <action>           Manage the VM (create, start, stop, delete, ssh, status)
#   deploy                Deploy n8n to the VM
#   update-n8n [version]  Update n8n to a specific version (default: latest)
#   update-docker         Update Docker on the VM
#   workflow <action>     Manage n8n workflows
#   meta <action>         Meta Cloud API operations (WhatsApp)
#   backup                Create a backup of n8n data
#   restore <file>        Restore n8n from a backup
#   logs [-f]             View n8n logs
#   status                Show overall system status
#   help                  Show this help message

set -euo pipefail

# Get the directory where this script is located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_NAME="orchestrator"

# Source common functions
source "${SCRIPT_DIR}/lib/common.sh"

# =============================================================================
# Help Functions
# =============================================================================

show_help() {
    cat << 'EOF'
n8n Orchestrator - Deploy and manage n8n on Google Cloud

Usage: ./orchestrator.sh <command> [options]

SETUP & DEPLOYMENT
  setup                 Set up Google Cloud authentication and project
  deploy                Deploy n8n to the VM
  status                Show overall system status

VM MANAGEMENT
  vm create             Create a new VM instance
  vm start              Start the VM
  vm stop               Stop the VM (preserves data)
  vm delete             Delete the VM
  vm ssh                SSH into the VM
  vm status             Show VM status

UPDATES
  update-n8n [version]  Update n8n (default: latest)
  update-docker         Update Docker on the VM

WORKFLOW MANAGEMENT
  workflow list              List all workflows
  workflow get <id>          Get workflow details
  workflow create <file>     Create workflow from JSON
  workflow update <id> <file> Update existing workflow
  workflow delete <id>       Delete a workflow
  workflow activate <id>     Activate a workflow
  workflow deactivate <id>   Deactivate a workflow
  workflow export <id>       Export workflow to JSON
  workflow export-all        Export all workflows

BACKUP & RESTORE
  backup                Create a backup of n8n data
  restore <file>        Restore n8n from a backup

META CLOUD API (WhatsApp)
  meta status           Check API connectivity and token
  meta numbers          List WhatsApp phone numbers
  meta health           Check phone number health status
  meta subscriptions    Check webhook subscriptions
  meta analytics [days] Get messaging analytics (default: 7 days)
  meta templates        List message templates
  meta template-get <name>     Get template details
  meta template-preview <name> Preview template in terminal
  meta template-export <name>  Export template to JSON
  meta template-create <file>  Create template from JSON
  meta template-delete <name>  Delete a template
  meta send-test <num>  Send a test message

OTHER
  logs [-f]             View n8n logs (-f to follow)
  help                  Show this help message

EXAMPLES
  # Initial setup
  ./orchestrator.sh setup
  ./orchestrator.sh vm create
  ./orchestrator.sh deploy

  # Daily operations
  ./orchestrator.sh status
  ./orchestrator.sh logs -f

  # Workflow management (for Claude Code integration)
  ./orchestrator.sh workflow list
  ./orchestrator.sh workflow export 1
  ./orchestrator.sh workflow create ./workflows/new-workflow.json
  ./orchestrator.sh workflow activate 1

CONFIGURATION
  Edit config/orchestrator.conf for VM and n8n settings
  Edit config/secrets.conf for credentials (keep this secure!)

For more information, see README.md
EOF
}

show_version() {
    echo "n8n Orchestrator v1.0.0"
}

# =============================================================================
# Command Handlers
# =============================================================================

cmd_setup() {
    # Source gcloud functions
    source "${LIB_DIR}/gcloud.sh"
    gcloud_init
}

cmd_vm() {
    local action="${1:-}"
    shift || true

    # Load config
    load_config

    # Source VM functions
    source "${LIB_DIR}/vm.sh"

    case "$action" in
        create)
            vm_create "$@"
            ;;
        start)
            vm_start "$@"
            ;;
        stop)
            vm_stop "$@"
            ;;
        delete)
            vm_delete "$@"
            ;;
        ssh)
            vm_ssh "$@"
            ;;
        status)
            vm_status "$@"
            ;;
        "")
            log_error "VM action required"
            echo "Usage: ./orchestrator.sh vm <create|start|stop|delete|ssh|status>"
            return 1
            ;;
        *)
            log_error "Unknown VM action: $action"
            echo "Valid actions: create, start, stop, delete, ssh, status"
            return 1
            ;;
    esac
}

cmd_deploy() {
    # Load config
    load_config

    # Source n8n functions
    source "${LIB_DIR}/n8n.sh"

    n8n_deploy "$@"
}

cmd_update_n8n() {
    # Load config
    load_config

    # Source n8n functions
    source "${LIB_DIR}/n8n.sh"

    n8n_update "$@"
}

cmd_update_docker() {
    # Load config
    load_config

    # Source docker functions
    source "${LIB_DIR}/docker.sh"

    docker_update "$@"
}

cmd_workflow() {
    local action="${1:-}"
    shift || true

    # Load config
    load_config

    # Source workflow functions
    source "${LIB_DIR}/workflow.sh"

    case "$action" in
        list)
            workflow_list "$@"
            ;;
        get)
            workflow_get "$@"
            ;;
        create)
            workflow_create "$@"
            ;;
        update)
            workflow_update "$@"
            ;;
        delete)
            workflow_delete "$@"
            ;;
        activate)
            workflow_activate "$@"
            ;;
        deactivate)
            workflow_deactivate "$@"
            ;;
        export)
            workflow_export "$@"
            ;;
        export-all)
            workflow_export_all "$@"
            ;;
        new-template)
            workflow_new_template "$@"
            ;;
        help|"")
            workflow_help
            ;;
        *)
            log_error "Unknown workflow action: $action"
            workflow_help
            return 1
            ;;
    esac
}

cmd_meta() {
    # Load config
    load_config

    # Source meta functions
    source "${LIB_DIR}/meta.sh"

    meta_main "$@"
}

cmd_backup() {
    # Load config
    load_config

    # Source n8n functions
    source "${LIB_DIR}/n8n.sh"

    n8n_backup "$@"
}

cmd_restore() {
    # Load config
    load_config

    # Source n8n functions
    source "${LIB_DIR}/n8n.sh"

    n8n_restore "$@"
}

cmd_logs() {
    # Load config
    load_config

    # Source n8n functions
    source "${LIB_DIR}/n8n.sh"

    n8n_logs "$@"
}

cmd_status() {
    # Load config (silently)
    load_config 2>/dev/null || true

    print_header "n8n Orchestrator Status"

    # Check gcloud
    source "${LIB_DIR}/gcloud.sh"

    local gcloud_account
    gcloud_account=$(gcloud_check_auth 2>/dev/null || echo "Not authenticated")
    echo "Google Cloud Account: $gcloud_account"

    local gcloud_project
    gcloud_project=$(gcloud_get_current_project 2>/dev/null || echo "Not set")
    echo "Google Cloud Project: $gcloud_project"

    echo ""

    # Check VM
    source "${LIB_DIR}/vm.sh"

    if vm_exists 2>/dev/null; then
        local vm_status
        vm_status=$(vm_get_status 2>/dev/null || echo "Unknown")
        echo "VM Status: $vm_status"

        if [[ "$vm_status" == "RUNNING" ]]; then
            local external_ip
            external_ip=$(vm_get_external_ip 2>/dev/null || echo "Unknown")
            echo "VM External IP: $external_ip"

            # Check n8n
            local n8n_port="${N8N_PORT:-5678}"
            local health_url="http://${external_ip}:${n8n_port}/healthz"

            if curl -s -o /dev/null -w "%{http_code}" "$health_url" 2>/dev/null | grep -q "200"; then
                echo "n8n Status: Running"
                echo "n8n URL: http://${external_ip}:${n8n_port}"
            else
                echo "n8n Status: Not responding"
            fi
        fi
    else
        echo "VM Status: Not created"
    fi

    echo ""

    # Check config status
    if [[ -f "${CONFIG_DIR}/orchestrator.conf" ]]; then
        echo "Config: orchestrator.conf exists"
    else
        echo "Config: orchestrator.conf MISSING"
        echo "  Run: cp config/orchestrator.conf.example config/orchestrator.conf"
    fi

    if [[ -f "${CONFIG_DIR}/secrets.conf" ]]; then
        echo "Secrets: secrets.conf exists"
    else
        echo "Secrets: secrets.conf MISSING"
        echo "  Run: cp config/secrets.conf.example config/secrets.conf"
    fi

    # Check API key
    if [[ -n "${N8N_API_KEY:-}" ]]; then
        echo "API Key: Configured"
    else
        echo "API Key: Not configured (workflow commands won't work)"
    fi
}

# =============================================================================
# Main Entry Point
# =============================================================================

main() {
    local command="${1:-}"
    shift || true

    # Check dependencies for most commands
    if [[ "$command" != "help" && "$command" != "--help" && "$command" != "-h" && "$command" != "version" && "$command" != "--version" ]]; then
        check_all_dependencies || exit 1
    fi

    case "$command" in
        setup)
            cmd_setup "$@"
            ;;
        vm)
            cmd_vm "$@"
            ;;
        deploy)
            cmd_deploy "$@"
            ;;
        update-n8n)
            cmd_update_n8n "$@"
            ;;
        update-docker)
            cmd_update_docker "$@"
            ;;
        workflow)
            cmd_workflow "$@"
            ;;
        meta)
            cmd_meta "$@"
            ;;
        backup)
            cmd_backup "$@"
            ;;
        restore)
            cmd_restore "$@"
            ;;
        logs)
            cmd_logs "$@"
            ;;
        status)
            cmd_status "$@"
            ;;
        help|--help|-h)
            show_help
            ;;
        version|--version|-v)
            show_version
            ;;
        "")
            show_help
            ;;
        *)
            log_error "Unknown command: $command"
            echo ""
            echo "Run './orchestrator.sh help' for usage information"
            exit 1
            ;;
    esac
}

# Run main function
main "$@"
