-- FitTrack Staging-only privilege preflight for candidate migration 016.
-- Read-only catalog queries. Run only after confirming the Staging dashboard
-- project reference is vqoefwrwvifocvmeahku. Do not use the Production project.

-- 1. Server version, session identity, and required versus observed roles.
with session_info as (
  select current_setting('server_version_num')::integer as version_num,
         current_user::text as session_role,
         coalesce((select rolsuper from pg_roles where rolname = current_user), false) as is_superuser
), expected_roles(role_name, required_for_migration) as (
  values ('anon', true), ('authenticated', true),
         ('postgres', false), ('supabase_admin', false), ('service_role', false)
)
select 'server'::text as check_name,
       version()::text as subject,
       concat('current_user=', s.session_role,
              '; server_version_num=', s.version_num,
              '; superuser=', s.is_superuser) as evidence,
       case when s.version_num >= 170000 then 'PASS' else 'FAIL' end as status
from session_info s
union all
select 'role_inventory', r.role_name,
       case when p.oid is null then 'role does not exist'
            else concat('oid=', p.oid, '; superuser=', p.rolsuper,
                        '; inherit=', p.rolinherit, '; can_login=', p.rolcanlogin)
       end,
       case when p.oid is not null then 'PASS'
            when r.required_for_migration then 'FAIL'
            else 'WARNING' end
from expected_roles r
left join pg_roles p on p.rolname = r.role_name
union all
select 'migration_scope', 'future table defaults',
       'migration 016 changes no default ACLs; grants for future tables belong in their own migrations',
       'PASS'
from session_info
order by check_name, subject;

-- 2. Expected relation inventory, owner, ordinary/partitioned kind, and row-security flag.
with expected(table_name) as (
  values ('profiles'), ('fitness_profiles'), ('fitness_targets'),
         ('custom_exercises'), ('workout_templates'),
         ('workout_template_exercises'), ('workout_sessions'),
         ('workout_session_exercises'), ('workout_sets'), ('cardio_activities'),
         ('daily_step_records'), ('daily_step_goals'), ('food_items'),
         ('meal_entries'), ('nutrition_daily_goals'), ('hydration_entries'),
         ('hydration_daily_goals'), ('weight_records'), ('weight_goals'),
         ('progress_photos')
), session_info as (
  select current_user::text as session_role,
         coalesce((select rolsuper from pg_roles where rolname = current_user), false) as is_superuser
)
select e.table_name,
       c.oid as relation_oid,
       case c.relkind when 'r' then 'ordinary table'
                      when 'p' then 'partitioned table'
                      else coalesce(c.relkind::text, 'missing') end as relation_kind,
       pg_get_userbyid(c.relowner) as owner_role,
       coalesce(c.relrowsecurity, false) as rls_enabled,
       coalesce(c.relforcerowsecurity, false) as rls_forced,
       case when c.oid is null then 'FAIL'
            when c.relkind not in ('r', 'p') then 'FAIL'
            when exists (
              select 1 from pg_inherits i where i.inhparent = c.oid
            ) then 'FAIL'
            else 'PASS' end as candidate_inventory_status,
       case when c.oid is null then 'NOT VERIFIED'
            when s.is_superuser or pg_get_userbyid(c.relowner) = s.session_role
              then 'PASS'
            else 'FAIL' end as current_role_ownership_status
from expected e
left join pg_class c
  on c.relname = e.table_name
 and c.relnamespace = 'public'::regnamespace
left join session_info s on true
order by e.table_name;

-- 3. Show every direct inheritance/partition path rooted at a target relation.
with recursive expected(table_name) as (
  values ('profiles'), ('fitness_profiles'), ('fitness_targets'),
         ('custom_exercises'), ('workout_templates'),
         ('workout_template_exercises'), ('workout_sessions'),
         ('workout_session_exercises'), ('workout_sets'), ('cardio_activities'),
         ('daily_step_records'), ('daily_step_goals'), ('food_items'),
         ('meal_entries'), ('nutrition_daily_goals'), ('hydration_entries'),
         ('hydration_daily_goals'), ('weight_records'), ('weight_goals'),
         ('progress_photos')
), roots as (
  select c.oid, e.table_name, array[c.oid]::oid[] as oid_path,
         array[e.table_name]::text[] as name_path
  from expected e
  join pg_class c on c.relname = e.table_name
  join pg_namespace n on n.oid = c.relnamespace and n.nspname = 'public'
), descendants(root_name, relation_oid, oid_path, name_path) as (
  select r.table_name, r.oid, r.oid_path, r.name_path from roots r
  union all
  select d.root_name, child.oid, d.oid_path || child.oid,
         d.name_path || child.relname
  from descendants d
  join pg_inherits i on i.inhparent = d.relation_oid
  join pg_class child on child.oid = i.inhrelid
  where not child.oid = any(d.oid_path)
)
select root_name,
       array_to_string(name_path, ' -> ') as relation_path,
       pg_get_userbyid(c.relowner) as leaf_owner,
       c.relkind as leaf_kind,
       case when cardinality(name_path) = 1 then 'PASS'
            else 'FAIL' end as candidate_child_relation_status
