# The customer-managed AKS cluster that runs the hosted agents: the same settings as the quickstart's
# provision_aks.sh (docs/experiments/01-quickstart.md), with a Kata VM-isolated pool for the agent sessions.
# Requirements: https://learn.microsoft.com/azure/foundry/agents/how-to/hosted-agent-own-aks-prerequisites
# Created only when agent_hosting is "aks"; with "managed", Foundry runs the agents on its own infrastructure.

variable "agent_hosting" {
  description = "Where Foundry runs the agents (AGENT_HOSTING): \"aks\" (our cluster) or \"managed\" (Microsoft's)."
  type        = string

  validation {
    condition     = contains(["aks", "managed"], var.agent_hosting)
    error_message = "agent_hosting must be \"aks\" or \"managed\"."
  }
}

locals {
  is_aks_hosting = var.agent_hosting == "aks"
}

variable "aks_kubernetes_version" {
  description = "AKS version (AKS_KUBERNETES_VERSION). Empty: the region's default."
  type        = string
}

variable "aks_system_vm_size" {
  description = "VM size of the system pool (AKS_SYSTEM_VM_SIZE)."
  type        = string
}

variable "aks_sandbox_max_nodes" {
  description = "Maximum number of sandbox nodes the cluster autoscaler may run (AKS_SANDBOX_MAX_NODES)."
  type        = number
}

variable "aks_sandbox_vm_size" {
  description = "VM size of the Kata sandbox pool (AKS_SANDBOX_VM_SIZE); needs nested virtualization."
  type        = string
}

resource "azurerm_kubernetes_cluster" "main" {
  count = local.is_aks_hosting ? 1 : 0

  name                = "aks-${var.environment_name}"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  dns_prefix          = "aks-${var.environment_name}"
  kubernetes_version  = var.aks_kubernetes_version == "" ? null : var.aks_kubernetes_version
  sku_tier            = "Free"
  tags                = local.tags

  oidc_issuer_enabled       = true
  workload_identity_enabled = true
  node_os_upgrade_channel   = "NodeImage"

  default_node_pool {
    name                        = "system"
    vm_size                     = var.aks_system_vm_size
    node_count                  = 1
    temporary_name_for_rotation = "systemtmp"

    # AKS's defaults, declared so that the plan stays empty.
    upgrade_settings {
      max_surge = "10%"
    }
  }

  identity {
    type = "SystemAssigned"
  }

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled = true
    tenant_id          = data.azurerm_client_config.current.tenant_id
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_policy      = "azure"
  }

  lifecycle {
    # Upgrades are AKS's job (NodeImage channel) and subscription policies may add tags; neither is drift to undo.
    ignore_changes = [kubernetes_version, tags]
  }
}

# Foundry schedules every session pod, and its own foundry-system components, on nodes with this label and runtime.
resource "azurerm_kubernetes_cluster_node_pool" "sandbox" {
  count = local.is_aks_hosting ? 1 : 0

  name                  = "sandbox"
  kubernetes_cluster_id = azurerm_kubernetes_cluster.main[0].id
  mode                  = "User"
  vm_size               = var.aks_sandbox_vm_size
  # One node holds about 9 sessions of 0.5 vCPU after Foundry's own pods (docs/experiments/04-managed-comparison.md);
  # the cluster autoscaler adds nodes when session pods cannot be scheduled.
  auto_scaling_enabled = true
  min_count            = 1
  max_count            = var.aks_sandbox_max_nodes
  os_sku               = "AzureLinux"
  workload_runtime     = "KataVmIsolation"
  node_labels          = { "agents.ai.azure.com/sandbox-node" = "true" }
  tags                 = local.tags

  upgrade_settings {
    max_surge = "10%"
  }

  lifecycle {
    # The autoscaler owns the node count.
    ignore_changes = [tags, node_count]
  }
}

# Read-only kubectl access for the deployer: under Azure RBAC, Owner on the subscription grants no Kubernetes rights.
resource "azurerm_role_assignment" "deployer_aks_reader" {
  count = local.is_aks_hosting ? 1 : 0

  scope                = azurerm_kubernetes_cluster.main[0].id
  role_definition_name = "Azure Kubernetes Service RBAC Reader"
  principal_id         = data.azurerm_client_config.current.object_id
}

output "AKS_RESOURCE_ID" { value = local.is_aks_hosting ? azurerm_kubernetes_cluster.main[0].id : "" }
output "AKS_NAME" { value = local.is_aks_hosting ? azurerm_kubernetes_cluster.main[0].name : "" }

# These resources had no count before agent_hosting existed (experiment 03); keep their state.
moved {
  from = azurerm_kubernetes_cluster.main
  to   = azurerm_kubernetes_cluster.main[0]
}

moved {
  from = azurerm_kubernetes_cluster_node_pool.sandbox
  to   = azurerm_kubernetes_cluster_node_pool.sandbox[0]
}

moved {
  from = azurerm_role_assignment.deployer_aks_reader
  to   = azurerm_role_assignment.deployer_aks_reader[0]
}
