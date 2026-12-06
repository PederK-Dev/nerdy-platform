output "id" {
  value = azurerm_key_vault.this.id
}

output "name" {
  value = azurerm_key_vault.this.name
}

output "appinsights_secret_name" {
  value = azurerm_key_vault_secret.appinsights.name
}
