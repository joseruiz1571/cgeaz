# --- The collector Function App: timer-triggered Python, managed identity, zero keys. ---
# One app for collectors, a separate app (stage 04) for reporting: the Function App is
# the identity boundary, and no identity both writes evidence and generates reports.

# Internal plumbing storage for the Functions runtime (NOT the evidence store —
# that account has shared keys disabled; this one is the app's own scratch space).
# tflint skip: course teardown is terraform destroy per stage, so prevent_destroy stays off (docs/TIER0-TOOLS.md, L1).
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_storage_account" "func_internal" {
  #checkov:skip=CKV_AZURE_33:Runtime scratch account with no queues of ours; the queue_properties block is deprecated in azurerm 4.81 (docs/TIER0-TOOLS.md, C1)
  #checkov:skip=CKV_AZURE_59:Consumption Functions have no private endpoint or VNet path, and the Functions host needs this account reachable (docs/TIER0-TOOLS.md, C2)
  #checkov:skip=CKV_AZURE_206:LRS on purpose for lab cost; this account holds only Functions runtime scratch (docs/TIER0-TOOLS.md, C3)
  name                            = "stgrcfunc${random_string.suffix.result}"
  resource_group_name             = local.evidence_rg
  location                        = var.functions_location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  tags                            = local.common_tags
}

resource "azurerm_service_plan" "collectors" {
  #checkov:skip=CKV_AZURE_225:Zone redundancy is not supported on the Consumption (Y1) plan (docs/TIER0-TOOLS.md, C4)
  #checkov:skip=CKV_AZURE_212:Consumption instances are added and removed by the Functions host, there is no minimum to set (docs/TIER0-TOOLS.md, C4)
  name                = "asp-grc-collectors-${var.environment}"
  resource_group_name = local.evidence_rg
  location            = var.functions_location
  os_type             = "Linux"
  sku_name            = "Y1" # Consumption: pay per execution. Pennies.
  tags                = local.common_tags
}

resource "azurerm_linux_function_app" "collectors" {
  #checkov:skip=CKV_AZURE_221:Needs public_network_access_enabled = false, which has no private endpoint on Consumption (reasoned: it also blocks the zip deploy and the lab curl calls). ip_restriction would not clear this check (docs/TIER0-TOOLS.md, C5)
  name                       = "func-grc-collectors-${random_string.suffix.result}"
  resource_group_name        = local.evidence_rg
  location                   = var.functions_location
  service_plan_id            = azurerm_service_plan.collectors.id
  https_only                 = true # the HTTP trigger takes a function key, so keep it off plain HTTP
  storage_account_name       = azurerm_storage_account.func_internal.name
  storage_account_access_key = azurerm_storage_account.func_internal.primary_access_key

  identity {
    type = "SystemAssigned"
  }

  site_config {
    application_stack {
      python_version = "3.11"
    }
  }

  app_settings = {
    "COSMOS_ENDPOINT"                = azurerm_cosmosdb_account.evidence.endpoint
    "COSMOS_DATABASE"                = azurerm_cosmosdb_sql_database.grc.name
    "SUBSCRIPTION_ID"                = local.subscription
    "SCM_DO_BUILD_DURING_DEPLOYMENT" = "true"
    "ENABLE_ORYX_BUILD"              = "true"
  }

  tags = local.common_tags

  # Zip deploys remove this build flag after each upload. Ignore only this one setting.
  lifecycle {
    ignore_changes = [app_settings["ENABLE_ORYX_BUILD"]]
  }
}

# --- The collector identity's whitelist: read posture, write evidence. Nothing else. ---

# Security Reader at the subscription: read Defender assessments, change nothing.
resource "azurerm_role_assignment" "collector_security_reader" {
  scope                = "/subscriptions/${local.subscription}"
  role_definition_name = "Security Reader"
  principal_id         = azurerm_linux_function_app.collectors.identity[0].principal_id
}

# Cosmos data-plane write. "Cosmos DB Built-in Data Contributor" (00000000-0000-0000-0000-000000000002)
# is a Cosmos-native data-plane role, not an ARM role — control plane vs data plane, again.
resource "azurerm_cosmosdb_sql_role_assignment" "collector_cosmos_write" {
  resource_group_name = local.evidence_rg
  account_name        = azurerm_cosmosdb_account.evidence.name
  role_definition_id  = "${azurerm_cosmosdb_account.evidence.id}/sqlRoleDefinitions/00000000-0000-0000-0000-000000000002"
  principal_id        = azurerm_linux_function_app.collectors.identity[0].principal_id
  scope               = azurerm_cosmosdb_account.evidence.id
}
