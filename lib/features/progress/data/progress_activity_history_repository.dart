import '../domain/activity_history.dart';
import '../domain/progress_analytics_range.dart';
import '../../cardio/domain/cardio_activity.dart';
import '../../cardio/domain/cardio_activity_repository.dart';
import '../../hydration/domain/hydration_entry.dart';
import '../../hydration/domain/hydration_repository.dart';
import '../../nutrition/domain/meal_entry.dart';
import '../../nutrition/domain/meal_repository.dart';
import '../../progress_photos/domain/progress_photo.dart';
import '../../progress_photos/domain/progress_photo_repository.dart';
import '../../steps/domain/daily_step_record.dart';
import '../../steps/domain/daily_steps_repository.dart';
import '../../weight/domain/weight_record.dart';
import '../../weight/domain/weight_repository.dart';
import '../../workouts/domain/workout_models.dart';
import '../../workouts/domain/workout_repositories.dart';

abstract interface class ProgressActivityHistoryRepository {
  String? get currentUserId;
  Future<ActivityHistoryResult> load(ProgressAnalyticsRange range);
}

/// Read-only coordinator over the feature repositories. It owns no records,
/// and each source retains its native cursor and authenticated query boundary.
final class RepositoryProgressActivityHistory
    implements ProgressActivityHistoryRepository {
  RepositoryProgressActivityHistory({
    required this.ownerIdProvider,
    this.workouts,
    this.cardio,
    this.steps,
    this.hydration,
    this.meals,
    this.weight,
    this.photos,
  });

  final String? Function() ownerIdProvider;
  @override
  String? get currentUserId => ownerIdProvider();
  final WorkoutRepositories? workouts;
  final CardioActivityRepository? cardio;
  final DailyStepsRepository? steps;
  final HydrationEntryRepository? hydration;
  final MealRepository? meals;
  final WeightRepositories? weight;
  final ProgressPhotoRepositories? photos;

  @override
  Future<ActivityHistoryResult> load(ProgressAnalyticsRange range) async {
    final owner = currentUserId;
    if (owner == null) {
      return ActivityHistoryResult(
        activities: const [],
        sources: {
          for (final category in _sourceCategories)
            category: ActivitySourceState.unavailable,
        },
      );
    }

    final dates = range.calendarBounds();
    final timestampBounds = range.timestampBounds();
    final now = DateTime.now();
    final endExclusive = DateTime(now.year, now.month, now.day + 1).toUtc();
    final fromTimestamp = timestampBounds.from;
    final throughTimestamp = timestampBounds.through ?? endExclusive;

    final sourceResults = await Future.wait<_SourceResult>([
      _loadWorkouts(
        owner,
        from: fromTimestamp,
        through: throughTimestamp.subtract(const Duration(microseconds: 1)),
        dates: dates,
      ),
      _loadCardio(
        owner,
        from: fromTimestamp,
        through: throughTimestamp,
        dates: dates,
      ),
      _loadSteps(owner, dates: dates),
      _loadHydration(owner, dates: dates),
      _loadMeals(owner, dates: dates),
      _loadWeight(owner, dates: dates),
      _loadPhotos(owner, dates: dates),
    ]);
    if (!_sameOwner(currentUserId, owner) ||
        sourceResults.any((result) => result.stale)) {
      return ActivityHistoryResult(
        activities: const [],
        stale: true,
        sources: {
          for (final category in _sourceCategories)
            category: ActivitySourceState.unavailable,
        },
      );
    }
    return ActivityHistoryResult(
      activities: sourceResults.expand((result) => result.activities),
      sources: {
        for (final result in sourceResults) result.category: result.state,
      },
    );
  }

  Future<_SourceResult> _loadWorkouts(
    String owner, {
    required DateTime? from,
    required DateTime through,
    required ({DateTime from, DateTime through}) dates,
  }) async {
    final sessions = workouts?.sessions;
    if (sessions is! WorkoutHistoryRepository) {
      return _missing(ProgressActivityCategory.workouts);
    }
    final history = sessions as WorkoutHistoryRepository;
    return _collect<WorkoutSession>(
      owner,
      ProgressActivityCategory.workouts,
      fetch: (before) async {
        final response = await history.history(
          status: WorkoutSessionStatus.completed,
          from: from,
          through: through,
          before: before,
          limit: _pageSize,
        );
        return switch (response) {
          WorkoutSuccess<List<WorkoutSession>>(:final value) => _Page(
            items: value,
          ),
          WorkoutFailure<List<WorkoutSession>>() => const _Page.failed(),
        };
      },
      id: (row) => row.id,
      ownerOf: (row) => row.ownerId,
      timestampOf: (row) => row.startedAt,
      dateOf: (row) => _localDate(row.startedAt),
      compare: _compareSessions,
      event: (row) => ProgressActivity(
        category: ProgressActivityCategory.workouts,
        recordId: row.id,
        calendarDate: _localDate(row.startedAt),
        occurredAt: row.startedAt,
        title: row.name,
        description: switch (row.durationSource) {
          WorkoutDurationSource.none =>
            'Completed workout · duration not recorded',
          WorkoutDurationSource.activeTimer ||
          WorkoutDurationSource.userEntered => _formatWorkoutDuration(
            'recorded',
            row.recordedDurationSeconds,
          ),
          WorkoutDurationSource.estimated => _formatWorkoutDuration(
            'estimated',
            row.recordedDurationSeconds,
          ),
          WorkoutDurationSource.legacyUnspecified => _formatWorkoutDuration(
            'saved',
            row.recordedDurationSeconds,
          ),
        },
      ),
      dates: dates,
    );
  }

  Future<_SourceResult> _loadCardio(
    String owner, {
    required DateTime? from,
    required DateTime through,
    required ({DateTime from, DateTime through}) dates,
  }) async {
    final repository = cardio;
    if (repository == null) return _missing(ProgressActivityCategory.cardio);
    return _collect<CardioActivity>(
      owner,
      ProgressActivityCategory.cardio,
      fetch: (before) async {
        final response = await repository.list(
          from: from,
          through: through,
          before: before,
          limit: _pageSize,
        );
        return switch (response) {
          CardioSuccess<List<CardioActivity>>(:final value) => _Page(
            items: value,
          ),
          CardioFailure<List<CardioActivity>>() => const _Page.failed(),
        };
      },
      id: (row) => row.id,
      ownerOf: (row) => row.ownerUserId,
      timestampOf: (row) => row.activityAt,
      dateOf: (row) => _localDate(row.activityAt),
      compare: _compareCardio,
      event: (row) => ProgressActivity(
        category: ProgressActivityCategory.cardio,
        recordId: row.id,
        calendarDate: _localDate(row.activityAt),
        occurredAt: row.activityAt,
        title: row.displayTitle,
        cardioType: row.activityType,
        description: [
          ...row.displayMetadataTags,
          _duration(Duration(seconds: row.durationSeconds)),
          if (row.distanceKm != null) '${_number(row.distanceKm!)} km',
          if (row.caloriesBurnedKcal != null)
            '${row.caloriesBurnedKcal} kcal manually recorded',
        ].join(' · '),
      ),
      dates: dates,
    );
  }

  Future<_SourceResult> _loadSteps(
    String owner, {
    required ({DateTime from, DateTime through}) dates,
  }) async {
    final repository = steps;
    if (repository == null) return _missing(ProgressActivityCategory.steps);
    return _collect<DailyStepRecord>(
      owner,
      ProgressActivityCategory.steps,
      fetch: (before) async {
        final response = await repository.list(
          from: dates.from,
          through: dates.through,
          beforeDate: before?.calendarDate,
          limit: _pageSize,
        );
        return switch (response) {
          DailyStepsSuccess<List<DailyStepRecord>>(:final value) => _Page(
            items: value,
          ),
          DailyStepsFailure<List<DailyStepRecord>>() => const _Page.failed(),
        };
      },
      id: (row) => row.id,
      ownerOf: (row) => row.ownerUserId,
      timestampOf: (_) => null,
      dateOf: (row) => row.calendarDate,
      compare: _compareSteps,
      event: (row) => ProgressActivity(
        category: ProgressActivityCategory.steps,
        recordId: row.id,
        calendarDate: row.calendarDate,
        title: 'Daily steps',
        description: '${_count(row.stepCount)} steps · ${row.source.id}',
      ),
      dates: dates,
    );
  }

  Future<_SourceResult> _loadHydration(
    String owner, {
    required ({DateTime from, DateTime through}) dates,
  }) async {
    final repository = hydration;
    if (repository == null) return _missing(ProgressActivityCategory.hydration);
    return _collect<HydrationEntry>(
      owner,
      ProgressActivityCategory.hydration,
      fetch: (before) async {
        final response = await repository.listHistory(
          from: dates.from,
          through: dates.through,
          beforeDate: before?.consumedDate,
          beforeId: before?.id,
          limit: _pageSize,
        );
        return switch (response) {
          HydrationSuccess<List<HydrationEntry>>(:final value) => _Page(
            items: value,
          ),
          HydrationFailure<List<HydrationEntry>>() => const _Page.failed(),
        };
      },
      id: (row) => row.id,
      ownerOf: (row) => row.userId,
      timestampOf: (row) => row.consumedAt,
      dateOf: (row) => row.consumedDate,
      compare: _compareHydration,
      event: (row) => ProgressActivity(
        category: ProgressActivityCategory.hydration,
        recordId: row.id,
        calendarDate: row.consumedDate,
        occurredAt: row.consumedAt,
        title: 'Water logged',
        description: '${row.amountMl} ml',
      ),
      dates: dates,
    );
  }

  Future<_SourceResult> _loadMeals(
    String owner, {
    required ({DateTime from, DateTime through}) dates,
  }) async {
    final repository = meals;
    if (repository == null) return _missing(ProgressActivityCategory.nutrition);
    return _collect<MealEntry>(
      owner,
      ProgressActivityCategory.nutrition,
      fetch: (before) async {
        final response = await repository.listHistory(
          from: dates.from,
          through: dates.through,
          before: before,
          limit: _pageSize,
        );
        return switch (response) {
          MealRepositorySuccess<List<MealEntry>>(:final value) => _Page(
            items: value,
          ),
          MealRepositoryFailure<List<MealEntry>>() => const _Page.failed(),
        };
      },
      id: (row) => row.id,
      ownerOf: (row) => row.ownerUserId,
      timestampOf: (_) => null,
      dateOf: (row) => row.calendarDate,
      compare: _compareMeals,
      event: (row) => ProgressActivity(
        category: ProgressActivityCategory.nutrition,
        recordId: row.id,
        calendarDate: row.calendarDate,
        title: row.foodName,
        description: _describeMeal(row),
      ),
      dates: dates,
    );
  }

  Future<_SourceResult> _loadWeight(
    String owner, {
    required ({DateTime from, DateTime through}) dates,
  }) async {
    final repository = weight?.records;
    if (repository == null) return _missing(ProgressActivityCategory.weight);
    return _collect<WeightRecord>(
      owner,
      ProgressActivityCategory.weight,
      fetch: (before) async {
        final response = await repository.listHistory(
          from: dates.from,
          through: dates.through,
          beforeDate: before?.measuredOn,
          beforeId: before?.id,
          limit: _pageSize,
        );
        return switch (response) {
          WeightSuccess<List<WeightRecord>>(:final value) => _Page(
            items: value,
          ),
          WeightFailure<List<WeightRecord>>() => const _Page.failed(),
        };
      },
      id: (row) => row.id,
      ownerOf: (row) => row.ownerUserId,
      timestampOf: (_) => null,
      dateOf: (row) => row.measuredOn,
      compare: _compareWeight,
      event: (row) => ProgressActivity(
        category: ProgressActivityCategory.weight,
        recordId: row.id,
        calendarDate: row.measuredOn,
        title: 'Weight measurement',
        description: '${_number(row.weightKg)} kg',
      ),
      dates: dates,
    );
  }

  Future<_SourceResult> _loadPhotos(
    String owner, {
    required ({DateTime from, DateTime through}) dates,
  }) async {
    final repository = photos?.metadata;
    if (repository == null) return _missing(ProgressActivityCategory.photos);
    return _collect<ProgressPhoto>(
      owner,
      ProgressActivityCategory.photos,
      fetch: (before) async {
        final filter = ProgressPhotoFilter(
          from: dates.from,
          through: dates.through,
          limit: _pageSize,
          beforeDate: before?.captureDate,
          beforeId: before?.id,
        );
        final response = await repository.page(filter);
        return switch (response) {
          ProgressPhotoSuccess<ProgressPhotoPage>(:final value) => _Page(
            items: value.photos,
            hasMore: value.hasMore,
          ),
          ProgressPhotoFailure<ProgressPhotoPage>() => const _Page.failed(),
        };
      },
      id: (row) => row.id,
      ownerOf: (row) => row.ownerUserId,
      timestampOf: (_) => null,
      dateOf: (row) => row.captureDate,
      compare: _comparePhotos,
      event: (row) => ProgressActivity(
        category: ProgressActivityCategory.photos,
        recordId: row.id,
        calendarDate: row.captureDate,
        title: 'Progress photo',
        description: row.note ?? 'Private photo saved',
      ),
      dates: dates,
      hasMore: (page) => page.hasMore ?? page.items.length == _pageSize,
    );
  }

  Future<_SourceResult> _collect<T>(
    String owner,
    ProgressActivityCategory category, {
    required Future<_Page<T>> Function(T? cursor) fetch,
    required String Function(T) id,
    required String Function(T) ownerOf,
    required DateTime? Function(T) timestampOf,
    required DateTime Function(T) dateOf,
    required int Function(T, T) compare,
    required ProgressActivity Function(T) event,
    required ({DateTime from, DateTime through}) dates,
    bool Function(_Page<T>)? hasMore,
  }) async {
    final activities = <ProgressActivity>[];
    final seen = <String>{};
    T? cursor;
    var partial = false;
    var failed = false;
    var stale = false;
    for (var pageNumber = 0; pageNumber < _pageCap; pageNumber++) {
      late final _Page<T> page;
      try {
        page = await fetch(cursor);
      } on Object {
        failed = true;
        break;
      }
      if (!_sameOwner(currentUserId, owner)) {
        stale = true;
        break;
      }
      if (page.failure) {
        failed = true;
        break;
      }
      final rows = page.items;
      var valid = true;
      for (final row in rows) {
        final date = _dateOnly(dateOf(row));
        if (!_sameOwner(ownerOf(row), owner) ||
            _compareDate(date, dates.from) < 0 ||
            _compareDate(date, dates.through) > 0 ||
            timestampOf(row)?.isAfter(DateTime.now().toUtc()) == true) {
          valid = false;
          break;
        }
      }
      for (var index = 1; valid && index < rows.length; index++) {
        valid = compare(rows[index - 1], rows[index]) > 0;
      }
      if (valid && cursor != null && rows.isNotEmpty) {
        valid = compare(cursor, rows.first) > 0;
      }
      if (!valid) {
        failed = true;
        break;
      }
      for (final row in rows) {
        if (seen.add(id(row))) activities.add(event(row));
      }
      final more = hasMore?.call(page) ?? rows.length == _pageSize;
      if (!more || rows.isEmpty) break;
      final next = rows.last;
      if (cursor != null && compare(cursor, next) <= 0) {
        failed = true;
        break;
      }
      cursor = next;
      if (pageNumber == _pageCap - 1) partial = true;
    }
    if (stale) {
      return _SourceResult(
        category,
        const [],
        ActivitySourceState.unavailable,
        stale: true,
      );
    }
    final state = failed
        ? (activities.isEmpty
              ? ActivitySourceState.unavailable
              : ActivitySourceState.partial)
        : partial
        ? ActivitySourceState.partial
        : activities.isEmpty
        ? ActivitySourceState.empty
        : ActivitySourceState.loaded;
    return _SourceResult(category, activities, state);
  }

  _SourceResult _missing(ProgressActivityCategory category) =>
      _SourceResult(category, const [], ActivitySourceState.unavailable);
}

