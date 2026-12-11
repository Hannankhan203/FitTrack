-- Harden source-defined table privileges for all account data. This forward
-- migration is safe to repeat and does not alter authenticated or service-role
-- grants. Migration 014 already handles the service-only operation table.
revoke all on table public.profiles from public, anon;
revoke all on table public.fitness_profiles from public, anon;
revoke all on table public.fitness_targets from public, anon;
revoke all on table public.custom_exercises from public, anon;
revoke all on table public.workout_templates from public, anon;
revoke all on table public.workout_template_exercises from public, anon;
revoke all on table public.workout_sessions from public, anon;
revoke all on table public.workout_session_exercises from public, anon;
revoke all on table public.workout_sets from public, anon;
revoke all on table public.cardio_activities from public, anon;
revoke all on table public.daily_step_records from public, anon;
revoke all on table public.daily_step_goals from public, anon;
revoke all on table public.food_items from public, anon;
revoke all on table public.meal_entries from public, anon;
revoke all on table public.nutrition_daily_goals from public, anon;
revoke all on table public.hydration_entries from public, anon;
revoke all on table public.hydration_daily_goals from public, anon;
revoke all on table public.weight_records from public, anon;
revoke all on table public.weight_goals from public, anon;
revoke all on table public.progress_photos from public, anon;
