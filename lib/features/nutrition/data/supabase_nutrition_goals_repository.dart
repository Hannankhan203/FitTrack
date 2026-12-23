import '../../profile/domain/profile_values.dart';
import '../domain/nutrition_goals.dart';
import '../domain/nutrition_goals_repository.dart';
import 'nutrition_goals_gateway.dart';

class SupabaseNutritionGoalsRepository implements NutritionGoalsRepository {
  const SupabaseNutritionGoalsRepository(this._gateway);
  final NutritionGoalsGateway _gateway;

  @override
  String? get currentUserId => _validUserId(_gateway.authenticatedUserId);

  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async {
    final owner = currentUserId;
    if (owner == null) {
      return _failure(NutritionGoalsFailureKind.unauthenticated);
    }
    try {
      final row = await _gateway.selectOwned(owner);
      if (!_sameUuid(_gateway.authenticatedUserId, owner)) {
        return _failure(NutritionGoalsFailureKind.ownershipMismatch);
      }
      final goals = row == null ? null : NutritionGoals.fromJson(row);
      if (goals != null && !_sameUuid(goals.userId, owner)) {
        return _failure(NutritionGoalsFailureKind.ownershipMismatch);
      }
      return NutritionGoalsSuccess(goals);
    } on NutritionGoalsGatewayException catch (error) {
      return _failure(_map(error.kind));
    } on ProfileValidationException {
      return _failure(NutritionGoalsFailureKind.invalidData);
    } on FormatException {
      return _failure(NutritionGoalsFailureKind.invalidData);
    } on ArgumentError {
      return _failure(NutritionGoalsFailureKind.invalidData);
    } on Object {
      return _failure(NutritionGoalsFailureKind.unexpected);
    }
  }

  @override
  Future<NutritionGoalsResult<NutritionGoals>> save(
    NutritionGoalsDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async {
    final owner = currentUserId;
    if (owner == null) {
      return _failure(NutritionGoalsFailureKind.unauthenticated);
    }
    try {
      // Reading first allows create and update through one contract. For an
      // update, use the caller's version when available, otherwise the version
      // just read to prevent overwriting a concurrent change.
      final existing = await _gateway.selectOwned(owner);
      if (!_sameUuid(_gateway.authenticatedUserId, owner)) {
        return _failure(NutritionGoalsFailureKind.ownershipMismatch);
      }
      final now = DateTime.now().toUtc();
      final row = <String, Object?>{
        ...draft.toJson(),
        'user_id': owner,
        'created_at': existing?['created_at'] ?? now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      };
      DateTime? resolvedExpectedUpdatedAt = expectedUpdatedAt;
      if (existing != null && resolvedExpectedUpdatedAt == null) {
        final rawUpdatedAt = existing['updated_at'];
        if (rawUpdatedAt is! String) {
          return _failure(NutritionGoalsFailureKind.invalidData);
        }
        resolvedExpectedUpdatedAt = DateTime.parse(rawUpdatedAt).toUtc();
      }
      final saved = existing == null
          ? await _gateway.insertOwned(owner, row)
          : await _gateway.updateOwned(
              owner,
              draft.toJson(),
              expectedUpdatedAt: resolvedExpectedUpdatedAt!,
            );
      if (!_sameUuid(_gateway.authenticatedUserId, owner)) {
        return _failure(NutritionGoalsFailureKind.ownershipMismatch);
      }
      if (saved == null) return _failure(NutritionGoalsFailureKind.conflict);
      final goals = NutritionGoals.fromJson(saved);
      if (!_sameUuid(goals.userId, owner)) {
        return _failure(NutritionGoalsFailureKind.ownershipMismatch);
      }
      return NutritionGoalsSuccess(goals);
    } on NutritionGoalsGatewayException catch (error) {
      return _failure(_map(error.kind));
    } on ProfileValidationException {
      return _failure(NutritionGoalsFailureKind.invalidData);
    } on FormatException {
      return _failure(NutritionGoalsFailureKind.invalidData);
    } on ArgumentError {
      return _failure(NutritionGoalsFailureKind.invalidData);
    } on Object {
      return _failure(NutritionGoalsFailureKind.unexpected);
    }
  }

  String? _validUserId(String? value) =>
      value != null &&
          RegExp(
            r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
          ).hasMatch(value)
      ? value
      : null;

  NutritionGoalsFailureKind _map(NutritionGoalsGatewayFailure kind) =>
      switch (kind) {
        NutritionGoalsGatewayFailure.permissionDenied =>
          NutritionGoalsFailureKind.permissionDenied,
        NutritionGoalsGatewayFailure.invalidData =>
          NutritionGoalsFailureKind.invalidData,
        NutritionGoalsGatewayFailure.conflict =>
          NutritionGoalsFailureKind.conflict,
        NutritionGoalsGatewayFailure.unavailable =>
          NutritionGoalsFailureKind.unavailable,
      };

  bool _sameUuid(Object? left, String right) =>
      left is String && left.toLowerCase() == right.toLowerCase();

  NutritionGoalsFailure<T> _failure<T>(NutritionGoalsFailureKind kind) =>
      NutritionGoalsFailure(kind);
}
