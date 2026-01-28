# =============================================================================
# AKS Module - Azure Kubernetes Service
# =============================================================================

# Get current Azure AD tenant
data "azurerm_client_config" "current" {}

# -----------------------------------------------------------------------------
# User Assigned Identity for AKS
# -----------------------------------------------------------------------------

resource "azurerm_user_assigned_identity" "aks" {
  name                = "${var.resource_prefix}-aks-identity"
  location            = var.location
  resource_group_name = var.resource_group_name

  tags = var.tags

  lifecycle {
    ignore_changes = [tags["ENV"]]
  }
}

# -----------------------------------------------------------------------------
# Log Analytics Workspace for AKS Monitoring
# -----------------------------------------------------------------------------

resource "azurerm_log_analytics_workspace" "aks" {
  name                = "${var.resource_prefix}-aks-logs"
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "PerGB2018"
  retention_in_days   = 30

  tags = var.tags

  lifecycle {
    ignore_changes = [tags["ENV"]]
  }
}

# -----------------------------------------------------------------------------
# AKS Cluster
# -----------------------------------------------------------------------------

resource "azurerm_kubernetes_cluster" "main" {
  name                = "${var.resource_prefix}-aks"
  location            = var.location
  resource_group_name = var.resource_group_name
  node_resource_group = "${var.resource_prefix}-aks-nodes-rg"
  dns_prefix          = var.resource_prefix
  kubernetes_version  = var.kubernetes_version

  # Use User Assigned Identity
  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.aks.id]
  }

  # Default node pool with auto-scaling
  default_node_pool {
    name            = "system"
    vm_size         = var.node_vm_size
    os_disk_size_gb = var.os_disk_size_gb
    os_disk_type    = "Managed"
    vnet_subnet_id  = var.vnet_subnet_id
    pod_subnet_id   = var.pod_subnet_id

    # Auto-scaling configuration
    auto_scaling_enabled = true
    node_count           = var.node_count
    min_count            = var.min_node_count
    max_count            = var.max_node_count

    # Node labels and taints
    node_labels = {
      "nodepool" = "system"
    }

    # Availability zones for HA
    zones = ["1", "2", "3"]

    # Upgrade settings
    upgrade_settings {
      max_surge = "33%"
    }

    tags = var.tags
  }

  # Network configuration - Azure CNI
  network_profile {
    network_plugin    = "azure"
    network_policy    = "azure"
    load_balancer_sku = "standard"
    outbound_type     = "loadBalancer"

    # DNS service IP (must be within service CIDR)
    service_cidr   = "172.16.0.0/16"
    dns_service_ip = "172.16.0.10"
  }

  # Azure AD integration for RBAC
  azure_active_directory_role_based_access_control {
    tenant_id          = data.azurerm_client_config.current.tenant_id
    azure_rbac_enabled = true
  }

  # Enable container insights via Azure Monitor
  monitor_metrics {
    annotations_allowed = null
    labels_allowed      = null
  }

  # Security settings
  api_server_access_profile {
    authorized_ip_ranges                = [] # Empty = allow all, configure for production
    virtual_network_integration_enabled = false
  }

  # Automatic upgrades
  automatic_upgrade_channel = "patch"

  # Maintenance window
  maintenance_window {
    allowed {
      day   = "Sunday"
      hours = [0, 1, 2, 3, 4]
    }
  }

  # Key Vault secrets provider
  key_vault_secrets_provider {
    secret_rotation_enabled  = true
    secret_rotation_interval = "2m"
  }

  # Workload identity
  workload_identity_enabled = true
  oidc_issuer_enabled       = true

  # Local account disabled for security (use Azure AD)
  local_account_disabled = false # Set to true in production with Azure AD

  tags = var.tags

  lifecycle {
    ignore_changes = [
      default_node_pool[0].node_count, # Ignore changes from autoscaler
      tags["ENV"],
    ]
  }
}

# -----------------------------------------------------------------------------
# Additional Node Pool for Application Workloads
# -----------------------------------------------------------------------------

resource "azurerm_kubernetes_cluster_node_pool" "app" {
  name                  = "app"
  kubernetes_cluster_id = azurerm_kubernetes_cluster.main.id
  vm_size               = var.node_vm_size
  os_disk_size_gb       = var.os_disk_size_gb
  vnet_subnet_id        = var.vnet_subnet_id
  pod_subnet_id         = var.pod_subnet_id

  # Auto-scaling
  auto_scaling_enabled = true
  node_count           = var.node_count
  min_count            = var.min_node_count
  max_count            = var.max_node_count

  # Node labels for pod scheduling
  node_labels = {
    "nodepool" = "app"
    "workload" = "application"
  }

  # Availability zones
  zones = ["1", "2", "3"]

  # Upgrade settings
  upgrade_settings {
    max_surge = "33%"
  }

  tags = var.tags

  lifecycle {
    ignore_changes = [node_count, tags["ENV"]]
  }
}

# -----------------------------------------------------------------------------
# Role Assignments
# -----------------------------------------------------------------------------

# Allow AKS to pull images from ACR
# resource "azurerm_role_assignment" "aks_acr_pull" {
#   count                = var.enable_acr_pull ? 1 : 0
#   scope                = var.acr_id
#   role_definition_name = "AcrPull"
#   principal_id         = azurerm_kubernetes_cluster.main.kubelet_identity[0].object_id
# }

# Allow AKS to manage network resources
# resource "azurerm_role_assignment" "aks_network_contributor" {
#   scope                = var.vnet_subnet_id
#   role_definition_name = "Network Contributor"
#   principal_id         = azurerm_user_assigned_identity.aks.principal_id
# }
