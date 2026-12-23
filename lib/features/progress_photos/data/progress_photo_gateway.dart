import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

typedef ProgressPhotoDataRow = Map<String, dynamic>;

enum ProgressPhotoGatewayFailureKind {
  permissionDenied,
  notFound,
  invalidData,
  conflict,
  unavailable,
}

class ProgressPhotoGatewayException implements Exception {
  const ProgressPhotoGatewayException(this.kind);
  final ProgressPhotoGatewayFailureKind kind;
}

abstract interface class ProgressPhotoMetadataGateway {
  String? get authenticatedUserId;
  Future<ProgressPhotoDataRow> insert(String ownerId, ProgressPhotoDataRow row);
  Future<ProgressPhotoDataRow?> select(String ownerId, String id);
  Future<List<ProgressPhotoDataRow>> selectPage(
    String ownerId, {
    String? from,
    String? through,
    String? beforeDate,
    String? beforeId,
    required int limit,
  });
  Future<ProgressPhotoDataRow?> update(
    String ownerId,
    String id,
    ProgressPhotoDataRow values, {
    required DateTime expectedUpdatedAt,
  });
  Future<bool> delete(
    String ownerId,
    String id, {
    required DateTime expectedUpdatedAt,
  });
}

abstract interface class ProgressPhotoObjectGateway {
  String? get authenticatedUserId;
  Future<void> upload(
    String ownerId,
    String path,
    Uint8List bytes,
    String mimeType,
  );
  Future<String> createSignedUrl(
    String ownerId,
    String path,
    int expiresInSeconds,
  );
  Future<void> delete(String ownerId, String path);
}

class SupabaseProgressPhotoMetadataGateway
    implements ProgressPhotoMetadataGateway {
  const SupabaseProgressPhotoMetadataGateway(this._client);
  final SupabaseClient _client;

  @override
  String? get authenticatedUserId => _client.auth.currentUser?.id;

  void _requireOwner(String ownerId) {
    if (authenticatedUserId?.toLowerCase() != ownerId.toLowerCase()) {
      throw const ProgressPhotoGatewayException(
        ProgressPhotoGatewayFailureKind.permissionDenied,
      );
    }
  }

  @override
  Future<ProgressPhotoDataRow> insert(
    String ownerId,
    ProgressPhotoDataRow row,
  ) => _guard(() async {
    _requireOwner(ownerId);
    final inserted = await _client
        .from('progress_photos')
        .insert({...row, 'owner_user_id': ownerId})
        .select()
        .single();
    return Map<String, dynamic>.from(inserted);
  });

  @override
  Future<ProgressPhotoDataRow?> select(String ownerId, String id) =>
      _guard(() async {
        _requireOwner(ownerId);
        final row = await _client
            .from('progress_photos')
            .select()
            .eq('owner_user_id', ownerId)
            .eq('id', id)
            .maybeSingle();
        return row == null ? null : Map<String, dynamic>.from(row);
      });

  @override
  Future<List<ProgressPhotoDataRow>> selectPage(
    String ownerId, {
    String? from,
    String? through,
    String? beforeDate,
    String? beforeId,
    required int limit,
  }) => _guard(() async {
    _requireOwner(ownerId);
    var query = _client
        .from('progress_photos')
        .select()
        .eq('owner_user_id', ownerId);
    if (from != null) query = query.gte('capture_date', from);
    if (through != null) query = query.lte('capture_date', through);
    if (beforeDate != null && beforeId != null) {
      query = query.or(
        'capture_date.lt.$beforeDate,and(capture_date.eq.$beforeDate,id.lt.$beforeId)',
      );
    }
    final rows = await query
        .order('capture_date', ascending: false)
        .order('id', ascending: false)
        .limit(limit);
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  });

  @override
  Future<ProgressPhotoDataRow?> update(
    String ownerId,
    String id,
    ProgressPhotoDataRow values, {
    required DateTime expectedUpdatedAt,
  }) => _guard(() async {
    _requireOwner(ownerId);
    final row = await _client
        .from('progress_photos')
        .update(values)
        .eq('owner_user_id', ownerId)
        .eq('id', id)
        .eq('updated_at', expectedUpdatedAt.toUtc().toIso8601String())
        .select()
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  });

  @override
  Future<bool> delete(
    String ownerId,
    String id, {
    required DateTime expectedUpdatedAt,
  }) => _guard(() async {
    _requireOwner(ownerId);
    final rows = await _client
        .from('progress_photos')
        .delete()
        .eq('owner_user_id', ownerId)
        .eq('id', id)
        .eq('updated_at', expectedUpdatedAt.toUtc().toIso8601String())
        .select('id');
    return rows.isNotEmpty;
  });

  Future<T> _guard<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on ProgressPhotoGatewayException {
      rethrow;
    } on PostgrestException catch (error) {
      if (error.code == '42501') {
        throw const ProgressPhotoGatewayException(
          ProgressPhotoGatewayFailureKind.permissionDenied,
        );
      }
      if (error.code == '23505') {
        throw const ProgressPhotoGatewayException(
          ProgressPhotoGatewayFailureKind.conflict,
        );
      }
      if (error.code?.startsWith('22') == true ||
          error.code?.startsWith('23') == true) {
        throw const ProgressPhotoGatewayException(
          ProgressPhotoGatewayFailureKind.invalidData,
        );
      }
      throw const ProgressPhotoGatewayException(
        ProgressPhotoGatewayFailureKind.unavailable,
      );
    } on Object {
      throw const ProgressPhotoGatewayException(
        ProgressPhotoGatewayFailureKind.unavailable,
      );
    }
  }
}

