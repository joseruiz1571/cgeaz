# Detector 2 of 2: who touched reality? (Detector 1 is .github/workflows/drift.yml.)
# Two log search alert rules on the Activity Log that already routes to law-grc-sandbox
# (labs/02-toolkit/route-activity-log.sh), and one action group that emails the owner.
# What the rules flag, what they miss and what they cost: docs/CONTROLS.md. (CSF: DE.CM, DE.AE)

# blast radius: sends email to var.owner_email and nothing else. Cannot read, change
# or delete any resource. rollback: delete this file and apply; the alert history
# stays in Azure Monitor for its normal retention.
resource "azurerm_monitor_action_group" "tripwire" {
  name                = "ag-grc-tripwire"
  resource_group_name = azurerm_resource_group.sandbox.name
  short_name          = "grc-tripwire"

  email_receiver {
    name                    = "owner"
    email_address           = var.owner_email
    use_common_alert_schema = true
  }

  tags = {
    env     = var.environment
    purpose = "tripwire"
  }
}

# Fires when a control-plane write or delete succeeds anywhere in the subscription and
# the caller is not the remediation identity or Azure's own platform services.
# Every human change alerts, including your own terraform apply: the Activity Log
# records Terraform and the az CLI under the same Azure CLI client app, so the rule
# cannot tell them apart. An email you cannot match to an apply you just ran is the
# out-of-band change.
#
# Stateful (auto_mitigation_enabled): per Microsoft's docs, one email when it fires,
# none while it stays open, and one when it resolves after two or three quiet 15-minute
# periods. Observed 2026-12-08 (evidence/09-tripwire-drill.txt). The 30-minute window
# overlaps the frequency so
# a row that lands late is still counted. Ingestion lag in this workspace peaked at 14.5
# minutes (median 6.5) across 1,125 rows from 2026-11-23 to 2026-12-06.
#
# blast radius: reads law-grc-sandbox with the permissions of whoever last applied
# this rule. Cannot change anything.
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "out_of_band_change" {
  name                 = "alert-grc-out-of-band-change"
  display_name         = "Tripwire: someone changed the estate"
  description          = "A successful write or delete in the subscription by a person or an unexpected identity. If it is not an apply you just ran, it is an out-of-band change: run the KQL in labs/02-toolkit/README.md and compare with drift.yml."
  resource_group_name  = azurerm_resource_group.sandbox.name
  location             = var.location
  scopes               = [azurerm_log_analytics_workspace.grc.id]
  severity             = 2
  evaluation_frequency = "PT15M"
  window_duration      = "PT30M"

  auto_mitigation_enabled = true

  criteria {
    query                   = <<-KQL
      AzureActivity
      | where CategoryValue == "Administrative"
      | where ActivityStatusValue == "Success"
      | where OperationNameValue endswith "/WRITE" or OperationNameValue endswith "/DELETE"
      | extend CallerType = tostring(parse_json(Claims).idtyp)
      | where Caller != "${azurerm_user_assigned_identity.remediation.principal_id}"
      | where not(CallerType == "app" and (OperationNameValue startswith "MICROSOFT.SECURITY/" or ResourceGroup =~ "NetworkWatcherRG"))
      | project TimeGenerated, Caller, CallerType, OperationNameValue, ResourceGroup, _ResourceId
    KQL
    time_aggregation_method = "Count"
    operator                = "GreaterThan"
    threshold               = 0

    failing_periods {
      minimum_failing_periods_to_trigger_alert = 1
      number_of_evaluation_periods             = 1
    }
  }

  action {
    action_groups = [azurerm_monitor_action_group.tripwire.id]
    email_subject = "CGE-AZ tripwire: a change reached the estate"
  }

  tags = {
    env     = var.environment
    purpose = "tripwire"
  }
}

# Fires when the workspace has received no Activity Log rows at all for two days.
# The nightly drift job alone writes rows every day (its plan lists storage, Cosmos and
# workspace keys), so silence means the routing broke, someone removed it, or the drift
# job stopped calling Azure. Without this rule, a tripwire that went blind would look
# exactly like a quiet estate.
#
# blast radius: same as above; reads the workspace only.
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "tripwire_blind" {
  name                 = "alert-grc-tripwire-blind"
  display_name         = "Tripwire: no Activity Log rows for two days"
  description          = "law-grc-sandbox received no AzureActivity rows in 48 hours. Check the subscription diagnostic setting ds-activity-to-law and the drift-detection run history."
  resource_group_name  = azurerm_resource_group.sandbox.name
  location             = var.location
  scopes               = [azurerm_log_analytics_workspace.grc.id]
  severity             = 1
  evaluation_frequency = "PT15M"
  window_duration      = "P2D"

  auto_mitigation_enabled = true

  criteria {
    query                   = <<-KQL
      AzureActivity
      | summarize Rows = count()
      | where Rows == 0
    KQL
    time_aggregation_method = "Count"
    operator                = "GreaterThan"
    threshold               = 0

    failing_periods {
      minimum_failing_periods_to_trigger_alert = 1
      number_of_evaluation_periods             = 1
    }
  }

  action {
    action_groups = [azurerm_monitor_action_group.tripwire.id]
    email_subject = "CGE-AZ tripwire is blind: no Activity Log for two days"
  }

  tags = {
    env     = var.environment
    purpose = "tripwire"
  }
}
