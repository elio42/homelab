#!/usr/bin/env bash
source /usr/local/bin/common.sh

: "${CONTAINER_RESTIC_PWD:?CONTAINER_RESTIC_PWD must be set}"
: "${IMMICH_RESTIC_PWD:?IMMICH_RESTIC_PWD must be set}"
: "${REMOTE_CONTAINER_RESTIC_PWD:?REMOTE_CONTAINER_RESTIC_PWD must be set}"
: "${REMOTE_IMMICH_RESTIC_PWD:?REMOTE_IMMICH_RESTIC_PWD must be set}"

log "Starting container and Immich backup run"

require_mountpoint /backup/data
setup_ssh

CONTAINERS_DIR="/backup/data/containers"
OPENBAO_RAFT_DIR="/backup/data/containers/infra/openbao/data"
GAMESERVERS_DIR="/backup/data/gameservers"
IMMICH_MEDIA_DIR="/backup/data/media/immich"

LOCAL_CONTAINER_REPO="sftp:pinas:/Data_Backup/Container_Backup"
LOCAL_IMMICH_REPO="sftp:pinas:/Data_Backup/Immich_Backup"
REMOTE_CONTAINER_REPO="sftp:osn:/Backups/Container_Backup"
REMOTE_IMMICH_REPO="sftp:osn:/Backups/Immich_Backup"

# --- Local Pi (pinas) ---
log "Backing up containers to local Pi (${LOCAL_CONTAINER_REPO})"
restic_backup "${LOCAL_CONTAINER_REPO}" "${CONTAINER_RESTIC_PWD}" \
    --exclude "${OPENBAO_RAFT_DIR}" \
    "${CONTAINERS_DIR}"

if [[ -d "${GAMESERVERS_DIR}" ]]; then
    log "Backing up standalone gameservers directory to local Pi (${LOCAL_CONTAINER_REPO})"
    restic_backup "${LOCAL_CONTAINER_REPO}" "${CONTAINER_RESTIC_PWD}" "${GAMESERVERS_DIR}"
fi

log "Backing up Immich media to local Pi (${LOCAL_IMMICH_REPO})"
restic_backup "${LOCAL_IMMICH_REPO}" "${IMMICH_RESTIC_PWD}" "${IMMICH_MEDIA_DIR}"

# --- Offsite Pi over WireGuard (osn) ---
log "Backing up containers to remote Pi (${REMOTE_CONTAINER_REPO})"
restic_backup "${REMOTE_CONTAINER_REPO}" "${REMOTE_CONTAINER_RESTIC_PWD}" \
    --exclude "${OPENBAO_RAFT_DIR}" \
    "${CONTAINERS_DIR}"

if [[ -d "${GAMESERVERS_DIR}" ]]; then
    log "Backing up standalone gameservers directory to remote Pi (${REMOTE_CONTAINER_REPO})"
    restic_backup "${REMOTE_CONTAINER_REPO}" "${REMOTE_CONTAINER_RESTIC_PWD}" "${GAMESERVERS_DIR}"
fi

log "Backing up Immich media to remote Pi (${REMOTE_IMMICH_REPO})"
restic_backup "${REMOTE_IMMICH_REPO}" "${REMOTE_IMMICH_RESTIC_PWD}" "${IMMICH_MEDIA_DIR}"

log "Container and Immich backup run completed successfully"
