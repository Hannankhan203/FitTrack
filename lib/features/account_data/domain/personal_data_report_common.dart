import '../../workouts/data/exercise_catalog.dart';
import 'personal_data_export.dart';

enum PersonalDataExportFormat {
  zip('ZIP backup', 'Full lossless archive'),
  csv('CSV', 'Spreadsheet tables'),
  pdf('PDF report', 'Printable summary');

  const PersonalDataExportFormat(this.label, this.description);
  final String label;
  final String description;
}

enum PersonalDataReportCategory {
  workouts(
    'Workouts & sets',
    'workouts',
    [
      (
        name: 'custom_exercises',
        table: 'custom_exercises',
        ownerColumn: 'user_id',
      ),
      (
        name: 'workout_sessions',
        table: 'workout_sessions',
        ownerColumn: 'owner_user_id',
      ),
      (
        name: 'workout_session_exercises',
        table: 'workout_session_exercises',
        ownerColumn: 'owner_user_id',
      ),
      (
        name: 'workout_sets',
        table: 'workout_sets',
        ownerColumn: 'owner_user_id',
      ),
    ],
  ),
  cardio(
    'Cardio',
    'cardio',
    [
      (
        name: 'custom_exercises',
        table: 'custom_exercises',
        ownerColumn: 'user_id',
      ),
      (
        name: 'cardio_activities',
        table: 'cardio_activities',
        ownerColumn: 'owner_user_id',
      ),
    ],
  ),
  dailySteps(
    'Daily steps',
    'daily_steps',
    [
      (
        name: 'daily_step_records',
        table: 'daily_step_records',
        ownerColumn: 'owner_user_id',
      ),
      (
        name: 'daily_step_goal_history',
        table: 'daily_step_goal_history',
        ownerColumn: 'owner_user_id',
      ),
      (
        name: 'daily_step_goals',
        table: 'daily_step_goals',
        ownerColumn: 'user_id',
      ),
    ],
  ),
  nutrition(
    'Nutrition & meals',
    'nutrition',
    [
      (
        name: 'meal_entries',
        table: 'meal_entries',
        ownerColumn: 'owner_user_id',
      ),
    ],
  ),
  hydration(
    'Hydration',
    'hydration',
    [
      (
        name: 'hydration_entries',
        table: 'hydration_entries',
        ownerColumn: 'user_id',
      ),
    ],
  ),
  bodyWeight(
    'Body weight & goals',
    'body_weight',
    [
      (
        name: 'weight_records',
        table: 'weight_records',
        ownerColumn: 'owner_user_id',
      ),
      (
        name: 'weight_goals',
        table: 'weight_goals',
        ownerColumn: 'owner_user_id',
      ),
    ],
  ),
  progressPhotos(
    'Progress photo log',
    'progress_photos',
    [
      (
        name: 'progress_photos',
        table: 'progress_photos',
        ownerColumn: 'owner_user_id',
      ),
    ],
  ),
  trackingSchedules(
    'Tracking schedules',
    'tracking_schedules',
    [
      (
        name: 'tracking_schedule_preferences',
        table: 'tracking_schedule_preferences',
        ownerColumn: 'user_id',
      ),
    ],
  );

  const PersonalDataReportCategory(
    this.label,
    this.fileSlug,
    this.requiredTables,
  );

  final String label;
  final String fileSlug;
  final List<({String name, String table, String ownerColumn})> requiredTables;
}

class PersonalDataDateRange {
  PersonalDataDateRange({DateTime? startDate, DateTime? endDate})
    : startDate = startDate == null ? null : _dateOnlyUtc(startDate),
      endDate = endDate == null ? null : _dateOnlyUtc(endDate) {
    if (this.startDate != null &&
        this.endDate != null &&
        this.startDate!.isAfter(this.endDate!)) {
      throw ArgumentError('Start date cannot be after end date.');
    }
  }

  static final allTime = PersonalDataDateRange();

  final DateTime? startDate;
  final DateTime? endDate;

  bool get isUnbounded => startDate == null && endDate == null;

  bool containsDateOnly(String? raw) {
    if (isUnbounded) return true;
    final date = parseDateOnly(raw);
    if (date == null) return false;
    if (startDate != null && date.isBefore(startDate!)) return false;
    if (endDate != null && date.isAfter(endDate!)) return false;
    return true;
  }

