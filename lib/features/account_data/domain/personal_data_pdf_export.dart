import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'personal_data_export.dart';
import 'personal_data_report_common.dart';

/// Generates a paginated PDF personal fitness report using built-in Base-14
/// Helvetica fonts (`pw.Font.helvetica()` / `pw.Font.helveticaBold()`).
///
/// Variable TTF assets bundled for the Flutter UI (`Inter-Variable.ttf` and
/// `PlusJakartaSans-Variable.ttf`) are not supported across weight axes by
/// `package:pdf`'s `pw.Font.ttf()`. Non-Latin scripts would require bundled
/// static TTF font files.
class PersonalDataPdfExportService {
  const PersonalDataPdfExportService(
    this._gateway, {
    this.maxRowsPerSection = defaultMaxRowsPerSection,
  });

  static const defaultMaxRowsPerSection = 250;

  final PersonalDataExportGateway _gateway;
  final int maxRowsPerSection;

  Future<PersonalDataFormattedExport> export(
    String expectedUserId, {
    required Set<PersonalDataReportCategory> categories,
    PersonalDataDateRange? dateRange,
    PersonalDataExportCancellation? cancellation,
    void Function(int completed, int total)? onProgress,
  }) async {
    if (categories.isEmpty) {
      throw ArgumentError('Select at least one category to include.');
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
    final truncatedSections = <String>[];
    final builtInNames = buildBuiltInExerciseNameIndex();
    final customNames = buildCustomExerciseNameIndex(
      fetched.rowsByTable['custom_exercises'],
    );
    final generatedAtUtc = DateTime.now().toUtc().toIso8601String();
    final displayName = _gateway.accountDisplayName?.trim();

    final summaryRows = <List<String>>[];
    final sectionWidgets = <pw.Widget>[];

    for (final category in orderedCategories) {
      final isUnavailable = _isCategoryUnavailable(
        category,
        fetched.unavailableTables,
      );
      if (isUnavailable) {
        unavailable.add(category.label);
        sectionWidgets.add(
          _buildUnavailableSection(category.label),
        );
        continue;
      }

      final built = _buildSection(
        category: category,
        rowsByTable: fetched.rowsByTable,
        range: range,
        builtInNames: builtInNames,
        customNames: customNames,
      );
      summaryRows.addAll(built.summaryRows);
      if (built.truncated) {
        truncatedSections.add(category.label);
      }
      sectionWidgets.add(
        _buildRecordedSection(
          title: category.label,
          headers: built.headers,
          rows: built.rows,
          totalRowCount: built.totalRowCount,
          truncated: built.truncated,
          note: built.note,
        ),
      );
    }

    final baseFont = pw.Font.helvetica();
    final boldFont = pw.Font.helveticaBold();
    final document = pw.Document(
      title: 'FitTrack Personal Fitness Report',
      author: 'FitTrack',
      theme: pw.ThemeData.withFont(base: baseFont, bold: boldFont),
    );

    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        header: (context) => context.pageNumber == 1
            ? pw.SizedBox.shrink()
            : pw.Container(
                margin: const pw.EdgeInsets.only(bottom: 10),
                padding: const pw.EdgeInsets.only(bottom: 4),
                decoration: const pw.BoxDecoration(
                  border: pw.Border(
                    bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
                  ),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      'FitTrack Personal Fitness Report',
                      style: const pw.TextStyle(
                        fontSize: 8,
                        color: PdfColors.grey700,
                      ),
                    ),
                    pw.Text(
                      _pdfSafeText(range.describe()),
                      style: const pw.TextStyle(
                        fontSize: 8,
                        color: PdfColors.grey700,
                      ),
                    ),
                  ],
                ),
              ),
        footer: (context) => pw.Container(
          margin: const pw.EdgeInsets.only(top: 10),
          padding: const pw.EdgeInsets.only(top: 4),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              top: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Private report - no account IDs, Storage paths, or photo binaries included',
                style: const pw.TextStyle(
                  fontSize: 7.5,
                  color: PdfColors.grey600,
                ),
              ),
              pw.Text(
                'Page ${context.pageNumber} of ${context.pagesCount}',
                style: const pw.TextStyle(
                  fontSize: 7.5,
                  color: PdfColors.grey600,
                ),
              ),
            ],
          ),
        ),
        build: (context) => [
          pw.Container(
            padding: const pw.EdgeInsets.only(bottom: 14),
            margin: const pw.EdgeInsets.only(bottom: 14),
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                bottom: pw.BorderSide(color: PdfColors.blueGrey800, width: 1.5),
              ),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'FitTrack Personal Fitness Report',
                  style: pw.TextStyle(
                    fontSize: 20,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.blueGrey900,
                  ),
                ),
                pw.SizedBox(height: 6),
                if (displayName != null && displayName.isNotEmpty)
                  pw.Text(
                    'Account: ${_pdfSafeText(displayName)}',
                    style: const pw.TextStyle(fontSize: 10),
                  ),
                pw.Text(
                  'Date range: ${_pdfSafeText(range.describe())}',
                  style: const pw.TextStyle(fontSize: 10),
                ),
                pw.Text(
                  'Generated (UTC): $generatedAtUtc',
                  style: const pw.TextStyle(
                    fontSize: 9,
                    color: PdfColors.grey700,
                  ),
                ),
                pw.SizedBox(height: 6),
                pw.Text(
                  'Categories: ${_pdfSafeText(orderedCategories.map((c) => c.label).join(', '))}',
                  style: const pw.TextStyle(
                    fontSize: 9,
                    color: PdfColors.grey700,
                  ),
                ),
              ],
            ),
          ),
          pw.Text(
            'Calculated Summaries',
            style: pw.TextStyle(
              fontSize: 14,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.blueGrey900,
            ),
          ),
          pw.SizedBox(height: 3),
          pw.Text(
            'Derived strictly from recorded entries inside the selected date range. No missing values are estimated.',
            style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 6),
          if (summaryRows.isEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 12),
              child: pw.Text(
                'No summary metrics available for the selected categories and date range.',
                style: const pw.TextStyle(
                  fontSize: 9.5,
                  color: PdfColors.grey700,
                ),
              ),
            )
          else ...[
            pw.TableHelper.fromTextArray(
              headers: const ['Category', 'Metric', 'Calculated Value'],
              data: summaryRows
                  .map((r) => r.map(_pdfSafeText).toList())
                  .toList(),
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.blueGrey800,
              ),
              cellStyle: const pw.TextStyle(fontSize: 8.5),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 4,
              ),
              oddRowDecoration: const pw.BoxDecoration(
                color: PdfColors.grey100,
              ),
            ),
            pw.SizedBox(height: 16),
          ],
          pw.Text(
            'Recorded Data',
            style: pw.TextStyle(
              fontSize: 14,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.blueGrey900,
            ),
          ),
          pw.SizedBox(height: 3),
          pw.Text(
            'Stored account entries with explicit measurement units. Historical names and snapshots are preserved as recorded.',
            style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 10),
          ...sectionWidgets,
        ],
      ),
    );

    final bytes = await document.save();
    return PersonalDataFormattedExport(
      bytes: bytes,
      filename: 'fittrack-report-${range.fileSlug}.pdf',
      mimeType: 'application/pdf',
      title: 'FitTrack personal fitness report',
      isComplete: unavailable.isEmpty && truncatedSections.isEmpty,
      unavailableCategories: List.unmodifiable(unavailable),
      truncatedSections: List.unmodifiable(truncatedSections),
    );
  }

  bool _isCategoryUnavailable(
    PersonalDataReportCategory category,
    Set<String> unavailableTables,
  ) => switch (category) {
    PersonalDataReportCategory.workouts =>
      unavailableTables.contains('workout_sessions') ||
          unavailableTables.contains('workout_session_exercises') ||
          unavailableTables.contains('workout_sets'),
    PersonalDataReportCategory.cardio =>
      unavailableTables.contains('cardio_activities'),
    PersonalDataReportCategory.dailySteps =>
      unavailableTables.contains('daily_step_records'),
    PersonalDataReportCategory.nutrition =>
      unavailableTables.contains('meal_entries'),
    PersonalDataReportCategory.hydration =>
      unavailableTables.contains('hydration_entries'),
    PersonalDataReportCategory.bodyWeight =>
      unavailableTables.contains('weight_records') &&
          unavailableTables.contains('weight_goals'),
    PersonalDataReportCategory.progressPhotos =>
      unavailableTables.contains('progress_photos'),
    PersonalDataReportCategory.trackingSchedules =>
      unavailableTables.contains('tracking_schedule_preferences'),
  };

  pw.Widget _buildUnavailableSection(String title) => pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 14),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          _pdfSafeText(title),
          style: pw.TextStyle(
            fontSize: 11,
            fontWeight: pw.FontWeight.bold,
            color: PdfColors.blueGrey900,
          ),
        ),
        pw.SizedBox(height: 3),
        pw.Text(
          'Unavailable during export. This category could not be loaded and must not be treated as empty.',
          style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.red800),
        ),
      ],
    ),
  );

  pw.Widget _buildRecordedSection({
    required String title,
    required List<String> headers,
    required List<List<String>> rows,
    required int totalRowCount,
    required bool truncated,
    String? note,
  }) => pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 16),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          _pdfSafeText('$title ($totalRowCount recorded)'),
          style: pw.TextStyle(
            fontSize: 11,
            fontWeight: pw.FontWeight.bold,
            color: PdfColors.blueGrey900,
          ),
        ),
        if (note != null) ...[
          pw.SizedBox(height: 2),
          pw.Text(
            _pdfSafeText(note),
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
          ),
        ],
        pw.SizedBox(height: 4),
        if (rows.isEmpty)
          pw.Text(
            'No recorded entries in the selected date range.',
            style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
          )
        else ...[
          pw.TableHelper.fromTextArray(
            headers: headers.map(_pdfSafeText).toList(),
            data: rows.map((r) => r.map(_pdfSafeText).toList()).toList(),
            headerStyle: pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColors.blueGrey700,
            ),
            cellStyle: const pw.TextStyle(fontSize: 7.5),
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 3,
            ),
            oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
          ),
          if (truncated) ...[
            pw.SizedBox(height: 4),
            pw.Text(
              'Showing first ${rows.length} of $totalRowCount rows to keep PDF generation reliable. Export CSV or ZIP for the complete dataset.',
              style: const pw.TextStyle(
                fontSize: 7.5,
                color: PdfColors.orange900,
              ),
            ),
          ],
        ],
      ],
    ),
  );

  _PdfSectionData _buildSection({
    required PersonalDataReportCategory category,
    required Map<String, List<Map<String, dynamic>>> rowsByTable,
    required PersonalDataDateRange range,
    required Map<String, String> builtInNames,
    required Map<String, String> customNames,
  }) => switch (category) {
    PersonalDataReportCategory.workouts => _buildWorkoutsSection(
      rowsByTable['workout_sessions'] ?? const [],
      rowsByTable['workout_session_exercises'] ?? const [],
      rowsByTable['workout_sets'] ?? const [],
      range,
      builtInNames,
      customNames,
    ),
    PersonalDataReportCategory.cardio => _buildCardioSection(
      rowsByTable['cardio_activities'] ?? const [],
      range,
      builtInNames,
      customNames,
    ),
    PersonalDataReportCategory.dailySteps => _buildDailyStepsSection(
      rowsByTable['daily_step_records'] ?? const [],
      rowsByTable['daily_step_goal_history'] ?? const [],
      rowsByTable['daily_step_goals'] ?? const [],
      range,
    ),
    PersonalDataReportCategory.nutrition => _buildNutritionSection(
      rowsByTable['meal_entries'] ?? const [],
      range,
    ),
    PersonalDataReportCategory.hydration => _buildHydrationSection(
      rowsByTable['hydration_entries'] ?? const [],
      range,
    ),
    PersonalDataReportCategory.bodyWeight => _buildBodyWeightSection(
      rowsByTable['weight_records'] ?? const [],
      rowsByTable['weight_goals'] ?? const [],
      range,
    ),
    PersonalDataReportCategory.progressPhotos => _buildProgressPhotosSection(
      rowsByTable['progress_photos'] ?? const [],
      range,
    ),
    PersonalDataReportCategory.trackingSchedules => _buildSchedulesSection(
      rowsByTable['tracking_schedule_preferences'] ?? const [],
      range,
    ),
  };

  _PdfSectionData _buildWorkoutsSection(
    List<Map<String, dynamic>> sessions,
    List<Map<String, dynamic>> sessionExercises,
    List<Map<String, dynamic>> sets,
    PersonalDataDateRange range,
    Map<String, String> builtInNames,
    Map<String, String> customNames,
  ) {
    final filteredSessions = sessions
        .where((s) => range.containsTimestamp(s['started_at']?.toString()))
        .toList()
      ..sort(
        (a, b) => (a['started_at']?.toString() ?? '').compareTo(
          b['started_at']?.toString() ?? '',
        ),
      );
    final sessionIds = filteredSessions
        .map((s) => s['id']?.toString())
        .whereType<String>()
        .toSet();
    final exercisesBySession = <String, List<Map<String, dynamic>>>{};
    final exIdsInRange = <String>{};
    for (final ex in sessionExercises) {
      final sid = ex['session_id']?.toString();
      if (sid == null || !sessionIds.contains(sid)) continue;
      exercisesBySession.putIfAbsent(sid, () => []).add(ex);
      final id = ex['id']?.toString();
      if (id != null) exIdsInRange.add(id);
    }
    var completedSets = 0;
    final setsByEx = <String, List<Map<String, dynamic>>>{};
    for (final setRow in sets) {
      final exId = setRow['session_exercise_id']?.toString();
      if (exId == null || !exIdsInRange.contains(exId)) continue;
      setsByEx.putIfAbsent(exId, () => []).add(setRow);
      if (parseBoolValue(setRow['is_completed'])) completedSets++;
    }

    final summaryRows = <List<String>>[];
    if (filteredSessions.isNotEmpty) {
      final completedWorkouts = filteredSessions
          .where((s) => s['status']?.toString() == 'completed')
          .length;
      summaryRows.add([
        'Workouts',
        'Total workouts (completed)',
        '${filteredSessions.length} ($completedWorkouts)',
      ]);
      summaryRows.add(['Workouts', 'Completed sets', '$completedSets']);
    }

    final tableRows = <List<String>>[];
    for (final s in filteredSessions) {
      final sid = s['id']?.toString();
      final exList = sid == null
          ? const <Map<String, dynamic>>[]
          : (exercisesBySession[sid] ?? const <Map<String, dynamic>>[]);
      var sessionCompletedSets = 0;
      for (final ex in exList) {
        final exId = ex['id']?.toString();
        if (exId == null) continue;
        for (final setRow in setsByEx[exId] ?? const []) {
          if (parseBoolValue(setRow['is_completed'])) sessionCompletedSets++;
        }
      }
      final exerciseLabel = exList.isEmpty
          ? '-'
          : exList
                .take(4)
                .map(
                  (e) => resolveExerciseDisplayName(
                    exerciseId: e['exercise_id']?.toString(),
                    exerciseSource: e['exercise_source']?.toString(),
                    builtInNames: builtInNames,
                    customNames: customNames,
                  ),
                )
                .join(', ') +
              (exList.length > 4 ? ' (+${exList.length - 4})' : '');
      final durSec = parseIntValue(s['recorded_duration_seconds']);
      tableRows.add([
        (s['started_at']?.toString() ?? '').split('T').first,
        s['workout_name']?.toString() ?? '',
        s['status']?.toString() ?? '',
        durSec == null ? '-' : formatNumberCell(durSec / 60.0, decimals: 1),
        '$sessionCompletedSets',
        exerciseLabel,
      ]);
    }
    return _capSection(
      headers: const [
        'Date',
        'Workout',
        'Status',
        'Duration (min)',
        'Completed Sets',
        'Exercises',
      ],
      rows: tableRows,
      summaryRows: summaryRows,
    );
  }

  _PdfSectionData _buildCardioSection(
    List<Map<String, dynamic>> activities,
    PersonalDataDateRange range,
    Map<String, String> builtInNames,
    Map<String, String> customNames,
  ) {
    final filtered = activities
        .where((a) => range.containsTimestamp(a['activity_at']?.toString()))
        .toList()
      ..sort(
        (a, b) => (a['activity_at']?.toString() ?? '').compareTo(
          b['activity_at']?.toString() ?? '',
        ),
      );
    var totalSeconds = 0;
    var totalDistanceKm = 0.0;
    var hasDistance = false;
    var totalCalories = 0;
    var hasCalories = false;
    for (final a in filtered) {
      totalSeconds += parseIntValue(a['duration_seconds']) ?? 0;
      final d = parseFiniteDouble(a['distance_km']);
      if (d != null) {
        totalDistanceKm += d;
        hasDistance = true;
      }
      final c = parseIntValue(a['calories_burned_kcal']);
      if (c != null) {
        totalCalories += c;
        hasCalories = true;
      }
    }
    final summaryRows = <List<String>>[];
    if (filtered.isNotEmpty) {
      summaryRows.add(['Cardio', 'Activities logged', '${filtered.length}']);
      summaryRows.add([
        'Cardio',
        'Total duration (min)',
        formatNumberCell(totalSeconds / 60.0, decimals: 1),
      ]);
      if (hasDistance) {
        summaryRows.add([
          'Cardio',
          'Total distance (km)',
          formatNumberCell(totalDistanceKm, decimals: 2),
        ]);
      }
      if (hasCalories) {
        summaryRows.add(['Cardio', 'Total calories (kcal)', '$totalCalories']);
      }
    }

    final tableRows = filtered
        .map(
          (a) => [
            (a['activity_at']?.toString() ?? '').split('T').first,
            a['title']?.toString() ?? '',
            a['exercise_id'] == null && a['exercise_name_snapshot'] == null
                ? (a['activity_type_id']?.toString() ?? '')
                : resolveExerciseDisplayName(
                    exerciseId: a['exercise_id']?.toString(),
                    exerciseSource: a['exercise_source']?.toString(),
                    builtInNames: builtInNames,
                    customNames: customNames,
                    snapshot: a['exercise_name_snapshot']?.toString(),
                  ),
            formatNumberCell(
              (parseIntValue(a['duration_seconds']) ?? 0) / 60.0,
              decimals: 1,
            ),
            formatNumberCell(parseFiniteDouble(a['distance_km'])),
            parseIntValue(a['calories_burned_kcal'])?.toString() ?? '-',
          ],
        )
        .toList();

    return _capSection(
      headers: const [
        'Date',
        'Title',
        'Exercise / Type',
        'Duration (min)',
        'Distance (km)',
        'Calories (kcal)',
      ],
      rows: tableRows,
      summaryRows: summaryRows,
    );
  }

  _PdfSectionData _buildDailyStepsSection(
    List<Map<String, dynamic>> records,
    List<Map<String, dynamic>> goalHistory,
    List<Map<String, dynamic>> currentGoals,
    PersonalDataDateRange range,
  ) {
    final filtered = records
        .where((r) => range.containsDateOnly(r['record_date']?.toString()))
        .toList()
      ..sort(
        (a, b) => (a['record_date']?.toString() ?? '').compareTo(
          b['record_date']?.toString() ?? '',
        ),
      );
    var totalSteps = 0;
    for (final r in filtered) {
      totalSteps += parseIntValue(r['step_count']) ?? 0;
    }
    final summaryRows = <List<String>>[];
    if (filtered.isNotEmpty) {
      summaryRows.add(['Daily steps', 'Days recorded', '${filtered.length}']);
      summaryRows.add([
        'Daily steps',
        'Average daily steps',
        formatNumberCell(totalSteps / filtered.length, decimals: 0),
      ]);
      summaryRows.add(['Daily steps', 'Total steps', '$totalSteps']);
    }

    final tableRows = filtered
        .map(
          (r) => [
            r['record_date']?.toString() ?? '',
            parseIntValue(r['step_count'])?.toString() ?? '0',
            resolveDailyStepGoalForDate(
                  recordDate: r['record_date']?.toString(),
                  goalHistory: goalHistory,
                  currentGoals: currentGoals,
                )?.toString() ??
                '-',
            r['recording_source']?.toString() ?? '',
          ],
        )
        .toList();

    return _capSection(
      headers: const [
        'Date',
        'Steps',
        'Active Goal (steps)',
        'Source',
      ],
      rows: tableRows,
      summaryRows: summaryRows,
    );
  }

  _PdfSectionData _buildNutritionSection(
    List<Map<String, dynamic>> entries,
    PersonalDataDateRange range,
  ) {
    final filtered = entries
        .where((e) => range.containsDateOnly(e['calendar_date']?.toString()))
        .toList()
      ..sort(
        (a, b) => (a['calendar_date']?.toString() ?? '').compareTo(
          b['calendar_date']?.toString() ?? '',
        ),
      );
    final uniqueDates = <String>{};
    var totalKcal = 0.0;
    var totalProtein = 0.0;
    var totalCarbs = 0.0;
    var totalFat = 0.0;
    for (final e in filtered) {
      final date = e['calendar_date']?.toString();
      if (date != null && date.isNotEmpty) uniqueDates.add(date);
      totalKcal += parseFiniteDouble(e['calories_kcal']) ?? 0;
      totalProtein += parseFiniteDouble(e['protein_g']) ?? 0;
      totalCarbs += parseFiniteDouble(e['carbohydrates_g']) ?? 0;
      totalFat += parseFiniteDouble(e['fat_g']) ?? 0;
    }
    final summaryRows = <List<String>>[];
    if (filtered.isNotEmpty) {
      final dayCount = uniqueDates.isEmpty ? 1 : uniqueDates.length;
      summaryRows.add([
        'Nutrition',
        'Meals logged (days)',
        '${filtered.length} ($dayCount)',
      ]);
      summaryRows.add([
        'Nutrition',
        'Avg daily calories (kcal)',
        formatNumberCell(totalKcal / dayCount, decimals: 0),
      ]);
      summaryRows.add([
        'Nutrition',
        'Avg daily P / C / F (g)',
        '${formatNumberCell(totalProtein / dayCount, decimals: 1)} / '
            '${formatNumberCell(totalCarbs / dayCount, decimals: 1)} / '
            '${formatNumberCell(totalFat / dayCount, decimals: 1)}',
      ]);
    }
    final tableRows = filtered
        .map(
          (e) => [
            e['calendar_date']?.toString() ?? '',
            e['meal_type']?.toString() ?? '',
            e['food_name_snapshot']?.toString() ?? '',
            formatNumberCell(parseFiniteDouble(e['quantity_grams']), decimals: 0),
            formatNumberCell(parseFiniteDouble(e['calories_kcal']), decimals: 0),
            formatNumberCell(parseFiniteDouble(e['protein_g']), decimals: 1),
            formatNumberCell(parseFiniteDouble(e['carbohydrates_g']), decimals: 1),
            formatNumberCell(parseFiniteDouble(e['fat_g']), decimals: 1),
          ],
        )
        .toList();

    return _capSection(
      headers: const [
        'Date',
        'Meal',
        'Food',
        'Qty (g)',
        'kcal',
        'Protein (g)',
        'Carbs (g)',
        'Fat (g)',
      ],
      rows: tableRows,
      summaryRows: summaryRows,
    );
  }

  _PdfSectionData _buildHydrationSection(
    List<Map<String, dynamic>> entries,
    PersonalDataDateRange range,
  ) {
    final filtered = entries
        .where((e) => range.containsDateOnly(e['consumed_date']?.toString()))
        .toList()
      ..sort(
        (a, b) => (a['consumed_at']?.toString() ?? '').compareTo(
          b['consumed_at']?.toString() ?? '',
        ),
      );
    final uniqueDates = <String>{};
    var totalMl = 0;
    for (final e in filtered) {
      final date = e['consumed_date']?.toString();
      if (date != null && date.isNotEmpty) uniqueDates.add(date);
      totalMl += parseIntValue(e['amount_ml']) ?? 0;
    }
    final summaryRows = <List<String>>[];
    if (filtered.isNotEmpty) {
      final dayCount = uniqueDates.isEmpty ? 1 : uniqueDates.length;
      summaryRows.add([
        'Hydration',
        'Entries logged (days)',
        '${filtered.length} ($dayCount)',
      ]);
      summaryRows.add(['Hydration', 'Total intake (ml)', '$totalMl']);
      summaryRows.add([
        'Hydration',
        'Avg daily intake (ml)',
        formatNumberCell(totalMl / dayCount, decimals: 0),
      ]);
    }
    final tableRows = filtered
        .map(
          (e) => [
            e['consumed_date']?.toString() ?? '',
            formatUtcTimestamp(e['consumed_at']?.toString()),
            parseIntValue(e['amount_ml'])?.toString() ?? '0',
          ],
        )
        .toList();

    return _capSection(
      headers: const ['Date', 'Consumed At (UTC)', 'Amount (ml)'],
      rows: tableRows,
      summaryRows: summaryRows,
    );
  }

  _PdfSectionData _buildBodyWeightSection(
    List<Map<String, dynamic>> records,
    List<Map<String, dynamic>> goals,
    PersonalDataDateRange range,
  ) {
    final filteredRecords = records
        .where((r) => range.containsDateOnly(r['measured_on']?.toString()))
        .toList()
      ..sort(
        (a, b) => (a['measured_on']?.toString() ?? '').compareTo(
          b['measured_on']?.toString() ?? '',
        ),
      );
    final filteredGoals = goals
        .where((g) => range.containsDateOnly(g['goal_created_on']?.toString()))
        .toList()
      ..sort(
        (a, b) => (a['goal_created_on']?.toString() ?? '').compareTo(
          b['goal_created_on']?.toString() ?? '',
        ),
      );
    final summaryRows = <List<String>>[];
    if (filteredRecords.isNotEmpty) {
      final first = parseFiniteDouble(filteredRecords.first['weight_kg']);
      final last = parseFiniteDouble(filteredRecords.last['weight_kg']);
      summaryRows.add([
        'Body weight',
        'Readings recorded',
        '${filteredRecords.length}',
      ]);
      if (last != null) {
        summaryRows.add([
          'Body weight',
          'Latest weight (kg)',
          formatNumberCell(last, decimals: 2),
        ]);
      }
      if (first != null && last != null && filteredRecords.length >= 2) {
        final delta = last - first;
        final sign = delta > 0 ? '+' : '';
        summaryRows.add([
          'Body weight',
          'Weight change (kg)',
          '$sign${formatNumberCell(delta, decimals: 2)}',
        ]);
      }
    }
    if (filteredGoals.isNotEmpty) {
      final target = parseFiniteDouble(filteredGoals.last['target_weight_kg']);
      if (target != null) {
        summaryRows.add([
          'Body weight',
          'Latest target weight (kg)',
          formatNumberCell(target, decimals: 2),
        ]);
      }
    }

    final tableRows = <List<String>>[
      for (final r in filteredRecords)
        [
          'Reading',
          r['measured_on']?.toString() ?? '',
          formatNumberCell(parseFiniteDouble(r['weight_kg']), decimals: 2),
          '-',
        ],
      for (final g in filteredGoals)
        [
          'Goal',
          g['goal_created_on']?.toString() ?? '',
          formatNumberCell(
            parseFiniteDouble(g['starting_weight_kg']),
            decimals: 2,
          ),
          formatNumberCell(
            parseFiniteDouble(g['target_weight_kg']),
            decimals: 2,
          ),
        ],
    ]..sort((a, b) => a[1].compareTo(b[1]));

    return _capSection(
      headers: const [
        'Type',
        'Date',
        'Weight / Start (kg)',
        'Target (kg)',
      ],
      rows: tableRows,
      summaryRows: summaryRows,
    );
  }

  _PdfSectionData _buildProgressPhotosSection(
    List<Map<String, dynamic>> photos,
    PersonalDataDateRange range,
  ) {
    final filtered = photos
        .where((p) => range.containsDateOnly(p['capture_date']?.toString()))
        .toList()
      ..sort(
        (a, b) => (a['capture_date']?.toString() ?? '').compareTo(
          b['capture_date']?.toString() ?? '',
        ),
      );
    final summaryRows = <List<String>>[];
    if (filtered.isNotEmpty) {
      summaryRows.add([
        'Progress photos',
        'Photos logged (metadata only)',
        '${filtered.length}',
      ]);
    }
    final tableRows = filtered
        .map(
          (p) => [
            p['capture_date']?.toString() ?? '',
            p['mime_type']?.toString() ?? '',
            parseIntValue(p['file_size_bytes'])?.toString() ?? '-',
            (p['image_width'] != null && p['image_height'] != null)
                ? '${p['image_width']} x ${p['image_height']}'
                : '-',
            p['note']?.toString() ?? '',
          ],
        )
        .toList();
    return _capSection(
      headers: const [
        'Capture Date',
        'MIME Type',
        'Size (bytes)',
        'Dimensions (px)',
        'Note',
      ],
      rows: tableRows,
      summaryRows: summaryRows,
      note: 'Image binaries, Storage paths, and URLs are omitted from PDF reports.',
    );
  }

  _PdfSectionData _buildSchedulesSection(
    List<Map<String, dynamic>> schedules,
    PersonalDataDateRange range,
  ) {
    final filtered = schedules
        .where((s) => range.containsDateOnly(s['effective_from']?.toString()))
        .toList()
      ..sort(
        (a, b) => (a['effective_from']?.toString() ?? '').compareTo(
          b['effective_from']?.toString() ?? '',
        ),
      );
    final tableRows = filtered
        .map((s) {
          final rawDays = s['weekdays'];
          final days = rawDays is List ? rawDays.join(', ') : '';
          return [
            s['effective_from']?.toString() ?? '',
            s['category']?.toString() ?? '',
            s['schedule_kind']?.toString() ?? '',
            parseIntValue(s['days_per_week'])?.toString() ?? '-',
            days,
          ];
        })
        .toList();
    return _capSection(
      headers: const [
        'Effective From',
        'Category',
        'Kind',
        'Days/Week',
        'ISO Weekdays',
      ],
      rows: tableRows,
      summaryRows: const [],
    );
  }

  _PdfSectionData _capSection({
    required List<String> headers,
    required List<List<String>> rows,
    required List<List<String>> summaryRows,
    String? note,
  }) {
    final total = rows.length;
    final truncated = total > maxRowsPerSection;
    final capped = truncated ? rows.sublist(0, maxRowsPerSection) : rows;
    return _PdfSectionData(
      headers: headers,
      rows: capped,
      totalRowCount: total,
      truncated: truncated,
      summaryRows: summaryRows,
      note: note,
    );
  }
}

class _PdfSectionData {
  const _PdfSectionData({
    required this.headers,
    required this.rows,
    required this.totalRowCount,
    required this.truncated,
    required this.summaryRows,
    this.note,
  });

  final List<String> headers;
  final List<List<String>> rows;
  final int totalRowCount;
  final bool truncated;
  final List<List<String>> summaryRows;
  final String? note;
}

String _pdfSafeText(String value) {
  final replaced = value
      .replaceAll('\u2013', '-')
      .replaceAll('\u2014', '--')
      .replaceAll('\u2026', '...')
      .replaceAll('\u2022', '*')
      .replaceAll('\u2018', "'")
      .replaceAll('\u2019', "'")
      .replaceAll('\u201C', '"')
      .replaceAll('\u201D', '"')
      .replaceAll('\u00A0', ' ');
  final buffer = StringBuffer();
  for (final rune in replaced.runes) {
    if (rune == 0x09 || rune == 0x0A || rune == 0x0D) {
      buffer.write(' ');
    } else if (rune >= 0x20 && rune <= 0xFF) {
      buffer.writeCharCode(rune);
    } else {
      buffer.write('?');
    }
  }
  return buffer.toString();
}
