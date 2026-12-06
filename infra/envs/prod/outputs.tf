output "resource_group_name" {
  value = module.platform.resource_group_name
}

output "aks_name" {
  value = module.platform.aks_name
}

output "acr_name" {
  value = module.platform.acr_name
}

output "acr_login_server" {
  value = module.platform.acr_login_server
}

output "key_vault_name" {
  value = module.platform.key_vault_name
}

output "appinsights_secret_name" {
  value = module.platform.appinsights_secret_name
}

output "log_analytics_workspace_name" {
  value = module.platform.log_analytics_workspace_name
}

output "storage_account_name" {
  value = module.platform.storage_account_name
}
