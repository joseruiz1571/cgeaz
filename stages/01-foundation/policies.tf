# Four policies, one initiative, assigned once at mg-grc-sandbox.
# Every subscription that ever joins the sandbox group inherits all of it. (CSF: GV.PO, PR.DS, PR.PS)

# --- 1. Require the `env` tag on resource groups (inventory hygiene; POA&M owner resolution) ---

resource "azurerm_policy_definition" "require_env_tag" {
  name                = "cge-require-env-tag-rg"
  display_name        = "Resource groups must carry an env tag"
  policy_type         = "Custom"
  mode                = "All"
  management_group_id = azurerm_management_group.sandbox.id

  parameters = jsonencode({
    effect = {
      type          = "String"
      allowedValues = ["Audit", "Deny", "Disabled"]
      defaultValue  = "Audit"
    }
  })

  # "if" is quoted in every policy rule below so checkov's HCL parser can read this file
  # (bare if fails to parse). Terraform encodes the same JSON either way.
  policy_rule = jsonencode({
    "if" = {
      allOf = [
        { field = "type", equals = "Microsoft.Resources/subscriptions/resourceGroups" },
        { field = "tags['env']", exists = "false" }
      ]
    }
    then = { effect = "[parameters('effect')]" }
  })
}

# --- 2. Deny public blob access on storage accounts (clear-cut, framework-mandated: earned Deny) ---

resource "azurerm_policy_definition" "deny_public_blob" {
  name                = "cge-deny-public-blob"
  display_name        = "Storage accounts must not allow public blob access"
  policy_type         = "Custom"
  mode                = "Indexed"
  management_group_id = azurerm_management_group.sandbox.id

  parameters = jsonencode({
    effect = {
      type          = "String"
      allowedValues = ["Audit", "Deny", "Disabled"]
      defaultValue  = "Deny"
    }
  })

  policy_rule = jsonencode({
    "if" = {
      allOf = [
        { field = "type", equals = "Microsoft.Storage/storageAccounts" },
        { field = "Microsoft.Storage/storageAccounts/allowBlobPublicAccess", equals = "true" }
      ]
    }
    then = { effect = "[parameters('effect')]" }
  })
}

# --- 3. deployIfNotExists: storage accounts missing diagnostic settings get them, routed to the GRC workspace ---
# Logging that enforces its own coverage. Remediation runs AS the identity in identity.tf.

resource "azurerm_policy_definition" "storage_diagnostics" {
  name                = "cge-dine-storage-diagnostics"
  display_name        = "Storage accounts must route diagnostics to the GRC workspace"
  policy_type         = "Custom"
  mode                = "Indexed"
  management_group_id = azurerm_management_group.sandbox.id

  parameters = jsonencode({
    workspaceId = {
      type     = "String"
      metadata = { displayName = "Log Analytics workspace resource ID" }
    }
  })

  policy_rule = jsonencode({
    "if" = {
      field  = "type"
      equals = "Microsoft.Storage/storageAccounts"
    }
    then = {
      effect = "DeployIfNotExists"
      details = {
        type = "Microsoft.Insights/diagnosticSettings"
        roleDefinitionIds = [
          # Monitoring Contributor
          "/providers/Microsoft.Authorization/roleDefinitions/749f88d5-cbae-40b8-bcfc-e573ddc772fa"
        ]
        existenceCondition = {
          allOf = [
            { field = "Microsoft.Insights/diagnosticSettings/workspaceId", equals = "[parameters('workspaceId')]" }
          ]
        }
        deployment = {
          properties = {
            mode = "incremental"
            parameters = {
              resourceName = { value = "[field('name')]" }
              workspaceId  = { value = "[parameters('workspaceId')]" }
              location     = { value = "[field('location')]" }
            }
            template = {
              "$schema"      = "https://schema.management.azure.com/schemas/2015-01-01/deploymentTemplate.json#"
              contentVersion = "1.0.0.0"
              parameters = {
                resourceName = { type = "string" }
                workspaceId  = { type = "string" }
                location     = { type = "string" }
              }
              resources = [
                {
                  type       = "Microsoft.Storage/storageAccounts/providers/diagnosticSettings"
                  apiVersion = "2021-05-01-preview"
                  name       = "[concat(parameters('resourceName'), '/Microsoft.Insights/ds-to-grc-workspace')]"
                  properties = {
                    workspaceId = "[parameters('workspaceId')]"
                    metrics = [
                      { category = "Transaction", enabled = true }
                    ]
                  }
                }
              ]
            }
          }
        }
      }
    }
  })
}

# --- 4. Management ports open to the internet (my control; see CONTROLS.md) ---
# Found in my own estate: nsg-fafo-open allows 22 and 3389 inbound from "Internet".
# Catches the rule whether it lives inline on the NSG or as a child securityRules
# resource, and whether ports/sources are a single value or a list.
# Starts at Audit. Deny earns its place after a clean compliance cycle (blast radius
# in CONTROLS.md). Known limit: an arbitrary range like "20-30" is not parsed; only an
# exact port, "*" and "0-65535" are caught.

locals {
  internet_sources = ["*", "Internet", "Any", "0.0.0.0/0"]
  all_ports        = ["*", "0-65535"]
  rule             = "Microsoft.Network/networkSecurityGroups/securityRules"
  inline           = "Microsoft.Network/networkSecurityGroups/securityRules[*]"
}

