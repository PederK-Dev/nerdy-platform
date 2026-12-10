variable "name" {
  description = "Name stem, for example nerdy-dev."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group to create the workspace in."
  type        = string
}

variable "retention_days" {
  description = "How many days Log Analytics keeps data."
  type        = number
  default     = 30
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
}

variable "oncall_action_group_id" {
  description = "Action group that SLO alerts notify (shared ag-nerdy-oncall in rg-nerdy-security)."
  type        = string
}

variable "slo_service" {
  description = "Application Insights role name (ends with) that the SLO alerts watch."
  type        = string
  default     = "booking-api"
}

variable "availability_slo" {
  description = "Availability SLO for bookings (Milestone 1)."
  type        = number
  default     = 0.9995
}

variable "latency_slo_ms" {
  description = "p95 latency SLO for bookings in milliseconds (Milestone 1)."
  type        = number
  default     = 200
}
