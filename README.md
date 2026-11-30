# Homelab Infrastructure

Declarative homelab infrastructure running on **uCore** (Fedora CoreOS), orchestrated via **doco-cd** (GitOps for Docker Compose) and **OpenBao** (secrets management with hardware TPM 2.0 auto-unseal).

---

## Architecture & Concepts

### 1. OS & GitOps Lifecycle
- **Base OS (`ucore-autorebase.butane`)**: Provisions an immutable Fedora CoreOS host that automatically rebases to signed `ublue-os/ucore:stable`, enables Cockpit and Docker, configures password-protected `sudo`, prepares `/etc/openbao` and `/etc/doco-cd/secrets`, and registers `openbao-tpm-unseal.service`.
- **Reconciliation (`.doco-cd.yaml`)**: `doco-cd` manages itself (via `SELF_UPDATE_ENABLED=true`) and deploys all other stacks from this repository in order:
  1. `infra/doco-cd`: Self-updating, version-pinned `doco-cd` stack (updated via Renovate PRs).
  2. `infra/volume-provisioner`: Verifies that the external storage pool is mounted at `/var/mnt/data` (aborting if unmounted to prevent writing to the root disk), creates the host directory structure, and registers shared `o: bind` Docker volumes and the `homelab` bridge network.
  3. `infra/openbao`: Runs OpenBao with integrated Raft storage.
  4. `infra/backup`: Scheduled one-off Restic backup jobs managed natively by `doco-cd` (`backup-containers` pauses stateful apps via `cd.doco.job.stop_services`; `backup-data` backs up shared data, Jellyfin media, and runs remote maintenance without app downtime).
  5. `apps/`, `gameservers/`, `dev/`: Auto-discovered application stacks.

### 2. TPM 2.0 Auto-Unseal & Secret Injection
- **Zero-Plaintext Unseal Key**: OpenBao uses the `static` seal mechanism pointing to `/run/openbao/unseal.key`. That key never exists on disk in plaintext—it is sealed against the motherboard's TPM 2.0 chip at `/etc/openbao/unseal.key.cred`.
- **Boot Decryption**: Before `docker.service` starts, `openbao-tpm-unseal.service` asks the TPM 2.0 module to decrypt `/etc/openbao/unseal.key.cred` into `/run/openbao/unseal.key` (`tmpfs` in RAM). On power loss, the key vanishes from memory.
- **Application Secrets**: Stacks declare `external_secrets_paths` (e.g. `kv:secret:<app>`) in their local `.doco-cd.yaml`. During deployment, `doco-cd` authenticates to OpenBao using `/etc/doco-cd/secrets/openbao-token` and injects resolved secrets into Compose environment variables.

---

## Manual Host Bootstrap (Non-Declarative Steps)

Everything else is declarative. When provisioning a new server from `ucore-autorebase.butane`, only the following hardware- and secret-bound steps must be performed manually once:

### 0. Compile Ignition (Before OS Install)
Generate a password hash locally (`mkpasswd --method=yescrypt`) and substitute it into `password_hash` in a local copy of `ucore-autorebase.butane` before transpiling to `.ign` (required for Cockpit, physical console recovery, and password-protected `sudo`). Never commit the real hash.

### 1. Mount Persistent Storage
Format/mount the main data pool at `/var/mnt/data` (and on bare metal, the dedicated Jellyfin backup drive at `/var/mnt/jellyfin-backup`) via Cockpit Storage UI at `https://<host>:9090` or `/etc/fstab`, and verify:
```bash
mountpoint /var/mnt/data
```

### 2. Generate and Seal the OpenBao Key into TPM 2.0
Generate 32 random bytes directly into `systemd-creds` so the key is bound to the host's TPM 2.0 module and decrypted into RAM:
```bash
openssl rand 32 | sudo systemd-creds encrypt \
  --with-key=tpm2 \
  --name=openbao-unseal \
  - \
  /etc/openbao/unseal.key.cred

sudo systemctl start openbao-tpm-unseal.service
```

