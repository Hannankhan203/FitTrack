import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';

/// History navigation is present now; the bounded history browser belongs to
/// the next Daily Steps implementation prompt.
class StepHistoryPlaceholderPage extends StatelessWidget {
  const StepHistoryPlaceholderPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Step history')),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: const Text('Your saved daily records will appear here.'),
      ),
    ),
  );
}
