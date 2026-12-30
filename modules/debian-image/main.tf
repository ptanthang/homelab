# Debian cloud image downloaded by the Proxmox node itself.
# Stored under content type "import" (PVE >= 8.4) so VMs can attach it with
# disk.import_from through the API, without SSH.
resource "proxmox_download_file" "this" {
  node_name    = var.node_name
  datastore_id = var.datastore_id
  content_type = "import"
  url          = var.url
  file_name    = var.file_name
  overwrite    = var.overwrite

  # The raw image is ~3 GB; default timeout (600s) can be too short.
  upload_timeout = var.download_timeout

  checksum           = var.checksum
  checksum_algorithm = var.checksum == null ? null : "sha512"
}
