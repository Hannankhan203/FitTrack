import 'dart:typed_data';

import '../domain/progress_photo.dart';
import '../domain/progress_photo_privacy.dart';
import '../domain/progress_photo_repository.dart';
import '../domain/progress_photo_values.dart';
import 'progress_photo_gateway.dart';
import '../../steps/domain/daily_steps_values.dart';

class SupabaseProgressPhotoRepository implements ProgressPhotoRepository {
  const SupabaseProgressPhotoRepository(this._gateway);
  final ProgressPhotoMetadataGateway _gateway;

  String? get _owner => _validOwner(_gateway.authenticatedUserId);

  @override
  Future<ProgressPhotoResult<ProgressPhoto>> create(
    ProgressPhotoDraft draft,
  ) async {
    final owner = _owner;
    if (owner == null) {
      return _failure(ProgressPhotoFailureKind.unauthenticated);
    }
    final id = newProgressPhotoUuid();
    final result = await _capture(
      owner,
      () => _gateway.insert(
        owner,
        draft.toDatabaseJson(id: id, ownerUserId: owner),
      ),
    );
    if (result case ProgressPhotoFailure<ProgressPhotoDataRow>(:final kind)) {
      return _failure(kind);
    }
    return _decode(
      (result as ProgressPhotoSuccess<ProgressPhotoDataRow>).value,
      owner,
      expectedId: id,
    );
  }

  @override
  Future<ProgressPhotoResult<ProgressPhoto?>> get(String id) async {
    final owner = _owner;
    if (owner == null) {
      return _failure(ProgressPhotoFailureKind.unauthenticated);
    }
    if (!_isUuid(id)) {
      return _failure(ProgressPhotoFailureKind.invalidData);
    }
    final result = await _capture(owner, () => _gateway.select(owner, id));
    if (result case ProgressPhotoFailure<ProgressPhotoDataRow?>(:final kind)) {
      return _failure(kind);
    }
    final row = (result as ProgressPhotoSuccess<ProgressPhotoDataRow?>).value;
    if (row == null) return const ProgressPhotoSuccess(null);
    final decoded = _decode(row, owner, expectedId: id);
    if (decoded case ProgressPhotoFailure<ProgressPhoto>(:final kind)) {
      return _failure(kind);
    }
    return ProgressPhotoSuccess(
      (decoded as ProgressPhotoSuccess<ProgressPhoto>).value,
    );
  }

  @override
  Future<ProgressPhotoResult<ProgressPhotoPage>> page(
    ProgressPhotoFilter filter,
  ) async {
    final owner = _owner;
    if (owner == null) {
      return _failure(ProgressPhotoFailureKind.unauthenticated);
    }
    final result = await _capture(
      owner,
      () => _gateway.selectPage(
        owner,
        from: filter.from == null ? null : formatStepsDate(filter.from!),
        through: filter.through == null
            ? null
            : formatStepsDate(filter.through!),
        beforeDate: filter.beforeDate == null
            ? null
            : formatStepsDate(filter.beforeDate!),
        beforeId: filter.beforeId,
        limit: filter.limit,
      ),
    );
    if (result case ProgressPhotoFailure<List<ProgressPhotoDataRow>>(
      :final kind,
    )) {
      return _failure(kind);
    }
    try {
      final rows =
          (result as ProgressPhotoSuccess<List<ProgressPhotoDataRow>>).value;
      final photos = rows.map((row) => _decodeValue(row, owner)).toList();
      for (var index = 0; index < photos.length; index++) {
        final photo = photos[index];
        if ((filter.from != null && photo.captureDate.isBefore(filter.from!)) ||
            (filter.through != null &&
                photo.captureDate.isAfter(filter.through!)) ||
            (filter.beforeDate != null &&
                (photo.captureDate.isAfter(filter.beforeDate!) ||
                    (photo.captureDate == filter.beforeDate &&
                        photo.id.compareTo(filter.beforeId!) >= 0)))) {
          return _failure(ProgressPhotoFailureKind.invalidData);
        }
        if (index > 0) {
          final previous = photos[index - 1];
          if (previous.captureDate.isBefore(photo.captureDate) ||
              (previous.captureDate == photo.captureDate &&
                  previous.id.compareTo(photo.id) <= 0)) {
            return _failure(ProgressPhotoFailureKind.invalidData);
          }
        }
      }
      final hasMore = photos.length == filter.limit;
      final last = hasMore && photos.isNotEmpty ? photos.last : null;
      return ProgressPhotoSuccess(
        ProgressPhotoPage(
          photos: photos,
          hasMore: hasMore,
          nextDate: last?.captureDate,
          nextId: last?.id,
        ),
      );
    } on _ProgressPhotoOwnershipException {
      return _failure(ProgressPhotoFailureKind.ownershipMismatch);
    } on ProgressPhotoValidationException {
      return _failure(ProgressPhotoFailureKind.invalidData);
    } on Object {
      return _failure(ProgressPhotoFailureKind.invalidData);
    }
  }

