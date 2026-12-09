import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../../steps/presentation/daily_steps_page.dart';
import '../../steps/presentation/daily_steps_repository_scope.dart';
import '../../hydration/presentation/hydration_page.dart';
import '../../hydration/presentation/hydration_repository_scope.dart';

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
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.water_drop_outlined, color: colors.primary),
                        const SizedBox(width: AppSpacing.md),
                        const Expanded(
                          child: SectionHeader(
                            title: 'Hydration',
                            subtitle:
                                'Log water and set a personal daily goal.',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    FilledButton.icon(
                      key: const Key('home_open_hydration'),
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => HydrationPage(
                            entryRepository: HydrationRepositoryScope.entriesOf(
                              context,
                            ),
                            goalRepository: HydrationRepositoryScope.goalsOf(
                              context,
                            ),
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.arrow_forward),
                      label: const Text('Open Hydration'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
