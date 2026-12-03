# How GitHub connects to Azure

GitHub signs in to Azure with a short-lived token (OIDC). No password or key is stored.

## What changed from the starter

| Starter | This fork | Why |
|---|---|---|
| Contributor on `mg-grc` | Custom role, read plus six key or settings reads | A check should not be able to change what it checks |
| Blob Data Contributor on state | Blob Data Reader, plans run with `-lock=false` | CI never writes state |
| Name-based sign-in subject | Prefix read from GitHub | Newer repos put numeric IDs in the subject |
| `backend.hcl` | Backend settings passed in from secrets | The file is ignored by Git, so CI never had it |
| IDs and email as variables | Secrets, apart from the client ID | Variables are not masked in public logs |
| Full plan posted as an issue | Resource addresses and actions in the run summary | Plan text holds resource IDs |
| A failed setup could pass | Drift and a broken check both turn the run red | Silence must not look like success |
| Third-party conftest action on `master` | Conftest download with a checked hash; actions pinned | Code that can request a token should not move |
| Deployer taken from whoever runs Terraform | Pinned with `deployer_object_id` | CI planned itself in as the deployer, a nightly false alarm |
| Function region default `centralus` | `westus3`, where the apps run | A plain apply would have deleted and rebuilt both apps |
| `ENABLE_ORYX_BUILD` always compared | Ignored | Zip deploys remove it, another nightly false alarm |

## Trust boundary

Only branches inside this fork run the Azure-connected gate, and the pull request subject
and `main` are the only sign-in subjects trusted.

## Blast radius and what is left

The role has no write or delete actions. It can list storage keys, because Terraform needs
them to refresh the Function App storage. On accounts that allow shared keys, such as the
Function App storage, those keys could be used to change data. The evidence account turns
shared keys off. It can also list Cosmos DB keys and connection strings, because the Terraform provider asks for
them. The evidence account has key sign-in turned off, so these do not open it. State can hold sensitive values, and this identity can read it.

Rollback: delete the `AZURE_CLIENT_ID` repository variable and both workflows go idle.
