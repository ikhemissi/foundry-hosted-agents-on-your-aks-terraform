# Foundry with agent hosting on our AKS cluster (BYO-AKS preview) or, with agent_hosting = "managed", on Microsoft's.
# For AKS: the supporting identities, storage and roles. Then the account (with the hosting configuration for AKS),
# the project, the model and the registry. Reproduces what azd's
# microsoft.foundry provider creates (its ARM deployment history, docs/experiments/03-terraform.md), with the roles of
# https://learn.microsoft.com/azure/foundry/agents/how-to/manually-prepare-hosted-agent-own-aks-resources

variable "foundry_project_name" {
  description = "Foundry project name (FOUNDRY_PROJECT_NAME)."
  type        = string
}

variable "model_deployment_name" {
  description = "Model deployment the agent calls (AZURE_AI_MODEL_DEPLOYMENT_NAME)."
  type        = string
}

variable "model_format" {
  description = "Model publisher format (MODEL_FORMAT), e.g. OpenAI-OSS."
  type        = string
}

variable "model_name" {
  description = "Model name (MODEL_NAME)."
  type        = string
}

variable "model_version" {
  description = "Model version (MODEL_VERSION)."
  type        = string
}

variable "model_capacity" {
  description = "GlobalStandard capacity of the deployment, in thousands of tokens per minute (MODEL_CAPACITY)."
  type        = number
}

locals {
  # Preview API that knows agentHostingConfigurations; the one azd 1.40.0 used.
  foundry_preview_api  = "2026-07-15-preview"
  foundry_account_name = "aif-${local.compact_name}-${local.token}"
}

# --- Supporting resources of the AKS hosting configuration (agent_hosting = "aks") ------------------------------

# These resources had no count before agent_hosting existed (experiment 03); keep their state.
moved {
  from = azurerm_user_assigned_identity.hosting
  to   = azurerm_user_assigned_identity.hosting[0]
}

moved {
  from = azurerm_user_assigned_identity.workload
  to   = azurerm_user_assigned_identity.workload[0]
}

moved {
  from = azurerm_storage_account.snapshots
  to   = azurerm_storage_account.snapshots[0]
}

moved {
  from = azurerm_role_assignment.hosting_aks_reader
  to   = azurerm_role_assignment.hosting_aks_reader[0]
}

moved {
  from = azurerm_role_assignment.hosting_aks_extension_contributor
  to   = azurerm_role_assignment.hosting_aks_extension_contributor[0]
}

moved {
  from = azurerm_role_assignment.hosting_workload_federation
  to   = azurerm_role_assignment.hosting_workload_federation[0]
}

moved {
  from = azurerm_role_assignment.workload_snapshots
  to   = azurerm_role_assignment.workload_snapshots[0]
}

moved {
  from = time_sleep.hosting_roles_propagation
  to   = time_sleep.hosting_roles_propagation[0]
}

moved {
  from = azurerm_role_assignment.kubelet_acr_pull
  to   = azurerm_role_assignment.kubelet_acr_pull[0]
}

# Foundry Agent Management acts as this identity on the cluster: installs the extension, reconciles, federates.
resource "azurerm_user_assigned_identity" "hosting" {
  count = local.is_aks_hosting ? 1 : 0

  name                = "id-${var.environment_name}-hosting"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  tags                = local.tags
}

# Foundry's in-cluster components (foundry-system) use this identity to write session snapshots.
resource "azurerm_user_assigned_identity" "workload" {
  count = local.is_aks_hosting ? 1 : 0

  name                = "id-${var.environment_name}-workload"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  tags                = local.tags
}

resource "azurerm_storage_account" "snapshots" {
  count = local.is_aks_hosting ? 1 : 0

  name                            = "st${local.compact_name}${local.token}"
  resource_group_name             = azurerm_resource_group.main.name
  location                        = var.location
  account_kind                    = "StorageV2"
  account_tier                    = "Standard"
  account_replication_type        = "ZRS"
  access_tier                     = "Hot"
  https_traffic_only_enabled      = true
  min_tls_version                 = "TLS1_2"
  shared_access_key_enabled       = false
  allow_nested_items_to_be_public = false
  is_hns_enabled                  = false
  tags                            = local.tags
}

