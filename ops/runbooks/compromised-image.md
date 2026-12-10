# Runbook: compromised container image or tampered workload

**Service:** booking-api / pricing-api on AKS (`booking` namespace). **Owner:** Technical support (on-call, Kongsvinger and Bodø). **Escalation:** platform admin (JIT access to prod), Management (customer impact or data exposure).

A workload is running something the pipeline did not build, scan and release: an image that was pushed outside the pipeline, a tag that now points to different content, or a deployment changed by hand.

## 1. Detect

| Signal | Where |
| --- | --- |
| SLO burn-rate alert (critical 14x/1 h, warning 3x/6 h) | Email from `ag-nerdy-oncall`, `alert-nerdy-<env>-slo-burn-*` |
| Kubernetes change made by a person, not the pipeline | `ops/queries/slo.kql` query 4 (AKS audit log) |
| Running image digest differs from the pipeline build | Step 2 below |
| Trivy finds a new CRITICAL vulnerability in a running image | `app` workflow scan, or a re-scan |

Write down **T0** (when it started, from the data) and **T-detect** (when the alert or report arrived).

## 2. Triage (target: 15 minutes)

1. Get access: `az aks get-credentials -g rg-nerdy-<env> -n aks-nerdy-<env>` then `kubelogin convert-kubeconfig -l azurecli`. In prod, request JIT first (`jit-access` workflow, reason = incident number).
2. Which slot is live, and what runs in each slot:
   ```bash
   kubectl get svc booking-api -n booking -o jsonpath='{.spec.selector.slot}{"\n"}'
   kubectl get deploy -n booking -L slot,version -o wide
   kubectl get pods -n booking -o custom-columns=POD:.metadata.name,IMAGE:.status.containerStatuses[0].imageID
   ```
3. Compare each digest with the registry and the pipeline run for that tag (tag = git commit):
   `az acr repository show -n acrnerdypeder<env>01 --image booking-api:<tag> --query digest`.
   Different digest, or a tag with no matching commit or green `app` run = **image compromised**.
4. Who changed the deployment: `slo.kql` query 4. The pipeline identity is expected; a person is not.
5. Impact: `slo.kql` queries 1 and 2 (error rate and burn rate per 5 minutes, by version and pod).

## 3. Contain (target: 5 minutes after triage)

1. **Move users to the known-good slot** (the other slot keeps the last good release):
   ```bash
   kubectl patch svc booking-api -n booking -p '{"spec":{"selector":{"app":"booking-api","slot":"<good slot>"}}}'
   ```
   Write down **T-contain**.
2. Keep evidence before removing anything: save `kubectl get deploy <bad> -n booking -o yaml`, the pod logs
   (`kubectl logs`), the digest, and the audit query result to the incident folder.
3. Stop the suspect pods: `kubectl scale deploy/<bad deployment> -n booking --replicas=0`.
4. If the image may hold or have read secrets: rotate the App Insights connection string and any secret the
   pods could read (Key Vault), and check the Activity Log for new role assignments (`identity.kql` query 1).
5. Lock the suspect image so it cannot be changed or deleted until reviewed:
   `az acr repository update -n acrnerdypeder<env>01 --image booking-api:<tag> --write-enabled false --delete-enabled false`.

## 4. Eradicate and recover

1. Find how it got in: registry push outside the pipeline (who has AcrPush?), manual `kubectl`, or a stolen credential.
   Remove that access (access review, `ops/scripts/access-review.sh`).
2. Release a known-good commit through the `app` workflow only: build, Trivy scan, blue-green, SLO gate.
3. Recovered when the burn rate is below 1 for 30 minutes (`slo.kql` query 1). Write down **T-recover**.

## 5. Close

- Incident note: timeline (T0, T-detect, T-contain, T-recover), cause, impact (failed bookings), actions.
- **MTTD** = T-detect − T0. **MTTR** = T-recover − T0. Time to contain = T-contain − T-detect.
- Follow-ups go into the backlog with an owner and date. Remove JIT access (it expires by itself).

## Prevention in place

Images only from the pipeline (Trivy gate, tag = commit, `az acr import` promotion), no registry admin user,
AKS local accounts off, Developers cannot write in prod, every role change alerts, AKS audit log kept.
Next steps: image signing and verification at admission, and Azure Policy "allowed images" on the clusters.
