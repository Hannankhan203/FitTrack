-- Source-only additive RLS tightening for tracking_schedule_preferences.
-- Review and apply through the normal migration deployment process.
-- Never execute this migration as part of app startup or automated tests.
--
-- Design guarantees:
-- - Restricts new authenticated INSERTs to category = 'training' so legacy
--   clients or direct API calls can no longer create Nutrition, Steps,
--   Hydration, or Weight schedule rows.
-- - Preserves owner-based access control ((select auth.uid()) = user_id).
-- - Preserves the existing table CHECK constraint and historical rows for all
--   five categories without deleting, rewriting, or invalidating existing data.
-- - Leaves tracking_schedule_preferences_owner_select unchanged so all stored
--   historical rows remain readable.
-- - Leaves Training schedule saves and effective-dated clears ('unconfigured'
--   rows with category = 'training') fully functional.
-- - Leaves the immutability trigger, grants, and account-deletion freeze policy
--   unchanged.

drop policy if exists tracking_schedule_preferences_owner_insert
  on public.tracking_schedule_preferences;
create policy tracking_schedule_preferences_owner_insert
on public.tracking_schedule_preferences
for insert to authenticated
with check (
  (select auth.uid()) = user_id
  and category = 'training'
);
