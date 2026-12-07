import 'package:flutter/material.dart';

import '../../../shared/widgets/destination_page.dart';

/// Empty destination for future workout planning and history experiences.
class WorkoutsPage extends StatelessWidget {
  const WorkoutsPage({super.key});

  @override
  Widget build(BuildContext context) => const DestinationPage(
    title: 'Workouts',
    description: 'A future home for your workout plans and sessions.',
    icon: Icons.fitness_center_outlined,
    emptyMessage: 'Your workout space is ready to take shape.',
  );
}
