# n8n Orchestrator

A Bash-based CLI tool to deploy and manage [n8n](https://n8n.io) workflow automation on Google Cloud Platform.

## Features

- **Google Cloud Integration**: Authenticate and manage GCP resources via CLI
- **VM Management**: Create, start, stop, and delete VM instances
- **Automated Deployment**: One-command n8n deployment with Docker
- **Easy Updates**: Update Docker and n8n versions with simple commands
- **Workflow Management**: Create, update, and deploy workflows via n8n's REST API
- **Backup & Restore**: Protect your workflows and credentials
- **Claude Code Integration**: Design workflows interactively and deploy them directly

## Prerequisites

Before using this tool, ensure you have the following installed:

- **gcloud CLI**: [Install Google Cloud SDK](https://cloud.google.com/sdk/docs/install)
- **jq**: JSON processor (`sudo apt install jq`)
- **curl**: HTTP client (`sudo apt install curl`)
- **ssh**: OpenSSH client (usually pre-installed)

## Quick Start

### 1. Configure the Orchestrator

```bash
# Copy example configuration files
cp config/orchestrator.conf.example config/orchestrator.conf
cp config/secrets.conf.example config/secrets.conf

# Edit the configuration with your settings
# Set GCP_PROJECT_ID, GCP_ZONE, etc.
nano config/orchestrator.conf

# Generate an encryption key and set credentials
openssl rand -hex 32  # Copy this to N8N_ENCRYPTION_KEY
nano config/secrets.conf
```

### 2. Set Up Google Cloud

```bash
./orchestrator.sh setup
```

This will:
- Authenticate with Google Cloud
- Set up your project
- Enable required APIs

### 3. Create the VM

```bash
./orchestrator.sh vm create
```

This creates an e2-small VM with Docker pre-installed.

### 4. Deploy n8n

```bash
./orchestrator.sh deploy
```

n8n will be deployed and accessible at `http://<VM_IP>:5678`.

### 5. Get API Key (for workflow management)

1. Open n8n in your browser
2. Log in with credentials from `secrets.conf`
3. Go to **Settings** > **n8n API**
4. Create an API key
5. Add it to `config/secrets.conf` as `N8N_API_KEY`

## Commands Reference

### Setup & Deployment

| Command | Description |
|---------|-------------|
| `./orchestrator.sh setup` | Set up Google Cloud authentication |
| `./orchestrator.sh deploy` | Deploy n8n to the VM |
| `./orchestrator.sh status` | Show overall system status |

### VM Management

| Command | Description |
|---------|-------------|
| `./orchestrator.sh vm create` | Create a new VM instance |
| `./orchestrator.sh vm start` | Start the VM |
| `./orchestrator.sh vm stop` | Stop the VM (preserves data) |
| `./orchestrator.sh vm delete` | Delete the VM |
| `./orchestrator.sh vm ssh` | SSH into the VM |
| `./orchestrator.sh vm status` | Show VM status |

### Updates

| Command | Description |
|---------|-------------|
| `./orchestrator.sh update-n8n` | Update n8n to latest version |
| `./orchestrator.sh update-n8n 1.40.0` | Update n8n to specific version |
| `./orchestrator.sh update-docker` | Update Docker on the VM |

### Workflow Management

| Command | Description |
|---------|-------------|
| `./orchestrator.sh workflow list` | List all workflows |
| `./orchestrator.sh workflow get <id>` | Get workflow details |
| `./orchestrator.sh workflow create <file>` | Create workflow from JSON |
| `./orchestrator.sh workflow update <id> <file>` | Update existing workflow |
| `./orchestrator.sh workflow delete <id>` | Delete a workflow |
| `./orchestrator.sh workflow activate <id>` | Activate a workflow |
| `./orchestrator.sh workflow deactivate <id>` | Deactivate a workflow |
| `./orchestrator.sh workflow export <id>` | Export workflow to JSON |
| `./orchestrator.sh workflow export-all` | Export all workflows |

### Backup & Restore

| Command | Description |
|---------|-------------|
| `./orchestrator.sh backup` | Create a backup of n8n data |
| `./orchestrator.sh restore <file>` | Restore n8n from backup |

### Other

| Command | Description |
|---------|-------------|
| `./orchestrator.sh logs` | View n8n logs |
| `./orchestrator.sh logs -f` | Follow n8n logs in real-time |
| `./orchestrator.sh help` | Show help message |

## Workflow Development with Claude Code

This orchestrator is designed to work seamlessly with Claude Code for interactive workflow development.

### Typical Workflow

1. **Export an existing workflow** to use as a reference:
   ```bash
   ./orchestrator.sh workflow export 1
   ```

2. **In your Claude Code session**, describe the automation you want:
   > "I need a workflow that monitors a Google Sheet and sends a Slack message when new rows are added"

3. **Claude Code generates the workflow JSON** based on your requirements.

4. **Deploy the workflow**:
   ```bash
   ./orchestrator.sh workflow create ./workflows/sheet-to-slack.json
   ```

5. **Activate when ready**:
   ```bash
   ./orchestrator.sh workflow activate <id>
   ```

### Workflow JSON Format

n8n workflows are JSON files with this structure:

```json
{
  "name": "My Workflow",
  "nodes": [
    {
      "parameters": {},
      "id": "unique-id",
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
  }
}
```

## Configuration

### orchestrator.conf

Main configuration file with VM and n8n settings:

```bash
# Google Cloud
GCP_PROJECT_ID="your-project-id"
GCP_ZONE="us-central1-a"

# VM Settings
VM_NAME="n8n-server"
VM_MACHINE_TYPE="e2-small"
VM_DISK_SIZE="20"

# n8n Settings
N8N_VERSION="latest"
N8N_PORT="5678"
N8N_TIMEZONE="UTC"
```

### secrets.conf

Sensitive credentials (never commit this file!):

```bash
# n8n Authentication
N8N_BASIC_AUTH_USER="admin"
N8N_BASIC_AUTH_PASSWORD="your-secure-password"

# Encryption key (generate with: openssl rand -hex 32)
N8N_ENCRYPTION_KEY="your-encryption-key"

# API Key (get from n8n UI after first login)
N8N_API_KEY="your-api-key"
```

## Security Considerations

1. **Never commit secrets.conf** - It's already in `.gitignore`
2. **Use strong passwords** - Generate with `openssl rand -base64 24`
3. **Backup your encryption key** - Losing it means losing all stored credentials
4. **Restrict SSH access** - Consider limiting to specific IP ranges
5. **Consider HTTPS** - For production, add a reverse proxy with SSL

## Cost Estimation

Running this setup on Google Cloud:

| Resource | Specification | Estimated Cost |
|----------|---------------|----------------|
| VM (e2-small) | 2 vCPU, 2GB RAM | ~$15/month |
| Boot Disk | 20GB Standard | ~$1/month |
| Network | Egress | Variable |
| **Total** | | **~$16-20/month** |

**Tip**: Stop the VM when not in use to reduce costs.

## Troubleshooting

### VM won't start

```bash
# Check VM status
./orchestrator.sh vm status

# Check gcloud auth
gcloud auth list

# Verify project
gcloud config get-value project
```

### n8n not accessible

```bash
# Check container status
./orchestrator.sh vm ssh
docker ps

# Check logs
./orchestrator.sh logs

# Verify firewall rule
gcloud compute firewall-rules list
```

### Workflow API errors

```bash
# Verify API key is set
grep N8N_API_KEY config/secrets.conf

# Test API manually
curl -H "X-N8N-API-KEY: your-key" http://<VM_IP>:5678/api/v1/workflows
```

## File Structure

```
n8n-orchestrator/
├── orchestrator.sh              # Main CLI entry point
├── config/
│   ├── orchestrator.conf        # Your configuration (gitignored)
│   ├── orchestrator.conf.example
│   ├── secrets.conf             # Your secrets (gitignored)
│   └── secrets.conf.example
├── lib/
│   ├── common.sh                # Shared utilities
│   ├── gcloud.sh                # GCP functions
│   ├── vm.sh                    # VM management
│   ├── docker.sh                # Docker functions
│   ├── n8n.sh                   # n8n deployment
│   └── workflow.sh              # Workflow API
├── scripts/
│   ├── vm-startup.sh            # VM initialization
│   └── n8n-docker-compose.yml   # Docker Compose config
├── workflows/                   # Exported workflows
├── backups/                     # Backup files
├── logs/                        # Log files
├── .gitignore
└── README.md
```

## License

MIT License - Feel free to use and modify.

## Contributing

Contributions are welcome! Please feel free to submit issues and pull requests.
