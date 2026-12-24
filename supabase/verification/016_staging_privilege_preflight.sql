
-- FitTrack Staging-only privilege preflight for candidate migration 016.
--
-- READ-ONLY catalog queries.
-- Run ONLY after confirming the Staging dashboard project reference is:
-- vqoefwrwvifocvmeahku
--
-- DO NOT run against the Production project.
-- DO NOT execute migrations as part of this preflight.

-- ============================================================
-- 1. SERVER VERSION, SESSION IDENTITY, AND REQUIRED ROLES
-- ============================================================

WITH session_info AS (
  SELECT
    current_setting('server_version_num')::integer AS version_num,
    current_user::text AS session_role,
    COALESCE(
      (SELECT rolsuper FROM pg_roles WHERE rolname = current_user),
      false
    ) AS is_superuser
),
expected_roles(role_name, required_for_migration) AS (
  VALUES
    ('anon', true),
    ('authenticated', true),
    ('postgres', false),
    ('supabase_admin', false),
    ('service_role', false)
)
SELECT
  'server'::text AS check_name,
  version()::text AS subject,
  CONCAT(
    'current_user=', s.session_role,
    '; server_version_num=', s.version_num,
    '; superuser=', s.is_superuser
  ) AS evidence,
  CASE
    WHEN s.version_num >= 170000 THEN 'PASS'
    ELSE 'FAIL'
  END AS status
FROM session_info s

UNION ALL

SELECT
  'role_inventory',
  r.role_name,
  CASE
    WHEN p.oid IS NULL THEN 'role does not exist'
    ELSE CONCAT(
      'oid=', p.oid,
      '; superuser=', p.rolsuper,
      '; inherit=', p.rolinherit,
      '; can_login=', p.rolcanlogin
    )
  END,
  CASE
    WHEN p.oid IS NOT NULL THEN 'PASS'
    WHEN r.required_for_migration THEN 'FAIL'
    ELSE 'WARNING'
  END
FROM expected_roles r
LEFT JOIN pg_roles p ON p.rolname = r.role_name

UNION ALL

SELECT
  'migration_scope',
  'future table defaults',
  'migration 016 changes no default ACLs; grants for future tables belong in their own migrations',
  'PASS'
FROM session_info

ORDER BY check_name, subject;


-- ============================================================
-- 2. EXPECTED RELATION INVENTORY, OWNER, KIND, AND RLS STATUS
-- ============================================================

WITH expected(table_name) AS (
  VALUES
    ('profiles'),
    ('fitness_profiles'),
    ('fitness_targets'),
    ('custom_exercises'),
    ('workout_templates'),
    ('workout_template_exercises'),
    ('workout_sessions'),
    ('workout_session_exercises'),
    ('workout_sets'),
    ('cardio_activities'),
    ('daily_step_records'),
    ('daily_step_goals'),
    ('food_items'),
    ('meal_entries'),
    ('nutrition_daily_goals'),
    ('hydration_entries'),
    ('hydration_daily_goals'),
    ('weight_records'),
    ('weight_goals'),
    ('progress_photos')
),
session_info AS (
  SELECT
    current_user::text AS session_role,
    COALESCE(
      (SELECT rolsuper FROM pg_roles WHERE rolname = current_user),
      false
    ) AS is_superuser
)
SELECT
  e.table_name,
  c.oid AS relation_oid,
  CASE c.relkind
    WHEN 'r' THEN 'ordinary table'
    WHEN 'p' THEN 'partitioned table'
    ELSE COALESCE(c.relkind::text, 'missing')
  END AS relation_kind,
  pg_get_userbyid(c.relowner) AS owner_role,
  COALESCE(c.relrowsecurity, false) AS rls_enabled,
  COALESCE(c.relforcerowsecurity, false) AS rls_forced,
  CASE
    WHEN c.oid IS NULL THEN 'FAIL'
    WHEN c.relkind NOT IN ('r', 'p') THEN 'FAIL'
    WHEN EXISTS (
      SELECT 1
      FROM pg_inherits i
      WHERE i.inhparent = c.oid
    ) THEN 'FAIL'
    ELSE 'PASS'
  END AS candidate_inventory_status,
  CASE
    WHEN c.oid IS NULL THEN 'NOT VERIFIED'
    WHEN s.is_superuser
      OR pg_get_userbyid(c.relowner) = s.session_role
      THEN 'PASS'
    ELSE 'FAIL'
  END AS current_role_ownership_status
