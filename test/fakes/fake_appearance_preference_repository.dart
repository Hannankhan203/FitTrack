import 'dart:async';

import 'package:fittrack/features/settings/domain/appearance_preference.dart';
import 'package:fittrack/features/settings/domain/appearance_preference_repository.dart';

class FakeAppearancePreferenceRepository
    implements AppearancePreferenceRepository {
  FakeAppearancePreferenceRepository({
    this.stored,
    this.loadError,
    this.saveError,
  });

  AppearancePreference? stored;
  Object? loadError;
  Object? saveError;
  final List<AppearancePreference> saves = [];
  Completer<AppearancePreference?>? loadCompleter;
  Completer<void>? firstSaveCompleter;
  int loadCalls = 0;

  @override
  Future<AppearancePreference?> load() async {
    loadCalls++;
    if (loadError case final error?) throw error;
    final completer = loadCompleter;
    return completer == null ? stored : completer.future;
  }

  @override
  Future<void> save(AppearancePreference preference) async {
    saves.add(preference);
    if (saveError case final error?) throw error;
    if (saves.length == 1 && firstSaveCompleter != null) {
      await firstSaveCompleter!.future;
    }
    stored = preference;
  }
}
