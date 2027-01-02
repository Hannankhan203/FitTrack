import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/storage/owner_scoped_json_cache.dart';
import '../domain/exercise.dart';
import '../domain/workout_models.dart';

/// Indicates whether a resolved rest duration came from a template/session
/// override or the exercise's saved default.
enum RestDurationSource { templateOverride, exerciseDefault }

/// Resolved rest configuration for a single exercise in an active session.
@immutable
class ResolvedRestTarget {
  const ResolvedRestTarget({
    required this.seconds,
    required this.source,
  });

  final int seconds;
  final RestDurationSource source;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ResolvedRestTarget &&
          other.seconds == seconds &&
          other.source == source;

  @override
  int get hashCode => Object.hash(seconds, source);
}

/// Resolves the auto-start rest duration for an active workout exercise.
///
/// Precedence:
/// 1. Cardio exercises never auto-start a rest countdown (`null`).
/// 2. Session/template override (`sessionExercise.targetRestSeconds`).
/// 3. Exercise saved default (`catalogExercise?.defaultRestSeconds`).
/// 4. `null` when no rest duration is configured.
ResolvedRestTarget? resolveRestDurationForSessionExercise({
  required WorkoutSessionExercise sessionExercise,
  required Exercise? catalogExercise,
}) {
  if (catalogExercise != null && catalogExercise.type == ExerciseType.cardio) {
    return null;
  }
  final overrideSeconds = sessionExercise.targetRestSeconds;
  if (overrideSeconds != null) {
    return ResolvedRestTarget(
      seconds: overrideSeconds,
      source: RestDurationSource.templateOverride,
    );
  }
  final defaultSeconds = catalogExercise?.defaultRestSeconds;
  if (defaultSeconds != null) {
    return ResolvedRestTarget(
      seconds: defaultSeconds,
      source: RestDurationSource.exerciseDefault,
    );
  }
  return null;
}

