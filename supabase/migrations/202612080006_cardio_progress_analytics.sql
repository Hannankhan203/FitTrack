-- Bounded transfer for owner-scoped Progress aggregates. Source only; do not
-- apply without the normal reviewed migration deployment process.
create or replace function public.fittrack_cardio_analytics(
  p_from timestamptz default null,
  p_through timestamptz default null
)
returns jsonb
language sql
stable
security invoker
set search_path = public, pg_temp
as $$
  with scoped as (
    select activity_type_id, duration_seconds, distance_km,
           calories_burned_kcal
    from public.cardio_activities
    where owner_user_id = (select auth.uid())
      and (p_from is null or activity_at >= p_from)
      and (p_through is null or activity_at < p_through)
  ),
  totals as (
    select count(*)::bigint as activity_count,
           coalesce(sum(duration_seconds), 0)::numeric as duration_seconds,
           count(distance_km)::bigint as distance_recorded_count,
           coalesce(sum(distance_km), 0)::double precision as distance_value,
           count(calories_burned_kcal)::bigint as calories_recorded_count,
           coalesce(sum(calories_burned_kcal), 0)::bigint as calories_value
    from scoped
  ),
  grouped as (
    select activity_type_id,
           count(*)::bigint as activity_count,
           coalesce(sum(duration_seconds), 0)::numeric as duration_seconds,
           count(distance_km)::bigint as distance_recorded_count,
           coalesce(sum(distance_km), 0)::double precision as distance_value,
           count(calories_burned_kcal)::bigint as calories_recorded_count,
           coalesce(sum(calories_burned_kcal), 0)::bigint as calories_value
    from scoped
    group by activity_type_id
  )
  select jsonb_build_object(
    'activity_count', totals.activity_count,
    'duration_seconds', totals.duration_seconds,
    'distance_recorded_count', totals.distance_recorded_count,
    'distance_value', totals.distance_value,
    'calories_recorded_count', totals.calories_recorded_count,
    'calories_value', totals.calories_value,
    'by_type', coalesce((
      select jsonb_agg(jsonb_build_object(
        'activity_type_id', grouped.activity_type_id,
        'activity_count', grouped.activity_count,
        'duration_seconds', grouped.duration_seconds,
        'distance_recorded_count', grouped.distance_recorded_count,
        'distance_value', grouped.distance_value,
        'calories_recorded_count', grouped.calories_recorded_count,
        'calories_value', grouped.calories_value
      ) order by grouped.activity_type_id)
      from grouped
    ), '[]'::jsonb)
  )
  from totals;
$$;

revoke all on function public.fittrack_cardio_analytics(timestamptz, timestamptz)
  from public, anon;
grant execute on function public.fittrack_cardio_analytics(timestamptz, timestamptz)
  to authenticated;
