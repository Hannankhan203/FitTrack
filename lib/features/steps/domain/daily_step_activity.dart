import 'daily_steps_values.dart';
import 'step_tracking_models.dart';

/// Sensor provenance for a day's derived hourly activity breakdown.
enum DailyStepActivitySource {
  sensorCounter('sensor_counter'),
  sensorDetector('sensor_detector'),
  mixed('mixed'),
  unavailable('unavailable');

  const DailyStepActivitySource(this.id);
  final String id;

  static DailyStepActivitySource? tryFromId(Object? value) {
    if (value is! String) return null;
    for (final source in values) {
      if (source.id == value) return source;
    }
    return null;
  }
}

/// Quality / completeness classification for a day's hourly activity breakdown.
enum DailyStepActivityCompleteness {
  /// Derived from live or fine-grained events without multi-hour counter gaps.
  complete('complete'),

  /// Includes estimated counter cadence fallbacks or hour-spanning deltas.
  approximate('approximate'),

  /// Partially captured (e.g., tracking enabled mid-day or manual edits present).
  partial('partial'),

  /// No hourly sensor breakdown is available for this date.
  unavailable('unavailable');

  const DailyStepActivityCompleteness(this.id);
  final String id;

  static DailyStepActivityCompleteness? tryFromId(Object? value) {
    if (value is! String) return null;
    for (final completeness in values) {
      if (completeness.id == value) return completeness;
    }
    return null;
  }
}

/// Non-authoritative, owner-scoped hourly breakdown and estimated walking time
/// derived strictly from accepted [DailyStepAccumulator] deltas.
///
/// The authoritative daily step total always remains owned by
/// `DailyStepAccumulator` and `DailyStepRecord`.
final class DailyStepActivity {
  DailyStepActivity({
    required String ownerUserId,
    required DateTime calendarDate,
    required List<int> hourlySteps,
    required this.estimatedActiveDurationMs,
    required this.source,
    required this.completeness,
    DateTime? lastEventTimestamp,
    this.lastElapsedRealtimeMs,
    this.lastSensorKind,
    this.boutOpen = false,
    required DateTime updatedAt,
  }) : ownerUserId = stepsUuid(ownerUserId, 'owner_user_id'),
       calendarDate = stepsCalendarDate(calendarDate),
       hourlySteps = List<int>.unmodifiable(_validateHourlySteps(hourlySteps)),
       lastEventTimestamp = lastEventTimestamp?.toUtc(),
       updatedAt = updatedAt.toUtc() {
    if (estimatedActiveDurationMs < 0 ||
        estimatedActiveDurationMs > maxDailyDurationMs) {
      throw const DailyStepsValidationException('estimated_active_duration_ms');
    }
    if (lastElapsedRealtimeMs != null && lastElapsedRealtimeMs! < 0) {
      throw const DailyStepsValidationException('last_elapsed_realtime_ms');
    }
  }

  static const int currentSchemaVersion = 1;
  static const int hoursInDay = 24;
  static const int maxDailyDurationMs = 24 * 60 * 60 * 1000;

  final String ownerUserId;

  /// Date-only UTC carrier retaining local calendar components.
  final DateTime calendarDate;

  /// Always length 24 (index `0` = 12 AM–12:59 AM, index `23` = 11 PM–11:59 PM).
  final List<int> hourlySteps;

  /// Estimated cumulative active walking duration in milliseconds.
  final int estimatedActiveDurationMs;

  final DailyStepActivitySource source;
  final DailyStepActivityCompleteness completeness;
  final DateTime? lastEventTimestamp;
  final int? lastElapsedRealtimeMs;
  final StepSensorKind? lastSensorKind;
  final bool boutOpen;
  final DateTime updatedAt;

  Duration get estimatedWalkingDuration =>
      Duration(milliseconds: estimatedActiveDurationMs);

  int get totalTrackedSteps {
    var total = 0;
    for (final steps in hourlySteps) {
      total += steps;
    }
    return total;
  }

