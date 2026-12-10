#!/usr/bin/env bash
# Quarterly access review (Entra ID access reviews need P2, so this is the free route).
#
# Lists every Azure role assignment in the subscription and every member of the
# Nerdy Logistics groups, and flags what the reviewer must look at. Each group owner
# confirms or removes access; the CSV and the decisions are kept as evidence.
#
# Run as an identity admin: ./ops/scripts/access-review.sh
set -euo pipefail
command -v jq >/dev/null || { echo "Needs jq: sudo apt install -y jq"; exit 1; }

DATE=$(date +%Y-%m-%d)
CSV="access-review-$DATE.csv"
PRIVILEGED='Owner|Contributor|User Access Administrator|Role Based Access Control Administrator|Azure Kubernetes Service RBAC Cluster Admin'

echo "== Access review $DATE, subscription $(az account show --query name -o tsv)"

echo
echo "== MFA position"
SD=$(az rest --method get --url https://graph.microsoft.com/v1.0/policies/identitySecurityDefaultsEnforcementPolicy --query isEnabled -o tsv 2>/dev/null || echo "unknown (could not read the policy)")
echo "Security defaults enabled (MFA for everyone, legacy sign-in blocked): $SD"

az role assignment list --all \
  --query "[].{principal:principalName, type:principalType, role:roleDefinitionName, scope:scope, note:description}" \
  -o json >assignments.json

echo
echo "== Role assignments"
jq -r '["PRINCIPAL","TYPE","ROLE","SCOPE"], (.[] | [(if (.principal // "") == "" then "(deleted)" else .principal end), .type, .role, (.scope | sub("^/subscriptions/[^/]+"; "sub"))]) | @tsv' assignments.json |
  awk -F'\t' '{ printf "%-36s %-17s %-44s %s\n", $1, $2, $3, $4 }'

echo
echo "== Flags for the reviewer"
jq -r --arg p "$PRIVILEGED" '.[] | select(.role | test("^(" + $p + ")$")) | "PRIVILEGED   \(.role) -> \(if (.principal // "") == "" then "(deleted)" else .principal end) (\(.type))"' assignments.json
jq -r '.[] | select(.type == "User") | "DIRECT USER  \(.role) -> \(.principal) (should normally be via a group)"' assignments.json
jq -r '.[] | select((.note // "") | startswith("JIT")) | "JIT LEFTOVER \(.role) -> \(.principal) (JIT roles should already be gone)"' assignments.json
jq -r '.[] | select(.principal == null or .principal == "") | "ORPHANED     \(.role) at \(.scope) (principal deleted)"' assignments.json

echo
echo "== Group members"
for G in $(az ad group list --filter "startswith(displayName,'sg-nerdy-')" --query "[].displayName" -o tsv); do
  MEMBERS=$(az ad group member list -g "$G" --query "[].displayName" -o tsv | paste -sd ',' -)
  echo "$G: ${MEMBERS:-<empty>}"
done

jq -r '["date","principal","type","role","scope","decision"], (.[] | ["'"$DATE"'", (if (.principal // "") == "" then "(deleted)" else .principal end), .type, .role, .scope, ""]) | @csv' assignments.json >"$CSV"
rm -f assignments.json
echo
echo "Saved $CSV. Owners fill in the decision column (keep/remove) and sign off."
