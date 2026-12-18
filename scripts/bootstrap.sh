#!/bin/bash
# bootstrap.sh - EC2 user-data. Runs once as root on first boot (Amazon Linux 2023).
# Installs Docker Engine + the Compose plugin and lets ec2-user run docker.
# Output: /var/log/cloud-init-output.log on the instance; /var/log/bootstrap.done when finished.
set -euxo pipefail

dnf -y update
dnf -y install docker git
systemctl enable --now docker
usermod -aG docker ec2-user

# Docker Compose v2 plugin (not packaged for AL2023); official release binary
COMPOSE_VERSION=v2.32.4
mkdir -p /usr/local/lib/docker/cli-plugins
curl -fsSL "https://github.com/docker/compose/releases/download/${COMPOSE_VERSION}/docker-compose-linux-$(uname -m)" \
  -o /usr/local/lib/docker/cli-plugins/docker-compose
chmod +x /usr/local/lib/docker/cli-plugins/docker-compose
# Buildx is needed by "docker compose build"
BUILDX_VERSION=v0.19.3
ARCH=$(uname -m | sed 's/x86_64/amd64/;s/aarch64/arm64/')
curl -fsSL "https://github.com/docker/buildx/releases/download/${BUILDX_VERSION}/buildx-${BUILDX_VERSION}.linux-${ARCH}" \
  -o /usr/local/lib/docker/cli-plugins/docker-buildx
chmod +x /usr/local/lib/docker/cli-plugins/docker-buildx

mkdir -p /opt/campus-lab-hub && chown ec2-user:ec2-user /opt/campus-lab-hub
docker --version; docker compose version
date > /var/log/bootstrap.done
