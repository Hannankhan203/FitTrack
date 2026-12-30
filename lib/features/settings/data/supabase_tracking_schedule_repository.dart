import '../../progress/domain/tracking_schedule.dart';
import '../../steps/domain/daily_steps_values.dart';
import '../domain/tracking_schedule_preference.dart';
import 'tracking_schedule_gateway.dart';

/// Owner-scoped, append-only repository for effective-dated tracking schedule
/// preferences.
///
/// The authenticated session is always the source of truth for ownership and is
/// re-verified after every asynchronous database call so stale responses from
/// a previous user can never leak across auth transitions. Existing records
/// are never overwritten; duplicate `(user_id, category, effective_from)`
/// inserts return [TrackingScheduleFailureKind.conflict].
class SupabaseTrackingScheduleRepository
    implements TrackingSchedulePreferencesRepository {
  const SupabaseTrackingScheduleRepository(this._gateway);

  final TrackingScheduleGateway _gateway;

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  );

  @override
  String? get currentUserId => _validOwner(_gateway.authenticatedUserId);

  @override
  Stream<String?> get authenticatedUserChanges =>
      _gateway.authenticatedUserChanges;

  @override
  Future<TrackingScheduleResult<TrackingScheduleHistory>> loadHistory() async {
    final owner = currentUserId;
    if (owner == null) {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.unauthenticated,
      );
    }
    final result = await _capture(owner, () => _gateway.selectHistory(owner));
    if (result case TrackingScheduleFailure<List<TrackingScheduleDataRow>>(
      :final kind,
    )) {
      return TrackingScheduleFailure(kind);
    }
    final rows =
        (result as TrackingScheduleSuccess<List<TrackingScheduleDataRow>>)
            .value;
    if (rows.isEmpty) {
      return TrackingScheduleSuccess(TrackingScheduleHistory.empty());
    }
    return _decodeHistory(rows, owner);
  }

  @override
  Future<TrackingScheduleResult<TrackingScheduleEntry>> savePreference({
    required TrackingScheduleCategory category,
    required TrackingSchedule schedule,
    required DateTime effectiveFrom,
  }) async {
    final owner = currentUserId;
    if (owner == null) {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.unauthenticated,
      );
    }
    if (!category.isConfigurable) {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.invalidData,
      );
    }
    final DateTime normalizedDate;
    final Map<String, dynamic> payload;
    try {
      normalizedDate = stepsCalendarDate(effectiveFrom);
      payload = TrackingScheduleEntry.toDatabaseJson(
        category: category,
        schedule: schedule,
        effectiveFrom: normalizedDate,
      );
    } on TrackingSchedulePreferenceValidationException {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.invalidData,
      );
    } on DailyStepsValidationException {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.invalidData,
      );
    } on ArgumentError {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.invalidData,
      );
    }

    final result = await _capture(
      owner,
      () => _gateway.insertPreference(owner, payload),
    );
    if (result case TrackingScheduleFailure<TrackingScheduleDataRow>(
      :final kind,
    )) {
      return TrackingScheduleFailure(kind);
    }
    return _decodeEntry(
      (result as TrackingScheduleSuccess<TrackingScheduleDataRow>).value,
      owner,
      expectedCategory: category,
      expectedEffectiveFrom: normalizedDate,
    );
  }

  @override
  Future<TrackingScheduleResult<TrackingScheduleEntry>> clearPreference({
    required TrackingScheduleCategory category,
    required DateTime effectiveFrom,
  }) => savePreference(
    category: category,
    schedule: UnconfiguredTrackingSchedule.fromDate(effectiveFrom),
    effectiveFrom: effectiveFrom,
  );

  TrackingScheduleResult<TrackingScheduleHistory> _decodeHistory(
    List<TrackingScheduleDataRow> rows,
    String owner,
  ) {
    try {
      final entries = <TrackingScheduleEntry>[];
      final seenKeys = <String>{};
      for (final row in rows) {
        final entry = TrackingScheduleEntry.fromJson(row);
        if (!_sameUuid(entry.userId, owner)) {
          return const TrackingScheduleFailure(
            TrackingScheduleFailureKind.ownershipMismatch,
          );
        }
        final key =
            '${entry.category.storageKey}:${formatStepsDate(entry.effectiveFrom)}';
        if (!seenKeys.add(key)) {
          return const TrackingScheduleFailure(
            TrackingScheduleFailureKind.invalidData,
          );
        }
        entries.add(entry);
      }
      return TrackingScheduleSuccess(
        TrackingScheduleHistory.fromEntries(entries),
      );
    } on TrackingSchedulePreferenceValidationException {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.invalidData,
      );
    } on DailyStepsValidationException {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.invalidData,
      );
    } on FormatException {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.invalidData,
      );
    } on ArgumentError {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.invalidData,
      );
    } on TypeError {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.invalidData,
      );
    }
  }

  TrackingScheduleResult<TrackingScheduleEntry> _decodeEntry(
    TrackingScheduleDataRow row,
    String owner, {
    required TrackingScheduleCategory expectedCategory,
    required DateTime expectedEffectiveFrom,
  }) {
    try {
      final entry = TrackingScheduleEntry.fromJson(row);
      if (!_sameUuid(entry.userId, owner)) {
        return const TrackingScheduleFailure(
          TrackingScheduleFailureKind.ownershipMismatch,
        );
      }
      if (entry.category != expectedCategory ||
          entry.effectiveFrom != expectedEffectiveFrom) {
        return const TrackingScheduleFailure(
          TrackingScheduleFailureKind.invalidData,
        );
      }
      return TrackingScheduleSuccess(entry);
    } on TrackingSchedulePreferenceValidationException {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.invalidData,
      );
    } on DailyStepsValidationException {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.invalidData,
      );
    } on FormatException {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.invalidData,
      );
    } on ArgumentError {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.invalidData,
      );
    } on TypeError {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.invalidData,
      );
    }
  }

  Future<TrackingScheduleResult<T>> _capture<T>(
    String owner,
    Future<T> Function() operation,
  ) async {
    final T value;
    final bool sameOwner;
    try {
      value = await operation();
      sameOwner = _sameUuid(_gateway.authenticatedUserId, owner);
    } on TrackingScheduleGatewayException catch (error) {
      return TrackingScheduleFailure(_mapGatewayFailure(error.kind));
    } on Object {
      return TrackingScheduleFailure(
        _sameUuid(_gateway.authenticatedUserId, owner)
            ? TrackingScheduleFailureKind.unexpected
            : TrackingScheduleFailureKind.ownershipMismatch,
      );
    }
    return sameOwner
        ? TrackingScheduleSuccess(value)
        : const TrackingScheduleFailure(
            TrackingScheduleFailureKind.ownershipMismatch,
          );
  }

  TrackingScheduleFailureKind _mapGatewayFailure(
    TrackingScheduleGatewayFailureKind kind,
  ) => switch (kind) {
    TrackingScheduleGatewayFailureKind.permissionDenied =>
      TrackingScheduleFailureKind.permissionDenied,
    TrackingScheduleGatewayFailureKind.invalidData =>
      TrackingScheduleFailureKind.invalidData,
    TrackingScheduleGatewayFailureKind.conflict =>
      TrackingScheduleFailureKind.conflict,
    TrackingScheduleGatewayFailureKind.unavailable =>
      TrackingScheduleFailureKind.unavailable,
  };

  String? _validOwner(String? id) =>
      id != null && _uuidPattern.hasMatch(id) ? id : null;

  bool _sameUuid(Object? left, String right) =>
      left is String && left.toLowerCase() == right.toLowerCase();
}