  bool containsTimestamp(String? raw) {
    if (isUnbounded) return true;
    final date = parseTimestampAsUtcDateOnly(raw);
    if (date == null) return false;
    if (startDate != null && date.isBefore(startDate!)) return false;
    if (endDate != null && date.isAfter(endDate!)) return false;
    return true;
  }

  String describe() {
    if (startDate == null && endDate == null) return 'All recorded dates';
    if (startDate != null && endDate != null) {
      return '${formatDateOnly(startDate!)} to ${formatDateOnly(endDate!)}';
    }
    if (startDate != null) return 'From ${formatDateOnly(startDate!)}';
    return 'Up to ${formatDateOnly(endDate!)}';
  }

  String get fileSlug {
    if (startDate == null && endDate == null) return 'all_dates';
    final from = startDate == null ? 'start' : formatDateOnly(startDate!);
    final to = endDate == null ? 'latest' : formatDateOnly(endDate!);
    return '${from}_to_$to';
  }

  static DateTime _dateOnlyUtc(DateTime value) {
    final utc = value.toUtc();
    return DateTime.utc(utc.year, utc.month, utc.day);
  }
}

class PersonalDataFormattedExport {
  const PersonalDataFormattedExport({
    required this.bytes,
    required this.filename,
    required this.mimeType,
    required this.title,
    required this.isComplete,
    required this.unavailableCategories,
    this.truncatedSections = const [],
  });

  final List<int> bytes;
  final String filename;
  final String mimeType;
  final String title;
  final bool isComplete;
  final List<String> unavailableCategories;
  final List<String> truncatedSections;
}

class FetchedPersonalDataTables {
  const FetchedPersonalDataTables({
    required this.rowsByTable,
    required this.unavailableTables,
  });

  final Map<String, List<Map<String, dynamic>>> rowsByTable;
  final Set<String> unavailableTables;
}

Future<FetchedPersonalDataTables> fetchOwnedTablesForReport({
  required PersonalDataExportGateway gateway,
  required String expectedUserId,
  required Iterable<PersonalDataReportCategory> categories,
  PersonalDataExportCancellation? cancellation,
  void Function(int completed, int total)? onProgress,
  int pageSize = 500,
}) async {
  final userId = gateway.currentUserId;
  if (userId == null || userId != expectedUserId) {
    throw const PersonalDataIdentityChanged();
  }
  final revision = gateway.identityRevision;

  void guard() {
    if (cancellation?.isCancelled ?? false) {
      throw const PersonalDataExportCancelled();
    }
    if (gateway.currentUserId != expectedUserId ||
        gateway.identityRevision != revision) {
      throw const PersonalDataIdentityChanged();
    }
  }

  final uniqueTables =
      <String, ({String name, String table, String ownerColumn})>{};
  for (final category in categories) {
    for (final spec in category.requiredTables) {
      uniqueTables.putIfAbsent(spec.name, () => spec);
    }
  }

  final rowsByTable = <String, List<Map<String, dynamic>>>{};
  final unavailableTables = <String>{};
  final tableList = uniqueTables.values.toList(growable: false);

  for (var index = 0; index < tableList.length; index++) {
    final spec = tableList[index];
    guard();
    try {
      final rows = <Map<String, dynamic>>[];
      var offset = 0;
      while (true) {
        final page = await gateway.listOwnedRows(
          table: spec.table,
          ownerColumn: spec.ownerColumn,
          ownerId: expectedUserId,
          offset: offset,
          limit: pageSize,
        );
        guard();
        for (final row in page) {
          rows.add(Map<String, dynamic>.from(row));
        }
        if (page.length < pageSize) break;
        offset += page.length;
      }
      rowsByTable[spec.name] = rows;
    } on PersonalDataIdentityChanged {
      rethrow;
    } on PersonalDataExportCancelled {
      rethrow;
    } on AssertionError {
      rethrow;
    } on Object {
      unavailableTables.add(spec.name);
    }
    onProgress?.call(index + 1, tableList.length);
  }

  guard();
  return FetchedPersonalDataTables(
    rowsByTable: rowsByTable,
    unavailableTables: unavailableTables,
  );
}

Map<String, String> buildBuiltInExerciseNameIndex() {
  final map = <String, String>{};
  for (final exercise in ExerciseCatalog.builtInExercises) {
    map[exercise.id] = exercise.name;
  }
  return map;
}

Map<String, String> buildCustomExerciseNameIndex(
  List<Map<String, dynamic>>? customExercises,
) {
  final map = <String, String>{};
  if (customExercises == null) return map;
  for (final row in customExercises) {
    final id = row['id']?.toString();
    final name = row['name']?.toString().trim();
    if (id != null && id.isNotEmpty && name != null && name.isNotEmpty) {
      map[id] = name;
    }
  }
  return map;
}

