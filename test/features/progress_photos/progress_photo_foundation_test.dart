import 'dart:typed_data';
import 'dart:io';

import 'package:fittrack/features/progress_photos/data/progress_photo_gateway.dart';
import 'package:fittrack/features/progress_photos/data/supabase_progress_photo_repositories.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo_repository.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo_privacy.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo_values.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_url_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image_lib;

const ownerId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const otherOwnerId = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const photoId = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
const newestPhotoId = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee';
const olderSameDayPhotoId = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbc';
const oldDatePhotoId = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';

void main() {
  group('ProgressPhoto domain', () {
    test('serializes a date-only capture date and private object path', () {
      final photo = _photo();
      final json = photo.toJson();
      expect(json['capture_date'], '2026-12-01');
      expect(json['storage_object_path'], '$ownerId/$photoId.jpg');
      expect(json.containsKey('signed_url'), isFalse);
      expect(ProgressPhoto.fromJson(json), isA<ProgressPhoto>());
    });

    test('draft rejects unsupported MIME and mismatched extension', () {
      expect(
        () => _draft(mimeType: 'image/gif'),
        throwsA(isA<ProgressPhotoValidationException>()),
      );
      expect(
        () => _draft(fileExtension: 'png'),
        throwsA(isA<ProgressPhotoValidationException>()),
      );
      expect(_draft(fileExtension: 'jpeg').mimeType, 'image/jpeg');
    });

    test('content signature must match the declared supported image type', () {
      expect(
        progressPhotoContentMatches([0xff, 0xd8, 0xff], 'image/jpeg'),
        isTrue,
      );
      expect(progressPhotoContentMatches([1, 2, 3], 'image/jpeg'), isFalse);
    });

    test('accepts exactly 10 MB and rejects empty or oversized files', () {
      expect(
        _draft(fileSizeBytes: maxProgressPhotoBytes).fileSizeBytes,
        maxProgressPhotoBytes,
      );
      for (final size in [0, maxProgressPhotoBytes + 1]) {
        expect(
          () => _draft(fileSizeBytes: size),
          throwsA(isA<ProgressPhotoValidationException>()),
        );
      }
    });

    test('draft leaves optional dimensions and note unset by default', () {
      final draft = ProgressPhotoDraft(
        captureDate: DateTime(2026, 12, 1),
        mimeType: 'image/jpeg',
        fileSizeBytes: 3,
      );
      expect(draft.imageWidth, isNull);
      expect(draft.imageHeight, isNull);
      expect(draft.note, isNull);
    });

    test('rejects future dates, invalid dimension pairs, and long notes', () {
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      expect(
        () => _draft(captureDate: tomorrow),
        throwsA(isA<ProgressPhotoValidationException>()),
      );
      expect(
        () => _draft(imageWidth: 800),
        throwsA(isA<ProgressPhotoValidationException>()),
      );
      expect(
        () => _draft(note: 'n' * (maxProgressPhotoNoteLength + 1)),
        throwsA(isA<ProgressPhotoValidationException>()),
      );
    });

    test('page copies photo list to preserve immutability', () {
      final values = [_photo()];
      final page = ProgressPhotoPage(
        photos: values,
        hasMore: false,
        nextDate: null,
        nextId: null,
      );
      values.clear();
      expect(page.photos, hasLength(1));
      expect(() => page.photos.clear(), throwsUnsupportedError);
    });

    test(
      'migration source declares private owner-scoped storage contracts',
      () {
        final source = File(
          'supabase/migrations/202612090013_progress_photos.sql',
        ).readAsStringSync();
        expect(
          source,
          contains('create table if not exists public.progress_photos'),
        );
        expect(source, contains("'progress-photos'"));
        expect(source, contains('public = false'));
        expect(source, contains('enable row level security'));
        expect(
          source,
          contains('image_width is not null and image_height is not null'),
        );
        expect(source, contains('(select auth.uid()) = owner_user_id'));
        expect(source, contains('progress_photos_storage_delete_owner'));
        expect(source, contains("when 'image/jpeg' then 'jpg'"));
        expect(source, contains(r'[.](jpg|png|webp)$'));
        expect(source, isNot(contains(r'[.](jpe?g|png|webp)$')));
      },
    );

    test(
      'storage path must match the owner, photo ID, and format extension',
      () {
        expect(
          () => ProgressPhoto(
            id: photoId,
            ownerUserId: ownerId,
            storageObjectPath: '$otherOwnerId/$photoId.jpg',
            captureDate: DateTime(2026, 12, 1),
            createdAt: DateTime.utc(2026, 12, 1),
            updatedAt: DateTime.utc(2026, 12, 1),
            mimeType: 'image/jpeg',
            fileSizeBytes: 2,
            imageWidth: null,
            imageHeight: null,
            note: null,
          ),
          throwsA(isA<ProgressPhotoValidationException>()),
        );
      },
    );
  });

  group('Supabase repository adapters with fakes', () {
    test(
      'creates owner-scoped metadata and does not accept caller owner ID',
      () async {
        final gateway = _MetadataGateway()..userId = ownerId;
        final repository = SupabaseProgressPhotoRepository(gateway);
        final result = await repository.create(_draft());
        expect(result, isA<ProgressPhotoSuccess<ProgressPhoto>>());
        expect(gateway.insertedOwner, ownerId);
        final photo = (result as ProgressPhotoSuccess<ProgressPhoto>).value;
        expect(photo.ownerUserId, ownerId);
        expect(photo.storageObjectPath, '$ownerId/${photo.id}.jpg');
      },
    );

    test('session change during create rejects result', () async {
      final gateway = _MetadataGateway()..userId = ownerId;
      gateway.beforeInsert = () async => gateway.userId = otherOwnerId;
      final result = await SupabaseProgressPhotoRepository(gateway)
          .create(_draft());
      expect(
        result,
        isA<ProgressPhotoFailure<ProgressPhoto>>().having(
          (failure) => failure.kind,
          'kind',
          ProgressPhotoFailureKind.ownershipMismatch,
        ),
      );
    });

    test('foreign owner rows are rejected after scoped page reads', () async {
      final gateway = _MetadataGateway()..userId = ownerId;
      gateway.returnForeignRows = true;
      gateway.rows.add(_photo(owner: otherOwnerId).toJson());
      final result = await SupabaseProgressPhotoRepository(gateway)
          .page(ProgressPhotoFilter(limit: 5));
      expect(result, isA<ProgressPhotoFailure<ProgressPhotoPage>>());
      expect(
        (result as ProgressPhotoFailure).kind,
        ProgressPhotoFailureKind.ownershipMismatch,
      );
    });

    test('page validates owner and chronological cursor ordering', () async {
      final gateway = _MetadataGateway()..userId = ownerId;
      gateway.rows.addAll([
        _photo(id: photoId, captureDate: DateTime.utc(2026, 12, 1)).toJson(),
        _photo(
          id: newestPhotoId,
          captureDate: DateTime.utc(2026, 12, 2),
        ).toJson(),
        _photo(
          id: oldDatePhotoId,
          captureDate: DateTime.utc(2026, 11, 30),
        ).toJson(),
        _photo(
          id: olderSameDayPhotoId,
          captureDate: DateTime.utc(2026, 12, 2),
        ).toJson(),
      ]);
      final result = await SupabaseProgressPhotoRepository(gateway)
          .page(ProgressPhotoFilter(limit: 2));
      expect(result, isA<ProgressPhotoSuccess<ProgressPhotoPage>>());
      expect(gateway.selectedOwner, ownerId);
      final firstPage =
          (result as ProgressPhotoSuccess<ProgressPhotoPage>).value;
      expect(firstPage.photos.map((photo) => photo.id), [
        newestPhotoId,
        olderSameDayPhotoId,
      ]);
      expect(firstPage.hasMore, isTrue);

      final next = await SupabaseProgressPhotoRepository(gateway).page(
        ProgressPhotoFilter(
          beforeDate: firstPage.nextDate,
          beforeId: firstPage.nextId,
          limit: 2,
        ),
      );
      expect(next, isA<ProgressPhotoSuccess<ProgressPhotoPage>>());
      final secondPage =
          (next as ProgressPhotoSuccess<ProgressPhotoPage>).value;
      expect(secondPage.photos.map((photo) => photo.id), [
        photoId,
        oldDatePhotoId,
      ]);
      expect(
        secondPage.photos.any((photo) => photo.id == olderSameDayPhotoId),
        isFalse,
      );
    });

    test('missing photo is a successful empty result', () async {
      final gateway = _MetadataGateway()..userId = ownerId;
      final result = await SupabaseProgressPhotoRepository(gateway)
          .get(photoId);
      expect(result, const ProgressPhotoSuccess<ProgressPhoto?>(null));
    });

    test(
      'metadata update preserves ownership and applies only editable fields',
      () async {
        final gateway = _MetadataGateway()..userId = ownerId;
        gateway.rows.add(_photo().toJson());
        final result = await SupabaseProgressPhotoRepository(gateway).update(
          photoId,
          ProgressPhotoUpdate(
            captureDate: DateTime(2026, 12, 2),
            note: 'Progress update',
          ),
          expectedUpdatedAt: _photo().updatedAt,
        );
        expect(result, isA<ProgressPhotoSuccess<ProgressPhoto>>());
        final updated = (result as ProgressPhotoSuccess<ProgressPhoto>).value;
        expect(updated.ownerUserId, ownerId);
        expect(updated.storageObjectPath, '$ownerId/$photoId.jpg');
        expect(updated.note, 'Progress update');
      },
    );

    test(
      'unauthenticated repository never calls the metadata gateway',
      () async {
        final gateway = _MetadataGateway();
        final result = await SupabaseProgressPhotoRepository(gateway)
            .create(_draft());
        expect(result, isA<ProgressPhotoFailure<ProgressPhoto>>());
        expect(gateway.insertedOwner, isNull);
      },
    );

    test('optimistic metadata update conflict is typed', () async {
      final gateway = _MetadataGateway()..userId = ownerId;
      gateway.rows.add(_photo().toJson());
      final stale = DateTime.utc(2025);
      final result = await SupabaseProgressPhotoRepository(gateway).update(
        photoId,
        ProgressPhotoUpdate(captureDate: DateTime(2026, 12, 2), note: null),
        expectedUpdatedAt: stale,
      );
      expect(result, isA<ProgressPhotoFailure<ProgressPhoto>>());
      expect(
        (result as ProgressPhotoFailure).kind,
        ProgressPhotoFailureKind.conflict,
      );
    });

    test('malformed metadata row in get maps to invalidData', () async {
      final gateway = _MetadataGateway()..userId = ownerId;
      gateway.rows.add({
        'id': photoId,
        'owner_user_id': ownerId,
        'capture_date': 12345,
      });
      final result = await SupabaseProgressPhotoRepository(gateway).get(photoId);
      expect(
        result,
        isA<ProgressPhotoFailure<ProgressPhoto?>>().having(
          (failure) => failure.kind,
          'kind',
          ProgressPhotoFailureKind.invalidData,
        ),
      );
    });

    test(
      'gateway error after account switch maps to ownershipMismatch',
      () async {
        final gateway = _MetadataGateway()
          ..userId = ownerId
          ..beforeSelect = () async {
            gateway.userId = otherOwnerId;
            throw const ProgressPhotoGatewayException(
              ProgressPhotoGatewayFailureKind.permissionDenied,
            );
          };
        final result = await SupabaseProgressPhotoRepository(gateway)
            .get(photoId);
        expect(
          result,
          isA<ProgressPhotoFailure<ProgressPhoto?>>().having(
            (failure) => failure.kind,
            'kind',
            ProgressPhotoFailureKind.ownershipMismatch,
          ),
        );
      },
    );
  });

  group('storage and lifecycle failure behavior', () {
    test('upload failure compensates metadata and returns failure', () async {
      final metadata = _MemoryRepository();
      final storage = _ObjectStorage()..uploadFails = true;
      final bytes = _validJpeg();
      final result = await ProgressPhotoLifecycleService(
        metadata: metadata,
        storage: storage,
      ).create(_draft(fileSizeBytes: bytes.length), bytes);
      expect(result, isA<ProgressPhotoFailure<ProgressPhoto>>());
      expect(metadata.photos, isEmpty);
      expect(storage.deleted, isTrue);
    });

    test(
      'failed upload cleanup reports partial failure and keeps metadata',
      () async {
        final metadata = _MemoryRepository();
        final storage = _ObjectStorage()
          ..uploadFails = true
          ..deleteFails = true;
        final bytes = _validJpeg();
        final result = await ProgressPhotoLifecycleService(
          metadata: metadata,
          storage: storage,
        ).create(_draft(fileSizeBytes: bytes.length), bytes);
        expect(result, isA<ProgressPhotoFailure<ProgressPhoto>>());
        expect(
          (result as ProgressPhotoFailure).kind,
          ProgressPhotoFailureKind.partialFailure,
        );
        expect(metadata.photos, hasLength(1));
        expect(storage.deleteCalls, 1);
        expect(metadata.deleteCalls, 0);
      },
    );

    test(
      'lifecycle sanitizes every upload and stores the sanitized length',
      () async {
        final metadata = _MemoryRepository();
        final storage = _ObjectStorage();
        final bytes = _validJpeg(withPrivateMarker: true);
        final result = await ProgressPhotoLifecycleService(
          metadata: metadata,
          storage: storage,
        ).create(_draft(fileSizeBytes: bytes.length), bytes);

        expect(result, isA<ProgressPhotoSuccess<ProgressPhoto>>());
        expect(storage.uploadedBytes, isNotNull);
        expect(
          metadata.photos.single.fileSizeBytes,
          storage.uploadedBytes!.length,
        );
        expect(
          String.fromCharCodes(storage.uploadedBytes!),
          isNot(contains('GPS_PRIVATE_MARKER')),
        );
        expect(
          progressPhotoContentMatches(storage.uploadedBytes!, 'image/jpeg'),
          isTrue,
        );
      },
    );

    test(
      'storage delete failure retains metadata and is not reported deleted',
      () async {
        final metadata = _MemoryRepository()..photos.add(_photo());
        final storage = _ObjectStorage()..deleteFails = true;
        final result = await ProgressPhotoLifecycleService(
          metadata: metadata,
          storage: storage,
        ).delete(_photo());
        expect(result, isA<ProgressPhotoFailure<void>>());
        expect(metadata.photos, hasLength(1));
      },
    );

    test(
      'deletion retry completes when the private object is already absent',
      () async {
        final metadata = _MemoryRepository()
          ..photos.add(_photo())
          ..failNextDelete = true;
        final storage = _ObjectStorage();
        final lifecycle = ProgressPhotoLifecycleService(
          metadata: metadata,
          storage: storage,
        );
        final first = await lifecycle.delete(_photo());
        expect(first, isA<ProgressPhotoFailure<void>>());
        expect(
          (first as ProgressPhotoFailure<void>).kind,
          ProgressPhotoFailureKind.partialFailure,
        );
        expect(metadata.photos, hasLength(1));
        expect(storage.deleteCalls, 1);
        expect(metadata.deleteCalls, 1);
        storage.returnNotFoundWhenDeleted = true;
        final retry = await lifecycle.delete(_photo());
        expect(retry, isA<ProgressPhotoSuccess<void>>());
        expect(metadata.photos, isEmpty);
        expect(storage.deleteCalls, 2);
        expect(metadata.deleteCalls, 2);
      },
    );

    test(
      'successful deletion removes storage object and metadata row',
      () async {
        final metadata = _MemoryRepository()..photos.add(_photo());
        final storage = _ObjectStorage();
        final result = await ProgressPhotoLifecycleService(
          metadata: metadata,
          storage: storage,
        ).delete(_photo());
        expect(result, isA<ProgressPhotoSuccess<void>>());
        expect(storage.deleted, isTrue);
        expect(storage.deleteCalls, 1);
        expect(metadata.deleteCalls, 1);
        expect(metadata.photos, isEmpty);
      },
    );

    test(
      'signed URL lifetime is bounded and URL is only returned temporarily',
      () async {
        final gateway = _ObjectGateway()..userId = ownerId;
        final storage = SupabaseProgressPhotoStorageRepository(gateway);
        final invalid = await storage.signedViewUrl(
          _photo(),
          lifetime: const Duration(days: 2),
        );
        expect(invalid, isA<ProgressPhotoStorageFailure<String>>());
        final valid = await storage.signedViewUrl(_photo());
        expect(valid, isA<ProgressPhotoStorageSuccess<String>>());
        expect(gateway.signedSeconds, 600);
        gateway.failSignedUrl = true;
        final failed = await storage.signedViewUrl(_photo());
        expect(failed, isA<ProgressPhotoStorageFailure<String>>());
        expect(
          (failed as ProgressPhotoStorageFailure<String>).kind,
          ProgressPhotoFailureKind.unavailable,
        );
        gateway.failSignedUrl = false;
        gateway.changeSessionDuringSign = true;
        final switched = await storage.signedViewUrl(_photo());
        expect(switched, isA<ProgressPhotoStorageFailure<String>>());
        expect(
          (switched as ProgressPhotoStorageFailure<String>).kind,
          ProgressPhotoFailureKind.ownershipMismatch,
        );
      },
    );
  });

  test('direct Supabase storage upload cannot bypass sanitization', () async {
    final gateway = _ObjectGateway()..userId = ownerId;
    final storage = SupabaseProgressPhotoStorageRepository(gateway);
    final rawBytes = _validJpeg(withPrivateMarker: true);
    final sanitizedBytes = sanitizeProgressPhotoMetadata(
      rawBytes,
      mimeType: 'image/jpeg',
    );
    final result = await storage.upload(
      _photo(fileSizeBytes: sanitizedBytes.length),
      rawBytes,
    );

    expect(result, isA<ProgressPhotoStorageSuccess<void>>());
    expect(gateway.uploadedBytes, isNotNull);
    expect(
      String.fromCharCodes(gateway.uploadedBytes!),
      isNot(contains('GPS_PRIVATE_MARKER')),
    );
    expect(gateway.uploadedBytes, sanitizedBytes);
  });

  group('case-insensitive owner checks and Error resilience', () {
    test(
      'metadata and storage repositories accept uppercase auth user ID for lowercase rows',
      () async {
        final gateway = _MetadataGateway()..userId = ownerId.toUpperCase();
        final metadata = SupabaseProgressPhotoRepository(gateway);
        final created = await metadata.create(_draft());
        expect(created, isA<ProgressPhotoSuccess<ProgressPhoto>>());
        final photo = (created as ProgressPhotoSuccess<ProgressPhoto>).value;
        expect(photo.ownerUserId, ownerId);

        final objectGateway = _ObjectGateway()..userId = ownerId.toUpperCase();
        final storage = SupabaseProgressPhotoStorageRepository(objectGateway);
        final signed = await storage.signedViewUrl(photo);
        expect(signed, isA<ProgressPhotoStorageSuccess<String>>());
      },
    );

    test(
      'ProgressPhotoUrlCache matches mixed-case owners and recovers when storage throws an Error',
      () async {
        final storage = _ThrowingUrlStorage();
        final cache = ProgressPhotoUrlCache(
          storage: storage,
          currentOwnerId: () => ownerId.toUpperCase(),
        );
        final photo = _photo();

        expect(await cache.urlFor(photo), isNull);

        storage.throwError = false;
        expect(
          await cache.urlFor(photo),
          'https://storage.example/recovered',
        );
      },
    );
  });
}

