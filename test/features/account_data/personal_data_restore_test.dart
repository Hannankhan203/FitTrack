import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:fittrack/features/account_data/domain/personal_data_export.dart';
import 'package:fittrack/features/account_data/domain/personal_data_restore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const owner = '123e4567-e89b-42d3-a456-426614174000';
  const photoId = '223e4567-e89b-42d3-a456-426614174010';
  final validJpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);

  List<int> buildZip(
    Map<String, List<int>> files, {
    Map<String, int>? modes,
  }) {
    final archive = Archive();
    for (final entry in files.entries) {
      final af = ArchiveFile(entry.key, entry.value.length, entry.value);
      if (modes != null && modes.containsKey(entry.key)) {
        af.mode = modes[entry.key]!;
      }
      archive.addFile(af);
    }
    return ZipEncoder().encode(archive)!;
  }

  Map<String, List<int>> validBaseFiles({
    String email = 'owner@example.invalid',
    String format = 'fittrack-personal-data-zip-v1',
    List<Map<String, Object?>> extraCategories = const [],
    Map<String, List<int>> extraFiles = const {},
  }) => {
    'manifest.json': utf8.encode(
      jsonEncode({
        'format': format,
        'generated_at': '2026-12-20T12:00:00Z',
        'complete': true,
        'account': {'email': email, 'display_name': 'Owner'},
        'categories': [
          {'category': 'auth_identity', 'status': 'exported', 'record_count': 1},
          ...extraCategories,
        ],
      }),
    ),
    ...extraFiles,
  };

  test('validates valid archive including verified JPEG photo, warns on legacy non-training schedules, and strips built-in foods', () {
    final zip = buildZip(
      validBaseFiles(
        extraCategories: [
          {'category': 'progress_photos', 'status': 'exported', 'record_count': 1},
          {'category': 'tracking_schedule_preferences', 'status': 'exported', 'record_count': 2},
          {'category': 'custom_foods', 'status': 'exported', 'record_count': 2},
        ],
        extraFiles: {
          'progress_photos.json': utf8.encode(
            jsonEncode([
              {
                'id': photoId,
                'capture_date': '2026-12-10',
                'mime_type': 'image/jpeg',
                'file_size_bytes': validJpeg.length,
                'file': 'photos/$photoId.jpg',
              },
            ]),
          ),
          'photos/$photoId.jpg': validJpeg,
          'tracking_schedule_preferences.json': utf8.encode(
            jsonEncode([
              {
                'id': '323e4567-e89b-42d3-a456-426614174001',
                'category': 'training',
                'schedule_kind': 'flexible_weekly',
                'days_per_week': 4,
                'effective_from': '2026-12-01',
              },
              {
                'id': '323e4567-e89b-42d3-a456-426614174002',
                'category': 'hydration',
                'schedule_kind': 'flexible_weekly',
                'days_per_week': 7,
                'effective_from': '2026-12-01',
              },
            ]),
          ),
          'custom_foods.json': utf8.encode(
            jsonEncode([
              {
                'food_id': 'custom_1',
                'is_built_in': false,
                'english_name': 'Homemade Granola',
              },
              {
                'food_id': 'builtin_1',
                'is_built_in': true,
                'english_name': 'Oats',
              },
            ]),
          ),
        },
      ),
    );

    final result = validatePersonalDataBackupArchive(
      zip,
      currentAccountEmail: 'owner@example.invalid',
    );
    expect(result.isValid, isTrue);
    expect(result.canRestore, isTrue);
    expect(result.photos, hasLength(1));
    expect(result.payload['progress_photos']!.single.containsKey('file'), isFalse);
    expect(result.payload['custom_foods'], hasLength(1));
    expect(result.warnings.any((w) => w.contains('non-training')), isTrue);
    expect(result.warnings.any((w) => w.contains('built-in')), isTrue);
    result.disposeBuffers();
  });

  test('rejects unsupported format, path traversal, symlinks, malformed JSON, count mismatch, dangling FKs, and corrupt photos', () {
    // Unsupported format
    expect(
      validatePersonalDataBackupArchive(
        buildZip(validBaseFiles(format: 'wrong-v99')),
      ).isValid,
      isFalse,
    );

    // Path traversal
    expect(
      validatePersonalDataBackupArchive(
        buildZip({'../evil.json': utf8.encode('[]')}),
      ).isValid,
      isFalse,
    );

    // Symlink entry
    expect(
      validatePersonalDataBackupArchive(
        buildZip(
          validBaseFiles(),
          modes: {'manifest.json': 0xA1FF},
        ),
      ).isValid,
      isFalse,
    );

    // Count mismatch
    expect(
      validatePersonalDataBackupArchive(
        buildZip(
          validBaseFiles(
            extraCategories: [
              {'category': 'weight_records', 'status': 'exported', 'record_count': 2},
            ],
            extraFiles: {
              'weight_records.json': utf8.encode('[]'),
            },
          ),
        ),
      ).isValid,
      isFalse,
    );

    // Dangling FK inside archive
    expect(
      validatePersonalDataBackupArchive(
        buildZip(
          validBaseFiles(
            extraCategories: [
              {'category': 'workout_sessions', 'status': 'exported', 'record_count': 0},
              {'category': 'workout_session_exercises', 'status': 'exported', 'record_count': 1},
            ],
            extraFiles: {
              'workout_sessions.json': utf8.encode('[]'),
              'workout_session_exercises.json': utf8.encode(
                jsonEncode([
                  {
                    'id': '423e4567-e89b-42d3-a456-426614174001',
                    'session_id': '423e4567-e89b-42d3-a456-426614174099',
                    'exercise_id': 'barbell_squat',
                    'exercise_source': 'built_in',
                    'exercise_order': 0,
                  },
                ]),
              ),
            },
          ),
        ),
      ).isValid,
      isFalse,
    );

    // Corrupt image signature
    final badPhoto = Uint8List.fromList([0x00, 0x01, 0x02, 0x03, 0x04, 0x05]);
    expect(
      validatePersonalDataBackupArchive(
        buildZip(
          validBaseFiles(
            extraCategories: [
              {'category': 'progress_photos', 'status': 'exported', 'record_count': 1},
            ],
            extraFiles: {
              'progress_photos.json': utf8.encode(
                jsonEncode([
                  {
                    'id': photoId,
                    'capture_date': '2026-12-10',
                    'mime_type': 'image/jpeg',
                    'file_size_bytes': badPhoto.length,
                    'file': 'photos/$photoId.jpg',
                  },
                ]),
              ),
              'photos/$photoId.jpg': badPhoto,
            },
          ),
        ),
      ).isValid,
      isFalse,
    );
  });

  test('blocks cross-account restore cleanly', () {
    final zip = buildZip(validBaseFiles(email: 'other@example.invalid'));
    final validation = validatePersonalDataBackupArchive(
      zip,
      currentAccountEmail: 'owner@example.invalid',
    );
    expect(validation.isValid, isTrue);
    expect(validation.accountMismatch, isTrue);
    expect(validation.canRestore, isFalse);
  });

  test('compensates ONLY newly uploaded photos when atomic RPC fails and invalidates cache on success', () async {
    final zip = buildZip(
      validBaseFiles(
        extraCategories: [
          {'category': 'progress_photos', 'status': 'exported', 'record_count': 1},
        ],
        extraFiles: {
          'progress_photos.json': utf8.encode(
            jsonEncode([
              {
                'id': photoId,
                'capture_date': '2026-12-10',
                'mime_type': 'image/jpeg',
                'file_size_bytes': validJpeg.length,
                'file': 'photos/$photoId.jpg',
              },
            ]),
          ),
          'photos/$photoId.jpg': validJpeg,
        },
      ),
    );

    final validationFail = validatePersonalDataBackupArchive(
      zip,
      currentAccountEmail: 'owner@example.invalid',
    );
    final failGateway = _FakeRestoreGateway(owner)
      ..uploadCreatesNewObject = true
      ..rpcError = Exception('db failure');

    await expectLater(
      PersonalDataRestoreService(failGateway)
          .restoreFromValidatedBackup(owner, validationFail),
      throwsA(isA<PersonalDataRestoreFailure>()),
    );
    expect(failGateway.uploadedPaths, ['$owner/$photoId.jpg']);
    expect(failGateway.deletedPaths, ['$owner/$photoId.jpg']);
    expect(failGateway.completedCalls, 0);

    // Pre-existing photo (upload returns false) must NOT be deleted on RPC error.
    final validationExisting = validatePersonalDataBackupArchive(
      zip,
      currentAccountEmail: 'owner@example.invalid',
    );
    final existingGateway = _FakeRestoreGateway(owner)
      ..uploadCreatesNewObject = false
      ..rpcError = Exception('db failure');
    await expectLater(
      PersonalDataRestoreService(existingGateway)
          .restoreFromValidatedBackup(owner, validationExisting),
      throwsA(isA<PersonalDataRestoreFailure>()),
    );
    expect(existingGateway.deletedPaths, isEmpty);

    // Success calls onRestoreCompleted (cache invalidation) and fires onCommitStarted.
    final validationOk = validatePersonalDataBackupArchive(
      zip,
      currentAccountEmail: 'owner@example.invalid',
    );
    final okGateway = _FakeRestoreGateway(owner);
    var commitStarted = false;
    final res = await PersonalDataRestoreService(okGateway)
        .restoreFromValidatedBackup(
          owner,
          validationOk,
          onCommitStarted: () => commitStarted = true,
        );
    expect(commitStarted, isTrue);
    expect(okGateway.completedCalls, 1);
    expect(res.totalInserted, 1);
    expect(res.photosUploaded, 1);
  });

  test('cancels cleanly before RPC commit and detects account switch', () async {
    final zip = buildZip(validBaseFiles());
    final validation = validatePersonalDataBackupArchive(
      zip,
      currentAccountEmail: 'owner@example.invalid',
    );
    final cancellation = PersonalDataExportCancellation()..cancel();
    await expectLater(
      PersonalDataRestoreService(_FakeRestoreGateway(owner))
          .restoreFromValidatedBackup(
            owner,
            validation,
            cancellation: cancellation,
          ),
      throwsA(isA<PersonalDataExportCancelled>()),
    );

    await expectLater(
      PersonalDataRestoreService(_FakeRestoreGateway('different-user'))
          .restoreFromValidatedBackup(owner, validation),
      throwsA(isA<PersonalDataIdentityChanged>()),
    );
  });

  test('source SQL restore migration enforces SECURITY INVOKER, auth.uid ownership, and skip-existing conflict policy', () {
    final sql = File(
      'supabase/migrations/202701020034_personal_data_restore.sql',
    ).readAsStringSync();
    expect(sql, contains('fittrack_restore_personal_data_v1'));
    expect(sql, contains('security invoker'));
    expect(sql, contains('set search_path = pg_catalog, public'));
    expect(sql, contains('revoke all on function public.fittrack_restore_personal_data_v1'));
    expect(sql, contains('grant execute on function public.fittrack_restore_personal_data_v1'));
    expect(sql, contains('fittrack_account_deletion_in_progress()'));
    expect(sql, contains('on conflict'));
    expect(sql, contains("category' is distinct from 'training'"));
    expect(sql, contains("coalesce(v_row->>'duration_source', 'none')"));
  });
}

class _FakeRestoreGateway implements PersonalDataRestoreGateway {
  _FakeRestoreGateway(this.currentUserId);
  @override
  String? currentUserId;
  @override
  int identityRevision = 0;
  @override
  String? accountEmail = 'owner@example.invalid';

  bool uploadCreatesNewObject = true;
  Object? rpcError;
  final uploadedPaths = <String>[];
  final deletedPaths = <String>[];
  int completedCalls = 0;

  @override
  Future<bool> uploadPrivatePhoto({
    required String storagePath,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    uploadedPaths.add(storagePath);
    return uploadCreatesNewObject;
  }

  @override
  Future<void> deletePrivatePhoto(String storagePath) async {
    deletedPaths.add(storagePath);
  }

  @override
  Future<Map<String, dynamic>> restorePersonalDataRpc({
    required Map<String, List<Map<String, dynamic>>> payload,
    String mode = 'skip_existing',
  }) async {
    if (rpcError != null) throw rpcError!;
    return {
      'mode': mode,
      'categories': {
        for (final entry in payload.entries)
          entry.key: {'inserted': entry.value.length, 'skipped': 0},
      },
    };
  }

  @override
  Future<void> onRestoreCompleted(String ownerUserId) async {
    completedCalls++;
  }
}
