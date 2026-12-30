#!/usr/bin/env bash
# Prepare a Proxmox VE node for this Terraform repo:
#   - enable "snippets" + "import" content on the files storage
#   - create the Terraform user, role (exact privilege list) and ACL
#   - create an API token and print it once
#
# Idempotent: safe to re-run. Re-running resets the role to PRIVS below,
# keeps an existing token (set ROTATE_TOKEN=1 to replace it).
#
# Run as root ON the Proxmox node:
#   ./proxmox-setup.sh
# or from your laptop:
#   ssh root@<pve-ip> 'bash -s' < scripts/proxmox-setup.sh
#   ssh root@<pve-ip> 'ROTATE_TOKEN=1 PVE_STORAGE=local bash -s' < scripts/proxmox-setup.sh
set -euo pipefail

# --- Settings (override via environment) -----------------------------------
TF_USER="${TF_USER:-terraform@pve}"
TF_ROLE="${TF_ROLE:-TerraformVM}"
TF_TOKEN="${TF_TOKEN:-provider}"
PVE_STORAGE="${PVE_STORAGE:-local}"   # = files_datastore_id in Terraform
ROTATE_TOKEN="${ROTATE_TOKEN:-0}"

# Privileges needed by the bpg/proxmox provider for this repo.
# Names that do not exist on this PVE version are skipped with a warning
# (e.g. VM.Monitor exists only on PVE 8, VM.GuestAgent.Audit only on PVE 9).
PRIVS=(
  Datastore.Allocate
  Datastore.AllocateSpace
  Datastore.AllocateTemplate
  Datastore.Audit
  SDN.Audit
  SDN.Use
  Sys.Audit
  Sys.AccessNetwork
  VM.Allocate
  VM.Audit
  VM.Config.CDROM
  VM.Config.CPU
  VM.Config.Cloudinit
  VM.Config.Disk
  VM.Config.HWType
  VM.Config.Memory
  VM.Config.Network
  VM.Config.Options
  VM.Console
  VM.PowerMgmt
  VM.GuestAgent.Audit
  VM.Monitor
)

REQUIRED_CONTENT=(snippets import)

# --- Helpers ---------------------------------------------------------------
log()  { printf '==> %s\n' "$*"; }
warn() { printf 'WARN: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

exists() { pvesh get "$1" >/dev/null 2>&1; }

# --- Pre-flight ------------------------------------------------------------
[[ $EUID -eq 0 ]] || die "run as root"
command -v pveum >/dev/null || die "pveum not found - run this on a Proxmox VE node"
pveversion | head -n1

# --- 1. Storage content types ----------------------------------------------
log "Storage '$PVE_STORAGE': ensure content ${REQUIRED_CONTENT[*]}"
exists "/storage/$PVE_STORAGE" || die "storage '$PVE_STORAGE' not found"

current=$(pvesh get "/storage/$PVE_STORAGE" --output-format json |
  sed -n 's/.*"content":"\([^"]*\)".*/\1/p')
IFS=',' read -r -a content <<<"$current"
changed=0
for c in "${REQUIRED_CONTENT[@]}"; do
  if [[ ",$current," != *",$c,"* ]]; then
    content+=("$c")
    changed=1
  fi
done
if ((changed)); then
  merged=$(IFS=','; echo "${content[*]}")
  pvesm set "$PVE_STORAGE" --content "$merged"
  log "content: '$current' -> '$merged'"
else
  log "content already ok: $current"
fi

# --- 2. Role with exact privilege list --------------------------------------
# Administrator holds every privilege of this PVE version: use it to filter.
known=$(pvesh get /access/roles/Administrator --output-format json |
  grep -oE '"[A-Za-z]+(\.[A-Za-z]+)+"' | tr -d '"')
valid=()
for p in "${PRIVS[@]}"; do
  if grep -qxF "$p" <<<"$known"; then
    valid+=("$p")
  else
    warn "privilege '$p' not known on this PVE version, skipped"
  fi
done
# Older PVE without Sys.AccessNetwork needs Sys.Modify for download-url.
if ! grep -qxF Sys.AccessNetwork <<<"$known"; then
  valid+=(Sys.Modify)
  warn "using Sys.Modify instead of Sys.AccessNetwork"
fi
privs_csv=$(IFS=','; echo "${valid[*]}")

if exists "/access/roles/$TF_ROLE"; then
  log "Role '$TF_ROLE' exists: resetting privileges"
  pveum role modify "$TF_ROLE" --privs "$privs_csv"
else
  log "Creating role '$TF_ROLE'"
  pveum role add "$TF_ROLE" --privs "$privs_csv"
fi

# --- 3. User + ACL -------------------------------------------------------------
if exists "/access/users/$TF_USER"; then
  log "User '$TF_USER' exists"
else
  log "Creating user '$TF_USER'"
  pveum user add "$TF_USER" --comment "Terraform (bpg/proxmox)"
fi

log "ACL: / -> $TF_USER = $TF_ROLE"
pveum acl modify / --users "$TF_USER" --roles "$TF_ROLE"

# --- 4. API token ----------------------------------------------------------
token_path="/access/users/$TF_USER/token/$TF_TOKEN"
if exists "$token_path"; then
  if [[ $ROTATE_TOKEN == 1 ]]; then
    log "Rotating token '$TF_USER!$TF_TOKEN'"
    pveum user token remove "$TF_USER" "$TF_TOKEN"
  else
    log "Token '$TF_USER!$TF_TOKEN' exists, keeping it (ROTATE_TOKEN=1 to replace)"
    log "Done."
    exit 0
  fi
fi

log "Creating token '$TF_USER!$TF_TOKEN' (privsep=0: inherits user privileges)"
secret=$(pveum user token add "$TF_USER" "$TF_TOKEN" --privsep 0 \
  --comment "Terraform" --output-format json |
  sed -n 's/.*"value":"\([^"]*\)".*/\1/p')
[[ -n $secret ]] || die "could not read token secret"

cat <<EOF

Token created. It is shown ONLY ONCE. Put this in credentials.auto.tfvars:

proxmox_api_token = "${TF_USER}!${TF_TOKEN}=${secret}"

EOF
log "Done."
