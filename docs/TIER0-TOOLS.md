# Tier 0 tools: tflint and checkov

The rubric names three Tier 0 checks: `terraform fmt`/`validate`, tflint and checkov
(docs/RUBRIC.md, dimension 1). This page says how to run all of them again, which
versions gave the results below, and what became of every finding.

These checks are not in a CI workflow. They run on your machine.

## Run them

From the repo root:

```bash
terraform fmt -check -recursive stages/

for s in stages/*/; do
  (cd "$s" && terraform init -backend=false -input=false -lockfile=readonly >/dev/null && terraform validate)
done

checkov -d stages --framework terraform --compact

tflint --init                      # once; installs the azurerm ruleset named in .tflint.hcl
for s in stages/*/; do
  tflint --chdir="$s" --config="$PWD/.tflint.hcl" || echo "tflint findings in $s"
done
```

Expected: `fmt` prints nothing, every `validate` says the configuration is valid, checkov
prints `Failed checks: 0` with the skips listed below, and tflint prints nothing and
exits 0 in each stage.

tflint is not in Homebrew. Download the release for your platform from
github.com/terraform-linters/tflint/releases, then check it against the release's
`checksums.txt` before you unzip it:

```bash
grep tflint_darwin_arm64.zip checksums.txt | shasum -a 256 -c -
```

## Versions behind the results (run 2026-12-07)

| Tool | Version |
|---|---|
| terraform | 1.17.3 |
| azurerm provider (locked) | 4.81.0 |
| tflint | 0.66.0 (darwin arm64, checksum matched `checksums.txt`) |
| tflint terraform ruleset | 0.17.0, bundled, `recommended` preset |
| tflint azurerm ruleset | 0.33.0, installed by `tflint --init` |
| checkov | 3.4.14 |

## Result

| | Before | After |
|---|---|---|
| checkov failed | 22 | 0 (4 fixed, 18 skipped with a reason) |
| checkov parse errors | 2 files | 0 |
| tflint findings | 9 (stages 03 and 04) | 0 (9 skipped with a reason, 7 of them an open decision, see L1) |

Stage 02 has no checkov or tflint findings. Stages 01, 02 and 06 have no tflint findings.

checkov returns check results only for resources in stages 02, 03 and 04. It returns none for
stages 01 and 06, which hold management groups, resource groups, policy definitions and
assignments, a user-assigned identity, role assignments and a Log Analytics workspace. So a
clean checkov run says nothing about those two stages.

## What changed in code

A Terraform plan was run against the live state after the edits (read-only, `-lock=false`).
Four resources change in place, listed below. None is applied yet, so the nightly drift job
will report them until someone applies. Stages 01 and 06 plan clean. Stage 02 plans no resource
change; its plan shows only an output difference (`KeyVaults` tier `Free` to `Standard`)
that these edits do not cause.

| ID | Change | Plan delta |
|---|---|---|
| F1 | `if` is quoted as `"if"` in the policy rules of stage 01 and stage 06. checkov could not parse those two files, so it was skipping every resource in them. | None. Stages 01 and 06 plan clean. This fixes parsing only: checkov still runs no check on any resource in those two stages. |
| F2 | `https_only = true` on both Function Apps (CKV_AZURE_70). Both apps have HTTP triggers that take a function key. | `azurerm_linux_function_app.collectors` and `.reporting`: update in place, `https_only` false to true. |
| F3 | `access_key_metadata_writes_enabled = false` on the Cosmos account (CKV_AZURE_132). Keys are already off, so this only closes a second path. | `azurerm_cosmosdb_account.evidence`: update in place, `access_key_metadata_writes_enabled` true to false. |
| F4 | `account_replication_type = "GRS"` on the evidence storage account (CKV_AZURE_206). LRS keeps three copies in one region. GRS adds a second region, which matters for reports that cannot be rewritten. Cost is negligible for kilobytes. | `azurerm_storage_account.evidence`: update in place, `account_replication_type` LRS to GRS. The plan shows no replace. The provider forces a new account only when moving to or from ZRS, GZRS or RAGZRS (docs: azurerm `storage_account`, `account_replication_type`; provider source `sa.go` lines 1186 to 1194). |

