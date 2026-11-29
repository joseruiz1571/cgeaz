mock_provider "azurerm" {}

variables {
  owner_email = "fixture@example.invalid"
}

run "compliant" {
  command = plan
  plan_options {
    target = [azurerm_storage_account.lab6_gate_probe]
  }
  variables {
    lab6_gate_probe = { public_blob_access = false, shared_key_access = false }
  }
}

run "noncompliant" {
  command = plan
  plan_options {
    target = [azurerm_storage_account.lab6_gate_probe]
  }
  variables {
    lab6_gate_probe = { public_blob_access = true, shared_key_access = true }
  }
}
