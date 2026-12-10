variable "environment" {
  description = "Environment name: dev or prod."
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be dev or prod."
  }
}

variable "owner" {
  description = "Value of the owner tag."
  type        = string
}

variable "location" {
  description = "Region for compute: AKS, registry, Key Vault, monitoring."
  type        = string
}

variable "data_location" {
  description = "Region for stored data. Must be Norwegian (GDPR and data-locality decision)."
  type        = string

  validation {
    condition     = contains(["norwayeast", "norwaywest"], var.data_location)
    error_message = "data_location must be norwayeast or norwaywest."
  }
}

variable "address_space" {
  description = "Virtual network address space."
  type        = list(string)
}

variable "aks_subnet_prefix" {
  description = "AKS node subnet."
  type        = string
}

variable "aks_sku_tier" {
  description = "AKS control plane tier."
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes version. Null uses the AKS default."
  type        = string
  default     = null
}

variable "node_vm_size" {
  description = "Node VM size."
  type        = string
}

variable "node_min_count" {
  description = "Fewest nodes."
  type        = number
}

variable "node_max_count" {
  description = "Most nodes."
  type        = number
}

variable "zones" {
  description = "Availability zones for the nodes."
  type        = list(string)
  default     = []
}

variable "acr_name" {
  description = "Registry name."
  type        = string
}

variable "acr_sku" {
  description = "Registry SKU."
  type        = string
  default     = "Basic"
}

variable "key_vault_name" {
  description = "Key Vault name."
  type        = string
}

variable "storage_account_name" {
  description = "Storage account name."
  type        = string
}

variable "storage_replication_type" {
  description = "Storage replication."
  type        = string
}

variable "log_retention_days" {
  description = "Log Analytics retention."
  type        = number
  default     = 30
}

variable "deployer_principal_id" {
  description = "Object ID of the pipeline's service principal (gh-nerdy-platform)."
  type        = string
}

variable "admin_principal_ids" {
  description = "Platform admins who run Terraform (users or groups): Key Vault Secrets Officer."
  type        = list(string)
  default     = []
}

variable "cluster_admin_ids" {
  description = "Standing AKS RBAC Cluster Admin besides the pipeline. Empty in prod (JIT only)."
  type        = list(string)
  default     = []
}

variable "namespace_writer_ids" {
  description = "AKS RBAC Writer in the booking namespace (Developers, dev only)."
  type        = list(string)
  default     = []
}

variable "cluster_reader_ids" {
  description = "AKS RBAC Reader on the cluster (Technical support)."
  type        = list(string)
  default     = []
}

variable "admin_group_object_ids" {
  description = "Entra ID groups that are AKS cluster admins."
  type        = list(string)
  default     = []
}
