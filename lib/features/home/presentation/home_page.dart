import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../../steps/presentation/daily_steps_page.dart';
import '../../steps/presentation/daily_steps_repository_scope.dart';
import '../../hydration/presentation/hydration_page.dart';
import '../../hydration/presentation/hydration_repository_scope.dart';
import '../../hydration/domain/hydration_entry.dart';
import '../../hydration/domain/hydration_goal.dart';
import '../../hydration/domain/hydration_repository.dart';
import '../../hydration/domain/hydration_values.dart';
import '../../weight/domain/weight_goal.dart';
import '../../weight/domain/weight_record.dart';
import '../../weight/domain/weight_repository.dart';
import '../../weight/presentation/weight_management_page.dart';
import '../../weight/presentation/weight_record_form_page.dart';
import '../../weight/presentation/weight_repository_scope.dart';
import '../domain/home_dashboard_repository.dart';

/// Minimal branded home screen for the FitTrack application shell.
class HomePage extends StatelessWidget {
  const HomePage({
    this.refreshVersion = 0,
    this.dashboardRepository,
    super.key,
  });

  final int refreshVersion;

  /// Prepared aggregation source for the follow-on Home dashboard views.
  final HomeDashboardRepository? dashboardRepository;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Icon(
                    Icons.fitness_center_rounded,
                    color: colors.onPrimaryContainer,
                    size: 30,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              Text(
                'A stronger routine,\nbuilt around you.',
                style: theme.textTheme.headlineLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.12,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'A thoughtful home for your fitness journey. Your tools and progress will take shape here.',
                style: theme.textTheme.bodyLarge?.copyWith(height: 1.55),
              ),
              const SizedBox(height: AppSpacing.xxl),
              AppCard(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.spa_outlined, color: colors.secondary),
                    const SizedBox(width: AppSpacing.md),
                    const Expanded(
                      child: SectionHeader(
                        title: 'Your foundation is ready',
                        subtitle: 'A calm, flexible space to build healthy habits at your own pace.',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.directions_walk, color: colors.primary),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: SectionHeader(
                            title: 'Daily Steps',
                            subtitle: 'Record today’s steps and manage your daily goal.',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    FilledButton.icon(
                      key: const Key('home_open_daily_steps'),
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => DailyStepsPage(
                            repository: DailyStepsRepositoryScope.maybeOf(
                              context,
                            ),
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.arrow_forward),
                      label: const Text('Open Daily Steps'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _HydrationHomeCard(colors: colors),
              const SizedBox(height: AppSpacing.md),
              _WeightHomeCard(refreshVersion: refreshVersion),
            ],
          ),
        ),
      ),
    );
  }
}

class _WeightHomeCard extends StatefulWidget {
  const _WeightHomeCard({required this.refreshVersion});

  final int refreshVersion;

  @override
  State<_WeightHomeCard> createState() => _WeightHomeCardState();
}

