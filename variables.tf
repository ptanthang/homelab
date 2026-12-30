# ---------------------------------------------------------------------------
# Provider / connection
# ---------------------------------------------------------------------------

variable "proxmox_endpoint" {
  description = "Proxmox VE API endpoint, e.g. https://pve.lan:8006/"
  type        = string
}

variable "proxmox_api_token" {
  description = "Proxmox API token in the form 'user@realm!tokenid=secret'."
  type        = string
  sensitive   = true
}

variable "proxmox_insecure" {
  description = "Skip TLS verification (self-signed homelab certs)."
  type        = bool
  default     = true
}

variable "proxmox_ssh_username" {
  description = "SSH user on the Proxmox node, used by the provider for snippet upload. Key must be loaded in ssh-agent."
  type        = string
  default     = "root"
}

variable "proxmox_ssh_node_address" {
  description = "Optional SSH address of the node. Leave null to let the provider resolve it via the API."
  type        = string
  default     = null
}

# ---------------------------------------------------------------------------
# Placement / storage / network
# ---------------------------------------------------------------------------

variable "node_name" {
  description = "Proxmox node to create resources on."
  type        = string
  default     = "pve"
}

variable "vm_datastore_id" {
  description = "Datastore for VM disks and cloud-init drives."
  type        = string
  default     = "local-lvm"
}

variable "files_datastore_id" {
  description = "File-based datastore for the downloaded image and cloud-init snippets. Needs 'snippets' and 'import' content enabled."
  type        = string
  default     = "local"
}

variable "network_bridge" {
  description = "Bridge to attach VM NICs to."
  type        = string
  default     = "vmbr0"
}

variable "dns_servers" {
  description = "DNS servers passed via cloud-init. Empty list = use DHCP / Proxmox defaults."
  type        = list(string)
  default     = []
}

variable "dns_domain" {
  description = "Optional DNS search domain."
  type        = string
  default     = null
}

# ---------------------------------------------------------------------------
# Image
# ---------------------------------------------------------------------------

variable "image_url" {
  description = "URL of the Debian 13 raw cloud image."
  type        = string
  default     = "https://cloud.debian.org/images/cloud/trixie/latest/debian-13-generic-amd64.raw"
}

variable "image_checksum" {
  description = "Optional SHA512 of the image (from SHA512SUMS next to the image). null = no verification."
  type        = string
  default     = null

  validation {
    condition     = var.image_checksum == null || can(regex("^[0-9a-f]{128}$", var.image_checksum))
    error_message = "image_checksum must be a 128 char lowercase hex SHA512 or null."
  }
}

variable "image_overwrite" {
  description = "Re-download when the upstream image size changes. false keeps the 'latest' image stable."
  type        = bool
  default     = false
}

# ---------------------------------------------------------------------------
# VM common settings
# ---------------------------------------------------------------------------

variable "cpu_type" {
  description = "QEMU CPU type."
  type        = string
  default     = "host"
}

variable "on_boot" {
  description = "Start VMs when the node boots."
  type        = bool
  default     = true
}

variable "ssh_public_keys" {
  description = "SSH public keys authorized for every VM user. Password login is disabled."
  type        = list(string)

  validation {
    condition     = length(var.ssh_public_keys) > 0
    error_message = "Provide at least one SSH public key."
  }
}

variable "timezone" {
  description = "Guest timezone, e.g. Europe/Berlin."
  type        = string
  default     = "Etc/UTC"
}

# ---------------------------------------------------------------------------
# VMs
# ---------------------------------------------------------------------------

variable "env" {
  description = "Environment prefix for hostnames (<env>-<role>-<nn>)."
  type        = string
  default     = "lab"

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.env))
    error_message = "env must be lowercase letters/digits only, e.g. lab."
  }
}

variable "vms" {
  description = <<-EOT
    VMs to create. The map key is the stable identity (state address); do not rename it.
    hostname = <env>-<role>-<index as 2 digits>, username defaults to svc-<role>.
    ip is 'dhcp' or CIDR (e.g. 192.168.1.50/24); gateway only with static ip.
  EOT
  type = map(object({
    vm_id     = number
    role      = string
    index     = optional(number, 1)
    username  = optional(string)
    cores     = optional(number, 2)
    memory    = optional(number, 2048)
    disk_size = optional(number, 20)
    ip        = optional(string, "dhcp")
    gateway   = optional(string)
    tags      = optional(list(string), [])
  }))

  default = {
    runner = { vm_id = 201, role = "runner" }
    core   = { vm_id = 202, role = "core" }
  }

  validation {
    condition     = alltrue([for v in values(var.vms) : can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", v.role))])
    error_message = "vms[*].role must be lowercase letters/digits with single hyphens, e.g. runner."
  }

  validation {
    condition     = alltrue([for v in values(var.vms) : v.index >= 1 && v.index <= 99 && floor(v.index) == v.index])
    error_message = "vms[*].index must be an integer 1-99."
  }

  validation {
    condition = alltrue([
      for v in values(var.vms) :
      can(regex("^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$", format("%s-%s-%02d", var.env, v.role, v.index)))
    ])
    error_message = "Computed hostname <env>-<role>-<nn> must match ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$."
  }

  validation {
    condition     = length(distinct([for v in values(var.vms) : format("%s-%s-%02d", var.env, v.role, v.index)])) == length(var.vms)
    error_message = "Hostnames must be unique: each (role, index) pair may appear only once."
  }

  validation {
    condition = alltrue([
      for v in values(var.vms) :
      can(regex("^[a-z_][a-z0-9_-]{0,31}$", coalesce(v.username, "svc-${v.role}")))
    ])
    error_message = "vms[*].username (default svc-<role>) must match ^[a-z_][a-z0-9_-]{0,31}$."
  }

  validation {
    condition     = alltrue([for v in values(var.vms) : v.ip == "dhcp" || can(cidrnetmask(v.ip))])
    error_message = "Each vms[*].ip must be 'dhcp' or an IPv4 CIDR like 192.168.1.50/24."
  }

  validation {
    condition     = alltrue([for v in values(var.vms) : v.ip != "dhcp" || v.gateway == null])
    error_message = "vms[*].gateway must be omitted when ip = 'dhcp'."
  }

  validation {
    condition     = length(distinct([for v in values(var.vms) : v.vm_id])) == length(var.vms)
    error_message = "vms[*].vm_id values must be unique."
  }
}

variable "package_upgrade" {
  description = "Run apt upgrade on first boot (package lists are always updated). Slows first boot / guest agent availability."
  type        = bool
  default     = true
}