from descendants d
join pg_class c on c.oid = d.relation_oid
where cardinality(d.name_path) > 1
union all
select '(all targets)', 'No descendant relations found', null, null,
       case when exists (
         select 1
         from expected e
         left join pg_class c
           on c.relname = e.table_name
          and c.relnamespace = 'public'::regnamespace
         where c.oid is null
       ) then 'NOT VERIFIED' else 'PASS' end
where not exists (select 1 from descendants where cardinality(name_path) > 1)
order by root_name, relation_path;

-- 4. Effective table privileges. has_table_privilege includes privileges inherited
-- through roles; service_role is observational and intentionally not judged here.
with expected(table_name, delete_expected) as (
  values ('profiles', true), ('fitness_profiles', true), ('fitness_targets', true),
         ('custom_exercises', true), ('workout_templates', true),
         ('workout_template_exercises', true), ('workout_sessions', true),
         ('workout_session_exercises', true), ('workout_sets', true),
         ('cardio_activities', true), ('daily_step_records', true),
         ('daily_step_goals', true), ('food_items', true), ('meal_entries', true),
         ('nutrition_daily_goals', false), ('hydration_entries', true),
         ('hydration_daily_goals', false), ('weight_records', true),
         ('weight_goals', false), ('progress_photos', true)
), roles(role_name, role_oid) as (
  select expected.role_name, actual.oid
  from (values ('authenticated'), ('anon'), ('service_role')) expected(role_name)
  left join pg_roles actual on actual.rolname = expected.role_name
), privileges(privilege_name) as (
  values ('SELECT'), ('INSERT'), ('UPDATE'), ('DELETE'), ('TRUNCATE'),
         ('REFERENCES'), ('TRIGGER'), ('MAINTAIN')
), targets as (
  select e.table_name, e.delete_expected, c.oid as relation_oid
  from expected e
  left join pg_class c
    on c.relname = e.table_name
   and c.relnamespace = 'public'::regnamespace
)
select t.table_name,
       r.role_name,
       p.privilege_name,
       case when t.relation_oid is null then null::boolean
            when r.role_oid is null then null::boolean
            when p.privilege_name = 'MAINTAIN'
                 and current_setting('server_version_num')::integer < 170000
              then null::boolean
            else has_table_privilege(r.role_oid, t.relation_oid, p.privilege_name)
       end as effective_privilege,
       case when r.role_name = 'service_role' then null::boolean
            when r.role_name = 'anon' then false
            when p.privilege_name in ('SELECT', 'INSERT', 'UPDATE') then true
            when p.privilege_name = 'DELETE' then t.delete_expected
            else false end as candidate_expected_privilege,
       case when t.relation_oid is null then 'NOT VERIFIED'
            when r.role_oid is null then 'NOT VERIFIED'
            when p.privilege_name = 'MAINTAIN'
                 and current_setting('server_version_num')::integer < 170000
              then 'NOT VERIFIED'
            when r.role_name = 'service_role' then 'WARNING'
            when has_table_privilege(r.role_oid, t.relation_oid, p.privilege_name)
                 is not distinct from
                 (case when r.role_name = 'anon' then false
                       when p.privilege_name in ('SELECT', 'INSERT', 'UPDATE') then true
                       when p.privilege_name = 'DELETE' then t.delete_expected
                       else false end)
              then 'PASS'
            else 'FAIL' end as status
from targets t
cross join roles r
cross join privileges p
order by t.table_name, r.role_name, p.privilege_name;

-- 5. Direct ACL entries on target tables. These are shown alongside, not instead
-- of, the effective privilege results above. PUBLIC is represented as grantee OID 0.
with expected(table_name) as (
  values ('profiles'), ('fitness_profiles'), ('fitness_targets'),
         ('custom_exercises'), ('workout_templates'),
         ('workout_template_exercises'), ('workout_sessions'),
         ('workout_session_exercises'), ('workout_sets'), ('cardio_activities'),
         ('daily_step_records'), ('daily_step_goals'), ('food_items'),
         ('meal_entries'), ('nutrition_daily_goals'), ('hydration_entries'),
         ('hydration_daily_goals'), ('weight_records'), ('weight_goals'),
         ('progress_photos')
)
select e.table_name,
       case when a.grantee is null then '(no direct ACL entry)'
            when a.grantee = 0 then 'PUBLIC'
            else pg_get_userbyid(a.grantee) end as grantee,
       coalesce(a.privilege_type, '(none)') as privilege,
       a.is_grantable as grantable,
       case when c.oid is null then 'NOT VERIFIED'
            when a.grantee is null then 'PASS'
            when a.grantee = 0 then 'FAIL'
            when a.grantee = (select oid from pg_roles where rolname = 'anon')
              then 'FAIL'
            when a.grantee = (select oid from pg_roles where rolname = 'authenticated')
              then case
                when a.is_grantable then 'FAIL'
                when a.privilege_type in ('SELECT', 'INSERT', 'UPDATE') then 'PASS'
                when a.privilege_type = 'DELETE' and e.table_name not in (
                  'nutrition_daily_goals', 'hydration_daily_goals', 'weight_goals'
                ) then 'PASS'
                else 'FAIL'
              end
            else 'WARNING' end as review_status
