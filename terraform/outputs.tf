output "resource_group_name" {
  value = azurerm_resource_group.rg.name
}

output "vm_public_ip" {
  value = azurerm_public_ip.public_ip.ip_address
}

output "vm_private_ip" {
  value = azurerm_network_interface.nic.private_ip_address
}

output "ssh_command" {
  value = "ssh ${var.admin_username}@${azurerm_public_ip.public_ip.ip_address}"
}

output "runner_vm_public_ip" {
  value = azurerm_public_ip.runner_public_ip.ip_address
}

output "runner_vm_private_ip" {
  value = azurerm_network_interface.runner_nic.private_ip_address
}

output "runner_ssh_command" {
  value = "ssh ${var.runner_admin_username}@${azurerm_public_ip.runner_public_ip.ip_address}"
}