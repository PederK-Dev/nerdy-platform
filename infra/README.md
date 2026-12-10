# Infrastructure as Code: Nerdy Logistics booking platform

Terraform (azurerm 5.x) for the booking platform. Both environments are built from
the same modules and differ only in their settings.

```
infra/
  envs/
    dev/       Free AKS tier, 1-2 nodes, no zones, LRS storage   -> state: dev.tfstate
    prod/      Standard AKS tier, 2-3 nodes in 3 zones, GRS      -> state: prod.tfstate
  modules/
    platform/    composition: one environment, built from the modules below
    network/     virtual network and AKS node subnet
    monitoring/  Log Analytics workspace and Application Insights
    registry/    Azure Container Registry (admin user off)
    keyvault/    Key Vault in RBAC mode, App Insights connection string as a secret
    storage/     Blob storage in Norway with the Milestone 2 lifecycle rules
    aks/         AKS, AcrPull, cluster admins, Container insights, audit logs
  governance/  Azure Policy guardrails, compliance, Activity Log -> state: governance.tfstate
  access/      Entra ID groups and test users, subscription roles -> state: access.tfstate
```

## Governance (`infra/governance`)

Applied by the platform owner from a workstation, **not** by the pipeline. The pipeline
identity (Contributor) cannot write policy assignments or exemptions, so a workload change
can never switch off the rules that govern it. The `infra` workflow ignores this folder.

| Assignment | Kind | Effect | Rules |
| --- | --- | --- | --- |
| `nerdy-guardrails` | Preventive | Deny | Resources and resource groups only in Norway East, Norway West, Sweden Central (GDPR). Resource groups need `owner`, `environment`, `department` tags |
| `nerdy-tag-inheritance` | Corrective | Modify | Resources missing `owner`, `environment`, `department`, `workload` get them from their resource group; remediation tasks fix existing resources |
| `nerdy-security-audit` | Detective | Audit | AKS local accounts off, ACR admin user off, storage shared keys off, App Insights Entra-only ingestion, Key Vault purge protection |

- **Exceptions** are policy exemptions with a reason, an owner and an expiry date
  (`waiver-kv-purge-protection-lab`, expires 2027-01-10), never a disabled rule.
- **Compliance report:** the `compliance` workflow runs every Monday and by hand.
- **Framework:** how rules are layered, how exceptions are granted and how compliance feeds
  cost and risk metrics is in `docs/governance-framework.md`.
- **Audit log:** the subscription Activity Log goes to `log-nerdy-security` (Norway East,
  90 days), which outlives the dev and prod environments. A `CanNotDelete` lock keeps the
  pipeline (Contributor) from deleting it, and every role assignment or deleted policy
  assignment sends an email (`ag-nerdy-oncall`).

## Access (`infra/access`)

Applied by an identity admin, not the pipeline (the pipeline has no Graph permissions).
Creates the department groups, disabled test users, and the subscription-level roles,
then writes the group IDs to `groups.json`, which the environments read:

```bash
cd infra/access
terraform init && terraform apply
terraform output -json group_ids > groups.json
```

```bash
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
cd infra/governance
terraform init
terraform plan -out governance.tfplan
terraform apply governance.tfplan
```

Needs `TF_VAR_alert_email` (where alerts go). To remove governance, delete the lock first.

## Design rules

- **Remote state** in `stnerdypedertfstate` (Norway East): Entra ID login only, versioning
  and 7-day soft delete, resource lock. Terraform locks the state file during a run.
- **No secrets in code or in GitHub.** GitHub Actions signs in to Azure with OIDC
  (federated credentials for the `dev` and `prod` environments). Locally, Terraform
  uses the Azure CLI login. The registry admin user and storage keys are turned off.
- **Mandatory tags** on every resource: owner, environment, workload, department.
- **Data stays in Norway**: storage is pinned to Norway East by a variable validation.

## Run locally

```bash
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
cd infra/envs/dev
terraform init
terraform validate
terraform plan
```
