import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/progress/domain/goal_completion_analytics.dart';
import 'package:fittrack/features/progress/domain/progress_analytics_range.dart';
import 'package:fittrack/features/progress/presentation/progress_goal_completion_section.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo_repository.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_comparison_page.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_detail_page.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_history_page.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_picker.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_section.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_upload_page.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_url_cache.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/shared/widgets/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/shared/widgets/motion/fit_track_energy_pulse.dart';
import 'package:fittrack/shared/widgets/motion/fit_track_flowing_lines.dart';

const _owner = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _id1 = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
const _id2 = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
final _audit = DateTime.utc(2026, 12, 3);

const _sectionHostKey = Key('progress_photos_section_motion_host');
const _sectionBackdropKey = Key('progress_photos_section_motion_backdrop');
const _galleryHostKey = Key('progress_photos_gallery_motion_host');
const _galleryBackdropKey = Key('progress_photos_gallery_motion_backdrop');
const _goalBackdropKey = Key('goal_completion_motion_backdrop');

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

AmbientTickerController _controllerOf(WidgetTester tester, Key backdropKey) =>
    AmbientMotionScope.maybeControllerOf(
      tester.element(find.byKey(backdropKey)),
    )!;

ProgressPhoto _photo(String id, DateTime date) => ProgressPhoto(
  id: id,
  ownerUserId: _owner,
  storageObjectPath: '$_owner/$id.jpg',
  captureDate: date,
  createdAt: _audit,
  updatedAt: _audit,
  mimeType: 'image/jpeg',
  fileSizeBytes: 300,
  imageWidth: 800,
  imageHeight: 600,
  note: 'Private check-in',
);

class _FakePicker implements ProgressPhotoPicker {
  const _FakePicker();

  @override
  Future<ProgressPhotoPickResult> pickFromGallery() async =>
      const ProgressPhotoPickCancelled();
}

class _FakeMetadataRepo implements ProgressPhotoRepository {
  _FakeMetadataRepo(this.photos);
  final List<ProgressPhoto> photos;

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
  Future<ProgressPhotoResult<ProgressPhoto?>> get(String id) async =>
      ProgressPhotoSuccess(photos.where((p) => p.id == id).firstOrNull);

  @override
  Future<ProgressPhotoResult<ProgressPhoto>> create(
    ProgressPhotoDraft draft,
  ) async => const ProgressPhotoFailure(ProgressPhotoFailureKind.unavailable);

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
  }) async => const ProgressPhotoFailure(ProgressPhotoFailureKind.unavailable);
}

class _FakeStorageRepo implements ProgressPhotoStorageRepository {
  @override
  Future<ProgressPhotoStorageResult<String>> signedViewUrl(
    ProgressPhoto photo, {
    Duration lifetime = const Duration(minutes: 10),
  }) async => const ProgressPhotoStorageFailure(
    ProgressPhotoFailureKind.storageFailure,
  );

  @override
  Future<ProgressPhotoStorageResult<void>> upload(
    ProgressPhoto photo,
    Uint8List bytes,
  ) async => const ProgressPhotoStorageSuccess(null);

  @override
  Future<ProgressPhotoStorageResult<void>> delete(ProgressPhoto photo) async =>
      const ProgressPhotoStorageSuccess(null);
}

ProgressPhotoRepositories _repos(List<ProgressPhoto> photos) =>
    ProgressPhotoRepositories(
      metadata: _FakeMetadataRepo(photos),
      storage: _FakeStorageRepo(),
      authenticatedUserId: () => _owner,
    );

Widget _wrapApp(
  Widget home, {
  ThemeMode themeMode = ThemeMode.light,
  FitTrackMotionConfig? motionConfig,
  double textScale = 1.0,
}) {
  Widget wrapped = home;
  if (motionConfig != null) {
    wrapped = FitTrackMotionScope(config: motionConfig, child: wrapped);
  }
  return MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: themeMode,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child ?? const SizedBox.shrink(),
    ),
    home: wrapped,
  );
}

DailyGoalSourceSnapshot _emptyGoal(String title) => DailyGoalSourceSnapshot(
  title: title,
  manageLabel: 'Manage goals',
  loading: false,
  unavailable: false,
  targetUnavailable: false,
  partial: false,
  targets: const {},
  days: const {},
  onRetry: () {},
  onManage: () {},
);

