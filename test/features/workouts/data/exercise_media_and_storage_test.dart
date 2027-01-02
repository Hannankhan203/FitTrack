import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/storage/owner_scoped_json_cache.dart';
import 'package:fittrack/features/workouts/data/custom_exercise_gateway.dart';
import 'package:fittrack/features/workouts/data/exercise_catalog.dart';
import 'package:fittrack/features/workouts/data/exercise_media_catalog.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/data/local_custom_exercise_cache.dart';
import 'package:fittrack/features/workouts/data/local_custom_exercise_media_store.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/exercise_repository.dart';

void main() {
  const ownerA = '123e4567-e89b-42d3-a456-426614174000';
  const ownerB = '123e4567-e89b-42d3-a456-426614174999';
  const exerciseId1 = '223e4567-e89b-42d3-a456-426614174011';
  const exerciseId2 = '223e4567-e89b-42d3-a456-426614174012';

  final validMp4Header = Uint8List.fromList([
    0x00, 0x00, 0x00, 0x18, // box size
    0x66, 0x74, 0x79, 0x70, // 'ftyp'
    0x69, 0x73, 0x6F, 0x6D, // 'isom'
    0x00, 0x00, 0x02, 0x00,
  ]);
  final validWebmHeader = Uint8List.fromList([
    0x1A, 0x45, 0xDF, 0xA3, // EBML header
    0x9F, 0x42, 0x86, 0x81,
  ]);

  group('ExerciseMediaCatalog built-in coverage & licensing', () {
    test(
      'provides verified offline illustrations for all 56 built-in exercises',
      () {
        expect(ExerciseCatalog.builtInExercises, hasLength(56));
        expect(ExerciseMediaCatalog.illustrationsById, hasLength(56));

        for (final exercise in ExerciseCatalog.builtInExercises) {
          final asset = ExerciseMediaCatalog.illustrationForExerciseId(
            exercise.id,
          );
          expect(
            asset,
            isNotNull,
            reason: 'Missing illustration for ${exercise.id}',
          );
          expect(asset!.exerciseId, exercise.id);
          expect(asset.isOfflineBundled, isTrue);
          expect(asset.startCaption.trim(), isNotEmpty);
          expect(asset.endCaption.trim(), isNotEmpty);
          expect(asset.license.isFirstParty, isTrue);
          expect(asset.license.licenseName, contains('First-party'));
        }

        expect(
          ExerciseMediaCatalog.illustrationForExerciseId(exerciseId1),
          isNull,
        );
        expect(
          ExerciseMediaCatalog.illustrationForExerciseId('unknown_id'),
          isNull,
        );
      },
    );

    test('verified online demonstration videos carry traceable CC BY 3.0 licensing', () {
      final videos = ExerciseMediaCatalog.demonstrationVideosById;
      expect(
        videos.keys,
        unorderedEquals([
          'barbell_bench_press',
          'incline_bench_press',
          'barbell_back_squat',
          'barbell_deadlift',
        ]),
      );

      for (final entry in videos.entries) {
        final video = entry.value;
        expect(video.exerciseId, entry.key);
        expect(video.isOnlineOnly, isTrue);
        expect(video.resolvedUri, isNotNull);
        expect(video.resolvedUri!.scheme, 'https');
        expect(video.license.isFirstParty, isFalse);
        expect(video.license.requiresAttribution, isTrue);
        expect(video.license.licenseName, 'CC BY 3.0');
        expect(video.license.sourceName, 'Wikimedia Commons');
        expect(video.license.attributionText, contains('FitnessScape'));
        expect(
          video.license.sourceUrl,
          startsWith('https://commons.wikimedia.org/'),
        );
        expect(
          video.license.licenseUrl,
          startsWith('https://creativecommons.org/'),
        );
      }

      // Unmatched built-in exercises intentionally return null instead of guessing.
      expect(
        ExerciseMediaCatalog.demonstrationVideoForExerciseId('push_up'),
        isNull,
      );
      expect(
        ExerciseMediaCatalog.demonstrationVideoForExerciseId(
          'assisted_pull_up',
        ),
        isNull,
      );
      expect(
        ExerciseMediaCatalog.demonstrationVideoForExerciseId(
          'seated_dumbbell_shoulder_press',
        ),
        isNull,
      );
      expect(
        ExerciseMediaCatalog.demonstrationVideoForExerciseId(exerciseId1),
        isNull,
      );
    });
  });

  group('CustomExerciseVideoAttachment validation & domain invariants', () {
    test('accepts valid MP4, MOV, M4V, and WebM video files', () {
      final mp4 = CustomExerciseVideoAttachment.validateCandidate(
        fileName: 'bench_form.mp4',
        fileSizeBytes: 2048,
        headerBytes: validMp4Header,
      );
      expect(mp4, isA<CustomVideoValid>());
      expect((mp4 as CustomVideoValid).extension, 'mp4');
      expect(mp4.mimeType, 'video/mp4');

      final mov = CustomExerciseVideoAttachment.validateCandidate(
        fileName: 'squat.MOV',
        fileSizeBytes: 4096,
        headerBytes: validMp4Header,
      );
      expect(mov, isA<CustomVideoValid>());
      expect((mov as CustomVideoValid).extension, 'mov');
      expect(mov.mimeType, 'video/quicktime');

      final m4v = CustomExerciseVideoAttachment.validateCandidate(
        fileName: 'press.m4v',
        fileSizeBytes: 4096,
        headerBytes: validMp4Header,
      );
      expect(m4v, isA<CustomVideoValid>());
      expect((m4v as CustomVideoValid).extension, 'mp4');
      expect(m4v.mimeType, 'video/mp4');

      final webm = CustomExerciseVideoAttachment.validateCandidate(
        fileName: 'deadlift.webm',
        fileSizeBytes: 8192,
        headerBytes: validWebmHeader,
      );
      expect(webm, isA<CustomVideoValid>());
      expect((webm as CustomVideoValid).extension, 'webm');
      expect(webm.mimeType, 'video/webm');
    });

    test(
      'rejects empty, oversized, unsupported, and corrupted video files',
      () {
        final empty = CustomExerciseVideoAttachment.validateCandidate(
          fileName: 'empty.mp4',
          fileSizeBytes: 0,
          headerBytes: Uint8List(0),
        );
        expect(
          empty,
          isA<CustomVideoInvalid>().having(
            (e) => e.code,
            'code',
            CustomVideoValidationErrorCode.emptyFile,
          ),
        );

        final tooLarge = CustomExerciseVideoAttachment.validateCandidate(
          fileName: 'huge.mp4',
          fileSizeBytes: CustomExerciseVideoAttachment.maxFileSizeBytes + 1,
          headerBytes: validMp4Header,
        );
        expect(
          tooLarge,
          isA<CustomVideoInvalid>().having(
            (e) => e.code,
            'code',
            CustomVideoValidationErrorCode.fileTooLarge,
          ),
        );

        final unsupported = CustomExerciseVideoAttachment.validateCandidate(
          fileName: 'clip.avi',
          fileSizeBytes: 1024,
          headerBytes: validMp4Header,
        );
        expect(
          unsupported,
          isA<CustomVideoInvalid>().having(
            (e) => e.code,
            'code',
            CustomVideoValidationErrorCode.unsupportedFormat,
          ),
        );

        final corrupted = CustomExerciseVideoAttachment.validateCandidate(
          fileName: 'fake.mp4',
          fileSizeBytes: 1024,
          headerBytes: Uint8List.fromList('not a real video file'.codeUnits),
        );
        expect(
          corrupted,
          isA<CustomVideoInvalid>().having(
            (e) => e.code,
            'code',
            CustomVideoValidationErrorCode.corruptedHeader,
          ),
        );
      },
    );

    test(
      'rejects path traversal, cross-owner paths, and built-in attachments',
      () {
        const mediaId = '323e4567-e89b-42d3-a456-426614174001';
        expect(
          () => CustomExerciseVideoAttachment(
            mediaId: mediaId,
            relativePath: '../escape/$ownerA/$mediaId.mp4',
            fileName: 'clip.mp4',
            mimeType: 'video/mp4',
            fileSizeBytes: 1024,
            createdAt: DateTime.utc(2026, 6, 1),
          ),
          throwsFormatException,
        );

        final attachmentForA = CustomExerciseVideoAttachment(
          mediaId: mediaId,
          relativePath: CustomExerciseVideoAttachment.buildRelativePath(
            canonicalOwnerId: ownerA,
            mediaId: mediaId,
            extension: 'mp4',
          ),
          fileName: 'clip.mp4',
          mimeType: 'video/mp4',
          fileSizeBytes: 2048,
          createdAt: DateTime.utc(2026, 6, 1),
        );

        // Export JSON must omit local paths and explicitly note no video binary is included.
        final exported = attachmentForA.toExportJson(exerciseId: exerciseId1);
        expect(exported.containsKey('relative_path'), isFalse);
        expect(exported['exercise_id'], exerciseId1);
        expect(exported['media_id'], mediaId);
        expect(
          exported['storage_scope'],
          CustomExerciseVideoAttachment.deviceLocalScope,
        );
        expect(exported['video_binary_included'], isFalse);
        expect(exported['export_note'], isA<String>());

        // Built-in exercises cannot hold a device-local custom attachment.
        expect(
          () => Exercise(
            id: 'custom_built_in',
            name: 'Built-in Test',
            categoryId: 'chest',
            description: 'Desc',
            instructions: const [
              'Set up on the bench with feet planted.',
              'Press smoothly upward to lockout.',
            ],
            primaryMuscles: const ['Chest'],
            difficulty: ExerciseDifficulty.beginner,
            type: ExerciseType.strength,
            source: ExerciseSource.builtIn,
            localVideoAttachment: attachmentForA,
          ),
          throwsA(
            isA<ExerciseValidationException>()
                .having((e) => e.field, 'field', 'local_video_attachment')
                .having((e) => e.message, 'message', contains('Built-in')),
          ),
        );

        // Cross-owner attachment on another user's custom exercise is rejected.
        expect(
          () => Exercise(
            id: exerciseId1,
            name: 'Cross-owner Test',
            categoryId: 'chest',
            description: 'Desc',
            instructions: const [
              'Set up on the bench with feet planted.',
              'Press smoothly upward to lockout.',
            ],
            primaryMuscles: const ['Chest'],
            difficulty: ExerciseDifficulty.beginner,
            type: ExerciseType.strength,
            source: ExerciseSource.custom,
            ownerUserId: ownerB,
            localVideoAttachment: attachmentForA,
          ),
          throwsA(
            isA<ExerciseValidationException>()
                .having((e) => e.field, 'field', 'local_video_attachment')
                .having((e) => e.message, 'message', contains('owner')),
          ),
        );

        // Valid custom exercise round-trips JSON cleanly; omitting attachment stays backward compatible.
        final customWithVideo = Exercise(
          id: exerciseId1,
          name: 'My Cable Fly',
          categoryId: 'chest',
          description: 'Controlled fly.',
          instructions: const ['Set up.', 'Squeeze.'],
          primaryMuscles: const ['Chest'],
          difficulty: ExerciseDifficulty.intermediate,
          type: ExerciseType.strength,
          source: ExerciseSource.custom,
          ownerUserId: ownerA,
          localVideoAttachment: attachmentForA,
        );
        final roundTripped = Exercise.fromJson(customWithVideo.toJson());
        expect(roundTripped.id, customWithVideo.id);
        expect(roundTripped.name, customWithVideo.name);
        expect(roundTripped.categoryId, customWithVideo.categoryId);
        expect(roundTripped.description, customWithVideo.description);
        expect(roundTripped.instructions, customWithVideo.instructions);
        expect(roundTripped.primaryMuscles, customWithVideo.primaryMuscles);
        expect(roundTripped.secondaryMuscles, customWithVideo.secondaryMuscles);
        expect(
          roundTripped.primaryMuscleGroups,
          customWithVideo.primaryMuscleGroups,
        );
        expect(
          roundTripped.secondaryMuscleGroups,
          customWithVideo.secondaryMuscleGroups,
        );
        expect(roundTripped.equipment, customWithVideo.equipment);
        expect(roundTripped.difficulty, customWithVideo.difficulty);
        expect(roundTripped.type, customWithVideo.type);
        expect(roundTripped.source, customWithVideo.source);
        expect(roundTripped.ownerUserId, customWithVideo.ownerUserId);
        expect(roundTripped.localVideoAttachment, attachmentForA);
        expect(roundTripped.toJson(), customWithVideo.toJson());

        final customWithoutVideo = _copyExerciseWithAttachment(
          customWithVideo,
          localVideoAttachment: null,
        );
        expect(customWithoutVideo.localVideoAttachment, isNull);
        expect(
          customWithoutVideo.toJson().containsKey('local_video_attachment'),
          isFalse,
        );
      },
    );
  });

  group('LocalCustomExerciseMediaStore persistence, cleanup & isolation', () {
    late _MemoryKeyValueStore kv;
    late _FakeMediaFileSystem fs;
    late int uuidCounter;
    String nextUuid() {
      uuidCounter++;
      final suffix = uuidCounter.toString().padLeft(12, '0');
      return '423e4567-e89b-42d3-a456-$suffix';
    }

    setUp(() {
      kv = _MemoryKeyValueStore();
      fs = _FakeMediaFileSystem();
      uuidCounter = 0;
    });

    LocalCustomExerciseMediaStore createStore() =>
        LocalCustomExerciseMediaStore(
          keyValueStore: kv,
          fileSystem: fs,
          nowUtc: () => DateTime.utc(2026, 6, 15, 12, 0),
          uuidGenerator: nextUuid,
        );

    test(
      'copies out of OS temp path and survives simulated app restart',
      () async {
        fs.sourceFiles['/tmp/os_picker_temp_123.mp4'] = validMp4Header;
        final storeBeforeRestart = createStore();

        final imported = await storeBeforeRestart.importPickedVideo(
          ownerUserId: ownerA,
          fileName: 'incline_press.mp4',
          fileSizeBytes: validMp4Header.length,
          headerBytes: validMp4Header,
          sourceFilePath: '/tmp/os_picker_temp_123.mp4',
        );
        expect(imported, isA<CustomExerciseVideoImportSuccess>());
        final attachment =
            (imported as CustomExerciseVideoImportSuccess).attachment;
        expect(
          attachment.relativePath,
          startsWith('custom_exercise_videos/$ownerA/'),
        );
        expect(attachment.relativePath, isNot(contains('/tmp/')));

        final bound = await storeBeforeRestart.setExerciseAttachment(
          ownerUserId: ownerA,
          exerciseId: exerciseId1,
          attachment: attachment,
        );
        expect(bound, isTrue);

        // Simulate OS wiping temp picker file + full app restart with new store instance.
        fs.sourceFiles.clear();
        final storeAfterRestart = createStore();
        final loaded = await storeAfterRestart.readAttachmentForExercise(
          ownerUserId: ownerA,
          exerciseId: exerciseId1,
        );
        expect(loaded, attachment);

        final resolved = await storeAfterRestart.resolvePlayableAttachment(
          activeUserId: ownerA,
          exerciseOwnerUserId: ownerA,
          attachment: loaded!,
        );
        expect(resolved, isA<CustomExerciseMediaReady>());
        expect(
          (resolved as CustomExerciseMediaReady).absolutePath,
          '/app_support/${attachment.relativePath}',
        );
      },
    );

    test('replace deletes old unreferenced file, reference counting preserves shared file', () async {
      fs.sourceFiles['/tmp/v1.mp4'] = validMp4Header;
      fs.sourceFiles['/tmp/v2.webm'] = validWebmHeader;
      final store = createStore();

      final v1 = ((await store.importPickedVideo(
        ownerUserId: ownerA,
        fileName: 'v1.mp4',
        fileSizeBytes: validMp4Header.length,
        headerBytes: validMp4Header,
        sourceFilePath: '/tmp/v1.mp4',
      )) as CustomExerciseVideoImportSuccess).attachment;

      final v2 = ((await store.importPickedVideo(
        ownerUserId: ownerA,
        fileName: 'v2.webm',
        fileSizeBytes: validWebmHeader.length,
        headerBytes: validWebmHeader,
        sourceFilePath: '/tmp/v2.webm',
      )) as CustomExerciseVideoImportSuccess).attachment;

      // Bind v1 to two exercises of ownerA to verify reference counting.
      await store.setExerciseAttachment(
        ownerUserId: ownerA,
        exerciseId: exerciseId1,
        attachment: v1,
      );
      await store.setExerciseAttachment(
        ownerUserId: ownerA,
        exerciseId: exerciseId2,
        attachment: v1,
      );

      // Replace exerciseId1 with v2 -> v1 MUST still exist because exerciseId2 references it.
      await store.setExerciseAttachment(
        ownerUserId: ownerA,
        exerciseId: exerciseId1,
        attachment: v2,
      );
      expect(await fs.fileExistsAndNonEmpty(v1.relativePath), isTrue);
      expect(await fs.fileExistsAndNonEmpty(v2.relativePath), isTrue);

      // Removing exerciseId2's binding now drops the last reference to v1 -> v1 deleted.
      await store.removeExerciseAttachment(
        ownerUserId: ownerA,
        exerciseId: exerciseId2,
      );
      expect(await fs.fileExistsAndNonEmpty(v1.relativePath), isFalse);
      expect(await fs.fileExistsAndNonEmpty(v2.relativePath), isTrue);
    });

    test('discardUnboundAttachment removes cancelled staged file but keeps bound files', () async {
      fs.sourceFiles['/tmp/staged.mp4'] = validMp4Header;
      final store = createStore();

      final staged = ((await store.importPickedVideo(
        ownerUserId: ownerA,
        fileName: 'staged.mp4',
        fileSizeBytes: validMp4Header.length,
        headerBytes: validMp4Header,
        sourceFilePath: '/tmp/staged.mp4',
      )) as CustomExerciseVideoImportSuccess).attachment;

      expect(await fs.fileExistsAndNonEmpty(staged.relativePath), isTrue);
      await store.discardUnboundAttachment(
        ownerUserId: ownerA,
        attachment: staged,
      );
      expect(await fs.fileExistsAndNonEmpty(staged.relativePath), isFalse);
    });

    test('handles missing file, unsupported platform, account switching & purge isolation', () async {
      fs.sourceFiles['/tmp/a.mp4'] = validMp4Header;
      fs.sourceFiles['/tmp/b.mp4'] = validMp4Header;
      final store = createStore();

      final attA = ((await store.importPickedVideo(
        ownerUserId: ownerA,
        fileName: 'a.mp4',
        fileSizeBytes: validMp4Header.length,
        headerBytes: validMp4Header,
        sourceFilePath: '/tmp/a.mp4',
      )) as CustomExerciseVideoImportSuccess).attachment;
      await store.setExerciseAttachment(
        ownerUserId: ownerA,
        exerciseId: exerciseId1,
        attachment: attA,
      );

      final attB = ((await store.importPickedVideo(
        ownerUserId: ownerB,
        fileName: 'b.mp4',
        fileSizeBytes: validMp4Header.length,
        headerBytes: validMp4Header,
        sourceFilePath: '/tmp/b.mp4',
      )) as CustomExerciseVideoImportSuccess).attachment;
      await store.setExerciseAttachment(
        ownerUserId: ownerB,
        exerciseId: exerciseId2,
        attachment: attB,
      );

      // Signed-out or switched account cannot access ownerA's attachment.
      expect(
        await store.resolvePlayableAttachment(
          activeUserId: null,
          exerciseOwnerUserId: ownerA,
          attachment: attA,
        ),
        isA<CustomExerciseMediaAccessDenied>(),
      );
      expect(
        await store.resolvePlayableAttachment(
          activeUserId: ownerB,
          exerciseOwnerUserId: ownerA,
          attachment: attA,
        ),
        isA<CustomExerciseMediaAccessDenied>(),
      );
      expect(
        await store.readAttachmentForExercise(
          ownerUserId: ownerB,
          exerciseId: exerciseId1,
        ),
        isNull,
      );

      // Missing/deleted local file resolves cleanly to CustomExerciseMediaMissing.
      await fs.deleteRelativeFile(attA.relativePath);
      expect(
        await store.resolvePlayableAttachment(
          activeUserId: ownerA,
          exerciseOwnerUserId: ownerA,
          attachment: attA,
        ),
        isA<CustomExerciseMediaMissing>(),
      );

      // Unsupported platform fails gracefully.
      fs.supported = false;
      expect(
        await store.resolvePlayableAttachment(
          activeUserId: ownerB,
          exerciseOwnerUserId: ownerB,
          attachment: attB,
        ),
        isA<CustomExerciseMediaUnsupportedPlatform>(),
      );
      fs.supported = true;

      // Account deletion purge removes ownerA only and leaves ownerB untouched.
      await store.purgeOwnerData(ownerA);
      expect(await store.readOwnerAttachments(ownerA), isEmpty);
      expect(fs.deletedOwnerDirs, contains(ownerA));
      expect(
        await store.readAttachmentForExercise(
          ownerUserId: ownerB,
          exerciseId: exerciseId2,
        ),
        attB,
      );
      expect(await fs.fileExistsAndNonEmpty(attB.relativePath), isTrue);
    });
  });

  group('LocalExerciseRepository custom video persistence & offline cache', () {
    test('create -> reload -> offline cache -> replace -> remove -> delete without remote path leak', () async {
      final kv = _MemoryKeyValueStore();
      final fs = _FakeMediaFileSystem()
        ..sourceFiles['/tmp/form_a.mp4'] = validMp4Header
        ..sourceFiles['/tmp/form_b.webm'] = validWebmHeader;
      final cache = LocalCustomExerciseCache(store: kv);
      var counter = 0;
      final mediaStore = LocalCustomExerciseMediaStore(
        keyValueStore: kv,
        fileSystem: fs,
        uuidGenerator: () {
          counter++;
          return '523e4567-e89b-42d3-a456-${counter.toString().padLeft(12, '0')}';
        },
      );
      final gateway = _InMemoryCustomExerciseGateway(ownerA);
      final repository = LocalExerciseRepository(
        customGateway: gateway,
        customCache: cache,
        customMediaStore: mediaStore,
      );

      final video1 = ((await mediaStore.importPickedVideo(
        ownerUserId: ownerA,
        fileName: 'form_a.mp4',
        fileSizeBytes: validMp4Header.length,
        headerBytes: validMp4Header,
        sourceFilePath: '/tmp/form_a.mp4',
      )) as CustomExerciseVideoImportSuccess).attachment;

      final createResult = await repository.createCustomExercise(
        ExerciseDraft(
          name: 'Single-Arm Cable Press',
          categoryId: 'chest',
          description: 'Unilateral chest press with strict ribcage control.',
          instructions: const [
            'Set handle at chest height.',
            'Press smoothly forward.',
          ],
          primaryMuscles: const ['Chest'],
          secondaryMuscles: const ['Triceps'],
          equipment: const [Equipment.cableMachine],
          difficulty: ExerciseDifficulty.intermediate,
          type: ExerciseType.strength,
          localVideoAttachment: video1,
        ),
      );
      expect(createResult, isA<ExerciseRepositorySuccess<Exercise>>());
      final created =
          (createResult as ExerciseRepositorySuccess<Exercise>).value;
      expect(created.localVideoAttachment, video1);

      // Remote Supabase row MUST NOT contain device-local attachment fields or paths.
      final storedRemoteRow = gateway.rowsById[created.id]!;
      expect(storedRemoteRow.containsKey('local_video_attachment'), isFalse);
      expect(
        storedRemoteRow.toString(),
        isNot(contains('custom_exercise_videos')),
      );

      // Online reload hydrates local attachment.
      final loadedOnline = await repository.getExerciseById(created.id);
      expect(
        (loadedOnline as ExerciseRepositorySuccess<Exercise?>)
            .value
            ?.localVideoAttachment,
        video1,
      );

      // Offline fallback hydrates local attachment from owner-scoped cache + media store.
      gateway.failWithUnavailable = true;
      final loadedOffline = await repository.getCustomExercises();
      expect(loadedOffline, isA<ExerciseRepositorySuccess<List<Exercise>>>());
      final offlineList =
          (loadedOffline as ExerciseRepositorySuccess<List<Exercise>>).value;
      expect(offlineList.single.localVideoAttachment, video1);
      gateway.failWithUnavailable = false;

      // Replace video during edit -> deletes video1 file, keeps video2.
      final video2 = ((await mediaStore.importPickedVideo(
        ownerUserId: ownerA,
        fileName: 'form_b.webm',
        fileSizeBytes: validWebmHeader.length,
        headerBytes: validWebmHeader,
        sourceFilePath: '/tmp/form_b.webm',
      )) as CustomExerciseVideoImportSuccess).attachment;
      final updatedResult = await repository.updateCustomExercise(
        _copyExerciseWithAttachment(created, localVideoAttachment: video2),
      );
      expect(updatedResult, isA<ExerciseRepositorySuccess<Exercise>>());
      expect(
        (updatedResult as ExerciseRepositorySuccess<Exercise>)
            .value
            .localVideoAttachment,
        video2,
      );
      expect(await fs.fileExistsAndNonEmpty(video1.relativePath), isFalse);
      expect(await fs.fileExistsAndNonEmpty(video2.relativePath), isTrue);

      // Delete custom exercise -> removes local video binding & underlying file.
      final deleted = await repository.deleteCustomExercise(created.id);
      expect(deleted, isA<ExerciseRepositorySuccess<void>>());
      expect(
        await mediaStore.readAttachmentForExercise(
          ownerUserId: ownerA,
          exerciseId: created.id,
        ),
        isNull,
      );
      expect(await fs.fileExistsAndNonEmpty(video2.relativePath), isFalse);
    });
  });
}

