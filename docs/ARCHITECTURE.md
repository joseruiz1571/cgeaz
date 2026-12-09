# CGE-AZ Pipeline Architecture

How the starter pipeline is put together: the stage flow, the contracts between
stages, where data goes, and which identity is allowed to touch what. The capstone
rubric asks for an architecture doc "showing stage flow and identity boundaries":
this is the starter's. Yours should describe *your* pipeline, including every place
you departed from this one and why.

## 1. Stage flow

```
            ┌──────────────┐    ┌──────────────┐    ┌──────────────────┐
  Lab 1-3   │ 01 foundation│───▶│ 02 activation│    │ 03 evidence store│
            │ MG hierarchy │    │ discover gap │    │ Cosmos + WORM    │
            │ policies     │    │ enable plans │    │ blob + collector │
            │ remediation  │    │ CSF 2.0 std  │    └────────┬─────────┘
            │ identity     │    └──────────────┘             │
            └──────┬───────┘                                 ▼
                   │                                ┌──────────────────┐
                   │                                │ 04 reporting     │
                   │                                │ POA&M + SAR from │
                   │                                │ the store ONLY   │
                   ▼                                └────────┬─────────┘
            ┌──────────────┐                                 ▼
            │ 06 enforce   │                        ┌──────────────────┐
            │ Modify effect│                        │ 05 narrative     │
            │ audit→dry-run│                        │ (optional) AI    │
            │ →enforce     │                        │ digest of 04     │
            └──────────────┘                        └──────────────────┘
```

Each stage is a Terraform root module with its own state file in the shared
`tfstate` container (bootstrapped once by `labs/03-foundation/bootstrap.sh`, the one
piece that cannot manage itself). Stages are applied in number order and destroyed in
reverse. Stage 05 is a lab, not a stage directory: it reads stage 04's artifacts and
produces prose; it never decides anything.

### The contract between stages

Downstream stages read upstream **outputs** through `terraform_remote_state`. Outputs
are the interface; everything else is private implementation.

| Stage | Reads from | Publishes |
|---|---|---|
| 01 foundation | nothing | `subscription_id`, `management_group_id`, `log_analytics_workspace_id`, `evidence_resource_group_name`, `remediation_identity_id`, `remediation_identity_principal_id` |
| 02 activation | nothing (discovers live state with `azapi` data sources) | `current_plan_tiers`, `activation_needed` (the NIST CSF 2.0 assignment is a resource in this stage, not an output) |
| 03 evidence store | 01 | `cosmos_endpoint`, `cosmos_account_id/name`, `evidence_storage_account`, `reports_container`, `collector_function_app`, `collector_principal_id` |
| 04 reporting | 01, 03 | `reporting_function_app`, `reporter_principal_id` |
| 06 enforcement | 01 | `remediation_mode` |

Stage 01 adopts the Lab 1 and Lab 2 resources (management groups, sandbox resource group,
Log Analytics workspace) with `terraform import` rather than recreating them. Stage 02
is discovery-first: `azapi` data sources read each baseline Defender plan's current tier
into an inventory output, and the pricing resource sets every baseline plan to Standard,
so a plan already at Standard is not changed and becomes change-managed.

## 2. Data flow

```
 Defender for Cloud ──(assessments API)──▶ collector Function ──▶ Cosmos: assessments
       │                                   nightly 05:00 UTC          /subscriptionId
       │                                   runId + collectedAt
  Azure Policy ──────────────────────────▶ compliance states (portal / KQL)
                                                                    │
                 frameworks ◀── seed_frameworks.py (7 docs, unread) │
                 mappings   (defined: no writer, no reader)         │
                                                                    ▼
                                           reporting Function ◀── reads `assessments` ONLY
                                           POA&M daily (xlsx+json), SAR weekly (md)
                                                                    │
                                                                    ▼
                                           WORM `reports` container (immutable blob)
                                                                    │
                                                                    ▼
                                           Stage 05 narrative (optional) reads reports
```

Three rules make this defensible:

- **Collect once.** Each Defender assessment is collected once per run and stored as one
  document (`functions/collect_assessments/function_app.py`, lines 70 to 88). That part
  is built. A framework crosswalk on top of it is not: the `mappings`
  container is created empty by stage 03 (`stages/03-evidence-store/main.tf`, lines 96 to
  107), no script in the repo writes to it, and no Function reads it. The reporter opens
  only the `assessments` container (`functions/reports/function_app.py`, lines 38 to 48),
  so both reports list Defender assessments and carry no framework control IDs. The
  `frameworks` container holds 7 seeded documents (`labs/04-evidence/seed_frameworks.py`)
  and is not read either. Adding a framework today is therefore not a data change. To
  make it one: write `mappings` documents (assessment ID to control ID, partitioned by
  `frameworkId`), have the reporter query them for a target framework, and redeploy the
  reporter. None of that is built. Where a control-to-CSF mapping does exist is the table
  in [CONTROLS.md](CONTROLS.md), and it is prose.
