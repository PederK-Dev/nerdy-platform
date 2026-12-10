# Three initiatives (policy sets), one per kind of control:
#
#   nerdy-guardrails       preventive  Deny     where resources may live, which tags groups need
#   nerdy-tag-inheritance  corrective  Modify   copies tags from the group to its resources
#   nerdy-security-audit   detective   Audit    reports insecure settings, blocks nothing
#
# All three use Microsoft built-in definitions, referenced by their fixed IDs.

locals {
  builtin = "/providers/Microsoft.Authorization/policyDefinitions"

  policy = {
    allowed_locations    = "${local.builtin}/e56962a6-4747-49cd-b67b-bf8b01975c4c" # Allowed locations
    allowed_locations_rg = "${local.builtin}/e765b5de-1225-4ba3-bd56-1ac6695af988" # Allowed locations for resource groups
    require_rg_tag       = "${local.builtin}/96670d01-0a4d-4649-9c89-2d3abc0a5025" # Require a tag on resource groups
    inherit_rg_tag       = "${local.builtin}/ea3f2387-9b95-492a-a190-fcdc54f7b070" # Inherit a tag from the resource group if missing
    kv_deletion_protect  = "${local.builtin}/0b60c0b2-2dc2-4e1c-b5c9-abbed971de53" # Key vaults should have deletion protection enabled
    storage_no_shared    = "${local.builtin}/8c6a50c6-9ffd-4ae7-986f-5fa6111f9a54" # Storage accounts should prevent shared key access
    aks_no_local_auth    = "${local.builtin}/993c2fcd-2b29-49d2-9eb0-df2c3a730c32" # AKS clusters should have local authentication methods disabled
    acr_no_admin         = "${local.builtin}/dc921057-6b28-4fbe-9b83-f7bec05db6c2" # Container registries should have local admin account disabled
    appi_entra_ingest    = "${local.builtin}/199d5677-e4d9-4264-9465-efe1839c06bd" # Application Insights should block non-Entra ID ingestion
  }
}

# ---------------------------------------------------------------------------------
# Preventive: Deny
# ---------------------------------------------------------------------------------

resource "azurerm_policy_set_definition" "guardrails" {
  name         = "nerdy-guardrails"
  display_name = "Nerdy Logistics: guardrails (preventive)"
  description  = "Blocks resources outside the EEA regions we use and resource groups without owner, environment and department tags."
  policy_type  = "Custom"

  policy_definition_reference {
    reference_id         = "allowed-locations"
    policy_definition_id = local.policy.allowed_locations
    parameter_values = jsonencode({
      listOfAllowedLocations = { value = local.allowed_locations }
      effect                 = { value = "Deny" }
    })
  }

  policy_definition_reference {
    reference_id         = "allowed-locations-rg"
    policy_definition_id = local.policy.allowed_locations_rg
    parameter_values = jsonencode({
      listOfAllowedLocations = { value = local.allowed_locations }
      effect                 = { value = "Deny" }
    })
  }

  dynamic "policy_definition_reference" {
    for_each = toset(local.required_tags)
    content {
      reference_id         = "require-rg-tag-${policy_definition_reference.value}"
      policy_definition_id = local.policy.require_rg_tag
      parameter_values     = jsonencode({ tagName = { value = policy_definition_reference.value } })
    }
  }
}

resource "azurerm_subscription_policy_assignment" "guardrails" {
  name                 = "nerdy-guardrails"
  display_name         = "Nerdy Logistics: guardrails (preventive)"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = azurerm_policy_set_definition.guardrails.id

  non_compliance_message {
    content                        = "Nerdy Logistics: only Norway East, Norway West and Sweden Central are allowed (GDPR data residency). Exceptions: see the governance framework."
    policy_definition_reference_id = "allowed-locations"
  }

  non_compliance_message {
    content                        = "Nerdy Logistics: resource groups are only allowed in Norway East, Norway West and Sweden Central (GDPR data residency)."
    policy_definition_reference_id = "allowed-locations-rg"
  }

  dynamic "non_compliance_message" {
    for_each = toset(local.required_tags)
    content {
      content                        = "Nerdy Logistics: every resource group needs the tags owner, environment and department (cost showback and accountability). Missing: ${non_compliance_message.value}."
      policy_definition_reference_id = "require-rg-tag-${non_compliance_message.value}"
    }
  }
}

# ---------------------------------------------------------------------------------
# Corrective: Modify, with automatic remediation of new resources and remediation
# tasks for existing ones
# ---------------------------------------------------------------------------------

