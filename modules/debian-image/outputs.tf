output "file_id" {
  description = "Volume id of the image, e.g. local:import/debian-13-generic-amd64.raw (use as disk.import_from)."
  value       = proxmox_download_file.this.id
}