class _WeightHomeCardState extends State<_WeightHomeCard> {
  WeightRepositories? _repositories;
  WeightRecord? _latest;
  WeightGoal? _goal;
  bool _loading = true;
  bool _unavailable = false;
  bool _latestUnavailable = false;
  bool _goalUnavailable = false;
  bool _initialized = false;
  String? _loadError;
  String? _loadedOwner;
  String? _inFlightOwner;
  int _request = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repositories = WeightRepositoryScope.maybeOf(context);
    if (!_initialized || !identical(repositories, _repositories)) {
      _initialized = true;
      _repositories = repositories;
      _load(force: true);
    }
  }

  @override
  void didUpdateWidget(covariant _WeightHomeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshVersion != widget.refreshVersion) {
      _load(force: true);
    }
  }

  Future<void> _load({bool force = false}) async {
    final repositories = _repositories;
    final owner = repositories?.currentUserId;
    if (!force && _loading && _request > 0 && _inFlightOwner == owner) return;
    final token = ++_request;
    _inFlightOwner = owner;
    setState(() {
      if (_loadedOwner != owner) {
        _latest = null;
        _goal = null;
        _latestUnavailable = false;
        _goalUnavailable = false;
        _loadError = null;
        _loadedOwner = owner;
      }
      _loading = true;
      _unavailable = repositories == null || owner == null;
      _loadError = null;
    });
    if (repositories == null || owner == null) {
      if (!mounted || token != _request) return;
      setState(() {
        _loading = false;
        _unavailable = true;
        _latest = null;
        _goal = null;
        _latestUnavailable = false;
        _goalUnavailable = false;
        _inFlightOwner = null;
      });
      return;
    }

    final results = await Future.wait<Object>([
      repositories.records.getLatest(),
      repositories.goals.getCurrent(),
    ]);
    if (!mounted || token != _request) return;
    if (repositories.currentUserId != owner) {
      setState(() {
        _loading = false;
        _unavailable = true;
        _latest = null;
        _goal = null;
        _latestUnavailable = false;
        _goalUnavailable = false;
        _loadError = 'Your account changed while weight data was loading.';
        _loadedOwner = null;
        _inFlightOwner = null;
      });
      return;
    }
    final latestResult = results[0] as WeightResult<WeightRecord?>;
    final goalResult = results[1] as WeightResult<WeightGoal?>;
    final latestValue = latestResult is WeightSuccess<WeightRecord?>
        ? latestResult.value
        : null;
    final goalValue = goalResult is WeightSuccess<WeightGoal?>
        ? goalResult.value
        : null;
    final ownershipMismatch =
        (latestValue != null && latestValue.ownerUserId != owner) ||
        (goalValue != null && goalValue.ownerUserId != owner);
    if (ownershipMismatch) {
      setState(() {
        _loading = false;
        _unavailable = true;
        _latest = null;
        _goal = null;
        _latestUnavailable = false;
        _goalUnavailable = false;
        _loadError = 'Weight data is unavailable for this account.';
        _loadedOwner = null;
        _inFlightOwner = null;
      });
      return;
    }
    setState(() {
      _loading = false;
      _unavailable = false;
      _latest = latestValue;
      _goal = goalValue;
      _latestUnavailable = latestResult is WeightFailure<WeightRecord?>;
      _goalUnavailable = goalResult is WeightFailure<WeightGoal?>;
      _inFlightOwner = null;
    });
  }

  Future<void> _openManagement() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => WeightManagementPage(repositories: _repositories),
      ),
    );
    if (mounted) await _load(force: true);
  }

  Future<void> _logMeasurement() async {
    final repositories = _repositories;
    if (repositories == null || repositories.currentUserId == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => WeightRecordFormPage(repository: repositories.records),
      ),
    );
    if (saved == true && mounted) {
      await _load(force: true);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Measurement saved.')));
      }
    }
  }

  String _date(BuildContext context, DateTime value) =>
      MaterialLocalizations.of(context).formatMediumDate(value);

  String _targetDifference(WeightRecord latest, WeightGoal goal) {
    final difference = latest.weightKg - goal.targetWeightKg;
    if (difference.abs() < 0.005) return 'At your target';
    final amount = difference.abs().toStringAsFixed(2);
    return difference > 0
        ? '$amount kg above your target'
        : '$amount kg below your target';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final latest = _latest;
    final goal = _goal;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.monitor_weight_outlined, color: colors.primary),
              const SizedBox(width: AppSpacing.md),
              const Expanded(
                child: SectionHeader(
                  title: 'Weight Management',
                  subtitle: 'Your latest measurement and chosen target.',
                ),
              ),
            ],
          ),
          if (_loading) ...[
            const SizedBox(height: AppSpacing.sm),
            const LinearProgressIndicator(key: Key('home_weight_loading')),
          ] else if (_unavailable) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _loadError ?? 'Weight data is unavailable for this session.',
              key: const Key('home_weight_unavailable'),
            ),
          ] else ...[
            const SizedBox(height: AppSpacing.sm),
            if (_latestUnavailable)
              const Text(
                'Latest weight: Unavailable. You can retry in Weight Management.',
                key: Key('home_weight_error'),
              )
            else if (latest == null)
              const Text(
                'No weight recorded yet.',
                key: Key('home_weight_empty'),
              )
            else ...[
              Text(
                'Latest: ${latest.weightKg.toStringAsFixed(2)} kg',
                key: const Key('home_weight_latest'),
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colors.primary,
                ),
                semanticsLabel:
                    'Latest recorded weight ${latest.weightKg.toStringAsFixed(2)} kilograms',
              ),
              Text('Measured ${_date(context, latest.measuredOn)}'),
            ],
            if (_goalUnavailable)
              const Text(
                'Weight target: Unavailable.',
                key: Key('home_weight_goal_error'),
              )
            else if (goal == null)
              const Text(
                'Weight target: Not set',
                key: Key('home_weight_goal_unset'),
              )
            else ...[
              Text(
                'Target: ${goal.targetWeightKg.toStringAsFixed(2)} kg',
                key: const Key('home_weight_target'),
              ),
              if (latest != null)
                Text(
                  _targetDifference(latest, goal),
                  key: const Key('home_weight_target_difference'),
                ),
            ],
          ],
          const SizedBox(height: AppSpacing.md),
          FilledButton.icon(
            key: const Key('home_open_weight_management'),
            onPressed: _openManagement,
            icon: const Icon(Icons.arrow_forward),
            label: const Text('Open Weight Management'),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            key: const Key('home_log_weight'),
            onPressed: _loading || _unavailable ? null : _logMeasurement,
            icon: const Icon(Icons.add),
            label: const Text('Log a measurement'),
          ),
        ],
      ),
    );
  }
}