resource "azurerm_policy_set_definition" "tag_inheritance" {
  name         = "nerdy-tag-inheritance"
  display_name = "Nerdy Logistics: tag inheritance (corrective)"
  description  = "Copies owner, environment, department and workload from the resource group to any resource that lacks them."
  policy_type  = "Custom"

  dynamic "policy_definition_reference" {
    for_each = toset(local.inherited_tags)
    content {
      reference_id         = "inherit-tag-${policy_definition_reference.value}"
      policy_definition_id = local.policy.inherit_rg_tag
      parameter_values     = jsonencode({ tagName = { value = policy_definition_reference.value } })
    }
  }
}

resource "azurerm_subscription_policy_assignment" "tag_inheritance" {
  name                 = "nerdy-tag-inheritance"
  display_name         = "Nerdy Logistics: tag inheritance (corrective)"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = azurerm_policy_set_definition.tag_inheritance.id
  location             = "swedencentral"

  # Azure Policy uses this identity to add the missing tags.
  identity {
    type = "SystemAssigned"
  }
}

# The built-in definition declares Contributor for its Modify operation.
# Only Azure Policy can use this identity.
resource "azurerm_role_assignment" "tag_inheritance" {
  scope                = data.azurerm_subscription.current.id
  role_definition_name = "Contributor"
  principal_id         = azurerm_subscription_policy_assignment.tag_inheritance.identity[0].principal_id
  principal_type       = "ServicePrincipal"
}

# ---------------------------------------------------------------------------------
# Detective: Audit. Customer-side settings under the shared responsibility model
# (Microsoft runs the services; we configure identity, access and data protection).
# ---------------------------------------------------------------------------------

resource "azurerm_policy_set_definition" "security_audit" {
  name         = "nerdy-security-audit"
  display_name = "Nerdy Logistics: security baseline (detective)"
  description  = "Reports customer-side security settings: local accounts and keys off, Entra ID only, recoverable key vaults."
  policy_type  = "Custom"

  policy_definition_group {
    name         = "identity"
    display_name = "Customer responsibility: identity and access"
    category     = "Shared responsibility"
  }

  policy_definition_group {
    name         = "data"
    display_name = "Customer responsibility: data protection"
    category     = "Shared responsibility"
  }

  policy_definition_reference {
    reference_id         = "aks-no-local-accounts"
    policy_definition_id = local.policy.aks_no_local_auth
    parameter_values     = jsonencode({ effect = { value = "Audit" } })
    policy_group_names   = ["identity"]
  }

  policy_definition_reference {
    reference_id         = "acr-no-admin-user"
    policy_definition_id = local.policy.acr_no_admin
    parameter_values     = jsonencode({ effect = { value = "Audit" } })
    policy_group_names   = ["identity"]
  }

  policy_definition_reference {
    reference_id         = "storage-no-shared-key"
    policy_definition_id = local.policy.storage_no_shared
    parameter_values     = jsonencode({ effect = { value = "Audit" } })
    policy_group_names   = ["identity"]
  }

  policy_definition_reference {
    reference_id         = "appinsights-entra-ingestion"
    policy_definition_id = local.policy.appi_entra_ingest
    parameter_values     = jsonencode({ effect = { value = "Audit" } })
    policy_group_names   = ["identity"]
  }

  policy_definition_reference {
    reference_id         = "kv-deletion-protection"
    policy_definition_id = local.policy.kv_deletion_protect
    parameter_values     = jsonencode({ effect = { value = "Audit" } })
    policy_group_names   = ["data"]
  }
}

resource "azurerm_subscription_policy_assignment" "security_audit" {
  name                 = "nerdy-security-audit"
  display_name         = "Nerdy Logistics: security baseline (detective)"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = azurerm_policy_set_definition.security_audit.id
}

# ---------------------------------------------------------------------------------
# Exception handling: a documented, time-limited waiver instead of switching a
# control off. It expires by itself; after that the finding is reported again.
# ---------------------------------------------------------------------------------

resource "azurerm_subscription_policy_exemption" "kv_purge_protection_lab" {
  name                            = "waiver-kv-purge-protection-lab"
  display_name                    = "Waiver: Key Vault purge protection in the lab"
  description                     = "The lab environments are destroyed after each session to save cost. With purge protection on, a vault name stays blocked for the retention period and the environment cannot be rebuilt. Soft delete (7 days) still applies. Owner and approver: peder (ticket GOV-001). Review by 2027-01-10. Production at Nerdy Logistics must turn purge protection on."
  subscription_id                 = data.azurerm_subscription.current.id
  policy_assignment_id            = azurerm_subscription_policy_assignment.security_audit.id
  policy_definition_reference_ids = ["kv-deletion-protection"]
  exemption_category              = "Waiver"
  expires_on                      = "2027-01-10T00:00:00Z"
}