FROM expected e
LEFT JOIN pg_class c
  ON c.relname = e.table_name
 AND c.relnamespace = 'public'::regnamespace
LEFT JOIN session_info s ON true
ORDER BY e.table_name;


-- ============================================================
-- 3. INHERITANCE AND PARTITION DESCENDANT PATHS
-- ============================================================

-- FIX: Explicit COLLATE "C" on name_path in BOTH recursive
-- branches ensures consistent collation in PostgreSQL.

WITH RECURSIVE expected(table_name) AS (
  VALUES
    ('profiles'),
    ('fitness_profiles'),
    ('fitness_targets'),
    ('custom_exercises'),
    ('workout_templates'),
    ('workout_template_exercises'),
    ('workout_sessions'),
    ('workout_session_exercises'),
    ('workout_sets'),
    ('cardio_activities'),
    ('daily_step_records'),
    ('daily_step_goals'),
    ('food_items'),
    ('meal_entries'),
    ('nutrition_daily_goals'),
    ('hydration_entries'),
    ('hydration_daily_goals'),
    ('weight_records'),
    ('weight_goals'),
    ('progress_photos')
),
roots AS (
  SELECT
    c.oid,
    e.table_name,
    ARRAY[c.oid]::oid[] AS oid_path,
    (ARRAY[e.table_name]::text[]) COLLATE "C" AS name_path
  FROM expected e
  JOIN pg_class c
    ON c.relname = e.table_name
  JOIN pg_namespace n
    ON n.oid = c.relnamespace
   AND n.nspname = 'public'
),
descendants(root_name, relation_oid, oid_path, name_path) AS (
  SELECT
    r.table_name,
    r.oid,
    r.oid_path,
    r.name_path
  FROM roots r

  UNION ALL

  SELECT
    d.root_name,
    child.oid,
    d.oid_path || child.oid,
    (d.name_path || child.relname) COLLATE "C"
  FROM descendants d
  JOIN pg_inherits i
    ON i.inhparent = d.relation_oid
  JOIN pg_class child
    ON child.oid = i.inhrelid
  WHERE NOT child.oid = ANY(d.oid_path)
)
SELECT
  d.root_name,
  array_to_string(d.name_path, ' -> ') AS relation_path,
  pg_get_userbyid(c.relowner) AS leaf_owner,
  c.relkind AS leaf_kind,
  CASE
    WHEN cardinality(d.name_path) = 1 THEN 'PASS'
    ELSE 'FAIL'
  END AS candidate_child_relation_status
FROM descendants d
JOIN pg_class c
  ON c.oid = d.relation_oid
WHERE cardinality(d.name_path) > 1

UNION ALL

SELECT
  '(all targets)',
  'No descendant relations found',
  NULL,
  NULL,
  CASE
    WHEN EXISTS (
      SELECT 1
      FROM expected e
      LEFT JOIN pg_class c
        ON c.relname = e.table_name
       AND c.relnamespace = 'public'::regnamespace
      WHERE c.oid IS NULL
    ) THEN 'NOT VERIFIED'
    ELSE 'PASS'
  END
WHERE NOT EXISTS (
  SELECT 1
  FROM descendants
  WHERE cardinality(name_path) > 1
)

ORDER BY root_name, relation_path;


-- ============================================================
-- 4. EFFECTIVE TABLE PRIVILEGES
-- ============================================================

-- has_table_privilege includes privileges inherited through roles.
-- service_role is observational and intentionally not judged here.

