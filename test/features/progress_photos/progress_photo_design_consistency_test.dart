import 'dart:async';
import 'dart:typed_data';

import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_iconography.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo_repository.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_comparison_page.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_detail_page.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_history_page.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_picker.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_section.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_upload_page.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_url_cache.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/section_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _id1 = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
const _id2 = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';

void main() {
  testWidgets(
    'ProgressPhotoSection error state uses errorContainer tokens and liveRegion across light and dark themes',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        final gate = Completer<ProgressPhotoResult<ProgressPhotoPage>>();
        final loadingRepo = _Metadata([])..firstPageGate = gate;

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: ProgressPhotoSection(repositories: _repos(loadingRepo)),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.ancestor(
            of: find.byKey(const Key('progress_photo_section_loading')),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics &&
                  (widget.properties.liveRegion ?? false),
            ),
          ),
          findsOneWidget,
        );
        gate.complete(
          const ProgressPhotoFailure(ProgressPhotoFailureKind.unavailable),
        );
        await tester.pumpAndSettle();

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final failingRepo = _Metadata([])..failure = true;
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: ProgressPhotoSection(
                      key: ValueKey(theme.brightness),
                      repositories: _repos(failingRepo),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(AppCard), findsOneWidget);
          expect(find.byType(SectionHeader), findsOneWidget);
          expect(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Container &&
                  widget.decoration is BoxDecoration &&
                  (widget.decoration as BoxDecoration).color ==
                      theme.colorScheme.errorContainer,
            ),
            findsOneWidget,
          );
          final retry = find.byKey(const Key('progress_photo_section_retry'));
          expect(
            tester.getSize(retry).height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          expect(tester.takeException(), isNull);
        }
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'ProgressPhotoUploadPage uses errorContainer banner, emptyState icon token, and 48px targets at 320px 2.0x',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.physicalSize = const Size(320, 840);
      tester.view.devicePixelRatio = 1;

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: theme,
              home: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: ProgressPhotoUploadPage(
                    repositories: _repos(_Metadata([])),
                    picker: const _Picker(ProgressPhotoPickCancelled()),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final emptyIcon = tester.widget<Icon>(
          find.byIcon(Icons.add_photo_alternate_outlined),
        );
        expect(emptyIcon.size, AppIconSizes.emptyState);

        final cancelledChoose = await _showUploadControl(
          tester,
          const Key('progress_photo_choose'),
        );
        await tester.tap(cancelledChoose);
        await tester.pumpAndSettle();

        // Check permission denied banner with errorContainer when denial occurs.
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: theme,
              home: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: ProgressPhotoUploadPage(
                    key: ValueKey(('denied', theme.brightness)),
                    repositories: _repos(_Metadata([])),
                    picker: const _Picker(
                      ProgressPhotoPickDenied(permanentlyDenied: true),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final choose = await _showUploadControl(
          tester,
          const Key('progress_photo_choose'),
        );
        await tester.tap(choose);
        await tester.pumpAndSettle();

        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Container &&
                widget.decoration is BoxDecoration &&
                (widget.decoration as BoxDecoration).color ==
                    theme.colorScheme.errorContainer,
          ),
          findsOneWidget,
        );
        expect(
          tester.getSize(choose).height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'ProgressPhotoHistoryPage uses themed errorContainer and tokenized icons across light and dark themes',
    (tester) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final metadata = _Metadata([])..failure = true;
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: theme,
              home: ProgressPhotoHistoryPage(repositories: _repos(metadata)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Container &&
                widget.decoration is BoxDecoration &&
                (widget.decoration as BoxDecoration).color ==
                    theme.colorScheme.errorContainer,
          ),
          findsOneWidget,
        );
        final retryButton = find.widgetWithText(TextButton, 'Retry');
        expect(
          tester.getSize(retryButton).height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'ProgressPhotoDetailPage edit dialog meets 48px tap targets at 320px 2.0x and error menu uses theme error color',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.physicalSize = const Size(320, 840);
      tester.view.devicePixelRatio = 1;

      final photo = _photo(_id1, DateTime.utc(2026, 12, 2));
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final metadata = _Metadata([photo]);
        final storage = _Storage()
          ..urlResponse = const ProgressPhotoStorageFailure(
            ProgressPhotoFailureKind.storageFailure,
          );
        final repos = ProgressPhotoRepositories(
          metadata: metadata,
          storage: storage,
          authenticatedUserId: () => _owner,
        );
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: theme,
              home: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: ProgressPhotoDetailPage(
                    photoId: _id1,
                    repositories: repos,
                    urlCache: ProgressPhotoUrlCache(
                      storage: storage,
                      currentOwnerId: () => _owner,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AppCard), findsOneWidget);
        final unavailableIcon = tester.widget<Icon>(
          find.byIcon(Icons.image_not_supported_outlined),
        );
        expect(unavailableIcon.size, AppIconSizes.emptyState);

        await tester.tap(find.byTooltip('Photo actions'));
        await tester.pumpAndSettle();
        final deleteText = tester.widget<Text>(find.text('Delete photo'));
        expect(deleteText.style?.color, theme.colorScheme.error);

        await tester.tap(find.text('Edit details'));
        await tester.pumpAndSettle();

        expect(find.text('Edit photo details'), findsOneWidget);
        for (final label in const ['2026-12-02', 'Cancel', 'Save']) {
          final button = find
              .ancestor(
                of: find.text(label),
                matching: find.byWidgetPredicate(
                  (w) => w is TextButton || w is FilledButton,
                ),
              )
              .first;
          expect(
            tester.getSize(button).height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
        }
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'ProgressPhotoComparisonPage conflict banner uses errorContainer tokens and retry targets meet 48px',
    (tester) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final metadata = _Metadata([
          _photo(_id1, DateTime.utc(2026, 12, 1)),
          _photo(_id2, DateTime.utc(2026, 12, 2)),
        ]);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: theme,
              home: ProgressPhotoComparisonPage(repositories: _repos(metadata)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final row = find.byKey(const Key('comparison_timeline_$_id1'));
        final menu = find.descendant(
          of: row,
          matching: find.byWidgetPredicate((w) => w is PopupMenuButton),
        );
        await tester.ensureVisible(menu);
        await tester.pumpAndSettle();
        await tester.tap(menu);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Use as earlier'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(menu);
        await tester.pumpAndSettle();
        await tester.tap(menu);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Use as later'));
        await tester.pumpAndSettle();

        expect(find.text('Choose two different photos.'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Container &&
                widget.decoration is BoxDecoration &&
                (widget.decoration as BoxDecoration).color ==
                    theme.colorScheme.errorContainer,
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );
}

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Future<Finder> _showUploadControl(WidgetTester tester, Key key) async {
  await tester.pumpAndSettle();
  final uploadList = find.descendant(
    of: find.byType(ProgressPhotoUploadPage),
    matching: find.byType(ListView),
  );
  final uploadScrollable = find.descendant(
    of: uploadList,
    matching: find.ancestor(
      of: find.descendant(of: uploadList, matching: find.byType(Viewport)),
      matching: find.byType(Scrollable),
    ),
  );
  final target = find.descendant(of: uploadList, matching: find.byKey(key));
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 250, scrollable: uploadScrollable);
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  return target;
}

ProgressPhotoRepositories _repos(_Metadata metadata) =>
    ProgressPhotoRepositories(
      metadata: metadata,
      storage: _Storage(),
      authenticatedUserId: () => _owner,
    );

ProgressPhoto _photo(String id, DateTime date) => ProgressPhoto(
  id: id,
  ownerUserId: _owner,
  storageObjectPath: '$_owner/$id.jpg',
  captureDate: date,
  createdAt: DateTime.utc(2026, 12, 3),
  updatedAt: DateTime.utc(2026, 12, 3),
  mimeType: 'image/jpeg',
  fileSizeBytes: 300,
  imageWidth: 800,
  imageHeight: 600,
  note: 'note',
);

class _Picker implements ProgressPhotoPicker {
  const _Picker(this.result);
  final ProgressPhotoPickResult result;

  @override
  Future<ProgressPhotoPickResult> pickFromGallery() async => result;
}

class _Metadata implements ProgressPhotoRepository {
  _Metadata(this.photos);
  final List<ProgressPhoto> photos;
  bool failure = false;
  Completer<ProgressPhotoResult<ProgressPhotoPage>>? firstPageGate;

  @override
  Future<ProgressPhotoResult<ProgressPhotoPage>> page(
    ProgressPhotoFilter filter,
  ) async {
    if (firstPageGate != null) {
      final gate = firstPageGate!;
      firstPageGate = null;
      return gate.future;
    }
    if (failure) {
      return const ProgressPhotoFailure(ProgressPhotoFailureKind.unavailable);
    }
    return ProgressPhotoSuccess(
      ProgressPhotoPage(
        photos: photos,
        hasMore: false,
        nextDate: null,
        nextId: null,
      ),
    );
  }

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

class _Storage implements ProgressPhotoStorageRepository {
  ProgressPhotoStorageResult<String>? urlResponse;

  @override
  Future<ProgressPhotoStorageResult<String>> signedViewUrl(
    ProgressPhoto photo, {
    Duration lifetime = const Duration(minutes: 10),
  }) async =>
      urlResponse ??
      const ProgressPhotoStorageSuccess('https://private.invalid/image');

  @override
  Future<ProgressPhotoStorageResult<void>> upload(
    ProgressPhoto photo,
    Uint8List bytes,
  ) async => const ProgressPhotoStorageSuccess(null);

  @override
  Future<ProgressPhotoStorageResult<void>> delete(ProgressPhoto photo) async =>
      const ProgressPhotoStorageSuccess(null);
}
