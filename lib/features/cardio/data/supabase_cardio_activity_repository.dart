import '../../workouts/data/exercise_repository.dart';
import '../../workouts/domain/exercise.dart';
import '../../workouts/domain/exercise_repository.dart';
import '../../workouts/domain/workout_models.dart';
import '../domain/cardio_activity.dart';
import '../domain/cardio_activity_repository.dart';
import '../domain/cardio_analytics.dart';
import 'cardio_activity_gateway.dart';

/// Supabase cardio persistence. User identity is taken from the gateway's
/// current auth session, never from a caller or activity draft.
class SupabaseCardioActivityRepository implements CardioActivityRepository {
  const SupabaseCardioActivityRepository(
    this._gateway, {
    ExerciseRepository? exercises,
  }) : _exercises = exercises ?? const LocalExerciseRepository();
  final CardioActivityGateway _gateway;
  final ExerciseRepository _exercises;

  String? get _userId {
    final id = _gateway.authenticatedUserId;
    return id != null && _isUuid(id) ? id : null;
  }

  @override
  Future<CardioResult<CardioActivity>> create(CardioActivityDraft draft) async {
    final userId = _userId;
    if (userId == null) return _failure(CardioFailureKind.unauthenticated);
    final referenceFailure = _validateReference(
      draft.exerciseReference,
      userId,
    );
    if (referenceFailure != null) return _failure(referenceFailure);
    final raw = await _capture(
      userId,
      () => _gateway.insertOwned(userId, draft.toDatabaseJson()),
    );
    if (raw case CardioFailure<CardioDataRow>(:final kind)) {
      return _failure(kind);
    }
    try {
      return CardioSuccess(
        _decode((raw as CardioSuccess<CardioDataRow>).value, userId),
      );
    } catch (_) {
      return _failure(CardioFailureKind.invalidData);
    }
  }

  @override
  Future<CardioResult<CardioActivity?>> get(String id) async {
    final userId = _userId;
    if (userId == null) return _failure(CardioFailureKind.unauthenticated);
    if (!_isUuid(id)) return _failure(CardioFailureKind.invalidData);
    final raw = await _capture(userId, () => _gateway.selectOwned(userId, id));
    if (raw case CardioFailure<CardioDataRow?>(:final kind)) {
      return _failure(kind);
    }
    final row = (raw as CardioSuccess<CardioDataRow?>).value;
    if (row == null) return const CardioSuccess(null);
    try {
      return CardioSuccess(_decode(row, userId));
    } catch (_) {
      return _failure(CardioFailureKind.invalidData);
    }
  }

  @override
  Future<CardioResult<CardioActivity>> update(
    String id,
    CardioActivityDraft draft,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(CardioFailureKind.unauthenticated);
    if (!_isUuid(id)) return _failure(CardioFailureKind.invalidData);
    final referenceFailure = _validateReference(
      draft.exerciseReference,
      userId,
    );
    if (referenceFailure != null) return _failure(referenceFailure);
    final raw = await _capture(
      userId,
      () => _gateway.updateOwned(userId, id, draft.toDatabaseJson()),
    );
    if (raw case CardioFailure<CardioDataRow?>(:final kind)) {
      return _failure(kind);
    }
    final row = (raw as CardioSuccess<CardioDataRow?>).value;
    if (row == null) return _failure(CardioFailureKind.notFound);
    try {
      final activity = _decode(row, userId);
      if (activity.id != id) return _failure(CardioFailureKind.invalidData);
      return CardioSuccess(activity);
    } catch (_) {
      return _failure(CardioFailureKind.invalidData);
    }
  }

  @override
  Future<CardioResult<void>> delete(String id) async {
    final userId = _userId;
    if (userId == null) return _failure(CardioFailureKind.unauthenticated);
    if (!_isUuid(id)) return _failure(CardioFailureKind.invalidData);
    final raw = await _capture(userId, () => _gateway.deleteOwned(userId, id));
    if (raw case CardioFailure<bool>(:final kind)) return _failure(kind);
    return (raw as CardioSuccess<bool>).value
        ? const CardioSuccess(null)
        : _failure(CardioFailureKind.notFound);
  }

  @override
  Future<CardioResult<CardioAnalytics>> analytics({
    DateTime? from,
    DateTime? through,
  }) async {
    final userId = _userId;
    if (userId == null) return _failure(CardioFailureKind.unauthenticated);
    if (from != null && through != null && !from.isBefore(through)) {
      return _failure(CardioFailureKind.invalidData);
    }
    final raw = await _capture(
      userId,
      () => _gateway.aggregateOwned(
        userId,
        from: from?.toUtc(),
        through: through?.toUtc(),
      ),
    );
    if (raw case CardioFailure<CardioDataRow>(:final kind)) {
      return _failure(kind);
    }
    try {
      return CardioSuccess(
        CardioAnalytics.fromJson((raw as CardioSuccess<CardioDataRow>).value),
      );
    } catch (_) {
      return _failure(CardioFailureKind.invalidData);
    }
  }