If the owner would rather keep LRS on the evidence account, revert F4 and put back
`#checkov:skip=CKV_AZURE_206` with the owner's acceptance of the regional-loss risk written here.

## Skipped findings

Each skip is an inline comment in the code: `#checkov:skip=ID:reason` inside the resource
block, or `# tflint-ignore: rule` on the line above it. The comment names the
row ID from this table.

| ID | Check and where | Why it is skipped | Source checked |
|---|---|---|---|
| L1 | tflint `azurerm_resources_missing_prevent_destroy`: 8 resources in stage 03 (Cosmos account, database, three containers, evidence storage account, `reports` container, collector runtime storage) and 1 in stage 04 (reporting runtime storage) | The documented teardown is `terraform destroy` per stage (docs/SETUP.md, labs/04-evidence/README.md), and the WORM policy is left unlocked so destroy works. `prevent_destroy` would make that command fail. For the two runtime storage accounts the skip holds: they hold Functions scratch only. For the seven evidence resources it is a held skip and an open owner decision, see "Open decisions". `prevent_destroy` changes no live resource (no plan delta, reasoned from Terraform semantics) and affects only the manual course-end teardown, not drift, the gate or the timers. | `docs/SETUP.md` lines 125 to 126; `stages/03-evidence-store/main.tf` WORM comment; tflint-ruleset-azurerm v0.33.0 `docs/rules/azurerm_resources_missing_prevent_destroy.md` (fetched 2026-12-07: the rule flags data-bearing resources and asks for `prevent_destroy = true`) |
| C1 | CKV_AZURE_33 queue logging: evidence storage account, both runtime storage accounts | No queues of ours exist, so there is nothing to log. The inline `queue_properties` block is deprecated in azurerm 4.81 and will be removed in 5.0. A non-deprecated resource, `azurerm_storage_account_queue_properties`, has a `logging` block, and setting queue service properties is a control-plane action that Owner and Contributor hold. But checkov's CKV_AZURE_33 reads only the inline `queue_properties` block, so that resource would add an object to every account and still leave the check failing. | azurerm v4.81.0 `storage_account_resource.go` (deprecation message, read path); `terraform providers schema` (queue_properties resource, `logging` block, not deprecated); Microsoft Learn "Authorize with Microsoft Entra ID" table (Set Queue Service Properties maps to `Microsoft.Storage/storageAccounts/queueServices/read`); checkov source `StorageAccountLoggingQueueServiceEnabled.py` |
| C2 | CKV_AZURE_59 public network access: evidence storage account, both runtime storage accounts | The Functions run on the Consumption plan. It has no private endpoint and no virtual network integration, so closing public access would cut off the reporting Function and the Functions host. The evidence account has shared keys off, so every call already needs Entra ID. | Microsoft Learn `functions-networking-options.md` (Compare hosting options table); `storage-considerations.md` ("The storage account must be accessible to the function app") |
| C3 | CKV_AZURE_206 replication: both runtime storage accounts only (the evidence account is fixed, see F4) | LRS is deliberate for lab cost (docs/SETUP.md). The runtime accounts hold Functions scratch only, so a regional loss costs nothing that cannot be rebuilt. | `docs/SETUP.md` line 29; `labs/05-reports/README.md` cost row |
| C4 | CKV_AZURE_225 zone redundancy and CKV_AZURE_212 minimum instances: both Y1 service plans | Microsoft says the Consumption plan does not support zone redundancy, and the Functions host adds and removes instances itself, so there is no minimum to set. The provider's `service_plan` page (line 72) says `zone_balancing_enabled` can be true on Consumption SKUs, which conflicts. Microsoft's page is the one taken here. Not tried: setting `worker_count` or `zone_balancing_enabled` on Y1. | Microsoft Learn `functions-zone-redundancy.md` ("Zone redundancy isn't supported in the Consumption plan"); `consumption-plan.md`; azurerm `service_plan` docs line 72 (the conflicting note) |
| C5 | CKV_AZURE_221 public network access: both Function Apps | The check reads only `public_network_access_enabled = false`. Consumption has no private endpoint, so with that setting nothing could reach the app. Reasoned, not tried: it would also block `az functionapp deployment source config-zip` and the lab `curl` calls to the keyed routes `collect`, `poam` and `sar`. The timers do not need inbound access. Microsoft's alternative for Consumption is App Service access restrictions (`ip_restriction`). That was not adopted: it would not clear this check, it needs an allow rule for the operator's changing IP before the lab `curl` steps work, and the routes are already behind function keys and HTTPS-only (F2). No workflow in `.github/workflows` calls an `azurewebsites` name. See "Open decisions". | Microsoft Learn `functions-networking-options.md` (line 29 and line 41); checkov source `FunctionAppPublicAccessDisabled.py`; `labs/04-evidence/README.md` line 184 and `labs/05-reports/README.md` lines 61 and 62 (the `curl` calls); `functions/*/function_app.py` (timer and route triggers); `rg azurewebsites .github` (no match) |
| C6 | CKV_AZURE_99 restricted access and CKV_AZURE_101 public network access: Cosmos account | CKV_AZURE_101 needs `public_network_access_enabled = false`, which cuts off the Functions (Consumption has no private endpoint). CKV_AZURE_99 can be passed: `is_virtual_network_filter_enabled = true` with `ip_range_filter = ["0.0.0.0"]` admits public Azure datacenters, and checkov accepts it. That was not adopted. It lets in any Azure tenant's traffic, so it narrows little, and the laptop seed script (`labs/04-evidence/README.md` lines 146 to 148) and Data Explorer (line 201) would stop working until the operator and portal IPs are added and kept current. Keys are off, so every call needs Entra ID. Terraform and the drift job use the ARM path, which an IP filter does not govern (reasoned, not tried). See "Open decisions". | azurerm `cosmosdb_account` docs lines 141 to 145 (`ip_range_filter`, `0.0.0.0`); Microsoft Learn `ip-addresses.md` line 65 ("add the entire data center to your allowlist"); checkov source `CosmosDBAccountsRestrictedAccess.py` |
| C7 | CKV_AZURE_100 customer-managed key: Cosmos account | Setting `key_vault_key_id` forces a new account, which destroys the evidence database. It would also need a Key Vault and key. | azurerm v4.81.0 docs, `cosmosdb_account` ("Changing this forces a new resource to be created") |
| C8 | CKV_AZURE_140 local authentication: Cosmos account | False positive. checkov 3.4.14 reads `local_authentication_disabled`, which azurerm 4.81 marks deprecated. The code sets `local_authentication_enabled = false`, which is the same control. | checkov source `CosmosDBLocalAuthDisabled.py`; `terraform providers schema` deprecation message for `local_authentication_disabled` |

