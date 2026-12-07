# TFLint config for the five stages under stages/. How to run it: docs/TIER0-TOOLS.md.
# The terraform ruleset ships inside the tflint binary. The azurerm ruleset is a plugin
# that "tflint --init" downloads and verifies (GitHub artifact attestation, then checksum).

config {
  # Follow module calls. There are none today; this keeps the check honest if one is added.
  call_module_type = "local"
}

plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

plugin "azurerm" {
  enabled = true
  version = "0.33.0"
  source  = "github.com/terraform-linters/tflint-ruleset-azurerm"
}
