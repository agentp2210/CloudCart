# =============================================================================
# AKS Module - Outputs
# =============================================================================

output "cluster_id" {
  description = "ID of the AKS cluster"
  value       = azurerm_kubernetes_cluster.main.id
}

output "cluster_name" {
  description = "Name of the AKS cluster"
  value       = azurerm_kubernetes_cluster.main.name
}

output "node_resource_group" {
  description = "Resource group containing AKS node resources"
  value       = azurerm_kubernetes_cluster.main.node_resource_group
}

output "kube_config" {
  description = "Kubernetes configuration for the cluster"
  sensitive   = true
  value = {
    host                   = azurerm_kubernetes_cluster.main.kube_config[0].host
    client_certificate     = azurerm_kubernetes_cluster.main.kube_config[0].client_certificate
    client_key             = azurerm_kubernetes_cluster.main.kube_config[0].client_key
    cluster_ca_certificate = azurerm_kubernetes_cluster.main.kube_config[0].cluster_ca_certificate
  }
}

output "kube_config_raw" {
  description = "Raw kubeconfig for the AKS cluster"
  sensitive   = true
  value       = azurerm_kubernetes_cluster.main.kube_config_raw
}

output "cluster_identity" {
  description = "Identity of the AKS cluster"
  value = {
    principal_id = azurerm_user_assigned_identity.aks.principal_id
    tenant_id    = azurerm_user_assigned_identity.aks.tenant_id
  }
}

output "kubelet_identity" {
  description = "Kubelet identity for ACR pull"
  value = {
    object_id = azurerm_kubernetes_cluster.main.kubelet_identity[0].object_id
    client_id = azurerm_kubernetes_cluster.main.kubelet_identity[0].client_id
  }
}

output "oidc_issuer_url" {
  description = "OIDC issuer URL for workload identity"
  value       = azurerm_kubernetes_cluster.main.oidc_issuer_url
}
