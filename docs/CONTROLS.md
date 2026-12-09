# Control Mappings

Every policy, collector, and gate rule in this repo, mapped to the NIST CSF 2.0
category it serves. This file is what turns the repo from code into a control catalog,
and it's a first-class criterion on the capstone rubric.

Each row names the file it lives in. Effects and parameter values were compared with
the live management group and subscription on 2026-12-09 (`az policy assignment`,
`az policy set-definition` and `az policy definition list`, read only). The reasons
behind design choices that exist only as code comments are in
[ARCHITECTURE.md](ARCHITECTURE.md) section 7.

## Where the framework mapping lives

The control-to-CSF mapping in this repo is the CSF column of the tables below, plus two
code comments that carry the same tags: `(CSF: GV.PO, PR.DS, PR.PS)` at
`stages/01-foundation/policies.tf` line 2 and `(CSF: DE.CM, DE.AE)` at
`stages/01-foundation/tripwire.tf` line 4. It is prose, not data. Nothing reads it.

The `mappings` container in Cosmos is defined (`stages/03-evidence-store/main.tf`, lines
96 to 107) and is not used: no script in the repo writes to it and no Function reads it.
The reporter opens the `assessments` container only
(`functions/reports/function_app.py`, lines 38 to 48), and no assessment document carries
a framework control ID (the fields are at `functions/collect_assessments/function_app.py`,
lines 74 to 87). So the reports are not produced per framework, and "collect once, map to
every framework" is not built. The `frameworks` container is seeded with 7 documents
(6 CSF functions and 1 framework record, `labs/04-evidence/seed_frameworks.py`, lines 43
to 64) and nothing reads it either. What would make the crosswalk real: a script that
writes one `mappings` document per assessment ID and control ID, the reporter reading it
by `frameworkId`, and a deploy of the reporter Function.

The one framework mapping Azure itself holds is the built-in NIST CSF v2.0 initiative
assigned to the subscription in stage 02 (see the Stage 02 table). That mapping is
Microsoft's, it lives in Azure Policy compliance, and it is not copied into Cosmos.

## Stage 01: Foundation

| Component | What it does | CSF 2.0 | Where |
|---|---|---|---|
| Management group hierarchy `mg-grc` > `mg-grc-sandbox` | Controls inherit to every current and future subscription: compliance by design | GV.PO, GV.OC | `stages/01-foundation/main.tf` 5 to 16 |
| Initiative `cge-grc-baseline` and its one assignment at `mg-grc-sandbox` | Bundles the four custom definitions below. Effects are set by variables: tag rule `Audit`, public blob `Deny`, management ports `Audit`; the diagnostics definition has no effect parameter and is always DeployIfNotExists. The assignment carries a user-assigned identity so the DeployIfNotExists remediation can run. Live values match | GV.PO, GV.OC | `stages/01-foundation/policies.tf` 266 to 332; `variables.tf` 18 to 46 |
| `cge-require-env-tag-rg` (Audit, mode All) | Flags resource groups with no `env` tag. It checks `env` only. It does not check an owner tag, and nothing in the POA&M reads tags (see the Stage 04 table) | ID.AM | `policies.tf` 6 to 32 |
| `cge-deny-public-blob` (Deny, mode Indexed) | Refuses a storage account whose `allowBlobPublicAccess` is `true`, at the API, before the resource exists | PR.DS | `policies.tf` 36 to 60 |
| `cge-audit-mgmt-ports-internet` (Audit, mode All), **mine** | Flags NSG rules that allow SSH (22) or RDP (3389) inbound from the internet, inline or as child rules | PR.PS, PR.AA, DE.CM | `policies.tf` 142 to 262 |
| `cge-dine-storage-diagnostics` (DeployIfNotExists, mode Indexed) | A storage account with no diagnostic setting pointing at `law-grc-sandbox` gets one, named `ds-to-grc-workspace`. The template turns on the `Transaction` metric only and sets no log categories. Runs as the remediation identity with Monitoring Contributor | PR.PS, DE.CM | `policies.tf` 65 to 132 |
| Remediation identity `id-grc-remediation-<env>` (user-assigned) | Every automated change has a named, auditable author. Its only role from this stage is Monitoring Contributor at `mg-grc-sandbox`; stage 06 adds Storage Account Contributor when the mode is not `audit` | PR.AA, GV.RR | `identity.tf` 5 to 22 |
| Log Analytics workspace `law-grc-sandbox` | Central, queryable Activity Log that the tripwire reads. Workspace retention is 30 days in code. On 2026-12-09 the `AzureActivity` table reported 90 days (`az monitor log-analytics workspace table show`); no Terraform in this repo sets that table value. The routing of the Activity Log into the workspace is a lab script, not Terraform, so `drift.yml` does not watch it | DE.CM, PR.PS | `main.tf` 32 to 42; `labs/02-toolkit/route-activity-log.sh` |
| Alert rule `alert-grc-out-of-band-change` (severity 2) | Emails the owner when a person or an unexpected identity makes a successful write or delete in the subscription. Detail in "The tripwire" below | DE.CM, DE.AE | `tripwire.tf` 42 to 85 |
| Alert rule `alert-grc-tripwire-blind` (severity 1) | Emails the owner when the workspace receives no `AzureActivity` rows for 48 hours, so a blind tripwire does not look like a quiet estate | DE.CM, DE.AE | `tripwire.tf` 94 to 132 |
| Action group `ag-grc-tripwire` | One email receiver, the address in `owner_email`. Changes nothing | DE.AE | `tripwire.tf` 9 to 24 |

