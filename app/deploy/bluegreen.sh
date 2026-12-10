#!/usr/bin/env bash
# Blue-green release of booking-api with an SLO gate and automatic rollback.
#
#  1. Deploy the new version to the idle slot (blue or green). Users still hit the active slot.
#  2. Smoke test the idle slot through the preview Service. Fail here = users never saw it.
#  3. Switch the booking-api Service to the new slot.
#  4. SLO gate: send GATE_REQUESTS bookings through the live Service and measure.
#     Availability must be >= 99.95 % and p95 latency < 200 ms (the Milestone 1 SLOs).
#  5. Gate missed: switch the Service back to the old slot (rollback) and fail the job.
#     The old slot keeps running throughout, so rollback is one selector change.
#
# Needs a kubectl context for the cluster and these variables:
#   ENVIRONMENT  dev or prod
#   IMAGE        full image reference, for example acrnerdypederdev01.azurecr.io/booking-api:abc1234
#   TAG          image tag (git commit)
#   KEY_VAULT    Key Vault that holds appinsights-connection-string
#   FAIL_RATE    0 normally; above 0 releases a deliberately faulty version (release test)
set -euo pipefail

NS=booking
K8S="$(cd "$(dirname "$0")/../k8s" && pwd)"
GATE_REQUESTS="${GATE_REQUESTS:-600}"
SMOKE_REQUESTS="${SMOKE_REQUESTS:-5}"
MAX_ERROR_RATE=0.0005 # availability SLO 99.95 %
MAX_P95_MS=200        # latency SLO
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
export ENVIRONMENT IMAGE TAG FAIL_RATE="${FAIL_RATE:-0}"

render() { envsubst '${SLOT} ${IMAGE} ${TAG} ${ENVIRONMENT} ${FAIL_RATE}' <"$1"; }
now() { date -u +%H:%M:%S; }

# Sends N /book requests from a short-lived pod inside the cluster and prints
# one line per request: "<http status> <seconds>". The pod carries the label
# access=booking-api, which the network policy requires.
run_load() { # $1 service, $2 requests, $3 job name prefix
  local job
  job="$3-$(date +%s)"
  kubectl apply -f - >/dev/null <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: ${job}
  namespace: ${NS}
spec:
  backoffLimit: 0
  ttlSecondsAfterFinished: 900
  template:
    metadata:
      labels:
        access: booking-api
    spec:
      restartPolicy: Never
      securityContext:
        runAsNonRoot: true
        runAsUser: 65532
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: load
          image: curlimages/curl:8.11.1
          command: ["sh", "-c"]
          args:
            - |
              for i in \$(seq 1 $2); do
                curl -s -o /dev/null -m 5 -w '%{http_code} %{time_total}\n' http://$1/book
              done
              exit 0
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop: ["ALL"]
EOF
  kubectl wait --for=condition=complete "job/${job}" -n "$NS" --timeout=900s >/dev/null
  kubectl logs "job/${job}" -n "$NS"
}

# Reads load results; prints requests, failures, error rate and p95 in ms.
measure() {
  awk '{ n++; if ($1 != 201) f++; print $2 * 1000 | "sort -n > /tmp/lat.txt" }
       END { close("sort -n > /tmp/lat.txt"); printf "%d %d %.4f ", n, f, (n ? f / n : 1) }' <<<"$1"
  awk -v n="$(wc -l <<<"$1")" 'NR == int(n * 0.95 + 0.999) { printf "%d\n", $1 }' /tmp/lat.txt
}

echo "::group::Namespace, secret and pricing-api"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
CONN=$(az keyvault secret show --vault-name "$KEY_VAULT" -n appinsights-connection-string --query value -o tsv)
echo "::add-mask::$CONN"
kubectl create secret generic appinsights -n "$NS" --from-literal=connectionString="$CONN" \
  --dry-run=client -o yaml | kubectl apply -f -
render "$K8S/base.yaml" | kubectl apply -f -
kubectl apply -f "$K8S/networkpolicy.yaml" -f "$K8S/networkpolicy-pricing.yaml" -f "$K8S/ingress.yaml"
kubectl rollout status deploy/pricing-api -n "$NS" --timeout=300s
echo "::endgroup::"

ACTIVE=$(kubectl get svc booking-api -n "$NS" -o jsonpath='{.spec.selector.slot}' 2>/dev/null || true)
if [ "$ACTIVE" = "blue" ]; then IDLE=green; else IDLE=blue; fi
OLD_TAG=$([ -n "$ACTIVE" ] && kubectl get deploy "booking-api-$ACTIVE" -n "$NS" -o jsonpath='{.metadata.labels.version}' || echo none)
echo "$(now) Active slot: ${ACTIVE:-none} (version $OLD_TAG). Releasing $TAG to $IDLE."