  @override
  Future<ProgressPhotoResult<ProgressPhoto>> update(
    String id,
    ProgressPhotoUpdate update, {
    required DateTime expectedUpdatedAt,
  }) async {
    final owner = _owner;
    if (owner == null) {
      return _failure(ProgressPhotoFailureKind.unauthenticated);
    }
    if (!_isUuid(id)) {
      return _failure(ProgressPhotoFailureKind.invalidData);
    }
    final result = await _capture(
      owner,
      () => _gateway.update(
        owner,
        id,
        update.toDatabaseJson(),
        expectedUpdatedAt: expectedUpdatedAt,
      ),
    );
    if (result case ProgressPhotoFailure<ProgressPhotoDataRow?>(:final kind)) {
      return _failure(kind);
    }
    final row = (result as ProgressPhotoSuccess<ProgressPhotoDataRow?>).value;
    if (row == null) return _failure(await _missingOrConflict(owner, id));
    return _decode(row, owner, expectedId: id);
  }

  @override
  Future<ProgressPhotoResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) async {
    final owner = _owner;
    if (owner == null) {
      return _failure(ProgressPhotoFailureKind.unauthenticated);
    }
    if (!_isUuid(id)) {
      return _failure(ProgressPhotoFailureKind.invalidData);
    }
    final result = await _capture(
      owner,
      () => _gateway.delete(owner, id, expectedUpdatedAt: expectedUpdatedAt),
    );
    if (result case ProgressPhotoFailure<bool>(:final kind)) {
      return _failure(kind);
    }
    if ((result as ProgressPhotoSuccess<bool>).value) {
      return const ProgressPhotoSuccess(null);
    }
    return _failure(await _missingOrConflict(owner, id));
  }

  Future<ProgressPhotoFailureKind> _missingOrConflict(
    String owner,
    String id,
  ) async {
    final current = await get(id);
    if (!_sameUser(owner)) return ProgressPhotoFailureKind.ownershipMismatch;
    if (current case ProgressPhotoSuccess<ProgressPhoto?>(value: final value?)
        when value.ownerUserId.toLowerCase() == owner.toLowerCase()) {
      return ProgressPhotoFailureKind.conflict;
    }
    if (current case ProgressPhotoFailure<ProgressPhoto?>(:final kind)) {
      return kind;
    }
    return ProgressPhotoFailureKind.notFound;
  }

  ProgressPhotoResult<ProgressPhoto> _decode(
    ProgressPhotoDataRow row,
    String owner, {
    String? expectedId,
  }) {
    try {
      final photo = _decodeValue(row, owner);
      if (expectedId != null && photo.id != expectedId) {
        return _failure(ProgressPhotoFailureKind.invalidData);
      }
      return ProgressPhotoSuccess(photo);
    } on _ProgressPhotoOwnershipException {
      return _failure(ProgressPhotoFailureKind.ownershipMismatch);
    } on ProgressPhotoValidationException {
      return _failure(ProgressPhotoFailureKind.invalidData);
    } on FormatException {
      return _failure(ProgressPhotoFailureKind.invalidData);
    } on ArgumentError {
      return _failure(ProgressPhotoFailureKind.invalidData);
    } on TypeError {
      return _failure(ProgressPhotoFailureKind.invalidData);
    }
  }

  ProgressPhoto _decodeValue(ProgressPhotoDataRow row, String owner) {
    final photo = ProgressPhoto.fromJson(row);
    if (photo.ownerUserId.toLowerCase() != owner.toLowerCase()) {
      throw const _ProgressPhotoOwnershipException();
    }
    return photo;
  }

  bool _sameUser(String owner) =>
      _gateway.authenticatedUserId?.toLowerCase() == owner.toLowerCase();
  String? _validOwner(String? value) =>
      value != null && _isUuid(value) ? value.toLowerCase() : null;
  bool _isUuid(String value) => RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  ).hasMatch(value);

  Future<ProgressPhotoResult<T>> _capture<T>(
    String owner,
    Future<T> Function() operation,
  ) async {
    try {
      final value = await operation();
      return _sameUser(owner)
          ? ProgressPhotoSuccess(value)
          : _failure(ProgressPhotoFailureKind.ownershipMismatch);
    } on ProgressPhotoGatewayException catch (error) {
      return _failure(
        _sameUser(owner)
            ? _map(error.kind)
            : ProgressPhotoFailureKind.ownershipMismatch,
      );
    } on ProgressPhotoValidationException {
      return _failure(ProgressPhotoFailureKind.invalidData);
    } on Object {
      return _failure(
        _sameUser(owner)
            ? ProgressPhotoFailureKind.unexpected
            : ProgressPhotoFailureKind.ownershipMismatch,
      );
    }
  }

  ProgressPhotoFailureKind _map(ProgressPhotoGatewayFailureKind kind) =>
      switch (kind) {
        ProgressPhotoGatewayFailureKind.permissionDenied =>
          ProgressPhotoFailureKind.permissionDenied,
        ProgressPhotoGatewayFailureKind.notFound =>
          ProgressPhotoFailureKind.notFound,
        ProgressPhotoGatewayFailureKind.invalidData =>
          ProgressPhotoFailureKind.invalidData,
        ProgressPhotoGatewayFailureKind.conflict =>
          ProgressPhotoFailureKind.conflict,
        ProgressPhotoGatewayFailureKind.unavailable =>
          ProgressPhotoFailureKind.unavailable,
      };

  ProgressPhotoFailure<T> _failure<T>(ProgressPhotoFailureKind kind) =>
      ProgressPhotoFailure(kind);
}

