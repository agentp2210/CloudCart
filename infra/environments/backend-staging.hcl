# Backend configuration for Staging environment
resource_group_name  = "cloudcart-tfstate-rg"
storage_account_name = "ewcloudcarttfstate"
container_name       = "tfstate"
key                  = "staging/cloudcart.terraform.tfstate"
