#!/bin/bash
# vm-startup.sh - VM startup script for n8n orchestrator
# This script runs automatically when the VM is created
# It installs Docker and prepares the system for n8n deployment

set -euo pipefail

LOG_FILE="/var/log/n8n-startup.log"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG_FILE"
}

log "Starting n8n VM setup..."

# =============================================================================
# System Updates
# =============================================================================

log "Updating system packages..."
export DEBIAN_FRONTEND=noninteractive

apt-get update -y
apt-get upgrade -y

# =============================================================================
# Install Prerequisites
# =============================================================================

log "Installing prerequisites..."
apt-get install -y \
    apt-transport-https \
    ca-certificates \
    curl \
    gnupg \
    lsb-release \
    jq \
    unzip

# =============================================================================
# Install Docker
# =============================================================================

log "Installing Docker..."

# Add Docker's official GPG key
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc

# Add the Docker repository
echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu \
  $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") stable" | \
  tee /etc/apt/sources.list.d/docker.list > /dev/null

# Install Docker
apt-get update -y
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

# Start and enable Docker
systemctl start docker
systemctl enable docker

# Add the default user to docker group (for non-root access)
# This assumes the user created by GCP compute
if id -u 1000 &>/dev/null; then
    DEFAULT_USER=$(getent passwd 1000 | cut -d: -f1)
    usermod -aG docker "$DEFAULT_USER"
    log "Added user '$DEFAULT_USER' to docker group"
fi

# =============================================================================
# Create n8n Directories
# =============================================================================

log "Creating n8n directories..."

N8N_DATA_DIR="/opt/n8n/data"
N8N_BACKUP_DIR="/opt/n8n/backups"

mkdir -p "$N8N_DATA_DIR"
mkdir -p "$N8N_BACKUP_DIR"

# Set permissions (n8n runs as node user with UID 1000 inside container)
chown -R 1000:1000 /opt/n8n

log "n8n directories created with correct permissions"

# =============================================================================
# Configure Firewall (iptables)
# =============================================================================

log "Configuring firewall..."

# Allow established connections
iptables -A INPUT -m state --state ESTABLISHED,RELATED -j ACCEPT

# Allow SSH
iptables -A INPUT -p tcp --dport 22 -j ACCEPT

# Allow n8n port
iptables -A INPUT -p tcp --dport 5678 -j ACCEPT

# Save iptables rules
if command -v netfilter-persistent &>/dev/null; then
    netfilter-persistent save
fi

log "Firewall configured"

# =============================================================================
# System Optimization
# =============================================================================

log "Applying system optimizations..."

# Increase file descriptor limits
cat >> /etc/security/limits.conf << EOF
* soft nofile 65535
* hard nofile 65535
EOF

# Optimize sysctl for networking
cat >> /etc/sysctl.conf << EOF
# n8n optimizations
net.core.somaxconn = 65535
net.ipv4.tcp_max_syn_backlog = 65535
vm.swappiness = 10
EOF

sysctl -p

log "System optimizations applied"

# =============================================================================
# Verify Installation
# =============================================================================

log "Verifying Docker installation..."

if docker --version; then
    log "Docker installed successfully: $(docker --version)"
else
    log "ERROR: Docker installation failed"
    exit 1
fi

if docker compose version; then
    log "Docker Compose installed successfully: $(docker compose version)"
else
    log "ERROR: Docker Compose installation failed"
    exit 1
fi

# =============================================================================
# Pull n8n Image
# =============================================================================

log "Pulling n8n Docker image (this may take a few minutes)..."

docker pull n8nio/n8n:latest

log "n8n Docker image pulled successfully"

# =============================================================================
# Complete
# =============================================================================

log "=========================================="
log "VM setup complete!"
log "Docker version: $(docker --version)"
log "Docker Compose version: $(docker compose version)"
log "n8n data directory: $N8N_DATA_DIR"
log "=========================================="

# Create a marker file to indicate setup is complete
touch /opt/n8n/.setup-complete