## Stage 02: Activation

| Component | What it does | CSF 2.0 | Where |
|---|---|---|---|
| Defender for Cloud plans `StorageAccounts` (subplan `DefenderForStorageV2`) and `KeyVaults` (subplan `PerKeyVault`) at Standard | Discovery: `azapi` data sources read each baseline plan's current tier into the `current_plan_tiers` and `activation_needed` outputs, an inventory that does not key the resource. The pricing resource sets every baseline plan to Standard, so Terraform changes only a plan that is not already Standard. These two plans are the whole baseline. Both read Standard on 2026-12-09 (`az security pricing list`) | DE.CM, ID.RA | `stages/02-activation/main.tf` 38 to 78; `variables.tf` 1 to 8 |
| `nist-csf-20`, the built-in "NIST CSF v2.0" initiative (102 definitions), assigned to the subscription | Microsoft's built-in CSF v2.0 policy set. Its effects are Microsoft's; this repo sets none and has not reviewed them. It has no identity block (live: none) | GV.OV, ID.RA | `main.tf` 84 to 89 |

## Stage 03: Evidence Store

| Component | What it does | CSF 2.0 | Where |
|---|---|---|---|
| Cosmos DB `assessments` | One document per Defender assessment per run, partitioned by `/subscriptionId`. The only container anything reads or writes at run time | GV.OV, ID.RA | `stages/03-evidence-store/main.tf` 71 to 81 |
| Cosmos DB `frameworks` | Seeded with 7 documents (the CSF 2.0 functions and category IDs). Not read by any code | GV.OV | `main.tf` 84 to 94; `labs/04-evidence/seed_frameworks.py` |
| Cosmos DB `mappings` | Defined. No code writes it and no code reads it. See "Where the framework mapping lives" above | none yet | `main.tf` 97 to 107 |
| Cosmos DB account | Serverless, local (key) authentication off, `prevent_destroy` on | PR.AA, PR.DS | `main.tf` 20 to 58 |
| Evidence storage account | Shared keys off, no public blob access, TLS 1.2, GRS, blob versioning, `prevent_destroy` on | PR.DS, PR.AA | `main.tf` 111 to 134 |
| WORM immutability policy on `reports` | Artifacts tamper-proof by platform guarantee. Retention is `reports_retention_days`, default 90, and the policy is left unlocked so the course teardown works | PR.DS | `main.tf` 146 to 153; `variables.tf` 24 to 28 |
| Shared keys disabled + data-plane RBAC | Identity or nothing on the evidence account and Cosmos: no credentials to steal or rotate. The two Function runtime storage accounts are the exception: they keep keys because both Function apps are configured with the account key (`storage_account_access_key`), and `storage.rego` exempts `func_internal` for that reason | PR.AA | `main.tf` 34, 122; `collector.tf` 5 to 21 |
| Collector Function (Security Reader + Cosmos write only) | Timer at 05:00 UTC plus a function-key HTTP trigger. Reads Defender assessments, writes evidence with `runId` and `collectedAt`; cannot alter what it observes. It has no retry: one failed Defender call ends the run and a run that dies partway leaves its partial documents. The store holds no run stamped 2026-12-08T05:00Z (read with `evidence/queries/reproduce-sar.ts` on 2026-12-09); the cause is not known, and `collector.tf` sets no Application Insights | DE.CM, ID.RA | `collector.tf` 34 to 87; `functions/collect_assessments/function_app.py` 29 to 110 |
| Collector/reporter identity split | The recorder of facts cannot author the narrative: SoD by role scopes | PR.AA, GV.RR | `collector.tf` 70 to 87; `stages/04-reporting/main.tf` 88 to 104 |

