#!/usr/bin/env bash
set -euo pipefail

DOMAIN=""
WAIT_SECONDS="180"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
BUNDLE_ENV_PATH="${SCRIPT_DIR}/.env"
BUNDLE_DOCKER_ENV_PATH="${SCRIPT_DIR}/docker.env"
BUNDLE_COMPOSE_PATH="${SCRIPT_DIR}/docker-compose.yml"
NODE_NAME=""

usage() {
  cat <<'EOF'
Usage: sudo ./post-deploy-hiddify.sh --domain <fqdn> [--wait-seconds <seconds>]

Finalizes a running Hiddify Docker stack in the current bundle directory:
- forces package_mode=docker
- sets the target domain
- runs install.sh in docker mode
- retries once with ACME state reset if the certificate is still invalid
- prints admin links
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --domain)
      DOMAIN="$2"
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

cd "${SCRIPT_DIR}"

compose_exec() {
  docker compose exec -T hiddify bash -lc "$1"
}

panel_cli() {
  local command="$1"
  compose_exec "cd /opt/hiddify-manager && source common/utils.sh && ${command}"
}

wait_for_hiddify_container() {
  local deadline=$((SECONDS + WAIT_SECONDS))
  local container_id=""

  while [[ "${SECONDS}" -lt "${deadline}" ]]; do
    container_id="$(docker compose ps -q hiddify 2>/dev/null || true)"
    if [[ -n "${container_id}" ]] && [[ "$(docker inspect -f '{{.State.Running}}' "${container_id}" 2>/dev/null || true)" == "true" ]]; then
      return 0
    fi
    sleep 3
  done

  echo "Timed out waiting for the hiddify container to start." >&2
  docker compose ps >&2 || true
  return 1
}

wait_for_panel_cli() {
  local deadline=$((SECONDS + WAIT_SECONDS))

  while [[ "${SECONDS}" -lt "${deadline}" ]]; do
    if panel_cli "hiddify-panel-cli all-configs >/dev/null" >/dev/null 2>&1; then
      return 0
    fi
    sleep 5
  done

  echo "Timed out waiting for hiddify-panel-cli to become ready." >&2
  docker compose logs --tail 120 hiddify >&2 || true
  return 1
}

set_base_settings() {
  panel_cli "hiddify-panel-cli set-setting -k package_mode -v docker >/dev/null" || return 1
  panel_cli "hiddify-panel-cli set-setting -k domain -v '${DOMAIN}' >/dev/null" || return 1
}

run_install() {
  compose_exec "cd /opt/hiddify-manager && ./install.sh docker --no-gui --no-log" || return 1
}

reset_acme_state() {
  compose_exec "rm -rf /opt/hiddify-manager/acme.sh/lib/data/* /opt/hiddify-manager/acme.sh/lib/certs/* /opt/hiddify-manager/ssl/*" || return 1
}

read_certificate_info() {
  openssl s_client -connect 127.0.0.1:443 -servername "${DOMAIN}" </dev/null 2>/dev/null \
    | openssl x509 -noout -subject -issuer -dates -ext subjectAltName 2>/dev/null || true
}

certificate_is_valid() {
  local cert_info="$1"

  if [[ -z "${cert_info}" ]]; then
    return 1
  fi

  grep -Fq "DNS:${DOMAIN}" <<<"${cert_info}" || return 1
  if grep -Eq "issuer=.*CN ?= ?${DOMAIN}([,;/ ]|$)" <<<"${cert_info}"; then
    return 1
  fi

  return 0
}

wait_for_valid_certificate() {
  local deadline=$((SECONDS + WAIT_SECONDS))
  local cert_info=""

  while [[ "${SECONDS}" -lt "${deadline}" ]]; do
    cert_info="$(read_certificate_info)"
    if certificate_is_valid "${cert_info}"; then
      printf '%s\n' "${cert_info}"
      return 0
    fi
    sleep 5
  done

  printf '%s\n' "${cert_info}"
  return 1
}

print_panel_links() {
  local links=""

  links="$(compose_exec "cd /opt/hiddify-manager && jq -r '.panel_links[]?' current.json" 2>/dev/null || true)"
  if [[ -z "${links}" ]]; then
    echo "Panel links were not found in current.json." >&2
    return 0
  fi

  echo "Panel links:"
  if grep -Fq "https://${DOMAIN}/" <<<"${links}"; then
    grep -F "https://${DOMAIN}/" <<<"${links}"
  else
    printf '%s\n' "${links}"
  fi
}

print_failure_diagnostics() {
  local cert_info=""

  echo "Certificate verification failed for ${DOMAIN}. Recent ACME log:" >&2
  compose_exec "tail -n 120 /opt/hiddify-manager/log/system/acme.log" >&2 || true
  echo "Recent hiddify service log:" >&2
  docker compose logs --tail 120 hiddify >&2 || true
  cert_info="$(read_certificate_info)"
  if [[ -n "${cert_info}" ]]; then
    echo "Current certificate info:" >&2
    printf '%s\n' "${cert_info}" >&2
  fi
}

attempt_finalize() {
  local cert_info=""

  if ! set_base_settings; then
    return 1
  fi

  if ! run_install; then
    return 1
  fi

  cert_info="$(wait_for_valid_certificate)" || {
    printf '%s\n' "${cert_info}" >&2
    return 1
  }

  echo "Certificate info:"
  printf '%s\n' "${cert_info}"
  return 0
}

wait_for_hiddify_container
wait_for_panel_cli

if ! attempt_finalize; then
  echo "Initial post-deploy attempt did not produce a valid DNS certificate. Resetting ACME state and retrying..." >&2
  reset_acme_state
  if ! attempt_finalize; then
    print_failure_diagnostics
    exit 1
  fi
fi

print_panel_links
echo "Use the admin link on https://${DOMAIN}/..., not the IP-based links."
