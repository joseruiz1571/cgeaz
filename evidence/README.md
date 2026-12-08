# Evidence index

Each file below answers a phrase in [docs/RUBRIC.md](../docs/RUBRIC.md). Each one says what
it proves and what it does not. Evidence basis is INSPECTION (a listing or record the
service reports) or TEST (an action was tried and the result observed). Dates are UTC.
Identifiers are redacted as `<sub>` and `<email>`; resource names are real.

| File | Rubric phrase it answers | Basis | Captured |
|---|---|---|---|
| [01-worm-delete-denied.txt](01-worm-delete-denied.txt) | "WORM immutability on the reports container (show the failed-delete proof)" | TEST | 2026-12-06 |
| [02-identity-boundaries.txt](02-identity-boundaries.txt) | "collector and reporter as separate identities (SoD by role scopes)"; "ONE named user-assigned remediation identity ... never Owner/Contributor" | INSPECTION | 2026-12-06 |
| [03-mgmt-ports-noncompliant.txt](03-mgmt-ports-noncompliant.txt) | "at least one policy/control of your own beyond the starter, correctly effected" | TEST | 2026-12-06 |
| [04-deny-public-blob.txt](04-deny-public-blob.txt) | "deliberate effects (... deny where earned ...)" | TEST | 2026-11-26 |
| [05-run-history.txt](05-run-history.txt) | "Run history that accumulates over time"; "real run history (live timers, not a burst of manual runs the night before)"; "scheduled drift detection" | INSPECTION | 2026-12-07 |
| [06-sar-number-reproduced.txt](06-sar-number-reproduced.txt) | "reports read from the store ONLY, any report number reproducible by a stored query"; "runId + collectedAt-stamped collection" | TEST | 2026-12-07, follow-up 2026-12-08 |
| [07-dry-run-remediation-approval.txt](07-dry-run-remediation-approval.txt) | "enforcement in dry-run with a human at the approval gate" | INSPECTION | 2026-12-07 |
| [08-gate-blocks-plan.txt](08-gate-blocks-plan.txt) | "the gate demonstrably blocks a non-compliant plan (a closed test PR counts)" | INSPECTION (PR #1 and the CI record), TEST (local run), TEST (PR #12, the armed gate in CI) | 2026-12-07 |
| [09-tripwire-drill.txt](09-tripwire-drill.txt) | "drift detection in both directions": who is touching reality | TEST | 2026-12-08 |
| [queries/reproduce-sar.ts](queries/reproduce-sar.ts) | The stored query behind file 06; run it with bun and `az login` | TEST | 2026-12-07 |

Drift detection "in both directions" (does reality match code; who is touching reality)
has run history in file 05. The "who is touching reality" side is file 09: one drill.

## What the set does not show

- Cosmos keeps each collection run from 2026-12-07 on (file 06, follow-up). Runs before
  that were overwritten, so the two November SAR numbers cannot be re-derived from the
  store. Nothing in Cosmos stops a data contributor identity from changing a kept run.
- The gate block in file 08 (PR #12) is one test, written to fail, against the two storage
  rules. The gate tests only what `policy/` encodes.
- Three scheduled green drift runs exist (file 05), not a month of them.
- Findings collected before 2026-12-08 have severity Unknown. Runs after the collector
  fix carry High, Medium or Low (file 06, follow-up). No report generated from the new
  code is in this set yet.