## Stage 04: Reporting

| Component | What it does | CSF 2.0 | Where |
|---|---|---|---|
| Reporter identity (Cosmos Built-in Data Reader, Storage Blob Data Contributor on the evidence account) | Reads evidence, writes reports, has no path to live platform data | PR.AA, GV.RR | `stages/04-reporting/main.tf` 92 to 104 |
| POA&M generator (daily 06:00 UTC, xlsx and json) | One row per `Unhealthy` assessment in the newest run, worst severity first. Due date is the day the report runs plus the SLA from severity: High 30, Medium 90, Low 180 days, so a finding that stays open gets a later date in each daily report. A missing severity is written as Medium but sorted after Low (lines 35, 91 to 92). The Owner column is the literal text `resource-group owner tag` in every item, not a lookup: no tag is read. The comment on line 101 (`# resolved during Domain 5's lab extension`) is the course starter's, and no code in this repo does what it says. The 2026-12-09 report (`poam-2026-12-09.json`, read from the `reports` container) has 74 items and one distinct owner value | ID.IM, GV.RM | `functions/reports/function_app.py` 28, 77 to 118 (owner at 101) |
| SAR generator (weekly, Monday 07:00 UTC, markdown) | Counts the `Unhealthy` documents of the newest run by severity and lists each with its assessment ID, so every number traces to a stored document. A missing severity is counted as Unknown | ID.RA, GV.OV | `function_app.py` 121 to 150 |
| Report writes (`overwrite=False`) | A second report on the same UTC day is refused instead of replacing the first; the WORM policy would block a replacement anyway | PR.DS | `function_app.py` 111 to 116, 148 |

## Stage 06: Enforcement

| Component | What it does | CSF 2.0 | Where |
|---|---|---|---|
| `cge-fix-public-blob` (Modify, mode Indexed; Audit when the mode is `audit`) | Sets `allowBlobPublicAccess` to false on storage accounts where it is not false, through the dedicated identity; human-approved in dry-run. Live on 2026-12-09: assignment "Remediate public blob access (dry-run)", enforcement mode `DoNotEnforce` | PR.DS, RS.MI | `stages/06-enforcement/main.tf` 49 to 92 |
| Role assignment `Storage Account Contributor` for the remediation identity | Created only when `remediation_mode` is not `audit` (`count = 0` otherwise): the identity earns the role only when remediation can run | PR.AA | `main.tf` 95 to 100 |
| `remediation_mode` variable | Escalation is a reviewed diff: automation acts, humans authorize. Values `audit`, `dry-run`, `enforce`; default `dry-run` | GV.PO, GV.RR | `variables.tf` 1 to 9 |

## Repo gates (policy/ and the workflows)

