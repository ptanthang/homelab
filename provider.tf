provider "proxmox" {
  endpoint  = var.proxmox_endpoint
  api_token = var.proxmox_api_token
  insecure  = var.proxmox_insecure

  # SSH is needed for features the Proxmox API does not expose,
  # i.e. uploading cloud-init snippets.
  # Keys are taken from the local ssh-agent.
  ssh {
    agent    = true
    username = var.proxmox_ssh_username

    dynamic "node" {
      for_each = var.proxmox_ssh_node_address == null ? [] : [1]
      content {
        name    = var.node_name
        address = var.proxmox_ssh_node_address
      }
    }
  }
}
