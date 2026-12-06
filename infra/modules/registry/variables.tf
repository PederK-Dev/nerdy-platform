variable "acr_name" {
  description = "Globally unique registry name, letters and digits only."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group to create the registry in."
  type        = string
}

variable "sku" {
  description = "Registry SKU."
  type        = string
  default     = "Basic"
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
}
