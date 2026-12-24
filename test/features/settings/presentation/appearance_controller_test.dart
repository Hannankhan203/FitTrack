import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/settings/domain/appearance_preference.dart';
import 'package:fittrack/features/settings/domain/appearance_preference_repository.dart';
import 'package:fittrack/features/settings/presentation/appearance_controller.dart';

import '../../../fakes/fake_appearance_preference_repository.dart';

void main() {
  test('restores stored appearance during initialization', () async {
    final repository = FakeAppearancePreferenceRepository(
      stored: AppearancePreference.dark,
    );
    final controller = AppearanceController(repository);
    addTearDown(controller.dispose);

    expect(controller.initialized, isFalse);
    await controller.load();

    expect(controller.initialized, isTrue);
    expect(controller.preference, AppearancePreference.dark);
    expect(controller.themeMode, ThemeMode.dark);
  });

  test(
    'rapid selections update immediately and persist in selection order',
    () async {
      final repository = FakeAppearancePreferenceRepository()
        ..firstSaveCompleter = Completer<void>();
      final controller = AppearanceController(repository);
      addTearDown(controller.dispose);
      await controller.load();

      final lightSave = controller.select(AppearancePreference.light);
      await Future<void>.delayed(Duration.zero);
      final darkSave = controller.select(AppearancePreference.dark);
      expect(controller.preference, AppearancePreference.dark);
      expect(controller.themeMode, ThemeMode.dark);
      expect(repository.saves, [AppearancePreference.light]);

      repository.firstSaveCompleter!.complete();
      expect(await lightSave, isTrue);
      expect(await darkSave, isTrue);
      expect(repository.saves, [
        AppearancePreference.light,
        AppearancePreference.dark,
      ]);
      expect(repository.stored, AppearancePreference.dark);
    },
  );

  test(
    'save failure keeps the immediate selection and exposes feedback',
    () async {
      final repository = FakeAppearancePreferenceRepository(
        saveError: const AppearancePreferenceStorageException('save'),
      );
      final controller = AppearanceController(repository);
      addTearDown(controller.dispose);
      await controller.load();

      expect(await controller.select(AppearancePreference.dark), isFalse);
      expect(controller.preference, AppearancePreference.dark);
      expect(controller.themeMode, ThemeMode.dark);
      expect(controller.persistenceMessage, contains('could not be saved'));
    },
  );

  test('load failure falls back to system and exposes feedback', () async {
    final repository = FakeAppearancePreferenceRepository(
      loadError: const AppearancePreferenceStorageException('load'),
    );
    final controller = AppearanceController(repository);
    addTearDown(controller.dispose);

    await controller.load();

    expect(controller.initialized, isTrue);
    expect(controller.preference, AppearancePreference.system);
    expect(controller.themeMode, ThemeMode.system);
    expect(controller.persistenceMessage, contains('System appearance'));
    expect(repository.saves, isEmpty);
  });

  test('disposed controller ignores a pending startup read safely', () async {
    final read = Completer<AppearancePreference?>();
    final repository = FakeAppearancePreferenceRepository()
      ..loadCompleter = read;
    final controller = AppearanceController(repository);
    final load = controller.load();

    controller.dispose();
    read.complete(AppearancePreference.light);
    await load;

    expect(controller.preference, AppearancePreference.system);
  });

  test(
    'coalesces concurrent load calls into a single repository read',
    () async {
      final read = Completer<AppearancePreference?>();
      final repository = FakeAppearancePreferenceRepository()
        ..loadCompleter = read;
      final controller = AppearanceController(repository);
      addTearDown(controller.dispose);

      final first = controller.load();
      final second = controller.load();
      expect(repository.loadCalls, 1);

      read.complete(AppearancePreference.dark);
      await Future.wait([first, second]);

      expect(controller.initialized, isTrue);
      expect(controller.preference, AppearancePreference.dark);
      await controller.load();
      expect(repository.loadCalls, 1);
    },
  );
}