| Rule | Mistake it makes unmergeable | CSF 2.0 | Where |
|---|---|---|---|
| `storage.rego` | Two rules on `azurerm_storage_account` in a plan: public blob access is denied when `allow_nested_items_to_be_public` is `true`; shared keys are denied when `shared_access_key_enabled` is `true`, except for a resource whose name starts with `func_internal` (the Functions runtime storage) | PR.DS | `policy/storage.rego` 7 to 20 |
| `policy_identity.rego` | Intended: a management group, subscription or resource group policy assignment in a plan with no `identity` block. As written (`not rc.change.after.identity`) it passes an assignment whose plan shows `identity: []`, the form an absent list block takes (azurerm schema nesting_mode list); tested on hand-made inputs with conftest, not on a real plan. No test covers it. The rule is the course starter's, unchanged in this fork. What was tested, on 2026-12-09 with conftest 0.71.1 (`conftest test <file> -p policy/policy_identity.rego`): three hand-made plan inputs, each holding one `azurerm_subscription_policy_assignment`. With the `identity` key missing: 1 failure. With `identity` as an empty list: passes. With an identity present: passes. That an absent `identity` block appears in plan JSON as an empty list is read from the provider schema (`terraform providers schema -json` in stage 02: `nesting_mode` list, `max_items` 1), not observed in a plan of this repo | PR.PS | `policy/policy_identity.rego` 7 to 19 |
| `broad_roles.rego` | An `azurerm_role_assignment` of Owner or Contributor at any scope, matched by role name and by built-in role definition ID. Deleting such a grant is allowed. Only these two roles are listed; other roles are not checked. Six tests in `broad_roles_test.rego` run first with `conftest verify` | PR.AA | `policy/broad_roles.rego` 12 to 35; `broad_roles_test.rego` |
| `gate.yml` (`compliance-gate`) | Plans stages 01, 03, 04 and 06 on every pull request to `main` with a read-only identity, runs `conftest verify`, then `conftest test` on the plan. The `gate` job is the one required check and fails on anything but success. Stage 02 is not in the matrix | GV.PO, PR.PS | `.github/workflows/gate.yml` 35, 70 to 86 |
| `drift.yml` + tripwire alert (`stages/01-foundation/tripwire.tf`) | Out-of-band change going unnoticed: drift.yml (nightly 08:00 UTC, the same four stages, not stage 02) finds reality that moved away from the code; the alert emails the owner when anyone changes reality | DE.CM, DE.AE | `.github/workflows/drift.yml` 9 to 11, 37; `tripwire.tf` |

Because stage 02 is in neither plan matrix, the gate rules never see its `nist-csf-20`
assignment, which has no identity block.

## My control: `cge-audit-mgmt-ports-internet`

**Why this one.** My own seed estate had it: `nsg-fafo-open` allows SSH and RDP
inbound from `Internet`. Management ports open to the whole internet are one of the
most scanned and brute-forced exposures in cloud estates, and the fix is rarely
controversial.

**What it catches.** Any inbound Allow rule whose source is `*`, `Internet`, `Any`
or `0.0.0.0/0` and whose destination port is 22, 3389 (a parameter), `*` or
`0-65535`. It checks both shapes Azure stores rules in: inline on the NSG and as
child `securityRules` resources. Mode is `All` because child rules carry no location.

**Effect ladder.** Starts at **Audit** (`mgmt_ports_policy_effect`). Moving to Deny is
a reviewed diff after one clean compliance cycle with no exceptions needed.

**Blast radius at Deny.** Any create or update of an NSG, or of a rule, that matches
would fail with `RequestDisallowedByPolicy`, across every subscription under
`mg-grc-sandbox`. That includes editing an *unrelated* rule on an NSG that already
holds a matching one, because the whole NSG is re-evaluated on write. Azure Bastion is
not affected: its NSG needs 443 in from the internet and 22/3389 only *outbound*.
Rollback is one variable back to Audit.

**Known limits.**
- Arbitrary port ranges such as `20-30` are not parsed; only exact ports, `*` and
  `0-65535` match.
- Service tags other than `Internet` (for example a broad regional tag) are not treated
  as internet sources.