## Open decisions

The rule for this lane is that a skip never hides an exposure that is fixable without
breaking the pipeline. Three skips are held while the owner decides. Nothing here has been
decided yet.

- **L1, `prevent_destroy` on the seven evidence resources** (Cosmos account, database,
  three containers, evidence storage account, `reports` container). It has no plan delta. It
  breaks only the one-command course-end teardown. If the owner says yes, add
  `lifecycle { prevent_destroy = true }` to those resources, drop their `tflint-ignore`
  lines, and add a teardown note to docs/SETUP.md (set the flag to false, apply once, then
  destroy). Until then, the claim that every skip reason is upheld is not met for these
  resources. The skip holds on the two runtime storage accounts.
- **C6, Cosmos IP filter.** `ip_range_filter = ["0.0.0.0"]` passes CKV_AZURE_99 and is an
  in-place update to the live account, but it trades a clean check for broad admission and
  lost laptop and portal access, as C6 says.
- **C5, Function App `ip_restriction`.** Default deny with the SCM site left open would cut
  inbound exposure of the keyed routes without touching timers. It is an in-place update,
  does not clear CKV_AZURE_221, and needs an operator IP supplied as a variable.
- C2, C5 and C6 all clear if the Functions move to Flex Consumption or Premium with
  private endpoints. That is a redesign, not a lint fix.

## What this does not prove

It shows the code passes two linters with the skips above. It does not show the skipped
controls are met in the cloud, only that the reason for each skip holds in this design.
tflint reads the code only. It does not read live state. The reasoned claims (the C5 deploy
cut-off, the C6 ARM path, L1 having no plan delta, the C4 `worker_count` behavior) were not
tried in Azure.
