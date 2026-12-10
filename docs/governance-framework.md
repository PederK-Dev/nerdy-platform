# Governance framework: Nerdy Logistics booking platform

How Nerdy Logistics decides which rules apply to its Azure platform, how exceptions are
granted, and how the rules link to cost and risk. The rules themselves are code in
`infra/governance/` (state `governance.tfstate`); this document explains how they are run.

Status: 10 December 2026. Owner: platform admins (`sg-nerdy-platform-admins`).

## 1. Policy hierarchy

| Level | What is set there | Today (lab) | Target (production) |
| --- | --- | --- | --- |
| 1. Tenant root / management group | Company-wide guardrails that no team may weaken: allowed regions, required tags | Not used (one subscription) | Move `nerdy-guardrails` here so every new subscription inherits it |
| 2. Subscription | Initiatives for the platform: preventive, corrective and detective | Three assignments (below) | Same, per subscription (dev, prod) |
| 3. Resource group / resource | Exemptions only, each with an owner and an expiry date | One waiver | Same |

A lower level can only **narrow** a rule through a documented exemption. It never gets a
weaker copy of the rule.

| Assignment | Control type | Effect | Why this effect |
| --- | --- | --- | --- |
| `nerdy-guardrails` | Preventive | Deny | Must never happen: data outside Norway East, Norway West or Sweden Central (GDPR), or a resource group with no owner, environment or department (no one pays, no one answers) |
| `nerdy-tag-inheritance` | Corrective | Modify + remediation | The fix is safe and automatic: resources copy the tags of their resource group |
| `nerdy-security-audit` | Detective | Audit | The fix needs a person or would break the lab: local accounts and keys, App Insights local auth, Key Vault purge protection |

Rules for changing policy:

- New rules start as **Audit** for one weekly cycle. When the report shows no false hits,
  they move to **Deny** or **Modify**.
- Only platform admins apply `infra/governance`, from a workstation, after a pull request.
  The pipeline identity (Contributor) cannot write policies, exemptions or locks, so a
  workload change can never switch off the rules that govern it.
- Built-in definitions are referenced by ID, checked against the Azure/azure-policy
  repository before use.

Shared responsibility: Microsoft runs the datacentres, hosts and the AKS control plane.
Nerdy Logistics always keeps data, accounts and access management, so the detective
controls are grouped as "Customer responsibility: identity and access" and
"Customer responsibility: data protection".

## 2. Exception handling

An exception is a time-limited, documented decision to accept a risk. It is never a disabled
rule.

1. **Request.** Ticket (`GOV-nnn`) with the resource, the rule, the reason, any compensating
   control, the owner and an expiry date (at most 90 days).
2. **Evidence.** The request must show why the rule cannot be met. If the evidence does not
   hold, there is no exception. Example: an exemption drafted for an App Service plan that
   seemed unable to take tags was dropped when the Activity Log showed that a normal update
   added them.
3. **Approve.** A platform admin approves the technical side. Management accepts the business
   risk. In the lab one person holds both roles; production needs two people.
4. **Implement as code.** Azure Policy: `azurerm_*_policy_exemption`, category `Waiver` or
   `Mitigated`, with `expires_on`. Container images: an entry in `app/.trivyignore.yaml`
   with `expired_at`.
5. **Monitor.** The weekly `compliance` workflow lists every exemption and flags those that
   expire within 30 days.
6. **Expire.** When the date passes, the rule applies again by itself: Azure Policy
   re-evaluates, and Trivy fails the build until someone reviews the finding.

Exception register:

| ID | Rule | Category | Reason | Owner | Expires |
| --- | --- | --- | --- | --- | --- |
| GOV-001 `waiver-kv-purge-protection-lab` | Key Vault deletion protection (Audit) | Waiver | Lab is destroyed after each session; purge protection would block rebuilding with the same name. Soft delete (7 days) still applies. | peder | 2027-01-10 |
| CVE-2026-31789 in `app/.trivyignore.yaml` | Trivy: no critical vulnerabilities | Accepted risk | libssl3 overflow affects 32-bit systems only; image and nodes are 64-bit; no fixed base image yet | peder | 2027-01-10 |

## 3. Links to cost and risk

Each rule produces a number that someone outside the platform team uses.

| Metric | Source | Target | Used for | Owner | Value on 10 Dec 2026 |
| --- | --- | --- | --- | --- | --- |
| Tag compliance | `nerdy-tag-inheritance`, `nerdy-guardrails` | 100 % | CFO cost showback by department and workload (Cost Management grouped by tag) | Finance, platform admins | 100 % inheritance; 97 % guardrails (one deleted group, cleared at next scan) |
| Location compliance | `nerdy-guardrails` | 100 % | GDPR data-residency risk | Management | 100 % |
| Open security findings | `nerdy-security-audit` | None older than 30 days | Risk register | Technical support lead | 1 (App Insights accepts non-Entra ingestion) |
| Exceptions expiring in 30 days | `compliance` workflow | Each reviewed before expiry | Risk register | Platform admins | 1 (GOV-001) |
| Role changes outside JIT | Activity Log alert, `ops/queries/identity.kql` | 0 unexplained | Access risk | Platform admins | 0 |
| Error budget used | `ops/queries/slo.kql` | Under 100 % per month | Availability risk, release decisions | Developers lead | About 1.5 % used by the incident exercise |

## 4. Review cadence

| When | What | Who |
| --- | --- | --- |
| Weekly (Monday 06:17 UTC) | `compliance` workflow: findings and exemptions | Platform admins |
| Monthly | Error budget and open findings | Platform admins, Technical support lead |
| Quarterly | Access review (`ops/scripts/access-review.sh`); promote Audit rules to Deny where ready | Platform admins, Management |
