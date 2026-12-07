import 'package:flutter/material.dart';

import '../../../shared/widgets/destination_page.dart';

/// Empty destination for future personal preferences and profile experiences.
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) => const DestinationPage(
    title: 'Profile',
    description: 'A future home for your FitTrack preferences.',
    icon: Icons.person_outline_rounded,
    emptyMessage: 'Your personal space is ready to be shaped.',
  );
}
