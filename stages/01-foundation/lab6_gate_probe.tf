# This closed-PR demonstration creates a plan fixture only when a test supplies it.
variable "lab6_gate_probe" {
  type = object({
    public_blob_access = bool
    shared_key_access  = bool
  })
  default = null
}

resource "azurerm_storage_account" "lab6_gate_probe" {
  count = var.lab6_gate_probe == null ? 0 : 1

  name                            = "stgrclab6gateprobe"
  resource_group_name             = "rg-lab6-gate-fixture"
  location                        = "eastus"
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  allow_nested_items_to_be_public = var.lab6_gate_probe.public_blob_access
  shared_access_key_enabled       = var.lab6_gate_probe.shared_key_access
}
