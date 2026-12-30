variable "node_name" {
  description = "Proxmox node that downloads the image."
  type        = string
}

variable "datastore_id" {
  description = "File-based datastore with 'import' content enabled."
  type        = string
}

variable "url" {
  description = "Image URL."
  type        = string
}

variable "file_name" {
  description = "File name on the datastore. Must keep the .raw / .qcow2 extension so PVE knows the format."
  type        = string
}

variable "checksum" {
  description = "Optional SHA512 of the image. null = no verification."
  type        = string
  default     = null

  validation {
    condition     = var.checksum == null || can(regex("^[0-9a-f]{128}$", var.checksum))
    error_message = "checksum must be a 128 char lowercase hex SHA512 or null."
  }
}

variable "overwrite" {
  description = "Re-download when the upstream image size changes."
  type        = bool
  default     = false
}

variable "download_timeout" {
  description = "Download timeout in seconds."
  type        = number
  default     = 1800
}