  int get peakHourlySteps {
    var peak = 0;
    for (final steps in hourlySteps) {
      if (steps > peak) peak = steps;
    }
    return peak;
  }

  bool get hasHourlyBreakdown =>
      source != DailyStepActivitySource.unavailable &&
      completeness != DailyStepActivityCompleteness.unavailable &&
      totalTrackedSteps > 0;

  factory DailyStepActivity.empty({
    required String ownerUserId,
    required DateTime calendarDate,
    required DateTime updatedAt,
  }) => DailyStepActivity(
    ownerUserId: ownerUserId,
    calendarDate: calendarDate,
    hourlySteps: List<int>.filled(hoursInDay, 0),
    estimatedActiveDurationMs: 0,
    source: DailyStepActivitySource.unavailable,
    completeness: DailyStepActivityCompleteness.unavailable,
    updatedAt: updatedAt,
  );

  DailyStepActivity copyWith({
    List<int>? hourlySteps,
    int? estimatedActiveDurationMs,
    DailyStepActivitySource? source,
    DailyStepActivityCompleteness? completeness,
    DateTime? lastEventTimestamp,
    bool clearLastEventTimestamp = false,
    int? lastElapsedRealtimeMs,
    bool clearLastElapsedRealtimeMs = false,
    StepSensorKind? lastSensorKind,
    bool clearLastSensorKind = false,
    bool? boutOpen,
    DateTime? updatedAt,
  }) => DailyStepActivity(
    ownerUserId: ownerUserId,
    calendarDate: calendarDate,
    hourlySteps: hourlySteps ?? this.hourlySteps,
    estimatedActiveDurationMs:
        estimatedActiveDurationMs ?? this.estimatedActiveDurationMs,
    source: source ?? this.source,
    completeness: completeness ?? this.completeness,
    lastEventTimestamp: clearLastEventTimestamp
        ? null
        : (lastEventTimestamp ?? this.lastEventTimestamp),
    lastElapsedRealtimeMs: clearLastElapsedRealtimeMs
        ? null
        : (lastElapsedRealtimeMs ?? this.lastElapsedRealtimeMs),
    lastSensorKind: clearLastSensorKind
        ? null
        : (lastSensorKind ?? this.lastSensorKind),
    boutOpen: boutOpen ?? this.boutOpen,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, Object?> toJson() => {
    'schema_version': currentSchemaVersion,
    'owner_user_id': ownerUserId,
    'calendar_date': formatStepsDate(calendarDate),
    'hourly_steps': hourlySteps,
    'estimated_active_duration_ms': estimatedActiveDurationMs,
    'source': source.id,
    'completeness': completeness.id,
    'last_event_timestamp': lastEventTimestamp?.toIso8601String(),
    'last_elapsed_realtime_ms': lastElapsedRealtimeMs,
    'last_sensor_kind': lastSensorKind?.id,
    'bout_open': boutOpen,
    'updated_at': updatedAt.toIso8601String(),
  };

  factory DailyStepActivity.fromJson(Map<String, dynamic> json) {
    final version = json['schema_version'];
    if (version is! int || version != currentSchemaVersion) {
      throw const DailyStepsValidationException('schema_version');
    }
    final rawHours = json['hourly_steps'];
    if (rawHours is! List<Object?> || rawHours.length != hoursInDay) {
      throw const DailyStepsValidationException('hourly_steps');
    }
    final hourly = <int>[];
    for (final value in rawHours) {
      if (value is! int || value < 0 || value > maxStepCount) {
        throw const DailyStepsValidationException('hourly_steps');
      }
      hourly.add(value);
    }
    final source = DailyStepActivitySource.tryFromId(json['source']);
    if (source == null) {
      throw const DailyStepsValidationException('source');
    }
    final completeness = DailyStepActivityCompleteness.tryFromId(
      json['completeness'],
    );
    if (completeness == null) {
      throw const DailyStepsValidationException('completeness');
    }
    final durationMs = stepsRequiredInt(json, 'estimated_active_duration_ms');
    final rawLastSensor = json['last_sensor_kind'];
    StepSensorKind? lastSensorKind;
    if (rawLastSensor != null) {
      lastSensorKind = StepSensorKind.tryFromId(rawLastSensor);
      if (lastSensorKind == null) {
        throw const DailyStepsValidationException('last_sensor_kind');
      }
    }
    final boutOpen = json['bout_open'];
    if (boutOpen is! bool) {
      throw const DailyStepsValidationException('bout_open');
    }

    return DailyStepActivity(
      ownerUserId: stepsRequiredString(json, 'owner_user_id'),
      calendarDate: parseStepsDate(json['calendar_date']),
      hourlySteps: hourly,
      estimatedActiveDurationMs: durationMs,
      source: source,
      completeness: completeness,
      lastEventTimestamp: _optionalTimestamp(json, 'last_event_timestamp'),
      lastElapsedRealtimeMs: _optionalInt(json, 'last_elapsed_realtime_ms'),
      lastSensorKind: lastSensorKind,
      boutOpen: boutOpen,
      updatedAt: stepsRequiredTimestamp(json, 'updated_at'),
    );
  }

  /// Safely decodes a persisted record and enforces ownership equality.
  static DailyStepActivity? tryFromJson(
    Object? raw, {
    required String expectedOwnerUserId,
  }) {
    if (raw is! Map<Object?, Object?>) return null;
    final map = <String, dynamic>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String) return null;
      map[key] = entry.value;
    }
    try {
      final activity = DailyStepActivity.fromJson(map);
      if (activity.ownerUserId.toLowerCase() !=
          expectedOwnerUserId.trim().toLowerCase()) {
        return null;
      }
      return activity;
    } on DailyStepsValidationException {
      return null;
    }
  }

  static List<int> _validateHourlySteps(List<int> input) {
    if (input.length != hoursInDay) {
      throw const DailyStepsValidationException('hourly_steps');
    }
    for (final count in input) {
      stepsNonNegativeCount(count, 'hourly_steps');
    }
    return input;
  }

  static int? _optionalInt(Map<String, dynamic> json, String field) {
    final value = json[field];
    if (value == null) return null;
    if (value is! int) throw DailyStepsValidationException(field);
    return value;
  }

  static DateTime? _optionalTimestamp(Map<String, dynamic> json, String field) {
    final value = json[field];
    if (value == null) return null;
    if (value is! String) throw DailyStepsValidationException(field);
    try {
      return DateTime.parse(value).toUtc();
    } on FormatException {
      throw DailyStepsValidationException(field);
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! DailyStepActivity) return false;
    if (other.ownerUserId != ownerUserId ||
        other.calendarDate != calendarDate ||
        other.estimatedActiveDurationMs != estimatedActiveDurationMs ||
        other.source != source ||
        other.completeness != completeness ||
        other.lastEventTimestamp != lastEventTimestamp ||
        other.lastElapsedRealtimeMs != lastElapsedRealtimeMs ||
        other.lastSensorKind != lastSensorKind ||
        other.boutOpen != boutOpen ||
        other.updatedAt != updatedAt) {
      return false;
    }
    for (var i = 0; i < hoursInDay; i++) {
      if (other.hourlySteps[i] != hourlySteps[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    ownerUserId,
    calendarDate,
    Object.hashAll(hourlySteps),
    estimatedActiveDurationMs,
    source,
    completeness,
    lastEventTimestamp,
    lastElapsedRealtimeMs,
    lastSensorKind,
    boutOpen,
    updatedAt,
  );
}

/// Pure-Dart estimator attributing accepted step deltas into local hourly
/// buckets and estimating active walking time without inventing inactive gaps.
abstract final class DailyStepActivityEstimator {
  /// Maximum inactivity gap allowed inside a single continuous walking bout.
  static const Duration detectorInactivityGap = Duration(seconds: 15);

  /// Conservative duration credit for the first step starting a new bout
  /// (100 steps/min = 600 ms/step) so isolated or short bouts are non-zero.
  static const int firstStepDurationMs = 600;

  /// Conservative fallback cadence when sensor intervals are missing or span
  /// long inactive gaps.
  static const double fallbackCadenceStepsPerMinute = 100.0;

  /// Plausible continuous walking cadence range for trusting observed
  /// `TYPE_STEP_COUNTER` time intervals directly.
  static const double minPlausibleStepsPerSecond = 0.8;
  static const double maxPlausibleStepsPerSecond = 3.5;

  /// Converts [steps] into milliseconds at [fallbackCadenceStepsPerMinute].
  static int cadenceEstimateMs(int steps) {
    if (steps <= 0) return 0;
    return ((steps / fallbackCadenceStepsPerMinute) * 60000.0).round();
  }

  /// Applies an accepted positive step delta from `DailyStepAccumulator` into
  /// the derived [DailyStepActivity] for the event's local calendar date/hour.
  ///
  /// Non-positive deltas (baselines, resets, reboots, duplicates, rejected
  /// readings) and unsupported sensor kinds leave the activity unchanged.
  static DailyStepActivity? applyAcceptedDelta({
    required DailyStepActivity? current,
    required String ownerUserId,
    required int addedSteps,
    required StepSensorKind sensorKind,
    required DateTime eventTimestamp,
    DateTime? firstEventTimestamp,
    int? elapsedRealtimeMs,
    DateTime? previousEventTimestamp,
    int? previousElapsedRealtimeMs,
    StepSensorKind? previousSensorKind,
    required DateTime updatedAt,
  }) {
    if (addedSteps <= 0 || sensorKind == StepSensorKind.none) {
      return current;
    }

    final localEventTime = eventTimestamp.toLocal();
    final eventDate = stepsCalendarDate(localEventTime);
    final hourIndex = localEventTime.hour.clamp(
      0,
      DailyStepActivity.hoursInDay - 1,
    );

    final sameDayCurrent =
        current != null &&
            current.ownerUserId.toLowerCase() ==
                ownerUserId.trim().toLowerCase() &&
            current.calendarDate == eventDate
        ? current
        : null;

    final baseHours = sameDayCurrent == null
        ? List<int>.filled(DailyStepActivity.hoursInDay, 0)
        : List<int>.of(sameDayCurrent.hourlySteps);
    final nextHourCount = (baseHours[hourIndex] + addedSteps).clamp(
      0,
      maxStepCount,
    );
    baseHours[hourIndex] = nextHourCount;

    final effectivePrevTimestamp =
        sameDayCurrent?.lastEventTimestamp ?? previousEventTimestamp?.toUtc();
    final effectivePrevElapsed =
        sameDayCurrent?.lastElapsedRealtimeMs ?? previousElapsedRealtimeMs;
    final effectivePrevSensor =
        sameDayCurrent?.lastSensorKind ?? previousSensorKind;

    final (
      :addedDurationMs,
      :isApproximate,
      :boutOpen,
    ) = _estimateAddedDuration(
      addedSteps: addedSteps,
      sensorKind: sensorKind,
      eventTimestampUtc: eventTimestamp.toUtc(),
      firstEventTimestampUtc: firstEventTimestamp?.toUtc(),
      elapsedRealtimeMs: elapsedRealtimeMs,
      previousEventTimestampUtc: effectivePrevTimestamp,
      previousElapsedRealtimeMs: effectivePrevElapsed,
      previousSensorKind: effectivePrevSensor,
      previousBoutOpen: sameDayCurrent?.boutOpen ?? false,
      eventDate: eventDate,
    );

    final nextDurationMs =
        ((sameDayCurrent?.estimatedActiveDurationMs ?? 0) + addedDurationMs)
            .clamp(0, DailyStepActivity.maxDailyDurationMs);

    final nextSource = _mergeSource(sameDayCurrent?.source, sensorKind);
    final nextCompleteness = _mergeCompleteness(
      sameDayCurrent?.completeness,
      isApproximate: isApproximate,
    );

    return DailyStepActivity(
      ownerUserId: ownerUserId,
      calendarDate: eventDate,
      hourlySteps: baseHours,
      estimatedActiveDurationMs: nextDurationMs,
      source: nextSource,
      completeness: nextCompleteness,
      lastEventTimestamp: eventTimestamp.toUtc(),
      lastElapsedRealtimeMs: elapsedRealtimeMs != null && elapsedRealtimeMs >= 0
          ? elapsedRealtimeMs
          : sameDayCurrent?.lastElapsedRealtimeMs,
      lastSensorKind: sensorKind,
      boutOpen: boutOpen,
      updatedAt: updatedAt.toUtc(),
    );
  }

  /// Marks an existing day's breakdown as partial (for example after a manual
  /// override was applied on top of previously tracked sensor activity).
  static DailyStepActivity markPartial(
    DailyStepActivity activity, {
    required DateTime updatedAt,
  }) {
    if (activity.completeness == DailyStepActivityCompleteness.unavailable ||
        activity.completeness == DailyStepActivityCompleteness.partial) {
      return activity;
    }
    return activity.copyWith(
      completeness: DailyStepActivityCompleteness.partial,
      boutOpen: false,
      updatedAt: updatedAt.toUtc(),
    );
  }

  static ({int addedDurationMs, bool isApproximate, bool boutOpen})
  _estimateAddedDuration({
    required int addedSteps,
    required StepSensorKind sensorKind,
    required DateTime eventTimestampUtc,
    required DateTime? firstEventTimestampUtc,
    required int? elapsedRealtimeMs,
    required DateTime? previousEventTimestampUtc,
    required int? previousElapsedRealtimeMs,
    required StepSensorKind? previousSensorKind,
    required bool previousBoutOpen,
    required DateTime eventDate,
  }) {
    final maxGapMs = detectorInactivityGap.inMilliseconds;
    final fallbackMs = cadenceEstimateMs(addedSteps);

    if (sensorKind == StepSensorKind.stepDetector) {
      final hasBucketSpan =
          firstEventTimestampUtc != null &&
          firstEventTimestampUtc.isBefore(eventTimestampUtc);

      if (hasBucketSpan) {
        final spanMs = eventTimestampUtc
            .difference(firstEventTimestampUtc)
            .inMilliseconds;
        final maxPlausibleSpanMs = maxGapMs * addedSteps;
        final effectiveSpanMs = spanMs > 0 && spanMs <= maxPlausibleSpanMs
            ? spanMs
            : fallbackMs;
        final isBucketApproximate = spanMs > maxPlausibleSpanMs;

        final gapFromPreviousMs = _positiveGapMs(
          currentEventUtc: firstEventTimestampUtc,
          previousEventUtc: previousEventTimestampUtc,
          currentElapsedMs: null,
          previousElapsedMs: null,
        );
        final continuesBout =
            previousBoutOpen &&
            previousSensorKind == StepSensorKind.stepDetector &&
            gapFromPreviousMs != null &&
            gapFromPreviousMs <= maxGapMs;

        final durationMs = continuesBout
            ? gapFromPreviousMs + effectiveSpanMs
            : effectiveSpanMs + (isBucketApproximate ? 0 : firstStepDurationMs);
        return (
          addedDurationMs: durationMs.clamp(
            0,
            DailyStepActivity.maxDailyDurationMs,
          ),
          isApproximate: isBucketApproximate,
          boutOpen: true,
        );
      }

      if (addedSteps == 1) {
        final gapMs = _positiveGapMs(
          currentEventUtc: eventTimestampUtc,
          previousEventUtc: previousEventTimestampUtc,
          currentElapsedMs: elapsedRealtimeMs,
          previousElapsedMs: previousElapsedRealtimeMs,
        );
        final continuesBout =
            previousBoutOpen &&
            previousSensorKind == StepSensorKind.stepDetector &&
            gapMs != null &&
            gapMs <= maxGapMs;

        return (
          addedDurationMs: continuesBout ? gapMs : firstStepDurationMs,
          isApproximate: false,
          boutOpen: true,
        );
      }

      return (addedDurationMs: fallbackMs, isApproximate: true, boutOpen: true);
    }

    // StepSensorKind.stepCounter
    final sameLocalDayPrev =
        previousEventTimestampUtc != null &&
        stepsCalendarDate(previousEventTimestampUtc.toLocal()) == eventDate;
    final crossesHourBoundary =
        sameLocalDayPrev &&
        previousEventTimestampUtc.toLocal().hour !=
            eventTimestampUtc.toLocal().hour;

    final observedDeltaMs =
        sameLocalDayPrev && previousSensorKind == StepSensorKind.stepCounter
        ? _positiveGapMs(
            currentEventUtc: eventTimestampUtc,
            previousEventUtc: previousEventTimestampUtc,
            currentElapsedMs: elapsedRealtimeMs,
            previousElapsedMs: previousElapsedRealtimeMs,
          )
        : null;

    if (observedDeltaMs != null && observedDeltaMs > 0) {
      final stepsPerSecond = addedSteps / (observedDeltaMs / 1000.0);
      if (stepsPerSecond >= minPlausibleStepsPerSecond &&
          stepsPerSecond <= maxPlausibleStepsPerSecond) {
        return (
          addedDurationMs: observedDeltaMs.clamp(
            0,
            DailyStepActivity.maxDailyDurationMs,
          ),
          isApproximate: crossesHourBoundary,
          boutOpen: false,
        );
      }
      if (stepsPerSecond < minPlausibleStepsPerSecond) {
        // Reading spans an inactive gap: never credit the whole elapsed gap.
        final conservativeMs = fallbackMs < observedDeltaMs
            ? fallbackMs
            : observedDeltaMs;
        return (
          addedDurationMs: conservativeMs,
          isApproximate: true,
          boutOpen: false,
        );
      }
    }

    // Missing interval, sensor mode change, or bursty batched delivery: use
    // conservative cadence estimate rather than inventing or zeroing duration.
    return (addedDurationMs: fallbackMs, isApproximate: true, boutOpen: false);
  }

  static int? _positiveGapMs({
    required DateTime currentEventUtc,
    required DateTime? previousEventUtc,
    required int? currentElapsedMs,
    required int? previousElapsedMs,
  }) {
    if (currentElapsedMs != null &&
        previousElapsedMs != null &&
        currentElapsedMs >= 0 &&
        previousElapsedMs >= 0) {
      final monotonicDelta = currentElapsedMs - previousElapsedMs;
      if (monotonicDelta >= 0) {
        return monotonicDelta;
      }
    }
    if (previousEventUtc == null) return null;
    final wallDelta = currentEventUtc
        .difference(previousEventUtc)
        .inMilliseconds;
    return wallDelta >= 0 ? wallDelta : null;
  }

  static DailyStepActivitySource _mergeSource(
    DailyStepActivitySource? existing,
    StepSensorKind incoming,
  ) {
    final incomingSource = incoming == StepSensorKind.stepDetector
        ? DailyStepActivitySource.sensorDetector
        : DailyStepActivitySource.sensorCounter;
    if (existing == null || existing == DailyStepActivitySource.unavailable) {
      return incomingSource;
    }
    if (existing == incomingSource) return existing;
    return DailyStepActivitySource.mixed;
  }

  static DailyStepActivityCompleteness _mergeCompleteness(
    DailyStepActivityCompleteness? existing, {
    required bool isApproximate,
  }) {
    if (existing == DailyStepActivityCompleteness.partial) {
      return DailyStepActivityCompleteness.partial;
    }
    if (isApproximate ||
        existing == DailyStepActivityCompleteness.approximate) {
      return DailyStepActivityCompleteness.approximate;
    }
    return DailyStepActivityCompleteness.complete;
  }
}
