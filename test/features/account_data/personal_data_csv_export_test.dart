import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:fittrack/features/account_data/domain/personal_data_csv_export.dart';
import 'package:fittrack/features/account_data/domain/personal_data_export.dart';
import 'package:fittrack/features/account_data/domain/personal_data_report_common.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const owner = '123e4567-e89b-42d3-a456-426614174000';

  test('RFC 4180 encoder handles commas, quotes, newlines, CRLF, and BOM', () {
    final csv = encodeRfc4180Csv(
      ['Title', 'Notes'],
      [
        ['Bench, Press', 'He said "brace"\nstrongly'],
      ],
    );
    expect(csv.startsWith('\uFEFF'), isTrue);
    expect(csv, contains('\r\n'));
    expect(
      csv,
      '\uFEFFTitle,Notes\r\n"Bench, Press","He said ""brace""\nstrongly"\r\n',
    );

    final noBom = encodeRfc4180Csv(['A'], [['1']], includeBom: false);
    expect(noBom.startsWith('\uFEFF'), isFalse);
  });

  test('formula injection guard prefixes dangerous text but preserves negative numbers', () {
    expect(csvStringField('=SUM(A1:A2)'), "'=SUM(A1:A2)");
    expect(csvStringField('+123'), "'+123");
    expect(csvStringField('-danger'), "'-danger");
    expect(csvStringField('@cmd'), "'@cmd");
    expect(csvStringField('\ttab'), "'\ttab");
    expect(csvStringField('\rcr'), "'\rcr");
    expect(csvStringField('Normal note'), 'Normal note');
    expect(csvNumberField(-12.5), '-12.5');
    expect(csvNumberField(-3), '-3');
  });

  test('single-category CSV export resolves exercise names, preserves snapshots, units, and omits private photo paths', () async {
    final gateway = _FakeExportGateway(owner)
      ..rows['custom_exercises'] = [
        {
          'id': '223e4567-e89b-42d3-a456-426614174050',
          'user_id': owner,
          'name': 'Swiss Bar Row',
        },
      ]
      ..rows['workout_sessions'] = [
        {
          'id': 'session-1',
          'owner_user_id': owner,
          'workout_name': '=Upper Day',
          'started_at': '2026-12-10T09:00:00Z',
          'completed_at': '2026-12-10T10:00:00Z',
          'status': 'completed',
          'is_manual_log': false,
          'duration_source': 'active_timer',
          'recorded_duration_seconds': 3600,
        },
      ]
      ..rows['workout_session_exercises'] = [
        {
          'id': 'se-1',
          'owner_user_id': owner,
          'session_id': 'session-1',
          'exercise_id': '223e4567-e89b-42d3-a456-426614174050',
          'exercise_source': 'custom',
          'exercise_order': 1,
          'target_rest_seconds': 120,
        },
      ]
      ..rows['workout_sets'] = [
        {
          'id': 'set-1',
          'owner_user_id': owner,
          'session_exercise_id': 'se-1',
          'set_number': 1,
          'is_completed': true,
          'repetitions': 8,
          'load_type': 'mass',
          'load_value': 60,
          'load_unit': 'kg',
          'load_basis': 'total',
          'weight_kg': 60,
          'notes': 'Solid form, pause at top',
        },
      ];

    final result = await PersonalDataCsvExportService(gateway).export(
      owner,
      categories: {PersonalDataReportCategory.workouts},
    );
    expect(result.mimeType, 'text/csv');
    expect(result.filename, endsWith('.csv'));
    final text = utf8.decode(result.bytes);
    expect(text, contains('Recorded Duration (s)'));
    expect(text, contains('Target Rest (s)'));
    expect(text, contains('Weight (kg)'));
    expect(text, contains("'=Upper Day"));
    expect(text, contains('Swiss Bar Row'));
    expect(text, isNot(contains(owner)));
  });

  test('daily steps resolves effective-dated goal from daily_step_goal_history', () async {
    final gateway = _FakeExportGateway(owner)
      ..rows['daily_step_records'] = [
        {
          'id': 'r1',
          'owner_user_id': owner,
          'record_date': '2026-12-05',
          'step_count': 8100,
          'recording_source': 'manual',
        },
        {
          'id': 'r2',
          'owner_user_id': owner,
          'record_date': '2026-12-20',
          'step_count': 10200,
          'recording_source': 'manual',
        },
      ]
      ..rows['daily_step_goal_history'] = [
        {
          'id': 'h1',
          'owner_user_id': owner,
          'effective_date': '2026-12-01',
          'daily_target': 8000,
        },
        {
          'id': 'h2',
          'owner_user_id': owner,
          'effective_date': '2026-12-15',
          'daily_target': 10000,
        },
      ];

    final result = await PersonalDataCsvExportService(gateway).export(
      owner,
      categories: {PersonalDataReportCategory.dailySteps},
    );
    final text = utf8.decode(result.bytes);
    expect(text, contains('2026-12-05,8100,8000,manual'));
    expect(text, contains('2026-12-20,10200,10000,manual'));
  });

  test('multi-category CSV export bundles files in ZIP, respects date range, handles empty categories, and omits photo paths', () async {
    final gateway = _FakeExportGateway(owner)
      ..rows['meal_entries'] = [
        {
          'id': 'm-old',
          'owner_user_id': owner,
          'calendar_date': '2026-11-01',
          'meal_type': 'lunch',
          'food_name_snapshot': 'Old Snapshot',
          'quantity_grams': 100,
          'calories_kcal': 200,
          'protein_g': 10,
          'carbohydrates_g': 20,
          'fat_g': 5,
        },
        {
          'id': 'm-in',
          'owner_user_id': owner,
          'calendar_date': '2026-12-10',
          'meal_type': 'dinner',
          'food_name_snapshot': 'Saved Salmon Bowl',
          'quantity_grams': 300,
          'calories_kcal': 550,
          'protein_g': 42,
          'carbohydrates_g': 48,
          'fat_g': 18,
        },
      ]
      ..rows['progress_photos'] = [
        {
          'id': 'p1',
          'owner_user_id': owner,
          'storage_object_path': '$owner/p1.jpg',
          'capture_date': '2026-12-12',
          'mime_type': 'image/jpeg',
          'file_size_bytes': 1234,
          'image_width': 800,
          'image_height': 1000,
          'note': 'Check-in',
          'created_at': '2026-12-12T08:00:00Z',
        },
      ];

    final result = await PersonalDataCsvExportService(gateway).export(
      owner,
      categories: {
        PersonalDataReportCategory.nutrition,
        PersonalDataReportCategory.hydration,
        PersonalDataReportCategory.progressPhotos,
      },
      dateRange: PersonalDataDateRange(
        startDate: DateTime.utc(2026, 12, 1),
        endDate: DateTime.utc(2026, 12, 31),
      ),
    );
    expect(result.mimeType, 'application/zip');
    final archive = ZipDecoder().decodeBytes(result.bytes);
    expect(archive.findFile('README.txt'), isNotNull);

    final nutritionCsv = utf8.decode(
      archive.files.singleWhere((f) => f.name.contains('nutrition')).content
          as List<int>,
    );
    expect(nutritionCsv, contains('Saved Salmon Bowl'));
    expect(nutritionCsv, isNot(contains('Old Snapshot')));

    final hydrationCsv = utf8.decode(
      archive.files.singleWhere((f) => f.name.contains('hydration')).content
          as List<int>,
    );
    expect(hydrationCsv, contains('Date,Consumed At (UTC),Amount (ml)'));

    final photosCsv = utf8.decode(
      archive.files.singleWhere((f) => f.name.contains('progress_photos')).content
          as List<int>,
    );
    expect(photosCsv, contains('Check-in'));
    expect(photosCsv, isNot(contains('$owner/p1.jpg')));
    expect(photosCsv, isNot(contains(owner)));
  });

  test('cancels and detects account switch cleanly', () async {
    final gateway = _FakeExportGateway(owner);
    final cancellation = PersonalDataExportCancellation()..cancel();
    await expectLater(
      PersonalDataCsvExportService(gateway).export(
        owner,
        categories: {PersonalDataReportCategory.hydration},
        cancellation: cancellation,
      ),
      throwsA(isA<PersonalDataExportCancelled>()),
    );

    final switched = _FakeExportGateway('other-user');
    await expectLater(
      PersonalDataCsvExportService(switched).export(
        owner,
        categories: {PersonalDataReportCategory.hydration},
      ),
      throwsA(isA<PersonalDataIdentityChanged>()),
    );
  });
}

class _FakeExportGateway implements PersonalDataExportGateway {
  _FakeExportGateway(this.currentUserId);
  @override
  String? currentUserId;
  @override
  int identityRevision = 0;
  @override
  String? accountEmail = 'person@example.invalid';
  @override
  String? accountCreatedAt = '2026-01-01T00:00:00Z';
  @override
  String? accountDisplayName = 'Test Athlete';

  final Map<String, List<Map<String, dynamic>>> rows = {};

  @override
  Future<List<Map<String, dynamic>>> listOwnedRows({
    required String table,
    required String ownerColumn,
    required String ownerId,
    required int offset,
    required int limit,
  }) async => (rows[table] ?? []).skip(offset).take(limit).toList();

  @override
  Future<List<int>> downloadPrivatePhoto(String storagePath) async =>
      throw StateError('CSV export must never download photo binaries.');
}
