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
```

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
