# Container registry. The admin user stays off: AKS pulls images with its own
# managed identity (AcrPull, assigned in the aks module), so no registry password exists.

resource "azurerm_container_registry" "this" {
  name                = var.acr_name
  resource_group_name = var.resource_group_name
  location            = var.location
  sku                 = var.sku
  admin_enabled       = false
  tags                = var.tags
}