WITH expected(table_name, delete_expected) AS (
  VALUES
    ('profiles', true),
    ('fitness_profiles', true),
    ('fitness_targets', true),
    ('custom_exercises', true),
    ('workout_templates', true),
    ('workout_template_exercises', true),
    ('workout_sessions', true),
    ('workout_session_exercises', true),
    ('workout_sets', true),
    ('cardio_activities', true),
    ('daily_step_records', true),
    ('daily_step_goals', true),
    ('food_items', true),
    ('meal_entries', true),
    ('nutrition_daily_goals', false),
    ('hydration_entries', true),
    ('hydration_daily_goals', false),
    ('weight_records', true),
    ('weight_goals', false),
    ('progress_photos', true)
),
roles(role_name, role_oid) AS (
  SELECT
    expected.role_name,
    actual.oid
  FROM (
    VALUES
      ('authenticated'),
      ('anon'),
      ('service_role')
  ) expected(role_name)
  LEFT JOIN pg_roles actual
    ON actual.rolname = expected.role_name
),
privileges(privilege_name) AS (
  VALUES
    ('SELECT'),
    ('INSERT'),
    ('UPDATE'),
    ('DELETE'),
    ('TRUNCATE'),
    ('REFERENCES'),
    ('TRIGGER'),
    ('MAINTAIN')
),
targets AS (
  SELECT
    e.table_name,
    e.delete_expected,
    c.oid AS relation_oid
  FROM expected e
  LEFT JOIN pg_class c
    ON c.relname = e.table_name
   AND c.relnamespace = 'public'::regnamespace
)
SELECT
  t.table_name,
  r.role_name,
  p.privilege_name,
  CASE
    WHEN t.relation_oid IS NULL THEN NULL::boolean
    WHEN r.role_oid IS NULL THEN NULL::boolean
    WHEN p.privilege_name = 'MAINTAIN'
      AND current_setting('server_version_num')::integer < 170000
      THEN NULL::boolean
    ELSE has_table_privilege(
      r.role_oid,
      t.relation_oid,
      p.privilege_name
    )
  END AS effective_privilege,
  CASE
    WHEN r.role_name = 'service_role' THEN NULL::boolean
    WHEN r.role_name = 'anon' THEN false
    WHEN p.privilege_name IN ('SELECT', 'INSERT', 'UPDATE') THEN true
    WHEN p.privilege_name = 'DELETE' THEN t.delete_expected
    ELSE false
  END AS candidate_expected_privilege,
  CASE
    WHEN t.relation_oid IS NULL THEN 'NOT VERIFIED'
    WHEN r.role_oid IS NULL THEN 'NOT VERIFIED'
    WHEN p.privilege_name = 'MAINTAIN'
      AND current_setting('server_version_num')::integer < 170000
      THEN 'NOT VERIFIED'
    WHEN r.role_name = 'service_role' THEN 'WARNING'
    WHEN has_table_privilege(
      r.role_oid,
      t.relation_oid,
      p.privilege_name
    ) IS NOT DISTINCT FROM (
      CASE
        WHEN r.role_name = 'anon' THEN false
        WHEN p.privilege_name IN ('SELECT', 'INSERT', 'UPDATE') THEN true
        WHEN p.privilege_name = 'DELETE' THEN t.delete_expected
        ELSE false
      END
    ) THEN 'PASS'
    ELSE 'FAIL'
  END AS status
FROM targets t
CROSS JOIN roles r
CROSS JOIN privileges p
ORDER BY t.table_name, r.role_name, p.privilege_name;


-- ============================================================
-- 5. DIRECT ACL ENTRIES ON TARGET TABLES
-- ============================================================

-- PUBLIC is represented by grantee OID 0.

