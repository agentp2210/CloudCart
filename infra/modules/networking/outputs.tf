# =============================================================================
# Networking Module - Outputs
# =============================================================================

output "vnet_id" {
  description = "ID of the Virtual Network"
  value       = azurerm_virtual_network.main.id
}

output "vnet_name" {
  description = "Name of the Virtual Network"
  value       = azurerm_virtual_network.main.name
}

output "subnet_ids" {
  description = "Map of subnet names to IDs"
  value = {
    aks_nodes = azurerm_subnet.aks_nodes.id
    aks_pods  = azurerm_subnet.aks_pods.id
    appgw     = azurerm_subnet.appgw.id
  }
}

output "nsg_ids" {
  description = "Map of NSG names to IDs"
  value = {
    aks_nodes = azurerm_network_security_group.aks_nodes.id
    appgw     = azurerm_network_security_group.appgw.id
  }
}
