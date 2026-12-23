#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ENV_FILE="${PROJECT_ROOT}/.env"
EXAMPLE_FILE="${PROJECT_ROOT}/.env.example"

FORCE=0

usage() {
  cat <<'EOF'
Usage: ./scripts/generate_env.sh [--force]

Fill .env from .env.example.

  --force    Overwrite an existing .env
  --help     Show this help

Without --force, existing values are kept and only missing keys are added.
HOST_IP, TZ and PIHOLE_PASSWORD are detected or generated when they are empty.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --force)
      FORCE=1
      shift
      ;;
    --help|-h)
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

if [[ ! -f "${EXAMPLE_FILE}" ]]; then
  echo "Missing ${EXAMPLE_FILE}" >&2
  exit 1
fi

detect_tz() {
  if [[ -n "${TZ:-}" ]]; then
    printf '%s\n' "${TZ}"
    return
  fi

  if [[ -f /etc/timezone ]]; then
    tr -d '[:space:]' < /etc/timezone
    return
  fi

  if [[ -L /etc/localtime ]]; then
    local target
    target="$(readlink /etc/localtime)"
    if [[ "${target}" == *zoneinfo/* ]]; then
      printf '%s\n' "${target##*zoneinfo/}"
      return
    fi
  fi

  if command -v timedatectl >/dev/null 2>&1; then
    timedatectl show -p Timezone --value 2>/dev/null && return
  fi

  printf '%s\n' "UTC"
}

detect_host_ip() {
  local iface ip

  if command -v ip >/dev/null 2>&1; then
    ip="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i = 1; i <= NF; i++) if ($i == "src") { print $(i + 1); exit }}')"
    if [[ -n "${ip}" ]]; then
      printf '%s\n' "${ip}"
      return
    fi
  fi

  if command -v route >/dev/null 2>&1 && command -v ipconfig >/dev/null 2>&1; then
    iface="$(route -n get default 2>/dev/null | awk '/interface:/{print $2; exit}')"
    if [[ -n "${iface}" ]]; then
      ip="$(ipconfig getifaddr "${iface}" 2>/dev/null || true)"
      if [[ -n "${ip}" ]]; then
        printf '%s\n' "${ip}"
        return
      fi
    fi
  fi

  if command -v hostname >/dev/null 2>&1; then
    ip="$(hostname -I 2>/dev/null | awk '{print $1}')"
    if [[ -n "${ip}" ]]; then
      printf '%s\n' "${ip}"
      return
    fi
  fi

  echo "Could not detect HOST_IP" >&2
  exit 1
}

generate_password() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -base64 24 | tr -d '\n'
    printf '\n'
    return
  fi

  if [[ -r /dev/urandom ]]; then
    LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 32
    printf '\n'
    return
  fi

  echo "Could not generate PIHOLE_PASSWORD" >&2
  exit 1
}

get_env_value() {
  local key="$1"
  local file="$2"
  local line

  [[ -f "${file}" ]] || return 0

  while IFS= read -r line || [[ -n "${line}" ]]; do
    [[ "${line}" =~ ^[[:space:]]*# ]] && continue
    [[ "${line}" =~ ^[[:space:]]*$ ]] && continue
    if [[ "${line}" == "${key}="* ]]; then
      printf '%s\n' "${line#*=}"
      return
    fi
  done < "${file}"
}

example_value() {
  get_env_value "$1" "${EXAMPLE_FILE}"
}

resolve_value() {
  local key="$1"
  local current=""
  local fallback=""

  if [[ "${FORCE}" -eq 0 ]]; then
    current="$(get_env_value "${key}" "${ENV_FILE}")"
  fi

  if [[ -n "${current}" ]]; then
    printf '%s\n' "${current}"
    return
  fi

  case "${key}" in
    TZ)
      detect_tz
      ;;
    HOST_IP)
      detect_host_ip
      ;;
    PIHOLE_PASSWORD)
      generate_password
      ;;
    *)
      fallback="$(example_value "${key}")"
      printf '%s\n' "${fallback}"
      ;;
  esac
}

if [[ -f "${ENV_FILE}" && "${FORCE}" -eq 0 ]]; then
  echo "Updating missing values in ${ENV_FILE}"
else
  echo "Writing ${ENV_FILE}"
fi

umask 077
tmp_file="$(mktemp "${PROJECT_ROOT}/.env.tmp.XXXXXX")"
trap 'rm -f "${tmp_file}"' EXIT

{
  echo "# Host"
  echo "TZ=$(resolve_value TZ)"
  echo "HOST_IP=$(resolve_value HOST_IP)"
  echo
  echo "# Docker network"
  echo "NETWORK_SUBNET=$(resolve_value NETWORK_SUBNET)"
  echo "PIHOLE_IPV4=$(resolve_value PIHOLE_IPV4)"
  echo "UNBOUND_IPV4=$(resolve_value UNBOUND_IPV4)"
  echo
  echo "# Published ports on HOST_IP"
  echo "PIHOLE_DNS_PORT=$(resolve_value PIHOLE_DNS_PORT)"
  echo "PIHOLE_WEB_PORT=$(resolve_value PIHOLE_WEB_PORT)"
  echo
  echo "# Unbound listen port. Must match \`port\` in data/unbound/unbound.conf"
  echo "UNBOUND_PORT=$(resolve_value UNBOUND_PORT)"
  echo
  echo "# Images"
  echo "PIHOLE_IMAGE=$(resolve_value PIHOLE_IMAGE)"
  echo "UNBOUND_IMAGE=$(resolve_value UNBOUND_IMAGE)"
  echo
  echo "# Pi-hole web UI / API password"
  echo "PIHOLE_PASSWORD=$(resolve_value PIHOLE_PASSWORD)"
} > "${tmp_file}"

mv "${tmp_file}" "${ENV_FILE}"
trap - EXIT
chmod 600 "${ENV_FILE}"

echo "Done. Review ${ENV_FILE} before starting the stack."
