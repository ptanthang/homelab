output "name" {
  description = "VM name."
  value       = proxmox_virtual_environment_vm.this.name
}

output "vm_id" {
  description = "VM id."
  value       = proxmox_virtual_environment_vm.this.vm_id
}

output "username" {
  description = "Login user created by cloud-init."
  value       = var.username
}

output "ipv4_addresses" {
  description = "IPv4 addresses reported by the guest agent (loopback excluded)."
  value       = [for ip in flatten(proxmox_virtual_environment_vm.this.ipv4_addresses) : ip if ip != "127.0.0.1"]
}
