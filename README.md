# Nerdy Logistics booking platform

Infrastructure, pipeline and application for the Nerdy Logistics booking platform
(Noroff Cloud Infrastructure, Milestone 4).

| Folder | Contents |
| --- | --- |
| `infra/` | Terraform: modules and the dev and prod environments (see `infra/README.md`) |
| `app/` | booking-api and pricing-api (one Node.js image), Kubernetes manifests, release script |
| `.github/workflows/` | `infra` (Terraform), `app` (build and release), `drift` (drift check), `compliance` (policy report) |
| `ops/` | Operations: runbooks (DoS, compromised image), KQL queries (identity, SLO), access review and load scripts |
| `docs/` | `governance-framework.md`: policy hierarchy, exception handling, links to cost and risk |

## Pipelines

| Workflow | Trigger | What it does |
| --- | --- | --- |
| `infra` | Push to `infra/**`, or by hand | Terraform plan and apply for dev, then prod after approval |
| `app` | Push to `app/**`, or by hand | Build, scan (Trivy), push, release to dev, then promote the same image to prod after approval |
| `drift` | By hand | `terraform plan -detailed-exitcode`: reports any difference between Azure and the code |
| `compliance` | Mondays, or by hand | Azure Policy compliance report for the Nerdy Logistics assignments, with exemptions and their expiry |
| `jit-access` | By hand, needs approval | Just-in-time AKS role for 15–60 minutes, removed automatically |

All workflows sign in to Azure with OIDC. There are no client secrets, registry passwords
or storage keys. The `prod` environment needs an approval and accepts only the `main` branch.

## Release and rollback strategy

booking-api is released **blue-green**: two copies (slots) of the deployment exist, and the
`booking-api` Service points at one of them. `app/deploy/bluegreen.sh` runs these steps:

1. Deploy the new version to the idle slot. Users stay on the live slot.
2. Smoke test the idle slot through the `booking-api-preview` Service.
   A failure stops the release before any user is affected.
3. Switch the `booking-api` Service to the new slot.
4. **SLO gate:** send 600 bookings through the live Service from inside the cluster.
5. Keep the release only if it meets the Milestone 1 SLOs:
   **availability at least 99.95 %** and **p95 latency under 200 ms**.
   Otherwise the Service is switched back to the old slot, which kept running, and the job fails.

| Situation | Action | Time to recover |
| --- | --- | --- |
| Smoke test fails | Release stops, no switch | No user impact |
| SLO gate fails | Automatic switch back to the old slot | Seconds after the gate ends |
| Problem found later | Run the switch by hand: `kubectl patch svc booking-api -n booking -p '{"spec":{"selector":{"app":"booking-api","slot":"<old slot>"}}}'` | Seconds |
| Error budget under 20 % | No releases except reliability fixes (Milestone 3 budget policy) | – |

pricing-api is internal and uses a rolling update with readiness probes.

## Access model

One Entra ID group per department (`sg-nerdy-<department>`), plus `sg-nerdy-platform-admins`.
Office (Kongsvinger or Bodø) is a user attribute. Roles are given to groups, never to people.

| Group | Subscription | dev cluster | prod cluster |
| --- | --- | --- | --- |
| Management | Reader (oversight, audit logs) | – | – |
| Finance | Cost Management Reader | – | – |
| Technical support | Reader, AKS Cluster User | AKS RBAC Reader | AKS RBAC Reader, approves prod releases |
| Developers | AKS Cluster User | AKS RBAC Writer in `booking` only | none: changes reach prod only through the pipeline |
| Platform admins | Reader, AKS Cluster User | AKS RBAC Cluster Admin | **just in time** (`jit-access`) |
| Design, HR, Consultants, Sales | – | – | – |

Pipeline identity: Contributor (cannot change policy or roles) plus RBAC Administrator limited
to eight AKS and Key Vault roles. Quarterly review: `ops/scripts/access-review.sh`.

## Monitoring and incident response

SLO alerts per environment (`infra/modules/monitoring/alerts.tf`), from Application Insights request data,
all to the shared on-call action group `ag-nerdy-oncall`:

| Alert | Condition | Severity |
| --- | --- | --- |
| Burn rate critical | Error budget burn >= 14x over 1 h **and** 5 min | Sev 1, act now |
| Burn rate warning | Error budget burn >= 3x over 6 h **and** 30 min | Sev 2, today |
| Latency | p95 >= 200 ms over 30 min | Sev 2, today |

Logs are SIEM-ready: the apps write one JSON object per line (level, event, service, version), and requests,
dependencies, AKS audit and the Activity Log all sit in Log Analytics with UTC timestamps. Runbooks:
`ops/runbooks/`. Queries: `ops/queries/`.

**Prod on/off:** the repository variable `PROD_ENABLED` (`true`/`false`) decides whether pushes deploy to prod,
so prod can stay torn down between lab sessions without every push trying to rebuild it.
