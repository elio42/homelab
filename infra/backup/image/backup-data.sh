#!/usr/bin/env bash
source /usr/local/bin/common.sh

: "${DATA_RESTIC_PWD:?DATA_RESTIC_PWD must be set}"
: "${REMOTE_DATA_RESTIC_PWD:?REMOTE_DATA_RESTIC_PWD must be set}"
: "${JELLY_RESTIC_PWD:?JELLY_RESTIC_PWD must be set}"
: "${REMOTE_CONTAINER_RESTIC_PWD:?REMOTE_CONTAINER_RESTIC_PWD must be set}"
: "${REMOTE_IMMICH_RESTIC_PWD:?REMOTE_IMMICH_RESTIC_PWD must be set}"
: "${SSH_KEY_OSN_PRUNE_B64:?SSH_KEY_OSN_PRUNE_B64 must be set}"

log "Starting bulk data, Jellyfin media, and maintenance run"

require_mountpoint /backup/data
setup_ssh

SHARED_DIR="/backup/data/shares/shared"
TEMP_DIR="${SHARED_DIR}/Temporary"
STEAM_DIR="${SHARED_DIR}/SteamLibrary"
STEAM_RBIN_DIR="${SHARED_DIR}/.recycle/SteamLibrary"
STEAM_RBIN_USER_GLOB="${SHARED_DIR}/.recycle/*/SteamLibrary"

JELLYFIN_MEDIA_DIR="/backup/data/media/jellyfin"
JELLYFIN_BACKUP_REPO="/backup/jellyfin-repo"

LOCAL_DATA_REPO="sftp:pinas:/Data_Backup/Data_Backup"
REMOTE_DATA_REPO="sftp:osn:/Backups/Data_Backup"

# --- Local Pi Shared Data ---
log "Backing up shared data to local Pi (${LOCAL_DATA_REPO})"
restic_backup "${LOCAL_DATA_REPO}" "${DATA_RESTIC_PWD}" \
    --exclude "${TEMP_DIR}" \
    "${SHARED_DIR}"

# --- Offsite Pi Shared Data ---
log "Backing up shared data to remote Pi (${REMOTE_DATA_REPO})"
restic_backup "${REMOTE_DATA_REPO}" "${REMOTE_DATA_RESTIC_PWD}" \
    --exclude "${TEMP_DIR}" \
    --exclude "${STEAM_DIR}" \
    --exclude "${STEAM_RBIN_DIR}" \
    --exclude "${STEAM_RBIN_USER_GLOB}" \
    "${SHARED_DIR}"

# --- Local Dedicated Jellyfin Backup Drive ---
log "Backing up Jellyfin media to local backup drive (${JELLYFIN_BACKUP_REPO})"
restic_backup "${JELLYFIN_BACKUP_REPO}" "${JELLY_RESTIC_PWD}" "${JELLYFIN_MEDIA_DIR}"

log "Running retention, prune, and integrity check on Jellyfin backup repository"
RESTIC_PASSWORD="${JELLY_RESTIC_PWD}" restic -r "${JELLYFIN_BACKUP_REPO}" forget \
    --keep-daily 21 \
    --keep-weekly 12 \
    --keep-monthly 24 \
    --keep-yearly 3
RESTIC_PASSWORD="${JELLY_RESTIC_PWD}" restic -r "${JELLYFIN_BACKUP_REPO}" prune
RESTIC_PASSWORD="${JELLY_RESTIC_PWD}" restic -r "${JELLYFIN_BACKUP_REPO}" check

# --- Remote Maintenance on OSN ---
log "Triggering remote Restic maintenance on osn-prune"
RESTIC_REPOS="Container_Backup Immich_Backup Data_Backup"
RESTIC_PWDS="${REMOTE_CONTAINER_RESTIC_PWD} ${REMOTE_IMMICH_RESTIC_PWD} ${REMOTE_DATA_RESTIC_PWD}"

RESTIC_REPOS="${RESTIC_REPOS}" RESTIC_PWDS="${RESTIC_PWDS}" \
    ssh -o ServerAliveInterval=60 -o SendEnv=RESTIC_REPOS -o SendEnv=RESTIC_PWDS osn-prune

log "Bulk data, Jellyfin media, and maintenance run completed successfully"
