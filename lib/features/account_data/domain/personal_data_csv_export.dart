import 'dart:convert';

import 'package:archive/archive.dart';

import 'personal_data_export.dart';
import 'personal_data_report_common.dart';

/// Pure-Dart RFC 4180 CSV encoder with optional UTF-8 BOM and formula-injection
/// protection applied strictly to text fields (never numeric values).
String encodeRfc4180Csv(
  List<String> headers,
  List<List<String>> rows, {
  bool includeBom = true,
}) {
  final buffer = StringBuffer();
  if (includeBom) buffer.write('\uFEFF');

  void writeRow(List<String> cells) {
    for (var i = 0; i < cells.length; i++) {
      if (i > 0) buffer.write(',');
      buffer.write(_escapeCsvCell(cells[i]));
    }
    buffer.write('\r\n');
  }

  writeRow(headers);
  for (final row in rows) {
    writeRow(row);
  }
  return buffer.toString();
}

String _escapeCsvCell(String value) {
  final needsQuoting =
      value.contains(',') ||
      value.contains('"') ||
      value.contains('\r') ||
      value.contains('\n');
  if (!needsQuoting) return value;
  return '"${value.replaceAll('"', '""')}"';
}

class PersonalDataCsvExportService {
  const PersonalDataCsvExportService(this._gateway);

  final PersonalDataExportGateway _gateway;

  Future<PersonalDataFormattedExport> export(
    String expectedUserId, {
    required Set<PersonalDataReportCategory> categories,
    PersonalDataDateRange? dateRange,
    bool includeBom = true,
    PersonalDataExportCancellation? cancellation,
    void Function(int completed, int total)? onProgress,
  }) async {
    if (categories.isEmpty) {
      throw ArgumentError('Select at least one category to export.');
    }
    final range = dateRange ?? PersonalDataDateRange.allTime;
    final orderedCategories = PersonalDataReportCategory.values
        .where(categories.contains)
        .toList(growable: false);

    final fetched = await fetchOwnedTablesForReport(
      gateway: _gateway,
      expectedUserId: expectedUserId,
      categories: orderedCategories,
      cancellation: cancellation,
      onProgress: onProgress,
    );

    final unavailable = <String>[];
    final files = <String, String>{};
    final builtInNames = buildBuiltInExerciseNameIndex();
    final customNames = buildCustomExerciseNameIndex(
      fetched.rowsByTable['custom_exercises'],
    );

    for (final category in orderedCategories) {
      final isUnavailable = switch (category) {
        PersonalDataReportCategory.workouts =>
          fetched.unavailableTables.contains('workout_sessions') ||
              fetched.unavailableTables.contains('workout_session_exercises') ||
              fetched.unavailableTables.contains('workout_sets'),
        PersonalDataReportCategory.cardio =>
          fetched.unavailableTables.contains('cardio_activities'),
        PersonalDataReportCategory.dailySteps =>
          fetched.unavailableTables.contains('daily_step_records'),
        PersonalDataReportCategory.nutrition =>
          fetched.unavailableTables.contains('meal_entries'),
        PersonalDataReportCategory.hydration =>
          fetched.unavailableTables.contains('hydration_entries'),
        PersonalDataReportCategory.bodyWeight =>
          fetched.unavailableTables.contains('weight_records') &&
              fetched.unavailableTables.contains('weight_goals'),
        PersonalDataReportCategory.progressPhotos =>
          fetched.unavailableTables.contains('progress_photos'),
        PersonalDataReportCategory.trackingSchedules =>
          fetched.unavailableTables.contains('tracking_schedule_preferences'),
      };
      if (isUnavailable) {
        unavailable.add(category.label);
        continue;
      }

      final csv = _buildCategoryCsv(
        category: category,
        rowsByTable: fetched.rowsByTable,
        range: range,
        builtInNames: builtInNames,
        customNames: customNames,
        includeBom: includeBom,
      );
      files['fittrack-${category.fileSlug}-${range.fileSlug}.csv'] = csv;
    }

    if (orderedCategories.length == 1 && files.length == 1) {
      final entry = files.entries.first;
      return PersonalDataFormattedExport(
        bytes: utf8.encode(entry.value),
        filename: entry.key,
        mimeType: 'text/csv',
        title: 'FitTrack ${orderedCategories.first.label} CSV export',
        isComplete: unavailable.isEmpty,
        unavailableCategories: List.unmodifiable(unavailable),
      );
    }

    final archive = Archive();
    for (final entry in files.entries) {
      final data = utf8.encode(entry.value);
      archive.addFile(ArchiveFile(entry.key, data.length, data));
    }
    final readme = utf8.encode(
      'FitTrack CSV Export\r\n'
      'Generated (UTC): ${DateTime.now().toUtc().toIso8601String()}\r\n'
      'Date range: ${range.describe()}\r\n'
      'Encoding: UTF-8 (RFC 4180, CRLF line endings'
      '${includeBom ? ', with BOM' : ''})\r\n'
      'Security: Leading formula characters in text fields are prefixed with an apostrophe; numeric fields are unchanged.\r\n'
      'Privacy: Raw account UUIDs, Storage object paths, signed URLs, and progress-photo binaries are omitted.\r\n'
      '${unavailable.isEmpty ? '' : 'Unavailable categories: ${unavailable.join(', ')}\r\n'}',
    );
    archive.addFile(ArchiveFile('README.txt', readme.length, readme));

    final encoded = ZipEncoder().encode(archive);
    if (encoded == null) {
      throw StateError('Failed to encode CSV bundle archive.');
    }
    return PersonalDataFormattedExport(
      bytes: encoded,
      filename: 'fittrack-csv-export-${range.fileSlug}.zip',
      mimeType: 'application/zip',
      title: 'FitTrack CSV export bundle',
      isComplete: unavailable.isEmpty,
      unavailableCategories: List.unmodifiable(unavailable),
    );
  }