ProgressPhotoDraft _draft({
  DateTime? captureDate,
  String mimeType = 'image/jpeg',
  String? fileExtension = 'jpg',
  int fileSizeBytes = 3,
  int? imageWidth,
  int? imageHeight,
  String? note,
}) => ProgressPhotoDraft(
  captureDate: captureDate ?? DateTime(2026, 12, 1),
  mimeType: mimeType,
  fileExtension: fileExtension,
  fileSizeBytes: fileSizeBytes,
  imageWidth: imageWidth,
  imageHeight: imageHeight,
  note: note,
);

Uint8List _validJpeg({bool withPrivateMarker = false}) {
  final pixels = image_lib.Image(width: 2, height: 2);
  if (withPrivateMarker) {
    pixels.exif.imageIfd[0x010e] = 'GPS_PRIVATE_MARKER';
  }
  return Uint8List.fromList(image_lib.encodeJpg(pixels));
}

ProgressPhoto _photo({
  String owner = ownerId,
  String id = photoId,
  DateTime? captureDate,
  int fileSizeBytes = 3,
}) => ProgressPhoto(
  id: id,
  ownerUserId: owner,
  storageObjectPath: '$owner/$id.jpg',
  captureDate: captureDate ?? DateTime(2026, 12, 1),
  createdAt: DateTime.utc(2026, 12, 1),
  updatedAt: DateTime.utc(2026, 12, 1),
  mimeType: 'image/jpeg',
  fileSizeBytes: fileSizeBytes,
  imageWidth: null,
  imageHeight: null,
  note: null,
);

