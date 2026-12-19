# The agent's guardrail (RAI policy) with Foundry's network egress controls, for Q3
# (docs/experiments/06-private-mcp-egress.md): no egress policy, Audit, or Enforced with an allow list whose one rule
# allows or denies the private MCP tool. Foundry's egress proxy enforces it outside the sandbox and logs each decision.
# https://learn.microsoft.com/azure/foundry/agents/how-to/add-hosted-agent-guardrails#network-egress-controls

variable "egress_policy_mode" {
  description = "Agent egress controls (EGRESS_POLICY_MODE): \"none\", \"Audit\" or \"Enforced\"; for new sessions."
  type        = string

  validation {
    condition     = contains(["none", "Audit", "Enforced"], var.egress_policy_mode)
    error_message = "egress_policy_mode must be \"none\", \"Audit\" or \"Enforced\"."
  }
}

variable "egress_private_tool_action" {
  description = "Egress rule for the private tool's host (EGRESS_PRIVATE_TOOL_ACTION): \"Allow\" or \"Deny\"."
  type        = string

  validation {
    condition     = contains(["Allow", "Deny"], var.egress_private_tool_action)
    error_message = "egress_private_tool_action must be \"Allow\" or \"Deny\"."
  }
}

locals {
  content_filters = flatten([
    for source in ["Prompt", "Completion"] : [
      for category in ["Hate", "Sexual", "Violence", "Selfharm"] : {
        name = category, severityThreshold = "Medium", blocking = true, enabled = true, source = source
      }
    ]
  ])
  jailbreak_filter = [{ name = "Jailbreak", blocking = true, enabled = true, source = "Prompt" }]

  # Default action Deny: an allow list. Foundry adds the rules its own platform traffic needs.
  egress_policy = var.egress_policy_mode == "none" ? {} : {
    egressPolicy = {
      mode          = var.egress_policy_mode
      defaultAction = "Deny"
      rules = [
        # Foundry's own rule allows only /api/projects/... on the account host; the sample calls the model at /openai/v1.
        {
          name     = "foundry-model"
          ruleType = "Fqdn"
          match    = { host = "${local.foundry_account_name}.services.ai.azure.com", path = "/openai/*" }
          action   = { actionType = "Allow" }
        },
        {
          name     = "private-mcp-tool"
          ruleType = "Fqdn"
          match    = { host = "${local.private_tool_name}.azurewebsites.net" }
          action   = { actionType = var.egress_private_tool_action }
        },
      ]
    }
  }
}

resource "azapi_resource" "agent_guardrail" {
  type                      = "Microsoft.CognitiveServices/accounts/raiPolicies@2026-09-01"
  name                      = "agent-guardrail"
  parent_id                 = azapi_resource.foundry_account.id
  schema_validation_enabled = false

  body = {
    properties = merge({
      mode           = "Blocking"
      basePolicyName = "Microsoft.DefaultV2"
      contentFilters = concat(local.content_filters, local.jailbreak_filter)
    }, local.egress_policy)
  }

  # One change at a time on the account (RequestConflict otherwise).
  depends_on = [azapi_resource.model_deployment]

  lifecycle {
    # Defender for AI, when enabled, adds its own filters; the egress policy is what this sample manages.
    ignore_changes = [body.properties.contentFilters]
  }
}

output "RAI_POLICY_ID" { value = azapi_resource.agent_guardrail.id }