from expected e
left join pg_class c
  on c.relname = e.table_name
 and c.relnamespace = 'public'::regnamespace
left join lateral aclexplode(c.relacl) a on true
order by e.table_name, grantee, privilege;

-- 6. Membership paths which can supply effective privileges to the checked roles.
with recursive roots(role_oid, role_name) as (
  select oid, rolname from pg_roles
  where rolname in ('anon', 'authenticated', 'service_role', current_user)
), paths(root_oid, root_name, reached_oid, oid_path, name_path, depth) as (
  select r.role_oid, r.role_name, m.roleid,
         array[r.role_oid, m.roleid]::oid[],
         array[r.role_name, parent_role.rolname]::text[],
         1
  from roots r
  join pg_auth_members m on m.member = r.role_oid
  join pg_roles parent_role on parent_role.oid = m.roleid
  union all
  select p.root_oid, p.root_name, m.roleid,
         p.oid_path || m.roleid,
         p.name_path || parent_role.rolname,
         p.depth + 1
  from paths p
  join pg_auth_members m on m.member = p.reached_oid
  join pg_roles parent_role on parent_role.oid = m.roleid
  where not m.roleid = any(p.oid_path)
)
select root_name,
       array_to_string(name_path, ' -> ') as membership_path,
       pg_has_role(root_oid, reached_oid, 'member') as membership_reachable,
       pg_has_role(root_oid, reached_oid, 'usage') as privileges_immediately_available,
       depth,
       'WARNING'::text as status
from paths
union all
select r.role_name, '(no memberships)', false, false, 0, 'PASS'
from roots r
where not exists (select 1 from paths p where p.root_oid = r.role_oid)
order by root_name, depth, membership_path;

-- 7. All custom table default ACLs across creators and schemas, plus explicit
-- no-custom-entry rows for known creators at global and public scopes.
with known_roles(role_name) as (
  values ('postgres'), ('supabase_admin')
), target_owners(role_oid, role_name) as (
  select distinct c.relowner, owner_role.rolname
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace and n.nspname = 'public'
  join pg_roles owner_role on owner_role.oid = c.relowner
  where c.relname in (
    'profiles', 'fitness_profiles', 'fitness_targets', 'custom_exercises',
    'workout_templates', 'workout_template_exercises', 'workout_sessions',
    'workout_session_exercises', 'workout_sets', 'cardio_activities',
    'daily_step_records', 'daily_step_goals', 'food_items', 'meal_entries',
    'nutrition_daily_goals', 'hydration_entries', 'hydration_daily_goals',
    'weight_records', 'weight_goals', 'progress_photos'
  )
), creators as (
  select r.oid as role_oid, r.rolname as role_name
  from known_roles k join pg_roles r on r.rolname = k.role_name
  union
  select role_oid, role_name from target_owners
), required_scopes(namespace_oid, scope_name) as (
  select 0::oid, 'GLOBAL'::text
  union all
  select oid, nspname from pg_namespace where nspname = 'public'
), acl_entries as (
  select owner_role.rolname as creator_role,
         case when d.defaclnamespace = 0 then 'GLOBAL'
              else coalesce(n.nspname, '(unknown schema)') end as scope,
         d.defaclnamespace as namespace_oid,
         d.defaclrole as creator_oid,
         a.grantee as grantee_oid,
         case when a.grantee = 0 then 'PUBLIC'
              else coalesce(pg_get_userbyid(a.grantee), '(unknown role)') end as grantee,
         a.privilege_type as privilege,
         a.is_grantable as grantable,
         case when a.grantee = 0 then false else
           (pg_has_role(
              (select oid from pg_roles where rolname = 'anon'),
              a.grantee,
              'member'
            )
            or pg_has_role(
              (select oid from pg_roles where rolname = 'authenticated'),
              a.grantee,
              'member'
            ))
         end as inherited_by_checked_role
  from pg_default_acl d
  join pg_roles owner_role on owner_role.oid = d.defaclrole
  left join pg_namespace n on n.oid = d.defaclnamespace
  cross join lateral aclexplode(d.defaclacl) a
  where d.defaclobjtype = 'r'
), raw_entries as (
  select creator_role, scope, grantee, privilege, grantable,
         case
           when grantee_oid = 0
             or grantee in ('anon', 'authenticated', 'service_role')
             or inherited_by_checked_role
             then 'WARNING'
           else 'PASS'
         end as status
  from acl_entries
), empty_expected_scopes as (
  select c.role_name as creator_role,
         s.scope_name as scope,
         '(no custom table default entry)'::text as grantee,
         '(implicit defaults apply)'::text as privilege,
         null::boolean as grantable,
         'WARNING'::text as status
  from creators c
  cross join required_scopes s
  where not exists (
    select 1 from pg_default_acl d
    where d.defaclrole = c.role_oid
      and d.defaclobjtype = 'r'
      and d.defaclnamespace = s.namespace_oid
  )
)
select creator_role, scope, grantee, privilege, grantable, status
from raw_entries
union all
select creator_role, scope, grantee, privilege, grantable, status
from empty_expected_scopes
union all
select '(creator inventory)', role_name, '(role creates target tables)',
       '(inspect every creator)', null::boolean,
       case when role_name in ('postgres', 'supabase_admin') then 'PASS' else 'WARNING' end
