import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/storage/owner_scoped_json_cache.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/workouts/data/exercise_media_catalog.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/data/local_custom_exercise_media_store.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/exercise_category.dart';
import 'package:fittrack/features/workouts/domain/exercise_repository.dart';
import 'package:fittrack/features/workouts/presentation/custom_exercise_video_picker.dart';
import 'package:fittrack/features/workouts/presentation/exercise_details_page.dart';
import 'package:fittrack/features/workouts/presentation/exercise_form_page.dart';
import 'package:fittrack/features/workouts/presentation/exercise_illustration_view.dart';
import 'package:fittrack/features/workouts/presentation/exercise_media_scope.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:fittrack/features/workouts/presentation/exercise_video_player.dart';

void main() {
  const ownerA = '123e4567-e89b-42d3-a456-426614174000';
  const ownerB = '123e4567-e89b-42d3-a456-426614174999';
  const customExerciseId = '223e4567-e89b-42d3-a456-426614174051';
  const mediaId1 = '323e4567-e89b-42d3-a456-426614174001';

  final validMp4Header = Uint8List.fromList([
    0x00,
    0x00,
    0x00,
    0x18,
    0x66,
    0x74,
    0x79,
    0x70,
    0x69,
    0x73,
    0x6F,
    0x6D,
    0x00,
    0x00,
    0x02,
    0x00,
  ]);

  group('ExerciseIllustrationView & fallback', () {
    testWidgets(
      'renders offline start-to-end diagram and adapts on 320px / 2.0x text',
      (tester) async {
        final asset = ExerciseMediaCatalog.illustrationForExerciseId(
          'barbell_bench_press',
        )!;

        // Wide viewport -> two columns.
        tester.view.physicalSize = const Size(600, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: ExerciseIllustrationView(asset: asset),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.byKey(const Key('exercise_illustration_offline_badge')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('exercise_illustration_two_column')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('exercise_illustration_start_panel')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('exercise_illustration_end_panel')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('exercise_illustration_attribution')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // Narrow 320px + 2.0x text scale -> stacked layout, zero overflow.
        tester.view.physicalSize = const Size(320, 568);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark,
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: ExerciseIllustrationView(asset: asset),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.byKey(const Key('exercise_illustration_stacked')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('exercise_illustration_offline_badge')),
          findsOneWidget,
        );
        expect(find.text('Offline movement diagram'), findsOneWidget);
        expect(find.text('Start -> Finish'), findsOneWidget);
        expect(
          find.byKey(const Key('exercise_illustration_start_panel')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('exercise_illustration_end_panel')),
          findsOneWidget,
        );
        expect(find.text(asset.startCaption), findsOneWidget);
        expect(find.text(asset.endCaption), findsOneWidget);
        expect(
          find.byKey(const Key('exercise_illustration_attribution')),
          findsOneWidget,
        );
        expect(
          tester
              .getRect(
                find.byKey(const Key('exercise_illustration_offline_badge')),
              )
              .right,
          lessThanOrEqualTo(320.01),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'wraps offline diagram badge inside card-constrained 320px viewport at 2.0x text scale in light and dark themes',
      (tester) async {
        final asset = ExerciseMediaCatalog.illustrationForExerciseId(
          'barbell_curl',
        )!;
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2.0)),
                child: child!,
              ),
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: ExerciseIllustrationView(asset: asset),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          expect(
            find.byKey(const Key('exercise_illustration_stacked')),
            findsOneWidget,
          );
          expect(find.text('Offline movement diagram'), findsOneWidget);
          expect(find.text(asset.startCaption), findsOneWidget);
          expect(find.text(asset.endCaption), findsOneWidget);
          final badgeRect = tester.getRect(
            find.byKey(const Key('exercise_illustration_offline_badge')),
          );
          expect(badgeRect.left, greaterThanOrEqualTo(0));
          expect(badgeRect.right, lessThanOrEqualTo(320.01));
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets('renders neutral fallback when illustration is absent', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: ExerciseIllustrationFallback(
              exerciseName: 'My Custom Press',
              isCustomExercise: true,
            ),
          ),
        ),
      );
      expect(
        find.byKey(const Key('exercise_illustration_fallback')),
        findsOneWidget,
      );
      expect(find.text('No built-in diagram'), findsOneWidget);
    });
  });

  group(
    'ExerciseVideoPlayerCard lazy loading, playback controls & disposal',
    () {
      testWidgets(
        'lazy-loads on demand, supports play/pause/resume/replay/mute, and disposes cleanly',
        (tester) async {
          final video = ExerciseMediaCatalog.demonstrationVideoForExerciseId(
            'barbell_bench_press',
          )!;
          final backend = _FakeVideoPlayerBackend();
          final initCompleter = Completer<void>();
          backend.nextInitCompleter = initCompleter;

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.dark,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ExerciseVideoPlayerCard(
                    keyPrefix: 'test_video',
                    source: OnlineDemonstrationVideoSource(video),
                    backend: backend,
                  ),
                ),
              ),
            ),
          );

          // Lazy loading: idle state, zero controllers created yet.
          expect(
            find.byKey(const Key('test_video_idle_placeholder')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('test_video_online_badge')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('test_video_license_badge')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('test_video_attribution')),
            findsOneWidget,
          );
          expect(backend.createdHandles, isEmpty);

          // Tap Load & play -> enters loading state.
          await tester.tap(find.byKey(const Key('test_video_load_button')));
          await tester.pump();
          expect(find.byKey(const Key('test_video_loading')), findsOneWidget);
          expect(backend.createdHandles, hasLength(1));

          // Complete initialization -> ready & playing.
          initCompleter.complete();
          await tester.pumpAndSettle();
          final handle = backend.createdHandles.single;
          expect(find.byKey(const Key('test_video_surface')), findsOneWidget);
          expect(handle.playCalls, 1);
          expect(find.text('Pause'), findsOneWidget);

          // Pause -> Resume.
          await tester.tap(
            find.byKey(const Key('test_video_play_pause_button')),
          );
          await tester.pump();
          expect(handle.pauseCalls, 1);
          handle.setPosition(const Duration(seconds: 4));
          await tester.pump();
          expect(find.text('Resume'), findsOneWidget);

          await tester.tap(
            find.byKey(const Key('test_video_play_pause_button')),
          );
          await tester.pump();
          expect(handle.playCalls, 2);

          // Complete playback -> Replay via Replay button.
          handle.markCompleted();
          await tester.pump();
          await tester.tap(find.byKey(const Key('test_video_replay_button')));
          await tester.pump();
          expect(handle.lastSeekPosition, Duration.zero);
          expect(handle.playCalls, 3);

          // Mute / unmute.
          await tester.tap(find.byKey(const Key('test_video_mute_button')));
          await tester.pump();
          expect(handle.lastVolume, 0.0);
          await tester.tap(find.byKey(const Key('test_video_mute_button')));
          await tester.pump();
          expect(handle.lastVolume, 1.0);

          // Unmount disposes controller cleanly.
          await tester.pumpWidget(
            const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
          );
          await tester.pump();
          expect(handle.disposed, isTrue);
          expect(backend.activeUndisposedCount, 0);
        },
      );

      testWidgets(
        'handles offline state, error + retry, and single-controller disposal on source switch',
        (tester) async {
          final benchVideo =
              ExerciseMediaCatalog.demonstrationVideoForExerciseId(
                'barbell_bench_press',
              )!;
          final squatVideo =
              ExerciseMediaCatalog.demonstrationVideoForExerciseId(
                'barbell_back_squat',
              )!;
          final backend = _FakeVideoPlayerBackend();

          // Explicit offline hint blocks network fetch cleanly.
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ExerciseVideoPlayerCard(
                    keyPrefix: 'offline_video',
                    source: OnlineDemonstrationVideoSource(benchVideo),
                    backend: backend,
                    isOffline: true,
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.byKey(const Key('offline_video_load_button')));
          await tester.pump();
          expect(
            find.byKey(const Key('offline_video_offline_state')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('offline_video_retry_button')),
            findsOneWidget,
          );
          expect(backend.createdHandles, isEmpty);

          // Connectivity returning (isOffline: true -> false) resets offline state
          // back to idle lazy-load control without auto-downloading.
          backend.nextInitError = const SocketException('No route to host');
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ExerciseVideoPlayerCard(
                    keyPrefix: 'retry_video',
                    source: OnlineDemonstrationVideoSource(benchVideo),
                    backend: backend,
                    isOffline: false,
                  ),
                ),
              ),
            ),
          );
          expect(
            find.byKey(const Key('retry_video_load_button')),
            findsOneWidget,
          );
          expect(backend.createdHandles, isEmpty);

          // SocketException during init -> offline state; Retry initiates new attempt.
          await tester.tap(find.byKey(const Key('retry_video_load_button')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('retry_video_offline_state')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('retry_video_retry_button')),
            findsOneWidget,
          );
          expect(backend.createdHandles, hasLength(1));
          expect(backend.activeUndisposedCount, 0);

          backend.nextInitError = Exception('Codec failure');
          await tester.tap(find.byKey(const Key('retry_video_retry_button')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('retry_video_error_state')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('retry_video_retry_button')),
            findsOneWidget,
          );
          expect(backend.createdHandles, hasLength(2));
          expect(backend.activeUndisposedCount, 0);

          backend.nextInitError = null;
          await tester.tap(find.byKey(const Key('retry_video_retry_button')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('retry_video_surface')), findsOneWidget);
          expect(backend.createdHandles, hasLength(3));
          expect(backend.activeUndisposedCount, 1);
          expect(tester.takeException(), isNull);

          // Switching source disposes old controller before creating next.
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ExerciseVideoPlayerCard(
                    keyPrefix: 'retry_video',
                    source: OnlineDemonstrationVideoSource(squatVideo),
                    backend: backend,
                    autoLoad: true,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(backend.activeUndisposedCount, 1);
          expect(
            backend.createdHandles[backend.createdHandles.length - 2].disposed,
            isTrue,
          );
          expect(tester.takeException(), isNull);

          // Unmounting disposes the remaining active controller cleanly.
          await tester.pumpWidget(
            const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
          );
          await tester.pump();
          expect(backend.activeUndisposedCount, 0);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'exposes retry on runtime playback error, deduplicates rapid retries, and cleans up on dispose while loading',
        (tester) async {
          final benchVideo =
              ExerciseMediaCatalog.demonstrationVideoForExerciseId(
                'barbell_bench_press',
              )!;
          final backend = _FakeVideoPlayerBackend();

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.dark,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ExerciseVideoPlayerCard(
                    keyPrefix: 'runtime_video',
                    source: OnlineDemonstrationVideoSource(benchVideo),
                    backend: backend,
                  ),
                ),
              ),
            ),
          );

          // Initial load succeeds.
          await tester.tap(find.byKey(const Key('runtime_video_load_button')));
          await _pumpUntilFound(
            tester,
            find.byKey(const Key('runtime_video_surface')),
          );
          expect(backend.createdHandles, hasLength(1));
          expect(backend.activeUndisposedCount, 1);

          // Runtime playback failure defers disposal past notifyListeners() and shows Retry.
          final firstHandle = backend.createdHandles.single;
          firstHandle.emitPlaybackError('Unsupported codec');
          expect(firstHandle.disposed, isFalse);
          await tester.pump();
          expect(
            find.byKey(const Key('runtime_video_error_state')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('runtime_video_retry_button')),
            findsOneWidget,
          );
          expect(firstHandle.disposed, isTrue);
          expect(backend.activeUndisposedCount, 0);
          expect(tester.takeException(), isNull);

          // Rapid repeated taps on Retry while loading do not create duplicate controllers.
          final retryCompleter = Completer<void>();
          backend.nextInitCompleter = retryCompleter;
          await tester.tap(find.byKey(const Key('runtime_video_retry_button')));
          await tester.tap(find.byKey(const Key('runtime_video_retry_button')));
          await tester.pump();
          expect(
            find.byKey(const Key('runtime_video_loading')),
            findsOneWidget,
          );
          expect(backend.createdHandles, hasLength(2));
          expect(backend.activeUndisposedCount, 1);

          // Complete retry -> plays cleanly without duplicating controllers.
          retryCompleter.complete();
          await _pumpUntilFound(
            tester,
            find.byKey(const Key('runtime_video_surface')),
          );
          expect(backend.createdHandles, hasLength(2));
          expect(backend.activeUndisposedCount, 1);
          expect(backend.createdHandles.last.playCalls, 1);

          // Trigger another runtime error, start loading a third handle, then
          // unmount mid-load to confirm cleanup without leaking controllers.
          backend.createdHandles.last.emitPlaybackError('Network drop');
          await tester.pump();
          expect(
            find.byKey(const Key('runtime_video_retry_button')),
            findsOneWidget,
          );
          expect(backend.activeUndisposedCount, 0);

          final inFlightCompleter = Completer<void>();
          backend.nextInitCompleter = inFlightCompleter;
          await tester.tap(find.byKey(const Key('runtime_video_retry_button')));
          await tester.pump();
          expect(
            find.byKey(const Key('runtime_video_loading')),
            findsOneWidget,
          );
          expect(backend.createdHandles, hasLength(3));
          expect(backend.activeUndisposedCount, 1);

          await tester.pumpWidget(
            const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
          );
          await tester.pump();
          inFlightCompleter.complete();
          await tester.pump();
          expect(backend.activeUndisposedCount, 0);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'defers disposal safely when playback error occurs mid-load or right before widget unmount',
        (tester) async {
          final benchVideo =
              ExerciseMediaCatalog.demonstrationVideoForExerciseId(
                'barbell_bench_press',
              )!;
          final backend = _FakeVideoPlayerBackend();
          final firstInit = Completer<void>();
          backend.nextInitCompleter = firstInit;

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.dark,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ExerciseVideoPlayerCard(
                    keyPrefix: 'deferred_video',
                    source: OnlineDemonstrationVideoSource(benchVideo),
                    backend: backend,
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.byKey(const Key('deferred_video_load_button')));
          await tester.pump();
          expect(
            find.byKey(const Key('deferred_video_loading')),
            findsOneWidget,
          );
          expect(backend.createdHandles, hasLength(1));

          // Emitting a playback error while loading defers disposal past notifyListeners().
          final firstHandle = backend.createdHandles.single;
          firstHandle.emitPlaybackError('Format error mid-load');
          expect(firstHandle.disposed, isFalse);
          await tester.pump();
          expect(firstHandle.disposed, isTrue);
          expect(backend.activeUndisposedCount, 0);
          expect(
            find.byKey(const Key('deferred_video_error_state')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('deferred_video_retry_button')),
            findsOneWidget,
          );

          // Late completion of the superseded initialize() future is safely ignored.
          firstInit.complete();
          await tester.pump();
          expect(
            find.byKey(const Key('deferred_video_error_state')),
            findsOneWidget,
          );
          expect(backend.activeUndisposedCount, 0);

          // Retry creates a fresh handle and transitions cleanly to ready.
          await tester.tap(
            find.byKey(const Key('deferred_video_retry_button')),
          );
          await _pumpUntilFound(
            tester,
            find.byKey(const Key('deferred_video_surface')),
          );
          expect(backend.createdHandles, hasLength(2));
          expect(backend.activeUndisposedCount, 1);

          // Runtime error followed immediately by unmount still disposes the failed handle safely.
          final secondHandle = backend.createdHandles.last;
          secondHandle.emitPlaybackError('Audio pipeline lost');
          expect(secondHandle.disposed, isFalse);
          await tester.pumpWidget(
            const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
          );
          await tester.pump();
          expect(secondHandle.disposed, isTrue);
          expect(backend.activeUndisposedCount, 0);
          expect(tester.takeException(), isNull);
        },
      );
    },
  );

  group('ExerciseDetailsPage Phase 5 integration', () {
    testWidgets(
      'built-in with verified video shows offline diagram + lazy online video; without video omits video section',
      (tester) async {
        final backend = _FakeVideoPlayerBackend();
        final store = LocalCustomExerciseMediaStore(
          keyValueStore: _MemoryKv(),
          fileSystem: _FakeFs(),
        );

        await tester.pumpWidget(
          ExerciseRepositoryScope(
            repository: const LocalExerciseRepository(),
            child: ExerciseMediaScope(
              mediaStore: store,
              videoPlayerBackend: backend,
              child: MaterialApp(
                theme: AppTheme.dark,
                home: const ExerciseDetailsPage(
                  exerciseId: 'barbell_bench_press',
                ),
              ),
            ),
          ),
        );
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('exercise_video_section')),
        );

        expect(
          find.byKey(const Key('exercise_illustration_section')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('exercise_illustration_view')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('exercise_video_section')), findsOneWidget);
        expect(
          find.byKey(const Key('exercise_details_video_online_badge')),
          findsOneWidget,
        );
        expect(find.textContaining('FitnessScape'), findsOneWidget);
        expect(backend.createdHandles, isEmpty);

        // Tapping Load & play initializes the online video inside ExerciseDetailsPage
        // deterministically without waiting on the ambient header animation.
        final initCompleter = Completer<void>();
        backend.nextInitCompleter = initCompleter;
        await _scrollDetailsTo(
          tester,
          find.byKey(const Key('exercise_details_video_load_button')),
        );
        await tester.tap(
          find.byKey(const Key('exercise_details_video_load_button')),
        );
        await tester.pump();
        expect(
          find.byKey(const Key('exercise_details_video_loading')),
          findsOneWidget,
        );
        expect(backend.createdHandles, hasLength(1));

        initCompleter.complete();
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('exercise_details_video_surface')),
        );
        expect(backend.activeUndisposedCount, 1);

        // Built-in without verified video (push_up): disposes previous controller,
        // shows diagram, and omits video section.
        await tester.pumpWidget(
          ExerciseRepositoryScope(
            repository: const LocalExerciseRepository(),
            child: ExerciseMediaScope(
              mediaStore: store,
              videoPlayerBackend: backend,
              child: MaterialApp(
                theme: AppTheme.light,
                home: const ExerciseDetailsPage(exerciseId: 'push_up'),
              ),
            ),
          ),
        );
        await _pumpUntilFound(tester, find.text('Push-Up'));
        expect(
          find.byKey(const Key('exercise_illustration_view')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('exercise_video_section')), findsNothing);
        expect(backend.activeUndisposedCount, 0);
      },
    );

    testWidgets(
      'custom exercise shows neutral fallback + owner-verified local video, missing file, and access denied',
      (tester) async {
        final kv = _MemoryKv();
        final fs = _FakeFs();
        final store = LocalCustomExerciseMediaStore(
          keyValueStore: kv,
          fileSystem: fs,
        );
        final backend = _FakeVideoPlayerBackend();
        final attachment = CustomExerciseVideoAttachment(
          mediaId: mediaId1,
          relativePath: CustomExerciseVideoAttachment.buildRelativePath(
            canonicalOwnerId: ownerA,
            mediaId: mediaId1,
            extension: 'mp4',
          ),
          fileName: 'my_press.mp4',
          mimeType: 'video/mp4',
          fileSizeBytes: validMp4Header.length,
          createdAt: DateTime.utc(2026, 6, 1),
        );
        fs.storedFiles[attachment.relativePath] = validMp4Header;

        final custom = Exercise(
          id: customExerciseId,
          name: 'My Custom Press',
          categoryId: 'chest',
          description: 'Custom unilateral press.',
          instructions: const ['Set up.', 'Press smoothly.'],
          primaryMuscles: const ['Chest'],
          difficulty: ExerciseDifficulty.intermediate,
          type: ExerciseType.strength,
          source: ExerciseSource.custom,
          ownerUserId: ownerA,
          localVideoAttachment: attachment,
        );

        // Owner A -> ready local video card (playable offline without pumpAndSettle).
        await tester.pumpWidget(
          ExerciseRepositoryScope(
            repository: _StaticCustomExerciseRepository(
              custom,
              ownerId: ownerA,
            ),
            child: ExerciseMediaScope(
              mediaStore: store,
              videoPlayerBackend: backend,
              activeUserIdProvider: () => ownerA,
              child: MaterialApp(
                theme: AppTheme.light,
                home: ExerciseDetailsPage(exerciseId: custom.id),
              ),
            ),
          ),
        );
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('exercise_details_video_local_badge')),
        );
        expect(
          find.byKey(const Key('exercise_illustration_fallback')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('exercise_details_video_local_badge')),
          findsOneWidget,
        );

        await _scrollDetailsTo(
          tester,
          find.byKey(const Key('exercise_details_video_load_button')),
        );
        await tester.tap(
          find.byKey(const Key('exercise_details_video_load_button')),
        );
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('exercise_details_video_surface')),
        );
        expect(backend.activeUndisposedCount, 1);

        // Missing local file -> disposes previous controller and shows graceful missing notice.
        fs.storedFiles.clear();
        await tester.pumpWidget(
          ExerciseRepositoryScope(
            repository: _StaticCustomExerciseRepository(
              custom,
              ownerId: ownerA,
            ),
            child: ExerciseMediaScope(
              mediaStore: store,
              videoPlayerBackend: backend,
              activeUserIdProvider: () => ownerA,
              child: MaterialApp(
                theme: AppTheme.light,
                home: ExerciseDetailsPage(
                  key: const ValueKey('missing_case'),
                  exerciseId: custom.id,
                ),
              ),
            ),
          ),
        );
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('exercise_details_video_missing')),
        );
        expect(
          find.byKey(const Key('exercise_details_video_missing')),
          findsOneWidget,
        );
        expect(backend.activeUndisposedCount, 0);

        // Account mismatch -> access denied notice.
        fs.storedFiles[attachment.relativePath] = validMp4Header;
        await tester.pumpWidget(
          ExerciseRepositoryScope(
            repository: _StaticCustomExerciseRepository(
              custom,
              ownerId: ownerB,
            ),
            child: ExerciseMediaScope(
              mediaStore: store,
              videoPlayerBackend: backend,
              activeUserIdProvider: () => ownerB,
              child: MaterialApp(
                theme: AppTheme.dark,
                home: ExerciseDetailsPage(
                  key: const ValueKey('denied_case'),
                  exerciseId: custom.id,
                ),
              ),
            ),
          ),
        );
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('exercise_details_video_denied')),
        );
        expect(
          find.byKey(const Key('exercise_details_video_denied')),
          findsOneWidget,
        );
        expect(backend.activeUndisposedCount, 0);
      },
    );
  });

  group('ExerciseFormPage custom video pick, validate, preview, replace, remove & cleanup', () {
    testWidgets(
      'picks valid video, previews before saving, rejects invalid video, replaces, removes, and saves draft',
      (tester) async {
        tester.view.physicalSize = const Size(600, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final kv = _MemoryKv();
        final fs = _FakeFs()
          ..sourceFiles['/tmp/first.mp4'] = validMp4Header
          ..sourceFiles['/tmp/second.mp4'] = validMp4Header;
        var counter = 0;
        final store = LocalCustomExerciseMediaStore(
          keyValueStore: kv,
          fileSystem: fs,
          uuidGenerator: () {
            counter++;
            return '623e4567-e89b-42d3-a456-${counter.toString().padLeft(12, '0')}';
          },
        );
        final picker = _QueuedVideoPicker([
          // 1. Invalid format -> inline error.
          CustomExerciseVideoPicked(
            _FakePickedVideo(
              name: 'bad.avi',
              path: '/tmp/bad.avi',
              bytes: validMp4Header,
            ),
          ),
          // 2. Valid first clip -> staged & previewed.
          CustomExerciseVideoPicked(
            _FakePickedVideo(
              name: 'first.mp4',
              path: '/tmp/first.mp4',
              bytes: validMp4Header,
            ),
          ),
          // 3. Replacement clip -> replaces preview.
          CustomExerciseVideoPicked(
            _FakePickedVideo(
              name: 'second.mp4',
              path: '/tmp/second.mp4',
              bytes: validMp4Header,
            ),
          ),
        ]);
        final backend = _FakeVideoPlayerBackend();
        final repo = _CapturingFormRepository(ownerA);

        await tester.pumpWidget(
          ExerciseRepositoryScope(
            repository: repo,
            child: ExerciseMediaScope(
              mediaStore: store,
              videoPicker: picker,
              videoPlayerBackend: backend,
              activeUserIdProvider: () => ownerA,
              child: MaterialApp(
                theme: AppTheme.light,
                home: const ExerciseFormPage(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Fill minimum required fields.
        await tester.enterText(
          find.byKey(const Key('custom_exercise_name')),
          'Landmine Press',
        );
        await tester.enterText(
          find.byKey(const Key('custom_exercise_description')),
          'Controlled standing landmine press.',
        );
        await _scrollTo(
          tester,
          find.byKey(const Key('custom_exercise_primary_muscles')),
        );
        await tester.enterText(
          find.byKey(const Key('custom_exercise_primary_muscles')),
          'Chest',
        );
        await _scrollTo(
          tester,
          find.byKey(const Key('custom_exercise_instruction_1')),
        );
        await tester.enterText(
          find.byKey(const Key('custom_exercise_instruction_1')),
          'Brace core.',
        );
        await _scrollTo(
          tester,
          find.byKey(const Key('custom_exercise_instruction_2')),
        );
        await tester.enterText(
          find.byKey(const Key('custom_exercise_instruction_2')),
          'Press up.',
        );

        // 1. Invalid format pick shows inline error.
        await _scrollTo(
          tester,
          find.byKey(const Key('custom_exercise_pick_video')),
        );
        await tester.tap(find.byKey(const Key('custom_exercise_pick_video')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('custom_exercise_video_error')),
          findsOneWidget,
        );

        // 2. Valid pick shows pre-save preview player.
        await _scrollTo(
          tester,
          find.byKey(const Key('custom_exercise_pick_video')),
        );
        await tester.tap(find.byKey(const Key('custom_exercise_pick_video')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('custom_exercise_form_video_card')),
          findsOneWidget,
        );
        expect(find.textContaining('first.mp4'), findsOneWidget);

        // Preview playback works before saving.
        await _scrollTo(
          tester,
          find.byKey(const Key('custom_exercise_form_video_load_button')),
        );
        await tester.tap(
          find.byKey(const Key('custom_exercise_form_video_load_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('custom_exercise_form_video_surface')),
          findsOneWidget,
        );

        // 3. Replace video.
        await _scrollTo(
          tester,
          find.byKey(const Key('custom_exercise_replace_video')),
        );
        await tester.tap(
          find.byKey(const Key('custom_exercise_replace_video')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('second.mp4'), findsOneWidget);

        // Save persists replacement attachment and discards superseded first clip.
        await _scrollTo(tester, find.byKey(const Key('custom_exercise_save')));
        await tester.tap(find.byKey(const Key('custom_exercise_save')));
        await tester.pumpAndSettle();

        expect(
          repo.lastCreatedDraft?.localVideoAttachment?.fileName,
          'second.mp4',
        );
        expect(
          fs.storedFiles.keys.where((k) => k.contains('000000000001')),
          isEmpty,
        );
        expect(
          fs.storedFiles.keys.where((k) => k.contains('000000000002')),
          hasLength(1),
        );
      },
    );

    testWidgets(
      'scrolls cleanly to custom video picker on compact viewport, surfaces validation errors, and supports attach and remove',
      (tester) async {
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final kv = _MemoryKv();
        final fs = _FakeFs()..sourceFiles['/tmp/demo.mp4'] = validMp4Header;
        var counter = 0;
        final store = LocalCustomExerciseMediaStore(
          keyValueStore: kv,
          fileSystem: fs,
          uuidGenerator: () {
            counter++;
            return '723e4567-e89b-42d3-a456-${counter.toString().padLeft(12, '0')}';
          },
        );
        final picker = _QueuedVideoPicker([
          CustomExerciseVideoPicked(
            _FakePickedVideo(
              name: 'clip.avi',
              path: '/tmp/clip.avi',
              bytes: validMp4Header,
            ),
          ),
          CustomExerciseVideoPicked(
            _FakePickedVideo(
              name: 'oversized.mp4',
              path: '/tmp/oversized.mp4',
              bytes: validMp4Header,
              reportedLength:
                  CustomExerciseVideoAttachment.maxFileSizeBytes + 1,
            ),
          ),
          CustomExerciseVideoPicked(
            _FakePickedVideo(
              name: 'demo.mp4',
              path: '/tmp/demo.mp4',
              bytes: validMp4Header,
            ),
          ),
        ]);
        final backend = _FakeVideoPlayerBackend();
        final repo = _CapturingFormRepository(ownerA);

        await tester.pumpWidget(
          ExerciseRepositoryScope(
            repository: repo,
            child: ExerciseMediaScope(
              mediaStore: store,
              videoPicker: picker,
              videoPlayerBackend: backend,
              activeUserIdProvider: () => ownerA,
              child: MaterialApp(
                theme: AppTheme.light,
                home: const ExerciseFormPage(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter text in the final instruction field right before scrolling down.
        await _scrollTo(
          tester,
          find.byKey(const Key('custom_exercise_instruction_2')),
        );
        await tester.enterText(
          find.byKey(const Key('custom_exercise_instruction_2')),
          'Lower under control.',
        );

        // 1. Unsupported format displays inline error.
        await _scrollTo(
          tester,
          find.byKey(const Key('custom_exercise_pick_video')),
        );
        await tester.tap(find.byKey(const Key('custom_exercise_pick_video')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('custom_exercise_video_error')),
          findsOneWidget,
        );

        // 2. Oversized file (> 50 MB) also displays inline error.
        await _scrollTo(
          tester,
          find.byKey(const Key('custom_exercise_pick_video')),
        );
        await tester.tap(find.byKey(const Key('custom_exercise_pick_video')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('custom_exercise_video_error')),
          findsOneWidget,
        );

        // 3. Valid clip clears error and shows preview; Remove restores picker button.
        await _scrollTo(
          tester,
          find.byKey(const Key('custom_exercise_pick_video')),
        );
        await tester.tap(find.byKey(const Key('custom_exercise_pick_video')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('custom_exercise_video_error')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('custom_exercise_form_video_card')),
          findsOneWidget,
        );

        await _scrollTo(
          tester,
          find.byKey(const Key('custom_exercise_remove_video')),
        );
        await tester.tap(find.byKey(const Key('custom_exercise_remove_video')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('custom_exercise_form_video_card')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('custom_exercise_pick_video')),
          findsOneWidget,
        );
      },
    );
  });
}

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  // Clear focus so EditableText's delayed _showCaretOnScreen callback does
  // not scroll the form back up and push lower sections below the viewport.
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();

  final scrollView = find.byKey(const Key('exercise_form_scroll'));
  final formScrollable = find.descendant(
    of: scrollView,
    matching: find.byElementPredicate((element) {
      final widget = element.widget;
      if (widget is! Scrollable || widget.axisDirection != AxisDirection.down) {
        return false;
      }
      var isNested = false;
      element.visitAncestorElements((ancestor) {
        if (ancestor.widget.key == const Key('exercise_form_scroll')) {
          return false;
        }
        if (ancestor.widget is Scrollable || ancestor.widget is EditableText) {
          isNested = true;
          return false;
        }
        return true;
      });
      return !isNested;
    }),
  );
  await tester.scrollUntilVisible(target, 200, scrollable: formScrollable);
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();

  final viewportRect = tester.getRect(scrollView);
  final targetRect = tester.getRect(target);
  expect(targetRect.top, greaterThanOrEqualTo(viewportRect.top - 0.01));
  expect(targetRect.bottom, lessThanOrEqualTo(viewportRect.bottom + 0.01));
}

Future<void> _scrollDetailsTo(WidgetTester tester, Finder target) async {
  final scrollable = find.descendant(
    of: find.byKey(const Key('exercise_details_scroll')),
    matching: find.byType(Scrollable),
  );
  await tester.scrollUntilVisible(target, 220, scrollable: scrollable.first);
  await tester.ensureVisible(target);
  await tester.pump();
}

/// Pumps bounded frames until [target] appears without waiting indefinitely on
/// ExerciseDetailsPage's repeating ambient header animation.
Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder target, {
  int maxPumps = 20,
}) async {
  for (var i = 0; i < maxPumps; i++) {
    await tester.pump();
    if (target.evaluate().isNotEmpty) return;
  }
}

class _FakeVideoPlayerBackend implements ExerciseVideoPlayerBackend {
  final List<_FakeVideoPlayerHandle> createdHandles = [];
  Completer<void>? nextInitCompleter;
  Object? nextInitError;

  int get activeUndisposedCount =>
      createdHandles.where((handle) => !handle.disposed).length;

  @override
  ExerciseVideoPlayerHandle createNetworkPlayer(Uri uri) {
    final handle = _FakeVideoPlayerHandle(
      initCompleter: nextInitCompleter,
      initError: nextInitError,
    );
    nextInitCompleter = null;
    createdHandles.add(handle);
    return handle;
  }

  @override
  ExerciseVideoPlayerHandle createFilePlayer(String absoluteFilePath) {
    final handle = _FakeVideoPlayerHandle(
      initCompleter: nextInitCompleter,
      initError: nextInitError,
    );
    nextInitCompleter = null;
    createdHandles.add(handle);
    return handle;
  }
}

class _FakeVideoPlayerHandle extends ExerciseVideoPlayerHandle {
  _FakeVideoPlayerHandle({this.initCompleter, this.initError});

  final Completer<void>? initCompleter;
  final Object? initError;
  bool disposed = false;
  int playCalls = 0;
  int pauseCalls = 0;
  Duration? lastSeekPosition;
  double? lastVolume;
  ExerciseVideoPlaybackSnapshot _snapshot =
      const ExerciseVideoPlaybackSnapshot();

  @override
  ExerciseVideoPlaybackSnapshot get snapshot => _snapshot;

  @override
  Future<void> initialize() async {
    if (initCompleter != null) {
      await initCompleter!.future;
    }
    if (disposed) return;
    if (initError != null) {
      throw initError!;
    }
    _snapshot = const ExerciseVideoPlaybackSnapshot(
      isInitialized: true,
      duration: Duration(seconds: 12),
    );
    notifyListeners();
  }

  @override
  Future<void> play() async {
    playCalls++;
    _snapshot = ExerciseVideoPlaybackSnapshot(
      isInitialized: true,
      isPlaying: true,
      isMuted: _snapshot.isMuted,
      position: _snapshot.position,
      duration: _snapshot.duration,
    );
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    _snapshot = ExerciseVideoPlaybackSnapshot(
      isInitialized: true,
      isPlaying: false,
      isMuted: _snapshot.isMuted,
      position: _snapshot.position,
      duration: _snapshot.duration,
    );
    notifyListeners();
  }

  @override
  Future<void> seekTo(Duration position) async {
    lastSeekPosition = position;
    _snapshot = ExerciseVideoPlaybackSnapshot(
      isInitialized: true,
      isPlaying: _snapshot.isPlaying,
      isMuted: _snapshot.isMuted,
      position: position,
      duration: _snapshot.duration,
    );
    notifyListeners();
  }

  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume;
    _snapshot = ExerciseVideoPlaybackSnapshot(
      isInitialized: true,
      isPlaying: _snapshot.isPlaying,
      isMuted: volume <= 0.001,
      position: _snapshot.position,
      duration: _snapshot.duration,
    );
    notifyListeners();
  }

  void setPosition(Duration position) {
    _snapshot = ExerciseVideoPlaybackSnapshot(
      isInitialized: true,
      isPlaying: _snapshot.isPlaying,
      isMuted: _snapshot.isMuted,
      position: position,
      duration: _snapshot.duration,
    );
    notifyListeners();
  }

  void markCompleted() {
    _snapshot = ExerciseVideoPlaybackSnapshot(
      isInitialized: true,
      isPlaying: false,
      isMuted: _snapshot.isMuted,
      position: _snapshot.duration,
      duration: _snapshot.duration,
    );
    notifyListeners();
  }

  void emitPlaybackError(String description) {
    if (disposed) return;
    _snapshot = ExerciseVideoPlaybackSnapshot(
      isInitialized: _snapshot.isInitialized,
      isPlaying: false,
      isMuted: _snapshot.isMuted,
      position: _snapshot.position,
      duration: _snapshot.duration,
      errorDescription: description,
    );
    notifyListeners();
  }

  @override
  Widget buildVideoSurface(BuildContext context) =>
      const ColoredBox(color: Colors.black);

  @override
  Future<void> dispose() async {
    disposed = true;
    super.dispose();
  }
}

class _QueuedVideoPicker implements CustomExerciseVideoPicker {
  _QueuedVideoPicker(List<CustomExerciseVideoPickResult> results)
    : _queue = List.of(results);

  final List<CustomExerciseVideoPickResult> _queue;

  @override
  Future<CustomExerciseVideoPickResult> pickFromGallery() async =>
      _queue.isEmpty
      ? const CustomExerciseVideoPickCancelled()
      : _queue.removeAt(0);
}

class _FakePickedVideo implements PickedCustomExerciseVideo {
  const _FakePickedVideo({
    required this.name,
    required this.path,
    required this.bytes,
    this.reportedLength,
  });

  @override
  final String name;
  @override
  final String path;
  final Uint8List bytes;
  final int? reportedLength;

  @override
  Future<int> length() async => reportedLength ?? bytes.length;

  @override
  Future<Uint8List> readHeaderBytes({int maxBytes = 64}) async =>
      bytes.length <= maxBytes ? bytes : bytes.sublist(0, maxBytes);

  @override
  Future<Uint8List> readAsBytes() async => bytes;
}

class _MemoryKv implements LocalJsonKeyValueStore {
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

class _FakeFs implements LocalExerciseMediaFileSystem {
  final Map<String, Uint8List> sourceFiles = {};
  final Map<String, Uint8List> storedFiles = {};

  @override
  bool get isSupported => true;

  @override
  Future<String> resolveAbsolutePath(String relativePath) async =>
      '/app_support/$relativePath';

  @override
  Future<void> copyFileToRelativePath({
    required String sourcePath,
    required String relativePath,
  }) async {
    storedFiles[relativePath] = Uint8List.fromList(sourceFiles[sourcePath]!);
  }

  @override
  Future<void> writeBytesToRelativePath({
    required Uint8List bytes,
    required String relativePath,
  }) async {
    storedFiles[relativePath] = Uint8List.fromList(bytes);
  }

  @override
  Future<bool> fileExistsAndNonEmpty(String relativePath) async =>
      (storedFiles[relativePath]?.isNotEmpty ?? false);

  @override
  Future<void> deleteRelativeFile(String relativePath) async {
    storedFiles.remove(relativePath);
  }

  @override
  Future<void> deleteOwnerDirectory(String canonicalOwnerId) async {
    storedFiles.removeWhere(
      (key, _) => key.startsWith('custom_exercise_videos/$canonicalOwnerId/'),
    );
  }
}

class _StaticCustomExerciseRepository implements ExerciseRepository {
  _StaticCustomExerciseRepository(this.exercise, {required this.ownerId});

  final Exercise exercise;
  final String ownerId;
  final _base = const LocalExerciseRepository();

  @override
  bool get canManageCustomExercises => true;

  @override
  bool canManageExercise(Exercise item) =>
      item.source == ExerciseSource.custom && item.ownerUserId == ownerId;

  @override
  List<ExerciseCategory> get categories => _base.categories;

  @override
  List<Exercise> getAllBuiltInExercises() => _base.getAllBuiltInExercises();

  @override
  List<Exercise> getBuiltInExercisesByCategory(String categoryId) =>
      _base.getBuiltInExercisesByCategory(categoryId);

  @override
  Exercise? getBuiltInExerciseById(String exerciseId) =>
      _base.getBuiltInExerciseById(exerciseId);

  @override
  Future<ExerciseRepositoryResult<Exercise?>> getExerciseById(
    String exerciseId,
  ) async => exerciseId == exercise.id
      ? ExerciseRepositorySuccess(exercise)
      : ExerciseRepositorySuccess(_base.getBuiltInExerciseById(exerciseId));

  @override
  Future<ExerciseRepositoryResult<List<Exercise>>> getCustomExercises() async =>
      ExerciseRepositorySuccess([exercise]);

  @override
  Future<ExerciseRepositoryResult<Exercise>> createCustomExercise(
    ExerciseDraft draft,
  ) async => const ExerciseRepositoryFailure(
    ExerciseRepositoryFailureKind.unavailable,
  );

  @override
  Future<ExerciseRepositoryResult<Exercise>> updateCustomExercise(
    Exercise updated,
  ) async => ExerciseRepositorySuccess(updated);

  @override
  Future<ExerciseRepositoryResult<void>> deleteCustomExercise(
    String exerciseId,
  ) async => const ExerciseRepositorySuccess(null);
}

class _CapturingFormRepository implements ExerciseRepository {
  _CapturingFormRepository(this.ownerId);

  final String ownerId;
  final _base = const LocalExerciseRepository();
  ExerciseDraft? lastCreatedDraft;

  @override
  bool get canManageCustomExercises => true;

  @override
  bool canManageExercise(Exercise exercise) =>
      exercise.source == ExerciseSource.custom &&
      exercise.ownerUserId == ownerId;

  @override
  List<ExerciseCategory> get categories => _base.categories;

  @override
  List<Exercise> getAllBuiltInExercises() => _base.getAllBuiltInExercises();

  @override
  List<Exercise> getBuiltInExercisesByCategory(String categoryId) =>
      _base.getBuiltInExercisesByCategory(categoryId);

  @override
  Exercise? getBuiltInExerciseById(String exerciseId) =>
      _base.getBuiltInExerciseById(exerciseId);

  @override
  Future<ExerciseRepositoryResult<Exercise?>> getExerciseById(
    String exerciseId,
  ) async =>
      ExerciseRepositorySuccess(_base.getBuiltInExerciseById(exerciseId));

  @override
  Future<ExerciseRepositoryResult<List<Exercise>>> getCustomExercises() async =>
      const ExerciseRepositorySuccess([]);

  @override
  Future<ExerciseRepositoryResult<Exercise>> createCustomExercise(
    ExerciseDraft draft,
  ) async {
    lastCreatedDraft = draft;
    return ExerciseRepositorySuccess(
      Exercise(
        id: '723e4567-e89b-42d3-a456-426614174001',
        name: draft.name,
        categoryId: draft.categoryId,
        description: draft.description,
        instructions: draft.instructions,
        primaryMuscles: draft.primaryMuscles,
        secondaryMuscles: draft.secondaryMuscles,
        primaryMuscleGroups: draft.primaryMuscleGroups,
        secondaryMuscleGroups: draft.secondaryMuscleGroups,
        equipment: draft.equipment,
        difficulty: draft.difficulty,
        type: draft.type,
        source: ExerciseSource.custom,
        ownerUserId: ownerId,
        defaultLoadType: draft.defaultLoadType,
        defaultLoadBasis: draft.defaultLoadBasis,
        defaultRestSeconds: draft.defaultRestSeconds,
        safetyTips: draft.safetyTips,
        commonMistakes: draft.commonMistakes,
        localVideoAttachment: draft.localVideoAttachment,
      ),
    );
  }

  @override
  Future<ExerciseRepositoryResult<Exercise>> updateCustomExercise(
    Exercise exercise,
  ) async => ExerciseRepositorySuccess(exercise);

  @override
  Future<ExerciseRepositoryResult<void>> deleteCustomExercise(
    String exerciseId,
  ) async => const ExerciseRepositorySuccess(null);
}
