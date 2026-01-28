# =============================================================================
# This configuration deploys a AKS cluster on Azure with:
# - Virtual Network with public/private subnets
# - Azure Kubernetes Service (AKS) with auto-scaling
# - Azure Container Registry (ACR)
# - Application Gateway with SSL termination
# - Azure Key Vault for secrets management
# =============================================================================

# -----------------------------------------------------------------------------
# Provider Configuration
# -----------------------------------------------------------------------------

provider "azurerm" {
  resource_provider_registrations = "none"
  subscription_id                 = var.subscription_id

  features {
    key_vault {
      purge_soft_delete_on_destroy = false
    }
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
  }
}

# -----------------------------------------------------------------------------
# Data Sources
# -----------------------------------------------------------------------------

data "azurerm_client_config" "current" {}

# -----------------------------------------------------------------------------
# Local Variables
# -----------------------------------------------------------------------------

locals {
  resource_prefix = "${var.project_name}-${var.environment}"

  common_tags = merge(var.tags, {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "Terraform"
  })
}

# -----------------------------------------------------------------------------
# Resource Group (created manually as one-time setup)
# -----------------------------------------------------------------------------

data "azurerm_resource_group" "main" {
  name = "${local.resource_prefix}-rg"
}

# -----------------------------------------------------------------------------
# Networking Module
# -----------------------------------------------------------------------------

module "networking" {
  source = "./modules/networking"

  resource_group_name = data.azurerm_resource_group.main.name
  location            = data.azurerm_resource_group.main.location
  resource_prefix     = local.resource_prefix

  vnet_address_space = var.vnet_address_space
  subnet_prefixes    = var.subnet_prefixes

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Azure Container Registry Module
# -----------------------------------------------------------------------------

module "acr" {
  source = "./modules/acr"

  resource_group_name = data.azurerm_resource_group.main.name
  location            = data.azurerm_resource_group.main.location
  resource_prefix     = local.resource_prefix

  sku = var.acr_sku

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Azure Key Vault (for SSL certificates and secrets)
# -----------------------------------------------------------------------------

resource "azurerm_key_vault" "main" {
  name                = "${replace(local.resource_prefix, "-", "")}kv"
  location            = data.azurerm_resource_group.main.location
  resource_group_name = data.azurerm_resource_group.main.name
  tenant_id           = data.azurerm_client_config.current.tenant_id
  sku_name            = "standard"

  # Enable for Azure services
  enabled_for_deployment          = true
  enabled_for_disk_encryption     = false
  enabled_for_template_deployment = true

  # Soft delete for production safety
  soft_delete_retention_days = 7
  purge_protection_enabled   = false

  # Network rules - restrict to VNet (AKS nodes + AppGW for SSL certs)
  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
    virtual_network_subnet_ids = [
      module.networking.subnet_ids["aks_nodes"],
      module.networking.subnet_ids["appgw"]
    ]
    # Allow Terraform/CI-CD IPs for management operations
    ip_rules = var.keyvault_allowed_ips
  }

  tags = local.common_tags

  lifecycle {
    ignore_changes = [tags["ENV"]]
  }
}

# Key Vault access policy for current user/service principal
resource "azurerm_key_vault_access_policy" "terraform" {
  key_vault_id = azurerm_key_vault.main.id
  tenant_id    = data.azurerm_client_config.current.tenant_id
  object_id    = data.azurerm_client_config.current.object_id

  certificate_permissions = ["Get", "List", "Create", "Import", "Delete", "Purge"]
  secret_permissions      = ["Get", "List", "Set", "Delete", "Purge"]
  key_permissions         = ["Get", "List", "Create", "Delete", "Purge"]
}

# -----------------------------------------------------------------------------
# AKS Module
# -----------------------------------------------------------------------------

module "aks" {
  source = "./modules/aks"

  resource_group_name = data.azurerm_resource_group.main.name
  location            = data.azurerm_resource_group.main.location
  resource_prefix     = local.resource_prefix

  kubernetes_version = var.kubernetes_version

  # Node pool configuration
  node_count      = var.aks_node_count
  min_node_count  = var.aks_min_node_count
  max_node_count  = var.aks_max_node_count
  node_vm_size    = var.aks_node_vm_size
  os_disk_size_gb = var.aks_os_disk_size_gb

  # Networking
  vnet_subnet_id = module.networking.subnet_ids["aks_nodes"]
  pod_subnet_id  = module.networking.subnet_ids["aks_pods"]

