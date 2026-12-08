// Reproduce a SAR's headline numbers from the evidence store.
//
// The SAR generator (functions/reports/function_app.py, generate_sar) pins the report to
// one collection run and counts documents with status = 'Unhealthy' in that run. This
// script runs the same logic as stored SQL queries against the Cosmos "assessments"
// container, so a reader can compare its output with the SAR header lines.
//
// Run (needs bun, and `az login` as an identity with a Cosmos DB data role; the account
// has local auth disabled, so there is no key to use):
//
//   COSMOS_ENDPOINT=https://cosmos-grc-evidence-pzu80v.documents.azure.com:443/ \
//     bun evidence/queries/reproduce-sar.ts <runId> [path/to/sar.md]
//
// With no runId it uses the latest run, the same way the report generator does.
// With a SAR file it also compares the SAR's (assessment, resource) pairs with the
// store's, one by one. Packages @azure/cosmos and @azure/identity are fetched by bun on
// first run. It prints counts only. It prints no resource IDs.
//
// Limit: before the collector fix deployed on 2026-12-08, each run overwrote the last, so
// a runId older than 2026-12-07 returns 0. Runs from 2026-12-07 on are kept side by side.

import { readFileSync } from "node:fs";
import { CosmosClient } from "@azure/cosmos";
import { AzureCliCredential } from "@azure/identity";

const endpoint = process.env.COSMOS_ENDPOINT;
if (!endpoint) throw new Error("set COSMOS_ENDPOINT");

const container = new CosmosClient({ endpoint, aadCredentials: new AzureCliCredential() })
  .database("grc")
  .container("assessments");

async function q(query: string, parameters: { name: string; value: string }[] = []) {
  return (await container.items.query({ query, parameters }).fetchAll()).resources;
}

// Q1: which collection runs exist in the store, and how many documents carry each runId.
const Q_RUNS =
  "SELECT c.runId, c.collectedAt, COUNT(1) AS docs FROM c GROUP BY c.runId, c.collectedAt";

// Q2: the latest run (this is how the generator pins a report).
const Q_LATEST = "SELECT TOP 1 c.runId, c.collectedAt FROM c ORDER BY c.collectedAt DESC";

// Q3: open findings for the pinned run (the SAR's "Open findings").
const Q_OPEN = "SELECT VALUE COUNT(1) FROM c WHERE c.runId = @run AND c.status = 'Unhealthy'";

// Q4: the same findings by severity (the SAR's "By severity"). A missing, null or empty
// severity is counted as 'Unknown', the same as the generator does.
const Q_BY_SEVERITY =
  "SELECT s.severity, COUNT(1) AS n FROM (" +
  "SELECT (IS_DEFINED(c.severity) AND NOT IS_NULL(c.severity) AND c.severity != '' " +
  "? c.severity : 'Unknown') AS severity " +
  "FROM c WHERE c.runId = @run AND c.status = 'Unhealthy') s GROUP BY s.severity";

// Q5: the findings themselves, for the pair-by-pair comparison with the SAR text.
const Q_PAIRS =
  "SELECT c.assessmentId, c.resourceId FROM c WHERE c.runId = @run AND c.status = 'Unhealthy'";

// Q6: documents in the run that carry any severity value at all.
const Q_WITH_SEVERITY =
  "SELECT VALUE COUNT(1) FROM c WHERE c.runId = @run AND IS_DEFINED(c.severity) AND NOT IS_NULL(c.severity)";

const runs = await q(Q_RUNS);
console.log("Q1 runs in store:", JSON.stringify(runs));

const latest = (await q(Q_LATEST))[0];
const runId = process.argv[2] ?? latest.runId;
console.log("Q2 latest run:", JSON.stringify(latest), "| using runId", runId);

const p = [{ name: "@run", value: runId }];
console.log("Q3 open findings:", JSON.stringify(await q(Q_OPEN, p)));
console.log("Q4 by severity:", JSON.stringify(await q(Q_BY_SEVERITY, p)));
console.log("Q6 documents with a severity value:", JSON.stringify(await q(Q_WITH_SEVERITY, p)));

const sarPath = process.argv[3];
if (sarPath) {
  const text = readFileSync(sarPath, "utf8");
  const pinned = /\*\*Collection run:\*\* `([^`]+)`/.exec(text)?.[1];
  const inSar = [...text.matchAll(/- Resource: `([^`]*)`\n- Assessment ID: `([^`]*)`/g)]
    .map((m) => `${m[2]}|${m[1]}`)
    .sort();
  const inStore = (await q(Q_PAIRS, p))
    .map((r: { assessmentId: string; resourceId: string }) => `${r.assessmentId}|${r.resourceId}`)
    .sort();
  console.log("SAR pinned run:", pinned, "| matches runId used:", pinned === runId);
  console.log("SAR findings:", inSar.length, "| store findings:", inStore.length);
  console.log(
    "pair-by-pair identical:",
    inSar.length === inStore.length && inSar.every((v, i) => v === inStore[i]),
  );
}
