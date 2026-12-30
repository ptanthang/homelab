resource "proxmox_virtual_environment_vm" "this" {
  name        = var.name
  vm_id       = var.vm_id
  node_name   = var.node_name
  description = "Debian 13 - managed by Terraform"
  tags        = sort(distinct(var.tags))

  machine       = "q35"
  scsi_hardware = "virtio-scsi-single"
  on_boot       = var.on_boot
  started       = true

  # Force stop on destroy so a missing/broken guest agent cannot block it.
  stop_on_destroy = true

  operating_system {
    type = "l26"
  }

  cpu {
    cores = var.cores
    type  = var.cpu_type
  }

  memory {
    dedicated = var.memory
  }

  # qemu-guest-agent is installed and started by the cloud-init snippet.
  agent {
    enabled = true
    trim    = true
  }

  disk {
    datastore_id = var.vm_datastore_id
    interface    = "scsi0"
    import_from  = var.image_file_id
    size         = var.disk_size
    file_format  = "raw"
    discard      = "on"
    iothread     = true
    ssd          = true
  }

  network_device {
    bridge = var.network_bridge
    model  = "virtio"
  }

  # Debian cloud images log to ttyS0: a serial port plus vga serial0 makes
  # the Proxmox console (xterm.js) work.
  serial_device {}

  vga {
    type = "serial0"
  }

  initialization {
    datastore_id = var.vm_datastore_id

    dynamic "dns" {
      for_each = length(var.dns_servers) > 0 || var.dns_domain != null ? [1] : []
      content {
        servers = length(var.dns_servers) > 0 ? var.dns_servers : null
        domain  = var.dns_domain
      }
    }

    ip_config {
      ipv4 {
        address = var.ip
        gateway = var.ip == "dhcp" ? null : var.gateway
      }
    }

    # User, SSH keys, hostname, packages come from the snippet
    # (user_account conflicts with user_data_file_id).
    user_data_file_id = proxmox_virtual_environment_file.user_data.id
  }
}