Exercise _copyExerciseWithAttachment(
  Exercise base, {
  required CustomExerciseVideoAttachment? localVideoAttachment,
}) => Exercise(
  id: base.id,
  name: base.name,
  categoryId: base.categoryId,
  description: base.description,
  instructions: base.instructions,
  primaryMuscles: base.primaryMuscles,
  secondaryMuscles: base.secondaryMuscles,
  primaryMuscleGroups: base.primaryMuscleGroups,
  secondaryMuscleGroups: base.secondaryMuscleGroups,
  equipment: base.equipment,
  difficulty: base.difficulty,
  type: base.type,
  source: base.source,
  ownerUserId: base.ownerUserId,
  defaultLoadType: base.defaultLoadType,
  defaultLoadBasis: base.defaultLoadBasis,
  defaultRestSeconds: base.defaultRestSeconds,
  safetyTips: base.safetyTips,
  commonMistakes: base.commonMistakes,
  localVideoAttachment: localVideoAttachment,
  createdAt: base.createdAt,
  updatedAt: base.updatedAt,
);

class _MemoryKeyValueStore implements LocalJsonKeyValueStore {
  final Map<String, String> values = {};

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<bool> writeString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _FakeMediaFileSystem implements LocalExerciseMediaFileSystem {
  bool supported = true;
  final Map<String, Uint8List> sourceFiles = {};
  final Map<String, Uint8List> storedFiles = {};
  final List<String> deletedOwnerDirs = [];

  @override
  bool get isSupported => supported;

  @override
  Future<String> resolveAbsolutePath(String relativePath) async =>
      '/app_support/$relativePath';

  @override
  Future<void> copyFileToRelativePath({
    required String sourcePath,
    required String relativePath,
  }) async {
    final bytes = sourceFiles[sourcePath];
    if (bytes == null) {
      throw StateError('Missing source file: $sourcePath');
    }
    storedFiles[relativePath] = Uint8List.fromList(bytes);
  }

  @override
  Future<void> writeBytesToRelativePath({
    required Uint8List bytes,
    required String relativePath,
  }) async {
    storedFiles[relativePath] = Uint8List.fromList(bytes);
  }

  @override
  Future<bool> fileExistsAndNonEmpty(String relativePath) async {
    final bytes = storedFiles[relativePath];
    return bytes != null && bytes.isNotEmpty;
  }

  @override
  Future<void> deleteRelativeFile(String relativePath) async {
    storedFiles.remove(relativePath);
  }

  @override
  Future<void> deleteOwnerDirectory(String canonicalOwnerId) async {
    deletedOwnerDirs.add(canonicalOwnerId);
    storedFiles.removeWhere(
      (path, _) => path.startsWith('custom_exercise_videos/$canonicalOwnerId/'),
    );
  }
}

class _InMemoryCustomExerciseGateway implements CustomExerciseGateway {
  _InMemoryCustomExerciseGateway(this.authenticatedUserId);

