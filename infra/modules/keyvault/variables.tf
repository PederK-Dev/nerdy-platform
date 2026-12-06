variable "key_vault_name" {
  description = "Globally unique Key Vault name."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group to create the vault in."
  type        = string
}

variable "secrets_officer_principal_ids" {
  description = "Object IDs that may read and write secrets: the pipeline and the platform admins."
  type        = list(string)
}

variable "appinsights_connection_string" {
  description = "Connection string stored as a secret."
  type        = string
  sensitive   = true
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
}
