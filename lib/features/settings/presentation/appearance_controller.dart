import 'dart:async';

import 'package:flutter/material.dart';

import '../domain/appearance_preference.dart';
import '../domain/appearance_preference_repository.dart';

class AppearanceController extends ChangeNotifier {
  AppearanceController(this._repository);

  final AppearancePreferenceRepository _repository;
  AppearancePreference _preference = AppearancePreference.system;
  bool _initialized = false;
  bool _disposed = false;
  String? _persistenceMessage;
  int _revision = 0;
  Future<void> _saveQueue = Future<void>.value();

  Future<void>? _loadFuture;

  AppearancePreference get preference => _preference;
  ThemeMode get themeMode => switch (_preference) {
    AppearancePreference.system => ThemeMode.system,
    AppearancePreference.light => ThemeMode.light,
    AppearancePreference.dark => ThemeMode.dark,
  };
  bool get initialized => _initialized;
  String? get persistenceMessage => _persistenceMessage;

  Future<void> load() {
    if (_initialized || _disposed) return Future<void>.value();
    return _loadFuture ??= _performLoad().whenComplete(() {
      _loadFuture = null;
    });
  }

  Future<void> _performLoad() async {
    final revisionAtStart = _revision;
    try {
      final stored = await _repository.load();
      if (!_disposed && revisionAtStart == _revision) {
        _preference = stored ?? AppearancePreference.system;
        _persistenceMessage = null;
      }
    } on AppearancePreferenceStorageException catch (error) {
      if (!_disposed && revisionAtStart == _revision) {
        _preference = AppearancePreference.system;
        _persistenceMessage = error.userMessage;
      }
    } catch (_) {
      if (!_disposed && revisionAtStart == _revision) {
        _preference = AppearancePreference.system;
        _persistenceMessage = const AppearancePreferenceStorageException('load')
            .userMessage;
      }
    } finally {
      if (!_disposed) {
        _initialized = true;
        notifyListeners();
      }
    }
  }

  Future<bool> select(AppearancePreference preference) {
    if (_disposed) return Future<bool>.value(false);

    final revision = ++_revision;
    _preference = preference;
    _persistenceMessage = null;
    notifyListeners();

    final result = Completer<bool>();
    final save = _saveQueue.then((_) async {
      try {
        await _repository.save(preference);
        if (!_disposed && revision == _revision) {
          _persistenceMessage = null;
          notifyListeners();
        }
        result.complete(true);
      } catch (error) {
        if (!_disposed && revision == _revision) {
          _persistenceMessage = error is AppearancePreferenceStorageException
              ? error.userMessage
              : const AppearancePreferenceStorageException('save').userMessage;
          notifyListeners();
        }
        result.complete(false);
      }
    });
    _saveQueue = save.catchError((Object _) {});
    return result.future;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
