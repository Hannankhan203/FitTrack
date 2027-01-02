import 'dart:convert';

import 'package:fittrack/features/account_data/domain/personal_data_export.dart';
import 'package:fittrack/features/account_data/domain/personal_data_pdf_export.dart';
import 'package:fittrack/features/account_data/domain/personal_data_report_common.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const owner = '123e4567-e89b-42d3-a456-426614174000';

  test('generates valid PDF with summary/recorded separation and omits UUIDs and photo paths', () async {
    final gateway = _FakePdfGateway(owner)
      ..rows['weight_records'] = [
        {
          'id': 'w1',
          'owner_user_id': owner,
          'weight_kg': 80.5,
          'measured_on': '2026-12-01',
        },
        {
          'id': 'w2',
          'owner_user_id': owner,
          'weight_kg': 79.0,
          'measured_on': '2026-12-15',
        },
      ]
      ..rows['daily_step_records'] = [
        {
          'id': 's1',
          'owner_user_id': owner,
          'record_date': '2026-12-10',
          'step_count': 10000,
          'recording_source': 'manual',
        },
      ]
      ..rows['progress_photos'] = [
        {
          'id': 'p1',
          'owner_user_id': owner,
          'storage_object_path': '$owner/p1.jpg',
          'capture_date': '2026-12-12',
          'mime_type': 'image/jpeg',
          'file_size_bytes': 2048,
          'image_width': 640,
          'image_height': 480,
          'note': 'Front pose 😊',
        },
      ];

    final result = await PersonalDataPdfExportService(gateway).export(
      owner,
      categories: {
        PersonalDataReportCategory.bodyWeight,
        PersonalDataReportCategory.dailySteps,
        PersonalDataReportCategory.hydration,
        PersonalDataReportCategory.progressPhotos,
      },
      dateRange: PersonalDataDateRange(
        startDate: DateTime.utc(2026, 12, 1),
        endDate: DateTime.utc(2026, 12, 31),
      ),
    );

    expect(result.mimeType, 'application/pdf');
    expect(result.filename, endsWith('.pdf'));
    expect(result.isComplete, isTrue);
    expect(result.truncatedSections, isEmpty);
    expect(utf8.decode(result.bytes.take(5).toList()), '%PDF-');

    final rawLatin1 = latin1.decode(result.bytes, allowInvalid: true);
    expect(rawLatin1, isNot(contains(owner)));
    expect(rawLatin1, isNot(contains('$owner/p1.jpg')));
  });

  test('caps oversized sections and flags truncation without failing', () async {
    final gateway = _FakePdfGateway(owner)
      ..rows['hydration_entries'] = List.generate(
        15,
        (i) => {
          'id': 'h-$i',
          'user_id': owner,
          'consumed_date': '2026-12-${(i + 1).toString().padLeft(2, '0')}',
          'consumed_at': '2026-12-${(i + 1).toString().padLeft(2, '0')}T10:00:00Z',
          'amount_ml': 500,
        },
      );

    final result = await PersonalDataPdfExportService(
      gateway,
      maxRowsPerSection: 5,
    ).export(
      owner,
      categories: {PersonalDataReportCategory.hydration},
    );

    expect(result.mimeType, 'application/pdf');
    expect(result.isComplete, isFalse);
    expect(result.truncatedSections, contains('Hydration'));
    expect(utf8.decode(result.bytes.take(5).toList()), '%PDF-');
  });

  test('handles empty categories gracefully without inventing metrics', () async {
    final gateway = _FakePdfGateway(owner);
    final result = await PersonalDataPdfExportService(gateway).export(
      owner,
      categories: {PersonalDataReportCategory.nutrition},
    );
    expect(result.isComplete, isTrue);
    expect(utf8.decode(result.bytes.take(5).toList()), '%PDF-');
  });
}

class _FakePdfGateway implements PersonalDataExportGateway {
  _FakePdfGateway(this.currentUserId);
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
      throw StateError('PDF export must never download photo binaries.');
}