WITH expected(table_name) AS (
  VALUES
    ('profiles'),
    ('fitness_profiles'),
    ('fitness_targets'),
    ('custom_exercises'),
    ('workout_templates'),
    ('workout_template_exercises'),
    ('workout_sessions'),
    ('workout_session_exercises'),
    ('workout_sets'),
    ('cardio_activities'),
    ('daily_step_records'),
    ('daily_step_goals'),
    ('food_items'),
    ('meal_entries'),
    ('nutrition_daily_goals'),
    ('hydration_entries'),
    ('hydration_daily_goals'),
    ('weight_records'),
    ('weight_goals'),
    ('progress_photos')
)
SELECT
  e.table_name,
  CASE
    WHEN a.grantee IS NULL THEN '(no direct ACL entry)'
    WHEN a.grantee = 0 THEN 'PUBLIC'
    ELSE pg_get_userbyid(a.grantee)
  END AS grantee,
  COALESCE(a.privilege_type, '(none)') AS privilege,
  a.is_grantable AS grantable,
  CASE
    WHEN c.oid IS NULL THEN 'NOT VERIFIED'
    WHEN a.grantee IS NULL THEN 'PASS'
    WHEN a.grantee = 0 THEN 'FAIL'
    WHEN a.grantee = (
      SELECT oid FROM pg_roles WHERE rolname = 'anon'
    ) THEN 'FAIL'
    WHEN a.grantee = (
      SELECT oid FROM pg_roles WHERE rolname = 'authenticated'
    ) THEN
      CASE
        WHEN a.is_grantable THEN 'FAIL'
        WHEN a.privilege_type IN ('SELECT', 'INSERT', 'UPDATE') THEN 'PASS'
        WHEN a.privilege_type = 'DELETE'
          AND e.table_name NOT IN (
            'nutrition_daily_goals',
            'hydration_daily_goals',
            'weight_goals'
          ) THEN 'PASS'
        ELSE 'FAIL'
      END
    ELSE 'WARNING'
  END AS review_status
FROM expected e
LEFT JOIN pg_class c
  ON c.relname = e.table_name
 AND c.relnamespace = 'public'::regnamespace
LEFT JOIN LATERAL aclexplode(c.relacl) a ON true
ORDER BY e.table_name, grantee, privilege;


-- ============================================================
-- 6. ROLE MEMBERSHIP PATHS
-- ============================================================

WITH RECURSIVE roots(role_oid, role_name) AS (
  SELECT
    oid,
    rolname
  FROM pg_roles
  WHERE rolname IN (
    'anon',
    'authenticated',
    'service_role',
    current_user
  )
),
paths(root_oid, root_name, reached_oid, oid_path, name_path, depth) AS (
  SELECT
    r.role_oid,
    r.role_name,
    m.roleid,
    ARRAY[r.role_oid, m.roleid]::oid[],
    ARRAY[r.role_name, parent_role.rolname]::text[],
    1
  FROM roots r
  JOIN pg_auth_members m
    ON m.member = r.role_oid
  JOIN pg_roles parent_role
    ON parent_role.oid = m.roleid

  UNION ALL

  SELECT
    p.root_oid,
    p.root_name,
    m.roleid,
    p.oid_path || m.roleid,
    p.name_path || parent_role.rolname,
    p.depth + 1
  FROM paths p
  JOIN pg_auth_members m
    ON m.member = p.reached_oid
  JOIN pg_roles parent_role
    ON parent_role.oid = m.roleid
  WHERE NOT m.roleid = ANY(p.oid_path)
)
SELECT
  root_name,
  array_to_string(name_path, ' -> ') AS membership_path,
  pg_has_role(root_oid, reached_oid, 'member') AS membership_reachable,
  pg_has_role(root_oid, reached_oid, 'usage') AS privileges_immediately_available,
  depth,
  'WARNING'::text AS status
FROM paths

UNION ALL

SELECT
  r.role_name,
  '(no memberships)',
  false,
  false,
  0,
  'PASS'
FROM roots r
WHERE NOT EXISTS (
  SELECT 1
  FROM paths p
  WHERE p.root_oid = r.role_oid
)

ORDER BY root_name, depth, membership_path;


-- ============================================================
-- 7. CUSTOM TABLE DEFAULT ACLS
-- ============================================================

-- Inspect every creator and both global/public schema scopes.

