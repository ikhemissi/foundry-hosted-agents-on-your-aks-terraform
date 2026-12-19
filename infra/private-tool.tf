# A private MCP tool on our own network, for Q3 (docs/experiments/06-private-mcp-egress.md): an MCP server on Azure
# Functions Flex Consumption in a separate tools virtual network, reachable only through a private endpoint. The tools
# network is peered with the cluster's network and its private DNS zone is linked to it, so the agent's sandboxes
# resolve and reach the tool privately. Created only with agent_hosting = "aks": managed hosting has no path to it.

locals {
  private_tool_count = local.is_aks_hosting ? 1 : 0
  private_tool_name  = "func-mcp-${var.environment_name}-${local.token}"
}

# The cluster's network: AKS creates it in its node resource group (no network of our own in this spike).
data "azurerm_resources" "aks_virtual_networks" {
  count               = local.private_tool_count
  resource_group_name = azurerm_kubernetes_cluster.main[0].node_resource_group
  type                = "Microsoft.Network/virtualNetworks"
}

data "azurerm_virtual_network" "aks" {
  count               = local.private_tool_count
  name                = data.azurerm_resources.aks_virtual_networks[0].resources[0].name
  resource_group_name = azurerm_kubernetes_cluster.main[0].node_resource_group
}

resource "azurerm_virtual_network" "tools" {
  count               = local.private_tool_count
  name                = "vnet-${var.environment_name}-tools"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  address_space       = ["10.100.0.0/24"]
  tags                = local.tags

  lifecycle {
    ignore_changes = [tags]
  }
}

resource "azurerm_subnet" "tools_private_endpoints" {
  count                = local.private_tool_count
  name                 = "private-endpoints"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.tools[0].name
  address_prefixes     = ["10.100.0.0/26"]
}

resource "azurerm_virtual_network_peering" "tools_to_aks" {
  count                     = local.private_tool_count
  name                      = "tools-to-aks"
  resource_group_name       = azurerm_resource_group.main.name
  virtual_network_name      = azurerm_virtual_network.tools[0].name
  remote_virtual_network_id = data.azurerm_virtual_network.aks[0].id
}

resource "azurerm_virtual_network_peering" "aks_to_tools" {
  count                     = local.private_tool_count
  name                      = "aks-to-tools"
  resource_group_name       = azurerm_kubernetes_cluster.main[0].node_resource_group
  virtual_network_name      = data.azurerm_virtual_network.aks[0].name
  remote_virtual_network_id = azurerm_virtual_network.tools[0].id
}

resource "azurerm_private_dns_zone" "sites" {
  count               = local.private_tool_count
  name                = "privatelink.azurewebsites.net"
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.tags

  lifecycle {
    ignore_changes = [tags]
  }
}

resource "azurerm_private_dns_zone_virtual_network_link" "sites_tools" {
  count                 = local.private_tool_count
  name                  = "tools"
  resource_group_name   = azurerm_resource_group.main.name
  private_dns_zone_name = azurerm_private_dns_zone.sites[0].name
  virtual_network_id    = azurerm_virtual_network.tools[0].id
}

# The sandboxes resolve names through the cluster's DNS, which forwards to the cluster network's Azure DNS.
resource "azurerm_private_dns_zone_virtual_network_link" "sites_aks" {
  count                 = local.private_tool_count
  name                  = "aks"
  resource_group_name   = azurerm_resource_group.main.name
  private_dns_zone_name = azurerm_private_dns_zone.sites[0].name
  virtual_network_id    = data.azurerm_virtual_network.aks[0].id
}

# --- The function app -----------------------------------------------------------------------------------------------

resource "azurerm_storage_account" "private_tool_host" {
  count                           = local.private_tool_count
  name                            = "stmcp${local.compact_name}${local.token}"
  resource_group_name             = azurerm_resource_group.main.name
  location                        = var.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  shared_access_key_enabled       = false
  allow_nested_items_to_be_public = false
  tags                            = local.tags

  lifecycle {
    ignore_changes = [tags]
  }
}

module "private_tool" {
  count  = local.private_tool_count
  source = "./modules/function-app-flex"

  name                      = local.private_tool_name
  plan_name                 = "plan-mcp-${var.environment_name}"
  resource_group_id         = azurerm_resource_group.main.id
  resource_group_name       = azurerm_resource_group.main.name
  location                  = var.location
  tags                      = local.tags
  azd_service_name          = "private-mcp"
  storage_account_id        = azurerm_storage_account.private_tool_host[0].id
  storage_account_name      = azurerm_storage_account.private_tool_host[0].name
  storage_blob_endpoint     = azurerm_storage_account.private_tool_host[0].primary_blob_endpoint
  deployment_container_name = "deployment-package"
  runtime_name              = "python"
  runtime_version           = "3.13"
  instance_memory_mb        = 512
  maximum_instance_count    = 2

  app_settings = {
    # The remote build installs requirements.txt here; a custom handler's plain `python` does not add it to the path
    # (as in sentinel-lake-agent-poc and Microsoft's sample Azure-Samples/mcp-sdk-functions-hosting-python).
    PYTHONPATH = "/home/site/wwwroot/.python_packages/lib/site-packages"
  }

  # Flex Consumption keeps no instance logs: the host's and the server's logs go to Application Insights.
  application_insights_connection_string = module.monitoring.application_insights_connection_string
  role_assignments = {
    telemetry = { scope = module.monitoring.application_insights_id, role = "Monitoring Metrics Publisher" }
  }
}

resource "azurerm_private_endpoint" "private_tool" {
  count               = local.private_tool_count
  name                = "pe-${local.private_tool_name}"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  subnet_id           = azurerm_subnet.tools_private_endpoints[0].id
  tags                = local.tags

  private_service_connection {
    name                           = "sites"
    private_connection_resource_id = module.private_tool[0].id
    subresource_names              = ["sites"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "sites"
    private_dns_zone_ids = [azurerm_private_dns_zone.sites[0].id]
  }

  lifecycle {
    ignore_changes = [tags]
  }
}

# The tool answers only through its private endpoint: the public site denies everything. Deployment (the SCM site)
# stays reachable, with Entra authentication, so that azd can deploy from outside the network. Adding the private
# endpoint switches public network access off, which blocks the SCM site too: switch it back on and filter instead.
resource "azapi_update_resource" "private_tool_public_access" {
  count       = local.private_tool_count
  type        = "Microsoft.Web/sites@2024-04-01"
  resource_id = module.private_tool[0].id

  body = {
    properties = { publicNetworkAccess = "Enabled" }
  }

  depends_on = [azapi_update_resource.private_tool_access]
}

resource "azapi_update_resource" "private_tool_access" {
  count     = local.private_tool_count
  type      = "Microsoft.Web/sites/config@2024-04-01"
  name      = "web"
  parent_id = module.private_tool[0].id

  body = {
    properties = {
      ipSecurityRestrictionsDefaultAction    = "Deny"
      scmIpSecurityRestrictionsUseMain       = false
      scmIpSecurityRestrictionsDefaultAction = "Allow"
    }
  }

  depends_on = [azurerm_private_endpoint.private_tool]
}

output "MCP_SERVER_URL" { value = local.is_aks_hosting ? "${module.private_tool[0].url}/mcp" : "" }
output "PRIVATE_TOOL_NAME" { value = local.is_aks_hosting ? module.private_tool[0].name : "" }
