# Identity layer: Entra ID groups per department, test users, and the
# subscription-level roles. Environment-level roles (AKS, Key Vault) are in the
# environments and use the group IDs this writes to groups.json.
#
# Applied by an identity admin (Peder), never by the pipeline: the pipeline has no
# Microsoft Graph permissions and cannot create users or change group membership.

terraform {
  required_version = ">= 1.11"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 3.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  backend "azurerm" {
    resource_group_name  = "rg-nerdy-tfstate"
    storage_account_name = "stnerdypedertfstate"
    container_name       = "tfstate"
    key                  = "access.tfstate"
    use_azuread_auth     = true
  }
}

provider "azurerm" {
  storage_use_azuread = true
  features {}
}

provider "azuread" {}

data "azurerm_subscription" "current" {}
data "azuread_client_config" "current" {}

data "azuread_domains" "initial" {
  only_initial = true
}

locals {
  domain = data.azuread_domains.initial.domains[0].domain_name
  me     = data.azuread_client_config.current.object_id

  # The eight departments and two sites from the course project. One group per
  # department (as designed in Milestone 2). Location is a user attribute, not a
  # group: no Azure permission depends on the office, so extra groups would only add
  # clutter. Each test user sits at one of the sites where the department works.
  departments = {
    management        = { name = "Management", user = "Test Manager", title = "Managing director", office = "Kongsvinger" }
    technical-support = { name = "Technical support", user = "Test Support", title = "IT support engineer", office = "Bodø" }
    design            = { name = "Design", user = "Test Designer", title = "Designer", office = "Kongsvinger" }
    hr                = { name = "HR", user = "Test HR", title = "HR adviser", office = "Bodø" }
    finance           = { name = "Finance", user = "Test Finance", title = "Controller", office = "Kongsvinger" }
    consultants       = { name = "Consultants", user = "Test Consultant", title = "Logistics consultant", office = "Bodø" }
    developers        = { name = "Developers", user = "Test Developer", title = "Software developer", office = "Bodø" }
    sales             = { name = "Sales", user = "Test Sales", title = "Account manager", office = "Kongsvinger" }
  }

  # Subscription-level roles. Everything else is scoped to an environment.
  #   Reader               see resources and monitoring data, change nothing
  #   Cost Management      see costs only (Finance: cost showback per department)
  #   AKS Cluster User     download a kubeconfig. It grants nothing inside a cluster:
  #                        Kubernetes access comes only from the AKS RBAC roles that
  #                        each environment gives (local accounts are disabled).
  subscription_roles = {
    management-reader          = { group = "management", role = "Reader" }
    finance-cost-reader        = { group = "finance", role = "Cost Management Reader" }
    support-reader             = { group = "technical-support", role = "Reader" }
    support-aks-user           = { group = "technical-support", role = "Azure Kubernetes Service Cluster User Role" }
    developers-aks-user        = { group = "developers", role = "Azure Kubernetes Service Cluster User Role" }
    platform-admins-aks-user   = { group = "platform-admins", role = "Azure Kubernetes Service Cluster User Role" }
    platform-admins-sub-reader = { group = "platform-admins", role = "Reader" }
  }
}

# Test users: one per department, created disabled. They exist to show the model
# (and to test it with "Check access"); nobody can sign in with them.
resource "random_password" "test_user" {
  for_each = local.departments
  length   = 32
  special  = true
}

resource "azuread_user" "test" {
  for_each            = local.departments
  user_principal_name = "test.${each.key}@${local.domain}"
  display_name        = "${each.value.user} (${each.value.office})"
  department          = each.value.name
  job_title           = each.value.title
  office_location     = each.value.office
  usage_location      = "NO"
  account_enabled     = false
  password            = random_password.test_user[each.key].result
}

resource "azuread_group" "department" {
  for_each                = local.departments
  display_name            = "sg-nerdy-${each.key}"
  description             = "Nerdy Logistics department: ${each.value.name} (Kongsvinger and Bodø)."
  security_enabled        = true
  prevent_duplicate_names = true

  # Peder works in Technical support as the platform engineer.
  members = concat(
    [azuread_user.test[each.key].object_id],
    each.key == "technical-support" ? [local.me] : []
  )
}

# Privileged role group: a small subset of Technical support. Standing admin in dev,
# just-in-time admin in prod.
resource "azuread_group" "platform_admins" {
  display_name            = "sg-nerdy-platform-admins"
  description             = "Platform engineers. Standing admin in dev, just-in-time admin in prod."
  security_enabled        = true
  prevent_duplicate_names = true
  members                 = [local.me]
}

locals {
  group_ids = merge(
    { for k, g in azuread_group.department : k => g.object_id },
    { platform-admins = azuread_group.platform_admins.object_id }
  )
}

resource "azurerm_role_assignment" "subscription" {
  for_each             = local.subscription_roles
  scope                = data.azurerm_subscription.current.id
  role_definition_name = each.value.role
  principal_id         = local.group_ids[each.value.group]
  principal_type       = "Group"
  description          = "Nerdy Logistics role model (infra/access): ${each.key}"
}

output "group_ids" {
  description = "Group object IDs. Saved to groups.json for the environments."
  value       = local.group_ids
}

output "test_users" {
  value = { for k, u in azuread_user.test : k => u.user_principal_name }
}
