import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_card.dart';
import '../../auth/domain/auth_session.dart';
import '../../auth/domain/auth_session_controller.dart';
import '../../auth/presentation/auth_repository_scope.dart';
import '../../hydration/presentation/hydration_page.dart';
import '../../hydration/presentation/hydration_repository_scope.dart';
import '../../steps/presentation/daily_steps_page.dart';
import '../../steps/presentation/daily_steps_repository_scope.dart';
import '../../weight/presentation/weight_management_page.dart';
import '../../weight/presentation/weight_record_form_page.dart';
import '../../weight/presentation/weight_repository_scope.dart';
import '../domain/home_dashboard.dart';
import '../domain/home_dashboard_repository.dart';
import 'home_dashboard_content.dart';
import 'home_dashboard_repository_scope.dart';
import 'home_scroll_diagnostics.dart';

/// Daily overview built from the shared dashboard aggregation service.
class HomePage extends StatefulWidget {
  const HomePage({
    this.refreshVersion = 0,
    this.dashboardRepository,
    this.clock,
    this.timerFactory,
    this.onOpenWorkouts,
    this.onOpenNutrition,
    super.key,
  });

  final int refreshVersion;
  final HomeDashboardRepository? dashboardRepository;
  final DateTime Function()? clock;
  final Timer Function(Duration, void Function())? timerFactory;
  final VoidCallback? onOpenWorkouts;
  final VoidCallback? onOpenNutrition;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final ScrollController _scrollController = ScrollController();
  final HomeScrollDiagnostics _scrollDiagnostics = HomeScrollDiagnostics();
  Timer? _dateBoundaryTimer;
  HomeDashboardRepository? _repository;
  AuthSessionController? _sessionController;
  StreamSubscription<String?>? _ownerSubscription;
  HomeDashboardDailySummary? _summary;
  HomeDashboardWeeklySummary? _weeklySummary;
  bool _weeklyLoading = true;
  String? _displayName;
  String? _loadError;
  String? _knownOwner;
  bool _loading = true;
  bool _repositoryInitialized = false;
  int _loadRevision = 0;
  int _weeklyRevision = 0;
  int _profileRevision = 0;
  DateTime? _lastDailyRequestDate;
  DateTime? _automaticBoundaryRefreshAt;
  DateTime? _automaticBoundaryRefreshDate;