- The collector reads Defender assessments only, so this policy's results appear in
  Azure Policy compliance but do not yet flow into the evidence store or the reports.

## The tripwire: who touched reality

**What it is.** Two log search alert rules and one action group in
`stages/01-foundation/tripwire.tf`. They read the Activity Log that
`labs/02-toolkit/route-activity-log.sh` routes into `law-grc-sandbox`, and they email the
address in `owner_email`. `drift.yml` asks whether reality still matches the code. This
asks who changed reality. The rules exist in Azure only after stage 01 is applied with
this file; until then the query in `labs/02-toolkit/README.md` is run by hand.

**What fires it.** Any successful write or delete (`/WRITE`, `/DELETE`) in the
subscription's Administrative log. Two callers are left out: the remediation identity,
and an Azure platform service acting as an app on `Microsoft.Security` settings or in
`NetworkWatcherRG`. The rule runs every 15 minutes over the last 30, so a row that
arrives late is still counted. It is stateful. Microsoft's docs ("Overview of Azure
Monitor alerts", Alerts and state) say a stateful alert sends one email when it fires,
sends nothing more while it is open, and sends a resolved email once the condition has
not been met for two frequency periods (the table lists 15 minutes under both two and
three periods). Because the window is 30 minutes, a change keeps the condition met for
up to two more evaluations, so the resolved email should come roughly 1 to 1.5 hours
after the last change. Observed on 2026-12-08: the alert from the applies resolved 69
minutes after the last matching row, and the drill's email arrived 13 minutes after the
change ([evidence/09-tripwire-drill.txt](../evidence/09-tripwire-drill.txt)).

**Before the first email can arrive.** Azure sends the address in `owner_email` a
message titled "Action required: Verify your email for Azure Monitor action group" when
the action group is created. It carries a one-time code that expires in 30 minutes.
Until the owner verifies, alerts fire in Azure and no email is delivered. On 2026-12-08
the first alert fired 20 minutes before the address was verified and its email never
arrived. After verifying, Azure sends "You're now in the grc-tripwire action group". A
test notification cannot stand in for this check on a free subscription: Azure answers
"Free subscription not supported".

**Reading the emails.** The fired email and the resolved email share one subject and
both open with "Alert Fired". Only the body line "Monitor condition" tells them apart
(Fired or Resolved). Each write also logs a second Success row about 10 minutes later
under the same correlation ID, so one change keeps the alert open a little longer than
the first row suggests.

**What it flags that is legitimate.** Every change a person makes: `terraform apply`,
`seed-estate.sh`, the lab scripts and portal clicks. The Activity Log records Terraform
and the az CLI under the same Azure CLI client app, so no query can tell an apply from a
hand-typed command. The working rule: an email you can match to an apply you just ran is
expected; one you cannot match is the out-of-band change. The stage 01 apply that
creates the rules is itself a write, and the first evaluation looks back 30 minutes, so
it can fire the first alert, and it did on 2026-12-08: the alert at 02:17Z came from the
apply, and its email never arrived (evidence/09-tripwire-drill.txt). Replayed over the
workspace for
2026-11-23 to 2026-12-07, the query matched 77 rows in 21 fifteen-minute windows on
5 days, all from the deployer account. The CI identity made no writes in that time, and
the left-out callers account for 46 rows (25 remediation, 21 platform).

**What it does not see.**
- Management group scope. Policy definitions, the initiative, its assignment and the
  remediation role assignment live at `mg-grc-sandbox`, and the subscription Activity
  Log does not carry them. `cge-audit-mgmt-ports-internet` was created by a user on
  2026-12-06 at 23:17Z, and the workspace holds no policy or management group rows for
  it. drift.yml still catches changes to the ones Terraform manages, at the next nightly
  run. A new role assignment or policy added at the management group by hand is seen by
  neither. Closing that gap needs a diagnostic setting on the management group.
- Actions. `/ACTION` operations are left out because the CI planner lists keys on every
  plan. That also leaves out key regeneration, key listing by anyone else and provider
  registration.
