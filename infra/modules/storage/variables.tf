variable "storage_account_name" {
  description = "Globally unique storage account name, lowercase letters and digits only."
  type        = string
}

variable "location" {
  description = "Azure region. Kept in Norway because documents can hold personal data."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group to create the account in."
  type        = string
}

variable "replication_type" {
  description = "LRS for dev, GRS (Norway East with Norway West as pair) for prod."
  type        = string
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
}