WeightGoalSourceSnapshot _weightGoal({required bool achieved}) {
  final today = DateTime.now();
  final date = DateTime.utc(today.year, today.month, today.day);
  final goal = WeightGoal(
    id: '123e4567-e89b-42d3-a456-426614174001',
    ownerUserId: _owner,
    targetWeightKg: 70,
    goalCreatedOn: date.subtract(const Duration(days: 7)),
    createdAt: _audit,
    updatedAt: _audit,
  );
  final tracking = WeightGoalTrackingAnalytics.calculate(
    goal: goal,
    records: [
      WeightRecord(
        id: '123e4567-e89b-42d3-a456-000000000001',
        ownerUserId: _owner,
        weightKg: 80,
        measuredOn: date.subtract(const Duration(days: 7)),
        createdAt: _audit,
        updatedAt: _audit,
      ),
      WeightRecord(
        id: '123e4567-e89b-42d3-a456-000000000002',
        ownerUserId: _owner,
        weightKg: achieved ? 69 : 76,
        measuredOn: date,
        createdAt: _audit,
        updatedAt: _audit,
      ),
    ],
    now: date,
  );
  return WeightGoalSourceSnapshot(
    loading: false,
    historyUnavailable: false,
    goalUnavailable: false,
    goalConfigured: true,
    latestRecordedKg: tracking.latestRecordedKg,
    goalCreatedOn: goal.goalCreatedOn,
    analytics: tracking,
    onRetry: () {},
    onManage: () {},
  );
}

