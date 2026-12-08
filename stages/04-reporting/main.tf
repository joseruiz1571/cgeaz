locals {
  evidence_rg      = data.terraform_remote_state.foundation.outputs.evidence_resource_group_name
  cosmos_endpoint  = data.terraform_remote_state.evidence.outputs.cosmos_endpoint
  cosmos_id        = data.terraform_remote_state.evidence.outputs.cosmos_account_id
  cosmos_name      = data.terraform_remote_state.evidence.outputs.cosmos_account_name
  evidence_storage = data.terraform_remote_state.evidence.outputs.evidence_storage_account
  common_tags = {
    env     = var.environment
    purpose = "grc-reporting"
  }
}

resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

data "azurerm_storage_account" "evidence" {
  name                = local.evidence_storage
  resource_group_name = local.evidence_rg
}

# tflint skip: course teardown is terraform destroy per stage, so prevent_destroy stays off (docs/TIER0-TOOLS.md, L1).
# tflint-ignore: azurerm_resources_missing_prevent_destroy
resource "azurerm_storage_account" "func_internal" {
  #checkov:skip=CKV_AZURE_33:Runtime scratch account with no queues of ours; the queue_properties block is deprecated in azurerm 4.81 (docs/TIER0-TOOLS.md, C1)
  #checkov:skip=CKV_AZURE_59:Consumption Functions have no private endpoint or VNet path, and the Functions host needs this account reachable (docs/TIER0-TOOLS.md, C2)
  #checkov:skip=CKV_AZURE_206:LRS on purpose for lab cost; this account holds only Functions runtime scratch (docs/TIER0-TOOLS.md, C3)
  name                            = "stgrcrpt${random_string.suffix.result}"
  resource_group_name             = local.evidence_rg
  location                        = var.functions_location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  tags                            = local.common_tags
}

resource "azurerm_service_plan" "reporting" {
  #checkov:skip=CKV_AZURE_225:Zone redundancy is not supported on the Consumption (Y1) plan (docs/TIER0-TOOLS.md, C4)
  #checkov:skip=CKV_AZURE_212:Consumption instances are added and removed by the Functions host, there is no minimum to set (docs/TIER0-TOOLS.md, C4)
  name                = "asp-grc-reporting-${var.environment}"
  resource_group_name = local.evidence_rg
  location            = var.functions_location
  os_type             = "Linux"
  sku_name            = "Y1"
  tags                = local.common_tags
}

resource "azurerm_linux_function_app" "reporting" {
  #checkov:skip=CKV_AZURE_221:Needs public_network_access_enabled = false, which has no private endpoint on Consumption (reasoned: it also blocks the zip deploy and the lab curl calls). ip_restriction would not clear this check (docs/TIER0-TOOLS.md, C5)
  name                       = "func-grc-reporting-${random_string.suffix.result}"
  resource_group_name        = local.evidence_rg
  location                   = var.functions_location
  service_plan_id            = azurerm_service_plan.reporting.id
  https_only                 = true # the HTTP triggers take a function key, so keep them off plain HTTP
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
    "COSMOS_ENDPOINT"                = local.cosmos_endpoint
    "COSMOS_DATABASE"                = "grc"
    "REPORTS_ACCOUNT_URL"            = data.azurerm_storage_account.evidence.primary_blob_endpoint
    "REPORTS_CONTAINER"              = "reports"
    "SCM_DO_BUILD_DURING_DEPLOYMENT" = "true"
    "ENABLE_ORYX_BUILD"              = "true"
  }

  tags = local.common_tags

  # Zip deploys remove this build flag after each upload. Ignore only this one setting.
  lifecycle {
    ignore_changes = [app_settings["ENABLE_ORYX_BUILD"]]
  }
}

# --- The reporting identity's whitelist — the mirror image of the collector's. ---
# Cosmos READ (built-in Data Reader), Blob WRITE into the WORM container. No path to
# live platform data: no Security Reader, no Cosmos write. SoD, enforced by scopes.

resource "azurerm_cosmosdb_sql_role_assignment" "reporter_cosmos_read" {
  resource_group_name = local.evidence_rg
  account_name        = local.cosmos_name
  role_definition_id  = "${local.cosmos_id}/sqlRoleDefinitions/00000000-0000-0000-0000-000000000001"
  principal_id        = azurerm_linux_function_app.reporting.identity[0].principal_id
  scope               = local.cosmos_id
}

resource "azurerm_role_assignment" "reporter_blob_write" {
  scope                = data.azurerm_storage_account.evidence.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_linux_function_app.reporting.identity[0].principal_id
}

output "reporting_function_app" {
  value = azurerm_linux_function_app.reporting.name
}

output "reporter_principal_id" {
  value = azurerm_linux_function_app.reporting.identity[0].principal_id
}
