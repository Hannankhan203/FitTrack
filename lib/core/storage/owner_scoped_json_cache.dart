import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Injectable string key-value store backing FitTrack's owner-scoped read-through
/// caches.
abstract interface class LocalJsonKeyValueStore {
  Future<String?> readString(String key);

  Future<bool> writeString(String key, String value);

  Future<bool> remove(String key);
}

/// Default `shared_preferences` storage adapter matching FitTrack's existing
/// local persistence conventions. All plugin/storage errors fail safely so
/// cache reads return `null` and cache writes never block live flows.
class SharedPreferencesJsonKeyValueStore implements LocalJsonKeyValueStore {
  SharedPreferencesJsonKeyValueStore({
    Future<SharedPreferences> Function()? preferencesProvider,
  }) : _preferencesProvider =
           preferencesProvider ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _preferencesProvider;

  @override
  Future<String?> readString(String key) async {
    try {
      return (await _preferencesProvider()).getString(key);
    } on Object {
      return null;
    }
  }

  @override
  Future<bool> writeString(String key, String value) async {
    try {
      return await (await _preferencesProvider()).setString(key, value);
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> remove(String key) async {
    try {
      return await (await _preferencesProvider()).remove(key);
    } on Object {
      return false;
    }
  }
}

/// Validated cached value alongside the UTC timestamp when the authoritative
/// remote read succeeded.
final class CachedValue<T> {
  const CachedValue({required this.value, required this.cachedAt});

  final T value;
  final DateTime cachedAt;
}

/// Envelope utilities enforcing versioned JSON structure, canonical lowercase
/// UUID owner isolation, and fail-closed deserialization across FitTrack's
/// read-through caches.
abstract final class OwnerScopedJsonCache {
  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  );

  /// Returns canonical lowercase UUID if valid, or `null` to fail closed.
  static String? canonicalOwnerId(String? ownerUserId) {
    if (ownerUserId == null) return null;
    final trimmed = ownerUserId.trim();
    if (!_uuidPattern.hasMatch(trimmed)) return null;
    return trimmed.toLowerCase();
  }

  static bool sameOwner(String? left, String? right) {
    final a = left?.trim();
    final b = right?.trim();
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    return a.toLowerCase() == b.toLowerCase();
  }

  /// Formats a calendar date as canonical `YYYY-MM-DD` for cache key/payload
  /// equality checks without local timezone drift.
  static String formatCalendarDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  /// Parses an ISO-8601 `YYYY-MM-DD` calendar date strictly.
  static DateTime? parseCalendarDate(Object? raw) {
    if (raw is! String) return null;
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw);
    if (match == null) return null;
    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    if (year == null || month == null || day == null) return null;
    final parsed = DateTime.utc(year, month, day);
    if (parsed.year != year || parsed.month != month || parsed.day != day) {
      return null;
    }
    return parsed;
  }

  /// Reads and validates an envelope payload for [ownerUserId].
  /// Returns `null` when absent, malformed, schema-mismatched, or owned by a
  /// different user.
  static Future<({Map<String, dynamic> payload, DateTime cachedAt})?>
  readEnvelope({
    required LocalJsonKeyValueStore store,
    required String key,
    required String ownerUserId,
    required int schemaVersion,
  }) async {
    final canonicalOwner = canonicalOwnerId(ownerUserId);
    if (canonicalOwner == null) return null;

    final String? raw;
    try {
      raw = await store.readString(key);
    } on Object {
      return null;
    }
    if (raw == null || raw.trim().isEmpty) return null;

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    } on Object {
      return null;
    }
    if (decoded is! Map) return null;

    final map = Map<String, dynamic>.from(decoded);
    if (map['schema_version'] != schemaVersion) return null;

    final rawOwner = map['owner_user_id'];
    if (rawOwner is! String || canonicalOwnerId(rawOwner) != canonicalOwner) {
      return null;
    }

    final rawCachedAt = map['cached_at'];
    if (rawCachedAt is! String) return null;
    final cachedAt = DateTime.tryParse(rawCachedAt)?.toUtc();
    if (cachedAt == null) return null;

    final rawPayload = map['payload'];
    if (rawPayload is! Map) return null;
    return (
      payload: Map<String, dynamic>.from(rawPayload),
      cachedAt: cachedAt,
    );
  }

  /// Persists a versioned, owner-scoped envelope payload. Best-effort: storage
  /// or encoding failures are ignored so online operations never break.
  static Future<bool> writeEnvelope({
    required LocalJsonKeyValueStore store,
    required String key,
    required String ownerUserId,
    required int schemaVersion,
    required DateTime cachedAt,
    required Map<String, Object?> payload,
  }) async {
    final canonicalOwner = canonicalOwnerId(ownerUserId);
    if (canonicalOwner == null) return false;

    final String encoded;
    try {
      encoded = jsonEncode({
        'schema_version': schemaVersion,
        'owner_user_id': canonicalOwner,
        'cached_at': cachedAt.toUtc().toIso8601String(),
        'payload': payload,
      });
    } on Object {
      return false;
    }

    try {
      return await store.writeString(key, encoded);
    } on Object {
      return false;
    }
  }

  static Future<void> removeKey({
    required LocalJsonKeyValueStore store,
    required String key,
  }) async {
    try {
      await store.remove(key);
    } on Object {
      // Ignore cleanup failures; keys remain strictly owner-scoped.
    }
  }
}
