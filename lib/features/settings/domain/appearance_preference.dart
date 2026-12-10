/// The user's explicit appearance choice, or the system appearance when unset.
enum AppearancePreference {
  system('system', 'System'),
  light('light', 'Light'),
  dark('dark', 'Dark');

  const AppearancePreference(this.storageValue, this.label);

  final String storageValue;
  final String label;

  /// Returns null for missing or unrecognized values so callers can safely
  /// fall back to [AppearancePreference.system] without persisting a default.
  static AppearancePreference? fromStorageValue(String? value) =>
      switch (value) {
        'system' => system,
        'light' => light,
        'dark' => dark,
        _ => null,
      };
}