class SupabaseProgressPhotoObjectGateway implements ProgressPhotoObjectGateway {
  const SupabaseProgressPhotoObjectGateway(this._client);
  final SupabaseClient _client;

  static const bucketName = 'progress-photos';

  @override
  String? get authenticatedUserId => _client.auth.currentUser?.id;

  void _requireOwner(String ownerId, String path) {
    final normalizedOwner = ownerId.toLowerCase();
    if (authenticatedUserId?.toLowerCase() != normalizedOwner ||
        (!path.startsWith('$ownerId/') &&
            !path.startsWith('$normalizedOwner/')) ||
        path.split('/').length != 2) {
      throw const ProgressPhotoGatewayException(
        ProgressPhotoGatewayFailureKind.permissionDenied,
      );
    }
  }

  @override
  Future<void> upload(
    String ownerId,
    String path,
    Uint8List bytes,
    String mimeType,
  ) async {
    _requireOwner(ownerId, path);
    try {
      await _client.storage
          .from(bucketName)
          .uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(
              contentType: mimeType,
              upsert: false,
              cacheControl: '0',
            ),
          );
      if (authenticatedUserId?.toLowerCase() != ownerId.toLowerCase()) {
        throw const ProgressPhotoGatewayException(
          ProgressPhotoGatewayFailureKind.permissionDenied,
        );
      }
    } on ProgressPhotoGatewayException {
      rethrow;
    } on StorageException catch (error) {
      throw ProgressPhotoGatewayException(_storageFailure(error));
    } on Object {
      throw const ProgressPhotoGatewayException(
        ProgressPhotoGatewayFailureKind.unavailable,
      );
    }
  }

  @override
  Future<String> createSignedUrl(
    String ownerId,
    String path,
    int expiresInSeconds,
  ) async {
    _requireOwner(ownerId, path);
    try {
      final url = await _client.storage
          .from(bucketName)
          .createSignedUrl(path, expiresInSeconds);
      if (authenticatedUserId?.toLowerCase() != ownerId.toLowerCase()) {
        throw const ProgressPhotoGatewayException(
          ProgressPhotoGatewayFailureKind.permissionDenied,
        );
      }
      return url;
    } on ProgressPhotoGatewayException {
      rethrow;
    } on StorageException catch (error) {
      throw ProgressPhotoGatewayException(_storageFailure(error));
    } on Object {
      throw const ProgressPhotoGatewayException(
        ProgressPhotoGatewayFailureKind.unavailable,
      );
    }
  }

  @override
  Future<void> delete(String ownerId, String path) async {
    _requireOwner(ownerId, path);
    try {
      await _client.storage.from(bucketName).remove([path]);
      if (authenticatedUserId?.toLowerCase() != ownerId.toLowerCase()) {
        throw const ProgressPhotoGatewayException(
          ProgressPhotoGatewayFailureKind.permissionDenied,
        );
      }
    } on ProgressPhotoGatewayException {
      rethrow;
    } on StorageException catch (error) {
      throw ProgressPhotoGatewayException(_storageFailure(error));
    } on Object {
      throw const ProgressPhotoGatewayException(
        ProgressPhotoGatewayFailureKind.unavailable,
      );
    }
  }

  ProgressPhotoGatewayFailureKind _storageFailure(StorageException error) {
    if (error.statusCode == '403') {
      return ProgressPhotoGatewayFailureKind.permissionDenied;
    }
    if (error.statusCode == '404') {
      return ProgressPhotoGatewayFailureKind.notFound;
    }
    if (error.statusCode == '409') {
      return ProgressPhotoGatewayFailureKind.conflict;
    }
    return ProgressPhotoGatewayFailureKind.unavailable;
  }
}
