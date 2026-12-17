# CGE-AZ: Automated GRC Engineering Pipeline for Azure

My capstone for **CGE-AZ: Certified GRC Engineer, Azure Specialty** from the GRC Engineering Club Training Academy, a fork of the [course starter](https://github.com/GRCEngClub/cgeaz). It tests Terraform changes against policy before they merge, checks every night that Azure still matches the code, and turns Microsoft Defender for Cloud findings into a daily POA&M in immutable storage.

**Evidence to open first**

- The gate [refused a public storage account](evidence/08-gate-blocks-plan.txt) in a pull request written to fail.
- Azure [refused to delete a stored report](evidence/01-worm-delete-denied.txt).
- I added my own control for SSH and RDP open to the internet, and [tested it](evidence/03-mgmt-ports-noncompliant.txt).
- One scheduled collection failed, and [the run history says so](evidence/05-run-history.txt).

> **Status:** passed on 2026-12-09, graded at commit `65303ff`, and torn down on 2026-12-10. Nothing here is running, and the Azure workflows now skip. A skipped gate still shows as a passing check on a pull request, and it examined nothing. Everything below describes the pipeline as it ran. The record is in [evidence/](evidence/README.md).

**Contents:**
[Overview](#overview) ·
[What the pipeline does](#what-the-pipeline-does) ·
[Automated workflows](#automated-workflows) ·
[What is the course's and what this fork added](#what-is-the-courses-and-what-this-fork-added) ·
[Prerequisites](#prerequisites) ·
[Getting started](#getting-started) ·
[Deploy order from an empty subscription](#deploy-order-from-an-empty-subscription) ·
[What runs and when (times UTC)](#what-runs-and-when-times-utc) ·
[Validation and troubleshooting](#validation-and-troubleshooting) ·
[Evidence](#evidence) ·
[The tripwire](#the-tripwire) ·
[What this does not prove](#what-this-does-not-prove) ·
[Layout, cost, teardown](#layout-cost-teardown) ·
[Author](#author)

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
- **An evidence folder,** [evidence/](evidence/README.md), ten files and one stored query.
  Nine were graded. The tenth was added on 2026-12-11.
- **A Tier 0 run:** tflint and checkov on all stages, four code fixes and every skip
  explained, in [docs/TIER0-TOOLS.md](docs/TIER0-TOOLS.md) with [.tflint.hcl](.tflint.hcl).
  The same page records a re-run on 2026-12-09 that adds gitleaks (no leaks found) and
  semgrep (13 findings rated WARNING, open, listed as S2 and S3).
- **The tripwire,** `stages/01-foundation/tripwire.tf`: two alert rules and an action
  group that answer "who touched reality". Status below.
- **Docs brought in line with the deployment as built:** ARCHITECTURE.md sections 3 and 4
  corrected, and a new section 6 for the control.
  On 2026-12-09 ARCHITECTURE.md section 2 was corrected to show the framework crosswalk
  as not built, and a section 7 lists design choices with their reasons. CONTROLS.md
  gained a "Where" column in every table and a section on where the framework mapping
  lives.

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
this fork (GitHub's workflow list, read 2026-12-09) and has never run on it.

What the record shows ([evidence/05-run-history.txt](evidence/05-run-history.txt),
captured 2026-12-09T11:06Z): from 2026-11-28 to 2026-12-09 the POA&M timer wrote a
POA&M on 12 of 12 nights, and the collection timer produced a run on 11 of them. On
2026-12-08 the scheduled collection ran and failed (see below). 14 collection runs are
known, 3 of them started by hand. The GitHub scheduled drift runs did not start at
08:00. The nine that exist were created between 05:22 and 21:22, and no scheduled run
was created on 2026-11-28 or 2026-12-01 (UTC). Before 2026-12-03 the job skipped because
the fork was not armed. Five scheduled runs have passed (2026-12-04 to 2026-12-08). The
file did not check why GitHub created them at those times.

Scheduled runs per night, copied from file 05, section 4. Hand runs are not in the table,
except where a POA&M is pinned to one. The drift column is keyed by the date GitHub
created the run. The cron is 08:00 UTC; the 2026-12-02 run was created at 05:22, before
that day's cron time. Which cron slot each run answered is not shown.

| Night | Collection (05:00) | POA&M written (06:00) | POA&M pinned to (open items) | Drift (scheduled, created that UTC day) |
|---|---|---|---|---|
| 2026-11-28 | `022ca42f` 05:00:00 | 06:00:02 | `022ca42f` (54) | none |
| 2026-11-29 | `249d1e4d` 05:00:00 | 06:00:02 | `249d1e4d` (54) | 16:41, skipped |
| 2026-11-30 | `9f0e3fbc` 05:00:00 | 06:00:01 | `9f0e3fbc` (54) | 20:46, skipped |
| 2026-12-01 | `c12cdcb9` 05:00:00 | 06:00:02 | `c12cdcb9` (54) | none |
| 2026-12-02 | `5ff091b6` 05:00:00 | 06:00:02 | `5ff091b6` (54) | 05:22, skipped |
| 2026-12-03 | `ddd31284` 05:00:00 | 06:00:02 | `ddd31284` (54) | 09:47, failure |
| 2026-12-04 | `b08dc845` 05:00:00 | 06:00:02 | `b08dc845` (77) | 16:37, success |
| 2026-12-05 | `1d687661` 05:00:00 | 06:00:02 | `1d687661` (77) | 16:47, success |
| 2026-12-06 | `beef10ce` 05:00:00 | 06:00:02 | `beef10ce` (77) | 16:46, success |
| 2026-12-07 | `e605491a` 05:00:00 | 06:00:02 | `e605491a` (77) | 21:22, success |
| 2026-12-08 | **failed, nothing written** | 06:00:02 | `b045e742`, a **hand run** (77) | 19:59, success |
| 2026-12-09 | `5bc9e457` 05:00:00 | 06:00:03 | `5bc9e457` (74) | none at capture (11:06) |

The skipped drift runs are the fork before it was armed, and the 2026-12-03 failure was
one of the first armed runs, fixed in the open (file 05, "Gaps and early runs").

**The failed night.** The scheduled collection of 2026-12-08 started at 05:00 and failed at
05:00:08 with a `requests` `HTTPError`, raised by `resp.raise_for_status()` at line 58 of
`functions/collect_assessments/function_app.py`, the call that lists Defender for Cloud
assessments. Nothing was written. The HTTP status code was never read: the subscription
has no Application Insights component and the collector Function app has no diagnostic
setting, so no log holds it. The cause is unknown, and the collector has no retry. The
POA&M timer still ran at 06:00 and pinned that day's POA&M to the newest run in the store,
the hand run `b045e742`.

**The two hand runs** sit between the scheduled runs of 2026-12-07 and 2026-12-09, and
neither is counted as a scheduled run: `b045e742` (2026-12-08 00:57, the first run on the
redeployed collector) and `f2e1f2bc` (2026-12-08 18:57, one test run after the failed
night; no POA&M is pinned to it).

The full listing, with every report blob, collection run and workflow run, is in
[evidence/05-run-history.txt](evidence/05-run-history.txt).

## Validation and troubleshooting

Proof that the controls work is in [evidence/](evidence/README.md), one file per claim,
each with what it does and does not show. [docs/VALIDATION-LOG.md](docs/VALIDATION-LOG.md)
is the course's own log of what went wrong when the labs were first run end to end.

The static checks were last run on 2026-12-09, on a workstation
([docs/TIER0-TOOLS.md](docs/TIER0-TOOLS.md), "Today's run"): `terraform fmt` and
`terraform validate` clean on all five stages, tflint 0 findings, checkov 0 failed with 18
skipped (each skip explained), gitleaks no leaks in history or the working tree, and
`./self-check.sh` 18 passed, 0 failed. semgrep does not come out clean: it reports 13
findings rated WARNING, all open (S2 and S3 on that page).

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
File 05 was captured again on 2026-12-09 and replaces the 2026-12-07 capture. Files 06
and 09 keep their first capture and add a dated follow-up of 2026-12-09: file 06 for the
newest runs and POA&Ms, file 09 for the time Azure shows the drill alert resolved.

File 10 was added on 2026-12-11, after grading:
[evidence/10-policy-results-before-fixes.md](evidence/10-policy-results-before-fixes.md)
is what Azure Policy reported for the seed estate on 2026-12-03, before any fix. It has 31
failed checks and none of them is about the open SSH and RDP rule on `nsg-fafo-open`,
which is the gap the fork's own control was written for.

## The tripwire

Detector 1 is `drift-detection`: does reality still match the code. Detector 2 is the
tripwire: who changed reality. It emails the owner on any successful write or delete in
the subscription by a person or an unexpected identity, and a second rule emails if the
Activity Log goes quiet for 48 hours. Detail, cost and a drill are in
[docs/CONTROLS.md](docs/CONTROLS.md).

Status as of 2026-12-08: the rules are applied and have been drilled once. A tag change
made outside the pipeline reached the owner's inbox 13 minutes later.
[evidence/09-tripwire-drill.txt](evidence/09-tripwire-drill.txt)

Azure shows the drill alert resolved at 2026-12-08T05:03:07Z (file 09, follow-up
2026-12-09), and its resolved email reached the inbox 7 seconds later, at 05:03:14Z.

## What this does not prove

Each limit is stated in the file named after it.

- **Cosmos keeps collection runs only from 2026-12-07 on.** Earlier runs were overwritten,
  so the two November SAR numbers cannot be re-derived from the store. Nothing in Cosmos
  stops a data contributor identity from changing a kept run.
  [evidence/README.md](evidence/README.md), file 06 and its follow-up.
- **Findings collected before 2026-12-08 have severity Unknown.** Later runs carry High,
  Medium or Low. Every item in the POA&Ms up to 2026-12-07 says Medium. The POA&M of
  2026-12-09 is the first pinned to a scheduled run on the new collector code. No SAR has
  been generated from that code yet; the next weekly SAR is due Monday 2026-12-14.
  [evidence/README.md](evidence/README.md), file 06 and its follow-ups.
- **The framework crosswalk is not built.** The `mappings` Cosmos container is defined
  (`stages/03-evidence-store/main.tf`, lines 96 to 107) and holds no documents (the
  Azure Monitor `DocumentCount` metric read 0 for it on 2026-12-09). No script writes to
  it and no Function reads it. The reporter opens only the `assessments` container
  (`functions/reports/function_app.py`, lines 38 to 48), so the POA&M and SAR carry no
  framework control IDs. The control-to-CSF mapping in this repo is the prose in
  [docs/CONTROLS.md](docs/CONTROLS.md); the `frameworks` container holds 7 seeded
  documents (`labs/04-evidence/seed_frameworks.py`) and nothing reads them. Making the
  crosswalk real would take writing `mappings` documents, having the reporter query them,
  and redeploying the reporter. [docs/CONTROLS.md](docs/CONTROLS.md), "Where the framework
  mapping lives"; [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) section 2;
  [evidence/06-sar-number-reproduced.txt](evidence/06-sar-number-reproduced.txt), follow-up
  2026-12-09, for the document counts
- **The POA&M Owner column is a fixed text.** Every item says `resource-group owner tag`
  (`functions/reports/function_app.py`, line 101); no tag is read.
  [docs/CONTROLS.md](docs/CONTROLS.md), Stage 04 table
- **The collector is not shown to be reliable.** It has no retry and no configured log
  destination (no Application Insights, no diagnostic setting); the platform's own
  execution record kept only a redacted exception. One scheduled night of 12, 2026-12-08,
  failed with an HTTP error whose status code was never read; the cause is unknown. The
  other 11 nights succeeded.
  [evidence/05-run-history.txt](evidence/05-run-history.txt), section 2c
- **The gate has blocked one pull request, a test written to fail.** PR #12 planned a
  public, shared-key storage account; the gate failed it on both storage rules and it was
  closed unmerged. The gate tests only what `policy/` encodes.
  [evidence/08-gate-blocks-plan.txt](evidence/08-gate-blocks-plan.txt)
- **Stage 02 is outside both plan matrices.** The gate and drift detection plan stages 01,
  03, 04 and 06 only (`.github/workflows/gate.yml` line 35, `.github/workflows/drift.yml`
  line 37), so neither sees the stage 02 Defender plans or the NIST CSF 2.0 assignment.
  [docs/CONTROLS.md](docs/CONTROLS.md), "Repo gates"
- **Run history is short.** Five scheduled green drift runs by 2026-12-09 (2026-12-04 to
  2026-12-08, recounted from the 2026-12-09 capture), not a month; none has detected
  drift. [evidence/05-run-history.txt](evidence/05-run-history.txt)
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
  semgrep 1.188.0 still reports 13 findings rated WARNING (S2, secrets read in a
  workflow-level `env:` block; S3, the same queue-logging gap as checkov skip C1), and the
  rule packs the grader runs are not known.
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

Teardown as done, 2026-12-10: the `reports` container was copied to a private archive
first. `terraform destroy` ran for stages 06, 04, 03, 02 and 01, with the seven
`prevent_destroy` lines set to `false` in the working copy only and never committed.
Stage 01 stopped on `rg-grc-sandbox-dev`, which still held a storage account made by a lab
script outside Terraform, so that group, the two seed groups, `NetworkWatcherRG` and the
state group were deleted with `az`. The subscription's activity-log diagnostic setting
was removed. Read back afterwards: 0 resource groups, 0 resources, and the Defender plans
for Storage and Key Vault off.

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