  String _buildCategoryCsv({
    required PersonalDataReportCategory category,
    required Map<String, List<Map<String, dynamic>>> rowsByTable,
    required PersonalDataDateRange range,
    required Map<String, String> builtInNames,
    required Map<String, String> customNames,
    required bool includeBom,
  }) => switch (category) {
    PersonalDataReportCategory.workouts => _buildWorkoutsCsv(
      rowsByTable['workout_sessions'] ?? const [],
      rowsByTable['workout_session_exercises'] ?? const [],
      rowsByTable['workout_sets'] ?? const [],
      range,
      builtInNames,
      customNames,
      includeBom,
    ),
    PersonalDataReportCategory.cardio => _buildCardioCsv(
      rowsByTable['cardio_activities'] ?? const [],
      range,
      builtInNames,
      customNames,
      includeBom,
    ),
    PersonalDataReportCategory.dailySteps => _buildDailyStepsCsv(
      rowsByTable['daily_step_records'] ?? const [],
      rowsByTable['daily_step_goal_history'] ?? const [],
      rowsByTable['daily_step_goals'] ?? const [],
      range,
      includeBom,
    ),
    PersonalDataReportCategory.nutrition => _buildNutritionCsv(
      rowsByTable['meal_entries'] ?? const [],
      range,
      includeBom,
    ),
    PersonalDataReportCategory.hydration => _buildHydrationCsv(
      rowsByTable['hydration_entries'] ?? const [],
      range,
      includeBom,
    ),
    PersonalDataReportCategory.bodyWeight => _buildBodyWeightCsv(
      rowsByTable['weight_records'] ?? const [],
      rowsByTable['weight_goals'] ?? const [],
      range,
      includeBom,
    ),
    PersonalDataReportCategory.progressPhotos => _buildProgressPhotosCsv(
      rowsByTable['progress_photos'] ?? const [],
      range,
      includeBom,
    ),
    PersonalDataReportCategory.trackingSchedules => _buildSchedulesCsv(
      rowsByTable['tracking_schedule_preferences'] ?? const [],
      range,
      includeBom,
    ),
  };