resource "azurerm_policy_definition" "mgmt_ports_internet" {
  name                = "cge-audit-mgmt-ports-internet"
  display_name        = "NSG rules must not allow management ports from the internet"
  policy_type         = "Custom"
  mode                = "All" # child securityRules resources carry no location, so not Indexed
  management_group_id = azurerm_management_group.sandbox.id

  parameters = jsonencode({
    effect = {
      type          = "String"
      allowedValues = ["Audit", "Deny", "Disabled"]
      defaultValue  = "Audit"
    }
    ports = {
      type         = "Array"
      defaultValue = ["22", "3389"]
      metadata     = { displayName = "Management ports (exact values)" }
    }
  })

  policy_rule = jsonencode({
    "if" = {
      anyOf = [
        # Rule defined as its own child resource
        {
          allOf = [
            { field = "type", equals = local.rule },
            { field = "${local.rule}/direction", equals = "Inbound" },
            { field = "${local.rule}/access", equals = "Allow" },
            {
              anyOf = [
                { field = "${local.rule}/sourceAddressPrefix", in = local.internet_sources },
                {
                  count = {
                    field = "${local.rule}/sourceAddressPrefixes[*]"
                    where = { field = "${local.rule}/sourceAddressPrefixes[*]", in = local.internet_sources }
                  }
                  greater = 0
                }
              ]
            },
            {
              anyOf = [
                { field = "${local.rule}/destinationPortRange", in = "[parameters('ports')]" },
                { field = "${local.rule}/destinationPortRange", in = local.all_ports },
                {
                  count = {
                    field = "${local.rule}/destinationPortRanges[*]"
                    where = {
                      anyOf = [
                        { field = "${local.rule}/destinationPortRanges[*]", in = "[parameters('ports')]" },
                        { field = "${local.rule}/destinationPortRanges[*]", in = local.all_ports }
                      ]
                    }
                  }
                  greater = 0
                }
              ]
            }
          ]
        },
        # Rule defined inline on the NSG
        {
          allOf = [
            { field = "type", equals = "Microsoft.Network/networkSecurityGroups" },
            {
              count = {
                field = local.inline
                where = {
                  allOf = [
                    { field = "${local.inline}.direction", equals = "Inbound" },
                    { field = "${local.inline}.access", equals = "Allow" },
                    {
                      anyOf = [
                        { field = "${local.inline}.sourceAddressPrefix", in = local.internet_sources },
                        {
                          count = {
                            field = "${local.inline}.sourceAddressPrefixes[*]"
                            where = { field = "${local.inline}.sourceAddressPrefixes[*]", in = local.internet_sources }
                          }
                          greater = 0
                        }
                      ]
                    },
                    {
                      anyOf = [
                        { field = "${local.inline}.destinationPortRange", in = "[parameters('ports')]" },
                        { field = "${local.inline}.destinationPortRange", in = local.all_ports },
                        {
                          count = {
                            field = "${local.inline}.destinationPortRanges[*]"
                            where = {
                              anyOf = [
                                { field = "${local.inline}.destinationPortRanges[*]", in = "[parameters('ports')]" },
                                { field = "${local.inline}.destinationPortRanges[*]", in = local.all_ports }
                              ]
                            }
                          }
                          greater = 0
                        }
                      ]
                    }
                  ]
                }
              }
              greater = 0
            }
          ]
        }
      ]
    }
    then = { effect = "[parameters('effect')]" }
  })
}

# --- The initiative: one assignment, whole-sandbox inheritance ---

resource "azurerm_management_group_policy_set_definition" "grc_baseline" {
  name                = "cge-grc-baseline"
  display_name        = "CGE-AZ GRC Baseline"
  policy_type         = "Custom"
  management_group_id = azurerm_management_group.sandbox.id

  parameters = jsonencode({
    tagEffect        = { type = "String", defaultValue = "Audit" }
    publicBlobEffect = { type = "String", defaultValue = "Deny" }
    mgmtPortsEffect  = { type = "String", defaultValue = "Audit" }
    workspaceId      = { type = "String" }
  })

  policy_definition_reference {
    policy_definition_id = azurerm_policy_definition.require_env_tag.id
    parameter_values = jsonencode({
      effect = { value = "[parameters('tagEffect')]" }
    })
  }

  policy_definition_reference {
    policy_definition_id = azurerm_policy_definition.deny_public_blob.id
    parameter_values = jsonencode({
      effect = { value = "[parameters('publicBlobEffect')]" }
    })
  }

  policy_definition_reference {
    policy_definition_id = azurerm_policy_definition.storage_diagnostics.id
    parameter_values = jsonencode({
      workspaceId = { value = "[parameters('workspaceId')]" }
    })
  }

  # Appended last with an explicit reference_id. The first three carry IDs Azure
  # generated by position; inserting a reference between them makes Azure reject the
  # set with DuplicateReferencesInPolicySet (hit on the first apply, 2026-12-06).
  policy_definition_reference {
    policy_definition_id = azurerm_policy_definition.mgmt_ports_internet.id
    reference_id         = "mgmtPortsInternet"
    parameter_values = jsonencode({
      effect = { value = "[parameters('mgmtPortsEffect')]" }
    })
  }
}

resource "azurerm_management_group_policy_assignment" "grc_baseline" {
  name                 = "cge-grc-baseline"
  display_name         = "CGE-AZ GRC Baseline"
  policy_definition_id = azurerm_management_group_policy_set_definition.grc_baseline.id
  management_group_id  = azurerm_management_group.sandbox.id
  location             = var.location

  parameters = jsonencode({
    tagEffect        = { value = var.tag_policy_effect }
    publicBlobEffect = { value = var.public_blob_policy_effect }
    mgmtPortsEffect  = { value = var.mgmt_ports_policy_effect }
    workspaceId      = { value = azurerm_log_analytics_workspace.grc.id }
  })

  # Remediation effects (deployIfNotExists) execute AS this identity.
  # Without this block, Terraform applies cleanly and remediation silently never runs.
  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.remediation.id]
  }
}