class _HydrationHomeCard extends StatefulWidget {
  const _HydrationHomeCard({required this.colors});
  final ColorScheme colors;
  @override
  State<_HydrationHomeCard> createState() => _HydrationHomeCardState();
}

class _HydrationHomeCardState extends State<_HydrationHomeCard> {
  bool _loading = true;
  String? _error;
  int _total = 0;
  int? _goal;
  bool _goalUnavailable = false;
  int _request = 0;
  Future<void> _load() async {
    final token = ++_request;
    final entries = HydrationRepositoryScope.entriesOf(context);
    final goals = HydrationRepositoryScope.goalsOf(context);
    if (entries == null || goals == null) {
      setState(() {
        _loading = false;
        _error = 'Hydration is unavailable for this session.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final now = DateTime.now();
    final results = await Future.wait<Object>([
      entries.getForDate(DateTime(now.year, now.month, now.day)),
      goals.getCurrent(),
    ]);
    if (!mounted || token != _request) return;
    final day = results[0] as HydrationResult<List<HydrationEntry>>;
    final goal = results[1] as HydrationResult<HydrationGoal?>;
    if (day is HydrationFailure<List<HydrationEntry>>) {
      setState(() {
        _loading = false;
        _error = 'Today’s hydration data is temporarily unavailable.';
      });
      return;
    }
    setState(() {
      _total = (day as HydrationSuccess<List<HydrationEntry>>).value.fold<int>(
        0,
        (sum, e) => addHydrationTotal(sum, e.amountMl),
      );
      _goalUnavailable = goal is HydrationFailure<HydrationGoal?>;
      _goal = goal is HydrationSuccess<HydrationGoal?>
          ? goal.value?.targetMl
          : null;
      _loading = false;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_request == 0) _load();
  }

  Future<void> _open() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => HydrationPage(
          entryRepository: HydrationRepositoryScope.entriesOf(context),
          goalRepository: HydrationRepositoryScope.goalsOf(context),
        ),
      ),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.water_drop_outlined, color: widget.colors.primary),
            const SizedBox(width: AppSpacing.md),
            const Expanded(
              child: SectionHeader(
                title: 'Hydration',
                subtitle: 'Today’s persisted water intake.',
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        if (_loading)
          const LinearProgressIndicator(key: Key('home_hydration_loading'))
        else if (_error != null)
          Text(_error!, key: const Key('home_hydration_error'))
        else ...[
          Text('Today: $_total ml', key: const Key('home_hydration_total')),
          Text(
            _goalUnavailable
                ? 'Daily goal: Unavailable'
                : _goal == null
                ? 'Daily goal: Not set'
                : 'Daily goal: $_goal ml',
            key: const Key('home_hydration_goal'),
          ),
          if (_goal != null) ...[
            LinearProgressIndicator(value: (_total / _goal!).clamp(0.0, 1.0)),
            Text(
              '${(_total / _goal! * 100).toStringAsFixed(0)}% · ${(_goal! - _total).clamp(0, _goal!)} ml remaining',
            ),
          ],
        ],
        const SizedBox(height: AppSpacing.md),
        FilledButton.icon(
          key: const Key('home_open_hydration'),
          onPressed: _open,
          icon: const Icon(Icons.arrow_forward),
          label: const Text('Open Hydration'),
        ),
      ],
    ),
  );
}