  String _buildWorkoutsCsv(
    List<Map<String, dynamic>> sessions,
    List<Map<String, dynamic>> sessionExercises,
    List<Map<String, dynamic>> sets,
    PersonalDataDateRange range,
    Map<String, String> builtInNames,
    Map<String, String> customNames,
    bool includeBom,
  ) {
    const headers = [
      'Started At (UTC)',
      'Completed At (UTC)',
      'Workout Name',
      'Status',
      'Manual Log',
      'Duration Source',
      'Recorded Duration (s)',
      'Exercise Order',
      'Exercise Name',
      'Exercise Source',
      'Target Rest (s)',
      'Set Number',
      'Completed',
      'Repetitions',
      'Load Type',
      'Load Value',
      'Load Unit',
      'Load Basis',
      'Weight (kg)',
      'Set Notes',
    ];

    final filteredSessions = sessions
        .where((s) => range.containsTimestamp(s['started_at']?.toString()))
        .toList()
      ..sort(
        (a, b) => (a['started_at']?.toString() ?? '').compareTo(
          b['started_at']?.toString() ?? '',
        ),
      );

    final exercisesBySession = <String, List<Map<String, dynamic>>>{};
    for (final ex in sessionExercises) {
      final sessionId = ex['session_id']?.toString();
      if (sessionId == null) continue;
      exercisesBySession.putIfAbsent(sessionId, () => []).add(ex);
    }
    for (final list in exercisesBySession.values) {
      list.sort(
        (a, b) => (parseIntValue(a['exercise_order']) ?? 0).compareTo(
          parseIntValue(b['exercise_order']) ?? 0,
        ),
      );
    }

    final setsBySessionExercise = <String, List<Map<String, dynamic>>>{};
    for (final setRow in sets) {
      final exId = setRow['session_exercise_id']?.toString();
      if (exId == null) continue;
      setsBySessionExercise.putIfAbsent(exId, () => []).add(setRow);
    }
    for (final list in setsBySessionExercise.values) {
      list.sort(
        (a, b) => (parseIntValue(a['set_number']) ?? 0).compareTo(
          parseIntValue(b['set_number']) ?? 0,
        ),
      );
    }

    final rows = <List<String>>[];
    for (final session in filteredSessions) {
      final sessionId = session['id']?.toString();
      final started = formatUtcTimestamp(session['started_at']?.toString());
      final completed = formatUtcTimestamp(session['completed_at']?.toString());
      final workoutName = csvStringField(session['workout_name']);
      final status = csvStringField(session['status']);
      final manualLog = parseBoolValue(session['is_manual_log']) ? 'yes' : 'no';
      final durationSource = csvStringField(session['duration_source']);
      final durationSeconds = csvNumberField(
        parseIntValue(session['recorded_duration_seconds']),
        decimals: 0,
      );

      final exList = sessionId == null
          ? const <Map<String, dynamic>>[]
          : (exercisesBySession[sessionId] ?? const <Map<String, dynamic>>[]);

      if (exList.isEmpty) {
        rows.add([
          started,
          completed,
          workoutName,
          status,
          manualLog,
          durationSource,
          durationSeconds,
          '',
          '',
          '',
          '',
          '',
          '',
          '',
          '',
          '',
          '',
          '',
          '',
          '',
        ]);
        continue;
      }

      for (final ex in exList) {
        final exRowId = ex['id']?.toString();
        final exOrder = csvNumberField(
          parseIntValue(ex['exercise_order']),
          decimals: 0,
        );
        final exName = csvStringField(
          resolveExerciseDisplayName(
            exerciseId: ex['exercise_id']?.toString(),
            exerciseSource: ex['exercise_source']?.toString(),
            builtInNames: builtInNames,
            customNames: customNames,
          ),
        );
        final exSource = csvStringField(ex['exercise_source']);
        final targetRest = csvNumberField(
          parseIntValue(ex['target_rest_seconds']),
          decimals: 0,
        );

        final setList = exRowId == null
            ? const <Map<String, dynamic>>[]
            : (setsBySessionExercise[exRowId] ??
                  const <Map<String, dynamic>>[]);

        if (setList.isEmpty) {
          rows.add([
            started,
            completed,
            workoutName,
            status,
            manualLog,
            durationSource,
            durationSeconds,
            exOrder,
            exName,
            exSource,
            targetRest,
            '',
            '',
            '',
            '',
            '',
            '',
            '',
            '',
            '',
          ]);
          continue;
        }

        for (final setRow in setList) {
          rows.add([
            started,
            completed,
            workoutName,
            status,
            manualLog,
            durationSource,
            durationSeconds,
            exOrder,
            exName,
            exSource,
            targetRest,
            csvNumberField(parseIntValue(setRow['set_number']), decimals: 0),
            parseBoolValue(setRow['is_completed']) ? 'yes' : 'no',
            csvNumberField(parseIntValue(setRow['repetitions']), decimals: 0),
            csvStringField(setRow['load_type']),
            csvNumberField(parseFiniteDouble(setRow['load_value'])),
            csvStringField(setRow['load_unit']),
            csvStringField(setRow['load_basis']),
            csvNumberField(parseFiniteDouble(setRow['weight_kg'])),
            csvStringField(setRow['notes']),
          ]);
        }
      }
    }

    return encodeRfc4180Csv(headers, rows, includeBom: includeBom);
  }