- **Reports read from the store only.** No report touches a live API. Every number is
  reproducible tomorrow with a stored query against a pinned `runId`.
- **Immutability is a platform guarantee, not an access rule.** The `reports`
  container carries a time-based immutability policy. Unlocked for the course so
  teardown works; production locks it.

### Partition keys, justified

| Container | Partition key | Why |
|---|---|---|
| `assessments` | `/subscriptionId` | A second and third subscription land as new partitions with no reshaping, the scale-by-scope requirement in the capstone brief. Today there is one subscription, and neither report query filters on `subscriptionId`: `_latest_run` reads the newest document across partitions (line 55) and `_unhealthy` filters on `runId` and status (line 65); both set `enable_cross_partition_query=True` (lines 56 and 67), so they do not yet use the partition key. |
| `frameworks` | `/frameworkId` | Intended: a catalog is read whole, one framework at a time. Seeded with 7 documents; no code reads it. |
| `mappings` | `/frameworkId` | Intended: rows are queried per target framework to resolve which controls an assessment satisfies. Nothing writes or reads the container, so this key choice has not been exercised. |

Document IDs in `assessments` are a hash of `runId|assessmentId|resourceId`. Each run
adds its own documents, so a report pinned to an older `runId` can still be re-derived.
The collector is idempotent within a run (the same write lands on the same ID); each
invocation is a new run, stored beside the earlier ones. Lineage comes from `runId` and
`collectedAt` on every document. The collector also asks Defender for `metadata`, so
severity reaches the store.

The starter hashed `assessmentId|resourceId` only, so each night overwrote the last and
only the newest report could be re-derived. This fork changed it on 2026-12-07;
`evidence/06-sar-number-reproduced.txt` records the finding. Two limits remain. Nothing
in Cosmos stops a document from being changed or deleted by an identity with the data
contributor role: the WORM guarantee covers the report blobs, not the store. And the
reports pick the newest run by `collectedAt` with no check that it finished, so a run
that died partway would be reported as if complete.

If you change a partition key in your capstone, this table is where you
defend it. A schema you cannot justify is a schema you copied.

## 3. Identity boundaries

No credential is stored in the repo or in CI, and none opens the evidence store. Every
actor is a managed identity or an OIDC federation, and every identity's roles are a
whitelist of its job. The one account key in the design is each Function app's runtime
storage key (`storage_account_access_key`, `stages/03-evidence-store/collector.tf` line
42 and `stages/04-reporting/main.tf` line 59); see the caveat below.

| Identity | Kind | Roles (scope) | Can | Cannot |
|---|---|---|---|---|
| **Deployer** (you) | `az login` user | Owner on the subscription; Storage Blob Data Contributor on the evidence account; Cosmos Data Contributor | Apply stages, seed frameworks, prove WORM | Nothing is automated through this identity |
| **Remediation** `id-grc-remediation-<env>` | User-assigned MI | Monitoring Contributor (sandbox MG); Storage Account Contributor (sandbox MG) *only* when `remediation_mode != audit` | Create diagnostic settings; flip `allowBlobPublicAccess` | Create, delete, or read data from anything |
| **Collector** `func-grc-collectors-*` | System-assigned MI | Security Reader (subscription); Cosmos Built-in Data Contributor (evidence account) | Read Defender assessments; write evidence | Change posture; write reports |
| **Reporter** `func-grc-reporting-*` | System-assigned MI | Cosmos Built-in Data Reader; Storage Blob Data Contributor (evidence **account**, not only `reports`; see below) | Read evidence; write immutable reports | Read live platform data; write evidence |
| **CI** `github-cgeaz-joseruiz1571` (gate + drift) | GitHub OIDC federation, scoped to this fork | Custom **CGE-AZ CI Planner** at `mg-grc`; Storage Blob Data Reader on `rg-grc-tfstate` | `terraform plan`, conftest | Change resources through ARM; write RBAC; hold a secret (there is none). **Caveat below** |

*As built, checked live on 2026-12-06* (`evidence/02-identity-boundaries.txt`). Two
places where my deployment differs from the starter's description: CI was hardened
from Contributor to a plan-only custom role, and the reporter's blob role sits on the
whole evidence account. WORM keeps that wider scope from rewriting or deleting a
report; scoping it to the `reports` container is a known improvement. A leftover lab
app federated to the README's placeholder repo path, holding Contributor at `mg-grc`,
was found in review and deleted the same day.

