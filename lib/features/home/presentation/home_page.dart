import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../auth/domain/auth_session.dart';
import '../../auth/domain/auth_session_controller.dart';
import '../../auth/presentation/auth_repository_scope.dart';
import '../../hydration/presentation/hydration_page.dart';
import '../../hydration/presentation/hydration_repository_scope.dart';
import '../../profile/domain/fitness_profile.dart';
import '../../profile/domain/profile_data_repositories.dart';
import '../../profile/domain/profile_data_result.dart';
import '../../profile/domain/profile_values.dart';
import '../../profile/presentation/profile_repository_scope.dart';
import '../../steps/domain/daily_step_record.dart';
import '../../steps/presentation/automatic_step_tracker_controller.dart';
import '../../steps/presentation/automatic_step_tracker_scope.dart';
import '../../steps/presentation/daily_steps_page.dart';
import '../../steps/presentation/daily_steps_repository_scope.dart';
import '../../weight/presentation/weight_management_page.dart';
import '../../weight/presentation/weight_repository_scope.dart';
import '../domain/home_dashboard.dart';
import '../domain/home_dashboard_repository.dart';
import 'home_dashboard_content.dart';
import 'home_dashboard_repository_scope.dart';

/// Daily overview built from the shared dashboard aggregation service.
class HomePage extends StatefulWidget {
  const HomePage({
    this.visible = true,
    this.refreshVersion = 0,
    this.dashboardRepository,
    this.trackingController,
    this.clock,
    this.timerFactory,
    this.onOpenWorkouts,
    this.onOpenNutrition,
    this.onOpenProgress,
    super.key,
  });

  final bool visible;
  final int refreshVersion;
  final HomeDashboardRepository? dashboardRepository;
  final AutomaticStepTrackerController? trackingController;
  final DateTime Function()? clock;
  final Timer Function(Duration, void Function())? timerFactory;
  final VoidCallback? onOpenWorkouts;
  final VoidCallback? onOpenNutrition;
  final VoidCallback? onOpenProgress;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final ScrollController _scrollController = ScrollController();
  Timer? _dateBoundaryTimer;
  HomeDashboardRepository? _repository;
  AuthSessionController? _sessionController;
  AutomaticStepTrackerController? _trackingController;
  ProfileDataRepositories? _profileRepositories;
  StreamSubscription<String?>? _ownerSubscription;
  HomeDashboardDailySummary? _summary;
  String? _displayName;
  WeightUnit _weightUnit = WeightUnit.kg;
  String? _loadError;
  String? _knownOwner;
  bool _loading = true;
  bool _repositoryInitialized = false;
  bool _profileRepositoriesInitialized = false;
  bool _navigating = false;
  int _loadRevision = 0;
  int _profileRevision = 0;
  int _weightUnitRevision = 0;
  DateTime? _lastDailyRequestDate;
  DateTime? _automaticBoundaryRefreshAt;
  DateTime? _automaticBoundaryRefreshDate;

