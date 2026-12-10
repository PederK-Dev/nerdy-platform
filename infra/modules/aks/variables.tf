variable "name" {
  description = "Name stem, for example nerdy-dev."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group for the cluster."
  type        = string
}

variable "tenant_id" {
  description = "Entra ID tenant used for cluster login."
  type        = string
}

variable "sku_tier" {
  description = "Free for dev, Standard (uptime SLA) for prod."
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes version. Null uses the AKS default."
  type        = string
  default     = null
}

variable "node_vm_size" {
  description = "VM size of the node pool."
  type        = string
}

variable "node_min_count" {
  description = "Fewest nodes the autoscaler keeps."
  type        = number
}

variable "node_max_count" {
  description = "Most nodes the autoscaler may add."
  type        = number
}

variable "zones" {
  description = "Availability zones for the nodes. Empty for dev."
  type        = list(string)
  default     = []
}

variable "subnet_id" {
  description = "Subnet for the nodes."
  type        = string
}

variable "acr_id" {
  description = "Registry the cluster pulls images from."
  type        = string
}

variable "log_analytics_workspace_id" {
  description = "Workspace for Container insights and audit logs."
  type        = string
}

variable "admin_group_object_ids" {
  description = "Entra ID groups that are cluster admins. Filled in when the RBAC groups exist."
  type        = list(string)
  default     = []
}

variable "cluster_admin_principal_ids" {
  description = "Object IDs given the AKS RBAC Cluster Admin role."
  type        = list(string)
}

variable "namespace_writer_principal_ids" {
  description = "Object IDs given AKS RBAC Writer in the application namespace only."
  type        = list(string)
  default     = []
}

variable "cluster_reader_principal_ids" {
  description = "Object IDs given AKS RBAC Reader on the whole cluster."
  type        = list(string)
  default     = []
}

variable "app_namespace" {
  description = "Kubernetes namespace of the booking application."
  type        = string
  default     = "booking"
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
}