  String _buildCardioCsv(
    List<Map<String, dynamic>> activities,
    PersonalDataDateRange range,
    Map<String, String> builtInNames,
    Map<String, String> customNames,
    bool includeBom,
  ) {
    const headers = [
      'Activity At (UTC)',
      'Activity Type',
      'Title',
      'Exercise Name',
      'Exercise Source',
      'Duration (s)',
      'Distance (km)',
      'Calories Burned (kcal)',
      'Notes',
    ];
    final filtered = activities
        .where((a) => range.containsTimestamp(a['activity_at']?.toString()))
        .toList()
      ..sort(
        (a, b) => (a['activity_at']?.toString() ?? '').compareTo(
          b['activity_at']?.toString() ?? '',
        ),
      );
    final rows = filtered
        .map(
          (a) => [
            formatUtcTimestamp(a['activity_at']?.toString()),
            csvStringField(a['activity_type_id']),
            csvStringField(a['title']),
            csvStringField(
              a['exercise_id'] == null && a['exercise_name_snapshot'] == null
                  ? ''
                  : resolveExerciseDisplayName(
                      exerciseId: a['exercise_id']?.toString(),
                      exerciseSource: a['exercise_source']?.toString(),
                      builtInNames: builtInNames,
                      customNames: customNames,
                      snapshot: a['exercise_name_snapshot']?.toString(),
                    ),
            ),
            csvStringField(a['exercise_source']),
            csvNumberField(parseIntValue(a['duration_seconds']), decimals: 0),
            csvNumberField(parseFiniteDouble(a['distance_km'])),
            csvNumberField(
              parseIntValue(a['calories_burned_kcal']),
              decimals: 0,
            ),
            csvStringField(a['notes']),
          ],
        )
        .toList();
    return encodeRfc4180Csv(headers, rows, includeBom: includeBom);
  }

  String _buildDailyStepsCsv(
    List<Map<String, dynamic>> records,
    List<Map<String, dynamic>> goalHistory,
    List<Map<String, dynamic>> currentGoals,
    PersonalDataDateRange range,
    bool includeBom,
  ) {
    const headers = [
      'Date',
      'Step Count (steps)',
      'Active Daily Goal (steps)',
      'Recording Source',
    ];
    final filtered = records
        .where((r) => range.containsDateOnly(r['record_date']?.toString()))
        .toList()
      ..sort(
        (a, b) => (a['record_date']?.toString() ?? '').compareTo(
          b['record_date']?.toString() ?? '',
        ),
      );
    final rows = filtered
        .map(
          (r) => [
            csvStringField(r['record_date']),
            csvNumberField(parseIntValue(r['step_count']), decimals: 0),
            csvNumberField(
              resolveDailyStepGoalForDate(
                recordDate: r['record_date']?.toString(),
                goalHistory: goalHistory,
                currentGoals: currentGoals,
              ),
              decimals: 0,
            ),
            csvStringField(r['recording_source']),
          ],
        )
        .toList();
    return encodeRfc4180Csv(headers, rows, includeBom: includeBom);
  }

  String _buildNutritionCsv(
    List<Map<String, dynamic>> entries,
    PersonalDataDateRange range,
    bool includeBom,
  ) {
    const headers = [
      'Date',
      'Meal Type',
      'Food Name',
      'Quantity (g)',
      'Calories (kcal)',
      'Protein (g)',
      'Carbohydrates (g)',
      'Fat (g)',
      'Fiber (g)',
      'Sugar (g)',
      'Saturated Fat (g)',
    ];
    final filtered = entries
        .where((e) => range.containsDateOnly(e['calendar_date']?.toString()))
        .toList()
      ..sort((a, b) {
        final dateCmp = (a['calendar_date']?.toString() ?? '').compareTo(
          b['calendar_date']?.toString() ?? '',
        );
        if (dateCmp != 0) return dateCmp;
        return (a['created_at']?.toString() ?? '').compareTo(
          b['created_at']?.toString() ?? '',
        );
      });
    final rows = filtered
        .map(
          (e) => [
            csvStringField(e['calendar_date']),
            csvStringField(e['meal_type']),
            csvStringField(e['food_name_snapshot']),
            csvNumberField(parseFiniteDouble(e['quantity_grams'])),
            csvNumberField(parseFiniteDouble(e['calories_kcal'])),
            csvNumberField(parseFiniteDouble(e['protein_g'])),
            csvNumberField(parseFiniteDouble(e['carbohydrates_g'])),
            csvNumberField(parseFiniteDouble(e['fat_g'])),
            csvNumberField(parseFiniteDouble(e['fiber_g'])),
            csvNumberField(parseFiniteDouble(e['sugar_g'])),
            csvNumberField(parseFiniteDouble(e['saturated_fat_g'])),
          ],
        )
        .toList();
    return encodeRfc4180Csv(headers, rows, includeBom: includeBom);
  }

