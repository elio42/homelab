# Homelab GitOps (`doco-cd` + `OpenBao` + `Jellyfin`)

## Repository Layout
- `.doco-cd.yaml`: Root deployment manifest for `doco-cd`. Deploys `infra/volume-provisioner` and `infra/openbao`, and auto-discovers stacks inside `apps/`, `gameservers/`, and `dev/`.
- `infra/volume-provisioner/compose.yaml`: Checks `mountpoint -q /mnt/data` (mapped to `/var/mnt/data` on the host), creates the folder hierarchy on the Btrfs drive, and defines all shared `o: bind` Docker volumes (`vol_openbao_*`, `vol_jellyfin_*`, `vol_homepage_*`, `vol_upsnap_*`, `vol_immich_*`) and the `homelab` network.
- `infra/openbao/`: Runs OpenBao in persistent server mode (`http://<vm-ip>:8200/ui`) with automatic static-key unsealing (`/etc/openbao/unseal.key`).
- `apps/jellyfin/`: Runs Jellyfin attached to `vol_jellyfin_config`, `vol_jellyfin_cache`, and `vol_jellyfin_media`.
- `apps/homepage/`: Runs Homepage dashboard attached to `vol_homepage_config`, `vol_homepage_icons`, and `vol_homepage_hdd_drive`.
- `apps/upsnap/`: Runs UpSnap (host networking for LAN scan/WoL on `192.168.0.0/24`) attached to `vol_upsnap_data`.
- `apps/immich/`: Runs Immich server + machine-learning + Valkey + Postgres attached to `vol_immich_upload`, `vol_immich_db_data`, and `vol_immich_model_cache`. Version floats on `release` via `immich.env` (`IMMICH_VERSION`); `DB_PASSWORD` is fetched from OpenBao (`kv:secret:immich`).

## One-Time Host Setup (Inside uCore VM)

1. Verify your Btrfs drive (`/dev/vdb`) is mounted at `/var/mnt/data`:
   ```bash
   mountpoint /var/mnt/data
   ```
2. Generate the 32-byte static auto-unseal key for OpenBao on the boot drive:
   ```bash
   sudo mkdir -p /etc/openbao
   sudo openssl rand -out /etc/openbao/unseal.key 32
   sudo chmod 644 /etc/openbao/unseal.key
   ```
3. Create the `doco-cd` token directory and empty token file (so `doco-cd` can hot-reload the OpenBao token later without restarting):
   ```bash
   sudo mkdir -p /etc/doco-cd/secrets
   sudo touch /etc/doco-cd/secrets/openbao-token
   sudo chmod 644 /etc/doco-cd/secrets/openbao-token
   ```
4. After `doco-cd` deploys `openbao`, initialize OpenBao once:
   ```bash
   docker exec -e BAO_ADDR=http://127.0.0.1:8200 openbao bao operator init
   ```
   Copy the **Initial Root Token** (or a read-only token you create in OpenBao) into `/etc/doco-cd/secrets/openbao-token`:
   ```bash
   echo -n "YOUR_OPENBAO_TOKEN" | sudo tee /etc/doco-cd/secrets/openbao-token > /dev/null
   ```
5. Enable the KV v2 secrets engine at `secret/` and store the Immich database password:
   ```bash
   docker exec -e BAO_ADDR=http://127.0.0.1:8200 -e BAO_TOKEN="YOUR_OPENBAO_TOKEN" openbao \
     bao secrets enable -path=secret kv-v2

   docker exec -e BAO_ADDR=http://127.0.0.1:8200 -e BAO_TOKEN="YOUR_OPENBAO_TOKEN" openbao \
     bao kv put secret/immich DB_PASSWORD="YourAlphanumericPassword123"
   ```