**Caveat on the CI role.** Planning some resources needs their keys, so the planner
role includes `listKeys` on storage and Cosmos accounts. Where an account accepts
shared keys, a listed key is full data access. Evidence storage and Cosmos refuse
keys, so they are safe. The Terraform state account accepted them by default, which
meant CI could in principle write state. Shared keys were turned off on it on
2026-12-06. Every backend and cross-stage read already used Entra auth, and a full CI
drift run passed afterwards. The two Function storage accounts still accept keys; the
Functions runtime host storage is the remaining place a listed key reaches.

The boundaries that matter:

- **Recorder ≠ narrator.** The collector writes evidence and cannot read reports; the
  reporter reads evidence and cannot touch live services. Separation of duties is
  enforced by role scopes, not by policy text.
- **One named author for every automated change.** Filter the Activity Log by the
  remediation identity's principal ID and you have the complete history of what
  automation did. Humans and CI show up as themselves.
- **Control plane ≠ data plane.** Owner on the subscription does not read a blob or a
  Cosmos document; the deployer and both Functions hold explicit data-plane roles.
  The evidence account disables shared keys and Cosmos disables local auth, so there
  is no key-shaped way around this.
- **Upstream is unarmed.** This repo's workflows skip until `AZURE_CLIENT_ID` is set.
  Each learner federates their own fork against their own subscription
  (`labs/06-loop/arm-your-fork.sh`); a public upstream must never hold a path to a
  subscription, because `pull_request` OIDC subjects match PRs from any fork.

## 4. The two loops

**The pipeline on the environment.** Policy assignments at the sandbox management
group inherit to every current and future subscription. Effects are deliberate:
Audit for the tag rule (onboarding), Deny for public blob (earned), DeployIfNotExists
for diagnostics (logging that enforces its own coverage). Stage 06 adds a Modify
effect on an escalation ladder wired to one variable (`audit` → `dry-run` → `enforce`),
where each step up is a reviewed one-line diff and dry-run keeps a human at the
remediation-task approval.

**The pipeline on itself.** The compliance gate (`.github/workflows/gate.yml`) runs
`terraform plan` for stages 01, 03, 04 and 06 on every PR and refuses plans that break
the repo's own standard (`policy/*.rego`: no public blob, no shared keys, no Owner or
Contributor grants, the last matched by role name *and* role ID, and, in intent, no
policy assignment without an identity block; CONTROLS.md, Repo gates, says why that rule
does not fire as written). The identity rule is the course starter's, unchanged in this
fork; it was tested only with conftest on hand-made plan inputs, not on a real plan.
Stage 02 is in neither the gate's matrix
(`gate.yml`, line 35) nor the drift matrix (`drift.yml`, line 37), so neither the gate
rules nor drift detection see it. Only `broad_roles.rego` has tests
(`broad_roles_test.rego`, six, run with `conftest verify` before the rules judge any
plan); the two storage rules were exercised by one test pull request
([evidence/08-gate-blocks-plan.txt](../evidence/08-gate-blocks-plan.txt)). Drift
detection (`drift.yml`) plans nightly with `-detailed-exitcode`. When reality has moved
away from code the run fails and its summary lists the drifted addresses only, because
the repo is public and plan text holds resource IDs. Issues are off on this fork; the
failed run is the alert. The KQL tripwire in Log Analytics answers the other
direction, who has been touching reality: `stages/01-foundation/tripwire.tf` turns it
into two alert rules. One emails the owner when a person or an unexpected identity
changes anything in the subscription. The other emails if the Activity Log goes quiet
for two days, so a blind tripwire does not look like a quiet estate. Both exist in
Azure from the first stage 01 apply that includes the file; before that, the query in
`labs/02-toolkit/README.md` is run by hand. The rule cannot tell the deployer's own
`terraform apply` from a change made with the az CLI, and it does not see management
group scope. `CONTROLS.md` lists what it flags, what it misses, its cost and a drill.

## 5. Where this starter stops and yours begins

The rubric grades the pipeline, not the estate (`seed-estate.sh` gives you material
to find). At minimum your fork must add one policy or control of your own, correctly
effected and mapped in `CONTROLS.md`, and this document should gain a section for it:
what it checks, which identity acts, what its blast radius is, and why you chose its
effect. Good candidates the seeded estate leaves lying around: management ports open
to the internet, Key Vaults without purge protection, workload identities holding
Contributor, resources missing an owner tag.

## 6. My control: management ports open to the internet

**What it checks.** `cge-audit-mgmt-ports-internet` flags any NSG rule that allows
22 or 3389 (or every port) inbound from the internet, whether the rule is written
inline on the NSG or as its own child resource. I found the case in my own estate:
`nsg-fafo-open` allows SSH and RDP from `Internet`.