String resolveExerciseDisplayName({
  required String? exerciseId,
  required String? exerciseSource,
  required Map<String, String> builtInNames,
  required Map<String, String> customNames,
  String? snapshot,
}) {
  final trimmedSnapshot = snapshot?.trim();
  if (trimmedSnapshot != null && trimmedSnapshot.isNotEmpty) {
    return trimmedSnapshot;
  }
  if (exerciseId == null || exerciseId.trim().isEmpty) {
    return 'Unknown exercise';
  }
  if (exerciseSource == 'custom') {
    return customNames[exerciseId] ?? 'Custom exercise (deleted or unavailable)';
  }
  return builtInNames[exerciseId] ??
      customNames[exerciseId] ??
      exerciseId.replaceAll('_', ' ');
}

int? resolveDailyStepGoalForDate({
  required String? recordDate,
  required List<Map<String, dynamic>> goalHistory,
  required List<Map<String, dynamic>> currentGoals,
}) {
  final targetDate = parseDateOnly(recordDate);
  if (targetDate != null && goalHistory.isNotEmpty) {
    DateTime? bestDate;
    int? bestTarget;
    for (final row in goalHistory) {
      final effDate = parseDateOnly(row['effective_date']?.toString());
      final goal = parseIntValue(row['daily_target']);
      if (effDate == null || goal == null) continue;
      if (effDate.isAfter(targetDate)) continue;
      if (bestDate == null || effDate.isAfter(bestDate)) {
        bestDate = effDate;
        bestTarget = goal;
      }
    }
    if (bestTarget != null) return bestTarget;
  }
  if (currentGoals.isNotEmpty) {
    return parseIntValue(currentGoals.first['daily_target']);
  }
  return null;
}

DateTime? parseDateOnly(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(trimmed);
  if (match == null) return null;
  final year = int.tryParse(match.group(1)!);
  final month = int.tryParse(match.group(2)!);
  final day = int.tryParse(match.group(3)!);
  if (year == null || month == null || day == null) return null;
  final dt = DateTime.utc(year, month, day);
  if (dt.year != year || dt.month != month || dt.day != day) return null;
  return dt;
}

DateTime? parseTimestampAsUtcDateOnly(String? raw) {
  if (raw == null) return null;
  final parsed = DateTime.tryParse(raw.trim());
  if (parsed == null) return null;
  final utc = parsed.toUtc();
  return DateTime.utc(utc.year, utc.month, utc.day);
}

String formatDateOnly(DateTime value) {
  final y = value.year.toString().padLeft(4, '0');
  final m = value.month.toString().padLeft(2, '0');
  final d = value.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

String formatUtcTimestamp(String? raw) {
  if (raw == null || raw.trim().isEmpty) return '';
  final parsed = DateTime.tryParse(raw.trim());
  if (parsed == null) return raw.trim();
  return parsed.toUtc().toIso8601String();
}

double? parseFiniteDouble(Object? raw) {
  if (raw == null) return null;
  double? value;
  if (raw is num) {
    value = raw.toDouble();
  } else if (raw is String) {
    value = double.tryParse(raw.trim());
  }
  if (value == null || !value.isFinite) return null;
  return value;
}

int? parseIntValue(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.isFinite ? raw.toInt() : null;
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

bool parseBoolValue(Object? raw) {
  if (raw is bool) return raw;
  if (raw is String) return raw.toLowerCase() == 'true';
  return false;
}

String formatNumberCell(num? value, {int decimals = 2}) {
  if (value == null) return '';
  final d = value.toDouble();
  if (!d.isFinite) return '';
  if (d == d.roundToDouble() && decimals > 0) {
    return d.round().toString();
  }
  final fixed = d.toStringAsFixed(decimals);
  return fixed.replaceFirst(RegExp(r'\.?0+$'), '');
}

String csvStringField(Object? value) {
  if (value == null) return '';
  final text = value.toString();
  if (text.isEmpty) return '';
  final first = text[0];
  if (first == '=' ||
      first == '+' ||
      first == '-' ||
      first == '@' ||
      first == '\t' ||
      first == '\r') {
    return "'$text";
  }
  return text;
}

String csvNumberField(num? value, {int decimals = 2}) {
  if (value == null) return '';
  if (value is int) return value.toString();
  return formatNumberCell(value, decimals: decimals);
}
