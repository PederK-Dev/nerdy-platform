output "assignments" {
  description = "Policy assignments and the kind of control each one is."
  value = {
    preventive = azurerm_subscription_policy_assignment.guardrails.name
    corrective = azurerm_subscription_policy_assignment.tag_inheritance.name
    detective  = azurerm_subscription_policy_assignment.security_audit.name
  }
}

output "tag_inheritance_assignment_id" {
  description = "Used to start a remediation task for existing resources."
  value       = azurerm_subscription_policy_assignment.tag_inheritance.id
}

output "security_workspace" {
  value = azurerm_log_analytics_workspace.security.name
}

output "oncall_action_group_id" {
  description = "Shared action group for alerts in the environments."
  value       = azurerm_monitor_action_group.oncall.id
}