  @override
  String? authenticatedUserId;

  bool failWithUnavailable = false;
  final Map<String, ExerciseDataRow> rowsById = {};

  void _checkAvailable() {
    if (failWithUnavailable) {
      throw const CustomExerciseGatewayException(
        ExerciseRepositoryFailureKind.unavailable,
      );
    }
  }

  @override
  Future<List<ExerciseDataRow>> selectOwned(String userId) async {
    _checkAvailable();
    return rowsById.values
        .where((row) => row['user_id'] == userId)
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  @override
  Future<ExerciseDataRow> insertOwned(
    String userId,
    ExerciseDataRow row,
  ) async {
    _checkAvailable();
    final stored = Map<String, dynamic>.from(row)..['user_id'] = userId;
    rowsById[stored['id'] as String] = stored;
    return Map<String, dynamic>.from(stored);
  }

  @override
  Future<ExerciseDataRow?> updateOwned(
    String userId,
    String exerciseId,
    ExerciseDataRow row,
  ) async {
    _checkAvailable();
    final existing = rowsById[exerciseId];
    if (existing == null || existing['user_id'] != userId) return null;
    final updated = Map<String, dynamic>.from(existing)..addAll(row);
    rowsById[exerciseId] = updated;
    return Map<String, dynamic>.from(updated);
  }

  @override
  Future<bool> deleteOwned(String userId, String exerciseId) async {
    _checkAvailable();
    final existing = rowsById[exerciseId];
    if (existing == null || existing['user_id'] != userId) return false;
    rowsById.remove(exerciseId);
    return true;
  }
}
