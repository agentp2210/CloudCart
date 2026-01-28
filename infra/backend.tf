# Remote State Configuration with Azure Blob Storage
# State locking is automatically handled by Azure Blob Storage leases
#
# Each environment has its own state file to ensure complete isolation:
# - dev:        tfstate/dev/cloudcart.terraform.tfstate
# - staging:    tfstate/staging/cloudcart.terraform.tfstate
# - production: tfstate/production/cloudcart.terraform.tfstate

terraform {
  backend "azurerm" {
    # Values provided via backend config file:
    # terraform init -backend-config=environments/backend-<env>.hcl
    #
    # Example:
    # terraform init -backend-config=environments/backend-dev.hcl
  }
}

# =============================================================================
# Setup Instructions (One-time)
# =============================================================================
#
# 1. Create resource group for Terraform state:
#    az group create --name cloudcart-tfstate-rg --location eastus
#
# 2. Create storage account:
#    az storage account create \
#      --name cloudcarttfstate \
#      --resource-group cloudcart-tfstate-rg \
#      --sku Standard_LRS \
#      --encryption-services blob
#
# 3. Create container:
#    az storage container create \
#      --name tfstate \
#      --account-name cloudcarttfstate
#
# =============================================================================
# Usage per Environment
# =============================================================================
#
# Development:
#   terraform init -backend-config=environments/backend-dev.hcl -reconfigure
#   terraform plan -var-file=environments/dev.tfvars
#   terraform apply -var-file=environments/dev.tfvars
#
# Staging:
#   terraform init -backend-config=environments/backend-staging.hcl -reconfigure
#   terraform plan -var-file=environments/staging.tfvars
#   terraform apply -var-file=environments/staging.tfvars
#
# Production:
#   terraform init -backend-config=environments/backend-production.hcl -reconfigure
#   terraform plan -var-file=environments/production.tfvars
#   terraform apply -var-file=environments/production.tfvars