### 3. Bootstrap `doco-cd` (One-Shot)
Create the artifact cache volume and run a one-shot bootstrap container. It deploys the pinned `infra/doco-cd` stack from Git and exits; from then on, `doco-cd` manages itself from this repository:
```bash
sudo docker volume create doco-cd-data
sudo docker run --rm \
  --security-opt label=disable \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v doco-cd-data:/data \
  -e SELF_UPDATE_ENABLED=true \
  -e POLL_CONFIG='[{url: https://github.com/elio42/homelab.git, reference: refs/heads/main}]' \
  ghcr.io/kimdre/doco-cd:latest apply-self --bootstrap
```
*(Errors from secret-backed stacks like `immich`/`samba` during this one-shot run are expected—the bootstrap container has no OpenBao connection yet, but it already deploys the real `doco-cd` container and `openbao` before exiting.)*

### 4. Initialize OpenBao & Connect `doco-cd`
Once `doco-cd` deploys the `openbao` container, initialize the vault (it will immediately auto-unseal using the TPM-backed key in `/run/openbao/unseal.key`):
```bash
sudo docker exec -e BAO_ADDR=http://127.0.0.1:8200 openbao bao operator init
```
Save the **Recovery Keys** and **Initial Root Token** in your password manager, enable the KV v2 engine, and hand the token to `doco-cd` (which hot-reloads it without a restart):
```bash
echo -n "<OPENBAO_TOKEN>" | sudo tee /etc/doco-cd/secrets/openbao-token > /dev/null

sudo docker exec -e BAO_ADDR=http://127.0.0.1:8200 -e BAO_TOKEN="<OPENBAO_TOKEN>" openbao \
  bao secrets enable -path=secret kv-v2
```

---

## Day-2 Operations

- **Adding Secrets for a Stack**:
  Create key-value pairs under `secret/<app>` via the OpenBao UI (`http://<host>:8200/ui`) or CLI (`bao kv put secret/<app> KEY=value`), and reference `path: kv:secret:<app>` in `apps/<app>/.doco-cd.yaml`.
- **Automated Backups (`infra/backup`)**:
  - **Image releases**: Push a git tag matching `backup-vX.Y.Z` (or run the *Build Backup Image* GitHub Action via `workflow_dispatch`) to publish `ghcr.io/elio42/homelab-backup:X.Y.Z`. Set the GHCR package visibility to **Public** once so `doco-cd` pulls without registry auth.
  - **OpenBao secrets (`secret/backup`)**: Seed `CONTAINER_RESTIC_PWD`, `IMMICH_RESTIC_PWD`, `DATA_RESTIC_PWD`, `REMOTE_CONTAINER_RESTIC_PWD`, `REMOTE_IMMICH_RESTIC_PWD`, `REMOTE_DATA_RESTIC_PWD`, `JELLY_RESTIC_PWD`, `GOTIFY_URL`, `GOTIFY_TOKEN`, `SSH_KEY_PINAS_B64`, `SSH_KEY_OSN_B64`, `SSH_KEY_OSN_PRUNE_B64`, `SSH_CONFIG_B64`, and `SSH_KNOWN_HOSTS_B64`. Keys are decoded into RAM `tmpfs` per run at `~/.ssh/id_pinas`, `~/.ssh/id_osn`, and `~/.ssh/id_osn_prune` (`SSH_CONFIG_B64` should point each host alias's `IdentityFile` to its matching path).
  - OpenBao's live Raft directory (`/var/mnt/data/containers/infra/openbao/data`) is explicitly excluded from file-level Restic backups.
- **Backing Up OpenBao State**:
  OpenBao uses the Raft storage backend, supporting atomic online snapshots without stopping the container:
  ```bash
  docker exec -e BAO_ADDR=http://127.0.0.1:8200 -e BAO_TOKEN="<OPENBAO_TOKEN>" openbao \
    bao operator raft snapshot save /openbao/file/backup.snap
  ```
