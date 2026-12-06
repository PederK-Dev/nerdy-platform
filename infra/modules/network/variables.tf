variable "name" {
  description = "Name stem, for example nerdy-dev."
  type        = string
}

variable "location" {
  description = "Azure region for the network."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group to create the network in."
  type        = string
}

variable "address_space" {
  description = "Address space of the virtual network."
  type        = list(string)
}

variable "aks_subnet_prefix" {
  description = "Address prefix of the AKS node subnet."
  type        = string
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
}
