#!/usr/bin/env bash
set -euo pipefail

SSH_PORT="22"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
BUNDLE_ENV_PATH="${SCRIPT_DIR}/.env"
BUNDLE_DOCKER_ENV_PATH="${SCRIPT_DIR}/docker.env"
BUNDLE_COMPOSE_PATH="${SCRIPT_DIR}/docker-compose.yml"
HAS_BUNDLE="0"
NODE_NAME=""
STACK_DIR_ARG=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ssh-port)
      SSH_PORT="$2"
      shift 2
      ;;
    --stack-dir)
      STACK_DIR_ARG="$2"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run this script as root." >&2
  exit 1
fi

if [[ -f "${BUNDLE_ENV_PATH}" && -f "${BUNDLE_DOCKER_ENV_PATH}" && -f "${BUNDLE_COMPOSE_PATH}" ]]; then
  HAS_BUNDLE="1"
  sed -i 's/\r$//' "${BUNDLE_ENV_PATH}" "${BUNDLE_DOCKER_ENV_PATH}" "${BUNDLE_COMPOSE_PATH}" "${SCRIPT_DIR}"/*.sh
  NODE_NAME="$(awk -F= '$1=="HIDDIFY_NODE_NAME" { print $2 }' "${BUNDLE_ENV_PATH}" | tail -n 1 | tr -d '\r')"
  if [[ -z "${NODE_NAME}" ]]; then
    echo "HIDDIFY_NODE_NAME is not set in ${BUNDLE_ENV_PATH}" >&2
    exit 1
  fi
fi

export DEBIAN_FRONTEND=noninteractive

apt-get update
apt-get install -y ca-certificates curl gnupg lsb-release openssl ufw

install -m 0755 -d /etc/apt/keyrings
if [[ ! -f /etc/apt/keyrings/docker.asc ]]; then
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
fi

ARCH="$(dpkg --print-architecture)"
CODENAME="$(. /etc/os-release && echo "$VERSION_CODENAME")"
echo "deb [arch=${ARCH} signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${CODENAME} stable" \
  > /etc/apt/sources.list.d/docker.list

apt-get update
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

systemctl enable --now docker

ufw --force reset
ufw default deny incoming
ufw default allow outgoing
ufw allow "${SSH_PORT}/tcp"
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable

echo "Bootstrap completed."
echo "Docker is installed and UFW allows ${SSH_PORT}, 80, 443."
if [[ -n "${STACK_DIR_ARG}" ]]; then
  echo "Note: --stack-dir=${STACK_DIR_ARG} is ignored. The bundle is used in place from ${SCRIPT_DIR}."
fi
if [[ "${HAS_BUNDLE}" == "1" ]]; then
  echo "Bundle is ready in place at ${SCRIPT_DIR} for node ${NODE_NAME}."
  echo "Next step:"
  echo "  cd ${SCRIPT_DIR}"
  echo "  docker compose pull"
  echo "  docker compose up -d"
  echo "  ./post-deploy-hiddify.sh --domain <fqdn>"
else
  echo "No .env, docker.env and docker-compose.yml were found next to the bootstrap script, so only host provisioning was performed."
fi