class _MetadataGateway implements ProgressPhotoMetadataGateway {
  String? userId;
  final rows = <ProgressPhotoDataRow>[];
  String? insertedOwner;
  String? selectedOwner;
  String? lastBeforeDate;
  String? lastBeforeId;
  Future<void> Function()? beforeInsert;
  Future<void> Function()? beforeSelect;
  bool returnForeignRows = false;

  @override
  String? get authenticatedUserId => userId;

  @override
  Future<ProgressPhotoDataRow> insert(
    String ownerId,
    ProgressPhotoDataRow row,
  ) async {
    insertedOwner = ownerId;
    await beforeInsert?.call();
    final now = DateTime.now().toUtc().toIso8601String();
    final saved = {...row, 'created_at': now, 'updated_at': now};
    rows.add(saved);
    return saved;
  }

  @override
  Future<ProgressPhotoDataRow?> select(String ownerId, String id) async {
    selectedOwner = ownerId;
    await beforeSelect?.call();
    for (final row in rows) {
      if (row['owner_user_id'] == ownerId && row['id'] == id) return row;
    }
    return null;
  }

  @override
  Future<List<ProgressPhotoDataRow>> selectPage(
    String ownerId, {
    String? from,
    String? through,
    String? beforeDate,
    String? beforeId,
    required int limit,
  }) async {
    selectedOwner = ownerId;
    lastBeforeDate = beforeDate;
    lastBeforeId = beforeId;
    final selected =
        rows.where((row) {
          if (!returnForeignRows && row['owner_user_id'] != ownerId) {
            return false;
          }
          final date = row['capture_date'] as String;
          final id = row['id'] as String;
          if (from != null && date.compareTo(from) < 0) return false;
          if (through != null && date.compareTo(through) > 0) return false;
          if (beforeDate != null &&
              (date.compareTo(beforeDate) > 0 ||
                  (date == beforeDate && id.compareTo(beforeId!) >= 0))) {
            return false;
          }
          return true;
        }).toList()..sort((left, right) {
          final byDate = (right['capture_date'] as String).compareTo(
            left['capture_date'] as String,
          );
          return byDate != 0
              ? byDate
              : (right['id'] as String).compareTo(left['id'] as String);
        });

    return selected.take(limit).toList();
  }

