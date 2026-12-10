import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/settings/domain/appearance_preference.dart';
import 'package:fittrack/features/settings/domain/appearance_preference_repository.dart';
import 'package:fittrack/features/settings/presentation/appearance_controller.dart';

import '../../../fakes/fake_appearance_preference_repository.dart';

void main() {
  test(
    'maps all explicit appearance values and safely handles invalid values',
    () {
      expect(
        AppearancePreference.fromStorageValue('system'),
        AppearancePreference.system,
      );
      expect(
        AppearancePreference.fromStorageValue('light'),
        AppearancePreference.light,
      );
      expect(
        AppearancePreference.fromStorageValue('dark'),
        AppearancePreference.dark,
      );
      expect(AppearancePreference.fromStorageValue(null), isNull);
      expect(AppearancePreference.fromStorageValue('sepia'), isNull);
    },
  );

  test('maps the selected preferences to Flutter theme modes', () async {
    final repository = FakeAppearancePreferenceRepository();
    final controller = AppearanceController(repository);
    addTearDown(controller.dispose);
    await controller.load();

    expect(controller.themeMode, ThemeMode.system);
    await controller.select(AppearancePreference.light);
    expect(controller.themeMode, ThemeMode.light);
    await controller.select(AppearancePreference.dark);
    expect(controller.themeMode, ThemeMode.dark);
  });

  test('exposes safe sanitized messages for storage failures', () {
    expect(
      const AppearancePreferenceStorageException('load').userMessage,
      contains('System appearance is being used'),
    );
    expect(
      const AppearancePreferenceStorageException('save').userMessage,
      contains('could not be saved'),
    );
  });
}
