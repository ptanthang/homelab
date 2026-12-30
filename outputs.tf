output "vms" {
  description = "Per VM: hostname, username, vm_id, IPv4 addresses (guest agent) and a ready ssh command."
  value = {
    for k, vm in module.vm : k => {
      hostname = vm.name
      username = vm.username
      vm_id    = vm.vm_id
      ipv4     = vm.ipv4_addresses
      ssh      = length(vm.ipv4_addresses) > 0 ? "ssh ${vm.username}@${vm.ipv4_addresses[0]}" : null
    }
  }
}