  @override
  Future<ProgressPhotoDataRow?> update(
    String ownerId,
    String id,
    ProgressPhotoDataRow values, {
    required DateTime expectedUpdatedAt,
  }) async {
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (row['owner_user_id'] == ownerId && row['id'] == id) {
        if (DateTime.parse(row['updated_at'] as String).toUtc() !=
            expectedUpdatedAt.toUtc()) {
          return null;
        }
        final next = {
          ...row,
          ...values,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        };
        rows[i] = next;
        return next;
      }
    }
    return null;
  }

  @override
  Future<bool> delete(
    String ownerId,
    String id, {
    required DateTime expectedUpdatedAt,
  }) async {
    final index = rows.indexWhere(
      (row) => row['owner_user_id'] == ownerId && row['id'] == id,
    );
    if (index < 0 ||
        DateTime.parse(rows[index]['updated_at'] as String).toUtc() !=
            expectedUpdatedAt.toUtc()) {
      return false;
    }
    rows.removeAt(index);
    return true;
  }
}

class _ObjectGateway implements ProgressPhotoObjectGateway {
  String? userId;
  int? signedSeconds;
  bool failSignedUrl = false;
  bool changeSessionDuringSign = false;
  Uint8List? uploadedBytes;

  @override
  String? get authenticatedUserId => userId;