  DateTime _now() => (widget.clock ?? DateTime.now)();
  DateTime _calendarDay(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  @override
  void initState() {
    super.initState();
    if (HomeScrollDiagnostics.enabled) {
      _scrollController.addListener(_recordScrollMetrics);
      HardwareKeyboard.instance.addHandler(_handleDiagnosticKeyEvent);
      _scrollDiagnostics.event(
        'dashboard_state_created',
        _scrollController,
        state: _diagnosticState,
      );
    }
    _scheduleDateBoundaryRefresh();
  }

  String get _diagnosticState =>
      'daily=${_loading
          ? 'loading'
          : _summary != null
          ? 'loaded'
          : 'error'},'
      'weekly=${_weeklyLoading
          ? 'loading'
          : _weeklySummary != null
          ? 'loaded'
          : 'empty'}';

  void _recordScrollMetrics() {
    _scrollDiagnostics.metricChange(_scrollController, state: _diagnosticState);
  }

  bool _handleDiagnosticKeyEvent(KeyEvent event) {
    if (!HomeScrollDiagnostics.enabled ||
        event is! KeyDownEvent ||
        !HardwareKeyboard.instance.isControlPressed ||
        !HardwareKeyboard.instance.isAltPressed ||
        !HardwareKeyboard.instance.isShiftPressed) {
      return false;
    }
    final marker = event.logicalKey == LogicalKeyboardKey.f8
        ? 'manual_thumb_drag_start'
        : event.logicalKey == LogicalKeyboardKey.f9
        ? 'manual_thumb_drag_end'
        : null;
    if (marker == null) return false;
    _scrollDiagnostics.event(
      marker,
      _scrollController,
      state: _diagnosticState,
    );
    return false;
  }

  bool _observeScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification) {
      _scrollDiagnostics.activity(
        notification.dragDetails == null ? 'scroll_start' : 'user_drag_start',
        _scrollController,
        state: _diagnosticState,
      );
    } else if (notification is ScrollEndNotification) {
      _scrollDiagnostics.activity(
        'scroll_end',
        _scrollController,
        state: _diagnosticState,
      );
    }
    _recordScrollMetrics();
    return false;
  }

  bool _observeScrollMetrics(ScrollMetricsNotification notification) {
    _recordScrollMetrics();
    return false;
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
    final repository =
        widget.dashboardRepository ??
        HomeDashboardRepositoryScope.maybeOf(context);
    if (!_repositoryInitialized || !identical(repository, _repository)) {
      _repositoryInitialized = true;
      _ownerSubscription?.cancel();
      _loadRevision++;
      _repository = repository;
      _knownOwner = repository?.currentUserId();
      _summary = null;
      _weeklySummary = null;
      _loadError = null;
      _loading = true;
      _ownerSubscription = repository?.authenticatedUserChanges?.listen(
        (_) => _checkAccountIdentity(),
      );
      unawaited(_loadDashboard());
      unawaited(_loadWeekly());
    }

    final controller = AuthRepositoryScope.maybeControllerOf(context);
    if (!identical(controller, _sessionController)) {
      _sessionController = controller;
      _loadDisplayName();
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
        _weeklySummary = null;
      }
      final boundaryRefreshJustRan =
          !repositoryChanged &&
          refreshVersionChanged &&
          _consumeRecentBoundaryRefresh();
      if (!boundaryRefreshJustRan) {
        unawaited(_loadDashboard());
        unawaited(_loadWeekly());
      }
      if (repositoryChanged) {
        _automaticBoundaryRefreshAt = null;
        _automaticBoundaryRefreshDate = null;
        _loadDisplayName();
      }
    }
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
    _weeklyRevision++;
    _profileRevision++;
    _dateBoundaryTimer?.cancel();
    if (HomeScrollDiagnostics.enabled) {
      _scrollController.removeListener(_recordScrollMetrics);
      HardwareKeyboard.instance.removeHandler(_handleDiagnosticKeyEvent);
      _scrollDiagnostics.event(
        'dashboard_state_disposed',
        _scrollController,
        state: _diagnosticState,
      );
    }
    _scrollController.dispose();
    unawaited(_ownerSubscription?.cancel());
    super.dispose();
  }

  void _checkAccountIdentity() {
    final owner = _repository?.currentUserId();
    if (owner == _knownOwner) return;
    _knownOwner = owner;
    _loadRevision++;
    _weeklyRevision++;
    _profileRevision++;
    setState(() {
      _summary = null;
      _weeklySummary = null;
      _displayName = null;
      _loadError = null;
      _loading = true;
    });
    _scrollDiagnostics.event(
      'account_owner_changed',
      _scrollController,
      state: _diagnosticState,
    );
    _loadDisplayName();
    unawaited(_loadDashboard());
    unawaited(_loadWeekly());
  }

  Future<void> _loadDisplayName() async {
    final revision = ++_profileRevision;
    final controller = _sessionController;
    if (controller == null ||
        controller.status != AuthSessionStatus.authenticated) {
      if (mounted) setState(() => _displayName = null);
      return;
    }
    final result = await controller.getAccountProfile();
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
      }
    });
    _scrollDiagnostics.event(
      'daily_request_started',
      _scrollController,
      state: _diagnosticState,
    );
    if (repository == null) {
      if (!mounted || revision != _loadRevision) return;
      setState(() {
        _loading = false;
        _loadError = 'Daily dashboard data is unavailable right now.';
      });
      return;
    }

    final result = await repository.loadDaily(selectedDate);
    _scrollDiagnostics.event(
      'daily_request_completed',
      _scrollController,
      state: _diagnosticState,
    );
    if (!mounted || revision != _loadRevision) return;
    if (repository.currentUserId() != owner) {
      _scrollDiagnostics.event(
        'daily_result_discarded_stale',
        _scrollController,
        state: _diagnosticState,
      );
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

  Future<void> _loadWeekly() async {
    final repository = _repository;
    if (repository == null) return;
    final revision = ++_weeklyRevision;
    final owner = repository.currentUserId();
    setState(() => _weeklyLoading = true);
    _scrollDiagnostics.event(
      'weekly_request_started',
      _scrollController,
      state: _diagnosticState,
    );
    final result = await repository.loadWeekly(_now());
    _scrollDiagnostics.event(
      'weekly_request_completed',
      _scrollController,
      state: _diagnosticState,
    );
    if (!mounted ||
        revision != _weeklyRevision ||
        repository.currentUserId() != owner) {
      _scrollDiagnostics.event(
        'weekly_result_discarded_stale',
        _scrollController,
        state: _diagnosticState,
      );
      return;
    }
    switch (result) {
      case HomeDashboardWeeklyLoaded(:final summary):
        setState(() {
          _weeklySummary = summary;
          _weeklyLoading = false;
        });
      case HomeDashboardWeeklyFailure():
      case HomeDashboardWeeklySuperseded():
        setState(() {
          _weeklySummary = null;
          _weeklyLoading = false;
        });
    }
  }

  Future<void> _refreshOverview() async {
    _scrollDiagnostics.event(
      'refresh_started',
      _scrollController,
      state: _diagnosticState,
    );
    await Future.wait([_loadDashboard(), _loadWeekly()]);
    _scrollDiagnostics.event(
      'refresh_completed',
      _scrollController,
      state: _diagnosticState,
    );
  }

  Future<void> _openHydration() async {
    await Navigator.of(context).push<void>(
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
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => DailyStepsPage(
          repository: DailyStepsRepositoryScope.maybeOf(context),
        ),
      ),
    );
    if (mounted) await _refreshOverview();
  }

  Future<void> _openWeight() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => WeightManagementPage(
          repositories: WeightRepositoryScope.maybeOf(context),
        ),
      ),
    );
    if (mounted) await _refreshOverview();
  }

  Future<void> _logWeight() async {
    final repository = WeightRepositoryScope.maybeOf(context)?.records;
    if (repository == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => WeightRecordFormPage(repository: repository),
      ),
    );
    if (mounted && saved == true) await _refreshOverview();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = _now();
    final summary = _summary;
    return RefreshIndicator(
      onRefresh: _refreshOverview,
      child: NotificationListener<ScrollNotification>(
        onNotification: _observeScrollNotification,
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: _observeScrollMetrics,
          child: SingleChildScrollView(
            key: const Key('home_dashboard_scroll_view'),
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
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
                            style: theme.textTheme.bodyLarge,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('home_dashboard_refresh'),
                      tooltip: 'Refresh dashboard',
                      onPressed: _loading ? null : () => _refreshOverview(),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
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
                    message: _loadError!,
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
                  )
                else
                  HomeDashboardContent(
                    summary: summary,
                    weeklySummary: _weeklySummary,
                    weeklyLoading: _weeklyLoading,
                    onRetryWeekly: _loadWeekly,
                    onOpenWorkouts:
                        widget.onOpenWorkouts ??
                        () => _showUnavailableFeature('Workouts'),
                    onOpenNutrition:
                        widget.onOpenNutrition ??
                        () => _showUnavailableFeature('Nutrition'),
                    onOpenHydration: _openHydration,
                    onOpenSteps: _openSteps,
                    onOpenWeight: _openWeight,
                    onLogWeight: _logWeight,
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
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onOpenWorkouts;
  final VoidCallback onOpenNutrition;
  final VoidCallback onOpenHydration;
  final VoidCallback onOpenSteps;
  final VoidCallback onOpenWeight;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.cloud_off_outlined),
        const SizedBox(height: AppSpacing.sm),
        Text(message),
        const SizedBox(height: AppSpacing.sm),
        FilledButton.icon(
          key: const Key('home_dashboard_retry'),
          onPressed: onRetry,
          icon: const Icon(Icons.refresh),
          label: const Text('Try again'),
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
          ],
        ),
      ],
    ),
  );
}

class _DashboardInlineError extends StatelessWidget {
  const _DashboardInlineError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Row(
      children: [
        const Icon(Icons.sync_problem_outlined),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: Text(message)),
        TextButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    ),
  );
}
