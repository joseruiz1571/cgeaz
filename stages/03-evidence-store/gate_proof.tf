# GATE PROOF. DO NOT MERGE. This file exists only on a test pull request.
# It plans a storage account that breaks two of this repo's own rules (policy/storage.rego):
# public blob access on, and shared keys on. The compliance-gate should refuse the plan.
# It is never applied. The pull request is closed unmerged once the gate has failed.
resource "azurerm_storage_account" "gate_proof" {
  name                     = "stgateproofdonotapply"
  resource_group_name      = local.evidence_rg
  location                 = var.location
  account_tier             = "Standard"
  account_replication_type = "LRS"

  allow_nested_items_to_be_public = true
  shared_access_key_enabled       = true
}