class SupabaseProgressPhotoStorageRepository
    implements
        ProgressPhotoStorageRepository,
        SanitizedProgressPhotoStorageRepository {
  const SupabaseProgressPhotoStorageRepository(this._gateway);
  final ProgressPhotoObjectGateway _gateway;

  @override
  Future<ProgressPhotoStorageResult<void>> upload(
    ProgressPhoto photo,
    Uint8List bytes,
  ) async {
    late final SanitizedProgressPhotoPayload payload;
    try {
      payload = prepareProgressPhotoUpload(bytes, mimeType: photo.mimeType);
    } on ProgressPhotoValidationException {
      return const ProgressPhotoStorageFailure(
        ProgressPhotoFailureKind.invalidData,
      );
    }
    try {
      return await uploadSanitized(photo, payload);
    } finally {
      payload.bytes.fillRange(0, payload.bytes.length, 0);
    }
  }

  @override
  Future<ProgressPhotoStorageResult<void>> uploadSanitized(
    ProgressPhoto photo,
    SanitizedProgressPhotoPayload payload,
  ) async {
    final bytes = payload.bytes;
    if (payload.mimeType != photo.mimeType ||
        bytes.length != photo.fileSizeBytes ||
        bytes.length > maxProgressPhotoBytes ||
        !progressPhotoContentMatches(bytes, photo.mimeType)) {
      return const ProgressPhotoStorageFailure(
        ProgressPhotoFailureKind.invalidData,
      );
    }
    return _capture(
      photo.ownerUserId,
      () => _gateway.upload(
        photo.ownerUserId,
        photo.storageObjectPath,
        bytes,
        photo.mimeType,
      ),
    );
  }

  @override
  Future<ProgressPhotoStorageResult<String>> signedViewUrl(
    ProgressPhoto photo, {
    Duration lifetime = const Duration(minutes: 10),
  }) async {
    final seconds = lifetime.inSeconds;
    if (seconds < 60 || seconds > 3600) {
      return const ProgressPhotoStorageFailure(
        ProgressPhotoFailureKind.invalidData,
      );
    }
    final result = await _capture(
      photo.ownerUserId,
      () => _gateway.createSignedUrl(
        photo.ownerUserId,
        photo.storageObjectPath,
        seconds,
      ),
    );
    if (result case ProgressPhotoStorageFailure<String>(:final kind)) {
      return ProgressPhotoStorageFailure(kind);
    }
    final url = (result as ProgressPhotoStorageSuccess<String>).value;
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || uri.scheme != 'https') {
      return const ProgressPhotoStorageFailure(
        ProgressPhotoFailureKind.unavailable,
      );
    }
    return ProgressPhotoStorageSuccess(url);
  }

  @override
  Future<ProgressPhotoStorageResult<void>> delete(ProgressPhoto photo) =>
      _capture(
        photo.ownerUserId,
        () => _gateway.delete(photo.ownerUserId, photo.storageObjectPath),
      );

  Future<ProgressPhotoStorageResult<T>> _capture<T>(
    String owner,
    Future<T> Function() operation,
  ) async {
    if (_gateway.authenticatedUserId?.toLowerCase() != owner.toLowerCase()) {
      return const ProgressPhotoStorageFailure(
        ProgressPhotoFailureKind.unauthenticated,
      );
    }
    late final T value;
    try {
      value = await operation();
    } on ProgressPhotoGatewayException catch (error) {
      return ProgressPhotoStorageFailure(
        _gateway.authenticatedUserId?.toLowerCase() == owner.toLowerCase()
            ? switch (error.kind) {
                ProgressPhotoGatewayFailureKind.permissionDenied =>
                  ProgressPhotoFailureKind.permissionDenied,
                ProgressPhotoGatewayFailureKind.notFound =>
                  ProgressPhotoFailureKind.notFound,
                ProgressPhotoGatewayFailureKind.invalidData =>
                  ProgressPhotoFailureKind.invalidData,
                ProgressPhotoGatewayFailureKind.conflict =>
                  ProgressPhotoFailureKind.conflict,
                ProgressPhotoGatewayFailureKind.unavailable =>
                  ProgressPhotoFailureKind.unavailable,
              }
            : ProgressPhotoFailureKind.ownershipMismatch,
      );
    } on Object {
      return ProgressPhotoStorageFailure(
        _gateway.authenticatedUserId?.toLowerCase() == owner.toLowerCase()
            ? ProgressPhotoFailureKind.unexpected
            : ProgressPhotoFailureKind.ownershipMismatch,
      );
    }
    return _gateway.authenticatedUserId?.toLowerCase() == owner.toLowerCase()
        ? ProgressPhotoStorageSuccess(value)
        : const ProgressPhotoStorageFailure(
            ProgressPhotoFailureKind.ownershipMismatch,
          );
  }
}

final class _ProgressPhotoOwnershipException implements Exception {
  const _ProgressPhotoOwnershipException();
}