WITH known_roles(role_name) AS (
  VALUES
    ('postgres'),
    ('supabase_admin')
),
target_owners(role_oid, role_name) AS (
  SELECT DISTINCT
    c.relowner,
    owner_role.rolname
  FROM pg_class c
  JOIN pg_namespace n
    ON n.oid = c.relnamespace
   AND n.nspname = 'public'
  JOIN pg_roles owner_role
    ON owner_role.oid = c.relowner
  WHERE c.relname IN (
    'profiles',
    'fitness_profiles',
    'fitness_targets',
    'custom_exercises',
    'workout_templates',
    'workout_template_exercises',
    'workout_sessions',
    'workout_session_exercises',
    'workout_sets',
    'cardio_activities',
    'daily_step_records',
    'daily_step_goals',
    'food_items',
    'meal_entries',
    'nutrition_daily_goals',
    'hydration_entries',
    'hydration_daily_goals',
    'weight_records',
    'weight_goals',
    'progress_photos'
  )
),
creators AS (
  SELECT
    r.oid AS role_oid,
    r.rolname AS role_name
  FROM known_roles k
  JOIN pg_roles r
    ON r.rolname = k.role_name

  UNION

  SELECT
    role_oid,
    role_name
  FROM target_owners
),
required_scopes(namespace_oid, scope_name) AS (
  SELECT
    0::oid,
    'GLOBAL'::text

  UNION ALL

  SELECT
    oid,
    nspname
  FROM pg_namespace
  WHERE nspname = 'public'
),
acl_entries AS (
  SELECT
    owner_role.rolname AS creator_role,
    CASE
      WHEN d.defaclnamespace = 0 THEN 'GLOBAL'
      ELSE COALESCE(n.nspname, '(unknown schema)')
    END AS scope,
    d.defaclnamespace AS namespace_oid,
    d.defaclrole AS creator_oid,
    a.grantee AS grantee_oid,
    CASE
      WHEN a.grantee = 0 THEN 'PUBLIC'
      ELSE COALESCE(pg_get_userbyid(a.grantee), '(unknown role)')
    END AS grantee,
    a.privilege_type AS privilege,
    a.is_grantable AS grantable,
    CASE
      WHEN a.grantee = 0 THEN false
      ELSE (
        pg_has_role(
          (SELECT oid FROM pg_roles WHERE rolname = 'anon'),
          a.grantee,
          'member'
        )
        OR
        pg_has_role(
          (SELECT oid FROM pg_roles WHERE rolname = 'authenticated'),
          a.grantee,
          'member'
        )
      )
    END AS inherited_by_checked_role
  FROM pg_default_acl d
  JOIN pg_roles owner_role
    ON owner_role.oid = d.defaclrole
  LEFT JOIN pg_namespace n
    ON n.oid = d.defaclnamespace
  CROSS JOIN LATERAL aclexplode(d.defaclacl) a
  WHERE d.defaclobjtype = 'r'
),
raw_entries AS (
  SELECT
    creator_role,
    scope,
    grantee,
    privilege,
    grantable,
    CASE
      WHEN grantee_oid = 0
        OR grantee IN ('anon', 'authenticated', 'service_role')
        OR inherited_by_checked_role
        THEN 'WARNING'
      ELSE 'PASS'
    END AS status
  FROM acl_entries
),
empty_expected_scopes AS (
  SELECT
    c.role_name AS creator_role,
    s.scope_name AS scope,
    '(no custom table default entry)'::text AS grantee,
    '(implicit defaults apply)'::text AS privilege,
    NULL::boolean AS grantable,
    'WARNING'::text AS status
  FROM creators c
  CROSS JOIN required_scopes s
  WHERE NOT EXISTS (
    SELECT 1
    FROM pg_default_acl d
    WHERE d.defaclrole = c.role_oid
      AND d.defaclobjtype = 'r'
      AND d.defaclnamespace = s.namespace_oid
  )
)
SELECT
  creator_role,
  scope,
  grantee,
  privilege,
  grantable,
  status
FROM raw_entries

UNION ALL

SELECT
  creator_role,
  scope,
  grantee,
  privilege,
  grantable,
  status
FROM empty_expected_scopes

UNION ALL

SELECT
  '(creator inventory)',
  role_name,
  '(role creates target tables)',
  '(inspect every creator)',
  NULL::boolean,
  CASE
    WHEN role_name IN ('postgres', 'supabase_admin') THEN 'PASS'
    ELSE 'WARNING'
  END
FROM target_owners

ORDER BY creator_role, scope, grantee, privilege;


-- ============================================================
-- 8. SERVICE-ONLY ACCOUNT-DELETION OPERATION RELATION
-- ============================================================

