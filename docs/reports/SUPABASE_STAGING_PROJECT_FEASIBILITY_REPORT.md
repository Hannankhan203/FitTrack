# Supabase Staging Project Feasibility — FitTrack

- **Investigation date:** 2026-12-14
- **Scope:** Local Supabase configuration and deployment-readiness documentation review, plus current official Supabase documentation/pricing research.
- **Existing organization:** `FitTrack` (user-provided)
- **Existing project treated as production:** `Hannankhan203's Project`, reference `ugbvuvjrzxqyjvyrhcxr` (user-provided)
- **Outcome:** A second Free project is supported by Supabase's published Free-plan allowance, subject to account/organization quota eligibility. This audit did not create one and cannot verify the organization’s current plan, owner/admin quota consumption, or project-creation screen requirements.

## Scope and evidence

Repository review was limited to `supabase/config.toml` and the existing deployment-readiness audit. The local config uses `project_id = "fittrack"` as a local alias and says to link this checkout to a staging project explicitly before any database/function deployment. It does not establish the organization’s billing plan or available project allowance. The prior readiness report identifies `ugbvuvjrzxqyjvyrhcxr` as the current production project and blocks deployment pending a separate staging rehearsal.

The organization and existing-project details in this report are user-provided. Supabase plan and quota statements below come from official sources accessed on **2026-12-14**. No Supabase dashboard account state was inspected, so account-specific plan, member roles, prior Free projects across organizations, quota state, and the project creation flow remain unverified.

## Official sources consulted

