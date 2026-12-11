# Azure Policy results before any fixes, 2026-12-03

Evidence basis: INSPECTION (a listing Azure Policy reported). Added to this folder on
2026-12-11, after the capstone was graded and the estate was torn down. It is not part of
the graded submission. The header lines and the table below are copied unchanged from the
file saved on 2026-12-03. That file also held planning notes, which are left out here.

Saved 2026-12-03 14:10 UTC. Scope: rg-fafo-prod and rg-fafo-legacy (the seed estate).

- Failed checks (noncompliant results): 31
- Source: Azure Policy, read with: az policy state list. Nothing was changed in Azure.
- Removed: subscription, tenant and owner details. Kept: resource names, which include a 6-character code.
- Some failures overlap, because more than one policy set checks the same thing.
- This is not the nightly report. That report reads Defender for Cloud, a different source.
- No check flagged the SSH and RDP rules on nsg-fafo-open.

| Resource | Failed check | Policy set | Checked (UTC) |
|---|---|---|---|
| app-fafo-26aa2a | App Service apps should have resource logs enabled | SecurityCenterBuiltIn | 2026-12-03T14:01:05 |
| app-fafo-26aa2a | App Service apps should only be accessible over HTTPS | SecurityCenterBuiltIn | 2026-12-03T14:01:02 |
| app-fafo-26aa2a | App Service apps should require FTPS only | SecurityCenterBuiltIn | 2026-12-03T14:01:03 |
| app-fafo-26aa2a | App Service apps should use managed identity | SecurityCenterBuiltIn | 2026-12-03T14:01:03 |
| app-fafo-26aa2a | App Service apps should use the latest TLS version | SecurityCenterBuiltIn | 2026-12-03T14:01:03 |
| app-fafo-26aa2a | App Service apps should have authentication enabled | nist-csf-20 | 2026-12-03T14:01:03 |
| app-fafo-26aa2a | Audit resource location matches resource group location | nist-csf-20 | 2026-12-03T14:01:02 |
| kv-fafo-26aa2a | Azure Key Vault should have firewall enabled or public network access disabled | SecurityCenterBuiltIn | 2026-12-03T14:00:56 |
| kv-fafo-26aa2a | Azure Key Vault should use RBAC permission model | SecurityCenterBuiltIn | 2026-12-03T14:00:56 |
| kv-fafo-26aa2a | Azure Key Vaults should use private link | SecurityCenterBuiltIn | 2026-12-03T14:00:56 |
| kv-fafo-26aa2a | Key vaults should have deletion protection enabled | SecurityCenterBuiltIn | 2026-12-03T14:00:56 |
| kv-fafo-26aa2a | Resource logs in Key Vault should be enabled | SecurityCenterBuiltIn | 2026-12-03T14:00:56 |
| kv-fafo-26aa2a | Azure Key Vault should use RBAC permission model | nist-csf-20 | 2026-12-03T14:00:56 |
| kv-fafo-26aa2a | Key vaults should have deletion protection enabled | nist-csf-20 | 2026-12-03T14:00:56 |
| kv-fafo-26aa2a | Resource logs in Key Vault should be enabled | nist-csf-20 | 2026-12-03T14:00:56 |
| nsg-fafo-open | Flow logs should be configured for every network security group | nist-csf-20 | 2026-12-03T14:00:58 |
| plan-fafo-free-westus3 | Audit resource location matches resource group location | nist-csf-20 | 2026-12-03T14:01:02 |
| rg-fafo-legacy | cge-require-env-tag-rg | cge-grc-baseline | 2026-12-03T14:00:59 |
| stfafoarch26aa2a | Storage accounts should restrict network access using virtual network rules | SecurityCenterBuiltIn | 2026-12-03T14:01:00 |
| stfafoarch26aa2a | Storage accounts should use private link | SecurityCenterBuiltIn | 2026-12-03T14:01:00 |
| stfafoarch26aa2a | cge-dine-storage-diagnostics | cge-grc-baseline | 2026-12-03T14:01:01 |
| stfafologs26aa2a | Storage accounts should prevent shared key access | SecurityCenterBuiltIn | 2026-12-03T14:01:00 |
| stfafologs26aa2a | Storage accounts should restrict network access using virtual network rules | SecurityCenterBuiltIn | 2026-12-03T14:01:00 |
| stfafologs26aa2a | Storage accounts should use private link | SecurityCenterBuiltIn | 2026-12-03T14:01:00 |
| stfafologs26aa2a | cge-dine-storage-diagnostics | cge-grc-baseline | 2026-12-03T14:01:00 |
| stfafopub26aa2a | Secure transfer to storage accounts should be enabled | SecurityCenterBuiltIn | 2026-12-03T14:01:00 |
| stfafopub26aa2a | Storage accounts should prevent shared key access | SecurityCenterBuiltIn | 2026-12-03T14:01:00 |
| stfafopub26aa2a | Storage accounts should restrict network access using virtual network rules | SecurityCenterBuiltIn | 2026-12-03T14:01:00 |
| stfafopub26aa2a | Storage accounts should use private link | SecurityCenterBuiltIn | 2026-12-03T14:01:01 |
| stfafopub26aa2a | cge-dine-storage-diagnostics | cge-grc-baseline | 2026-12-03T14:01:01 |
| vnet-fafo | Azure DDoS Protection should be enabled | SecurityCenterBuiltIn | 2026-12-03T14:00:59 |

## What this shows

The starting position of the seed estate under the built-in policy sets and the starter's
baseline: 31 noncompliant results across `rg-fafo-prod` and `rg-fafo-legacy`. The only row
for `nsg-fafo-open` is about flow logs. No row is about its rule allowing ports 22 and 3389
from the internet. The control this fork added for that rule was tested three days later:
[03-mgmt-ports-noncompliant.txt](03-mgmt-ports-noncompliant.txt).

## What this does not show

- It lists failures only. It cannot show which checks ran and passed, or which settings no
  check looked at.
- Why no built-in check reported the rule is not established here.
- The exact `az policy state list` arguments were not saved with the file.
- The estate was destroyed on 2026-12-10, so this listing cannot be produced again.
