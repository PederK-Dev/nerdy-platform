#!/usr/bin/env bash
# Steady background traffic to booking-api from inside the cluster, for incident
# exercises: one booking every half second (about 120 a minute) for N minutes.
# The pod carries access=booking-api, which the network policy requires.
#
#   ./ops/scripts/steady-load.sh 40        start 40 minutes of load
#   kubectl delete job -n booking -l app=steady-load    stop it early
set -euo pipefail

MINUTES="${1:-30}"
REQUESTS=$((MINUTES * 120))
NAME="steady-load-$(date +%s)"

kubectl apply -f - <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: ${NAME}
  namespace: booking
  labels:
    app: steady-load
spec:
  backoffLimit: 0
  ttlSecondsAfterFinished: 600
  template:
    metadata:
      labels:
        app: steady-load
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
              for i in \$(seq 1 ${REQUESTS}); do
                curl -s -o /dev/null -m 5 http://booking-api/book
                sleep 0.5
              done
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop: ["ALL"]
EOF
echo "$(date -u +%H:%M:%S) UTC: ${NAME} started, ${REQUESTS} bookings over about ${MINUTES} minutes."
