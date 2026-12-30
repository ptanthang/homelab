# Debian 13 cloud image, downloaded once and shared by all VMs.
module "debian_13_image" {
  source = "./modules/debian-image"

  node_name    = var.node_name
  datastore_id = var.files_datastore_id
  url          = var.image_url
  file_name    = "debian-13-generic-amd64.raw"
  checksum     = var.image_checksum
  overwrite    = var.image_overwrite
}

# Naming convention: hostname = VM name = <env>-<role>-<nn>,
# username = svc-<role> unless set per VM.
locals {
  vms = {
    for k, v in var.vms : k => merge(v, {
      hostname = format("%s-%s-%02d", var.env, v.role, v.index)
      username = coalesce(v.username, "svc-${v.role}")
    })
  }
}

# One VM (+ its cloud-init snippet) per entry in var.vms.
module "vm" {
  source   = "./modules/debian-vm"
  for_each = local.vms

  name      = each.value.hostname
  username  = each.value.username
  vm_id     = each.value.vm_id
  cores     = each.value.cores
  memory    = each.value.memory
  disk_size = each.value.disk_size
  ip        = each.value.ip
  gateway   = each.value.gateway
  tags      = each.value.tags

  node_name             = var.node_name
  vm_datastore_id       = var.vm_datastore_id
  snippets_datastore_id = var.files_datastore_id
  image_file_id         = module.debian_13_image.file_id
  network_bridge        = var.network_bridge
  dns_servers           = var.dns_servers
  dns_domain            = var.dns_domain
  cpu_type              = var.cpu_type
  on_boot               = var.on_boot

  ssh_public_keys = var.ssh_public_keys
  timezone        = var.timezone
  package_upgrade = var.package_upgrade
}

# Soft rule: hostnames <= 15 chars (NetBIOS limit, readable in prompts/UI).
check "hostname_length" {
  assert {
    condition     = alltrue([for v in values(local.vms) : length(v.hostname) <= 15])
    error_message = "Some hostnames exceed 15 chars: ${join(", ", [for v in values(local.vms) : v.hostname if length(v.hostname) > 15])}"
  }
}
