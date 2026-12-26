import 'dart:typed_data';

import 'progress_photo.dart';
import 'progress_photo_privacy.dart';
import 'progress_photo_values.dart';

abstract interface class ProgressPhotoRepository {
  Future<ProgressPhotoResult<ProgressPhoto>> create(ProgressPhotoDraft draft);
  Future<ProgressPhotoResult<ProgressPhoto?>> get(String id);
  Future<ProgressPhotoResult<ProgressPhotoPage>> page(
    ProgressPhotoFilter filter,
  );
  Future<ProgressPhotoResult<ProgressPhoto>> update(
    String id,
    ProgressPhotoUpdate update, {
    required DateTime expectedUpdatedAt,
  });
  Future<ProgressPhotoResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  });
}

abstract interface class ProgressPhotoStorageRepository {
  Future<ProgressPhotoStorageResult<void>> upload(
    ProgressPhoto photo,
    Uint8List bytes,
  );
  Future<ProgressPhotoStorageResult<String>> signedViewUrl(
    ProgressPhoto photo, {
    Duration lifetime = const Duration(minutes: 10),
  });
  Future<ProgressPhotoStorageResult<void>> delete(ProgressPhoto photo);
}

/// Implemented by the production storage adapter so lifecycle calls can pass
/// a sanitizer-created payload without re-encoding it a second time.
abstract interface class SanitizedProgressPhotoStorageRepository {
  Future<ProgressPhotoStorageResult<void>> uploadSanitized(
    ProgressPhoto photo,
    SanitizedProgressPhotoPayload payload,
  );
}

enum ProgressPhotoFailureKind {
  unauthenticated,
  ownershipMismatch,
  permissionDenied,
  notFound,
  invalidData,
  conflict,
  unavailable,
  unexpected,
  storageFailure,
  partialFailure,
}

sealed class ProgressPhotoResult<T> {
  const ProgressPhotoResult();
}

final class ProgressPhotoSuccess<T> extends ProgressPhotoResult<T> {
  const ProgressPhotoSuccess(this.value);
  final T value;
}

final class ProgressPhotoFailure<T> extends ProgressPhotoResult<T> {
  const ProgressPhotoFailure(this.kind);
  final ProgressPhotoFailureKind kind;
}

sealed class ProgressPhotoStorageResult<T> {
  const ProgressPhotoStorageResult();
}

final class ProgressPhotoStorageSuccess<T>
    extends ProgressPhotoStorageResult<T> {
  const ProgressPhotoStorageSuccess(this.value);
  final T value;
}

final class ProgressPhotoStorageFailure<T>
    extends ProgressPhotoStorageResult<T> {
  const ProgressPhotoStorageFailure(this.kind);
  final ProgressPhotoFailureKind kind;
}

/// Ordered stages matching the actual upload pipeline execution order.
enum ProgressPhotoUploadStage {
  preparing,
  sanitizing,
  savingMetadata,
  uploading,
}

/// Coordinates metadata and object mutations. Failed object uploads compensate
/// the metadata row; storage deletion must succeed before metadata is removed.
final class ProgressPhotoLifecycleService {
  const ProgressPhotoLifecycleService({
    required this.metadata,
    required this.storage,
  });

  final ProgressPhotoRepository metadata;
  final ProgressPhotoStorageRepository storage;

  Future<ProgressPhotoResult<ProgressPhoto>> create(
    ProgressPhotoDraft draft,
    Uint8List bytes,
  ) async {
    if (bytes.length != draft.fileSizeBytes ||
        !progressPhotoContentMatches(bytes, draft.mimeType)) {
      return const ProgressPhotoFailure(ProgressPhotoFailureKind.invalidData);
    }
    late final SanitizedProgressPhotoPayload payload;
    try {
      payload = prepareProgressPhotoUpload(bytes, mimeType: draft.mimeType);
    } on ProgressPhotoValidationException {
      return const ProgressPhotoFailure(ProgressPhotoFailureKind.invalidData);
    }
    try {
      final sanitizedDraft = ProgressPhotoDraft(
        captureDate: draft.captureDate,
        mimeType: draft.mimeType,
        fileSizeBytes: payload.bytes.length,
        imageWidth: draft.imageWidth,
        imageHeight: draft.imageHeight,
        note: draft.note,
      );
      return await _createSanitized(sanitizedDraft, payload);
    } finally {
      payload.bytes.fillRange(0, payload.bytes.length, 0);
    }
  }

