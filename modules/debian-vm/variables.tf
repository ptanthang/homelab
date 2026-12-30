# --- Identity / sizing -------------------------------------------------------

variable "name" {
  description = "VM name, also used as guest hostname (RFC 1123 label)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$", var.name))
    error_message = "name must be a lowercase hostname label: a-z, 0-9, '-', max 63 chars, no leading/trailing '-'."
  }
}

variable "vm_id" {
  description = "Proxmox VM id."
  type        = number
}

variable "cores" {
  description = "vCPU cores."
  type        = number
  default     = 2
}

variable "memory" {
  description = "Memory in MB."
  type        = number
  default     = 2048
}

variable "disk_size" {
  description = "Root disk size in GB (must be >= image size)."
  type        = number
  default     = 20
}

variable "tags" {
  description = "Proxmox tags."
  type        = list(string)
  default     = []
}

variable "cpu_type" {
  description = "QEMU CPU type."
  type        = string
  default     = "host"
}

variable "on_boot" {
  description = "Start the VM when the node boots."
  type        = bool
  default     = true
}

# --- Placement / storage -------------------------------------------------------

variable "node_name" {
  description = "Proxmox node."
  type        = string
}

variable "vm_datastore_id" {
  description = "Datastore for the VM disk and cloud-init drive."
  type        = string
}

variable "snippets_datastore_id" {
  description = "Datastore with 'snippets' content for the user-data file."
  type        = string
}

variable "image_file_id" {
  description = "Image volume id (content type import) to import as root disk."
  type        = string
}

# --- Network -------------------------------------------------------------------

variable "network_bridge" {
  description = "Bridge for the NIC."
  type        = string
  default     = "vmbr0"
}

variable "ip" {
  description = "'dhcp' or IPv4 CIDR, e.g. 192.168.1.50/24."
  type        = string
  default     = "dhcp"

  validation {
    condition     = var.ip == "dhcp" || can(cidrnetmask(var.ip))
    error_message = "ip must be 'dhcp' or an IPv4 CIDR like 192.168.1.50/24."
  }
}

variable "gateway" {
  description = "IPv4 gateway, only with a static ip."
  type        = string
  default     = null
}

variable "dns_servers" {
  description = "DNS servers. Empty = DHCP / Proxmox defaults."
  type        = list(string)
  default     = []
}

variable "dns_domain" {
  description = "Optional DNS search domain."
  type        = string
  default     = null
}

# --- Cloud-init ----------------------------------------------------------------

variable "username" {
  description = "Login user created by cloud-init (sudo NOPASSWD, SSH keys only)."
  type        = string

  validation {
    condition     = can(regex("^[a-z_][a-z0-9_-]{0,31}$", var.username))
    error_message = "username must match ^[a-z_][a-z0-9_-]{0,31}$."
  }
}

variable "ssh_public_keys" {
  description = "SSH public keys for username."
  type        = list(string)
}

variable "timezone" {
  description = "Guest timezone."
  type        = string
  default     = "Etc/UTC"
}

variable "package_upgrade" {
  description = "Run apt upgrade on first boot."
  type        = bool
  default     = true
}
