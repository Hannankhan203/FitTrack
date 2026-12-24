import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.121.0';

const allowedOrigins = (Deno.env.get('ALLOWED_ORIGINS') ?? '')
  .split(',')
  .map((origin) => origin.trim())
  .filter((origin) => origin.length > 0);

function corsHeadersFor(request: Request): Record<string, string> {
  const origin = request.headers.get('Origin');
  const headers: Record<string, string> = {
    'Access-Control-Allow-Headers': 'authorization, apikey, content-type',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Vary': 'Origin',
  };
  if (origin && allowedOrigins.includes(origin)) {
    headers['Access-Control-Allow-Origin'] = origin;
  }
  return headers;
}

const jsonFor = (
  request: Request,
  body: Record<string, unknown>,
  status = 200,
) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeadersFor(request), 'Content-Type': 'application/json' },
  });

function safeErrorCode(error: unknown): string {
  const code = typeof error === 'object' && error !== null && 'code' in error
    ? String((error as { code: unknown }).code).toLowerCase()
    : '';
  return /^[a-z_]{1,64}$/.test(code) ? code : 'cleanup_failed';
}

function recentAuthentication(token: string): boolean {
  try {
    const payload = token.split('.')[1];
    if (!payload) return false;
    const claims = JSON.parse(atob(payload.replace(/-/g, '+').replace(/_/g, '/')));
    const authTime = Number(claims.auth_time);
    const now = Math.floor(Date.now() / 1000);
    return Number.isFinite(authTime) && authTime <= now + 60 && now - authTime <= 900;
  } catch {
    return false;
  }
}

const tables = [
  ['meal_entries', 'owner_user_id'],
  ['progress_photos', 'owner_user_id'],
  ['weight_records', 'owner_user_id'],
  ['weight_goals', 'owner_user_id'],
  ['hydration_entries', 'user_id'],
  ['hydration_daily_goals', 'user_id'],
  ['daily_step_records', 'owner_user_id'],
  ['daily_step_goals', 'user_id'],
  ['nutrition_daily_goals', 'user_id'],
  ['cardio_activities', 'owner_user_id'],
  // Sessions must be deleted before templates because source_template_id uses
  // ON DELETE RESTRICT. Their sets/exercises and template entries cascade.
  ['workout_sessions', 'owner_user_id'],
  ['workout_templates', 'owner_user_id'],
  ['custom_exercises', 'user_id'],
  ['food_items', 'owner_user_id'],
  ['fitness_targets', 'user_id'],
  ['fitness_profiles', 'user_id'],
  ['profiles', 'user_id'],
] as const;