const _sourceCategories = [
  ProgressActivityCategory.workouts,
  ProgressActivityCategory.cardio,
  ProgressActivityCategory.steps,
  ProgressActivityCategory.hydration,
  ProgressActivityCategory.nutrition,
  ProgressActivityCategory.weight,
  ProgressActivityCategory.photos,
];
const _pageSize = 30;
const _pageCap = 5;

class _Page<T> {
  const _Page({required this.items, this.hasMore}) : failure = false;
  const _Page.failed() : items = const [], hasMore = false, failure = true;
  final List<T> items;
  final bool? hasMore;
  final bool failure;
}

class _SourceResult {
  const _SourceResult(
    this.category,
    this.activities,
    this.state, {
    this.stale = false,
  });
  final ProgressActivityCategory category;
  final List<ProgressActivity> activities;
  final ActivitySourceState state;
  final bool stale;
}

int _compareSessions(WorkoutSession a, WorkoutSession b) =>
    _compareTimestampId(a.startedAt, a.id, b.startedAt, b.id);
int _compareCardio(CardioActivity a, CardioActivity b) =>
    _compareTimestampId(a.activityAt, a.id, b.activityAt, b.id);
int _compareHydration(HydrationEntry a, HydrationEntry b) =>
    _compareDateId(a.consumedDate, a.id, b.consumedDate, b.id);