/// Formats a remaining countdown in `M:SS` tabular format (e.g. `1:30`, `0:05`).
String formatRestCountdown(int totalSeconds) {
  final clamped = totalSeconds < 0 ? 0 : totalSeconds;
  final minutes = clamped ~/ 60;
  final seconds = clamped % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// Formats a compact human-readable rest duration (e.g. `90s` -> `1m 30s`).
String formatRestDurationCompact(int seconds) {
  final clamped = seconds < 0 ? 0 : seconds;
  final minutes = clamped ~/ 60;
  final remSeconds = clamped % 60;
  if (minutes == 0) return '${remSeconds}s';
  if (remSeconds == 0) return '${minutes}m';
  return '${minutes}m ${remSeconds}s';
}

enum ActiveRestTimerStatus { idle, running, paused, completed }

@immutable
class ActiveRestTimerState {
  const ActiveRestTimerState({
    required this.status,
    this.sessionExerciseId,
    this.exerciseName,
    this.configuredDurationSeconds = 0,
    this.targetDurationSeconds = 0,
    this.durationSource,
    this.remainingMilliseconds = 0,
    this.endAtUtc,
    this.isTemporarilyAdjusted = false,
  });

  const ActiveRestTimerState.idle()
    : status = ActiveRestTimerStatus.idle,
      sessionExerciseId = null,
      exerciseName = null,
      configuredDurationSeconds = 0,
      targetDurationSeconds = 0,
      durationSource = null,
      remainingMilliseconds = 0,
      endAtUtc = null,
      isTemporarilyAdjusted = false;

  final ActiveRestTimerStatus status;
  final String? sessionExerciseId;
  final String? exerciseName;

  /// Original resolved duration (override or exercise default) used by Reset.
  final int configuredDurationSeconds;

  /// Effective countdown duration for the current rest period, including any
  /// temporary in-session adjustments.
  final int targetDurationSeconds;

  final RestDurationSource? durationSource;
  final int remainingMilliseconds;
  final DateTime? endAtUtc;
  final bool isTemporarilyAdjusted;

  bool get isIdle => status == ActiveRestTimerStatus.idle;
  bool get isVisible => status != ActiveRestTimerStatus.idle;
  bool get isRunning => status == ActiveRestTimerStatus.running;
  bool get isPaused => status == ActiveRestTimerStatus.paused;
  bool get isCompleted => status == ActiveRestTimerStatus.completed;

  int get remainingSeconds {
    if (remainingMilliseconds <= 0) return 0;
    return (remainingMilliseconds + 999) ~/ 1000;
  }

  double get progress {
    if (status == ActiveRestTimerStatus.completed) return 1.0;
    if (targetDurationSeconds <= 0) return 0.0;
    final totalMs = targetDurationSeconds * 1000;
    final elapsedMs = (totalMs - remainingMilliseconds).clamp(0, totalMs);
    return elapsedMs / totalMs;
  }
}

/// Persisted snapshot of an active workout rest countdown, strictly scoped to
/// both `ownerUserId` and `sessionId` so countdowns never leak across accounts
/// or across workout sessions.
class LocalActiveRestTimerStore {
  LocalActiveRestTimerStore({
    LocalJsonKeyValueStore? store,
    DateTime Function()? nowUtc,
  }) : _store = store ?? SharedPreferencesJsonKeyValueStore(),
       _nowUtc = nowUtc ?? _defaultNowUtc;

  static const int schemaVersion = 1;
  static const String _keyPrefix = 'fittrack.workouts.active_rest_timer.v1.';

  /// Maximum staleness after a running countdown has already expired before
  /// restore drops it silently instead of showing an old "Rest complete" banner.
  static const Duration maxExpiredRestoreWindow = Duration(minutes: 10);

  final LocalJsonKeyValueStore _store;
  final DateTime Function() _nowUtc;

  Future<ActiveRestTimerState?> readForSession({
    required String ownerUserId,
    required String sessionId,
  }) async {
    final canonicalOwner = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    final canonicalSession = OwnerScopedJsonCache.canonicalOwnerId(sessionId);
    if (canonicalOwner == null || canonicalSession == null) return null;

    final envelope = await OwnerScopedJsonCache.readEnvelope(
      store: _store,
      key: _key(canonicalOwner),
      ownerUserId: canonicalOwner,
      schemaVersion: schemaVersion,
    );
    if (envelope == null) return null;

    final payload = envelope.payload;
    final storedSession = payload['session_id'];
    if (storedSession is! String ||
        OwnerScopedJsonCache.canonicalOwnerId(storedSession) !=
            canonicalSession) {
      return null;
    }

    final rawStatus = payload['status'];
    final rawExerciseId = payload['session_exercise_id'];
    final rawExerciseName = payload['exercise_name'];
    final rawConfigured = payload['configured_duration_seconds'];
    final rawTarget = payload['target_duration_seconds'];
    final rawSource = payload['duration_source'];
    final rawAdjusted = payload['temporarily_adjusted'];

    if (rawStatus is! String ||
        rawExerciseId is! String ||
        rawExerciseId.trim().isEmpty ||
        rawExerciseName is! String ||
        rawExerciseName.trim().isEmpty ||
        rawConfigured is! int ||
        rawConfigured < WorkoutSessionExercise.minTargetRestSeconds ||
        rawConfigured > WorkoutSessionExercise.maxTargetRestSeconds ||
        rawTarget is! int ||
        rawTarget < 1 ||
        rawTarget > ActiveRestTimerController.maxAdjustedSeconds ||
        rawAdjusted is! bool) {
      return null;
    }

    final RestDurationSource? source = switch (rawSource) {
      'template_override' => RestDurationSource.templateOverride,
      'exercise_default' => RestDurationSource.exerciseDefault,
      null => null,
      _ => null,
    };
    if (rawSource != null && source == null) return null;

    final now = _nowUtc();
    if (rawStatus == 'running') {
      final rawEndAt = payload['end_at_utc'];
      if (rawEndAt is! String) return null;
      final endAt = DateTime.tryParse(rawEndAt)?.toUtc();
      if (endAt == null) return null;
      final remainingMs = endAt.difference(now).inMilliseconds;
      if (remainingMs <= 0) {
        if (now.difference(endAt) > maxExpiredRestoreWindow) {
          await clear(ownerUserId: canonicalOwner);
          return null;
        }
        await clear(ownerUserId: canonicalOwner);
        return ActiveRestTimerState(
          status: ActiveRestTimerStatus.completed,
          sessionExerciseId: rawExerciseId,
          exerciseName: rawExerciseName,
          configuredDurationSeconds: rawConfigured,
          targetDurationSeconds: rawTarget,
          durationSource: source,
          remainingMilliseconds: 0,
          isTemporarilyAdjusted: rawAdjusted,
        );
      }
      return ActiveRestTimerState(
        status: ActiveRestTimerStatus.running,
        sessionExerciseId: rawExerciseId,
        exerciseName: rawExerciseName,
        configuredDurationSeconds: rawConfigured,
        targetDurationSeconds: rawTarget,
        durationSource: source,
        remainingMilliseconds: remainingMs,
        endAtUtc: endAt,
        isTemporarilyAdjusted: rawAdjusted,
      );
    }

    if (rawStatus == 'paused') {
      final rawRemaining = payload['remaining_ms'];
      if (rawRemaining is! int || rawRemaining <= 0) return null;
      final clampedRemaining = rawRemaining.clamp(
        1,
        ActiveRestTimerController.maxAdjustedSeconds * 1000,
      );
      return ActiveRestTimerState(
        status: ActiveRestTimerStatus.paused,
        sessionExerciseId: rawExerciseId,
        exerciseName: rawExerciseName,
        configuredDurationSeconds: rawConfigured,
        targetDurationSeconds: rawTarget,
        durationSource: source,
        remainingMilliseconds: clampedRemaining,
        isTemporarilyAdjusted: rawAdjusted,
      );
    }

    return null;
  }

  Future<void> writeForSession({
    required String ownerUserId,
    required String sessionId,
    required ActiveRestTimerState state,
  }) async {
    final canonicalOwner = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    final canonicalSession = OwnerScopedJsonCache.canonicalOwnerId(sessionId);
    if (canonicalOwner == null || canonicalSession == null) return;

    if (!state.isRunning && !state.isPaused) {
      await clear(ownerUserId: canonicalOwner);
      return;
    }

    final payload = <String, Object?>{
      'session_id': canonicalSession,
      'session_exercise_id': state.sessionExerciseId,
      'exercise_name': state.exerciseName,
      'status': state.isRunning ? 'running' : 'paused',
      'configured_duration_seconds': state.configuredDurationSeconds,
      'target_duration_seconds': state.targetDurationSeconds,
      'duration_source': switch (state.durationSource) {
        RestDurationSource.templateOverride => 'template_override',
        RestDurationSource.exerciseDefault => 'exercise_default',
        null => null,
      },
      'end_at_utc': state.endAtUtc?.toUtc().toIso8601String(),
      'remaining_ms': state.remainingMilliseconds,
      'temporarily_adjusted': state.isTemporarilyAdjusted,
    };

    await OwnerScopedJsonCache.writeEnvelope(
      store: _store,
      key: _key(canonicalOwner),
      ownerUserId: canonicalOwner,
      schemaVersion: schemaVersion,
      cachedAt: _nowUtc(),
      payload: payload,
    );
  }

  Future<void> clear({required String ownerUserId}) async {
    final canonicalOwner = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    if (canonicalOwner == null) return;
    await OwnerScopedJsonCache.removeKey(
      store: _store,
      key: _key(canonicalOwner),
    );
  }

  static String _key(String canonicalOwner) => '$_keyPrefix$canonicalOwner';

  static DateTime _defaultNowUtc() => DateTime.now().toUtc();
}

/// Wall-clock active-workout rest countdown controller.
///
/// Computes remaining time from UTC timestamps rather than decrementing a
/// counter on periodic callbacks, ensuring accuracy across UI frame jitter and
/// app background/foreground transitions. Independent from the workout's
/// elapsed stopwatch.
class ActiveRestTimerController extends ChangeNotifier {
  ActiveRestTimerController({
    required this.ownerUserId,
    required this.sessionId,
    DateTime Function()? nowUtc,
    LocalActiveRestTimerStore? store,
  }) : _nowUtc = nowUtc ?? _defaultNowUtc,
       _store = store;

  /// Bounds for temporary in-session adjustments without mutating saved defaults.
  static const int minAdjustedSeconds = 5;
  static const int maxAdjustedSeconds = 900;
  static const int defaultStepSeconds = 15;

  final String ownerUserId;
  final String sessionId;
  final DateTime Function() _nowUtc;
  final LocalActiveRestTimerStore? _store;

  ActiveRestTimerState _state = const ActiveRestTimerState.idle();
  Timer? _uiTicker;
  String? _lastCompletedSetEventKey;
  bool _disposed = false;

  ActiveRestTimerState get state => _state;

  /// Restores a previously persisted active countdown for this exact
  /// `(ownerUserId, sessionId)` pair, if any.
  Future<void> restore() async {
    final store = _store;
    if (store == null || _disposed) return;
    final restored = await store.readForSession(
      ownerUserId: ownerUserId,
      sessionId: sessionId,
    );
    if (_disposed || restored == null) return;
    // Do not clobber a countdown that already started while restore was in flight.
    if (!_state.isIdle) return;
    _state = restored;
    if (_state.isRunning) {
      _startUiTicker();
    }
    notifyListeners();
  }

  /// Automatically starts a rest countdown for a newly completed set when the
  /// exercise has a resolved rest duration.
  ///
  /// - No-op for cardio exercises or exercises without a configured rest duration.
  /// - Deduplicates repeated triggers with the same [setEventKey].
  /// - Replaces any existing active countdown so only one timer runs per session.
  /// - Never mutates any set or exercise record.
  bool startForCompletedSet({
    required WorkoutSessionExercise sessionExercise,
    required Exercise? catalogExercise,
    required String exerciseName,
    required String setEventKey,
  }) {
    if (_disposed) return false;
    if (setEventKey.isNotEmpty && setEventKey == _lastCompletedSetEventKey) {
      return false;
    }
    final resolved = resolveRestDurationForSessionExercise(
      sessionExercise: sessionExercise,
      catalogExercise: catalogExercise,
    );
    if (resolved == null) {
      return false;
    }

    _lastCompletedSetEventKey = setEventKey;
    final now = _nowUtc();
    final durationMs = resolved.seconds * 1000;
    final endAt = now.add(Duration(milliseconds: durationMs));

    _stopUiTicker();
    _state = ActiveRestTimerState(
      status: ActiveRestTimerStatus.running,
      sessionExerciseId: sessionExercise.id,
      exerciseName: exerciseName,
      configuredDurationSeconds: resolved.seconds,
      targetDurationSeconds: resolved.seconds,
      durationSource: resolved.source,
      remainingMilliseconds: durationMs,
      endAtUtc: endAt,
      isTemporarilyAdjusted: false,
    );
    _startUiTicker();
    _persistAsync();
    notifyListeners();
    return true;
  }

  /// Pauses a running countdown while preserving exact remaining wall-clock time.
  void pause() {
    if (_disposed || !_state.isRunning || _state.endAtUtc == null) return;
    final remainingMs = _state.endAtUtc!.difference(_nowUtc()).inMilliseconds;
    _stopUiTicker();
    if (remainingMs <= 0) {
      _complete();
      return;
    }
    _state = ActiveRestTimerState(
      status: ActiveRestTimerStatus.paused,
      sessionExerciseId: _state.sessionExerciseId,
      exerciseName: _state.exerciseName,
      configuredDurationSeconds: _state.configuredDurationSeconds,
      targetDurationSeconds: _state.targetDurationSeconds,
      durationSource: _state.durationSource,
      remainingMilliseconds: remainingMs,
      endAtUtc: null,
      isTemporarilyAdjusted: _state.isTemporarilyAdjusted,
    );
    _persistAsync();
    notifyListeners();
  }

  /// Resumes a paused countdown using its remaining time from the current clock.
  void resume() {
    if (_disposed || !_state.isPaused) return;
    if (_state.remainingMilliseconds <= 0) {
      _complete();
      return;
    }
    final endAt = _nowUtc().add(
      Duration(milliseconds: _state.remainingMilliseconds),
    );
    _state = ActiveRestTimerState(
      status: ActiveRestTimerStatus.running,
      sessionExerciseId: _state.sessionExerciseId,
      exerciseName: _state.exerciseName,
      configuredDurationSeconds: _state.configuredDurationSeconds,
      targetDurationSeconds: _state.targetDurationSeconds,
      durationSource: _state.durationSource,
      remainingMilliseconds: _state.remainingMilliseconds,
      endAtUtc: endAt,
      isTemporarilyAdjusted: _state.isTemporarilyAdjusted,
    );
    _startUiTicker();
    _persistAsync();
    notifyListeners();
  }

  /// Skips or dismisses the current countdown without altering any set/history data.
  void skip() {
    if (_disposed || _state.isIdle) return;
    _stopUiTicker();
    _state = const ActiveRestTimerState.idle();
    _clearPersistedAsync();
    notifyListeners();
  }

  /// Resets the countdown to the exercise's original resolved duration
  /// (discarding any temporary adjustment) and starts counting down immediately.
  void reset() {
    if (_disposed || _state.isIdle || _state.configuredDurationSeconds <= 0) {
      return;
    }
    final durationSeconds = _state.configuredDurationSeconds;
    final durationMs = durationSeconds * 1000;
    final endAt = _nowUtc().add(Duration(milliseconds: durationMs));
    _stopUiTicker();
    _state = ActiveRestTimerState(
      status: ActiveRestTimerStatus.running,
      sessionExerciseId: _state.sessionExerciseId,
      exerciseName: _state.exerciseName,
      configuredDurationSeconds: durationSeconds,
      targetDurationSeconds: durationSeconds,
      durationSource: _state.durationSource,
      remainingMilliseconds: durationMs,
      endAtUtc: endAt,
      isTemporarilyAdjusted: false,
    );
    _startUiTicker();
    _persistAsync();
    notifyListeners();
  }

  /// Temporarily adjusts the active countdown by [deltaSeconds] (positive or
  /// negative) without modifying the exercise's saved default or template
  /// override.
  void adjustSeconds(int deltaSeconds) {
    if (_disposed || _state.isIdle || deltaSeconds == 0) return;

    final maxMs = maxAdjustedSeconds * 1000;
    if (_state.isRunning && _state.endAtUtc != null) {
      final now = _nowUtc();
      final currentRemainingMs = _state.endAtUtc!
          .difference(now)
          .inMilliseconds;
      final nextRemainingMs = (currentRemainingMs + deltaSeconds * 1000).clamp(
        0,
        maxMs,
      );
      if (nextRemainingMs <= 0) {
        _stopUiTicker();
        _complete();
        return;
      }
      final nextRemainingSeconds = (nextRemainingMs + 999) ~/ 1000;
      final rawTarget = (_state.targetDurationSeconds + deltaSeconds).clamp(
        minAdjustedSeconds,
        maxAdjustedSeconds,
      );
      final nextTarget = rawTarget < nextRemainingSeconds
          ? nextRemainingSeconds
          : rawTarget;
      final endAt = now.add(Duration(milliseconds: nextRemainingMs));
      _state = ActiveRestTimerState(
        status: ActiveRestTimerStatus.running,
        sessionExerciseId: _state.sessionExerciseId,
        exerciseName: _state.exerciseName,
        configuredDurationSeconds: _state.configuredDurationSeconds,
        targetDurationSeconds: nextTarget,
        durationSource: _state.durationSource,
        remainingMilliseconds: nextRemainingMs,
        endAtUtc: endAt,
        isTemporarilyAdjusted: true,
      );
      _persistAsync();
      notifyListeners();
      return;
    }

    if (_state.isPaused) {
      final nextRemainingMs =
          (_state.remainingMilliseconds + deltaSeconds * 1000).clamp(0, maxMs);
      if (nextRemainingMs <= 0) {
        _complete();
        return;
      }
      final nextRemainingSeconds = (nextRemainingMs + 999) ~/ 1000;
      final rawTarget = (_state.targetDurationSeconds + deltaSeconds).clamp(
        minAdjustedSeconds,
        maxAdjustedSeconds,
      );
      final nextTarget = rawTarget < nextRemainingSeconds
          ? nextRemainingSeconds
          : rawTarget;
      _state = ActiveRestTimerState(
        status: ActiveRestTimerStatus.paused,
        sessionExerciseId: _state.sessionExerciseId,
        exerciseName: _state.exerciseName,
        configuredDurationSeconds: _state.configuredDurationSeconds,
        targetDurationSeconds: nextTarget,
        durationSource: _state.durationSource,
        remainingMilliseconds: nextRemainingMs,
        endAtUtc: null,
        isTemporarilyAdjusted: true,
      );
      _persistAsync();
      notifyListeners();
      return;
    }

    if (_state.isCompleted && deltaSeconds > 0) {
      final nextSeconds = deltaSeconds.clamp(
        minAdjustedSeconds,
        maxAdjustedSeconds,
      );
      final nextMs = nextSeconds * 1000;
      final endAt = _nowUtc().add(Duration(milliseconds: nextMs));
      _state = ActiveRestTimerState(
        status: ActiveRestTimerStatus.running,
        sessionExerciseId: _state.sessionExerciseId,
        exerciseName: _state.exerciseName,
        configuredDurationSeconds: _state.configuredDurationSeconds,
        targetDurationSeconds: nextSeconds,
        durationSource: _state.durationSource,
        remainingMilliseconds: nextMs,
        endAtUtc: endAt,
        isTemporarilyAdjusted: true,
      );
      _startUiTicker();
      _persistAsync();
      notifyListeners();
    }
  }

  /// Reconciles the running countdown against the current wall-clock time.
  /// Called on periodic UI refreshes and app foreground resume.
  void reconcileNow() {
    if (_disposed || !_state.isRunning || _state.endAtUtc == null) return;
    final remainingMs = _state.endAtUtc!.difference(_nowUtc()).inMilliseconds;
    if (remainingMs <= 0) {
      _stopUiTicker();
      _complete();
      return;
    }
    final previousSeconds = _state.remainingSeconds;
    final nextState = ActiveRestTimerState(
      status: ActiveRestTimerStatus.running,
      sessionExerciseId: _state.sessionExerciseId,
      exerciseName: _state.exerciseName,
      configuredDurationSeconds: _state.configuredDurationSeconds,
      targetDurationSeconds: _state.targetDurationSeconds,
      durationSource: _state.durationSource,
      remainingMilliseconds: remainingMs,
      endAtUtc: _state.endAtUtc,
      isTemporarilyAdjusted: _state.isTemporarilyAdjusted,
    );
    _state = nextState;
    if (nextState.remainingSeconds != previousSeconds) {
      notifyListeners();
    }
  }

  /// Stops and clears the countdown if its associated exercise was removed from
  /// the active workout session.
  void handleExerciseRemoved(String sessionExerciseId) {
    if (_disposed || _state.isIdle) return;
    if (_state.sessionExerciseId == sessionExerciseId) {
      skip();
    }
  }

  /// Clears both in-memory and persisted countdown state when the workout
  /// session is completed or abandoned so nothing leaks into future sessions.
  Future<void> clearForSessionEnd() async {
    _stopUiTicker();
    final wasVisible = !_state.isIdle;
    _state = const ActiveRestTimerState.idle();
    _lastCompletedSetEventKey = null;
    if (!_disposed && wasVisible) {
      notifyListeners();
    }
    if (_store != null) {
      await _store.clear(ownerUserId: ownerUserId);
    }
  }

  void _complete() {
    _state = ActiveRestTimerState(
      status: ActiveRestTimerStatus.completed,
      sessionExerciseId: _state.sessionExerciseId,
      exerciseName: _state.exerciseName,
      configuredDurationSeconds: _state.configuredDurationSeconds,
      targetDurationSeconds: _state.targetDurationSeconds,
      durationSource: _state.durationSource,
      remainingMilliseconds: 0,
      endAtUtc: null,
      isTemporarilyAdjusted: _state.isTemporarilyAdjusted,
    );
    _clearPersistedAsync();
    notifyListeners();
  }

  void _startUiTicker() {
    _stopUiTicker();
    _uiTicker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => reconcileNow(),
    );
  }

  void _stopUiTicker() {
    _uiTicker?.cancel();
    _uiTicker = null;
  }

  void _persistAsync() {
    final store = _store;
    if (store == null) return;
    unawaited(
      store.writeForSession(
        ownerUserId: ownerUserId,
        sessionId: sessionId,
        state: _state,
      ),
    );
  }

  void _clearPersistedAsync() {
    final store = _store;
    if (store == null) return;
    unawaited(store.clear(ownerUserId: ownerUserId));
  }

  @override
  void dispose() {
    _disposed = true;
    _stopUiTicker();
    super.dispose();
  }

  static DateTime _defaultNowUtc() => DateTime.now().toUtc();
}
