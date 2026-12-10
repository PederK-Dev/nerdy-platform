# Nerdy Logistics booking platform

Infrastructure, pipeline and application for the Nerdy Logistics booking platform
(Noroff Cloud Infrastructure, Milestone 4).

| Folder | Contents |
| --- | --- |
| `infra/` | Terraform: modules and the dev and prod environments (see `infra/README.md`) |
| `app/` | booking-api and pricing-api (one Node.js image), Kubernetes manifests, release script |
| `.github/workflows/` | `infra` (Terraform), `app` (build and release), `drift` (drift check), `compliance` (policy report) |

## Pipelines

| Workflow | Trigger | What it does |
| --- | --- | --- |
| `infra` | Push to `infra/**`, or by hand | Terraform plan and apply for dev, then prod after approval |
| `app` | Push to `app/**`, or by hand | Build, scan (Trivy), push, release to dev, then promote the same image to prod after approval |
| `drift` | By hand | `terraform plan -detailed-exitcode`: reports any difference between Azure and the code |
| `compliance` | Mondays, or by hand | Azure Policy compliance report for the Nerdy Logistics assignments, with exemptions and their expiry |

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
