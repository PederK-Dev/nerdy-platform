# Prod-like environment: Standard AKS tier (uptime SLA), nodes spread over three
# availability zones, geo-redundant storage (Norway East with Norway West as pair).

terraform {
  required_version = ">= 1.11"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
    time = {
      source  = "hashicorp/time"
      version = ">= 0.12"
    }
  }

  # Remote state in Azure Storage, Entra ID login only (no storage keys).
  # Each environment has its own state file.
  backend "azurerm" {
    resource_group_name  = "rg-nerdy-tfstate"
    storage_account_name = "stnerdypedertfstate"
    container_name       = "tfstate"
    key                  = "prod.tfstate"
    use_azuread_auth     = true
  }
}

# Subscription comes from ARM_SUBSCRIPTION_ID. Locally Terraform signs in with the
# Azure CLI; in GitHub Actions with OIDC (ARM_USE_OIDC=true). No secrets in code.
provider "azurerm" {
  storage_use_azuread = true

  features {
    key_vault {
      purge_soft_delete_on_destroy    = true
      recover_soft_deleted_key_vaults = true
    }

    resource_group {
      # Application Insights creates alert rules Terraform does not manage.
      prevent_deletion_if_contains_resources = false
    }

    storage {
      data_plane_available = false
    }
  }
}

# Entra ID group object IDs, written by infra/access (identifiers, not secrets).
locals {
  groups = jsondecode(file("${path.module}/../../access/groups.json"))
}

module "platform" {
  source = "../../modules/platform"

  environment   = "prod"
  owner         = "peder"
  location      = "swedencentral"
  data_location = "norwayeast"

  address_space     = ["10.20.0.0/16"]
  aks_subnet_prefix = "10.20.0.0/22"

  aks_sku_tier   = "Standard"
  node_vm_size   = "Standard_D2s_v4"
  node_min_count = 2
  node_max_count = 3
  zones          = ["1", "2", "3"]

  acr_name                 = "acrnerdypederprod01"
  key_vault_name           = "kv-nerdy-peder-prod"
  storage_account_name     = "stnerdypederprod01"
  storage_replication_type = "GRS"

  deployer_principal_id = "e6919784-4098-4936-8c3a-206977a37090"

  # Access by Entra ID group (infra/access). No standing Kubernetes admin in prod:
  # platform admins get it just in time (jit-access workflow, approval required).
  # Developers have no prod access; their changes reach prod only through the pipeline.
  admin_principal_ids  = [local.groups["platform-admins"]]
  cluster_admin_ids    = []
  namespace_writer_ids = []
  cluster_reader_ids   = [local.groups["technical-support"]]
}