  DateTime _now() => (widget.clock ?? DateTime.now)();
  DateTime _calendarDay(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  @override
  void initState() {
    super.initState();
    _scheduleDateBoundaryRefresh();
  }

  void _scheduleDateBoundaryRefresh() {
    _dateBoundaryTimer?.cancel();
    final now = _now();
    final nextDate = DateTime(now.year, now.month, now.day + 1);
    void refreshDateBoundary() {
      if (!mounted) return;
      final current = _now();
      final dateChanged =
          current.year != now.year ||
          current.month != now.month ||
          current.day != now.day;
      if (dateChanged && _lastDailyRequestDate != _calendarDay(current)) {
        _automaticBoundaryRefreshAt = current;
        _automaticBoundaryRefreshDate = _calendarDay(current);
        unawaited(_refreshOverview());
      }
      _scheduleDateBoundaryRefresh();
    }

    _dateBoundaryTimer = (widget.timerFactory ?? Timer.new)(
      nextDate.difference(now),
      refreshDateBoundary,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final profileRepositories = ProfileRepositoryScope.maybeOf(context);
    final profileRepositoriesChanged =
        !_profileRepositoriesInitialized ||
        !identical(profileRepositories, _profileRepositories);
    if (profileRepositoriesChanged) {
      _profileRepositoriesInitialized = true;
      _profileRepositories = profileRepositories;
    }

    final repository =
        widget.dashboardRepository ??
        HomeDashboardRepositoryScope.maybeOf(context);
    var triggeredDashboardLoad = false;
    if (!_repositoryInitialized || !identical(repository, _repository)) {
      _repositoryInitialized = true;
      _ownerSubscription?.cancel();
      _loadRevision++;
      _repository = repository;
      _knownOwner = repository?.currentUserId();
      _summary = null;
      _loadError = null;
      _loading = true;
      _ownerSubscription = repository?.authenticatedUserChanges?.listen(
        (_) => _checkAccountIdentity(),
      );
      triggeredDashboardLoad = true;
      unawaited(_loadDashboard());
    }

    final controller = AuthRepositoryScope.maybeControllerOf(context);
    if (!identical(controller, _sessionController)) {
      _sessionController = controller;
      _loadDisplayName();
    }

    final tracker =
        widget.trackingController ?? AutomaticStepTrackerScope.maybeOf(context);
    if (!identical(tracker, _trackingController)) {
      _trackingController?.removeListener(_handleTrackingChanged);
      _trackingController = tracker;
      _trackingController?.addListener(_handleTrackingChanged);
    }

    if (profileRepositoriesChanged && !triggeredDashboardLoad) {
      unawaited(_loadPreferredWeightUnit());
    }
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final repositoryChanged =
        oldWidget.dashboardRepository != widget.dashboardRepository;
    final refreshVersionChanged =
        oldWidget.refreshVersion != widget.refreshVersion;
    if (repositoryChanged || refreshVersionChanged) {
      final repository =
          widget.dashboardRepository ??
          HomeDashboardRepositoryScope.maybeOf(context);
      if (!identical(repository, _repository)) {
        _ownerSubscription?.cancel();
        _repository = repository;
        _knownOwner = repository?.currentUserId();
        _ownerSubscription = repository?.authenticatedUserChanges?.listen(
          (_) => _checkAccountIdentity(),
        );
        _summary = null;
      }
      final boundaryRefreshJustRan =
          !repositoryChanged &&
          refreshVersionChanged &&
          _consumeRecentBoundaryRefresh();
      if (!boundaryRefreshJustRan) {
        unawaited(_loadDashboard());
      }
      if (repositoryChanged) {
        _automaticBoundaryRefreshAt = null;
        _automaticBoundaryRefreshDate = null;
        _loadDisplayName();
      }
    }
    if (!identical(oldWidget.trackingController, widget.trackingController)) {
      final tracker =
          widget.trackingController ??
          AutomaticStepTrackerScope.maybeOf(context);
      if (!identical(tracker, _trackingController)) {
        _trackingController?.removeListener(_handleTrackingChanged);
        _trackingController = tracker;
        _trackingController?.addListener(_handleTrackingChanged);
      }
    }
  }

  void _handleTrackingChanged() {
    if (!mounted || _summary == null) return;
    setState(() {});
  }

  HomeDashboardDailySummary _applyLiveSteps(HomeDashboardDailySummary base) {
    final live = _trackingController?.snapshot;
    final knownOwner = _knownOwner;
    if (live == null ||
        knownOwner == null ||
        live.ownerUserId == null ||
        live.ownerUserId != knownOwner.toLowerCase() ||
        live.activeDate != base.date ||
        live.todaySteps == null) {
      return base;
    }
    final stepsSection = base.steps;
    if (stepsSection is! HomeDashboardAvailable<HomeDashboardStepsSummary>) {
      return base;
    }
    final stepsValue = stepsSection.value;
    final baseRecord = stepsValue.record;

    bool shouldOverlay = false;
    if (baseRecord == null) {
      shouldOverlay =
          live.isEnabled &&
          live.todaySteps! > 0 &&
          (!live.isManualBaseline || live.lastSyncedUpdatedAt == null);
    } else if (baseRecord.source == StepRecordingSource.manual) {
      shouldOverlay =
          live.manualBaselineUpdatedAt != null &&
          live.manualBaselineUpdatedAt!.isAtSameMomentAs(
            baseRecord.updatedAt,
          ) &&
          live.todaySteps! != baseRecord.stepCount;
    } else if (baseRecord.source == StepRecordingSource.device) {
      shouldOverlay =
          live.todaySteps! != baseRecord.stepCount &&
          live.checkpointUpdatedAt != null &&
          !live.checkpointUpdatedAt!.isBefore(baseRecord.updatedAt) &&
          (live.lastSyncedUpdatedAt == null ||
              !baseRecord.updatedAt.isAfter(live.lastSyncedUpdatedAt!));
    }

    if (!shouldOverlay) return base;

    final ts = (live.checkpointUpdatedAt ?? _now()).toUtc();
    final overlayRecord = DailyStepRecord(
      id: baseRecord?.id ?? '00000000-0000-4000-8000-000000000000',
      ownerUserId: knownOwner,
      calendarDate: base.date,
      stepCount: live.todaySteps!,
      source: StepRecordingSource.device,
      createdAt: baseRecord?.createdAt ?? ts,
      updatedAt: baseRecord != null && baseRecord.updatedAt.isAfter(ts)
          ? baseRecord.updatedAt
          : ts,
    );
    return HomeDashboardDailySummary(
      date: base.date,
      workouts: base.workouts,
      nutrition: base.nutrition,
      hydration: base.hydration,
      steps: HomeDashboardAvailable(
        HomeDashboardStepsSummary(record: overlayRecord, goal: stepsValue.goal),
        partial: stepsSection.partial,
      ),
      weight: base.weight,
      fitnessTargets: base.fitnessTargets,
    );
  }

  bool _consumeRecentBoundaryRefresh() {
    final refreshedAt = _automaticBoundaryRefreshAt;
    final refreshedDate = _automaticBoundaryRefreshDate;
    final now = _now();
    final sameDate =
        refreshedDate != null && refreshedDate == _calendarDay(now);
    final recent =
        refreshedAt != null &&
        now.difference(refreshedAt).abs() <= const Duration(seconds: 2);
    _automaticBoundaryRefreshAt = null;
    _automaticBoundaryRefreshDate = null;
    return sameDate && recent;
  }

  @override
  void dispose() {
    _loadRevision++;
    _profileRevision++;
    _weightUnitRevision++;
    _dateBoundaryTimer?.cancel();
    _trackingController?.removeListener(_handleTrackingChanged);
    _scrollController.dispose();
    unawaited(_ownerSubscription?.cancel());
    super.dispose();
  }

  void _checkAccountIdentity() {
    final owner = _repository?.currentUserId();
    if (owner == _knownOwner) return;
    _knownOwner = owner;
    _loadRevision++;
    _profileRevision++;
    _weightUnitRevision++;
    setState(() {
      _summary = null;
      _displayName = null;
      _weightUnit = WeightUnit.kg;
      _loadError = null;
      _loading = true;
    });
    _loadDisplayName();
    unawaited(_loadPreferredWeightUnit());
    unawaited(_loadDashboard());
  }

  Future<void> _loadPreferredWeightUnit() async {
    final revision = ++_weightUnitRevision;
    final fitnessRepository = _profileRepositories?.fitnessProfile;
    if (fitnessRepository == null) {
      if (mounted && _weightUnit != WeightUnit.kg) {
        setState(() => _weightUnit = WeightUnit.kg);
      }
      return;
    }
    final owner = fitnessRepository.currentUserId;
    final dashboardOwner = _repository?.currentUserId();
    if (owner == null || (dashboardOwner != null && dashboardOwner != owner)) {
      if (mounted && _weightUnit != WeightUnit.kg) {
        setState(() => _weightUnit = WeightUnit.kg);
      }
      return;
    }
    var nextUnit = WeightUnit.kg;
    try {
      final result = await fitnessRepository.loadCurrentFitnessProfile();
      if (!mounted || revision != _weightUnitRevision) return;
      final currentDashboardOwner = _repository?.currentUserId();
      if (fitnessRepository.currentUserId == owner &&
          (currentDashboardOwner == null || currentDashboardOwner == owner) &&
          result is ProfileDataSuccess<FitnessProfile?>) {
        final profile = result.value;
        if (profile != null && profile.userId == owner) {
          nextUnit = profile.preferredWeightUnit;
        }
      }
    } on Object {
      if (!mounted || revision != _weightUnitRevision) return;
      nextUnit = WeightUnit.kg;
    }
    if (!mounted || revision != _weightUnitRevision) return;
    if (_weightUnit != nextUnit) {
      setState(() => _weightUnit = nextUnit);
    }
  }

  Future<void> _loadDisplayName() async {
    final revision = ++_profileRevision;
    final controller = _sessionController;
    if (controller == null ||
        controller.status != AuthSessionStatus.authenticated) {
      if (mounted) setState(() => _displayName = null);
      return;
    }
    final AuthAccountResult result;
    try {
      result = await controller.getAccountProfile();
    } on Object {
      if (!mounted || revision != _profileRevision) return;
      setState(() => _displayName = null);
      return;
    }
    if (!mounted || revision != _profileRevision) return;
    final name = result is AuthAccountLoaded
        ? result.profile.fullName?.trim()
        : null;
    setState(() => _displayName = name == null || name.isEmpty ? null : name);
  }

  Future<void> _loadDashboard() async {
    final repository = _repository;
    final revision = ++_loadRevision;
    final owner = repository?.currentUserId();
    final selectedDate = _now();
    _lastDailyRequestDate = _calendarDay(selectedDate);
    setState(() {
      _loading = true;
      _loadError = null;
      if (owner != _knownOwner) {
        _knownOwner = owner;
        _summary = null;
        _displayName = null;
        _weightUnit = WeightUnit.kg;
      }
    });
    unawaited(_loadPreferredWeightUnit());
    if (repository == null) {
      if (!mounted || revision != _loadRevision) return;
      setState(() {
        _loading = false;
        _loadError = 'Daily dashboard data is unavailable right now.';
      });
      return;
    }

    final HomeDashboardLoadResult result;
    try {
      result = await repository.loadDaily(selectedDate);
    } on Object {
      if (!mounted || revision != _loadRevision) return;
      setState(() {
        _loading = false;
        _loadError = 'Today’s dashboard could not be loaded. Try again.';
      });
      return;
    }
    if (!mounted || revision != _loadRevision) return;
    if (repository.currentUserId() != owner) {
      _checkAccountIdentity();
      return;
    }
    switch (result) {
      case HomeDashboardLoaded(:final summary):
        setState(() {
          _summary = summary;
          _loading = false;
          _loadError = null;
        });
      case HomeDashboardLoadFailure():
        setState(() {
          _loading = false;
          _loadError = 'Today’s dashboard could not be loaded. Try again.';
        });
      case HomeDashboardSuperseded():
        if (repository.currentUserId() != _knownOwner) {
          _checkAccountIdentity();
        }
    }
  }

  Future<void> _refreshOverview() async {
    await _loadDashboard();
  }

  Future<T?> _pushRoute<T>(Route<T> route) async {
    if (_navigating || !mounted) return null;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return null;
    _navigating = true;
    try {
      return await Navigator.of(context).push<T>(route);
    } finally {
      _navigating = false;
    }
  }

  void _openWorkouts() {
    if (_navigating || !mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final onOpenWorkouts = widget.onOpenWorkouts;
    if (onOpenWorkouts != null) {
      onOpenWorkouts();
    } else {
      _showUnavailableFeature('Workouts');
    }
  }

  void _openNutrition() {
    if (_navigating || !mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final onOpenNutrition = widget.onOpenNutrition;
    if (onOpenNutrition != null) {
      onOpenNutrition();
    } else {
      _showUnavailableFeature('Nutrition');
    }
  }

  Future<void> _openHydration() async {
    if (_navigating || !mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    await _pushRoute<void>(
      MaterialPageRoute<void>(
        builder: (_) => HydrationPage(
          entryRepository: HydrationRepositoryScope.entriesOf(context),
          goalRepository: HydrationRepositoryScope.goalsOf(context),
        ),
      ),
    );
    if (mounted) await _refreshOverview();
  }

  Future<void> _openSteps() async {
    if (_navigating || !mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    await _pushRoute<void>(
      MaterialPageRoute<void>(
        builder: (_) => DailyStepsPage(
          repository: DailyStepsRepositoryScope.maybeOf(context),
          trackingController: _trackingController,
        ),
      ),
    );
    if (mounted) await _refreshOverview();
  }

  Future<void> _openWeight() async {
    if (_navigating || !mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    await _pushRoute<void>(
      MaterialPageRoute<void>(
        builder: (_) => WeightManagementPage(
          repositories: WeightRepositoryScope.maybeOf(context),
        ),
      ),
    );
    if (mounted) await _refreshOverview();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final brand = context.brandColors;
    final date = _now();
    final summary = _summary;
    final backgroundGradientColors = isDark
        ? [
            AppColors.midnightNavy.withValues(alpha: 0.78),
            AppColors.darkSurfaceElevated.withValues(alpha: 0.45),
            brand.electricLime.withValues(alpha: 0.16),
          ]
        : [
            AppColors.lightSurfaceRaised.withValues(alpha: 0.72),
            AppColors.dataBlue.withValues(alpha: 0.22),
            AppColors.midnightNavy.withValues(alpha: 0.14),
          ];
    final headerDecoration = BoxDecoration(
      color: isDark
          ? AppColors.midnightNavy.withValues(alpha: 0.56)
          : AppColors.lightSurfaceLow.withValues(alpha: 0.72),
      borderRadius: BorderRadius.circular(AppRadii.card),
      border: Border.all(
        color: isDark
            ? brand.electricLime.withValues(alpha: 0.18)
            : theme.colorScheme.outlineVariant.withValues(alpha: 0.42),
      ),
    );

    return AmbientMotionHost(
      visible: widget.visible,
      duration: FitTrackMotion.ambientDrift,
      isolateRepaint: false,
      child: FitTrackAmbientBackdrop(
        key: const Key('home_dashboard_background_backdrop'),
        primaryStyle: FitTrackAmbientStyle.animatedGradient,
        gradientColors: backgroundGradientColors,
        intensity: isDark ? 0.60 : 0.48,
        opacity: isDark ? 0.14 : 0.10,
        visible: widget.visible,
        child: RefreshIndicator(
          onRefresh: _refreshOverview,
          child: SingleChildScrollView(
            key: const Key('home_dashboard_scroll_view'),
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentWide,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FitTrackAmbientBackdrop(
                      key: const Key('home_header_motion_backdrop'),
                      primaryStyle: FitTrackAmbientStyle.flowingLines,
                      accentColor: isDark
                          ? brand.electricLime
                          : AppColors.midnightNavy,
                      secondaryAccentColor: isDark
                          ? AppColors.darkDataBlue
                          : brand.electricLime,
                      intensity: isDark ? 0.68 : 0.72,
                      opacity: isDark ? 0.15 : 0.14,
                      visible: widget.visible,
                      staticBackgroundDecoration: headerDecoration,
                      borderRadius: BorderRadius.circular(AppRadii.card),
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final compact = constraints.maxWidth < 480;
                          final introduction = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _displayName == null
                                    ? 'Welcome back'
                                    : 'Welcome, $_displayName',
                                key: const Key('home_welcome_heading'),
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                MaterialLocalizations.of(context)
                                    .formatFullDate(date),
                                key: const Key('home_dashboard_date'),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          );
                          final refresh = IconButton(
                            key: const Key('home_dashboard_refresh'),
                            tooltip: 'Refresh dashboard',
                            onPressed: _loading
                                ? null
                                : () => _refreshOverview(),
                            icon: const Icon(Icons.refresh_rounded),
                          );
                          final brandWell = ExcludeSemantics(
                            child: SizedBox.square(
                              key: const Key('home_header_brand_well'),
                              dimension: AppSizes.compactIconWell,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: brand.surface,
                                  borderRadius: BorderRadius.circular(
                                    AppRadii.control,
                                  ),
                                  border: isDark
                                      ? Border.all(
                                          color: brand.electricLime.withValues(
                                            alpha: 0.35,
                                          ),
                                        )
                                      : null,
                                ),
                                child: Icon(
                                  Icons.home_rounded,
                                  color: brand.electricLime,
                                  size: AppIconSizes.standard,
                                ),
                              ),
                            ),
                          );
                          if (compact) {
                            final scaledBody = MediaQuery.textScalerOf(context)
                                .scale(14);
                            if (scaledBody >= 22) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [brandWell, refresh],
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  introduction,
                                ],
                              );
                            }
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                brandWell,
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(child: introduction),
                                refresh,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              brandWell,
                              const SizedBox(width: AppSpacing.md),
                              Expanded(child: introduction),
                              refresh,
                            ],
                          );
                        },
                      ),
                    ),
                    if (_loading && summary != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      const LinearProgressIndicator(
                        key: Key('home_dashboard_refreshing'),
                        semanticsLabel: 'Refreshing dashboard',
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    if (_loading && summary == null)
                      const HomeDashboardLoadingContent(
                        key: Key('home_dashboard_loading_content'),
                      )
                    else if (summary == null)
                      _DashboardErrorState(
                        message:
                            _loadError ??
                            'Today’s dashboard could not be loaded. Try again.',
                        onRetry: _loadDashboard,
                        onOpenWorkouts:
                            widget.onOpenWorkouts ??
                            () => _showUnavailableFeature('Workouts'),
                        onOpenNutrition:
                            widget.onOpenNutrition ??
                            () => _showUnavailableFeature('Nutrition'),
                        onOpenHydration: _openHydration,
                        onOpenSteps: _openSteps,
                        onOpenWeight: _openWeight,
                        onOpenProgress:
                            widget.onOpenProgress ??
                            () => _showUnavailableFeature('Progress'),
                      )
                    else
                      HomeDashboardContent(
                        summary: _applyLiveSteps(summary),
                        weightUnit: _weightUnit,
                        onOpenWorkouts: _openWorkouts,
                        onOpenNutrition: _openNutrition,
                        onOpenHydration: _openHydration,
                        onOpenSteps: _openSteps,
                        onOpenWeight: _openWeight,
                      ),
                    if (_loadError != null && summary != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      _DashboardInlineError(
                        message: _loadError!,
                        onRetry: _loadDashboard,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.xl),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showUnavailableFeature(String feature) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Open $feature from the navigation bar.')),
    );
  }
}

class _DashboardErrorState extends StatelessWidget {
  const _DashboardErrorState({
    required this.message,
    required this.onRetry,
    required this.onOpenWorkouts,
    required this.onOpenNutrition,
    required this.onOpenHydration,
    required this.onOpenSteps,
    required this.onOpenWeight,
    this.onOpenProgress,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onOpenWorkouts;
  final VoidCallback onOpenNutrition;
  final VoidCallback onOpenHydration;
  final VoidCallback onOpenSteps;
  final VoidCallback onOpenWeight;
  final VoidCallback? onOpenProgress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      liveRegion: true,
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: SizedBox.square(
                    dimension: AppSizes.compactIconWell,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.errorContainer,
                        borderRadius: BorderRadius.circular(AppRadii.control),
                      ),
                      child: Icon(
                        Icons.cloud_off_outlined,
                        size: AppIconSizes.standard,
                        color: colors.onErrorContainer,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Unable to load dashboard',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        message,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            AppActionButton(
              key: const Key('home_dashboard_retry'),
              label: 'Try again',
              leadingIcon: Icons.refresh,
              onPressed: onRetry,
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                TextButton(
                  onPressed: onOpenWorkouts,
                  child: const Text('Workouts'),
                ),
                TextButton(
                  onPressed: onOpenNutrition,
                  child: const Text('Nutrition'),
                ),
                TextButton(
                  key: const Key('home_open_hydration'),
                  onPressed: onOpenHydration,
                  child: const Text('Hydration'),
                ),
                TextButton(
                  key: const Key('home_open_daily_steps'),
                  onPressed: onOpenSteps,
                  child: const Text('Daily Steps'),
                ),
                TextButton(
                  key: const Key('home_open_weight_management'),
                  onPressed: onOpenWeight,
                  child: const Text('Weight Management'),
                ),
                if (onOpenProgress != null)
                  TextButton(
                    key: const Key('home_open_progress'),
                    onPressed: onOpenProgress,
                    child: const Text('Progress'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DashboardInlineError extends StatelessWidget {
  const _DashboardInlineError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      liveRegion: true,
      child: AppCard(
        color: colors.errorContainer,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.sync_problem_outlined,
                size: AppIconSizes.standard,
                color: colors.onErrorContainer,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onErrorContainer,
                ),
              ),
            ),
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: colors.onErrorContainer,
              ),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