- Attempts that fail or are denied. Only successful changes fire it.
- Data-plane changes such as blob writes, Cosmos documents or Key Vault secrets. The
  Activity Log does not record them.
- An app identity changing `Microsoft.Security` settings or anything in
  `NetworkWatcherRG`. That exclusion keeps Azure's own follow-up writes quiet. Here,
  Defender's resource provider wrote its storage settings into a resource group some
  hours after new storage accounts appeared there (2026-11-26, 11-27 and 12-03), and
  Azure created `NetworkWatcherRG` on its own when the seed network was built. A person
  making the same change still fires it.
- The remediation identity. Its changes are expected and have one named author; filter
  the Activity Log on its principal ID to review them (ARCHITECTURE.md section 3).
- A second change while the alert is already open sends no new email. It is in the
  query results.
- Rows that arrive more than 15 minutes late may fall outside both windows. Microsoft
  says the service retries evaluation for late data. In this workspace the lag peaked at
  14.5 minutes (median 6.5) across 1,125 rows from 2026-11-23 to 2026-12-06.

**The blind-tripwire rule.** Fires when the workspace receives no AzureActivity rows at
all for 48 hours. Since 2026-12-03 the drift job's own key reads add rows every day, so
silence means the routing broke, someone removed it, or the drift job stopped calling
Azure. Before CI was armed there was a gap of 3 days 19 hours (2026-11-29 to 2026-12-03)
that this rule would have flagged.

**Which identity acts.** None of mine. A rule without a managed identity queries with the
permissions of whoever last created or edited it, which is the deployer applying stage
01. Neither rule changes anything.

**Blast radius.** Email to one address. The rules can read the workspace and cannot
change, create or delete any resource. If `owner_email` is wrong, alerts still appear in
Azure Monitor but nobody is told. The CI planner role is expected to read the two new
resource types through `*/read` (its definition in `labs/06-loop/arm-your-fork.sh`), so
the nightly drift job should need no role change. That is read from the role
definition, not tested as the CI identity. The first drift run after the apply proves
it: CHECK BROKEN on 01-foundation would mean the role cannot read them. Rollback:
delete `tripwire.tf` and apply stage 01.

**Cost.** About $1.00 a month. Each rule runs at a 15-minute frequency, billed at $0.50 a
month on the meter "Alerts System Log Monitored at 15 Minute Frequency" (Azure Retail
Prices API, `prices.azure.com`, eastus, read 2026-12-07). Neither rule splits by
dimension, so each is one time series, and the pricing page says the first time series
is included in the rule. Email is free up to 1,000 a month (meter "Emails", same API).
AzureActivity is a free table to ingest, and Analytics tables are not charged per query
(Microsoft Learn, "Azure Monitor Logs cost calculations and options"). 15 minutes is the
cheapest log alert frequency on the price list. Activity log alert rules are free, but
their conditions only match values and cannot leave a caller out, so they would email
on every write, including the nightly remediation.

**Drill (about 15 minutes of hands-on time, plus the wait).** One deliberate change
outside the pipeline, on a seed resource group Terraform does not manage, so drift.yml
stays green. Wait until any alert from the stage 01 apply has resolved first; a change
made while that alert is open sends no new email. Check in the portal (Monitor, Alerts,
filter on `alert-grc-out-of-band-change`): no alert, or one whose Alert condition shows
Resolved, means you can start. The timings below come from Microsoft's docs; the drill
on 2026-12-08 fell inside them. Write down what you actually see.

1. Check both rules exist:

   ```bash
   az resource list --resource-group rg-grc-sandbox-dev \
     --resource-type Microsoft.Insights/scheduledQueryRules --query "[].name" -o tsv
   ```

   Expect `alert-grc-out-of-band-change` and `alert-grc-tripwire-blind`.

2. Make the change and note the time:

   ```bash
   STAMP=$(date -u +%Y-%m-%dT%H:%M:%SZ)
   az group update --name rg-fafo-legacy --set tags.tripwire_drill="$STAMP" --query tags -o json
   echo "change made at $STAMP"
   ```

   Doing it in the portal instead (rg-fafo-legacy, Tags) fires the same rule.