  @override
  Future<String> createSignedUrl(
    String ownerId,
    String path,
    int expiresInSeconds,
  ) async {
    signedSeconds = expiresInSeconds;
    if (failSignedUrl) {
      throw const ProgressPhotoGatewayException(
        ProgressPhotoGatewayFailureKind.unavailable,
      );
    }
    if (changeSessionDuringSign) userId = otherOwnerId;
    return 'https://storage.example/signed';
  }

  @override
  Future<void> delete(String ownerId, String path) async {}

  @override
  Future<void> upload(
    String ownerId,
    String path,
    Uint8List bytes,
    String mimeType,
  ) async {
    uploadedBytes = Uint8List.fromList(bytes);
  }
}

class _MemoryRepository implements ProgressPhotoRepository {
  final photos = <ProgressPhoto>[];
  bool failNextDelete = false;
  int deleteCalls = 0;

  @override
  Future<ProgressPhotoResult<ProgressPhoto>> create(
    ProgressPhotoDraft draft,
  ) async {
    final photo = ProgressPhoto(
      id: photoId,
      ownerUserId: ownerId,
      storageObjectPath: '$ownerId/$photoId.jpg',
      captureDate: draft.captureDate,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      mimeType: draft.mimeType,
      fileSizeBytes: draft.fileSizeBytes,
      imageWidth: draft.imageWidth,
      imageHeight: draft.imageHeight,
      note: draft.note,
    );
    photos.add(photo);
    return ProgressPhotoSuccess(photo);
  }

