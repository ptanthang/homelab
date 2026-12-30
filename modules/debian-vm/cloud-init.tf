# Per-VM cloud-init user-data snippet. Uploaded over SSH by the provider,
# so the datastore must have "snippets" content enabled.
resource "proxmox_virtual_environment_file" "user_data" {
  node_name    = var.node_name
  datastore_id = var.snippets_datastore_id
  content_type = "snippets"

  source_raw {
    file_name = "${var.name}-user-data.yaml"
    data = templatefile("${path.module}/cloud-init/user-data.yaml.tftpl", {
      hostname        = var.name
      fqdn            = var.dns_domain == null ? "" : "${var.name}.${var.dns_domain}"
      user            = var.username
      ssh_public_keys = [for k in var.ssh_public_keys : trimspace(k)]
      timezone        = var.timezone
      package_upgrade = var.package_upgrade
    })
  }
}
