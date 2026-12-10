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

# The people and identities that run the platform must not be able to erase its audit
# trail. Contributor (the pipeline) cannot remove a lock, so it cannot delete this
# workspace. Only an Owner can, and that removal is itself in the Activity Log.
resource "azurerm_management_lock" "security" {
  name       = "lock-security-logs"
  scope      = azurerm_resource_group.security.id
  lock_level = "CanNotDelete"
  notes      = "Audit evidence. Remove only with approval from Management (see governance framework)."
}

# ---------------------------------------------------------------------------------
# Alerts on identity and governance changes (Activity Log). Entra ID sign-in logs need
# a P1/P2 licence to export, so access monitoring uses the control-plane log instead:
# every role assignment, and any attempt to remove a guardrail, sends an email.
# ---------------------------------------------------------------------------------

variable "alert_email" {
  description = "Where security and on-call alerts go. Set with TF_VAR_alert_email."
  type        = string
}

resource "azurerm_monitor_action_group" "oncall" {
  name                = "ag-nerdy-oncall"
  resource_group_name = azurerm_resource_group.security.name
  short_name          = "nerdyoncall"
  tags                = local.tags

  email_receiver {
    name                    = "platform-oncall"
    email_address           = var.alert_email
    use_common_alert_schema = true
  }
}

resource "azurerm_monitor_activity_log_alert" "role_assignment" {
  name                = "alert-role-assignment-change"
  resource_group_name = azurerm_resource_group.security.name
  location            = "global"
  scopes              = [data.azurerm_subscription.current.id]
  description         = "Someone was given (or lost) an Azure role. Expected for JIT grants and Terraform changes; anything else is investigated."
  tags                = local.tags

  criteria {
    category       = "Administrative"
    operation_name = "Microsoft.Authorization/roleAssignments/write"
  }

  action {
    action_group_id = azurerm_monitor_action_group.oncall.id
  }
}

resource "azurerm_monitor_activity_log_alert" "policy_assignment_delete" {
  name                = "alert-policy-assignment-deleted"
  resource_group_name = azurerm_resource_group.security.name
  location            = "global"
  scopes              = [data.azurerm_subscription.current.id]
  description         = "A policy assignment (guardrail) was deleted."
  tags                = local.tags

  criteria {
    category       = "Administrative"
    operation_name = "Microsoft.Authorization/policyAssignments/delete"
  }

  action {
    action_group_id = azurerm_monitor_action_group.oncall.id
  }
}
