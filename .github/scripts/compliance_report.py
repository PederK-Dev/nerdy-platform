"""Turn Azure Policy results into a short compliance report.

Reads the output of `az policy state summarize`, `az policy state list` (non-compliant
only) and `az policy exemption list`. Writes a Markdown report to the GitHub run summary
and every non-compliant finding to compliance.csv. Only the Nerdy Logistics
assignments (names starting with "nerdy-") are reported.
"""

import csv
import json
import os
import sys
from datetime import datetime, timezone

PREFIX = "nerdy-"
WARN_DAYS = 30  # flag exemptions that expire within this many days


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def last(resource_id):
    return (resource_id or "").rstrip("/").split("/")[-1]


def main(summary_path, noncompliant_path, exemptions_path):
    summary = load(summary_path)
    findings = [
        f for f in load(noncompliant_path) if (f.get("policyAssignmentName") or "").startswith(PREFIX)
    ]
    exemptions = load(exemptions_path)
    now = datetime.now(timezone.utc)

    lines = [f"### Policy compliance: {now:%Y-%m-%d %H:%M} UTC", ""]
    lines += ["| Assignment | Compliant resources | Non-compliant resources | Compliance |", "| --- | --- | --- | --- |"]
    total_c = total_n = 0
    for a in summary.get("policyAssignments", []):
        name = last(a.get("policyAssignmentId"))
        if not name.startswith(PREFIX):
            continue
        details = a.get("results", {}).get("resourceDetails", []) or []
        c = sum(d.get("count", 0) for d in details if d.get("complianceState", "").lower() == "compliant")
        n = sum(d.get("count", 0) for d in details if d.get("complianceState", "").lower() == "noncompliant")
        total_c += c
        total_n += n
        pct = f"{100 * c / (c + n):.0f} %" if c + n else "n/a"
        lines.append(f"| {name} | {c} | {n} | {pct} |")
    pct = f"{100 * total_c / (total_c + total_n):.0f} %" if total_c + total_n else "n/a"
    lines += [f"| **All** | **{total_c}** | **{total_n}** | **{pct}** |", ""]

    lines += ["#### Non-compliant resources", ""]
    if findings:
        lines += ["| Assignment | Policy | Resource | Type |", "| --- | --- | --- | --- |"]
        for f in findings:
            lines.append(
                f"| {f.get('policyAssignmentName')} | {f.get('policyDefinitionReferenceId') or f.get('policyDefinitionName')} "
                f"| {last(f.get('resourceId'))} | {f.get('resourceType')} |"
            )
    else:
        lines.append("None.")
    lines.append("")

    lines += ["#### Exemptions (accepted exceptions)", ""]
    if exemptions:
        lines += ["| Exemption | Category | Expires | Status |", "| --- | --- | --- | --- |"]
        for e in exemptions:
            expires = e.get("expiresOn")
            status = "no expiry date (review!)"
            if expires:
                when = datetime.fromisoformat(expires.replace("Z", "+00:00"))
                days = (when - now).days
                status = "expired" if days < 0 else f"{days} days left" + (" (review soon)" if days <= WARN_DAYS else "")
            lines.append(f"| {e.get('name')} | {e.get('exemptionCategory')} | {(expires or '-')[:10]} | {status} |")
    else:
        lines.append("None.")

    report = "\n".join(lines) + "\n"
    print(report)
    with open(os.environ.get("GITHUB_STEP_SUMMARY", os.devnull), "a", encoding="utf-8") as out:
        out.write(report)

    with open("compliance.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["date", "assignment", "policy", "resource", "type", "state"])
        for x in findings:
            w.writerow([
                f"{now:%Y-%m-%d}", x.get("policyAssignmentName"),
                x.get("policyDefinitionReferenceId") or x.get("policyDefinitionName"),
                last(x.get("resourceId")), x.get("resourceType"), x.get("complianceState"),
            ])


if __name__ == "__main__":
    main(*sys.argv[1:4])
