# Gate rule: no broad role grants sneak into governance code — not even yours,
# not even at 2 AM with a deadline.
#
# Matches by role name AND by role definition ID. A grant written with
# role_definition_id = ".../roleDefinitions/b24988ac-..." is the same Contributor
# grant; checking names alone let it through (found in review, 2026-12-06;
# proven by broad_roles_test.rego).
package main

import rego.v1

broad_roles := {"Owner", "Contributor"}

# Built-in role definition GUIDs (the same in every tenant).
broad_role_ids := {
	"8e3af657-a8ff-443c-a75c-2fe8c4bcb635": "Owner",
	"b24988ac-6180-42a0-ab88-20f7382dd24c": "Contributor",
}

broad_grant(after) := after.role_definition_name if {
	after.role_definition_name in broad_roles
}

broad_grant(after) := name if {
	some guid, name in broad_role_ids
	endswith(lower(after.role_definition_id), concat("", ["/roledefinitions/", guid]))
}

deny contains msg if {
	some rc in input.resource_changes
	rc.type == "azurerm_role_assignment"
	rc.change.actions[_] != "delete"
	role := broad_grant(rc.change.after)
	msg := sprintf("%s: %s at any scope is not a whitelist — use a granular role", [rc.address, role])
}
