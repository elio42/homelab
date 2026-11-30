#!/usr/bin/env bash
set -Eeuo pipefail
shopt -s inherit_errexit 2>/dev/null || true

SCRIPT_NAME="$(basename "$0")"
BACKUP_HOST="${BACKUP_HOST:-homelab42}"
error_notified=false

log() {
    printf '[%s] [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S %Z')" "${SCRIPT_NAME}" "$*"
}

notify_gotify() {
    local title="$1"
    local message="$2"
    local priority="${3:-8}"

    if [[ -z "${GOTIFY_URL:-}" || -z "${GOTIFY_TOKEN:-}" ]]; then
        log "WARN: GOTIFY_URL or GOTIFY_TOKEN is unset; skipping Gotify notification."
        return 0
    fi

    local endpoint="${GOTIFY_URL%/}"
    if [[ "${endpoint}" != */message ]]; then
        endpoint="${endpoint}/message"
    fi

    curl -fsS --max-time 15 -X POST "${endpoint}" \
        -H "X-Gotify-Key: ${GOTIFY_TOKEN}" \
        --form-string "title=${title}" \
        --form-string "message=${message}" \
        --form-string "priority=${priority}" >/dev/null || \
        log "WARN: Failed to send Gotify notification to ${endpoint}."
}

on_error() {
    local exit_code=$?
    local line_no="${BASH_LINENO[0]:-unknown}"
    local cmd="${BASH_COMMAND:-unknown}"

    log "ERROR: line ${line_no}: ${cmd} (exit code: ${exit_code})"

    if [[ "${error_notified}" == false ]]; then
        error_notified=true
        local body
        body=$(printf -- '- Script: %s\n- Line: %s\n- Command: %s\n- Exit code: %s' \
            "${SCRIPT_NAME}" "${line_no}" "${cmd}" "${exit_code}")
        notify_gotify "Backup Error (${SCRIPT_NAME})" "${body}" 8 || true
    fi

    return "${exit_code}"
}

cleanup_runtime() {
    rm -rf /root/.ssh/* /root/.ssh/.[!.]* 2>/dev/null || true
}

trap 'on_error' ERR
trap 'cleanup_runtime' EXIT INT TERM

require_mountpoint() {
    local target="$1"
    if ! mountpoint -q "${target}"; then
        log "ERROR: ${target} is not a mountpoint; aborting to avoid backing up an unmounted directory."
        return 1
    fi
}

decode_b64_file() {
    local b64_value="$1"
    local dest="$2"
    local mode="$3"

    printf '%s' "${b64_value}" | tr -d '[:space:]' | base64 -d > "${dest}"
    chmod "${mode}" "${dest}"
}

setup_ssh() {
    : "${SSH_KEY_PINAS_B64:?SSH_KEY_PINAS_B64 must be set}"
    : "${SSH_KEY_OSN_B64:?SSH_KEY_OSN_B64 must be set}"
    : "${SSH_CONFIG_B64:?SSH_CONFIG_B64 must be set}"
    : "${SSH_KNOWN_HOSTS_B64:?SSH_KNOWN_HOSTS_B64 must be set}"

    mkdir -p /root/.ssh
    chmod 700 /root/.ssh

    decode_b64_file "${SSH_KEY_PINAS_B64}" /root/.ssh/id_pinas 600
    decode_b64_file "${SSH_KEY_OSN_B64}" /root/.ssh/id_osn 600
    if [[ -n "${SSH_KEY_OSN_PRUNE_B64:-}" ]]; then
        decode_b64_file "${SSH_KEY_OSN_PRUNE_B64}" /root/.ssh/id_osn_prune 600
    fi

    decode_b64_file "${SSH_CONFIG_B64}" /root/.ssh/config 600
    # Enforce IdentitiesOnly as a fallback so each host alias only offers its configured IdentityFile
    printf '\nHost *\n    IdentitiesOnly yes\n' >> /root/.ssh/config
    chmod 600 /root/.ssh/config

    decode_b64_file "${SSH_KNOWN_HOSTS_B64}" /root/.ssh/known_hosts 644
}

restic_backup() {
    local repo="$1"
    local password="$2"
    shift 2

    RESTIC_PASSWORD="${password}" restic -r "${repo}" --verbose backup --host "${BACKUP_HOST}" "$@"
}
