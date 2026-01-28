# =============================================================================
# Project Configuration
# =============================================================================

variable "subscription_id" {
  description = "Azure Subscription ID"
  type        = string
}

variable "project_name" {
  description = "Name of the project, used for resource naming"
  type        = string
  default     = "cloudcart"
}

variable "environment" {
  description = "Deployment environment (dev, staging, production)"
  type        = string
  default     = "production"

  validation {
    condition     = contains(["dev", "staging", "production"], var.environment)
    error_message = "Environment must be dev, staging, or production."
  }
}

variable "location" {
  description = "Azure region for resource deployment"
  type        = string
  default     = "westeurope"
}

variable "tags" {
  description = "Common tags to apply to all resources"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Networking Configuration
# =============================================================================

variable "vnet_address_space" {
  description = "Address space for the Virtual Network"
  type        = list(string)
  default     = ["10.0.0.0/16"]
}

variable "subnet_prefixes" {
  description = "Address prefixes for subnets"
  type = object({
    aks_nodes = string
    aks_pods  = string
    appgw     = string
  })
  default = {
    aks_nodes = "10.0.1.0/24"
    aks_pods  = "10.0.2.0/23"
    appgw     = "10.0.4.0/24"
  }
}

# =============================================================================
# AKS Configuration
# =============================================================================

variable "kubernetes_version" {
  description = "Kubernetes version for AKS cluster"
  type        = string
  default     = "1.28"
}

variable "aks_node_count" {
  description = "Initial number of nodes in the default node pool"
  type        = number
  default     = 2
}

variable "aks_min_node_count" {
  description = "Minimum number of nodes for auto-scaling"
  type        = number
  default     = 2
}

variable "aks_max_node_count" {
  description = "Maximum number of nodes for auto-scaling"
  type        = number
  default     = 5
}

variable "aks_node_vm_size" {
  description = "VM size for AKS nodes"
  type        = string
  default     = "Standard_D2s_v3"
}

variable "aks_os_disk_size_gb" {
  description = "OS disk size for AKS nodes in GB"
  type        = number
  default     = 50
}

# =============================================================================
# Application Configuration
# =============================================================================

variable "app_replicas" {
  description = "Number of application replicas for high availability"
  type        = number
  default     = 2

  validation {
    condition     = var.app_replicas >= 1
    error_message = "At least 1 replica required."
  }
}

variable "app_port" {
  description = "Port the application listens on"
  type        = number
  default     = 5000
}

# =============================================================================
# SSL/TLS Configuration
# =============================================================================

variable "ssl_certificate_domain" {
  description = "Domain name for the SSL certificate (e.g., cloudcart.example.com)"
  type        = string
  default     = "cloudcart.local"
}

variable "keyvault_allowed_ips" {
  description = "List of IP addresses allowed to access Key Vault (for Terraform/CI-CD)"
  type        = list(string)
  default     = []
}

# =============================================================================
# Container Registry Configuration
# =============================================================================

variable "acr_sku" {
  description = "SKU for Azure Container Registry"
  type        = string
  default     = "Standard"

  validation {
    condition     = contains(["Basic", "Standard", "Premium"], var.acr_sku)
    error_message = "ACR SKU must be Basic, Standard, or Premium."
  }
}