int _compareSteps(DailyStepRecord a, DailyStepRecord b) =>
    _compareDateId(a.calendarDate, a.id, b.calendarDate, b.id);
int _compareMeals(MealEntry a, MealEntry b) {
  final date = _compareDate(a.calendarDate, b.calendarDate);
  if (date != 0) return date;
  final created = a.createdAt.compareTo(b.createdAt);
  return created != 0 ? created : a.id.compareTo(b.id);
}

int _compareWeight(WeightRecord a, WeightRecord b) =>
    _compareDateId(a.measuredOn, a.id, b.measuredOn, b.id);
int _comparePhotos(ProgressPhoto a, ProgressPhoto b) =>
    _compareDateId(a.captureDate, a.id, b.captureDate, b.id);

int _compareTimestampId(DateTime a, String aId, DateTime b, String bId) {
  final time = a.compareTo(b);
  return time != 0 ? time : aId.compareTo(bId);
}

int _compareDateId(DateTime a, String aId, DateTime b, String bId) {
  final date = _compareDate(a, b);
  return date != 0 ? date : aId.compareTo(bId);
}

int _compareDate(DateTime a, DateTime b) {
  final year = a.year.compareTo(b.year);
  if (year != 0) return year;
  final month = a.month.compareTo(b.month);
  return month != 0 ? month : a.day.compareTo(b.day);
}

