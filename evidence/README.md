# Evidence index

Each file below answers a phrase in [docs/RUBRIC.md](../docs/RUBRIC.md). Each one says what
it proves and what it does not. Evidence basis is INSPECTION (a listing or record the
service reports) or TEST (an action was tried and the result observed). Dates are UTC.
Identifiers are redacted as `<sub>` (once `<subscription-id>`), `<principal>` and `<email>`;
resource names are real.

| File | Rubric phrase it answers | Basis | Captured |
|---|---|---|---|
| [01-worm-delete-denied.txt](01-worm-delete-denied.txt) | "WORM immutability on the reports container (show the failed-delete proof)" | TEST | 2026-12-06 |
| [02-identity-boundaries.txt](02-identity-boundaries.txt) | "collector and reporter as separate identities (SoD by role scopes)"; "ONE named user-assigned remediation identity ... never Owner/Contributor" | INSPECTION | 2026-12-06 |
| [03-mgmt-ports-noncompliant.txt](03-mgmt-ports-noncompliant.txt) | "at least one policy/control of your own beyond the starter, correctly effected" | TEST | 2026-12-06 |
| [04-deny-public-blob.txt](04-deny-public-blob.txt) | "deliberate effects (... deny where earned ...)" | TEST | 2026-11-26 |
| [05-run-history.txt](05-run-history.txt) | "Run history that accumulates over time"; "real run history (live timers, not a burst of manual runs the night before)"; "scheduled drift detection" | INSPECTION | 2026-12-09 (replaces the 2026-12-07 capture) |
| [06-sar-number-reproduced.txt](06-sar-number-reproduced.txt) | "reports read from the store ONLY, any report number reproducible by a stored query"; "runId + collectedAt-stamped collection" | TEST | 2026-12-07, follow-ups 2026-12-08 and 2026-12-09 |
| [07-dry-run-remediation-approval.txt](07-dry-run-remediation-approval.txt) | "enforcement in dry-run with a human at the approval gate" | INSPECTION | 2026-12-07 |
| [08-gate-blocks-plan.txt](08-gate-blocks-plan.txt) | "the gate demonstrably blocks a non-compliant plan (a closed test PR counts)" | INSPECTION (PR #1 and the CI record), TEST (local run), TEST (PR #12, the armed gate in CI) | 2026-12-07 |
| [09-tripwire-drill.txt](09-tripwire-drill.txt) | "drift detection in both directions": who is touching reality | TEST | 2026-12-08, follow-up 2026-12-09 |
| [10-policy-results-before-fixes.md](10-policy-results-before-fixes.md) | None. Added after grading: what Azure Policy reported for the seed estate before any fix | INSPECTION | 2026-12-03, added 2026-12-11 |
| [queries/reproduce-sar.ts](queries/reproduce-sar.ts) | The stored query behind file 06; run it with bun and `az login` | TEST | 2026-12-07 |

Drift detection "in both directions" (does reality match code; who is touching reality)
has run history in file 05. The "who is touching reality" side is file 09: one drill.

## What the set does not show

- The estate was destroyed on 2026-12-10. Every file here is a record of a past state, and
  none of the commands in them can be run again against it.
- File 10 lists failed checks only. A setting with no row in it either passed or was never
  looked at, and the file cannot say which.
- Cosmos keeps each collection run from 2026-12-07 on: four runs at 2026-12-09, two by the
  timer and two by hand (files 05 and 06). Runs before that were overwritten, so the two
  November SAR numbers cannot be re-derived from the store. Nothing in Cosmos stops a data
  contributor identity from changing a kept run.
- The scheduled collection of 2026-12-08 failed and wrote nothing (file 05, section 2c). The
  HTTP status was not readable and no log holds it, the cause is unknown, and the collector has no
  retry. The POA&M of that date is pinned to a hand run, not a scheduled one. The timer
  produced a collection run on 11 of the 12 nights from 2026-11-28 to 2026-12-09.
- Five scheduled drift runs are green (2026-12-04 to 2026-12-08), not a month of them. Nine
  scheduled runs exist: 3 skipped before the fork was armed, 1 failed while being fixed. No
  scheduled run was created on 2026-11-28 or 2026-12-01 (UTC), and none on 2026-12-09 at
  capture. The guide-ci workflow is
  disabled on the fork and has never run (file 05, section 3).
- The gate block in file 08 (PR #12) is one test, written to fail, against the two storage
  rules. The gate tests only what `policy/` encodes.
- Findings collected before the collector change of 2026-12-08 have severity Unknown in
  Cosmos, and every item in the POA&Ms up to 2026-12-07 says Medium. Runs after it carry
  High, Medium or Low (file 06, follow-ups). The POA&M of 2026-12-09 is the first pinned to a
  scheduled run on the new code. No SAR has been generated from the new code; the next
  weekly SAR is due Monday 2026-12-14.
- The tripwire drill alert resolved in Azure and its resolved email was delivered (file
  09, follow-up 2026-12-09). The message bodies are not copied into the file; they carry
  the subscription ID.
