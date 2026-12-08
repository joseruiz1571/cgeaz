# CGE-AZ: Automated GRC Engineering Pipeline for Azure

[![compliance-gate](https://github.com/joseruiz1571/cgeaz/actions/workflows/gate.yml/badge.svg)](https://github.com/joseruiz1571/cgeaz/actions/workflows/gate.yml)
[![drift-detection](https://github.com/joseruiz1571/cgeaz/actions/workflows/drift.yml/badge.svg?event=schedule)](https://github.com/joseruiz1571/cgeaz/actions/workflows/drift.yml)

Capstone repository for **CGE-AZ: Certified GRC Engineer, Azure Specialty** (GRC
Engineering Club Training Academy). It implements an automated governance, risk and
compliance (GRC) engineering pipeline in Microsoft Azure: compliance checks run in CI
before a change can merge, and the deployed infrastructure is checked every night for
drift from the code. It is a fork of
[GRCEngClub/cgeaz](https://github.com/GRCEngClub/cgeaz), the course starter.

The gate badge shows the most recent pull request run on any branch. The drift badge
shows the most recent scheduled run.

## Overview

Point-in-time audits struggle to keep pace with cloud infrastructure that changes daily.
This repository shows a compliance-as-code design on Azure that:

- **Gates its own changes.** Every pull request to `main` is planned against the live
  state and tested against the OPA rules in `policy/`. `main` requires the gate to pass.
- **Detects drift two ways.** A nightly job asks whether Azure still matches the code. An
  alert rule, the tripwire, emails the owner when someone changes Azure directly.
- **Collects evidence on a schedule.** Microsoft Defender for Cloud assessments are
  collected nightly into a Cosmos DB evidence store. A daily POA&M and a weekly SAR are
  written from that store alone into an immutable (WORM) blob container.
- **Says what it does not prove.** Every evidence file states its limits, and they are
  gathered in [What this does not prove](#what-this-does-not-prove).

**Tenancy.** One personal Azure subscription, governed under the management group
`mg-grc-sandbox`, which sits under `mg-grc`. The GRC baseline initiative and the
remediation policy are assigned at `mg-grc-sandbox` and reach the subscription by
inheritance (`stages/01-foundation/policies.tf`, `stages/06-enforcement/main.tf`,
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)). The NIST CSF 2.0 standard is assigned to
the subscription itself (`stages/02-activation/main.tf`). Nothing in the repo targets
any other subscription.

## What the pipeline does

It collects Microsoft Defender for Cloud assessments into a Cosmos DB evidence store,
writes a daily POA&M and a weekly SAR from that store alone into an immutable (WORM)
blob container, and enforces one remediation policy in dry-run, where a person
approves the remediation task. Terraform stages build it. A CI gate and a nightly
drift check watch the repo's own code.

```
01 foundation   management groups, policies, remediation identity, tripwire alerts
02 activation   Defender plans and the NIST CSF 2.0 standard, only the measured gap
03 evidence     Cosmos DB, WORM blob container, collector Function (Defender -> Cosmos)
04 reporting    reporter Function (Cosmos only -> POA&M and SAR in the WORM container)
06 enforcement  Modify policy on a ladder: audit, dry-run, enforce
```

Stage 05 (an AI narrative) is walkthrough-only in the course and is not in this repo
(`labs/05-reports/README.md`). Stage order, data flow, partition keys and the identity
table are in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). Every policy, collector and
gate rule is mapped to a NIST CSF 2.0 category in [docs/CONTROLS.md](docs/CONTROLS.md).

## Automated workflows

### 1. Compliance gate (`compliance-gate`, `.github/workflows/gate.yml`)

Runs on every pull request to `main`. It plans stages 01, 03, 04 and 06 against the real
state with a read-only identity (OIDC, no stored credential), then tests each plan
against the rules in `policy/` with conftest.

- A repository ruleset requires the `gate` check, so a failing plan cannot merge.
- A failed rule is named in the run log. The one pull request it has blocked so far was a
  test written to fail ([evidence/08-gate-blocks-plan.txt](evidence/08-gate-blocks-plan.txt)).
- It tests only what `policy/` encodes: public blob access, shared-key access, Owner or
  Contributor role grants, and remediating policy assignments that have no identity.

### 2. Drift detection (`drift-detection`, `.github/workflows/drift.yml`)

Runs nightly (cron 08:00 UTC) and by hand. It runs `terraform plan` on the same four
stages and turns red if Azure differs from the code or if the check itself breaks.

- It publishes only resource addresses and actions, because plan text holds resource IDs
  and this repository is public.
- It says that something changed. It does not say who changed it and it does not
  remediate. Who changed it is the tripwire's job ([The tripwire](#the-tripwire)).

## What is the course's and what this fork added

The starter supplied the stages, the two Functions, the six labs, the OPA gate in
`policy/` and the seed estate (`seed-estate.sh`). Differences from upstream, checked
against `git log upstream/main..HEAD`:

- **A control of its own:** `cge-audit-mgmt-ports-internet` (Audit) flags NSG rules
  that allow SSH or RDP from the internet. Code in `stages/01-foundation/policies.tf`;
  write-up in ARCHITECTURE.md section 6 and CONTROLS.md; test in
  [evidence/03-mgmt-ports-noncompliant.txt](evidence/03-mgmt-ports-noncompliant.txt).
- **A read-only CI role** and the other CI changes, listed with reasons in
  [docs/CI-CONNECTION.md](docs/CI-CONNECTION.md). The starter's CI held Contributor.
  `labs/06-loop/arm-your-fork.sh` and both workflows were rewritten for this.
- **A role-ID check in the gate:** [policy/broad_roles.rego](policy/broad_roles.rego)
  blocks Owner and Contributor grants by role definition ID as well as by name.
  [policy/broad_roles_test.rego](policy/broad_roles_test.rego) holds six tests
  (`conftest verify -p policy`: 6 passed, run 2026-12-07).
- **An evidence folder,** [evidence/](evidence/README.md), nine files and one stored query.
- **A Tier 0 run:** tflint and checkov on all stages, four code fixes and every skip
  explained, in [docs/TIER0-TOOLS.md](docs/TIER0-TOOLS.md) with [.tflint.hcl](.tflint.hcl).
- **The tripwire,** `stages/01-foundation/tripwire.tf`: two alert rules and an action
  group that answer "who touched reality". Status below.
- **Docs brought in line with the deployment as built:** ARCHITECTURE.md sections 3 and 4
  corrected, and a new section 6 for the control.

## Prerequisites

GitHub Actions enabled on the fork, and an Azure subscription where the signed-in user can create management groups and
assign roles, Azure CLI, Terraform 1.9 or later, Python 3.11 or later, conftest,
`git` and a GitHub account (`gh` is used by the fork-arming script). Versions the
labs were validated on and the regional quota quirks are in
[docs/SETUP.md](docs/SETUP.md). Windows notes: [docs/SETUP-WINDOWS.md](docs/SETUP-WINDOWS.md).

## Getting started

1. **Clone the repository:**

   ```bash
   git clone https://github.com/joseruiz1571/cgeaz.git
   cd cgeaz
   ```

2. **Set up Azure and the tools.** Follow [docs/SETUP.md](docs/SETUP.md) for accounts,
   sign-in, provider registration and versions.
3. **Deploy the stages** in the order under
   [Deploy order from an empty subscription](#deploy-order-from-an-empty-subscription).
4. **Connect the fork to Azure.** `labs/06-loop/arm-your-fork.sh <github-user>` creates
   the read-only CI identity and sets the repository secrets and the one variable the
   workflows read ([docs/CI-CONNECTION.md](docs/CI-CONNECTION.md)).
5. **Run and verify the workflows.** Open a test pull request to see `compliance-gate`,
   or start `drift-detection` by hand from the **Actions** tab.

## Deploy order from an empty subscription

Each step names the file that holds the commands. Run them in this order.

1. **Accounts, tools, providers.** Fork and clone, sign in, run
   `labs/00-setup/register-providers.sh` and `labs/00-setup/probe-quota.sh`.
   [docs/SETUP.md](docs/SETUP.md)
2. **Sandbox by hand:** management groups `mg-grc` and `mg-grc-sandbox`, the resource
   group, the auditors group, the budget alert. [labs/01-sandbox](labs/01-sandbox/README.md)
3. **Toolkit by hand:** one Defender plan, the CSF 2.0 standard, the Log Analytics
   workspace and Activity Log routing (the tripwire reads that routing).
   [labs/02-toolkit](labs/02-toolkit/README.md)
4. **State bootstrap, then stage 01.** `labs/03-foundation/bootstrap.sh` creates the
   state account; stage 01 imports what steps 2 and 3 built, then applies.
   [labs/03-foundation](labs/03-foundation/README.md)
5. **Stage 02, stage 03, collector deploy, framework seed, first run.** Stage 02
   (`stages/02-activation`), stage 03 (`stages/03-evidence-store`), the zip deploy of
   `functions/collect_assessments`, `labs/04-evidence/seed_frameworks.py`, then one
   manual collection. [labs/04-evidence](labs/04-evidence/README.md)
6. **Stage 04, reporter deploy, first reports.** `stages/04-reporting`, the zip deploy
   of `functions/reports`, then a POA&M and a SAR. [labs/05-reports](labs/05-reports/README.md)
7. **Stage 06 in dry-run, then arm the fork.** `stages/06-enforcement`, then
   `labs/06-loop/arm-your-fork.sh <github-user>`, which connects this fork (and only
   this fork) to the subscription. The same lab covers the remediation approval.
   [labs/06-loop](labs/06-loop/README.md), [docs/CI-CONNECTION.md](docs/CI-CONNECTION.md)
8. **Seed the estate** with `./seed-estate.sh`, so there is something to find.
   [docs/RUBRIC.md](docs/RUBRIC.md) describes where it fits.

`./self-check.sh` runs the mechanical half of the rubric locally. The Tier 0 commands
are in [docs/TIER0-TOOLS.md](docs/TIER0-TOOLS.md).

## What runs and when (times UTC)

| What | Schedule | Defined in |
|---|---|---|
| Collector, `collect_nightly` | 05:00 daily | `functions/collect_assessments/function_app.py` |
| POA&M, `poam_daily` | 06:00 daily | `functions/reports/function_app.py` |
| SAR, `sar_weekly` | 07:00 Mondays | `functions/reports/function_app.py` |
| `drift-detection` | cron 08:00 daily, or by hand; plans stages 01, 03, 04 and 06 | `.github/workflows/drift.yml` |
| `compliance-gate` | every pull request to `main`; same four stages, then the OPA rules | `.github/workflows/gate.yml` |
| `guide-ci` | cron 07:00 daily, and on pull requests that touch `labs/`, `docs/` or this file | `.github/workflows/guide-ci.yml` |

Both Azure-connected workflows skip until the repository variable `AZURE_CLIENT_ID` is
set, and the gate also skips branches from other forks. `guide-ci` shows as disabled on
this fork (GitHub's workflow list, read 2026-12-07).

What the record shows ([evidence/05-run-history.txt](evidence/05-run-history.txt),
captured 2026-12-07): the Function timers ran on time, with 11 daily POA&Ms and 11
collection runs from 2026-11-27 to 2026-12-07, the first by hand. The GitHub scheduled
drift runs did not start at 08:00. The seven that exist started between 05:22 and
20:46, the last three at about 16:40, and no run exists for 2026-11-28 or 2026-12-01.
Before 2026-12-03 the job skipped because the fork was not armed. Three scheduled runs
have passed (2026-12-04 to 2026-12-06). The file did not check why GitHub started them
off schedule.

## Validation and troubleshooting

Proof that the controls work is in [evidence/](evidence/README.md), one file per claim,
each with what it does and does not show. [docs/VALIDATION-LOG.md](docs/VALIDATION-LOG.md)
is the course's own log of what went wrong when the labs were first run end to end.

If `compliance-gate` or `drift-detection` fails:

- Open the run in the **Actions** tab. A gate failure names the rule and the resource. A
  drift failure is either real drift (plan exit code 2) or a broken check (any other
  code); the job summary says which.
- For sign-in and permission errors, compare the setup with
  [docs/CI-CONNECTION.md](docs/CI-CONNECTION.md) and [docs/SETUP.md](docs/SETUP.md).
- If drift is real and nobody ran an apply, read the tripwire's email and the Activity
  Log query in `labs/02-toolkit/README.md` to see who made the change.

## Evidence

[evidence/README.md](evidence/README.md) indexes every file, the rubric phrase each one
answers, its evidence basis (inspection or test) and its capture date. The failed-delete
proof is [evidence/01-worm-delete-denied.txt](evidence/01-worm-delete-denied.txt): a
delete on the `reports` container is refused with `BlobImmutableDueToPolicy`. The
folder also holds the run history, one SAR number reproduced by a stored query, the
dry-run remediation record, the gate-block record and the tripwire drill. Subscription
IDs and email addresses in it are redacted.

## The tripwire

Detector 1 is `drift-detection`: does reality still match the code. Detector 2 is the
tripwire: who changed reality. It emails the owner on any successful write or delete in
the subscription by a person or an unexpected identity, and a second rule emails if the
Activity Log goes quiet for 48 hours. Detail, cost and a drill are in
[docs/CONTROLS.md](docs/CONTROLS.md).

Status as of 2026-12-08: the rules are applied and have been drilled once. A tag change
made outside the pipeline reached the owner's inbox 13 minutes later.
[evidence/09-tripwire-drill.txt](evidence/09-tripwire-drill.txt)

## What this does not prove

Each limit is stated in the file named after it.

- **Cosmos keeps collection runs only from 2026-12-07 on.** Earlier runs were overwritten,
  so the two November SAR numbers cannot be re-derived from the store. Nothing in Cosmos
  stops a data contributor identity from changing a kept run.
  [evidence/README.md](evidence/README.md), file 06 and its follow-up.
- **Findings collected before 2026-12-08 have severity Unknown.** Later runs carry High,
  Medium or Low. [evidence/README.md](evidence/README.md), file 06 and its follow-up.
- **The gate has blocked one pull request, a test written to fail.** PR #12 planned a
  public, shared-key storage account; the gate failed it on both storage rules and it was
  closed unmerged. The gate tests only what `policy/` encodes.
  [evidence/08-gate-blocks-plan.txt](evidence/08-gate-blocks-plan.txt)
- **Run history is short.** Four scheduled green drift runs by 2026-12-07, not a month;
  none has detected drift. [evidence/05-run-history.txt](evidence/05-run-history.txt)
- **The WORM policy is unlocked,** so a role with management rights can shorten or
  remove it. It is unlocked so teardown works.
  [evidence/01-worm-delete-denied.txt](evidence/01-worm-delete-denied.txt),
  [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) section 2
- **The mgmt-ports control only audits,** and its results are in Azure Policy compliance,
  not in the evidence store or the reports. [docs/CONTROLS.md](docs/CONTROLS.md),
  [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) section 6
- **The tripwire has been drilled once, and its first alert email was lost.** The owner
  address has to be verified before Azure delivers anything, and nothing flags an
  unverified address. The rule cannot tell an apply from an az CLI change, and it does
  not see management group scope, actions, failed attempts or data-plane changes. The
  second rule (Activity Log gone quiet) has not been drilled.
  [evidence/09-tripwire-drill.txt](evidence/09-tripwire-drill.txt),
  [docs/CONTROLS.md](docs/CONTROLS.md), "What it does not see"
- **The CI role can list storage and Cosmos keys.** The state account no longer accepts
  shared keys; the two Function storage accounts still do.
  [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) section 3, [docs/CI-CONNECTION.md](docs/CI-CONNECTION.md)
- **Tier 0 ran on a workstation, not in CI.** checkov returns nothing for stages 01 and
  06. The four in-place changes from fixes F2 to F4 were applied on 2026-12-08 and the
  drift check run by hand afterwards was clean. Two skips await an owner decision.
  Reasoned claims were not tried in Azure.
  [docs/TIER0-TOOLS.md](docs/TIER0-TOOLS.md)

## Layout, cost, teardown

```
stages/     one Terraform root module per stage, each with its own state
functions/  collector and report generators (Python, timer-triggered, managed identity)
labs/       the six lab guides and their helper scripts
policy/     OPA/conftest rules and their tests, which gate this repo's own changes
evidence/   proof files, their index, and the stored query
docs/       setup, architecture, controls, CI connection, Tier 0 tools, rubric, validation log
.github/    compliance-gate, drift-detection, guide-ci
```

Cost guardrails, including the $10 monthly budget alert from Lab 1, are in section 6 of
[docs/SETUP.md](docs/SETUP.md); the tripwire's cost is in CONTROLS.md. Keep the timers
running until the submission is scored, then tear down. The course's own steps are in the
Teardown section of [labs/06-loop/README.md](labs/06-loop/README.md): `terraform destroy`
per stage in the order 06, 04, 03, 01, set the Defender Storage plan back to Free, and
delete the OIDC app registration if the fork was armed. In this fork the seven evidence
resources in stage 03 carry `prevent_destroy = true`, so that stage's destroy stops with
an error until those lines are set to `false` (section 6 of docs/SETUP.md). Two things
sit outside that list: stage 02 (`stages/02-activation`) is not in the course's destroy order, and its
Defender plans for StorageAccounts and KeyVaults default to Standard, so destroy it as
well (its comment in `main.tf` says destroy returns them to Free; not run here); and
`./seed-estate.sh --teardown` removes the seed estate. What went wrong when the labs were
first run end to end is in [docs/VALIDATION-LOG.md](docs/VALIDATION-LOG.md).

Some course text was not rewritten and no longer matches this fork. The opening of
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) still says it is the starter's. Lab 6 still
shows five repository variables to add by hand, while `arm-your-fork.sh` now sets five
secrets and one variable (`AZURE_CLIENT_ID`) itself with `gh`; the workflows read them
that way ([docs/CI-CONNECTION.md](docs/CI-CONNECTION.md), "IDs and email as variables"). Lab 4 still says stage 03 defaults
`functions_location` to `centralus`; the code default is `westus3`.

---

Built on the course starter from the GRC Engineering Club, www.grcengclub.com. The
stages, Functions, labs and gate are the community's work; the additions listed above
are this fork's.

## Author

**Jose Javier Ruiz-Vazquez**

GitHub: [@joseruiz1571](https://github.com/joseruiz1571)