DateTime _localDate(DateTime timestamp) {
  final local = timestamp.toLocal();
  return DateTime(local.year, local.month, local.day);
}

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

String _formatWorkoutDuration(String qualifier, int? seconds) =>
    seconds == null || seconds <= 0
    ? 'Completed workout · duration not recorded'
    : 'Completed workout · $qualifier ${_duration(Duration(seconds: seconds))}';

String _duration(Duration duration) {
  final totalSeconds = duration.inSeconds;
  if (totalSeconds <= 0) return '0s';
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (hours > 0) {
    return seconds > 0
        ? '${hours}h ${minutes}m ${seconds}s'
        : '${hours}h ${minutes}m';
  }
  if (minutes > 0) {
    return seconds > 0 ? '${minutes}m ${seconds}s' : '$minutes min';
  }
  return '${seconds}s';
}

String _number(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1);

String _count(int value) => value.toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ',',
);

String _describeMeal(MealEntry row) {
  final nutrition = row.nutrition;
  final parts = <String>[row.mealType.label];
  if (nutrition.caloriesKcal != null) {
    parts.add('${_number(nutrition.caloriesKcal!)} kcal');
  } else {
    parts.add('Calories not recorded');
    if (nutrition.proteinG != null) {
      parts.add('${_number(nutrition.proteinG!)} g protein');
    }
    if (nutrition.carbohydratesG != null) {
      parts.add('${_number(nutrition.carbohydratesG!)} g carbs');
    }
    if (nutrition.fatG != null) {
      parts.add('${_number(nutrition.fatG!)} g fat');
    }
    if (nutrition.proteinG == null &&
        nutrition.carbohydratesG == null &&
        nutrition.fatG == null) {
      if (nutrition.fiberG != null) {
        parts.add('${_number(nutrition.fiberG!)} g fiber');
      }
      if (nutrition.sugarG != null) {
        parts.add('${_number(nutrition.sugarG!)} g sugar');
      }
      if (nutrition.saturatedFatG != null) {
        parts.add('${_number(nutrition.saturatedFatG!)} g saturated fat');
      }
    }
  }
  parts.add('${_number(row.quantityGrams)} g');
  return parts.join(' · ');
}

bool _sameOwner(String? left, String? right) =>
    left != null &&
    right != null &&
    left.toLowerCase() == right.toLowerCase();
