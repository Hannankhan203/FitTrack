import 'package:flutter/painting.dart';

import '../domain/progress_photo.dart';
import '../domain/progress_photo_repository.dart';

/// Per-history private URL cache. URLs live only in memory and are refreshed
/// before their requested signed lifetime expires.
class ProgressPhotoUrlCache {
  ProgressPhotoUrlCache({required this.storage, required this.currentOwnerId});

  final ProgressPhotoStorageRepository storage;
  final String? Function() currentOwnerId;
  final Map<String, ({String url, DateTime expiresAt})> _urls = {};
  final Map<String, Future<String?>> _pending = {};
  String? _owner;
  int _generation = 0;

  Future<String?> urlFor(ProgressPhoto photo) async {
    final owner = currentOwnerId();
    if (owner == null) {
      clear();
      return null;
    }
    if (!_sameOwner(photo.ownerUserId, owner)) return null;
    bindOwner(owner);
    final existing = _urls[photo.id];
    if (existing != null && existing.expiresAt.isAfter(DateTime.now())) {
      return existing.url;
    }
    final pending = _pending[photo.id];
    if (pending != null) return pending;
    final generation = _generation;
    final request = _fetch(photo, owner, generation);
    _pending[photo.id] = request;
    try {
      return await request;
    } finally {
      if (identical(_pending[photo.id], request)) _pending.remove(photo.id);
    }
  }

  Future<String?> refreshAfterLoadFailure(
    ProgressPhoto photo,
    String failedUrl,
  ) async {
    final owner = currentOwnerId();
    if (owner == null) {
      clear();
      return null;
    }
    if (!_sameOwner(owner, photo.ownerUserId)) return null;
    bindOwner(owner);
    if (_urls[photo.id]?.url == failedUrl) {
      _evict(failedUrl);
      _urls.remove(photo.id);
    }
    return urlFor(photo);
  }

  void bindOwner(String? owner) {
    if (_owner?.toLowerCase() == owner?.toLowerCase()) return;
    clear();
    _owner = owner;
  }

  void clear() {
    _generation++;
    for (final value in _urls.values) {
      _evict(value.url);
    }
    _urls.clear();
    _pending.clear();
    _owner = null;
  }

  Future<String?> _fetch(
    ProgressPhoto photo,
    String owner,
    int generation,
  ) async {
    late final ProgressPhotoStorageResult<String> result;
    try {
      result = await storage.signedViewUrl(photo);
    } on Object {
      return null;
    }
    if (result is! ProgressPhotoStorageSuccess<String> ||
        generation != _generation ||
        !_sameOwner(owner, currentOwnerId()) ||
        !_sameOwner(owner, photo.ownerUserId)) {
      return null;
    }
    final expiresAt = DateTime.now().add(const Duration(minutes: 9));
    _urls[photo.id] = (url: result.value, expiresAt: expiresAt);
    return result.value;
  }

  bool _sameOwner(String? left, String? right) =>
      left != null &&
      right != null &&
      left.toLowerCase() == right.toLowerCase();

  void _evict(String url) {
    NetworkImage(url).evict();
  }
}
