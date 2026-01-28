# Backend configuration for Production environment
resource_group_name  = "cloudcart-tfstate-rg"
storage_account_name = "ewcloudcarttfstate"
container_name       = "tfstate"
key                  = "production/cloudcart.terraform.tfstate"
