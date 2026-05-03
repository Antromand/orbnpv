#!/usr/bin/env bash
set -euo pipefail

DOMAIN=""
SSH_PORT="22"
WAIT_SECONDS="180"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
BUNDLE_ENV_PATH="${SCRIPT_DIR}/.env"
BUNDLE_DOCKER_ENV_PATH="${SCRIPT_DIR}/docker.env"
BUNDLE_COMPOSE_PATH="${SCRIPT_DIR}/docker-compose.yml"
NODE_NAME=""

usage() {
  cat <<'EOF'
Usage: sudo ./deploy-hiddify.sh --domain <fqdn> [--ssh-port <port>] [--wait-seconds <seconds>]

Runs the full bundle deployment flow from the current directory:
- host bootstrap (Docker + UFW)
- docker compose pull
- docker compose up -d
- post-deploy finalization (docker mode, domain, certificate, admin links)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --domain)
      DOMAIN="$2"
      shift 2
      ;;
    --ssh-port)
      SSH_PORT="$2"
      shift 2
      ;;
    --wait-seconds)
      WAIT_SECONDS="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run this script as root." >&2
  exit 1
fi

if [[ -z "${DOMAIN}" ]]; then
  echo "--domain is required." >&2
  usage >&2
  exit 1
fi

if [[ ! -f "${BUNDLE_ENV_PATH}" || ! -f "${BUNDLE_DOCKER_ENV_PATH}" || ! -f "${BUNDLE_COMPOSE_PATH}" ]]; then
  echo "Run this script from a bundle directory containing .env, docker.env and docker-compose.yml." >&2
  exit 1
fi

if ! [[ "${SSH_PORT}" =~ ^[0-9]+$ ]]; then
  echo "--ssh-port must be an integer." >&2
  exit 1
fi

if ! [[ "${WAIT_SECONDS}" =~ ^[0-9]+$ ]] || [[ "${WAIT_SECONDS}" -lt 30 ]]; then
  echo "--wait-seconds must be an integer >= 30." >&2
  exit 1
fi

set -a
# shellcheck disable=SC1090
source "${BUNDLE_ENV_PATH}"
set +a

NODE_NAME="${HIDDIFY_NODE_NAME:-}"
NODE_NAME="${NODE_NAME//$'\r'/}"
if [[ -z "${NODE_NAME}" ]]; then
  echo "HIDDIFY_NODE_NAME is not set in ${BUNDLE_ENV_PATH}" >&2
  exit 1
fi

if [[ ! -f "${SCRIPT_DIR}/bootstrap-ubuntu-22.04.sh" || ! -f "${SCRIPT_DIR}/post-deploy-hiddify.sh" ]]; then
  echo "This bundle is incomplete. bootstrap-ubuntu-22.04.sh and post-deploy-hiddify.sh must be present." >&2
  exit 1
fi

cd "${SCRIPT_DIR}"

normalize_bundle_files() {
  sed -i 's/\r$//' .env docker.env docker-compose.yml ./*.sh
}

echo "Deploying node ${NODE_NAME} for domain ${DOMAIN} from ${SCRIPT_DIR}"

normalize_bundle_files
bash "${SCRIPT_DIR}/bootstrap-ubuntu-22.04.sh" --ssh-port "${SSH_PORT}"

echo "Pulling Docker images..."
docker compose pull

echo "Starting Docker stack..."
docker compose up -d

echo "Finalizing Hiddify and validating certificate..."
bash "${SCRIPT_DIR}/post-deploy-hiddify.sh" --domain "${DOMAIN}" --wait-seconds "${WAIT_SECONDS}"

echo "Deploy completed."
