# AKS cluster with Entra ID login and Azure RBAC for Kubernetes, local accounts
# disabled (closes the Milestone 2 finding), Azure CNI Overlay with Cilium, and
# the managed NGINX ingress (app routing) used in Milestones 2 and 3.

resource "azurerm_kubernetes_cluster" "this" {
  name                   = "aks-${var.name}"
  location               = var.location
  resource_group_name    = var.resource_group_name
  dns_prefix             = "aks-${var.name}"
  node_resource_group    = "rg-${var.name}-aks-nodes"
  sku_tier               = var.sku_tier
  kubernetes_version     = var.kubernetes_version
  local_account_disabled = true

  # Classic node pools scaled by the cluster autoscaler, not node auto-provisioning.
  node_provisioning_profile {
    mode = "Manual"
  }

  default_node_pool {
    name                        = "system"
    vm_size                     = var.node_vm_size
    vnet_subnet_id              = var.subnet_id
    auto_scaling_enabled        = true
    min_count                   = var.node_min_count
    max_count                   = var.node_max_count
    zones                       = var.zones
    temporary_name_for_rotation = "systemtmp"

    # AKS sets these defaults itself. Declared here so Terraform does not try to
    # remove them on every run (found in the first idempotency test).
    upgrade_settings {
      max_surge                     = "10%"
      drain_timeout_in_minutes      = 0
      node_soak_duration_in_minutes = 0
    }
    # Tags on the node pool reach the VMs in the node resource group, so their
    # cost shows up under the workload tag (the Milestone 3 showback gap).
    tags = var.tags
  }

  identity {
    type = "SystemAssigned"
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium"
    pod_cidr            = "10.244.0.0/16"
    service_cidr        = "10.250.0.0/16"
    dns_service_ip      = "10.250.0.10"
  }

  azure_active_directory_role_based_access_control {
    tenant_id              = var.tenant_id
    azure_rbac_enabled     = true
    admin_group_object_ids = var.admin_group_object_ids
  }

  oms_agent {
    log_analytics_workspace_id      = var.log_analytics_workspace_id
    msi_auth_for_monitoring_enabled = true
  }

  web_app_routing {
    dns_zone_ids = []
  }

  tags = var.tags

  lifecycle {
    # The cluster autoscaler owns the node count; Terraform owns min and max.
    ignore_changes = [default_node_pool[0].node_count]
  }
}

# AKS pulls images from the registry with its kubelet identity.
resource "azurerm_role_assignment" "acr_pull" {
  scope                            = var.acr_id
  role_definition_name             = "AcrPull"
  principal_id                     = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

# Who may administer Kubernetes objects: the pipeline (it deploys the app and
# creates the namespace) and the platform admins.
resource "azurerm_role_assignment" "cluster_admin" {
  for_each             = toset(var.cluster_admin_principal_ids)
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = each.value
}

# Write access only inside the application namespace (for example Developers in dev).
# Kubernetes authorisation is Azure RBAC, so the namespace is part of the role scope.
resource "azurerm_role_assignment" "namespace_writer" {
  for_each             = toset(var.namespace_writer_principal_ids)
  scope                = "${azurerm_kubernetes_cluster.this.id}/namespaces/${var.app_namespace}"
  role_definition_name = "Azure Kubernetes Service RBAC Writer"
  principal_id         = each.value
}

# Read-only access to the whole cluster, no secrets (for example Technical support).
resource "azurerm_role_assignment" "cluster_reader" {
  for_each             = toset(var.cluster_reader_principal_ids)
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Reader"
  principal_id         = each.value
}

# Container insights with managed-identity authentication needs its own data
# collection rule. The 5-minute interval is the Milestone 3 telemetry saving.
resource "azurerm_monitor_data_collection_rule" "container_insights" {
  name                = "MSCI-${var.location}-${azurerm_kubernetes_cluster.this.name}"
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags

  destinations {
    log_analytics {
      workspace_resource_id = var.log_analytics_workspace_id
      name                  = "ciworkspace"
    }
  }

  data_flow {
    streams      = ["Microsoft-ContainerInsights-Group-Default"]
    destinations = ["ciworkspace"]
  }

  data_sources {
    extension {
      name           = "ContainerInsightsExtension"
      extension_name = "ContainerInsights"
      streams        = ["Microsoft-ContainerInsights-Group-Default"]
      extension_json = jsonencode({
        dataCollectionSettings = {
          interval               = "5m"
          namespaceFilteringMode = "Off"
          enableContainerLogV2   = true
        }
      })
    }
  }
}

resource "azurerm_monitor_data_collection_rule_association" "container_insights" {
  name                    = "ContainerInsightsExtension"
  target_resource_id      = azurerm_kubernetes_cluster.this.id
  data_collection_rule_id = azurerm_monitor_data_collection_rule.container_insights.id
}

# Authentication and authorisation logs for the cluster:
# guard = Entra ID / Azure RBAC decisions, kube-audit-admin = every change made.
resource "azurerm_monitor_diagnostic_setting" "aks_security" {
  name                           = "diag-aks-security"
  target_resource_id             = azurerm_kubernetes_cluster.this.id
  log_analytics_workspace_id     = var.log_analytics_workspace_id
  log_analytics_destination_type = "Dedicated"

  enabled_log {
    category = "guard"
  }

  enabled_log {
    category = "kube-audit-admin"
  }
}