  @override
  Future<ProgressPhotoResult<ProgressPhoto?>> get(String id) async =>
      ProgressPhotoSuccess(photos.where((photo) => photo.id == id).firstOrNull);

  @override
  Future<ProgressPhotoResult<ProgressPhotoPage>> page(
    ProgressPhotoFilter filter,
  ) async => ProgressPhotoSuccess(
    ProgressPhotoPage(
      photos: photos,
      hasMore: false,
      nextDate: null,
      nextId: null,
    ),
  );

  @override
  Future<ProgressPhotoResult<ProgressPhoto>> update(
    String id,
    ProgressPhotoUpdate update, {
    required DateTime expectedUpdatedAt,
  }) async => const ProgressPhotoFailure(ProgressPhotoFailureKind.unavailable);

  @override
  Future<ProgressPhotoResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) async {
    deleteCalls++;
    if (failNextDelete) {
      failNextDelete = false;
      return const ProgressPhotoFailure(ProgressPhotoFailureKind.unavailable);
    }
    photos.removeWhere((photo) => photo.id == id);
    return const ProgressPhotoSuccess(null);
  }
}

class _ObjectStorage implements ProgressPhotoStorageRepository {
  bool uploadFails = false;
  bool deleteFails = false;
  bool deleted = false;
  bool returnNotFoundWhenDeleted = false;
  int deleteCalls = 0;
  Uint8List? uploadedBytes;

