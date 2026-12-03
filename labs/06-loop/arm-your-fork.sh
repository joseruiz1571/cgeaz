#!/usr/bin/env bash
# Connect YOUR fork to YOUR sandbox subscription. Never run this for the upstream repo.
#
# Creates a GitHub OIDC identity with a read-mostly custom role, then stores the IDs in
# the fork. Trust boundary and limits: docs/CI-CONNECTION.md
# Setting AZURE_CLIENT_ID is the on switch, so it is the last step.
set -euo pipefail

GH_USER="${1:?usage: ./arm-your-fork.sh <your-github-username-or-org>}"
REPO="${2:-cgeaz}"
FULL="$GH_USER/$REPO"
MG=/providers/Microsoft.Management/managementGroups/mg-grc
ROLE="CGE-AZ CI Planner"
HERE=$(cd "$(dirname "$0")" && pwd)

SUB_ID=$(az account show --query id -o tsv)
TENANT_ID=$(az account show --query tenantId -o tsv)
DEPLOYER=$(az ad signed-in-user show --query id -o tsv)
OWNER=$(az group show -n rg-grc-sandbox-dev --query tags.owner -o tsv)
STATE_SA=$(sed -n 's/^storage_account_name *= *"\(.*\)"/\1/p' "$HERE/../03-foundation/backend.hcl")
for v in SUB_ID TENANT_ID DEPLOYER OWNER STATE_SA; do
  [ -n "${!v}" ] || { echo "could not resolve $v" >&2; exit 1; }
done

# Newer repos sign in with numeric IDs in the subject, so ask GitHub for the real prefix.
PREFIX=$(gh api "repos/$FULL/actions/oidc/customization/sub" --jq '.sub_claim_prefix // empty')
PREFIX=${PREFIX:-repo:$FULL}

echo ">> App registration"
NAME="github-$REPO-$GH_USER"
APP_ID=$(az ad app list --display-name "$NAME" --query "[?displayName=='$NAME'] | [0].appId" -o tsv)
[ -n "$APP_ID" ] || APP_ID=$(az ad app create --display-name "$NAME" --query appId -o tsv)
SP_ID=$(az ad sp list --filter "appId eq '$APP_ID'" --query "[0].id" -o tsv)
[ -n "$SP_ID" ] || SP_ID=$(az ad sp create --id "$APP_ID" --query id -o tsv)

echo ">> Federated credentials"
for pair in "pr|pull_request" "main|ref:refs/heads/main"; do
  CRED="$REPO-${pair%%|*}"; SUBJECT="$PREFIX:${pair#*|}"
  HAVE=$(az ad app federated-credential list --id "$APP_ID" --query "[?name=='$CRED'] | [0].subject" -o tsv)
  if [ -z "$HAVE" ]; then
    az ad app federated-credential create --id "$APP_ID" --output none --parameters "{
      \"name\": \"$CRED\",
      \"issuer\": \"https://token.actions.githubusercontent.com\",
      \"subject\": \"$SUBJECT\",
      \"audiences\": [\"api://AzureADTokenExchange\"]
    }"
  elif [ "$HAVE" != "$SUBJECT" ]; then
    echo "credential $CRED exists with a different subject; delete it and re-run" >&2; exit 1
  fi
done

echo ">> Custom role: $ROLE"
if [ -z "$(az role definition list --name "$ROLE" --scope "$MG" --query "[0].name" -o tsv)" ]; then
  az role definition create --output none --role-definition "{
    \"Name\": \"$ROLE\",
    \"Description\": \"Terraform plan for CGE-AZ: read, plus the settings and key reads a plan needs. No writes or deletes.\",
    \"Actions\": [
      \"*/read\",
      \"Microsoft.Storage/storageAccounts/listKeys/action\",
      \"Microsoft.Web/sites/config/list/action\",
      \"Microsoft.OperationalInsights/workspaces/sharedKeys/action\",
      \"Microsoft.DocumentDB/databaseAccounts/readonlykeys/action\",
      \"Microsoft.DocumentDB/databaseAccounts/listKeys/action\",
      \"Microsoft.DocumentDB/databaseAccounts/listConnectionStrings/action\"
    ],
    \"NotActions\": [],
    \"AssignableScopes\": [\"$MG\"]
  }"
fi

assign() { # role, scope; retries while the new role and identity spread through Azure
  for _ in 1 2 3 4 5 6; do
    az role assignment create --assignee-object-id "$SP_ID" \
      --assignee-principal-type ServicePrincipal --role "$1" --scope "$2" --output none && return 0
    sleep 10
  done
  echo "could not assign $1" >&2; return 1
}
assign "$ROLE" "$MG"
assign "Storage Blob Data Reader" "/subscriptions/$SUB_ID/resourceGroups/rg-grc-tfstate"

echo ">> Repository secrets (masked in logs), then the on switch"
printf %s "$TENANT_ID" | gh secret set AZURE_TENANT_ID -R "$FULL"
printf %s "$SUB_ID"    | gh secret set AZURE_SUBSCRIPTION_ID -R "$FULL"
printf %s "$STATE_SA"  | gh secret set STATE_STORAGE_ACCOUNT -R "$FULL"
printf %s "$OWNER"     | gh secret set OWNER_EMAIL -R "$FULL"
printf %s "$DEPLOYER"  | gh secret set DEPLOYER_OBJECT_ID -R "$FULL"
gh variable set AZURE_CLIENT_ID -R "$FULL" --body "$APP_ID"

echo "Done. Next: gh workflow run drift-detection -R $FULL"
