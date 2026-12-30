# homelab - Debian 13 VMs on Proxmox

Terraform that downloads the official Debian 13 (trixie) cloud image to a Proxmox VE node and creates VMs from it (2 by default), configured with cloud-init. Uses the [bpg/proxmox](https://registry.terraform.io/providers/bpg/proxmox/latest) provider (`~> 0.127.0`).

## Contents

- [What it creates](#what-it-creates)
- [Prerequisites](#prerequisites)
- [Naming convention](#naming-convention)
- [Configuration](#configuration)
- [Usage](#usage)
- [Adding a third VM](#adding-a-third-vm)
- [Troubleshooting](#troubleshooting)

## What it creates

```text
 cloud.debian.org                    Proxmox node (var.node_name)
 debian-13-generic-amd64.raw  ---->  files_datastore_id (e.g. "local")
                                       |- import/debian-13-generic-amd64.raw  (downloaded once)
                                       |- snippets/lab-runner-01-user-data.yaml
                                       |- snippets/lab-core-01-user-data.yaml
                                       |
                                       v  disk import (import_from)
                                     vm_datastore_id (e.g. "local-lvm")
                                       |- lab-runner-01: scsi0 disk + cloud-init drive
                                       |- lab-core-01:   scsi0 disk + cloud-init drive
```

- `module.debian_13_image` (`modules/debian-image`) - the image, downloaded by the node itself, shared by all VMs.
- `module.vm["<key>"]` (`modules/debian-vm`), one per entry of `var.vms`:
  - a cloud-init user-data snippet (`cloud-init/user-data.yaml.tftpl`): hostname (+ fqdn if `dns_domain` is set), per-VM service user with sudo NOPASSWD and SSH keys (no passwords), timezone, apt update (+ optional upgrade), installs and starts `qemu-guest-agent`.
  - the VM: q35, CPU type `host`, virtio-scsi-single, disk with discard + iothread + ssd, serial console (`serial0`), guest agent on, started on create, `on_boot` configurable. IP via DHCP or static CIDR.
- Output `vms`: per VM `hostname`, `username`, `vm_id`, `ipv4` (from the guest agent) and a ready `ssh` command.

Layout:

```text
.
|- versions.tf                  Terraform + provider version pins
|- provider.tf                  provider config (API token + SSH block)
|- variables.tf                 root inputs (incl. the vms map)
|- main.tf                      module calls: image once, vm for_each
|- outputs.tf                   vms output
|- terraform.tfvars.example     example non-secret values
|- scripts/proxmox-setup.sh     Proxmox-side setup (user, role, token, storage)
`- modules/
   |- debian-image/             proxmox_download_file (content type import)
   |  |- main.tf  variables.tf  outputs.tf (file_id)  versions.tf
   `- debian-vm/                one VM + its cloud-init snippet
      |- main.tf                proxmox_virtual_environment_vm
      |- cloud-init.tf          proxmox_virtual_environment_file (snippets)
      |- cloud-init/user-data.yaml.tftpl
      |- variables.tf  outputs.tf (name, vm_id, ipv4_addresses)  versions.tf
```

Root `versions.tf` pins the provider (`~> 0.127.0`); modules only require `>= 0.127.0`.

## Prerequisites

### Proxmox VE version

Target: PVE 9.3.1. Requires **PVE 8.4 or newer**: the image is stored under the `import` content type (`<files_datastore>:import/debian-13-generic-amd64.raw`) and attached with `disk.import_from`, the method the bpg docs recommend for uncompressed cloud images. This goes through the API only (no SSH).

Older PVE would need `content_type = "iso"`, an `.img` file name and `disk.file_id` instead (not implemented).

### Proxmox setup script (user, role, token, storage)

`scripts/proxmox-setup.sh` does the whole Proxmox-side setup. It is idempotent, so it is safe to re-run:

1. Enables `snippets` + `import` content on the files storage, keeping the content types already there.
2. Creates role `TerraformVM` with the exact privilege list in the script. On a re-run it resets the role to that list. Privileges unknown to your PVE version are skipped (e.g. `VM.Monitor` on PVE 9).
3. Creates user `terraform@pve` and the ACL `/` -> `TerraformVM`.
4. Creates API token `terraform@pve!provider` (`privsep=0`) and prints the `proxmox_api_token = ...` line **once**. An existing token is kept unless `ROTATE_TOKEN=1`.

Run it from your laptop (nothing needs to be copied to the node):

```sh
ssh root@<pve-ip> 'bash -s' < scripts/proxmox-setup.sh

# other storage / rotate the token
ssh root@<pve-ip> 'PVE_STORAGE=local ROTATE_TOKEN=1 bash -s' < scripts/proxmox-setup.sh
```

Settings (env vars): `TF_USER` (`terraform@pve`), `TF_ROLE` (`TerraformVM`), `TF_TOKEN` (`provider`), `PVE_STORAGE` (`local`, = `files_datastore_id`), `ROTATE_TOKEN` (`0`).

Paste the printed line into `credentials.auto.tfvars`. If an apply fails with `403 Permission check failed (<path>, <privilege>)`, add the privilege to `PRIVS` in the script and re-run it.

`vm_datastore_id` (e.g. `local-lvm`) needs `Disk image` content (default).

### SSH access for the provider

Snippet upload is not possible through the API, so the provider also connects to the node over SSH:

- `ssh { agent = true, username = var.proxmox_ssh_username }` in `provider.tf`; keys come from your local `ssh-agent` (`ssh-add -l` must list a key accepted by the node).
- The user needs write access to the snippets directory (e.g. `/var/lib/vz/snippets`). Simplest is `root` (default). A non-root user needs sudo/permissions, see the [bpg SSH docs](https://registry.terraform.io/providers/bpg/proxmox/latest/docs#ssh-connection).
- The node SSH address is resolved via the API. If that resolves wrongly, set `proxmox_ssh_node_address`.

#### Add your public key to the node (one time)

A fresh Proxmox install allows `root` SSH login with the root password (the one set during install, same as web UI `root@pam`). Use it once to install your key.

No key yet? Create one: `ssh-keygen -t ed25519`.

Option A - from your machine:

```sh
ssh-copy-id -i ~/.ssh/id_ed25519.pub root@<pve-ip>
```

Option B - via the web UI (if password SSH login is disabled):

1. Copy the key locally: `pbcopy < ~/.ssh/id_ed25519.pub` (macOS) or `cat ~/.ssh/id_ed25519.pub`.
2. Web UI > select the node > `Shell`.
3. Append it on a single line:

   ```sh
   echo 'ssh-ed25519 AAAA... you@laptop' >> /root/.ssh/authorized_keys
   ```

Notes:

- On Proxmox `/root/.ssh/authorized_keys` is a symlink to `/etc/pve/priv/authorized_keys` (cluster-wide, shared by all nodes). Append, do not replace it: it also holds the node/cluster keys.
- No sshd reload is needed; keys are read on every login.

#### Load the key and test

The provider only uses `ssh-agent` and ignores `~/.ssh/config` (no `User`, `IdentityFile`, or host aliases):

```sh
ssh-add -L                                              # must list your key
ssh-add --apple-use-keychain ~/.ssh/id_ed25519          # if empty (macOS; plain `ssh-add` elsewhere)
ssh -F /dev/null -o BatchMode=yes root@<pve-ip> echo ok # must print "ok" without a password prompt
```

## Naming convention

| Item | Pattern | Example | Source |
|------|---------|---------|--------|
| Map key | `<role>` (stable identity, state address) | `runner` | key in `vms` |
| Hostname = Proxmox VM name | `<env>-<role>-<nn>` | `lab-runner-01` | `env` (default `lab`) + `role` + `index` (default 1) |
| FQDN | `<hostname>.<dns_domain>` | `lab-runner-01.lan` | only if `dns_domain` is set |
| Login user | `svc-<role>` | `svc-runner` | `username` per VM overrides it |

Rules (enforced by validations):

- hostname: lowercase, digits, hyphens, `^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$`, unique (one `role` + `index` pair per VM). <= 15 chars is preferred; a `check` block warns above that.
- username: Linux rules `^[a-z_][a-z0-9_-]{0,31}$`.
- Changing `env`, `role`, `index` or `username` of an existing VM changes the cloud-init user-data, which only runs on first boot: recreate the VM to apply it (see [Troubleshooting](#troubleshooting)).

## Configuration

### Secrets: `credentials.auto.tfvars`

Gitignored and loaded automatically. Expected variable names:

```hcl
proxmox_api_token = "terraform@pve!provider=xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
# optionally also:
# proxmox_endpoint = "https://pve.lan:8006/"
```

Alternative: `export TF_VAR_proxmox_api_token=...`.

### Non-secret values: `terraform.tfvars`

```sh
cp terraform.tfvars.example terraform.tfvars
```

Required (no default): `proxmox_endpoint`, `proxmox_api_token`, `ssh_public_keys`.

Review the defaults: `node_name` (`pve`), `vm_datastore_id` (`local-lvm`), `files_datastore_id` (`local`), `network_bridge` (`vmbr0`), `dns_servers` (`[]`), `env` (`lab`), `timezone` (`Etc/UTC`), `cpu_type` (`host`), `on_boot` (`true`).

Per-VM fields in `vms` (defaults in brackets): `vm_id`, `role`, `index` [1], `username` [`svc-<role>`], `cores` [2], `memory` MB [2048], `disk_size` GB [20], `ip` [`dhcp`, or CIDR like `192.168.1.50/24`], `gateway` [none, static only], `tags` [`[]`].

### Image checksum

`latest` changes with every Debian point release, so a checksum cannot be hardcoded. Optional verification:

```sh
curl -s https://cloud.debian.org/images/cloud/trixie/latest/SHA512SUMS | grep ' debian-13-generic-amd64.raw$'
```

Put the hash in `image_checksum`. For reproducible builds, point `image_url` at a dated directory (`https://cloud.debian.org/images/cloud/trixie/<YYYYMMDD-NNNN>/...`) and use that directory's `SHA512SUMS`. With `image_overwrite = false` (default) the downloaded image is not replaced when upstream `latest` changes.

## Usage

```sh
terraform init
terraform plan
terraform apply
terraform output vms
ssh svc-runner@<ipv4>   # or copy the `ssh` field from the output
```

Optional `~/.ssh/config` aliases (Host = hostname):

```text
Host lab-runner-01
    HostName 192.168.1.11
    User svc-runner

Host lab-core-01
    HostName 192.168.1.12
    User svc-core
```

Then `ssh lab-runner-01`.

First apply downloads ~3 GB to the node (timeout 30 min) and waits for the guest agent of each VM (up to 15 min), so it takes a few minutes.

Destroy: `terraform destroy` (VMs are force-stopped; image and snippets are deleted).

## Adding a third VM

Add an entry to `vms` in `terraform.tfvars` with a unique key, `vm_id` and `role` (+ `index` if the role already exists):

```hcl
vms = {
  runner = { vm_id = 100, role = "runner" }               # lab-runner-01, svc-runner
  core   = { vm_id = 101, role = "core" }                 # lab-core-01,   svc-core
  k8s    = {                                              # lab-k8s-01,    svc-k8s
    vm_id     = 102
    role      = "k8s"
    cores     = 4
    memory    = 8192
    disk_size = 50
    ip        = "192.168.1.53/24"
    gateway   = "192.168.1.1"
    tags      = ["k8s"]
  }
}
```

A second VM of the same role: `runner-2 = { vm_id = 103, role = "runner", index = 2 }` gives `lab-runner-02` with user `svc-runner`.

`terraform apply` creates only `module.vm["k8s"]` (VM + snippet); the image is reused. Do not rename existing keys, that recreates the VM.

## Troubleshooting

**`ipv4` output empty after first apply.** The guest agent is installed by cloud-init on first boot (after apt update/upgrade), so the provider may read the VM before it reports addresses. Run `terraform apply -refresh-only` (or `terraform refresh`) a minute later. Set `package_upgrade = false` to make the agent come up faster. If it stays empty, inside the VM check `systemctl status qemu-guest-agent` and `cloud-init status --long`.

**Apply hangs at "waiting for agent".** The agent is not running (e.g. cloud-init failed, no network for apt). Check the serial console, fix, or stop the VM from the Proxmox UI.

**Console is black / no output.** Debian cloud images write the console to `ttyS0`. The VMs have a serial device and `vga = serial0`, so use the Proxmox `Console` button (xterm.js) or `qm terminal <vm_id>` on the node. Press Enter if the screen is blank. There is no password login; use SSH or set one via `qm guest passwd` if needed.

**`snippets` / `import` content not allowed.** Run `scripts/proxmox-setup.sh` with `PVE_STORAGE=<files_datastore_id>`, see [Proxmox setup script](#proxmox-setup-script-user-role-token-storage).

**SSH errors during snippet upload** (`unable to authenticate user "root" over SSH`). Your key is not in root's `authorized_keys` or not loaded in `ssh-agent`. See [Add your public key to the node](#add-your-public-key-to-the-node-one-time) and run the test command there. Also check `proxmox_ssh_username` and `proxmox_ssh_node_address`.

**Cloud-init changes not applied.** Cloud-init runs only on first boot of an instance. Changing the template updates the snippet, but the guest only picks it up after `cloud-init clean` + reboot, or VM recreation (`terraform apply -replace='module.vm["runner"].proxmox_virtual_environment_vm.this'`).
