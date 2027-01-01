import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/storage/owner_scoped_json_cache.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/cached_data_banner.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../../auth/domain/auth_session.dart';
import '../../auth/domain/auth_session_controller.dart';
import '../../auth/presentation/auth_repository_scope.dart';
import '../../profile/domain/fitness_profile.dart';
import '../../profile/domain/personal_profile.dart';
import '../../profile/domain/profile_data_repositories.dart';
import '../../profile/domain/profile_data_result.dart';
import '../../profile/domain/profile_values.dart';
import '../../profile/presentation/profile_page.dart';
import '../../profile/presentation/profile_repository_scope.dart';
import '../../steps/presentation/step_notification_coordinator_scope.dart';
import '../data/local_latest_weight_cache.dart';
import '../domain/bmi_calculator.dart';
import '../domain/bmi_interpretation.dart';
import '../domain/weight_goal.dart';
import '../domain/weight_history_analytics.dart';
import '../domain/weight_record.dart';
import '../domain/weight_repository.dart';
import 'bmi_range_indicator.dart';
import 'weight_formatters.dart';
import 'weight_goal_form_page.dart';
import 'weight_history_page.dart';
import 'weight_record_form_page.dart';
import 'weight_repository_scope.dart';

const _weightPageSize = 5;

class WeightManagementPage extends StatefulWidget {
  const WeightManagementPage({
    this.repositories,
    this.cache,
    this.clock,
    this.initialPersonalProfile,
    this.initialFitnessProfile,
    this.onOpenProfile,
    this.visible = true,
    super.key,
  });

  final WeightRepositories? repositories;
  final LocalLatestWeightCache? cache;
  final DateTime Function()? clock;

  /// Optional already-loaded profile supplied by the caller to avoid an
  /// immediate redundant profile read on initial load.
  final PersonalProfile? initialPersonalProfile;

  /// Optional already-loaded fitness profile supplied by the caller to avoid
  /// an immediate redundant preferred-weight-unit read on initial load.
  final FitnessProfile? initialFitnessProfile;

  /// Overrides pushing a new ProfilePage when opened from an existing Profile route.
  final VoidCallback? onOpenProfile;

  /// Explicit visibility gate controlling ambient header animation playback.
  final bool visible;

  @override
  State<WeightManagementPage> createState() => _WeightManagementPageState();
}

class _WeightManagementPageState extends State<WeightManagementPage> {
  WeightRepositories? _repositories;
  AuthSessionController? _sessionController;
  LocalLatestWeightCache? _defaultCache;
  List<WeightRecord> _records = const [];
  WeightGoal? _goal;
  PersonalProfile? _personalProfile;
  WeightUnit _weightUnit = WeightUnit.kg;
  ProfileDataRepositories? _profileRepositories;
  bool _loading = true;
  bool _profileLoading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _latestWeightFromCache = false;
  DateTime? _latestWeightCachedAt;
  final Set<String> _deletingIds = <String>{};
  String? _loadError;
  String? _goalError;
  String? _historyError;
  String? _profileError;
  String? _loadedOwner;
  bool _ownerWasBound = false;
  bool _useInitialPersonalProfile = true;
  bool _useInitialFitnessProfile = true;
  int _request = 0;

  LocalLatestWeightCache get _cache =>
      widget.cache ?? (_defaultCache ??= LocalLatestWeightCache(clock: _now));

  DateTime _now() => (widget.clock ?? DateTime.now)();

  static bool _isTransientWeightFailure(WeightFailureKind kind) =>
      kind == WeightFailureKind.unavailable ||
      kind == WeightFailureKind.unexpected;