resource "azurerm_role_assignment" "hosting_aks_reader" {
  count = local.is_aks_hosting ? 1 : 0

  scope                = azurerm_kubernetes_cluster.main[0].id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.hosting[0].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "hosting_aks_extension_contributor" {
  count = local.is_aks_hosting ? 1 : 0

  scope                = azurerm_kubernetes_cluster.main[0].id
  role_definition_name = "Kubernetes Extension Contributor"
  principal_id         = azurerm_user_assigned_identity.hosting[0].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "hosting_workload_federation" {
  count = local.is_aks_hosting ? 1 : 0

  scope                = azurerm_user_assigned_identity.workload[0].id
  role_definition_name = "Managed Identity Federated Identity Credential Contributor"
  principal_id         = azurerm_user_assigned_identity.hosting[0].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "workload_snapshots" {
  count = local.is_aks_hosting ? 1 : 0

  scope                = azurerm_storage_account.snapshots[0].id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.workload[0].principal_id
  principal_type       = "ServicePrincipal"
}

# Foundry validates the hosting identity's access when the account is created: let the role assignments propagate.
resource "time_sleep" "hosting_roles_propagation" {
  count = local.is_aks_hosting ? 1 : 0

  create_duration = "60s"
  depends_on = [
    azurerm_role_assignment.hosting_aks_reader,
    azurerm_role_assignment.hosting_aks_extension_contributor,
    azurerm_role_assignment.hosting_workload_federation,
    azurerm_role_assignment.workload_snapshots,
  ]
}

# --- Foundry account, project and model ----------------------------------------------------------------------------

locals {
  foundry_account_properties = {
    allowProjectManagement = true
    customSubDomainName    = local.foundry_account_name
    disableLocalAuth       = true
    publicNetworkAccess    = "Enabled"
  }

  # The one property that connects the account to our cluster; absent for Microsoft-managed hosting.
  aks_hosting_properties = local.is_aks_hosting ? {
    agentHostingConfigurations = [{
      name                                = "default"
      hostingType                         = "ManagedCluster"
      clusterResourceId                   = one(azurerm_kubernetes_cluster.main[*].id)
      hostingManagementIdentityResourceId = one(azurerm_user_assigned_identity.hosting[*].id)
      storageAccountResourceId            = one(azurerm_storage_account.snapshots[*].id)
      workloadIdentityResourceId          = one(azurerm_user_assigned_identity.workload[*].id)
    }]
  } : {}
}

resource "azapi_resource" "foundry_account" {
  type      = "Microsoft.CognitiveServices/accounts@${local.foundry_preview_api}"
  name      = local.foundry_account_name
  parent_id = azurerm_resource_group.main.id
  location  = var.location
  tags      = local.tags

  # The provider's embedded schema may not know this preview API yet.
  schema_validation_enabled = false

  identity {
    type         = local.is_aks_hosting ? "SystemAssigned, UserAssigned" : "SystemAssigned"
    identity_ids = azurerm_user_assigned_identity.hosting[*].id
  }

  body = {
    kind       = "AIServices"
    sku        = { name = "S0" }
    properties = merge(local.foundry_account_properties, local.aks_hosting_properties)
  }

  response_export_values = ["properties.endpoint", "properties.endpoints"]

  depends_on = [time_sleep.hosting_roles_propagation, azurerm_kubernetes_cluster_node_pool.sandbox]

  lifecycle {
    ignore_changes = [tags]
  }
}

resource "azapi_resource" "foundry_project" {
  type                      = "Microsoft.CognitiveServices/accounts/projects@${local.foundry_preview_api}"
  name                      = var.foundry_project_name
  parent_id                 = azapi_resource.foundry_account.id
  location                  = var.location
  tags                      = local.tags
  schema_validation_enabled = false

  identity {
    type = "SystemAssigned"
  }

  body = {
    properties = {
      displayName = var.foundry_project_name
      description = "Hosted agents on your own AKS cluster (sample)"
    }
  }

  response_export_values = ["identity.principalId"]

  lifecycle {
    ignore_changes = [tags]
  }
}

resource "azapi_resource" "model_deployment" {
  type                      = "Microsoft.CognitiveServices/accounts/deployments@${local.foundry_preview_api}"
  name                      = var.model_deployment_name
  parent_id                 = azapi_resource.foundry_account.id
  schema_validation_enabled = false

  body = {
    sku = { name = "GlobalStandard", capacity = var.model_capacity }
    properties = {
      model = { format = var.model_format, name = var.model_name, version = var.model_version }
    }
  }

  # The account accepts one change at a time: in parallel with the project, one of them fails with RequestConflict.
  depends_on = [azapi_resource.foundry_project]
}

# --- Container registry: azd builds the agent image there; the cluster's kubelet pulls it ---------------------------

resource "azurerm_container_registry" "agents" {
  name                          = "cr${local.compact_name}${local.token}"
  resource_group_name           = azurerm_resource_group.main.name
  location                      = var.location
  sku                           = "Premium"
  admin_enabled                 = false
  public_network_access_enabled = true
  tags                          = local.tags

  lifecycle {
    ignore_changes = [tags]
  }
}

# With managed hosting, Foundry pulls the image with the project's identity instead.
resource "azurerm_role_assignment" "project_acr_pull" {
  count = local.is_aks_hosting ? 0 : 1

  scope                = azurerm_container_registry.agents.id
  role_definition_name = "AcrPull"
  principal_id         = azapi_resource.foundry_project.output.identity.principalId
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "kubelet_acr_pull" {
  count = local.is_aks_hosting ? 1 : 0

  scope                = azurerm_container_registry.agents.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_kubernetes_cluster.main[0].kubelet_identity[0].object_id
  principal_type       = "ServicePrincipal"
}

# The project connection tells Foundry which registry holds the agent images (category ContainerRegistry).
resource "azapi_resource" "acr_connection" {
  type                      = "Microsoft.CognitiveServices/accounts/projects/connections@2025-04-01-preview"
  name                      = "${azurerm_container_registry.agents.name}-conn"
  parent_id                 = azapi_resource.foundry_project.id
  schema_validation_enabled = false

  body = {
    properties = {
      category = "ContainerRegistry"
      authType = "ManagedIdentity"
      target   = azurerm_container_registry.agents.login_server
      credentials = {
        clientId   = azapi_resource.foundry_project.output.identity.principalId
        resourceId = azurerm_container_registry.agents.id
      }
      metadata = { ResourceId = azurerm_container_registry.agents.id }
    }
  }
}

# Application Insights for the project's traces (Q4), the same connection azd creates.
resource "azapi_resource" "appinsights_connection" {
  type                      = "Microsoft.CognitiveServices/accounts/projects/connections@2025-04-01-preview"
  name                      = "appinsights"
  parent_id                 = azapi_resource.foundry_project.id
  schema_validation_enabled = false

  body = {
    properties = {
      category = "AppInsights"
      authType = "ApiKey"
      target   = module.monitoring.application_insights_id
      metadata = { ApiType = "Azure", ResourceId = module.monitoring.application_insights_id }
    }
  }

  sensitive_body = {
    properties = {
      credentials = { key = module.monitoring.application_insights_connection_string }
    }
  }
}

locals {
  foundry_project_endpoint = "https://${local.foundry_account_name}.services.ai.azure.com/api/projects/${var.foundry_project_name}"
}

# Values read by azd's azure.ai.agent service and the hooks (same names as the microsoft.foundry provider's).
output "AZURE_AI_ACCOUNT_NAME" { value = azapi_resource.foundry_account.name }
output "AZURE_AI_ACCOUNT_ID" { value = azapi_resource.foundry_account.id }
output "AZURE_AI_PROJECT_NAME" { value = azapi_resource.foundry_project.name }
output "AZURE_AI_PROJECT_ID" { value = azapi_resource.foundry_project.id }
output "AZURE_AI_PROJECT_ENDPOINT" { value = local.foundry_project_endpoint }
output "FOUNDRY_PROJECT_ENDPOINT" { value = local.foundry_project_endpoint }
output "AZURE_OPENAI_ENDPOINT" { value = "https://${local.foundry_account_name}.openai.azure.com/" }
output "AZURE_AI_MODEL_DEPLOYMENT_NAME" { value = azapi_resource.model_deployment.name }
output "AZURE_CONTAINER_REGISTRY_ENDPOINT" { value = azurerm_container_registry.agents.login_server }
output "AZURE_CONTAINER_REGISTRY_RESOURCE_ID" { value = azurerm_container_registry.agents.id }
output "AZURE_AI_PROJECT_ACR_CONNECTION_NAME" { value = azapi_resource.acr_connection.name }
output "AZURE_AI_PROJECT_APPINSIGHTS_CONNECTION_NAME" { value = azapi_resource.appinsights_connection.name }
output "ENABLE_HOSTED_AGENTS" { value = "true" }