  /// Async variant of [create] that uses [prepareProgressPhotoUploadAsync]
  /// (browser-native JPEG sanitization on Flutter Web) and reports actual
  /// lifecycle stages via [onStage].
  Future<ProgressPhotoResult<ProgressPhoto>> createWithProgress(
    ProgressPhotoDraft draft,
    Uint8List bytes, {
    void Function(ProgressPhotoUploadStage stage)? onStage,
  }) async {
    onStage?.call(ProgressPhotoUploadStage.preparing);
    if (bytes.length != draft.fileSizeBytes ||
        !progressPhotoContentMatches(bytes, draft.mimeType)) {
      return const ProgressPhotoFailure(ProgressPhotoFailureKind.invalidData);
    }
    onStage?.call(ProgressPhotoUploadStage.sanitizing);
    late final SanitizedProgressPhotoPayload payload;
    try {
      payload = await prepareProgressPhotoUploadAsync(
        bytes,
        mimeType: draft.mimeType,
      );
    } on ProgressPhotoValidationException {
      return const ProgressPhotoFailure(ProgressPhotoFailureKind.invalidData);
    }
    try {
      final sanitizedDraft = ProgressPhotoDraft(
        captureDate: draft.captureDate,
        mimeType: draft.mimeType,
        fileSizeBytes: payload.bytes.length,
        imageWidth: draft.imageWidth,
        imageHeight: draft.imageHeight,
        note: draft.note,
      );
      return await _createSanitized(sanitizedDraft, payload, onStage: onStage);
    } finally {
      payload.bytes.fillRange(0, payload.bytes.length, 0);
    }
  }

  Future<ProgressPhotoResult<ProgressPhoto>> _createSanitized(
    ProgressPhotoDraft draft,
    SanitizedProgressPhotoPayload payload, {
    void Function(ProgressPhotoUploadStage stage)? onStage,
  }) async {
    onStage?.call(ProgressPhotoUploadStage.savingMetadata);
    final created = await metadata.create(draft);
    if (created case ProgressPhotoFailure<ProgressPhoto>(:final kind)) {
      return ProgressPhotoFailure(kind);
    }
    final photo = (created as ProgressPhotoSuccess<ProgressPhoto>).value;
    onStage?.call(ProgressPhotoUploadStage.uploading);
    final storageRepository = storage;
    final uploaded =
        storageRepository is SanitizedProgressPhotoStorageRepository
        ? await (storageRepository as SanitizedProgressPhotoStorageRepository)
              .uploadSanitized(photo, payload)
        : await storageRepository.upload(photo, payload.bytes);
    if (uploaded is ProgressPhotoStorageSuccess<void>) {
      return ProgressPhotoSuccess(photo);
    }
    final objectCleanup = await storage.delete(photo);
    if (objectCleanup is ProgressPhotoStorageFailure<void>) {
      return const ProgressPhotoFailure(
        ProgressPhotoFailureKind.partialFailure,
      );
    }
    final cleanup = await metadata.delete(
      photo.id,
      expectedUpdatedAt: photo.updatedAt,
    );
    if (cleanup is ProgressPhotoSuccess<void>) {
      return const ProgressPhotoFailure(
        ProgressPhotoFailureKind.storageFailure,
      );
    }
    return const ProgressPhotoFailure(ProgressPhotoFailureKind.partialFailure);
  }

  Future<ProgressPhotoResult<void>> delete(ProgressPhoto photo) async {
    final current = await metadata.get(photo.id);
    if (current case ProgressPhotoFailure<ProgressPhoto?>(:final kind)) {
      return ProgressPhotoFailure(kind);
    }
    final actual = (current as ProgressPhotoSuccess<ProgressPhoto?>).value;
    if (actual == null) {
      return const ProgressPhotoFailure(ProgressPhotoFailureKind.notFound);
    }
    if (actual.ownerUserId != photo.ownerUserId || actual.id != photo.id) {
      return const ProgressPhotoFailure(
        ProgressPhotoFailureKind.ownershipMismatch,
      );
    }
    final objectDeleted = await storage.delete(actual);
    if (objectDeleted case ProgressPhotoStorageFailure<void>(:final kind)
        when kind != ProgressPhotoFailureKind.notFound) {
      return ProgressPhotoFailure(kind);
    }
    final rowDeleted = await metadata.delete(
      actual.id,
      expectedUpdatedAt: actual.updatedAt,
    );
    if (rowDeleted is ProgressPhotoFailure<void>) {
      return const ProgressPhotoFailure(
        ProgressPhotoFailureKind.partialFailure,
      );
    }
    return const ProgressPhotoSuccess(null);
  }
}

class ProgressPhotoRepositories {
  const ProgressPhotoRepositories({
    required this.metadata,
    required this.storage,
    this.authenticatedUserId,
    this.authenticatedUserChanges,
  });
  final ProgressPhotoRepository metadata;
  final ProgressPhotoStorageRepository storage;
  final String? Function()? authenticatedUserId;
  final Stream<String?>? authenticatedUserChanges;
  String? get currentUserId => authenticatedUserId?.call();
  ProgressPhotoLifecycleService get lifecycle =>
      ProgressPhotoLifecycleService(metadata: metadata, storage: storage);
}
