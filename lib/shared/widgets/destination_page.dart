import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';
import 'destination_empty_state.dart';
import 'section_header.dart';

/// Shared responsive content layout for a not-yet-implemented destination.
class DestinationPage extends StatelessWidget {
  const DestinationPage({
    required this.title,
    required this.description,
    required this.icon,
    required this.emptyMessage,
    this.action,
    this.showEmptyState = true,
    super.key,
  });

  final String title;
  final String description;
  final IconData icon;
  final String emptyMessage;
  final Widget? action;
  final bool showEmptyState;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppSizes.pageContentReading,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(
                title: title,
                subtitle: description,
                prominent: true,
              ),
              const SizedBox(height: AppSpacing.xl),
              if (showEmptyState)
                DestinationEmptyState(icon: icon, message: emptyMessage),
              if (action != null) ...[
                const SizedBox(height: AppSpacing.lg),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
