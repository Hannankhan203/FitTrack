import 'cardio_activity.dart';
import 'cardio_analytics.dart';

/// Owner identity is obtained by the repository from the authenticated session.
abstract interface class CardioActivityRepository {
  Future<CardioResult<CardioActivity>> create(CardioActivityDraft draft);
  Future<CardioResult<CardioActivity?>> get(String id);
  Future<CardioResult<CardioActivity>> update(
    String id,
    CardioActivityDraft draft,
  );
  Future<CardioResult<void>> delete(String id);

  /// Database aggregate for a selected window. It never transfers history rows.
  Future<CardioResult<CardioAnalytics>> analytics({
    DateTime? from,
    DateTime? through,
  });

  /// Newest-first page. The end of the date range is exclusive; cursor
  /// ordering is `(activityAt, id)` so records sharing a timestamp are stable.
  Future<CardioResult<List<CardioActivity>>> list({
    CardioActivityType? activityType,
    DateTime? from,
    DateTime? through,
    CardioActivity? before,
    int limit = 20,
  });
}

sealed class CardioResult<T> {
  const CardioResult();
}

final class CardioSuccess<T> extends CardioResult<T> {
  const CardioSuccess(this.value);
  final T value;
}

final class CardioFailure<T> extends CardioResult<T> {
  const CardioFailure(this.kind);
  final CardioFailureKind kind;
}

enum CardioFailureKind {
  unauthenticated,
  permissionDenied,
  ownershipMismatch,
  notFound,
  invalidData,
  conflict,
  unavailable,
  unexpected,
}