  # Container Registry integration
  acr_id          = module.acr.acr_id
  enable_acr_pull = true

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Application Gateway (Load Balancer with SSL Termination)
# -----------------------------------------------------------------------------

# User-assigned managed identity for Application Gateway to access Key Vault
resource "azurerm_user_assigned_identity" "appgw" {
  name                = "${local.resource_prefix}-appgw-identity"
  location            = data.azurerm_resource_group.main.location
  resource_group_name = data.azurerm_resource_group.main.name

  tags = local.common_tags

  lifecycle {
    ignore_changes = [tags["ENV"]]
  }
}

# Key Vault access policy for Application Gateway
resource "azurerm_key_vault_access_policy" "appgw" {
  key_vault_id = azurerm_key_vault.main.id
  tenant_id    = data.azurerm_client_config.current.tenant_id
  object_id    = azurerm_user_assigned_identity.appgw.principal_id

  secret_permissions      = ["Get", "List"]
  certificate_permissions = ["Get", "List"]
}

# Self-signed SSL certificate (placeholder)
resource "azurerm_key_vault_certificate" "appgw_ssl" {
  name         = "${local.resource_prefix}-ssl-cert"
  key_vault_id = azurerm_key_vault.main.id

  certificate_policy {
    issuer_parameters {
      name = "Self"
    }

    key_properties {
      exportable = true
      key_size   = 2048
      key_type   = "RSA"
      reuse_key  = true
    }

    lifetime_action {
      action {
        action_type = "AutoRenew"
      }

      trigger {
        days_before_expiry = 30
      }
    }

    secret_properties {
      content_type = "application/x-pkcs12"
    }

    x509_certificate_properties {
      # Replace with your actual domain in production
      subject            = "CN=${var.ssl_certificate_domain}"
      validity_in_months = 12

      subject_alternative_names {
        dns_names = [var.ssl_certificate_domain, "*.${var.ssl_certificate_domain}"]
      }

      key_usage = [
        "cRLSign",
        "dataEncipherment",
        "digitalSignature",
        "keyAgreement",
        "keyCertSign",
        "keyEncipherment",
      ]

      extended_key_usage = ["1.3.6.1.5.5.7.3.1"] # serverAuth
    }
  }
}

resource "azurerm_public_ip" "appgw" {
  name                = "${local.resource_prefix}-appgw-pip"
  location            = data.azurerm_resource_group.main.location
  resource_group_name = data.azurerm_resource_group.main.name
  allocation_method   = "Static"
  sku                 = "Standard"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [tags["ENV"]]
  }
}

resource "azurerm_application_gateway" "main" {
  name                = "${local.resource_prefix}-appgw"
  location            = data.azurerm_resource_group.main.location
  resource_group_name = data.azurerm_resource_group.main.name

  sku {
    name     = "Standard_v2"
    tier     = "Standard_v2"
    capacity = 2
  }

  # Associate managed identity for Key Vault access
  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.appgw.id]
  }

  gateway_ip_configuration {
    name      = "gateway-ip-config"
    subnet_id = module.networking.subnet_ids["appgw"]
  }

  # Frontend ports - HTTP and HTTPS
  frontend_port {
    name = "http-port"
    port = 80
  }

  frontend_port {
    name = "https-port"
    port = 443
  }

  frontend_ip_configuration {
    name                 = "frontend-ip"
    public_ip_address_id = azurerm_public_ip.appgw.id
  }

  # SSL Certificate from Key Vault
  ssl_certificate {
    name                = "appgw-ssl-cert"
    key_vault_secret_id = azurerm_key_vault_certificate.appgw_ssl.secret_id
  }

  # SSL Policy - use modern TLS settings
  ssl_policy {
    policy_type = "Predefined"
    policy_name = "AppGwSslPolicy20220101"
  }

  # Backend pool - will be configured to point to AKS ingress
  backend_address_pool {
    name = "aks-backend-pool"
  }

  # Backend HTTP settings with health probe
  backend_http_settings {
    name                  = "http-settings"
    cookie_based_affinity = "Disabled"
    port                  = var.app_port
    protocol              = "Http"
    request_timeout       = 30
    probe_name            = "health-probe"

    connection_draining {
      enabled           = true
      drain_timeout_sec = 30
    }
  }

  # Health probe configuration
  probe {
    name                = "health-probe"
    host                = "127.0.0.1"
    interval            = 30
    timeout             = 30
    unhealthy_threshold = 3
    protocol            = "Http"
    path                = "/health"
    port                = var.app_port

    match {
      status_code = ["200-399"]
    }
  }

  # HTTP listener (for redirect to HTTPS)
  http_listener {
    name                           = "http-listener"
    frontend_ip_configuration_name = "frontend-ip"
    frontend_port_name             = "http-port"
    protocol                       = "Http"
  }

  # HTTPS listener with SSL termination
  http_listener {
    name                           = "https-listener"
    frontend_ip_configuration_name = "frontend-ip"
    frontend_port_name             = "https-port"
    protocol                       = "Https"
    ssl_certificate_name           = "appgw-ssl-cert"
  }

  # Redirect configuration: HTTP -> HTTPS
  redirect_configuration {
    name                 = "http-to-https-redirect"
    redirect_type        = "Permanent"
    target_listener_name = "https-listener"
    include_path         = true
    include_query_string = true
  }

  # HTTP routing rule - redirects to HTTPS
  request_routing_rule {
    name                        = "http-to-https-rule"
    priority                    = 100
    rule_type                   = "Basic"
    http_listener_name          = "http-listener"
    redirect_configuration_name = "http-to-https-redirect"
  }

  # HTTPS routing rule - forwards to backend
  request_routing_rule {
    name                       = "https-rule"
    priority                   = 200
    rule_type                  = "Basic"
    http_listener_name         = "https-listener"
    backend_address_pool_name  = "aks-backend-pool"
    backend_http_settings_name = "http-settings"
  }

  tags = local.common_tags

  lifecycle {
    ignore_changes = [tags["ENV"]]
  }
}