from target_owners
order by creator_role, scope, grantee, privilege;

-- 8. Service-only operation relation ACL, RLS state, and effective role access.
with roles(role_name, role_oid) as (
  select expected.role_name, actual.oid
  from (values ('service_role'), ('authenticated'), ('anon')) expected(role_name)
  left join pg_roles actual on actual.rolname = expected.role_name
), privileges(privilege_name) as (
  values ('SELECT'), ('INSERT'), ('UPDATE'), ('DELETE'), ('TRUNCATE'),
         ('REFERENCES'), ('TRIGGER'), ('MAINTAIN')
), target as (
  select c.oid, c.relrowsecurity, c.relforcerowsecurity, c.relacl
  from pg_class c
  where c.relnamespace = 'public'::regnamespace
    and c.relname = 'account_deletion_operations'
)
select 'account_deletion_operations'::text as relation_name,
       r.role_name,
       p.privilege_name,
       case when t.oid is null then null::boolean
            when r.role_oid is null then null::boolean
            when p.privilege_name = 'MAINTAIN'
                 and current_setting('server_version_num')::integer < 170000
              then null::boolean
            else has_table_privilege(r.role_oid, t.oid, p.privilege_name)
       end as effective_privilege,
       coalesce(t.relrowsecurity, false) as rls_enabled,
       coalesce(t.relforcerowsecurity, false) as rls_forced,
       case when t.oid is null then 'NOT VERIFIED'
            when r.role_oid is null then 'NOT VERIFIED'
            when p.privilege_name = 'MAINTAIN'
                 and current_setting('server_version_num')::integer < 170000
              then 'NOT VERIFIED'
            when not coalesce(t.relrowsecurity, false) then 'FAIL'
            when r.role_name = 'service_role'
                 and has_table_privilege(r.role_oid, t.oid, p.privilege_name)
              then 'PASS'
            when r.role_name = 'service_role' then 'FAIL'
            when r.role_name in ('anon', 'authenticated') and
                 has_table_privilege(r.role_oid, t.oid, p.privilege_name)
              then 'FAIL'
            when r.role_name in ('anon', 'authenticated') then 'PASS'
            else 'WARNING' end as status
from roles r
cross join privileges p
left join target t on true
order by r.role_name, p.privilege_name;

-- 9. Direct ACL entries on the service-only operation relation.
select 'account_deletion_operations'::text as relation_name,
       case when a.grantee is null then '(no direct ACL entry)'
            when a.grantee = 0 then 'PUBLIC'
            else pg_get_userbyid(a.grantee) end as grantee,
       coalesce(a.privilege_type, '(none)') as privilege,
       a.is_grantable as grantable,
       case when a.grantee = 0 then 'FAIL'
            when a.grantee in (
              (select oid from pg_roles where rolname = 'anon'),
              (select oid from pg_roles where rolname = 'authenticated')
            ) then 'FAIL'
            else 'WARNING' end as review_status
from pg_class c
left join lateral aclexplode(c.relacl) a on true
where c.relnamespace = 'public'::regnamespace
  and c.relname = 'account_deletion_operations'
union all
select 'account_deletion_operations', '(relation missing)', '(none)', null::boolean, 'NOT VERIFIED'
where not exists (
  select 1 from pg_class c
  where c.relnamespace = 'public'::regnamespace
    and c.relname = 'account_deletion_operations'
)
order by grantee, privilege;

