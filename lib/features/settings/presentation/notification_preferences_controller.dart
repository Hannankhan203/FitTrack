import 'package:flutter/foundation.dart';

import '../domain/notification_preference.dart';
import '../domain/notification_preferences_repository.dart';

class NotificationPreferencesController extends ChangeNotifier {
  NotificationPreferencesController(this._repository);

  final NotificationPreferencesRepository _repository;
  Set<NotificationPreference> _enabled = {};
  bool _initialized = false;
  bool _saving = false;
  bool _disposed = false;
  String? _message;

  Future<void>? _loadFuture;

  bool get initialized => _initialized;
  bool get saving => _saving;
  String? get message => _message;
  Set<NotificationPreference> get enabled => Set.unmodifiable(_enabled);

  bool isEnabled(NotificationPreference preference) =>
      _enabled.contains(preference);

  Future<void> load() {
    if (_initialized || _disposed) return Future<void>.value();
    return _loadFuture ??= _performLoad().whenComplete(() {
      _loadFuture = null;
    });
  }

  Future<void> _performLoad() async {
    try {
      _enabled = await _repository.loadEnabled();
      _message = null;
    } on NotificationPreferencesStorageException catch (error) {
      _enabled = {};
      _message = error.userMessage;
    } catch (_) {
      _enabled = {};
      _message = const NotificationPreferencesStorageException('load')
          .userMessage;
    } finally {
      if (!_disposed) {
        _initialized = true;
        notifyListeners();
      }
    }
  }

  Future<bool> setEnabled(
    NotificationPreference preference, {
    required bool enabled,
  }) async {
    if (_disposed || !_initialized || _saving) return false;
    if (isEnabled(preference) == enabled) return true;

    final previous = Set<NotificationPreference>.of(_enabled);
    if (enabled) {
      _enabled = {..._enabled, preference};
    } else {
      _enabled = {..._enabled}..remove(preference);
    }
    _saving = true;
    _message = null;
    notifyListeners();

    try {
      await _repository.save(preference, enabled: enabled);
      return true;
    } catch (error) {
      if (!_disposed) {
        _enabled = previous;
        _message = error is NotificationPreferencesStorageException
            ? error.userMessage
            : const NotificationPreferencesStorageException('save').userMessage;
      }
      return false;
    } finally {
      if (!_disposed) {
        _saving = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