  @override
  Future<ProgressPhotoStorageResult<void>> upload(
    ProgressPhoto photo,
    Uint8List bytes,
  ) async => uploadFails
      ? const ProgressPhotoStorageFailure(
          ProgressPhotoFailureKind.storageFailure,
        )
      : _captureUpload(bytes);

  ProgressPhotoStorageResult<void> _captureUpload(Uint8List bytes) {
    uploadedBytes = Uint8List.fromList(bytes);
    return const ProgressPhotoStorageSuccess(null);
  }

  @override
  Future<ProgressPhotoStorageResult<String>> signedViewUrl(
    ProgressPhoto photo, {
    Duration lifetime = const Duration(minutes: 10),
  }) async =>
      const ProgressPhotoStorageSuccess('https://storage.example/signed');

  @override
  Future<ProgressPhotoStorageResult<void>> delete(ProgressPhoto photo) async {
    deleteCalls++;
    if (deleted && returnNotFoundWhenDeleted) {
      return const ProgressPhotoStorageFailure(
        ProgressPhotoFailureKind.notFound,
      );
    }
    if (deleteFails) {
      return const ProgressPhotoStorageFailure(
        ProgressPhotoFailureKind.storageFailure,
      );
    }
    deleted = true;
    return const ProgressPhotoStorageSuccess(null);
  }
}

class _ThrowingUrlStorage implements ProgressPhotoStorageRepository {
  bool throwError = true;

  @override
  Future<ProgressPhotoStorageResult<String>> signedViewUrl(
    ProgressPhoto photo, {
    Duration lifetime = const Duration(minutes: 10),
  }) async {
    if (throwError) {
      throw StateError('storage channel failure');
    }
    return const ProgressPhotoStorageSuccess(
      'https://storage.example/recovered',
    );
  }

  @override
  Future<ProgressPhotoStorageResult<void>> upload(
    ProgressPhoto photo,
    Uint8List bytes,
  ) async => const ProgressPhotoStorageSuccess(null);

  @override
  Future<ProgressPhotoStorageResult<void>> delete(ProgressPhoto photo) async =>
      const ProgressPhotoStorageSuccess(null);
}