WITH roles(role_name, role_oid) AS (
  SELECT
    expected.role_name,
    actual.oid
  FROM (
    VALUES
      ('service_role'),
      ('authenticated'),
      ('anon')
  ) expected(role_name)
  LEFT JOIN pg_roles actual
    ON actual.rolname = expected.role_name
),
privileges(privilege_name) AS (
  VALUES
    ('SELECT'),
    ('INSERT'),
    ('UPDATE'),
    ('DELETE'),
    ('TRUNCATE'),
    ('REFERENCES'),
    ('TRIGGER'),
    ('MAINTAIN')
),
target AS (
  SELECT
    c.oid,
    c.relrowsecurity,
    c.relforcerowsecurity,
    c.relacl
  FROM pg_class c
  WHERE c.relnamespace = 'public'::regnamespace
    AND c.relname = 'account_deletion_operations'
)
SELECT
  'account_deletion_operations'::text AS relation_name,
  r.role_name,
  p.privilege_name,
  CASE
    WHEN t.oid IS NULL THEN NULL::boolean
    WHEN r.role_oid IS NULL THEN NULL::boolean
    WHEN p.privilege_name = 'MAINTAIN'
      AND current_setting('server_version_num')::integer < 170000
      THEN NULL::boolean
    ELSE has_table_privilege(
      r.role_oid,
      t.oid,
      p.privilege_name
    )
  END AS effective_privilege,
  COALESCE(t.relrowsecurity, false) AS rls_enabled,
  COALESCE(t.relforcerowsecurity, false) AS rls_forced,
  CASE
    WHEN t.oid IS NULL THEN 'NOT VERIFIED'
    WHEN r.role_oid IS NULL THEN 'NOT VERIFIED'
    WHEN p.privilege_name = 'MAINTAIN'
      AND current_setting('server_version_num')::integer < 170000
      THEN 'NOT VERIFIED'
    WHEN NOT COALESCE(t.relrowsecurity, false) THEN 'FAIL'
    WHEN r.role_name = 'service_role'
      AND has_table_privilege(
        r.role_oid,
        t.oid,
        p.privilege_name
      ) THEN 'PASS'
    WHEN r.role_name = 'service_role' THEN 'FAIL'
    WHEN r.role_name IN ('anon', 'authenticated')
      AND has_table_privilege(
        r.role_oid,
        t.oid,
        p.privilege_name
      ) THEN 'FAIL'
    WHEN r.role_name IN ('anon', 'authenticated') THEN 'PASS'
    ELSE 'WARNING'
  END AS status
FROM roles r
CROSS JOIN privileges p
LEFT JOIN target t ON true
ORDER BY r.role_name, p.privilege_name;


-- ============================================================
-- 9. DIRECT ACL ENTRIES ON SERVICE-ONLY OPERATION RELATION
-- ============================================================

SELECT
  'account_deletion_operations'::text AS relation_name,
  CASE
    WHEN a.grantee IS NULL THEN '(no direct ACL entry)'
    WHEN a.grantee = 0 THEN 'PUBLIC'
    ELSE pg_get_userbyid(a.grantee)
  END AS grantee,
  COALESCE(a.privilege_type, '(none)') AS privilege,
  a.is_grantable AS grantable,
  CASE
    WHEN a.grantee = 0 THEN 'FAIL'
    WHEN a.grantee IN (
      (SELECT oid FROM pg_roles WHERE rolname = 'anon'),
      (SELECT oid FROM pg_roles WHERE rolname = 'authenticated')
    ) THEN 'FAIL'
    ELSE 'WARNING'
  END AS review_status
FROM pg_class c
LEFT JOIN LATERAL aclexplode(c.relacl) a ON true
WHERE c.relnamespace = 'public'::regnamespace
  AND c.relname = 'account_deletion_operations'

UNION ALL

SELECT
  'account_deletion_operations',
  '(relation missing)',
  '(none)',
  NULL::boolean,
  'NOT VERIFIED'
WHERE NOT EXISTS (
  SELECT 1
  FROM pg_class c
  WHERE c.relnamespace = 'public'::regnamespace
    AND c.relname = 'account_deletion_operations'
)

ORDER BY grantee, privilege;
