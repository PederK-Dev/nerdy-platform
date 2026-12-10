# Composition module: one booking platform environment, built from the child modules.
# envs/dev and envs/prod call this module with different settings, so both
# environments come from the same code and differ only where they are meant to.

data "azurerm_client_config" "current" {}

# Shared on-call action group, created by the governance layer (infra/governance).
data "azurerm_monitor_action_group" "oncall" {
  name                = "ag-nerdy-oncall"
  resource_group_name = "rg-nerdy-security"
}

locals {
  name = "nerdy-${var.environment}"

  # Mandatory tags. Azure Policy will require the first four (Session C).
  tags = {
    owner       = var.owner
    environment = var.environment
    workload    = "booking"
    department  = "it"
    managed_by  = "terraform"
  }

  # The pipeline identity plus the platform admins: they run Terraform, so they need
  # the Key Vault secret it writes.
  operators = concat([var.deployer_principal_id], var.admin_principal_ids)

  # The pipeline creates namespaces, so it always needs cluster admin. People only
  # where the environment allows standing admin access (dev); prod uses JIT.
  cluster_admins = concat([var.deployer_principal_id], var.cluster_admin_ids)
}

resource "azurerm_resource_group" "this" {
  name     = "rg-${local.name}"
  location = var.location
  tags     = local.tags
}

module "network" {
  source              = "../network"
  name                = local.name
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  address_space       = var.address_space
  aks_subnet_prefix   = var.aks_subnet_prefix
  tags                = local.tags
}

module "monitoring" {
  source                 = "../monitoring"
  name                   = local.name
  location               = var.location
  resource_group_name    = azurerm_resource_group.this.name
  retention_days         = var.log_retention_days
  oncall_action_group_id = data.azurerm_monitor_action_group.oncall.id
  tags                   = local.tags
}

module "registry" {
  source              = "../registry"
  acr_name            = var.acr_name
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  sku                 = var.acr_sku
  tags                = local.tags
}

module "keyvault" {
  source                        = "../keyvault"
  key_vault_name                = var.key_vault_name
  location                      = var.location
  resource_group_name           = azurerm_resource_group.this.name
  secrets_officer_principal_ids = local.operators
  appinsights_connection_string = module.monitoring.appinsights_connection_string
  tags                          = local.tags
}

module "storage" {
  source               = "../storage"
  storage_account_name = var.storage_account_name
  location             = var.data_location
  resource_group_name  = azurerm_resource_group.this.name
  replication_type     = var.storage_replication_type
  tags                 = local.tags
}

module "aks" {
  source                         = "../aks"
  name                           = local.name
  location                       = var.location
  resource_group_name            = azurerm_resource_group.this.name
  tenant_id                      = data.azurerm_client_config.current.tenant_id
  sku_tier                       = var.aks_sku_tier
  kubernetes_version             = var.kubernetes_version
  node_vm_size                   = var.node_vm_size
  node_min_count                 = var.node_min_count
  node_max_count                 = var.node_max_count
  zones                          = var.zones
  subnet_id                      = module.network.aks_subnet_id
  acr_id                         = module.registry.id
  log_analytics_workspace_id     = module.monitoring.workspace_id
  admin_group_object_ids         = var.admin_group_object_ids
  cluster_admin_principal_ids    = local.cluster_admins
  namespace_writer_principal_ids = var.namespace_writer_ids
  cluster_reader_principal_ids   = var.cluster_reader_ids
  tags                           = local.tags
}
