locals {
  evidence_rg  = data.terraform_remote_state.foundation.outputs.evidence_resource_group_name
  subscription = data.terraform_remote_state.foundation.outputs.subscription_id
  # CI plans as its own identity. Pin the human deployer so that is not read as drift.
  deployer_id = coalesce(var.deployer_object_id, data.azurerm_client_config.current.object_id)
  common_tags = {
    env     = var.environment
    purpose = "grc-evidence-plane"
  }
}

resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

# --- Cosmos DB: the evidence database we OWN. Serverless; pennies at lab scale. ---

resource "azurerm_cosmosdb_account" "evidence" {
  #checkov:skip=CKV_AZURE_99:Needs an IP or VNet filter. Consumption has no VNet path; ip_range_filter 0.0.0.0 would pass but admits every Azure datacenter, and laptop and portal access would need maintained IP rules (docs/TIER0-TOOLS.md, C6)
  #checkov:skip=CKV_AZURE_101:Consumption Functions reach Cosmos over its public endpoint; keys are off, so every call needs Entra ID (docs/TIER0-TOOLS.md, C6)
  #checkov:skip=CKV_AZURE_100:key_vault_key_id forces a new account, which would destroy the evidence database (docs/TIER0-TOOLS.md, C7)
  #checkov:skip=CKV_AZURE_140:False positive, checkov reads the deprecated local_authentication_disabled; local_authentication_enabled = false is set below (docs/TIER0-TOOLS.md, C8)
  name                = "cosmos-grc-evidence-${random_string.suffix.result}"
  location            = var.location
  resource_group_name = local.evidence_rg
  offer_type          = "Standard"
  kind                = "GlobalDocumentDB"

  # Identity-only access: no key-based auth against the evidence database.
  # local_authentication_disabled was deprecated in favour of local_authentication_enabled
  # (removed in azurerm v5.0); the boolean inverts, so disabled=true becomes enabled=false.
  local_authentication_enabled = false

  # With keys off this is belt and braces: it also stops anyone with an account key from
  # changing databases, containers or throughput. Terraform and the Functions use Entra ID.
  access_key_metadata_writes_enabled = false

  capabilities {
    name = "EnableServerless"
  }

  consistency_policy {
    consistency_level = "Session"
  }

  geo_location {
    location          = var.location
    failover_priority = 0
  }

  tags = local.common_tags

  lifecycle {
    prevent_destroy = true # evidence is the asset; teardown steps are in docs/SETUP.md
  }
}

resource "azurerm_cosmosdb_sql_database" "grc" {
  name                = "grc"
  resource_group_name = local.evidence_rg
  account_name        = azurerm_cosmosdb_account.evidence.name

  lifecycle {
    prevent_destroy = true # evidence is the asset; teardown steps are in docs/SETUP.md
  }
}

# assessments: one document per finding per run. Partitioned by /subscriptionId.
resource "azurerm_cosmosdb_sql_container" "assessments" {
  name                = "assessments"
  resource_group_name = local.evidence_rg
  account_name        = azurerm_cosmosdb_account.evidence.name
  database_name       = azurerm_cosmosdb_sql_database.grc.name
  partition_key_paths = ["/subscriptionId"]

  lifecycle {
    prevent_destroy = true # evidence is the asset; teardown steps are in docs/SETUP.md
  }
}

# frameworks: CSF 2.0 functions and categories, seeded by labs/04-evidence/seed_frameworks.py; nothing reads it yet.
resource "azurerm_cosmosdb_sql_container" "frameworks" {
  name                = "frameworks"
  resource_group_name = local.evidence_rg
  account_name        = azurerm_cosmosdb_account.evidence.name
  database_name       = azurerm_cosmosdb_sql_database.grc.name
  partition_key_paths = ["/frameworkId"]

  lifecycle {
    prevent_destroy = true # evidence is the asset; teardown steps are in docs/SETUP.md
  }
}

# mappings: intended crosswalk (assessment to control per framework); nothing writes or reads it yet.
resource "azurerm_cosmosdb_sql_container" "mappings" {
  name                = "mappings"
  resource_group_name = local.evidence_rg
  account_name        = azurerm_cosmosdb_account.evidence.name
  database_name       = azurerm_cosmosdb_sql_database.grc.name
  partition_key_paths = ["/frameworkId"]

  lifecycle {
    prevent_destroy = true # evidence is the asset; teardown steps are in docs/SETUP.md
  }
}

# --- Evidence artifact storage: WORM reports container, zero shared keys. ---

resource "azurerm_storage_account" "evidence" {
  #checkov:skip=CKV_AZURE_33:No queues are used here. The inline queue_properties block is deprecated in azurerm 4.81; its replacement resource would add an object and checkov reads only the inline block (docs/TIER0-TOOLS.md, C1)
  #checkov:skip=CKV_AZURE_59:The reporting Function (Consumption) writes here over the public endpoint; shared keys are off, so every call needs Entra ID (docs/TIER0-TOOLS.md, C2)
  name                     = "stgrcevid${random_string.suffix.result}"
  resource_group_name      = local.evidence_rg
  location                 = var.location
  account_tier             = "Standard"
  account_replication_type = "GRS" # second region for reports that cannot be rewritten; in-place from LRS (docs/TIER0-TOOLS.md, F4)
  min_tls_version          = "TLS1_2"

  # The store's front door has one kind of lock: identity.
  shared_access_key_enabled       = false
  allow_nested_items_to_be_public = false

  blob_properties {
    versioning_enabled = true
  }

  tags = local.common_tags

  lifecycle {
    prevent_destroy = true # evidence is the asset; teardown steps are in docs/SETUP.md
  }
}

resource "azurerm_storage_container" "reports" {
  name               = "reports"
  storage_account_id = azurerm_storage_account.evidence.id

  lifecycle {
    prevent_destroy = true # evidence is the asset; teardown steps are in docs/SETUP.md
  }
}

# WORM: write once, read many. Not access control — a platform guarantee.
resource "azurerm_storage_container_immutability_policy" "reports_worm" {
  # resource_manager_id was deprecated on azurerm_storage_container; id now returns the
  # resource-manager ID this argument expects.
  storage_container_resource_manager_id = azurerm_storage_container.reports.id
  immutability_period_in_days           = var.reports_retention_days
  # Unlocked for the course so teardown works. Production locks it — after which
  # nobody, including Microsoft, can shorten or remove it.
}

# The deployer needs blob DATA-plane access to verify WORM behavior and upload seeds —
# Owner is control-plane only (the 01_02 lesson, in production form).
data "azurerm_client_config" "current" {}

resource "azurerm_role_assignment" "deployer_blob_data" {
  scope                = azurerm_storage_account.evidence.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = local.deployer_id
}

# The deployer also runs labs/04's seed script, which writes the frameworks container,
# so it gets the Cosmos data-plane contributor role. Same reasoning as the blob role above.
resource "azurerm_cosmosdb_sql_role_assignment" "deployer_cosmos_write" {
  resource_group_name = local.evidence_rg
  account_name        = azurerm_cosmosdb_account.evidence.name
  role_definition_id  = "${azurerm_cosmosdb_account.evidence.id}/sqlRoleDefinitions/00000000-0000-0000-0000-000000000002"
  principal_id        = local.deployer_id
  scope               = azurerm_cosmosdb_account.evidence.id
}
