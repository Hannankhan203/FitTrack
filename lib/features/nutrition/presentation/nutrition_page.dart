import 'package:flutter/material.dart';

import '../../../shared/widgets/destination_page.dart';

/// Empty destination for future nutrition experiences.
class NutritionPage extends StatelessWidget {
  const NutritionPage({super.key});

  @override
  Widget build(BuildContext context) => const DestinationPage(
    title: 'Nutrition',
    description: 'A future home for your nutrition journey.',
    icon: Icons.restaurant_outlined,
    emptyMessage: 'Your nutrition space is ready when you are.',
  );
}
