import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final migration = File(
    'supabase/migrations/202612250028_tracking_schedules.sql',
  ).readAsStringSync().replaceAll('\r\n', '\n');
  final trainingOnlyInsertMigration = File(
    'supabase/migrations/202612300031_restrict_tracking_schedule_inserts_to_training.sql',
  ).readAsStringSync().replaceAll('\r\n', '\n');
  final gateway = File(
    'lib/features/settings/data/tracking_schedule_gateway.dart',
  ).readAsStringSync();
  final repository = File(
    'lib/features/settings/data/supabase_tracking_schedule_repository.dart',
  ).readAsStringSync();

  group('tracking_schedule_preferences migration immutability contract', () {
    test('unconditionally rejects all UPDATEs via BEFORE UPDATE trigger', () {
      final guardStart = migration.indexOf(
        'create or replace function public.fittrack_guard_tracking_schedule_identity()',
      );
      expect(guardStart, greaterThanOrEqualTo(0));
      final guardEnd = migration.indexOf(r'$$;', guardStart);
      expect(guardEnd, greaterThan(guardStart));
      final guardBody = migration.substring(guardStart, guardEnd);

      expect(
        guardBody,
        contains(
          "raise exception\n    'Tracking schedule records are immutable and cannot be updated after insertion'",
        ),
      );
      // No conditional allowlist that would permit rewriting schedule columns.
      expect(guardBody, isNot(contains('if new.')));
      expect(guardBody, isNot(contains('return new;')));

      expect(
        migration,
        contains(
          'create trigger tracking_schedule_preferences_guard_identity\nbefore update on public.tracking_schedule_preferences',
        ),
      );
      expect(
        migration,
        isNot(
          contains(
            'create trigger tracking_schedule_preferences_set_updated_at',
          ),
        ),
      );
    });

    test('revokes UPDATE and DELETE and grants only SELECT and INSERT', () {
      expect(
        migration,
        contains(
          'revoke all privileges on table public.tracking_schedule_preferences\n  from public, anon;',
        ),
      );
      expect(
        migration,
        contains(
          'revoke update, delete, truncate, trigger, references, maintain\n  on table public.tracking_schedule_preferences\n  from authenticated;',
        ),
      );
      expect(
        migration,
        contains(
          'grant select, insert\n  on table public.tracking_schedule_preferences\n  to authenticated;',
        ),
      );
      expect(migration, isNot(contains('grant select, insert, update')));
      expect(migration, isNot(contains('for update to authenticated')));
      expect(
        migration,
        contains(
          'drop policy if exists tracking_schedule_preferences_owner_update\n  on public.tracking_schedule_preferences;',
        ),
      );
    });

    test('enforces uniqueness, validation constraints, and owner-only RLS', () {
      expect(migration, contains('unique (user_id, category, effective_from)'));
      expect(
        migration,
        contains('create policy tracking_schedule_preferences_owner_select'),
      );
      expect(
        migration,
        contains('create policy tracking_schedule_preferences_owner_insert'),
      );
      expect(
        migration,
        contains('create policy tracking_schedule_preferences_deletion_freeze'),
      );
      expect(
        migration,
        contains('public.fittrack_valid_iso_weekdays(weekdays)'),
      );
      expect(
        migration,
        contains(
          'check (days_per_week is null or days_per_week between 1 and 7)',
        ),
      );
    });

    test(
      'gateway and repository perform append-only inserts without upsert',
      () {
        expect(gateway, contains('.insert({...values, \'user_id\': ownerId})'));
        expect(gateway, isNot(contains('.upsert(')));
        expect(gateway, isNot(contains('onConflict:')));
        expect(repository, contains('_gateway.insertPreference('));
        expect(repository, isNot(contains('upsertPreference')));
      },
    );
  });

  group('tracking_schedule_preferences Training-only insert migration', () {
    test('restricts new authenticated inserts to training while keeping owner check', () {
      expect(
        trainingOnlyInsertMigration,
        contains(
          'drop policy if exists tracking_schedule_preferences_owner_insert\n  on public.tracking_schedule_preferences;',
        ),
      );
      expect(
        trainingOnlyInsertMigration,
        contains(
          'create policy tracking_schedule_preferences_owner_insert\non public.tracking_schedule_preferences\nfor insert to authenticated\nwith check (\n  (select auth.uid()) = user_id\n  and category = \'training\'\n);',
        ),
      );
    });

    test('preserves historical SELECT access, table shape, and existing rows', () {
      expect(
        trainingOnlyInsertMigration,
        isNot(contains('drop policy if exists tracking_schedule_preferences_owner_select')),
      );
      expect(
        trainingOnlyInsertMigration,
        isNot(contains('for select')),
      );
      expect(
        trainingOnlyInsertMigration,
        isNot(contains('alter table')),
      );
      expect(
        trainingOnlyInsertMigration,
        isNot(contains('drop table')),
      );
      expect(
        trainingOnlyInsertMigration,
        isNot(contains('create table')),
      );
      expect(
        trainingOnlyInsertMigration,
        isNot(contains('delete from')),
      );
      expect(
        trainingOnlyInsertMigration,
        isNot(contains('update public.tracking_schedule_preferences')),
      );
    });
  });
}