  String _buildHydrationCsv(
    List<Map<String, dynamic>> entries,
    PersonalDataDateRange range,
    bool includeBom,
  ) {
    const headers = ['Date', 'Consumed At (UTC)', 'Amount (ml)'];
    final filtered = entries
        .where((e) => range.containsDateOnly(e['consumed_date']?.toString()))
        .toList()
      ..sort(
        (a, b) => (a['consumed_at']?.toString() ?? '').compareTo(
          b['consumed_at']?.toString() ?? '',
        ),
      );
    final rows = filtered
        .map(
          (e) => [
            csvStringField(e['consumed_date']),
            formatUtcTimestamp(e['consumed_at']?.toString()),
            csvNumberField(parseIntValue(e['amount_ml']), decimals: 0),
          ],
        )
        .toList();
    return encodeRfc4180Csv(headers, rows, includeBom: includeBom);
  }

  String _buildBodyWeightCsv(
    List<Map<String, dynamic>> weightRecords,
    List<Map<String, dynamic>> weightGoals,
    PersonalDataDateRange range,
    bool includeBom,
  ) {
    const headers = [
      'Record Type',
      'Date',
      'Weight (kg)',
      'Starting Weight (kg)',
      'Target Weight (kg)',
      'Starting Weight Source',
    ];
    final combined = <({String date, List<String> row})>[];
    for (final r in weightRecords) {
      final date = r['measured_on']?.toString();
      if (!range.containsDateOnly(date)) continue;
      combined.add((
        date: date ?? '',
        row: [
          'weight_record',
          csvStringField(date),
          csvNumberField(parseFiniteDouble(r['weight_kg'])),
          '',
          '',
          '',
        ],
      ));
    }
    for (final g in weightGoals) {
      final date = g['goal_created_on']?.toString();
      if (!range.containsDateOnly(date)) continue;
      combined.add((
        date: date ?? '',
        row: [
          'weight_goal',
          csvStringField(date),
          '',
          csvNumberField(parseFiniteDouble(g['starting_weight_kg'])),
          csvNumberField(parseFiniteDouble(g['target_weight_kg'])),
          csvStringField(g['starting_weight_source']),
        ],
      ));
    }
    combined.sort((a, b) => a.date.compareTo(b.date));
    return encodeRfc4180Csv(
      headers,
      combined.map((e) => e.row).toList(),
      includeBom: includeBom,
    );
  }

  String _buildProgressPhotosCsv(
    List<Map<String, dynamic>> photos,
    PersonalDataDateRange range,
    bool includeBom,
  ) {
    const headers = [
      'Capture Date',
      'MIME Type',
      'File Size (bytes)',
      'Width (px)',
      'Height (px)',
      'Note',
      'Created At (UTC)',
    ];
    final filtered = photos
        .where((p) => range.containsDateOnly(p['capture_date']?.toString()))
        .toList()
      ..sort(
        (a, b) => (a['capture_date']?.toString() ?? '').compareTo(
          b['capture_date']?.toString() ?? '',
        ),
      );
    final rows = filtered
        .map(
          (p) => [
            csvStringField(p['capture_date']),
            csvStringField(p['mime_type']),
            csvNumberField(parseIntValue(p['file_size_bytes']), decimals: 0),
            csvNumberField(parseIntValue(p['image_width']), decimals: 0),
            csvNumberField(parseIntValue(p['image_height']), decimals: 0),
            csvStringField(p['note']),
            formatUtcTimestamp(p['created_at']?.toString()),
          ],
        )
        .toList();
    return encodeRfc4180Csv(headers, rows, includeBom: includeBom);
  }

  String _buildSchedulesCsv(
    List<Map<String, dynamic>> schedules,
    PersonalDataDateRange range,
    bool includeBom,
  ) {
    const headers = [
      'Effective From',
      'Category',
      'Schedule Kind',
      'Days Per Week',
      'ISO Weekdays',
    ];
    final filtered = schedules
        .where((s) => range.containsDateOnly(s['effective_from']?.toString()))
        .toList()
      ..sort(
        (a, b) => (a['effective_from']?.toString() ?? '').compareTo(
          b['effective_from']?.toString() ?? '',
        ),
      );
    final rows = filtered
        .map((s) {
          final weekdaysRaw = s['weekdays'];
          final weekdays = weekdaysRaw is List
              ? weekdaysRaw.join(' ')
              : weekdaysRaw?.toString() ?? '';
          return [
            csvStringField(s['effective_from']),
            csvStringField(s['category']),
            csvStringField(s['schedule_kind']),
            csvNumberField(parseIntValue(s['days_per_week']), decimals: 0),
            csvStringField(weekdays),
          ];
        })
        .toList();
    return encodeRfc4180Csv(headers, rows, includeBom: includeBom);
  }
}