  @override
  Future<CardioResult<List<CardioActivity>>> list({
    CardioActivityType? activityType,
    DateTime? from,
    DateTime? through,
    CardioActivity? before,
    int limit = 20,
  }) async {
    final userId = _userId;
    if (userId == null) return _failure(CardioFailureKind.unauthenticated);
    if (limit < 1 ||
        limit > 100 ||
        (from != null && through != null && !from.isBefore(through)) ||
        (before != null &&
            (!_sameUuid(before.ownerUserId, userId) ||
                !_isUuid(before.id)))) {
      return _failure(
        before != null && !_sameUuid(before.ownerUserId, userId)
            ? CardioFailureKind.ownershipMismatch
            : CardioFailureKind.invalidData,
      );
    }
    final raw = await _capture(
      userId,
      () => _gateway.selectPage(
        userId,
        activityType: activityType,
        from: from?.toUtc(),
        through: through?.toUtc(),
        before: before?.activityAt,
        beforeId: before?.id,
        limit: limit,
      ),
    );
    if (raw case CardioFailure<List<CardioDataRow>>(:final kind)) {
      return _failure(kind);
    }
    try {
      final rows = (raw as CardioSuccess<List<CardioDataRow>>).value;
      final activities = rows.map((row) => _decode(row, userId)).toList();
      for (var index = 1; index < activities.length; index++) {
        final previous = activities[index - 1];
        final current = activities[index];
        if (previous.activityAt.isBefore(current.activityAt) ||
            (previous.activityAt.isAtSameMomentAs(current.activityAt) &&
                previous.id.compareTo(current.id) < 0)) {
          return _failure(CardioFailureKind.invalidData);
        }
      }
      return CardioSuccess(List.unmodifiable(activities));
    } catch (_) {
      return _failure(CardioFailureKind.invalidData);
    }
  }

  CardioFailureKind? _validateReference(
    WorkoutExerciseReference? reference,
    String userId,
  ) {
    if (reference == null) return null;
    if (reference.isCustom) {
      return _sameUuid(reference.ownerUserId, userId)
          ? null
          : CardioFailureKind.ownershipMismatch;
    }
    final builtIn = _exercises.getBuiltInExerciseById(reference.exerciseId);
    if (builtIn == null || builtIn.type != ExerciseType.cardio) {
      return CardioFailureKind.invalidData;
    }
    return null;
  }

  CardioActivity _decode(CardioDataRow row, String userId) {
    final activity = CardioActivity.fromJson(row);
    if (!_sameUuid(activity.ownerUserId, userId)) {
      throw const CardioValidationException('owner_user_id');
    }
    final reference = activity.exerciseReference;
    if (reference != null) {
      if (reference.isCustom) {
        if (!_sameUuid(reference.ownerUserId, userId)) {
          throw const CardioValidationException('exercise_owner_id');
        }
      } else {
        final builtIn = _exercises.getBuiltInExerciseById(reference.exerciseId);
        if (builtIn == null || builtIn.type != ExerciseType.cardio) {
          throw const CardioValidationException('exercise_reference');
        }
      }
    }
    return activity;
  }

  Future<CardioResult<T>> _capture<T>(
    String userId,
    Future<T> Function() operation,
  ) async {
    try {
      final result = await operation();
      if (!_sameUser(userId)) {
        return _failure(CardioFailureKind.ownershipMismatch);
      }
      return CardioSuccess(result);
    } on CardioGatewayException catch (error) {
      return _failure(_map(error.kind));
    } on CardioValidationException {
      return _failure(CardioFailureKind.invalidData);
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? CardioFailureKind.unexpected
            : CardioFailureKind.ownershipMismatch,
      );
    }
  }

  bool _sameUser(String id) => _sameUuid(_gateway.authenticatedUserId, id);
  bool _sameUuid(Object? left, String right) =>
      left is String && left.toLowerCase() == right.toLowerCase();
  bool _isUuid(String value) => RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  ).hasMatch(value);

  CardioFailureKind _map(CardioGatewayFailureKind kind) => switch (kind) {
    CardioGatewayFailureKind.permissionDenied =>
      CardioFailureKind.permissionDenied,
    CardioGatewayFailureKind.notFound => CardioFailureKind.notFound,
    CardioGatewayFailureKind.invalidData => CardioFailureKind.invalidData,
    CardioGatewayFailureKind.conflict => CardioFailureKind.conflict,
    CardioGatewayFailureKind.unavailable => CardioFailureKind.unavailable,
  };

  CardioFailure<T> _failure<T>(CardioFailureKind kind) => CardioFailure(kind);
}
