import 'package:flutter/material.dart';

import '../../features/workouts/domain/exercise.dart';
import '../../features/workouts/presentation/exercise_details_page.dart';
import '../../features/home/presentation/home_page.dart';
import '../../features/nutrition/presentation/nutrition_page.dart';
import '../../features/profile/presentation/profile_page.dart';
import '../../features/progress/presentation/progress_page.dart';
import '../../features/workouts/presentation/workouts_page.dart';

/// Provides the persistent five-destination navigation shell for FitTrack.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;

  Future<void> _openExerciseDetails(
    BuildContext context,
    Exercise exercise,
  ) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ExerciseDetailsPage(exerciseId: exercise.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      const HomePage(),
      WorkoutsPage(
        onExerciseSelected: (exercise) =>
            _openExerciseDetails(context, exercise),
      ),
      const NutritionPage(),
      const ProgressPage(),
      const ProfilePage(),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('FitTrack')),
      body: SafeArea(
        top: false,
        bottom: false,
        child: IndexedStack(index: _selectedIndex, children: pages),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) => setState(() {
          _selectedIndex = index;
        }),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.fitness_center_outlined),
            selectedIcon: Icon(Icons.fitness_center_rounded),
            label: 'Workouts',
          ),
          NavigationDestination(
            icon: Icon(Icons.restaurant_outlined),
            selectedIcon: Icon(Icons.restaurant_rounded),
            label: 'Nutrition',
          ),
          NavigationDestination(
            icon: Icon(Icons.show_chart_outlined),
            selectedIcon: Icon(Icons.show_chart_rounded),
            label: 'Progress',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
