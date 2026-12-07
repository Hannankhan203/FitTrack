import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';

/// Minimal branded entry screen for the FitTrack foundation.
///
/// Feature content will be added after its scope is approved.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('FitTrack')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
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
                        const Icon(Icons.spa_outlined, color: AppColors.teal),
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
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
