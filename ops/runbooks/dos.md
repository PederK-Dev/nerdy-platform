# Runbook: denial of service (DoS) against booking

**Service:** booking-api behind the AKS app routing ingress (managed NGINX). **Owner:** Technical support (on-call). **Escalation:** platform admin (JIT in prod), Management (customer communication), Microsoft support for volumetric attacks.

Booking slows down or fails because of more traffic than the platform can serve. It may be an attack or a legitimate peak (Black Week, Christmas, January returns: 10–15x normal). The first job is to tell them apart.

## 1. Detect

| Signal | Where |
| --- | --- |
| SLO latency alert (p95 >= 200 ms over 30 min) | Email `alert-nerdy-<env>-slo-latency` |
| SLO burn-rate alert (timeouts and 5xx count as failed bookings) | Email `alert-nerdy-<env>-slo-burn-*` |
| HPA at its maximum, nodes at their maximum | `kubectl get hpa -n booking`, `kubectl top nodes` |
| Request rate far above the usual level | `slo.kql` query 1 (Total per 5 minutes) |

Write down **T0** (start of the spike, from the data) and **T-detect**.

## 2. Triage (target: 15 minutes)

1. Access as in the image runbook (JIT in prod).
2. Is it a known peak? Check the marketing and seasonal calendar with Sales. A legitimate peak spreads over many
   clients and normal paths; an attack usually comes from few sources, one path, or odd user agents.
3. Who is calling, at the ingress (NGINX access logs in ContainerLogV2, namespace `app-routing-system`):
   ```kql
   ContainerLogV2
   | where TimeGenerated > ago(30m) and PodNamespace == "app-routing-system"
   | parse tostring(LogMessage) with ClientIp " - " * "\"" Method " " Path " " *
   | summarize Requests = count() by ClientIp, Path
   | top 20 by Requests
   ```
4. Capacity: `kubectl get hpa -n booking`, `kubectl get pods -n booking`, `kubectl top pods -n booking`.

## 3. Contain

Legitimate peak:
1. Raise capacity: HPA `maxReplicas` and the node pool maximum (`node_max_count`) through Terraform and the pipeline.
2. Keep the booking path first: pricing-api is internal and can be scaled separately.

Attack:
1. Rate limit per client at the ingress (annotations on the booking ingress):
   `nginx.ingress.kubernetes.io/limit-rps: "10"`, `nginx.ingress.kubernetes.io/limit-connections: "20"`.
2. Block the worst source ranges: `nginx.ingress.kubernetes.io/denylist-source-range: "<cidr>,<cidr>"`.
3. Keep scaling within the cost guardrail (budget alerts); an attack must not turn into an unbounded bill.
4. Volumetric attack (the network, not the app, is full): Azure's default infrastructure DDoS protection covers
   the platform; open a Microsoft support case. Decide on Azure DDoS Network Protection or a WAF (Front Door)
   if this repeats; both have a fixed monthly cost.

Write down **T-contain** (error rate and latency back under the SLO).

## 4. Recover

1. Watch `slo.kql` query 1 until the burn rate is below 1 and p95 below 200 ms for 30 minutes (**T-recover**).
2. Remove temporary blocks once traffic is normal; keep rate limits that proved useful (change through Git).
3. Scale back down (HPA does this by itself; node pool maximum back through Terraform).

## 5. Close

- Incident note: timeline, sources, impact (failed and slow bookings), what was blocked and for how long.
- **MTTD** = T-detect − T0, **MTTR** = T-recover − T0.
- Follow-ups: permanent rate limits, WAF decision, load test of the new limits before the next peak season.