void main() {
  testWidgets(
    'ProgressPhotoSection uses Style E only on its header, keeps thumbnails static, and preserves gallery navigation',
    (tester) async {
      final photos = [
        _photo(_id1, DateTime.utc(2026, 12, 2)),
        _photo(_id2, DateTime.utc(2026, 12, 1)),
      ];
      await tester.pumpWidget(
        _wrapApp(
          Scaffold(
            body: SingleChildScrollView(
              child: ProgressPhotoSection(
                repositories: _repos(photos),
                picker: const _FakePicker(),
              ),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byKey(_sectionHostKey), findsOneWidget);
      final backdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_sectionBackdropKey),
      );
      expect(backdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
      expect(backdrop.secondaryStyle, isNull);
      expect(find.byType(FitTrackEnergyPulse), findsNothing);
      expect(find.byType(FitTrackFlowingLines), findsNothing);

      expect(
        find.descendant(
          of: find.byKey(_sectionBackdropKey),
          matching: find.byType(IgnorePointer),
        ),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: find.byKey(_sectionBackdropKey),
          matching: find.byType(ExcludeSemantics),
        ),
        findsWidgets,
      );

      // Thumbnails stay completely static outside the motion backdrop.
      expect(
        find.descendant(
          of: find.byKey(_sectionBackdropKey),
          matching: find.byKey(const Key('progress_photo_section_thumbnails')),
        ),
        findsNothing,
      );
      expect(
        find.byKey(const Key('progress_photo_section_thumbnails')),
        findsOneWidget,
      );

      // Navigation to gallery remains intact.
      final viewGallery = find.byKey(const Key('progress_photo_view_all'));
      await tester.ensureVisible(viewGallery);
      await tester.tap(viewGallery);
      await _pumpSettleSafe(tester);
      expect(find.byType(ProgressPhotoHistoryPage), findsOneWidget);
    },
  );

  testWidgets(
    'ProgressPhotoHistoryPage shares Style E + Style C only on gallery intro header and keeps photos static',
    (tester) async {
      final photos = [
        _photo(_id1, DateTime.utc(2026, 12, 2)),
        _photo(_id2, DateTime.utc(2026, 12, 1)),
      ];
      await tester.pumpWidget(
        _wrapApp(
          ProgressPhotoHistoryPage(
            repositories: _repos(photos),
            picker: const _FakePicker(),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byKey(_galleryHostKey), findsOneWidget);
      final backdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_galleryBackdropKey),
      );
      expect(backdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
      expect(backdrop.secondaryStyle, FitTrackAmbientStyle.flowingLines);

      final controller = _controllerOf(tester, _galleryBackdropKey);
      final gradient = tester.widget<FitTrackAnimatedGradient>(
        find.byType(FitTrackAnimatedGradient),
      );
      final lines = tester.widget<FitTrackFlowingLines>(
        find.byType(FitTrackFlowingLines),
      );
      expect(identical(gradient.progress, controller.progress), isTrue);
      expect(identical(lines.progress, controller.progress), isTrue);

      // Gallery photo grid has zero ambient motion hosts or backdrops.
      expect(
        find.descendant(
          of: find.byKey(const Key('progress_photo_gallery_grid')),
          matching: find.byType(AmbientMotionHost),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('progress_photo_gallery_grid')),
          matching: find.byType(FitTrackAmbientBackdrop),
        ),
        findsNothing,
      );
      expect(find.text('Private chronological gallery'), findsOneWidget);
    },
  );

  testWidgets(
    'upload, detail, and comparison views remain completely static',
    (tester) async {
      final photo = _photo(_id1, DateTime.utc(2026, 12, 2));
      final repos = _repos([photo]);
      final urlCache = ProgressPhotoUrlCache(
        storage: repos.storage,
        currentOwnerId: () => _owner,
      );

      for (final page in [
        ProgressPhotoUploadPage(
          repositories: repos,
          picker: const _FakePicker(),
        ),
        ProgressPhotoDetailPage(
          photoId: _id1,
          repositories: repos,
          urlCache: urlCache,
        ),
        ProgressPhotoComparisonPage(
          repositories: repos,
          urlCache: urlCache,
          fromDate: null,
          throughDate: null,
        ),
      ]) {
        await tester.pumpWidget(_wrapApp(page));
        await _pumpSettleSafe(tester);
        expect(find.byType(AmbientMotionHost), findsNothing);
        expect(find.byType(FitTrackAmbientBackdrop), findsNothing);
      }
    },
  );

  testWidgets(
    'Goal completion retains single non-duplicated host distinguishing incomplete vs completed goals',
    (tester) async {
      Widget buildGoal({required bool achieved}) => _wrapApp(
        Scaffold(
          body: SingleChildScrollView(
            child: ProgressGoalCompletionSection(
              range: ProgressAnalyticsRange.thirtyDays,
              nutrition: _emptyGoal('Nutrition goals'),
              hydration: _emptyGoal('Hydration goal'),
              steps: _emptyGoal('Daily steps goal'),
              weight: _weightGoal(achieved: achieved),
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildGoal(achieved: false));
      await _pumpSettleSafe(tester);
      expect(find.byType(AppCard), findsOneWidget);
      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byType(FitTrackEnergyPulse), findsNothing);

      await tester.pumpWidget(buildGoal(achieved: true));
      await _pumpSettleSafe(tester);
      expect(find.byType(AppCard), findsOneWidget);
      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byType(FitTrackEnergyPulse), findsOneWidget);
      final controller = _controllerOf(tester, _goalBackdropKey);
      final pulse = tester.widget<FitTrackEnergyPulse>(
        find.byType(FitTrackEnergyPulse),
      );
      expect(identical(pulse.progress, controller.progress), isTrue);
    },
  );

  testWidgets(
    'reduced motion, visible gate, app lifecycle, opaque route, and disposal work on ProgressPhotoHistoryPage',
    (tester) async {
      final repos = _repos([_photo(_id1, DateTime.utc(2026, 12, 2))]);

      await tester.pumpWidget(
        _wrapApp(
          ProgressPhotoHistoryPage(repositories: repos),
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await _pumpSettleSafe(tester);
      final reducedController = _controllerOf(tester, _galleryBackdropKey);
      expect(reducedController.isAnimating, isFalse);
      expect(
        reducedController.value,
        FitTrackMotion.reducedMotionStaticProgress,
      );

      await tester.pumpWidget(
        _wrapApp(
          ProgressPhotoHistoryPage(
            key: const ValueKey('live_gallery'),
            repositories: repos,
            visible: true,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      final controller = _controllerOf(tester, _galleryBackdropKey);
      expect(controller.isAnimating, isTrue);

      await tester.pumpWidget(
        _wrapApp(
          ProgressPhotoHistoryPage(
            key: const ValueKey('live_gallery'),
            repositories: repos,
            visible: false,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(
        identical(_controllerOf(tester, _galleryBackdropKey), controller),
        isTrue,
      );
      expect(controller.isAnimating, isFalse);

      await tester.pumpWidget(
        _wrapApp(
          ProgressPhotoHistoryPage(
            key: const ValueKey('live_gallery'),
            repositories: repos,
            visible: true,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Overlay')),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isFalse);
      navigator.pop();
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await _pumpSettleSafe(tester);
      expect(controller.isDisposed, isTrue);
    },
  );

  testWidgets(
    'Progress Photos surfaces render cleanly in light/dark themes across compact, Galaxy A55, and Chrome viewports',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repos = _repos([
        _photo(_id1, DateTime.utc(2026, 12, 2)),
        _photo(_id2, DateTime.utc(2026, 12, 1)),
      ]);
      const viewports = [
        (size: Size(320, 640), scale: 2.0),
        (size: Size(412, 915), scale: 1.0),
        (size: Size(720, 1600), scale: 1.0),
      ];
      for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
        for (final vp in viewports) {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = vp.size;
          await tester.pumpWidget(
            _wrapApp(
              ProgressPhotoHistoryPage(repositories: repos),
              themeMode: mode,
              textScale: vp.scale,
            ),
          );
          await _pumpSettleSafe(tester);
          expect(tester.takeException(), isNull);
          expect(find.byType(AmbientMotionHost), findsOneWidget);
        }
      }
    },
  );
}