1. [Supabase pricing](https://supabase.com/pricing) — Free plan price, project allowance, database, egress, Storage, Auth, Functions, Realtime, logging, backup and pause limits.
2. [About billing on Supabase](https://supabase.com/docs/guides/platform/billing-on-supabase) — two Free projects, scope across organizations, paused-project quota behavior, organization-level plan and usage aggregation.
3. [Billing FAQ](https://supabase.com/docs/guides/platform/billing-faq) — Free project quota qualifications involving Owner/Admin members, paused projects, organization plans and payment/billing details.
4. [Project Pausing](https://supabase.com/docs/guides/platform/free-project-pausing) — inactivity behavior, notice, restoration window and resume behavior.
5. [Compute and Disk](https://supabase.com/docs/guides/platform/compute-and-disk) — Free Nano compute characteristics.
6. [Understanding Database and Disk Size](https://supabase.com/docs/guides/platform/database-size) — Free disk size and read-only behavior at disk pressure.

## Findings

### Can the FitTrack organization have a second Free project?

**Yes, if the existing organization is on the Free plan and the applicable Free-project quota is available.** Supabase currently grants two active Free projects. The allowance is not two per organization: it applies across organizations where the user is an Owner or Administrator. Supabase explicitly describes either two projects in one Free organization or one project in each of two Free organizations. Paused projects do not count toward the active Free-project limit. [Billing documentation](https://supabase.com/docs/guides/platform/billing-on-supabase)

The existing production project likely consumes one active Free slot **only if** it is itself on the Free plan and active. This report cannot verify the plan or how many other eligible projects exist. Supabase’s Billing FAQ also warns that another Owner/Admin member’s exhausted Free-project allowance can affect launching a Free project in an organization. Check the organization’s plan, active/paused project list, and Owner/Admin eligibility in the Dashboard before proceeding. [Billing FAQ](https://supabase.com/docs/guides/platform/billing-faq)

### Does staging require a paid plan?

**No paid plan is required by the published project allowance** if the staging project fits within the remaining Free-plan quota and the organization is on Free. Free is listed at **$0/month**, with up to two active projects. Supabase does not permit mixing Free and paid projects within one organization; all projects share the organization’s plan. If the existing FitTrack organization is paid, a Free staging project cannot be added there under a mixed plan. [Pricing](https://supabase.com/pricing), [billing documentation](https://supabase.com/docs/guides/platform/billing-on-supabase)

### Is a payment method required?

The official current materials reviewed describe Free as $0 and state the two-project Free entitlement; they describe credit-card/payment-method setup in connection with paid billing. They do **not** clearly state in the pages reviewed that every Free project creation must or must not pass a payment-method check. Therefore:

- Published pricing does not require upgrading to a paid plan for an eligible second Free project.
- No payment method requirement for this particular account/project creation flow could be independently confirmed from public documentation.
- To honor the no-card/no-charge requirement, stop if the Dashboard asks for a card, paid-plan selection, paid add-on, or any billing action. Do not submit payment details or accept an upgrade. Confirm with Supabase support if the Free project flow is blocked.

Supabase says paid plans require a payment method in its billing setup guidance; that does not establish a card prerequisite for a Free-plan project. [Billing setup](https://supabase.com/docs/guides/platform/get-set-up-for-billing), [Billing FAQ](https://supabase.com/docs/guides/platform/billing-faq)

### Does creating another organization increase the allowance?

**No, not for the same eligible Owner/Admin user.** The allowance is across all organizations where that user has Owner or Administrator privileges. A second Free organization can be useful only if the FitTrack organization is on a paid plan and the user still has an available Free-project slot; it does not create another entitlement. Supabase explicitly permits allocating two projects across two Free organizations, one per organization. [Billing documentation](https://supabase.com/docs/guides/platform/billing-on-supabase)

### Free-project inactivity and staging implications

Free projects can pause automatically after insufficient database activity over a seven-day period. Supabase says a few user requests per day typically suffice but this is not guaranteed. It sends an advance warning and then a pause confirmation. A paused project retains its data and configuration and can be resumed in the Dashboard for up to one year after pausing. This means an infrequently used staging backend may be unavailable when manual QA resumes; schedule a resume and readiness check before a test session. Free projects can also be paused manually. [Project Pausing](https://supabase.com/docs/guides/platform/free-project-pausing), [Pricing](https://supabase.com/pricing)

Supabase states paused projects do not count against the active Free-project allowance; they also do not accrue compute usage while paused. Do not rely on inactivity as a data-retention guarantee beyond the documented one-year restore window. [Billing documentation](https://supabase.com/docs/guides/platform/billing-on-supabase), [Billing FAQ](https://supabase.com/docs/guides/platform/billing-faq)

### Relevant Free-plan limits

| Area | Published Free allowance / behavior | FitTrack staging implication |
|---|---|---|
| Projects | Two active Free projects per eligible user across organizations; paused projects excluded. | If production occupies one active Free slot, one more may be available, subject to organization/member quota checks. |
| Database | 500 MB database size per project. | Suitable for schema/migration rehearsal and controlled test records; keep catalog/test data modest. |
| Compute | Nano, shared CPU, up to 0.5 GB RAM, $0 on Free. | Lower and shared resources can make performance measurements unlike production. |
| Underlying DB disk | Fixed 2 GB disk; read-only mode may begin at 95% disk usage; full disk can stop Postgres. The separate 500 MB database quota does not itself trigger this disk safeguard. | Avoid bulk photo/database loads and monitor disk/WAL usage; this is not a production-scale performance environment. |
| Storage | 1 GB, with a 50 MB maximum file upload size; quota is organization-level and usage is aggregated across projects. | FitTrack’s 10 MiB photo cap fits the per-file limit, but image testing consumes the shared Storage allowance. |
| Egress | 5 GB uncached and 5 GB cached egress; usage quotas aggregate across projects in the organization. | Keep test downloads and signed-URL/image viewing modest. |
| Auth | 50,000 monthly active users included; basic Auth features available. | Sufficient for a small staging account set, but use test-only accounts. |
| Edge Functions | 500,000 invocations included. | Low-volume function QA is within the published allowance, but account-deletion function deployment/secrets still need separate review/approval. |
| Realtime | 2 million messages and 200 peak connections included. | More than sufficient for a small manual test, if used. |
| Logs | 1 day API/database log retention in pricing comparison. | Capture sanitized diagnostic details promptly during QA. |
| Backups / recovery | Automatic backups and PITR are not included on Free. | Staging is disposable; do not treat it as a backup of production or store irreplaceable data. |
| Branching / add-ons | Branching is not included on Free; add-ons may be paid. | Use a separately created staging project; do not enable paid branching/add-ons. |

Quota details and aggregation are documented in [pricing](https://supabase.com/pricing) and [billing](https://supabase.com/docs/guides/platform/billing-on-supabase). Free compute and disk characteristics are documented in [Compute and Disk](https://supabase.com/docs/guides/platform/compute-and-disk) and [Database Size](https://supabase.com/docs/guides/platform/database-size). These limits and UI details can change; check official sources again immediately before project creation.

## Feasibility conclusion

| Question | Finding |
|---|---|
| Can a second project be Free in the same FitTrack organization? | **Yes, conditionally**: the organization must be Free and account/member quota eligibility must allow it. |
| Does the published allowance require a paid plan? | **No**, not if the project qualifies within the Free allowance. |
| Is a payment method definitely unnecessary in the user's account flow? | **Not conclusively verified** by the official pages reviewed. Stop if the Dashboard requests one or any paid action. |
| Does a separate organization add another free allowance? | **No** for the same eligible Owner/Admin user; the two-project allowance spans organizations. It can separate plans if the existing org is paid, subject to remaining eligibility. |
| Is Free suitable for staging? | **Yes for low-volume migration and functional QA**, with automatic pausing, modest shared resources, quota, no automatic backups/PITR, and no production performance/SLA guarantees. |

## Recommended next step

Do not use or change the existing production project. In the Supabase Dashboard, the user can read the FitTrack organization’s current plan, active/paused project count, and Owner/Admin membership status. If it is on Free and one active Free slot is available, create a separately named staging project in that organization and explicitly keep the plan Free. If the organization is paid, use a separate Free organization only if the user's global eligible Free quota is available; remember that doing so does not increase the allowance.

Before confirming project creation, verify the page shows a Free/$0 plan and no paid compute/add-ons/payment requirement. Cancel if the UI asks for billing details, a paid plan, or paid add-on. Once created by the user, treat the staging project as a disposable isolated target: link only a staging checkout/configuration to its exact reference, deploy reviewed migrations only after separate authorization, use test accounts/data, and never point the production app configuration at staging or the staging app at production credentials.

## Limitations and uncertainties

- The current FitTrack organization’s plan, current project count, user role, other Owner/Admin members, and quota availability were not inspected.
- Public official documentation confirms two active Free projects across organizations but does not conclusively document whether this particular account’s Free project creation screen might request a payment method or impose account-specific verification.
- Public plan limits may change; this report reflects official pages accessed on 2026-12-14.
- Free pausing is activity-based and the precise activity threshold is not guaranteed.
- Free staging is not equivalent to production for capacity, availability, backups, restore guarantees, performance, or support.

## Safety confirmation

No Supabase project or organization was created. No billing/subscription setting or payment method was changed. No credential, token, password, or secret was requested or exposed. No remote CLI, SQL, migration, deployment, linking, reset, repair, Storage, Edge Function, or other remote operation was performed. The existing production project was not modified. No application code, migration, or Supabase configuration was changed.
