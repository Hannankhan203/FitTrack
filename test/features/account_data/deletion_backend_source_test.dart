import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final function = File('supabase/functions/delete-account/index.ts')
      .readAsStringSync();
  final migration = File(
    'supabase/migrations/202612100014_account_deletion_operations.sql',
  ).readAsStringSync();
  final supabaseCliConfig = File('supabase/config.toml').readAsStringSync();

  test(
    'caller identity is verified and client target/table input is rejected',
    () {
      expect(function, contains('verifier.auth.getUser(token)'));
      expect(function, contains("'user_id' in body"));
      expect(function, contains("'owner_user_id' in body"));
      expect(function, contains("'tables' in body"));
      expect(function, contains('const ownerId = verified.user.id'));
      expect(function, contains("body.intent !== 'DELETE_MY_ACCOUNT'"));
      expect(function, contains('now - authTime <= 900'));
    },
  );

  test('private Storage cleanup precedes fixed database inventory and Auth deletion', () {
    final storage = function.indexOf("from('progress-photos').list(ownerId");
    final database = function.indexOf(
      'for (const [table, ownerColumn] of tables)',
    );
    final authDelete = function.indexOf('admin.auth.admin.deleteUser(ownerId)');
    expect(storage, greaterThanOrEqualTo(0));
    expect(database, greaterThan(storage));
    expect(authDelete, greaterThan(database));
    expect(function, contains("['workout_sessions', 'owner_user_id']"));
    expect(function, contains("['workout_templates', 'owner_user_id']"));
    expect(
      function.indexOf("['workout_sessions', 'owner_user_id']"),
      lessThan(function.indexOf("['workout_templates', 'owner_user_id']")),
    );
    expect(function, contains("['food_items', 'owner_user_id']"));
    expect(function, contains("['progress_photos', 'owner_user_id']"));
  });

  test(
    'failures stop before later deletion stages and retry is idempotent',
    () {
      expect(function, contains("return await fail('storage_list_failed')"));
      expect(function, contains("return await fail('storage_remove_failed')"));
      expect(
        function,
        contains(r'if (error) return await fail(`database_${table}_failed`)'),
      );
      expect(function, contains("return await fail('auth_delete_failed')"));
      expect(function, contains('admin.auth.admin.getUserById(ownerId)'));
      expect(function, contains('const identityIsGone = lookupError'));
      expect(function, contains("from('progress-photos').remove(paths)"));
      expect(function, contains('for (let page = 0; page < 10000; page++)'));
      expect(function, contains(".eq(ownerColumn, ownerId)"));
      expect(function, contains('activeOperation?.operation_id'));
      expect(function, contains('storage_cleanup_completed'));
      expect(function, contains('database_cleanup_completed'));
      expect(function, contains('auth_deletion_in_progress'));
    },
  );

  test('progress state table has no client grant or Auth foreign key', () {
    expect(migration, contains('operation_id uuid primary key'));
    expect(migration, contains('owner_user_id uuid unique'));
    expect(migration, contains("'retryable_failure', 'completed'"));
    expect(
      migration,
      contains(
        'revoke all on table public.account_deletion_operations from public, anon,\n  authenticated',
      ),
    );
    expect(
      migration,
      contains(
        'grant all on table public.account_deletion_operations to service_role',
      ),
    );
    expect(migration, isNot(contains('references auth.users')));
  });

  test('active deletion freezes all account tables and progress photo Storage', () {
    expect(migration, contains('security definer'));
    expect(migration, contains('set search_path = pg_catalog, public'));
    expect(
      migration,
      contains('where operation.owner_user_id = (select auth.uid())'),
    );
    expect(
      migration,
      contains(
        'revoke all on function public.fittrack_account_deletion_in_progress()',
      ),
    );
    expect(
      migration,
      contains(
        'grant execute on function public.fittrack_account_deletion_in_progress()\n  to authenticated',
      ),
    );
    expect(migration, contains('as restrictive'));
    final freezes = RegExp(r'create policy \w+_deletion_freeze on public\.\w+')
        .allMatches(migration)
        .length;
    expect(freezes, 20);
    expect(
      migration,
      contains('create policy progress_photos_storage_deletion_freeze'),
    );
    expect(
      migration,
      contains('on storage.objects as restrictive for all to authenticated'),
    );
    expect(
      migration,
      contains(
        "bucket_id <> 'progress-photos'\n  or not public.fittrack_account_deletion_in_progress()",
      ),
    );
  });

  test('service role key is referenced only in trusted backend source', () {
    final clientFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>();
    for (final file in clientFiles.where(
      (file) => file.path.endsWith('.dart'),
    )) {
      expect(
        file.readAsStringSync(),
        isNot(contains('SUPABASE_SERVICE_ROLE_KEY')),
        reason: file.path,
      );
    }
    expect(function, contains("Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')"));
  });

  test(
    'function gateway JWT setting matches its verified request contract',
    () {
      expect(supabaseCliConfig, contains('[functions.delete-account]'));
      expect(supabaseCliConfig, contains('verify_jwt = false'));
      expect(function, contains('verifier.auth.getUser(token)'));
      expect(function, contains('recentAuthentication(token)'));
      expect(function, contains("if (request.method === 'GET')"));
      expect(function, contains("if (request.method !== 'POST')"));
      expect(
        function,
        contains("'Access-Control-Allow-Methods': 'GET, POST, OPTIONS'"),
      );
    },
  );

  test('Flutter configuration loads only supported public client settings via compile-time defines', () {
    final loader = File('lib/core/config/supabase_environment_loader.dart')
        .readAsStringSync();
    expect(loader, contains('String.fromEnvironment'));
    expect(loader, contains('bool.hasEnvironment'));
    expect(loader, isNot(contains('config/supabase.local.json')));
    expect(loader, isNot(contains('rootBundle')));
    expect(loader, contains("'SUPABASE_URL'"));
    expect(loader, contains("'SUPABASE_PUBLISHABLE_KEY'"));
    expect(loader, contains("'SITE_URL'"));
    expect(loader, contains("'WEB_AUTH_CALLBACK_URL'"));
    expect(loader, contains("'LOCAL_WEB_CALLBACK_URL'"));
    expect(loader, contains("'MOBILE_APP_CALLBACK_URL'"));
    expect(loader, contains("'AUTH_CALLBACK_MODE'"));
    expect(loader, contains('legacyRedirectKey'));
    expect(loader, contains('invalidConfigurationSchema'));
    expect(loader, isNot(contains('SUPABASE_SERVICE_ROLE_KEY')));
  });
}
