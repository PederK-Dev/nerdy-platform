# Governance layer: Azure Policy guardrails, compliance and audit logging for the
# whole subscription.
#
# Applied by a platform owner (Owner on the subscription), never by the pipeline.
# The pipeline identity has Contributor, which cannot write policy assignments or
# exemptions, so the workloads cannot switch off the rules that govern them
# (segregation of duties). The infra workflow ignores this folder.

terraform {
  required_version = ">= 1.11"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
  }

  backend "azurerm" {
    resource_group_name  = "rg-nerdy-tfstate"
    storage_account_name = "stnerdypedertfstate"
    container_name       = "tfstate"
    key                  = "governance.tfstate"
    use_azuread_auth     = true
  }
}

# Subscription comes from ARM_SUBSCRIPTION_ID; login from the Azure CLI.
provider "azurerm" {
  storage_use_azuread = true

  features {
    resource_group {
      prevent_deletion_if_contains_resources = true
    }
  }
}

data "azurerm_subscription" "current" {}

locals {
  # GDPR: personal data (customers, drivers, shipment documents) stays in the EEA.
  # Norway East is the main data region, Norway West its pair, Sweden Central runs compute.
  allowed_locations = ["norwayeast", "norwaywest", "swedencentral"]

  # Tags every resource group must have. Resources inherit them (cost showback per
  # department and environment, and an owner to contact).
  required_tags = ["owner", "environment", "department"]

  # Tags copied from the resource group to resources that lack them.
  inherited_tags = ["owner", "environment", "department", "workload"]

  tags = {
    owner       = "peder"
    environment = "shared"
    department  = "it"
    workload    = "platform"
    managed_by  = "terraform"
  }
}

# azurerm 5.x registers no resource providers by itself. Policy compliance results and
# remediation tasks need Microsoft.PolicyInsights, which this subscription did not have.
resource "azurerm_resource_provider_registration" "policy_insights" {
  name = "Microsoft.PolicyInsights"
}
