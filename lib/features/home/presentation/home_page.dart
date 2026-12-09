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
import '../../weight/presentation/weight_management_page.dart';
import '../../weight/presentation/weight_repository_scope.dart';

/// Minimal branded home screen for the FitTrack application shell.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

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
              const _WeightHomeCard(),
            ],
          ),
        ),
      ),
    );
  }
}

class _WeightHomeCard extends StatelessWidget {
  const _WeightHomeCard();

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              Icons.monitor_weight_outlined,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: AppSpacing.md),
            const Expanded(
              child: SectionHeader(
                title: 'Weight Management',
                subtitle: 'Log measurements and manage a target you choose.',
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        FilledButton.icon(
          key: const Key('home_open_weight_management'),
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => WeightManagementPage(
                repositories: WeightRepositoryScope.maybeOf(context),
              ),
            ),
          ),
          icon: const Icon(Icons.arrow_forward),
          label: const Text('Open Weight Management'),
        ),
      ],
    ),
  );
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
