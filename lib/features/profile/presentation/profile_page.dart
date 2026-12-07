import 'package:flutter/material.dart';

import '../../../shared/widgets/destination_page.dart';
import '../../auth/presentation/sign_up_page.dart';

/// Empty destination for future personal preferences and profile experiences.
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) => DestinationPage(
    title: 'Profile',
    description: 'A future home for your FitTrack preferences.',
    icon: Icons.person_outline_rounded,
    emptyMessage: 'Your personal space is ready to be shaped.',
    action: FilledButton.icon(
      onPressed: () => Navigator.of(
        context,
      ).push<void>(MaterialPageRoute<void>(builder: (_) => const SignUpPage())),
      icon: const Icon(Icons.person_add_alt_1_rounded),
      label: const Text('Create account'),
    ),
  );
}
