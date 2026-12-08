# Control Mappings

Every policy, collector, and gate rule in this repo, mapped to the NIST CSF 2.0
category it serves. This file is what turns the repo from code into a control catalog —
and it's a first-class criterion on the capstone rubric.

## Stage 01 — Foundation

| Component | What it does | CSF 2.0 |
|---|---|---|
| Management group hierarchy + initiative assignment | Controls inherit to every current and future subscription — compliance by design | GV.PO, GV.OC |
| `cge-require-env-tag-rg` (Audit) | Inventory hygiene; owner accountability feeds the POA&M | ID.AM |
| `cge-deny-public-blob` (Deny) | Prevents public blob exposure at the API, before the resource exists | PR.DS |
| `cge-audit-mgmt-ports-internet` (Audit) — **mine** | Flags NSG rules that allow SSH (22) or RDP (3389) inbound from the internet, inline or as child rules | PR.PS, PR.AA, DE.CM |
| `cge-dine-storage-diagnostics` (DeployIfNotExists) | Logging that enforces its own coverage | PR.PS, DE.CM |
| Remediation identity (user-assigned, whitelist roles) | Every automated change has a named, auditable author | PR.AA, GV.RR |
| Log Analytics workspace + Activity Log routing | Central audit trail beyond the 90-day default | DE.CM, PR.PS |

## Stage 03 — Evidence Store

| Component | What it does | CSF 2.0 |
|---|---|---|
| Cosmos DB (assessments / frameworks / mappings) | Owned evidence schema; collect once, crosswalk to every framework | GV.OV, ID.RA |
| WORM immutability policy on `reports` | Artifacts tamper-proof by platform guarantee | PR.DS |
| Shared keys disabled + data-plane RBAC | Identity or nothing; no credentials to steal or rotate | PR.AA |
| Collector Function (Security Reader + Cosmos write only) | Continuous control-test capture with lineage; cannot alter what it observes | DE.CM, ID.RA |
| Collector/reporter identity split | The recorder of facts cannot author the narrative — SoD by role scopes | PR.AA, GV.RR |

## Stage 04 — Reporting

| Component | What it does | CSF 2.0 |
|---|---|---|
| POA&M generator (daily, SLA-dated) | Weakness management with owners and dates, from the store only | ID.IM, GV.RM |
| SAR generator (weekly) | Assessment reporting where every number traces to a stored document | ID.RA, GV.OV |

## Stage 06 — Enforcement

| Component | What it does | CSF 2.0 |
|---|---|---|
| `cge-fix-public-blob` (Modify, mode ladder) | Auto-remediation through the dedicated identity; human-approved in dry-run | PR.DS, RS.MI |
| `remediation_mode` variable | Escalation is a reviewed diff — automation acts, humans authorize | GV.PO, GV.RR |

## Repo gates (policy/)

| Rule | Mistake it makes unmergeable | CSF 2.0 |
|---|---|---|
| `storage.rego` | Pipeline storage below the pipeline's own standard | PR.DS |
| `policy_identity.rego` | Remediation that silently never runs | PR.PS |
| `broad_roles.rego` | Owner/Contributor grants in governance code | PR.AA |
| `drift.yml` + tripwire alert (`stages/01-foundation/tripwire.tf`) | Out-of-band change going unnoticed: drift.yml finds reality that moved away from the code; once stage 01 is applied with `tripwire.tf`, the alert emails the owner when anyone changes reality (until then the KQL in `labs/02-toolkit/README.md` is run by hand) | DE.CM, DE.AE |

## My control — `cge-audit-mgmt-ports-internet`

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
it may send the first email; that has not been seen yet. Replayed over the workspace for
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
   OUT=evidence/09-tripwire-drill.txt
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
