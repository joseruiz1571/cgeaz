package main

import rego.v1

grant(after) := {"resource_changes": [{
	"address": "azurerm_role_assignment.x",
	"type": "azurerm_role_assignment",
	"change": {"actions": ["create"], "after": after},
}]}

test_blocks_contributor_by_name if {
	count(deny) == 1 with input as grant({"role_definition_name": "Contributor"})
}

test_blocks_contributor_by_id if {
	count(deny) == 1 with input as grant({"role_definition_id": "/providers/Microsoft.Authorization/roleDefinitions/b24988ac-6180-42a0-ab88-20f7382dd24c"})
}

test_blocks_owner_by_subscription_scoped_id if {
	count(deny) == 1 with input as grant({"role_definition_id": "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Authorization/roleDefinitions/8E3AF657-A8FF-443C-A75C-2FE8C4BCB635"})
}

test_allows_granular_role_by_name if {
	count(deny) == 0 with input as grant({"role_definition_name": "Security Reader"})
}

test_allows_granular_role_by_id if {
	# Monitoring Contributor: "Contributor" in the name, not a broad grant
	count(deny) == 0 with input as grant({"role_definition_id": "/providers/Microsoft.Authorization/roleDefinitions/749f88d5-cbae-40b8-bcfc-e573ddc772fa"})
}

test_allows_deleting_a_broad_grant if {
	count(deny) == 0 with input as {"resource_changes": [{
		"address": "azurerm_role_assignment.x",
		"type": "azurerm_role_assignment",
		"change": {"actions": ["delete"], "after": null},
	}]}
}
