/// A user's local opt-in preference for a future FitTrack reminder.
///
/// These choices do not schedule or deliver notifications.
enum NotificationPreference {
  workout(
    'workout',
    'Daily workout reminder',
    'A preference for a daily workout reminder.',
  ),
  nutrition(
    'nutrition',
    'Daily nutrition reminder',
    'A preference for logging meals and nutrition.',
  ),
  hydration(
    'hydration',
    'Daily hydration reminder',
    'A preference for tracking water intake.',
  ),
  steps(
    'steps',
    'Daily steps reminder',
    'A preference for tracking daily steps.',
  ),
  weight(
    'weight',
    'Weight tracking reminder',
    'A preference for recording weight measurements.',
  );

  const NotificationPreference(this.storageKey, this.label, this.description);

  final String storageKey;
  final String label;
  final String description;
}