  static bool _isAuthoritativeResetFailure(WeightFailureKind kind) =>
      kind == WeightFailureKind.unauthenticated ||
      kind == WeightFailureKind.ownershipMismatch ||
      kind == WeightFailureKind.permissionDenied;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repositories =
        widget.repositories ?? WeightRepositoryScope.maybeOf(context);
    final profileRepositories = ProfileRepositoryScope.maybeOf(context);
    final nextSessionController = AuthRepositoryScope.maybeControllerOf(
      context,
    );
    if (!identical(_sessionController, nextSessionController)) {
      _sessionController?.removeListener(_handleAuthSessionChanged);
      _sessionController = nextSessionController;
      _sessionController?.addListener(_handleAuthSessionChanged);
    }
    final dependenciesChanged =
        !identical(_repositories, repositories) ||
        !identical(_profileRepositories, profileRepositories);
    _repositories = repositories;
    _profileRepositories = profileRepositories;
    if (_request == 0 || dependenciesChanged) _load();
  }

  @override
  void didUpdateWidget(covariant WeightManagementPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final repositories =
        widget.repositories ?? WeightRepositoryScope.maybeOf(context);
    final profileRepositories = ProfileRepositoryScope.maybeOf(context);
    if (!identical(_repositories, repositories) ||
        !identical(_profileRepositories, profileRepositories)) {
      _repositories = repositories;
      _profileRepositories = profileRepositories;
      _load();
    }
  }

  void _handleAuthSessionChanged() {
    if (!mounted) return;
    final controller = _sessionController;
    final signedOut = controller?.status == AuthSessionStatus.unauthenticated;
    final currentOwner = _repositories?.currentUserId;
    if (signedOut ||
        (_ownerWasBound &&
            !OwnerScopedJsonCache.sameOwner(currentOwner, _loadedOwner))) {
      _request++;
      setState(() {
        _records = const [];
        _goal = null;
        _personalProfile = null;
        _weightUnit = WeightUnit.kg;
        _hasMore = false;
        _latestWeightFromCache = false;
        _latestWeightCachedAt = null;
        _goalError = null;
        _historyError = null;
        _profileError = null;
        _loadedOwner = signedOut ? null : currentOwner;
        _loading = !signedOut;
        _loadError = signedOut ? 'Sign in again to access weight data.' : null;
      });
      if (!signedOut && currentOwner != null) {
        unawaited(_load());
      }
    }
  }

  @override
  void dispose() {
    _sessionController?.removeListener(_handleAuthSessionChanged);
    super.dispose();
  }

  Future<void> _load() async {
    final token = ++_request;
    final repositories = _repositories;
    final signedOut =
        _sessionController?.status == AuthSessionStatus.unauthenticated;
    final owner = signedOut ? null : repositories?.currentUserId;
    final profileRepositories =
        ProfileRepositoryScope.maybeOf(context) ?? _profileRepositories;
    _profileRepositories = profileRepositories;
    if (_ownerWasBound &&
        !OwnerScopedJsonCache.sameOwner(_loadedOwner, owner)) {
      _records = const [];
      _goal = null;
      _personalProfile = null;
      _weightUnit = WeightUnit.kg;
      _hasMore = false;
      _latestWeightFromCache = false;
      _latestWeightCachedAt = null;
      _profileError = null;
      _goalError = null;
      _historyError = null;
    }
    _ownerWasBound = true;
    _loadedOwner = owner;
    if (repositories == null || signedOut) {
      setState(() {
        _loading = false;
        _records = const [];
        _goal = null;
        _personalProfile = null;
        _weightUnit = WeightUnit.kg;
        _hasMore = false;
        _latestWeightFromCache = false;
        _latestWeightCachedAt = null;
        _loadError = 'Weight management is unavailable for this session.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _loadError = null;
      _goalError = null;
      _historyError = null;
      _profileLoading = true;
      _profileError = null;
    });
    final initialPersonalProfile = _useInitialPersonalProfile && token == 1
        ? widget.initialPersonalProfile
        : null;
    _useInitialPersonalProfile = false;
    final initialFitnessProfile = _useInitialFitnessProfile && token == 1
        ? widget.initialFitnessProfile
        : null;
    _useInitialFitnessProfile = false;

    Future<WeightResult<List<WeightRecord>>> loadHistorySafe() async {
      try {
        return await repositories.records.listHistory(limit: _weightPageSize);
      } on Object {
        return const WeightFailure(WeightFailureKind.unexpected);
      }
    }

    Future<WeightResult<WeightGoal?>> loadGoalSafe() async {
      try {
        return await repositories.goals.getCurrent();
      } on Object {
        return const WeightFailure(WeightFailureKind.unexpected);
      }
    }

    final values = await Future.wait<Object>([
      loadHistorySafe(),
      loadGoalSafe(),
      _readPersonalProfile(
        profileRepositories,
        weightOwner: owner,
        initialProfile: initialPersonalProfile,
      ),
      _readPreferredWeightUnit(
        profileRepositories,
        weightOwner: owner,
        initialFitnessProfile: initialFitnessProfile,
      ),
    ]);
    if (!mounted || token != _request) return;
    if (!OwnerScopedJsonCache.sameOwner(repositories.currentUserId, owner) ||
        _sessionController?.status == AuthSessionStatus.unauthenticated) {
      setState(() {
        _loading = false;
        _records = const [];
        _goal = null;
        _personalProfile = null;
        _weightUnit = WeightUnit.kg;
        _hasMore = false;
        _latestWeightFromCache = false;
        _latestWeightCachedAt = null;
        _loadError = 'Your account changed while weight data was loading.';
        _goalError = null;
        _historyError = null;
        _profileError = null;
        _profileLoading = false;
        _loadedOwner = null;
      });
      return;
    }
    final history = values[0] as WeightResult<List<WeightRecord>>;
    final goal = values[1] as WeightResult<WeightGoal?>;
    final personalProfile = values[2] as (PersonalProfile?, String?);
    final weightUnit = values[3] as WeightUnit;
    final historyRows = history is WeightSuccess<List<WeightRecord>>
        ? history.value
        : const <WeightRecord>[];
    final goalRow = goal is WeightSuccess<WeightGoal?> ? goal.value : null;
    final ownershipMismatch =
        owner != null &&
        (historyRows.any(
              (record) =>
                  !OwnerScopedJsonCache.sameOwner(record.ownerUserId, owner),
            ) ||
            (goalRow != null &&
                !OwnerScopedJsonCache.sameOwner(goalRow.ownerUserId, owner)));
    if (ownershipMismatch) {
      setState(() {
        _loading = false;
        _records = const [];
        _goal = null;
        _personalProfile = null;
        _weightUnit = WeightUnit.kg;
        _hasMore = false;
        _latestWeightFromCache = false;
        _latestWeightCachedAt = null;
        _loadError = 'Weight data is unavailable for this account.';
        _goalError = null;
        _historyError = null;
        _profileError = null;
        _profileLoading = false;
        _loadedOwner = null;
      });
      return;
    }
    setState(() {
      _personalProfile = personalProfile.$1;
      _weightUnit = weightUnit;
      _profileError = personalProfile.$2;
      _profileLoading = false;
    });
    if (history is WeightFailure<List<WeightRecord>>) {
      CachedValue<WeightRecord?>? cachedLatest;
      if (owner != null && _isTransientWeightFailure(history.kind)) {
        cachedLatest = await _cache.read(owner);
        if (!mounted || token != _request) return;
        if (!OwnerScopedJsonCache.sameOwner(
              repositories.currentUserId,
              owner,
            ) ||
            _sessionController?.status == AuthSessionStatus.unauthenticated) {
          return;
        }
      }
      if (cachedLatest != null) {
        final cachedRecord = cachedLatest.value;
        setState(() {
          _records = cachedRecord == null
              ? const []
              : List.unmodifiable([cachedRecord]);
          _hasMore = false;
          _latestWeightFromCache = true;
          _latestWeightCachedAt = cachedLatest!.cachedAt;
          _goal = goalRow;
          _goalError = goal is WeightFailure<WeightGoal?>
              ? _message(goal.kind, subject: 'weight goal')
              : null;
          _loading = false;
          _loadError = null;
        });
        return;
      }
      setState(() {
        if (_isAuthoritativeResetFailure(history.kind)) {
          _records = const [];
          _goal = null;
          _hasMore = false;
        }
        _latestWeightFromCache = false;
        _latestWeightCachedAt = null;
        _loading = false;
        _loadError = _message(history.kind, subject: 'weight history');
      });
      return;
    }
    final records = historyRows;
    if (owner != null) {
      unawaited(
        _cache.write(owner, latest: records.firstOrNull, cachedAt: _now()),
      );
    }
    setState(() {
      _records = List.unmodifiable(records);
      _hasMore = records.length == _weightPageSize;
      _latestWeightFromCache = false;
      _latestWeightCachedAt = null;
      _goal = goalRow;
      _goalError = goal is WeightFailure<WeightGoal?>
          ? _message(goal.kind, subject: 'weight goal')
          : null;
      _loading = false;
    });
  }

  Future<(PersonalProfile?, String?)> _readPersonalProfile(
    ProfileDataRepositories? repositories, {
    String? weightOwner,
    PersonalProfile? initialProfile,
  }) async {
    final profileRepository = repositories?.profile;
    if (profileRepository == null) {
      return (null, 'Profile details are unavailable for BMI calculation.');
    }
    final owner = profileRepository.currentUserId;
    if (owner == null) {
      return (null, 'Sign in again to load your profile height.');
    }
    if (initialProfile != null &&
        initialProfile.userId == owner &&
        (weightOwner == null || weightOwner == owner)) {
      return (initialProfile, null);
    }
    try {
      final result = await profileRepository.loadCurrentProfile();
      if (profileRepository.currentUserId != owner) {
        return (
          null,
          'Your account changed while profile details were loading.',
        );
      }
      if (result is ProfileDataFailure<PersonalProfile?>) {
        return (null, _profileFailureMessage(result.kind));
      }
      final profile = (result as ProfileDataSuccess<PersonalProfile?>).value;
      if (profile != null && profile.userId != owner) {
        return (null, 'Profile details do not match the signed-in account.');
      }
      return (profile, null);
    } on Object {
      return (
        null,
        'Profile details could not be loaded. Retry or open Profile.',
      );
    }
  }

  Future<WeightUnit> _readPreferredWeightUnit(
    ProfileDataRepositories? repositories, {
    String? weightOwner,
    FitnessProfile? initialFitnessProfile,
  }) async {
    final fitnessRepository = repositories?.fitnessProfile;
    if (fitnessRepository == null) return WeightUnit.kg;
    final owner = fitnessRepository.currentUserId;
    if (owner == null) return WeightUnit.kg;
    if (initialFitnessProfile != null &&
        initialFitnessProfile.userId == owner &&
        (weightOwner == null || weightOwner == owner)) {
      return initialFitnessProfile.preferredWeightUnit;
    }
    try {
      final result = await fitnessRepository.loadCurrentFitnessProfile();
      if (fitnessRepository.currentUserId != owner) return WeightUnit.kg;
      if (result is ProfileDataSuccess<FitnessProfile?>) {
        final profile = result.value;
        if (profile != null && profile.userId == owner) {
          return profile.preferredWeightUnit;
        }
      }
      return WeightUnit.kg;
    } on Object {
      return WeightUnit.kg;
    }
  }

  String _profileFailureMessage(ProfileFailureKind kind) => switch (kind) {
    ProfileFailureKind.unauthenticated =>
      'Sign in again to load your profile height.',
    ProfileFailureKind.ownershipMismatch ||
    ProfileFailureKind.permissionDenied =>
      'Profile details are unavailable for this account.',
    ProfileFailureKind.unavailable || ProfileFailureKind.unexpected =>
      'Profile details could not be loaded. Retry or open Profile.',
    ProfileFailureKind.invalidData =>
      'Saved profile details are invalid. Review them in Profile.',
    ProfileFailureKind.conflict =>
      'Profile details changed while loading. Retry to refresh them.',
  };

  Future<void> _loadMore() async {
    final repositories = _repositories;
    if (repositories == null || _loadingMore || !_hasMore || _records.isEmpty) {
      return;
    }
    final token = _request;
    final owner = repositories.currentUserId;
    final last = _records.last;
    setState(() {
      _loadingMore = true;
      _historyError = null;
    });
    final WeightResult<List<WeightRecord>> result;
    try {
      result = await repositories.records.listHistory(
        beforeDate: last.measuredOn,
        beforeId: last.id,
        limit: _weightPageSize,
      );
    } on Object {
      if (!mounted || token != _request) return;
      setState(() {
        _loadingMore = false;
        _historyError = _message(
          WeightFailureKind.unexpected,
          subject: 'history',
        );
      });
      return;
    }
    if (!mounted || token != _request) return;
    if (repositories.currentUserId != owner) {
      setState(() {
        _loadingMore = false;
        _records = const [];
        _goal = null;
        _personalProfile = null;
        _weightUnit = WeightUnit.kg;
        _hasMore = false;
        _loadError = 'Your account changed while weight history was loading.';
        _loadedOwner = null;
      });
      return;
    }
    setState(() => _loadingMore = false);
    if (result is WeightFailure<List<WeightRecord>>) {
      final message = _message(result.kind, subject: 'history');
      setState(() => _historyError = message);
      return;
    }
    final page = (result as WeightSuccess<List<WeightRecord>>).value;
    if (owner != null && page.any((record) => record.ownerUserId != owner)) {
      setState(() {
        _records = const [];
        _goal = null;
        _personalProfile = null;
        _weightUnit = WeightUnit.kg;
        _hasMore = false;
        _loadError = 'Weight data is unavailable for this account.';
        _loadedOwner = null;
      });
      return;
    }
    setState(() {
      _records = _uniqueNewestFirst([..._records, ...page]);
      _hasMore = page.length == _weightPageSize;
    });
  }

  List<WeightRecord> _uniqueNewestFirst(Iterable<WeightRecord> records) {
    final byId = <String, WeightRecord>{};
    for (final record in records) {
      byId.putIfAbsent(record.id, () => record);
    }
    final result = byId.values.toList()
      ..sort((a, b) {
        final date = b.measuredOn.compareTo(a.measuredOn);
        return date != 0 ? date : b.id.compareTo(a.id);
      });
    return List.unmodifiable(result);
  }

  Future<void> _openRecordForm({WeightRecord? record}) async {
    final repositories = _repositories;
    if (repositories == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => WeightRecordFormPage(
          repository: repositories.records,
          record: record,
          weightUnit: _weightUnit,
        ),
      ),
    );
    if (saved == true && mounted) {
      await _load();
      if (mounted) {
        _showMessage(
          _loadError == null
              ? (record == null ? 'Measurement saved.' : 'Measurement updated.')
              : 'Measurement saved, but the latest list could not be reloaded.',
        );
      }
    }
  }

  Future<void> _openGoalForm() async {
    final repositories = _repositories;
    if (repositories == null) return;
    final creating = _goal == null;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => WeightGoalFormPage(
          repository: repositories.goals,
          goal: _goal,
          latestWeight: _records.firstOrNull,
          recordsRepository: repositories.records,
          weightUnit: _weightUnit,
        ),
      ),
    );
    if (saved == true && mounted) {
      await _load();
      if (mounted) {
        _showMessage(
          _loadError == null && _goalError == null
              ? (creating ? 'Weight goal saved.' : 'Weight goal updated.')
              : 'Weight goal saved, but the latest data could not be reloaded.',
        );
      }
    }
  }

  Future<void> _openWeightHistory() async {
    final repositories = _repositories;
    if (repositories == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => WeightHistoryPage(
          repositories: repositories,
          initialRange: WeightHistoryRange.thirtyDays,
          weightUnit: _weightUnit,
        ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _openProfileEditor() async {
    if (_profileRepositories == null) return;
    if (widget.onOpenProfile case final onOpenProfile?) {
      if (ModalRoute.of(context)?.isCurrent ?? true) {
        onOpenProfile();
      }
      return;
    }
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute<void>(builder: (_) => const ProfilePage()));
    if (mounted) await _load();
  }

  Future<void> _deleteRecord(WeightRecord record) async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.lg,
        ),
        title: const Text('Delete measurement?'),
        content: Text(
          'Delete ${formatWeight(record.weightKg, unit: _weightUnit)} recorded on ${_date(record.measuredOn)}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('weight_record_confirm_delete'),
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final repositories = _repositories;
    if (repositories == null || !_deletingIds.add(record.id)) return;
    try {
      final result = await repositories.records.delete(
        record.id,
        expectedUpdatedAt: record.updatedAt,
      );
      if (!mounted) return;
      if (result is WeightFailure<void>) {
        _showMessage(_message(result.kind, subject: 'measurement'));
        if (result.kind == WeightFailureKind.conflict) await _load();
        return;
      }
      final owner = repositories.currentUserId;
      if (owner != null && _records.firstOrNull?.id == record.id) {
        await _cache.clear(owner);
        if (!mounted) return;
      }
      StepNotificationCoordinatorScope.refreshMetricsIfPresent(context);
      await _load();
      if (mounted) {
        _showMessage(
          _loadError == null ? 'Measurement deleted.' : 'Measurement deleted, but the latest list could not be reloaded.',
        );
      }
    } on Object {
      if (mounted) {
        _showMessage(
          _message(WeightFailureKind.unexpected, subject: 'measurement'),
        );
      }
    } finally {
      _deletingIds.remove(record.id);
    }
  }

  String _message(
    WeightFailureKind kind, {
    required String subject,
  }) => switch (kind) {
    WeightFailureKind.unauthenticated => 'Sign in again to access $subject.',
    WeightFailureKind.ownershipMismatch || WeightFailureKind.permissionDenied =>
      '$subject is unavailable for this account.',
    WeightFailureKind.notFound =>
      'The $subject no longer exists. Refresh to continue.',
    WeightFailureKind.invalidData => 'Saved $subject data could not be read.',
    WeightFailureKind.conflict =>
      'The $subject changed elsewhere. Refresh and try again.',
    WeightFailureKind.unavailable || WeightFailureKind.unexpected =>
      '$subject is temporarily unavailable. Please retry.',
  };

  String _date(DateTime value) =>
      MaterialLocalizations.of(context).formatMediumDate(value);

  void _showMessage(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  String _targetStatus(WeightRecord latest, WeightGoal goal) {
    final difference = latest.weightKg - goal.targetWeightKg;
    if (difference.abs() < 0.005) return 'At your target';
    final amount = formatWeight(difference.abs(), unit: _weightUnit);
    return difference > 0
        ? '$amount above your target'
        : '$amount below your target';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Weight Management')),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: _load,
        child: SingleChildScrollView(
          key: const Key('weight_management_scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSizes.pageContentReading,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
                      child: Center(
                        child: AppLoadingIndicator(
                          key: Key('weight_loading'),
                          message: 'Loading weight data…',
                          presentation: LoadingPresentation.page,
                        ),
                      ),
                    )
                  else if (_loadError != null)
                    _ErrorCard(message: _loadError!, onRetry: _load)
                  else ...[
                    if (_latestWeightFromCache &&
                        _latestWeightCachedAt != null) ...[
                      CachedDataBanner(
                        key: const Key('weight_cached_banner'),
                        cachedAt: _latestWeightCachedAt!,
                        detail: 'Latest weight measurement',
                        retryKey: const Key('weight_cached_retry'),
                        onRetry: _loading ? null : _load,
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    _overviewCard(context),
                    const SizedBox(height: AppSpacing.md),
                    _bmiCard(context),
                    const SizedBox(height: AppSpacing.md),
                    _goalCard(context),
                    const SizedBox(height: AppSpacing.lg),
                    _historySection(context),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _overviewCard(BuildContext context) {
    final latest = _records.firstOrNull;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final isDark = theme.brightness == Brightness.dark;
    final targetReached =
        latest != null &&
        _goal != null &&
        (latest.weightKg - _goal!.targetWeightKg).abs() < 0.005;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AmbientMotionHost(
            key: const Key('weight_overview_motion_host'),
            visible: widget.visible,
            duration: FitTrackMotion.ambientDrift,
            isolateRepaint: false,
            builder: (context, sharedProgress) => FitTrackAmbientBackdrop(
              key: const Key('weight_overview_motion_backdrop'),
              progress: sharedProgress,
              primaryStyle: FitTrackAmbientStyle.animatedGradient,
              secondaryStyle: targetReached
                  ? FitTrackAmbientStyle.energyPulse
                  : null,
              accentColor: targetReached
                  ? (semantic?.success ?? colors.primary)
                  : colors.primary,
              intensity: targetReached ? 0.42 : 0.34,
              opacity: isDark ? 0.14 : 0.08,
              borderRadius: BorderRadius.circular(AppRadii.control),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              visible: widget.visible,
              child: SectionHeader(
                leading: ExcludeSemantics(
                  child: Icon(
                    Icons.monitor_weight_outlined,
                    color: colors.primary,
                  ),
                ),
                title: 'Latest measurement',
                subtitle: 'Your weight history is private to your account.',
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (latest == null) ...[
            Text('No weight recorded', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.xs),
            const Text('Log a measurement to start your weight history.'),
          ] else ...[
            Text(
              formatWeight(latest.weightKg, unit: _weightUnit),
              key: const Key('weight_latest_value'),
              style: AppTypography.metricLarge(theme.brightness)
                  .copyWith(color: theme.colorScheme.primary),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Measured ${_date(latest.measuredOn)}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (_goal != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                _targetStatus(latest, _goal!),
                key: const Key('weight_target_difference'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
          const SizedBox(height: AppSpacing.md),
          AppActionButton(
            key: const Key('weight_log_measurement'),
            label: 'Log a measurement',
            leadingIcon: Icons.add,
            expand: true,
            onPressed: _repositories == null ? null : _openRecordForm,
          ),
        ],
      ),
    );
  }

  Widget _bmiCard(BuildContext context) {
    final theme = Theme.of(context);
    final latest = _records.firstOrNull;
    final result = latest == null || _personalProfile?.heightCm == null
        ? null
        : BmiCalculator.forProfile(
            latestWeight: latest,
            profile: _personalProfile,
          );
    final available = result is BmiAvailable ? result : null;
    final eligibility = available == null
        ? null
        : bmiAgeEligibility(_personalProfile?.dateOfBirth);
    final category = eligibility == BmiAgeEligibility.adult
        ? adultBmiCategory(available!.value)
        : null;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            leading: ExcludeSemantics(
              child: Icon(
                Icons.health_and_safety_outlined,
                color: theme.colorScheme.primary,
              ),
            ),
            title: 'Body mass index (BMI)',
            subtitle: 'Calculated from your latest weight and Profile height.',
          ),
          const SizedBox(height: AppSpacing.md),
          if (_profileLoading)
            const AppLoadingIndicator(
              message: 'Loading profile height…',
              presentation: LoadingPresentation.inline,
            )
          else if (_profileError != null)
            _bmiUnavailable(
              context,
              _profileError!,
              canOpenProfile: true,
              isError: true,
            )
          else if (latest == null)
            _bmiUnavailable(
              context,
              'Record a weight measurement to calculate BMI.',
              canOpenProfile: false,
            )
          else if (_personalProfile == null ||
              _personalProfile!.heightCm == null)
            _bmiUnavailable(
              context,
              'Height is not set in your Profile. Add height to calculate BMI.',
              canOpenProfile: true,
            )
          else if (result is BmiUnavailable)
            _bmiUnavailable(
              context,
              result.reason == BmiUnavailableReason.invalidMeasurement
                  ? 'BMI cannot be calculated because the saved height or weight is outside the supported range.'
                  : 'BMI is unavailable because a required measurement is missing.',
              canOpenProfile:
                  result.reason == BmiUnavailableReason.invalidMeasurement,
            )
          else ...[
            Text(
              available!.value.toStringAsFixed(1),
              key: const Key('weight_bmi_value'),
              semanticsLabel: 'BMI ${available.value.toStringAsFixed(2)}',
              style: AppTypography.metricLarge(theme.brightness)
                  .copyWith(color: theme.colorScheme.primary),
            ),
            const SizedBox(height: AppSpacing.xs),
            if (eligibility == BmiAgeEligibility.adult && category != null) ...[
              _bmiCategoryRow(context, category),
              const SizedBox(height: AppSpacing.md),
              BmiRangeIndicator(bmi: available.value),
            ] else
              Text(
                eligibility == BmiAgeEligibility.under18
                    ? 'Adult BMI categories are not shown for people under 18. Age-specific interpretation is needed.'
                    : 'Date of birth is not set in Profile, so adult classification is unavailable.',
                key: const Key('weight_bmi_classification_unavailable'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'BMI is a general screening measure and does not independently determine a person’s health.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (eligibility == BmiAgeEligibility.unknown) ...[
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppActionButton(
                  label: 'Update Profile details',
                  variant: AppButtonVariant.text,
                  leadingIcon: Icons.person_outline,
                  onPressed: _profileRepositories == null
                      ? null
                      : _openProfileEditor,
                ),
              ),
            ],
            if (_records.length > 1) ...[
              const Divider(height: AppSpacing.xl),
              Text('Recent BMI estimates', style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Historical estimates use your currently saved Profile height, not a historical height record.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              for (final record in _records.skip(1).take(3))
                _historicalBmiRow(context, record),
            ],
          ],
        ],
      ),
    );
  }

  Widget _bmiUnavailable(
    BuildContext context,
    String message, {
    required bool canOpenProfile,
    bool isError = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (isError)
        _InlineErrorBanner(
          message: message,
          messageKey: const Key('weight_bmi_unavailable'),
        )
      else
        Text(message, key: const Key('weight_bmi_unavailable')),
      if (_profileError != null) ...[
        const SizedBox(height: AppSpacing.xs),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: AppActionButton(
            label: 'Retry BMI data',
            variant: AppButtonVariant.text,
            onPressed: _load,
          ),
        ),
      ],
      if (canOpenProfile) ...[
        const SizedBox(height: AppSpacing.xs),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: AppActionButton(
            label: 'Open Profile',
            variant: AppButtonVariant.text,
            leadingIcon: Icons.person_outline,
            onPressed: _profileRepositories == null ? null : _openProfileEditor,
          ),
        ),
      ],
    ],
  );

  Widget _bmiCategoryRow(BuildContext context, AdultBmiCategory category) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final (icon, accent) = switch (category) {
      AdultBmiCategory.underweight => (
        Icons.south_east_rounded,
        semantic?.info ?? colors.primary,
      ),
      AdultBmiCategory.healthyWeight => (
        Icons.check_circle_outline,
        semantic?.success ?? colors.primary,
      ),
      AdultBmiCategory.overweight => (
        Icons.north_east_rounded,
        semantic?.warning ?? colors.secondary,
      ),
      AdultBmiCategory.obesity => (Icons.warning_amber_rounded, colors.error),
    };
    return Row(
      children: [
        ExcludeSemantics(
          child: Icon(icon, size: AppIconSizes.standard, color: accent),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            adultBmiCategoryLabel(category),
            key: const Key('weight_bmi_category'),
            style: theme.textTheme.titleMedium,
          ),
        ),
      ],
    );
  }

  Widget _historicalBmiRow(BuildContext context, WeightRecord record) {
    final theme = Theme.of(context);
    final result = BmiCalculator.forProfile(
      latestWeight: record,
      profile: _personalProfile,
    );
    final value = result is BmiAvailable
        ? '${result.value.toStringAsFixed(1)} BMI'
        : 'Unavailable';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              _date(record.measuredOn),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(
              value,
              key: Key('historical_bmi_${record.id}'),
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _goalCard(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            leading: ExcludeSemantics(
              child: Icon(
                Icons.flag_outlined,
                size: AppIconSizes.standard,
                color: theme.colorScheme.secondary,
              ),
            ),
            title: 'Weight goal',
            subtitle: 'A target you choose for yourself.',
          ),
          const SizedBox(height: AppSpacing.md),
          if (_goalError != null) ...[
            _InlineErrorBanner(message: _goalError!),
            const SizedBox(height: AppSpacing.sm),
          ],
          Text(
            _goalError != null
                ? 'Unavailable'
                : _goal == null
                ? 'Not set'
                : formatWeight(_goal!.targetWeightKg, unit: _weightUnit),
            key: const Key('weight_goal_value'),
            style: _goal != null && _goalError == null
                ? AppTypography.metricMedium(theme.brightness)
                : theme.textTheme.titleLarge,
          ),
          if (_goal != null && _goalError == null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Goal start date: ${_date(_goal!.goalCreatedOn)}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          AppActionButton(
            key: const Key('weight_manage_goal'),
            label: _goal == null ? 'Set weight goal' : 'Edit weight goal',
            variant: AppButtonVariant.secondary,
            leadingIcon: Icons.edit_outlined,
            expand: true,
            onPressed: _repositories == null || _goalError != null
                ? null
                : _openGoalForm,
          ),
          if (_goalError != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppActionButton(
                label: 'Retry goal load',
                variant: AppButtonVariant.text,
                onPressed: _load,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _historySection(BuildContext context) {
    final theme = Theme.of(context);
    final isLargeText = MediaQuery.textScalerOf(context).scale(16) > 22;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Recent measurements',
          subtitle: 'Newest first · loaded in small pages',
          action: IconButton(
            tooltip: 'Refresh measurements',
            constraints: const BoxConstraints(
              minWidth: AppSizes.iconButton,
              minHeight: AppSizes.iconButton,
            ),
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: AppActionButton(
            key: const Key('weight_open_full_history'),
            label: 'View full weight history',
            variant: AppButtonVariant.text,
            leadingIcon: Icons.history,
            onPressed: _openWeightHistory,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (_latestWeightFromCache) ...[
          AppCard(
            color: theme.colorScheme.surfaceContainerLow,
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Text(
              'Showing your latest cached measurement only. Older weight history requires a connection.',
              key: const Key('weight_cached_history_notice'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (_records.isEmpty)
          AppCard(
            child: Column(
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.monitor_weight_outlined,
                    size: AppIconSizes.emptyState,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                const Text('No measurements yet.', textAlign: TextAlign.center),
                const SizedBox(height: AppSpacing.sm),
                AppActionButton(
                  key: const Key('weight_empty_add'),
                  label: 'Add your first measurement',
                  variant: AppButtonVariant.text,
                  leadingIcon: Icons.add,
                  onPressed: _openRecordForm,
                ),
              ],
            ),
          )
        else
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < _records.length; index++) ...[
                  if (index > 0)
                    Divider(height: 1, color: theme.colorScheme.outlineVariant),
                  _measurementRow(context, _records[index], isLargeText),
                ],
              ],
            ),
          ),
        if (_historyError != null) ...[
          const SizedBox(height: AppSpacing.sm),
          _InlineErrorBanner(
            message: _historyError!,
            messageKey: const Key('weight_history_error'),
          ),
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppActionButton(
              label: 'Retry loading more',
              variant: AppButtonVariant.text,
              onPressed: _loadMore,
            ),
          ),
        ],
        if (_loadingMore) ...[
          const SizedBox(height: AppSpacing.md),
          const Center(
            child: AppLoadingIndicator(
              key: Key('weight_loading_more'),
              message: 'Loading older measurements…',
              presentation: LoadingPresentation.inline,
            ),
          ),
        ] else if (_hasMore) ...[
          const SizedBox(height: AppSpacing.sm),
          AppActionButton(
            key: const Key('weight_load_more'),
            label: 'Load more measurements',
            variant: AppButtonVariant.secondary,
            leadingIcon: Icons.expand_more,
            expand: true,
            onPressed: _loadMore,
          ),
        ],
      ],
    );
  }

  Widget _measurementRow(
    BuildContext context,
    WeightRecord record,
    bool isLargeText,
  ) {
    final theme = Theme.of(context);
    final actions = Wrap(
      alignment: WrapAlignment.end,
      children: [
        IconButton(
          tooltip: 'Edit measurement from ${_date(record.measuredOn)}',
          key: Key('weight_edit_${record.id}'),
          constraints: const BoxConstraints(
            minWidth: AppSizes.iconButton,
            minHeight: AppSizes.iconButton,
          ),
          onPressed: () => _openRecordForm(record: record),
          icon: const Icon(Icons.edit_outlined),
        ),
        IconButton(
          tooltip: 'Delete measurement from ${_date(record.measuredOn)}',
          key: Key('weight_delete_${record.id}'),
          constraints: const BoxConstraints(
            minWidth: AppSizes.iconButton,
            minHeight: AppSizes.iconButton,
          ),
          onPressed: () => _deleteRecord(record),
          icon: const Icon(Icons.delete_outline),
        ),
      ],
    );
    final details = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Icon(Icons.scale_outlined, color: theme.colorScheme.primary),
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                formatWeight(record.weightKg, unit: _weightUnit),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                _date(record.measuredOn),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stackActions = isLargeText || constraints.maxWidth < 280;
          if (stackActions) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                details,
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: actions,
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: details),
              actions,
            ],
          );
        },
      ),
    );
  }
}

class _InlineErrorBanner extends StatelessWidget {
  const _InlineErrorBanner({required this.message, this.messageKey});

  final String message;
  final Key? messageKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Icon(Icons.error_outline, color: colors.onErrorContainer),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                message,
                key: messageKey,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onErrorContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Icon(
            Icons.cloud_off_outlined,
            size: AppIconSizes.large,
            color: Theme.of(context).colorScheme.error,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        _InlineErrorBanner(
          message: message,
          messageKey: const Key('weight_load_error'),
        ),
        const SizedBox(height: AppSpacing.md),
        AppActionButton(
          key: const Key('weight_retry_load'),
          label: 'Retry',
          variant: AppButtonVariant.secondary,
          expand: true,
          onPressed: onRetry,
        ),
      ],
    ),
  );
}