Deno.serve(async (request) => {
  const json = (body: Record<string, unknown>, status = 200) =>
    jsonFor(request, body, status);
  if (request.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeadersFor(request) });
  }
  if (request.method === 'GET') {
    // Operation UUIDs are random, contain no user data, and reveal status only.
    // This permits recovery of the final response if Auth deletion succeeded
    // but the client lost its connection before receiving the response.
    const operationId = new URL(request.url).searchParams.get('operation_id') ?? '';
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(operationId)) {
      return json({ error: 'invalid_request' }, 400);
    }
    const url = Deno.env.get('SUPABASE_URL');
    const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
    if (!url || !serviceKey) return json({ error: 'service_unavailable' }, 503);
    const admin = createClient(url, serviceKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: operation, error } = await admin.from('account_deletion_operations')
      .select('operation_id, owner_user_id, status').eq('operation_id', operationId).maybeSingle();
    if (error || !operation) return json({ error: 'operation_not_found' }, 404);
    if (operation.status === 'auth_deletion_in_progress' && operation.owner_user_id) {
      const { data, error: authError } = await admin.auth.admin.getUserById(operation.owner_user_id);
      const isMissing = authError && (authError as { status?: number }).status === 404;
      if (!data?.user && isMissing) {
        const { error: completeError } = await admin.from('account_deletion_operations').update({
          owner_user_id: null, status: 'completed', auth_deletion_completed: true,
          completed_at: new Date().toISOString(), last_error_code: null,
          updated_at: new Date().toISOString(),
        }).eq('operation_id', operationId);
        if (!completeError) return json({ state: 'completed', operation_id: operationId });
      }
    }
    return json({ state: operation.status, operation_id: operationId });
  }
  if (request.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  const authorization = request.headers.get('Authorization') ?? '';
  const token = authorization.replace(/^Bearer\s+/i, '').trim();
  if (!token) {
    return json({ error: 'unauthorized' }, 401);
  }

  let body: Record<string, unknown>;
  try {
    body = await request.json();
  } catch {
    return json({ error: 'invalid_request' }, 400);
  }
  if (body.intent !== 'DELETE_MY_ACCOUNT' ||
      typeof body.operation_id !== 'string' ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(body.operation_id) ||
      'user_id' in body || 'owner_user_id' in body || 'tables' in body || 'objects' in body) {
    return json({ error: 'invalid_request' }, 400);
  }

  const url = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !anonKey || !serviceKey) {
    return json({ error: 'service_unavailable' }, 503);
  }

  // Verify token signature and validity with Supabase Auth before inspecting claims.
  const verifier = createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: verified, error: verifyError } = await verifier.auth.getUser(token);
  if (verifyError || !verified.user) return json({ error: 'unauthorized' }, 401);
  if (!recentAuthentication(token)) {
    return json({ error: 'recent_authentication_required' }, 401);
  }
  const ownerId = verified.user.id;
  const admin = createClient(url, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  let operationId = body.operation_id as string;

  const fail = async (code: string) => {
    await admin.from('account_deletion_operations').update({
      status: 'retryable_failure', last_error_code: code,
      updated_at: new Date().toISOString(),
    }).eq('operation_id', operationId).eq('owner_user_id', ownerId);
    return json({ state: 'retryable_failure', operation_id: operationId, error: 'cleanup_incomplete' });
  };
  const setProgress = async (values: Record<string, unknown>) => {
    const { error } = await admin.from('account_deletion_operations')
      .update({ ...values, updated_at: new Date().toISOString() })
      .eq('operation_id', operationId).eq('owner_user_id', ownerId);
    return error === null;
  };

  try {
    // Recover an active partial request even when the app was restarted and
    // generated a new operation UUID. One active operation per verified user.
    const { data: activeOperation, error: activeReadError } = await admin
      .from('account_deletion_operations').select('operation_id')
      .eq('owner_user_id', ownerId).maybeSingle();
    if (activeReadError) return json({ error: 'service_unavailable' }, 503);
    if (activeOperation?.operation_id) operationId = activeOperation.operation_id;

    const { data: existing, error: readError } = await admin
      .from('account_deletion_operations').select('*').eq('operation_id', operationId).maybeSingle();
    if (readError) return json({ error: 'service_unavailable' }, 503);
    if (existing?.status === 'completed') {
      return json({ state: 'completed', operation_id: operationId });
    }
    if (existing && existing.owner_user_id !== ownerId) {
      return json({ error: 'operation_not_authorized' }, 403);
    }
    if (!existing) {
      const { error } = await admin.from('account_deletion_operations').insert({
        operation_id: operationId,
        owner_user_id: ownerId,
        status: 'request_accepted',
      });
      if (error) return json({ error: 'request_not_accepted' }, 503);
    }

    if (!await setProgress({ status: 'storage_cleanup_in_progress', last_error_code: null })) {
      return json({ error: 'request_status_unavailable' }, 503);
    }

    // Migration 013 constrains photo objects to one flat owner folder. Keep
    // deleting the first page so removing objects never skips later pages.
    for (let page = 0; page < 10000; page++) {
      const { data: objects, error } = await admin.storage
        .from('progress-photos').list(ownerId, { limit: 500, offset: 0 });
      if (error) return await fail('storage_list_failed');
      const paths = (objects ?? [])
        .filter((item) => item.id !== null)
        .map((item) => `${ownerId}/${item.name}`);
      if (paths.length === 0) break;
      const { error: removeError } = await admin.storage.from('progress-photos').remove(paths);
      if (removeError) return await fail('storage_remove_failed');
      if (page === 9999) return await fail('storage_cleanup_limit');
    }
    if (!await setProgress({ status: 'storage_cleanup_completed', storage_cleanup_completed: true })) {
      return await fail('progress_update_failed');
    }

    if (!await setProgress({ status: 'database_cleanup_in_progress' })) {
      return await fail('progress_update_failed');
    }
    for (const [table, ownerColumn] of tables) {
      const { error } = await admin.from(table).delete().eq(ownerColumn, ownerId);
      if (error) return await fail(`database_${table}_failed`);
    }
    if (!await setProgress({ status: 'database_cleanup_completed', database_cleanup_completed: true })) {
      return await fail('progress_update_failed');
    }

    if (!await setProgress({ status: 'auth_deletion_in_progress' })) {
      return await fail('progress_update_failed');
    }
    const { error: authDeleteError } = await admin.auth.admin.deleteUser(ownerId);
    if (authDeleteError) {
      // The delete request can succeed remotely while its response is lost.
      // Reconcile before exposing a retryable failure so the client cannot
      // mistake a deleted identity for a still-pending account.
      const { data: remainingUser, error: lookupError } = await admin.auth.admin.getUserById(ownerId);
      const identityIsGone = lookupError &&
        (lookupError as { status?: number }).status === 404;
      if (!identityIsGone || remainingUser?.user) {
        return await fail('auth_delete_failed');
      }
    }

    const { error: completionError } = await admin.from('account_deletion_operations').update({
      owner_user_id: null,
      status: 'completed',
      auth_deletion_completed: true,
      completed_at: new Date().toISOString(),
      last_error_code: null,
      updated_at: new Date().toISOString(),
    }).eq('operation_id', operationId);
    if (completionError) {
      // Keep auth_deletion_in_progress so an anonymous status check can
      // verify the Auth identity is gone and repair this terminal marker.
      return json({ state: 'auth_deletion_in_progress', operation_id: operationId }, 503);
    }
    return json({ state: 'completed', operation_id: operationId });
  } catch (error) {
    return await fail(safeErrorCode(error));
  }
});
