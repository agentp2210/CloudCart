# =============================================================================
# Terraform Outputs
# =============================================================================

# -----------------------------------------------------------------------------
# Resource Group
# -----------------------------------------------------------------------------

output "resource_group_name" {
  description = "Name of the resource group"
  value       = data.azurerm_resource_group.main.name
}

output "resource_group_location" {
  description = "Location of the resource group"
  value       = data.azurerm_resource_group.main.location
}

# -----------------------------------------------------------------------------
# Networking
# -----------------------------------------------------------------------------

output "vnet_id" {
  description = "ID of the Virtual Network"
  value       = module.networking.vnet_id
}

output "vnet_name" {
  description = "Name of the Virtual Network"
  value       = module.networking.vnet_name
}

output "subnet_ids" {
  description = "Map of subnet names to IDs"
  value       = module.networking.subnet_ids
}

# -----------------------------------------------------------------------------
# Container Registry
# -----------------------------------------------------------------------------

output "acr_login_server" {
  description = "Login server URL for Azure Container Registry"
  value       = module.acr.acr_login_server
}

output "acr_name" {
  description = "Name of the Azure Container Registry"
  value       = module.acr.acr_name
}

# -----------------------------------------------------------------------------
# AKS
# -----------------------------------------------------------------------------

output "aks_cluster_name" {
  description = "Name of the AKS cluster"
  value       = module.aks.cluster_name
}

output "aks_cluster_id" {
  description = "ID of the AKS cluster"
  value       = module.aks.cluster_id
}

output "aks_node_resource_group" {
  description = "Resource group containing AKS node resources"
  value       = module.aks.node_resource_group
}

output "aks_cluster_identity" {
  description = "User Assigned Identity used by the AKS cluster"
  value       = module.aks.cluster_identity
}

output "aks_kubelet_identity" {
  description = "Kubelet identity used for ACR pull and node operations"
  value       = module.aks.kubelet_identity
}

output "kube_config_command" {
  description = "Command to configure kubectl"
  value       = "az aks get-credentials --resource-group ${data.azurerm_resource_group.main.name} --name ${module.aks.cluster_name}"
}

# -----------------------------------------------------------------------------
# Application Gateway / Load Balancer
# -----------------------------------------------------------------------------

output "appgw_public_ip" {
  description = "Public IP address of the Application Gateway"
  value       = azurerm_public_ip.appgw.ip_address
}

output "appgw_fqdn" {
  description = "FQDN of the Application Gateway (if DNS configured)"
  value       = azurerm_public_ip.appgw.fqdn
}

output "application_url" {
  description = "URL to access the application"
  value       = "https://${azurerm_public_ip.appgw.ip_address}"
}

# -----------------------------------------------------------------------------
# Key Vault
# -----------------------------------------------------------------------------

output "key_vault_name" {
  description = "Name of the Key Vault"
  value       = azurerm_key_vault.main.name
}

output "key_vault_uri" {
  description = "URI of the Key Vault"
  value       = azurerm_key_vault.main.vault_uri
}

# -----------------------------------------------------------------------------
# Kubernetes
# -----------------------------------------------------------------------------

output "kubernetes_namespace" {
  description = "Kubernetes namespace for the application (created by CI/CD)"
  value       = var.project_name
}

# -----------------------------------------------------------------------------
# Connection Information
# -----------------------------------------------------------------------------

output "connection_info" {
  description = "Information for connecting to the deployed infrastructure"
  value = {
    kubectl_config = "az aks get-credentials --resource-group ${data.azurerm_resource_group.main.name} --name ${module.aks.cluster_name}"
    acr_login      = "az acr login --name ${module.acr.acr_name}"
    app_url        = "https://${azurerm_public_ip.appgw.ip_address}"
    health_check   = "https://${azurerm_public_ip.appgw.ip_address}/health"
  }
}