**Where it sits.** It joins the GRC Baseline initiative, so the one assignment at
`mg-grc-sandbox` carries it to every subscription in the group, now and later.

**Which identity acts.** None. At Audit, Azure Policy's own evaluation marks the rule
non-compliant; no remediation identity runs and nothing in the estate changes. If it
ever moves to Deny, the platform refuses the write; still no identity of mine acts.

**Why Audit.** Deny would also block edits to *unrelated* rules on any NSG that already
holds a matching one, across the whole management group. Audit first shows what would
break. Moving to Deny is a one-variable reviewed diff (`mgmt_ports_policy_effect`).
Full blast radius and known limits are in `CONTROLS.md`.

**What it does not prove yet.** The collector reads Defender assessments only, so this
policy's result lives in Azure Policy compliance and is not yet in the evidence store
or the reports.

## 7. Design choices and the reasons behind them

These are choices whose reason is written only as a comment in the code. Each row states
the choice, the reason the comment gives, and where to find it. Skipped checkov and
tflint findings each carry their reason inline and are indexed in
[TIER0-TOOLS.md](TIER0-TOOLS.md).

| Choice | Reason | Where |
|---|---|---|
| The management ports policy is the last reference in the initiative, with an explicit `reference_id` | The first three references carry IDs Azure generates by position. Inserting one between them made Azure reject the set with `DuplicateReferencesInPolicySet` (hit on the first apply, 2026-12-06) | `stages/01-foundation/policies.tf` 300 to 309 |
| The management ports policy uses mode `All`, not `Indexed` | Child `securityRules` resources carry no location, so `Indexed` is not used | `policies.tf` 153 |
| Stage 02's gap map is an output, not the key of the resource; the Defender subplan is written in config | Keying resources on live tiers makes Terraform destroy the plan it just enabled on the next run. Omitting the subplan forces a replacement on every run, because Azure stamps a default one | `stages/02-activation/main.tf` 53 to 61; `variables.tf` 2 |
| Stage 06 grants the remediation identity Storage Account Contributor only when the mode is not `audit`, and the Modify effect uses `conflictEffect = "audit"` | The identity earns the role only when remediation can run. Storage Account Contributor is the narrowest built-in role that can write the property. In dry-run the assignment is not enforced, so a person creating the remediation task is the approval | `stages/06-enforcement/main.tf` 37 to 44, 68 to 71, 94 to 100 |
| Cosmos has keys off and also `access_key_metadata_writes_enabled = false` | With keys off it is belt and braces: it also stops anyone holding an account key from changing databases, containers or throughput | `stages/03-evidence-store/main.tf` 31 to 38 |
| Cosmos account, database, containers, evidence storage account and `reports` container carry `prevent_destroy` | The evidence is the asset. Teardown steps are in `docs/SETUP.md` | `main.tf` 55 to 56, 65 to 66, 78 to 79, 91 to 92, 104 to 105, 131 to 132, 140 to 141 |
| Evidence storage is GRS; the WORM policy is left unlocked | GRS gives a second region for reports that cannot be rewritten. The policy is unlocked so course teardown works; locking it cannot be undone | `main.tf` 118, 151 to 152 |
| Cosmos defaults to `eastus2` and the Functions to `westus3` | East US frequently lacks Cosmos capacity and Consumption quota for new subscriptions, and free-account Consumption quota is regional and zero in most US regions | `stages/03-evidence-store/variables.tf` 2, 31 |
| `deployer_object_id` is a variable the CI sets | CI plans as its own identity. Pinning the human deployer keeps CI's own identity from being planned in and read as drift | `main.tf` 4 to 5; `variables.tf` 36 to 40 |
| `ENABLE_ORYX_BUILD` is the one app setting Terraform ignores on both Function apps | Zip deploys remove this build flag after each upload | `collector.tf` 64 to 66; `stages/04-reporting/main.tf` 82 to 84 |
| The `gate` job is separate from the plan matrix and runs with `if: always()` | One stable check name for branch protection. GitHub counts a skipped required check as a pass, so the job fails on anything but success | `.github/workflows/gate.yml` 76 to 86 |
| `terraform plan` output goes to `/dev/null` in the gate and drift jobs | Plan text holds resource IDs and the run log is public, so only errors and resource addresses are shown | `gate.yml` 66 to 67; `.github/workflows/drift.yml` 5 to 6, 61 |
| The collector runs at 05:00 UTC and drift detection at 08:00 UTC | 05:00 UTC is midnight-ish US Eastern; drift runs after the collection sweep | `functions/collect_assessments/function_app.py` 97 to 99; `drift.yml` 10 |
| `"if"` is quoted in every policy rule | checkov's HCL parser cannot read a bare `if` | `policies.tf` 21 to 22; `stages/06-enforcement/main.tf` 56 |
