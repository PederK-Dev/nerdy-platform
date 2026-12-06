output "resource_group_name" {
  value = azurerm_resource_group.this.name
}

output "aks_name" {
  value = module.aks.name
}

output "acr_name" {
  value = module.registry.name
}

output "acr_login_server" {
  value = module.registry.login_server
}

output "key_vault_name" {
  value = module.keyvault.name
}

output "appinsights_secret_name" {
  value = module.keyvault.appinsights_secret_name
}

output "log_analytics_workspace_name" {
  value = module.monitoring.workspace_name
}

output "storage_account_name" {
  value = module.storage.name
}