3. Wait for the email "CGE-AZ tripwire: a change reached the estate". Expect it 10 to 35
   minutes after the change: up to 15 minutes for the row to land, up to 15 for the next
   evaluation, then delivery. Note the time it arrives. If nothing arrives after 45
   minutes, look in the portal (Monitor, Alerts) and in the spam folder, and record that
   too: a missing email is a finding, not a failed drill.

4. Save the proof. The main proof is two things: the time the email arrived, and the
   Activity Log rows for the change. The alert record from Azure Monitor is a bonus. Its
   query returned both alerts during the 2026-12-08 drill. If it comes back empty, the
   file says so and the proof still stands on the email time and the rows. The queries
   leave the caller out, so the file holds no email address. Use the next free number in
   `evidence/` (09 was used by the first drill):

   ```bash
   OUT=evidence/10-tripwire-drill.txt
   ls "$OUT" 2>/dev/null && echo "STOP: $OUT exists, set OUT to the next free number"
   SUB=$(az account show --query id -o tsv)
   WS=$(az monitor log-analytics workspace show --resource-group rg-grc-sandbox-dev \
     --workspace-name law-grc-sandbox --query customerId -o tsv)
   ALERTS=$(az rest --method get \
     --url "https://management.azure.com/subscriptions/$SUB/providers/Microsoft.AlertsManagement/alerts?api-version=2019-05-05-preview&timeRange=1d" \
     --query "value[?contains(properties.essentials.alertRule, 'alert-grc-out-of-band-change')].{condition:properties.essentials.monitorCondition, severity:properties.essentials.severity, fired:properties.essentials.startDateTime}" \
     -o table 2>/dev/null)
   {
     echo "Tripwire drill: an out-of-band tag write on rg-fafo-legacy fires the alert"
     echo "Change made at $STAMP."
     echo "Email \"CGE-AZ tripwire: a change reached the estate\" received at: (fill in)."
     echo "Resolved email received at: (fill in, or 'not seen')."
     echo
     echo "Activity Log rows for the change:"
     az monitor log-analytics query --workspace "$WS" --timespan PT3H --analytics-query \
       "AzureActivity | where ResourceGroup =~ 'rg-fafo-legacy' and ActivityStatusValue == 'Success' and OperationNameValue endswith '/WRITE' | project TimeGenerated, Ingested=ingestion_time(), OperationNameValue, CallerType=tostring(parse_json(Claims).idtyp)" \
       -o table
     echo
     echo "Alert record in Azure Monitor:"
     if [ -n "$ALERTS" ]; then echo "$ALERTS"; else
       echo "(none returned; the email time and the rows above are the proof)"; fi
     echo
     echo "What this proves: a change made outside the pipeline reached the owner by email,"
     echo "without anyone running a query."
     echo "What it does not prove: changes at management group scope, actions, failed"
     echo "attempts and data-plane changes are not covered (CONTROLS.md, the tripwire)."
   } > "$OUT"
   ```

   Open the file and fill in the email times. If the Activity Log section is empty, wait
   15 minutes and run it again; rows can land up to about 15 minutes late. Then check the
   file holds no ID or email address before committing. Both commands should print
   nothing:

   ```bash
   rg -n '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}' "$OUT"
   rg -n '@' "$OUT"
   ```

   If `evidence/README.md` indexes the files, add a row for this one.

5. Undo the change:

   ```bash
   az tag update --resource-id "$(az group show --name rg-fafo-legacy --query id -o tsv)" \
     --operation Delete --tags tripwire_drill --query properties.tags -o json
   ```

   (`az group update --remove tags.tripwire_drill` fails on az CLI 2.94.0 with
   "Unexpected 'properties_to_remove' was not empty" and leaves the tag in place.)

   The undo is a write too and lands in the alert that is already open, so it sends no
   new email. By Microsoft's docs, a resolved email should follow roughly 1 to 1.5 hours
   after this last change. Record when it arrives, or that it did not.
