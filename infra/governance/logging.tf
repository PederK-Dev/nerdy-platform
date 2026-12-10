# Central security log workspace and the subscription Activity Log.
#
# The Activity Log records every control-plane action: who created, changed or deleted
# what, role assignments, policy denials and remediation. It goes to a workspace that
# outlives the dev and prod environments, so audit evidence survives a teardown.
# Norway East, because the logs contain user names and IP addresses (personal data).

resource "azurerm_resource_group" "security" {
  name     = "rg-nerdy-security"
  location = "norwayeast"
  tags     = local.tags
}

resource "azurerm_log_analytics_workspace" "security" {
  name                         = "log-nerdy-security"
  resource_group_name          = azurerm_resource_group.security.name
  location                     = azurerm_resource_group.security.location
  sku                          = "PerGB2018"
  retention_in_days            = 90
  local_authentication_enabled = false
  tags                         = local.tags
}

resource "azurerm_monitor_diagnostic_setting" "activity_log" {
  name                       = "diag-activity-log"
  target_resource_id         = data.azurerm_subscription.current.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.security.id

  dynamic "enabled_log" {
    for_each = toset(["Administrative", "Security", "Policy", "Alert", "ServiceHealth", "ResourceHealth"])
    content {
      category = enabled_log.value
    }
  }
}
