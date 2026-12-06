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
| `drift.yml` + KQL tripwire | Out-of-band change going unnoticed | DE.CM, DE.AE |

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
