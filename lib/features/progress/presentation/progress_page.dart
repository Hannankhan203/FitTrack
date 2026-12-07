import 'package:flutter/material.dart';

import '../../../shared/widgets/destination_page.dart';

/// Empty destination for future personal progress experiences.
class ProgressPage extends StatelessWidget {
  const ProgressPage({super.key});

  @override
  Widget build(BuildContext context) => const DestinationPage(
    title: 'Progress',
    description: 'A future home for reflecting on your personal progress.',
    icon: Icons.show_chart_outlined,
    emptyMessage: 'Your progress space will grow with your journey.',
  );
}