echo "::group::1. Deploy $TAG to the idle slot ($IDLE)"
export SLOT=$IDLE
render "$K8S/booking-slot.yaml" | kubectl apply -f -
kubectl rollout status "deploy/booking-api-$IDLE" -n "$NS" --timeout=300s
render "$K8S/booking-preview.yaml" | kubectl apply -f -
echo "::endgroup::"

echo "::group::2. Smoke test $IDLE through booking-api-preview"
SMOKE=$(run_load booking-api-preview "$SMOKE_REQUESTS" smoke)
read -r S_N S_F _ S_P95 <<<"$(measure "$SMOKE")"
echo "$(now) Smoke: $S_N requests, $S_F failed, p95 ${S_P95} ms"
echo "::endgroup::"
if [ "$S_F" -gt 0 ]; then
  echo "::error::Smoke test failed on $IDLE. No traffic was switched; users stay on ${ACTIVE:-nothing}."
  {
    echo "### Release $TAG to $ENVIRONMENT: stopped before switch"
    echo "Smoke test on the idle slot failed ($S_F of $S_N requests). Live traffic was never moved."
  } >>"$SUMMARY"
  exit 1
fi

echo "::group::3. Switch live traffic to $IDLE"
SWITCH_TIME=$(now)
if [ -z "$ACTIVE" ]; then
  render "$K8S/booking-service.yaml" | kubectl apply -f -
else
  kubectl patch svc booking-api -n "$NS" \
    -p "{\"spec\":{\"selector\":{\"app\":\"booking-api\",\"slot\":\"$IDLE\"}}}"
fi
echo "$SWITCH_TIME Live traffic now goes to $IDLE ($TAG)."
echo "::endgroup::"

echo "::group::4. SLO gate: $GATE_REQUESTS bookings through the live Service"
GATE=$(run_load booking-api "$GATE_REQUESTS" slo-gate)
GATE_END=$(now)
read -r G_N G_F G_RATE G_P95 <<<"$(measure "$GATE")"
G_AVAIL=$(awk -v r="$G_RATE" 'BEGIN { printf "%.2f", (1 - r) * 100 }')
echo "$GATE_END Gate: $G_N requests, $G_F failed, availability ${G_AVAIL} %, p95 ${G_P95} ms"
echo "::endgroup::"

PASS=true
awk -v r="$G_RATE" -v m="$MAX_ERROR_RATE" 'BEGIN { exit !(r <= m) }' || PASS=false
[ "$G_P95" -lt "$MAX_P95_MS" ] || PASS=false

{
  echo "### Release $TAG to $ENVIRONMENT"
  echo "| Step | Result |"
  echo "| --- | --- |"
  echo "| Previous live slot | ${ACTIVE:-none} (version $OLD_TAG) |"
  echo "| New slot | $IDLE (version $TAG) |"
  if [ "$FAIL_RATE" != "0" ]; then
    echo "| Fault injected (release test) | $IDLE fails $(awk -v r="$FAIL_RATE" 'BEGIN { printf "%g", r * 100 }') % of bookings |"
  fi
  echo "| Smoke test on idle slot | $S_N requests, $S_F failed |"
  echo "| Traffic switched | $SWITCH_TIME UTC |"
  echo "| SLO gate (99.95 %, p95 < 200 ms) | $G_N requests, $G_F failed, availability $G_AVAIL %, p95 $G_P95 ms |"
} >>"$SUMMARY"

if [ "$PASS" = true ]; then
  if [ -n "$ACTIVE" ]; then
    KEPT="$ACTIVE kept warm for instant rollback"
  else
    KEPT="first release, so there is no older slot yet"
  fi
  echo "| Decision | **Passed.** $IDLE stays live; $KEPT |" >>"$SUMMARY"
  echo "$(now) SLO gate passed. $TAG is live in $ENVIRONMENT."
  exit 0
fi

if [ -n "$ACTIVE" ]; then
  kubectl patch svc booking-api -n "$NS" \
    -p "{\"spec\":{\"selector\":{\"app\":\"booking-api\",\"slot\":\"$ACTIVE\"}}}"
  ROLLBACK_TIME=$(now)
  echo "| Decision | **SLO missed. Rolled back** to $ACTIVE ($OLD_TAG) at $ROLLBACK_TIME UTC |" >>"$SUMMARY"
  echo "::error::SLO gate failed ($G_F of $G_N failed, p95 $G_P95 ms). Rolled back to $ACTIVE ($OLD_TAG) at $ROLLBACK_TIME UTC."
else
  echo "| Decision | **SLO missed.** First release, nothing to roll back to |" >>"$SUMMARY"
  echo "::error::SLO gate failed on the first release; nothing to roll back to."
fi
exit 1
