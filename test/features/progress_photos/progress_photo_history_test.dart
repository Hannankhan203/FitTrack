import 'dart:async';
import 'dart:typed_data';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo_comparison.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo_repository.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_detail_page.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_comparison_page.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_history_page.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_section.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_url_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _other = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const _id1 = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
const _id2 = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
const _id3 = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee';

void main() {
  group('photo comparison value', () {
    test('orders two distinct same-owner photos and counts calendar days', () {
      final pair = ProgressPhotoComparison(
        earlier: _photo(_id1, DateTime(2026, 3, 7, 23, 30)),
        later: _photo(_id2, DateTime(2026, 3, 8, 0, 15)),
      );
      expect(pair.elapsedCalendarDays, 1);
      expect(
        chronologicalProgressPhotos([pair.later, pair.earlier])
            .map((p) => p.id),
        [_id1, _id2],
      );
    });

    test(
      'rejects same photo, same date, reverse order, and different owners',
      () {
        final earlier = _photo(_id1, DateTime.utc(2026, 12, 1));
        expect(
          () => ProgressPhotoComparison(earlier: earlier, later: earlier),
          throwsA(isA<ProgressPhotoComparisonValidationException>()),
        );
        expect(
          () => ProgressPhotoComparison(
            earlier: earlier,
            later: _photo(_id2, DateTime.utc(2026, 12, 1)),
          ),
          throwsA(isA<ProgressPhotoComparisonValidationException>()),
        );
        expect(
          () => ProgressPhotoComparison(
            earlier: _photo(_id2, DateTime.utc(2026, 12, 2)),
            later: earlier,
          ),
          throwsA(isA<ProgressPhotoComparisonValidationException>()),
        );
        expect(
          () => ProgressPhotoComparison(
            earlier: earlier,
            later: _photo(_id3, DateTime.utc(2026, 12, 2), owner: _other),
          ),
          throwsA(isA<ProgressPhotoComparisonValidationException>()),
        );
      },
    );
  });

  testWidgets('Progress photo entry opens full history without another tab', (
    tester,
  ) async {
    final emptyRepos = _repositories(_Metadata([]));
    await tester.pumpWidget(
      _app(Scaffold(body: ProgressPhotoSection(repositories: emptyRepos))),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('progress_photo_compare')), findsNothing);
    await tester.tap(find.byKey(const Key('progress_photo_view_all')));
    await tester.pumpAndSettle();
    expect(find.text('Progress photo history'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('progress_photo_view_all')), findsOneWidget);

    final populatedRepos = _repositories(
      _Metadata([
        _photo(_id1, DateTime.utc(2026, 12, 1)),
        _photo(_id2, DateTime.utc(2026, 12, 2)),
      ]),
    );
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: ProgressPhotoSection(
            key: const ValueKey('populated_section'),
            repositories: populatedRepos,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('progress_photo_compare')));
    await tester.pumpAndSettle();
    expect(find.text('Compare progress photos'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('progress_photo_view_all')), findsOneWidget);
  });

  testWidgets('comparison selects a chronological pair and renders wide view', (
    tester,
  ) async {
    final earlier = _photo(_id1, DateTime.utc(2026, 12, 1));
    final later = _photo(_id2, DateTime.utc(2026, 12, 8));
    final metadata = _Metadata([earlier, later]);
    final storage = _Storage();
    final cache = ProgressPhotoUrlCache(
      storage: storage,
      currentOwnerId: () => _owner,
    );
    await cache.urlFor(earlier);
    await cache.urlFor(later);
    await tester.pumpWidget(
      _app(
        ProgressPhotoComparisonPage(
          repositories: ProgressPhotoRepositories(
            metadata: metadata,
            storage: storage,
            authenticatedUserId: () => _owner,
          ),
          urlCache: cache,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _chooseComparisonPhoto(tester, _id1, 'Use as earlier');
    await _chooseComparisonPhoto(tester, _id2, 'Use as later');
    expect(find.text('7 calendar days between photos'), findsOneWidget);
    expect(
      find.byKey(const Key('progress_photo_comparison_wide')),
      findsOneWidget,
    );
    // The two cached URLs are used first; test-network image failures trigger
    // one refresh for each image, so the total remains four.
    expect(storage.urlCalls, 4);
    expect(tester.takeException(), isNull);
    cache.clear();
  });

  testWidgets('comparison rejects duplicate and non-chronological selections', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        ProgressPhotoComparisonPage(
          repositories: _repositories(
            _Metadata([
              _photo(_id1, DateTime.utc(2026, 12, 1)),
              _photo(_id2, DateTime.utc(2026, 12, 2)),
            ]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _chooseComparisonPhoto(tester, _id1, 'Use as later');
    await _chooseComparisonPhoto(tester, _id1, 'Use as earlier');
    expect(find.text('Choose two different photos.'), findsOneWidget);
    await _chooseComparisonPhoto(tester, _id2, 'Use as earlier');
    expect(
      find.text('The earlier photo must have an earlier capture date.'),
      findsOneWidget,
    );
  });

  testWidgets('comparison handles private image loading failure gracefully', (
    tester,
  ) async {
    final storage = _Storage()
      ..urlResponse = const ProgressPhotoStorageFailure(
        ProgressPhotoFailureKind.storageFailure,
      );
    await tester.pumpWidget(
      _app(
        ProgressPhotoComparisonPage(
          repositories: ProgressPhotoRepositories(
            metadata: _Metadata([
              _photo(_id1, DateTime.utc(2026, 12, 1)),
              _photo(_id2, DateTime.utc(2026, 12, 2)),
            ]),
            storage: storage,
            authenticatedUserId: () => _owner,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _chooseComparisonPhoto(tester, _id1, 'Use as earlier');
    await _chooseComparisonPhoto(tester, _id2, 'Use as later');
    expect(find.text('Image unavailable'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('comparison empty state renders in light and dark themes', (
    tester,
  ) async {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: ThemeData(
              colorSchemeSeed: Colors.teal,
              brightness: brightness,
            ),
            home: ProgressPhotoComparisonPage(
              repositories: _repositories(_Metadata([])),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'At least two photos with different capture dates are required to compare progress.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'narrow comparison stacks images and clears a deleted selection',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final metadata = _Metadata([
        _photo(_id1, DateTime.utc(2026, 12, 1)),
        _photo(_id2, DateTime.utc(2026, 12, 2)),
      ]);
      await tester.pumpWidget(
        _app(
          ProgressPhotoComparisonPage(repositories: _repositories(metadata)),
        ),
      );
      await tester.pumpAndSettle();
      await _chooseComparisonPhoto(tester, _id1, 'Use as earlier');
      await _chooseComparisonPhoto(tester, _id2, 'Use as later');
      expect(
        find.byKey(const Key('progress_photo_comparison_stacked')),
        findsOneWidget,
      );
      metadata.photos.removeWhere((photo) => photo.id == _id1);
      await tester.tap(
        find.byKey(const Key('progress_photo_comparison_refresh')),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('A selected photo is no longer available'),
        findsOneWidget,
      );
      expect(find.text('Earlier photo: Not selected'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('account switch discards stale comparison selection metadata', (
    tester,
  ) async {
    final session = _Session();
    final oldPhoto = _photo(_id1, DateTime.utc(2026, 12, 1));
    final newPhoto = _photo(_id3, DateTime.utc(2026, 12, 3), owner: _other);
    final metadata = _Metadata([oldPhoto, newPhoto])
      ..ownerId = () => session.userId;
    final gate = Completer<ProgressPhotoResult<ProgressPhoto?>>();
    metadata.getGate = gate;
    addTearDown(session.dispose);
    await tester.pumpWidget(
      _app(
        ProgressPhotoComparisonPage(
          repositories: ProgressPhotoRepositories(
            metadata: metadata,
            storage: _Storage(),
            authenticatedUserId: () => session.userId,
            authenticatedUserChanges: session.changes.stream,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _chooseComparisonPhoto(
      tester,
      _id1,
      'Use as earlier',
      waitForResult: false,
    );
    session.changeOwner(_other);
    await tester.pump();
    gate.complete(ProgressPhotoSuccess(oldPhoto));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Earlier photo: Not selected'), findsOneWidget);
    expect(find.byKey(Key('comparison_timeline_$_id1')), findsNothing);
    expect(find.byKey(Key('comparison_timeline_$_id3')), findsOneWidget);
  });

  testWidgets('account switch clears comparison during signed URL loading', (
    tester,
  ) async {
    final session = _Session();
    final oldPhotos = [
      _photo(_id1, DateTime.utc(2026, 12, 1)),
      _photo(_id2, DateTime.utc(2026, 12, 2)),
    ];
    final newPhoto = _photo(_id3, DateTime.utc(2026, 12, 3), owner: _other);
    final metadata = _Metadata([...oldPhotos, newPhoto])
      ..ownerId = () => session.userId;
    final storage = _Storage()
      ..urlGate = Completer<ProgressPhotoStorageResult<String>>();
    addTearDown(session.dispose);
    await tester.pumpWidget(
      _app(
        ProgressPhotoComparisonPage(
          repositories: ProgressPhotoRepositories(
            metadata: metadata,
            storage: storage,
            authenticatedUserId: () => session.userId,
            authenticatedUserChanges: session.changes.stream,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _chooseComparisonPhoto(tester, _id1, 'Use as earlier');
    await _chooseComparisonPhoto(
      tester,
      _id2,
      'Use as later',
      waitForResult: false,
    );
    await tester.pump();
    session.changeOwner(_other);
    await tester.pump();
    storage.urlGate!.complete(
      const ProgressPhotoStorageSuccess('https://private.invalid/stale'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Earlier photo: Not selected'), findsOneWidget);
    expect(find.text('Later photo: Not selected'), findsOneWidget);
    expect(find.byKey(Key('comparison_timeline_$_id3')), findsOneWidget);
    expect(find.text('https://private.invalid/stale'), findsNothing);
  });

  testWidgets('gallery displays newest first and opens details', (
    tester,
  ) async {
    final repository = _Metadata([
      _photo(_id1, DateTime.utc(2026, 12, 1)),
      _photo(_id2, DateTime.utc(2026, 12, 2)),
    ]);
    final repositories = _repositories(repository);
    await tester.pumpWidget(
      _app(ProgressPhotoHistoryPage(repositories: repositories)),
    );
    await tester.pumpAndSettle();
    expect(find.text('2026-12-02'), findsOneWidget);
    expect(find.text('2026-12-01'), findsOneWidget);
    expect(repository.pageCalls, 1);
    await tester.tap(find.byKey(const Key('progress_photo_history_compare')));
    await tester.pumpAndSettle();
    expect(find.text('Compare progress photos'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Progress photo history'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey(_id2)));
    await tester.pumpAndSettle();
    expect(find.text('Photo details'), findsOneWidget);
    final detailList = find.descendant(
      of: find.byType(ProgressPhotoDetailPage),
      matching: find.byType(ListView),
    );
    final detailScrollable = _scrollViewScrollable(detailList);
    final noteFinder = find.descendant(
      of: detailList,
      matching: find.text('newest note'),
    );
    if (noteFinder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        noteFinder,
        100,
        scrollable: detailScrollable,
      );
    }
    await tester.ensureVisible(noteFinder);
    await tester.pumpAndSettle();
    expect(noteFinder, findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Progress photo history'), findsOneWidget);
  });

  testWidgets('populated gallery uses readable single-column tiles at 320 px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final metadata = _Metadata([
      _photo(_id1, DateTime.utc(2026, 12, 1)),
      _photo(_id2, DateTime.utc(2026, 12, 2)),
    ]);
    final storage = _Storage()
      ..urlResponse = const ProgressPhotoStorageFailure(
        ProgressPhotoFailureKind.storageFailure,
      );
    final repositories = ProgressPhotoRepositories(
      metadata: metadata,
      storage: storage,
      authenticatedUserId: () => _owner,
    );

    await tester.pumpWidget(
      _app(ProgressPhotoHistoryPage(repositories: repositories)),
    );
    await tester.pumpAndSettle();

    expect(tester.getSize(find.byKey(ValueKey(_id2))).width, greaterThan(280));
    expect(find.text('2026-12-02'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('deleting from details invalidates history image cache', (
    tester,
  ) async {
    final metadata = _Metadata([
      _photo(_id1, DateTime.utc(2026, 12, 1)),
      _photo(_id2, DateTime.utc(2026, 12, 2)),
    ])..deleteSucceeds = true;
    final storage = _Storage()
      ..urlResponse = const ProgressPhotoStorageFailure(
        ProgressPhotoFailureKind.storageFailure,
      );
    await tester.pumpWidget(
      _app(
        ProgressPhotoHistoryPage(
          repositories: ProgressPhotoRepositories(
            metadata: metadata,
            storage: storage,
            authenticatedUserId: () => _owner,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(storage.urlCalls, 2);
    await tester.tap(find.byKey(const ValueKey(_id2)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Photo actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(metadata.photos.map((photo) => photo.id), [_id1]);
    expect(storage.urlCalls, 4);
    expect(find.byKey(const ValueKey(_id2)), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty and failed history have distinct states and retry', (
    tester,
  ) async {
    final repository = _Metadata([])..failure = true;
    await tester.pumpWidget(
      _app(ProgressPhotoHistoryPage(repositories: _repositories(repository))),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('temporarily unavailable'), findsOneWidget);
    repository.failure = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No progress photos yet'), findsOneWidget);
  });

  testWidgets(
    'date-range filter requests inclusive bounds and can be cleared',
    (tester) async {
      final repository = _Metadata([]);
      await tester.pumpWidget(
        _app(ProgressPhotoHistoryPage(repositories: _repositories(repository))),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('progress_photo_history_filter')));
      await tester.pumpAndSettle();
      final today = DateTime.now();
      final todayLabel = '${today.day}';
      await tester.tap(find.text(todayLabel).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(todayLabel).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(
        repository.lastFilter?.from,
        DateTime.utc(today.year, today.month, today.day),
      );
      expect(
        repository.lastFilter?.through,
        DateTime.utc(today.year, today.month, today.day),
      );
      expect(find.text('No photos in this date range'), findsOneWidget);
      await tester.tap(
        find.byKey(const Key('progress_photo_history_clear_filter')),
      );
      await tester.pumpAndSettle();
      expect(repository.lastFilter?.from, isNull);
      expect(repository.lastFilter?.through, isNull);
    },
  );

  testWidgets('empty history supports light and dark narrow layouts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final brightness in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: ThemeData(
              colorSchemeSeed: Colors.teal,
              brightness: brightness,
            ),
            home: ProgressPhotoHistoryPage(
              repositories: _repositories(_Metadata([])),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No progress photos yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  test(
    'signed URL requests deduplicate and owner change rejects stale URL',
    () async {
      var owner = _owner;
      final storage = _Storage();
      final cache = ProgressPhotoUrlCache(
        storage: storage,
        currentOwnerId: () => owner,
      );
      cache.bindOwner(owner);
      final gate = Completer<ProgressPhotoStorageResult<String>>();
      storage.urlGate = gate;
      final photo = _photo(_id1, DateTime.utc(2026, 12, 1));
      final first = cache.urlFor(photo);
      final second = cache.urlFor(photo);
      expect(storage.urlCalls, 1);
      owner = _other;
      cache.bindOwner(owner);
      gate.complete(
        const ProgressPhotoStorageSuccess(
          'https://private.invalid/old-account',
        ),
      );
      expect(await first, isNull);
      expect(await second, isNull);
      expect(await cache.urlFor(photo), isNull);
      expect(storage.urlCalls, 1);
      cache.clear();
    },
  );

  test('failed image URL is refreshed through private storage', () async {
    final storage = _Storage()..nextUrl = 'https://private.invalid/expired';
    final cache = ProgressPhotoUrlCache(
      storage: storage,
      currentOwnerId: () => _owner,
    );
    final photo = _photo(_id1, DateTime.utc(2026, 12, 1));
    final failed = await cache.urlFor(photo);
    storage.nextUrl = 'https://private.invalid/refreshed';
    final refreshed = await cache.refreshAfterLoadFailure(photo, failed!);
    expect(refreshed, 'https://private.invalid/refreshed');
    expect(storage.urlCalls, 2);
    cache.clear();
  });

  testWidgets('account switch discards an in-flight older-page response', (
    tester,
  ) async {
    final session = _Session();
    final oldPhotos = List.generate(
      31,
      (index) => _photo(
        '00000000-0000-4000-8000-${(index + 1).toString().padLeft(12, '0')}',
        DateTime.utc(2026, 11, index + 1),
        note: index == 0 ? 'old account photo' : null,
      ),
    );
    final currentPhoto = _photo(
      '99999999-9999-4999-8999-999999999999',
      DateTime.utc(2026, 12, 1),
      owner: _other,
      note: 'current account photo',
    );
    final repository = _Metadata([...oldPhotos, currentPhoto])
      ..ownerId = () => session.userId;
    final initialPage = await repository.page(
      ProgressPhotoFilter(limit: progressPhotoHistoryPageSize),
    );
    expect(
      (initialPage as ProgressPhotoSuccess<ProgressPhotoPage>).value.hasMore,
      isTrue,
    );
    final gate = Completer<ProgressPhotoResult<ProgressPhotoPage>>();
    repository.olderPageGate = gate;
    final repositories = ProgressPhotoRepositories(
      metadata: repository,
      storage: _Storage(),
      authenticatedUserId: () => session.userId,
      authenticatedUserChanges: session.changes.stream,
    );
    addTearDown(session.dispose);
    await tester.pumpWidget(
      _app(ProgressPhotoHistoryPage(repositories: repositories)),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -5000));
    await tester.pump(const Duration(milliseconds: 300));
    expect(repository.pageCalls, 3);

    session.changeOwner(_other);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    gate.complete(
      ProgressPhotoSuccess(
        ProgressPhotoPage(
          photos: [oldPhotos.last],
          hasMore: false,
          nextDate: null,
          nextId: null,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 5000));
    await tester.pump(const Duration(milliseconds: 100));
    expect(repository.pageCalls, 4);
    expect(
      find.byKey(const ValueKey('99999999-9999-4999-8999-999999999999')),
      findsOneWidget,
    );
    expect(find.text('old account photo'), findsNothing);
  });

  testWidgets('invalid photo IDs resolve as a safe missing detail state', (
    tester,
  ) async {
    final repositories = _repositories(_Metadata([]));
    await tester.pumpWidget(
      _app(
        ProgressPhotoDetailPage(
          photoId: 'invalid',
          repositories: repositories,
          urlCache: ProgressPhotoUrlCache(
            storage: repositories.storage,
            currentOwnerId: () => _owner,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('This photo record could not be found.'), findsOneWidget);
  });

  test(
    'signed URL cache clears immediately when current owner becomes null',
    () async {
      String? owner = _owner;
      final storage = _Storage()..nextUrl = 'https://private.invalid/signed-1';
      final cache = ProgressPhotoUrlCache(
        storage: storage,
        currentOwnerId: () => owner,
      );
      final photo = _photo(_id1, DateTime.utc(2026, 12, 1));
      final first = await cache.urlFor(photo);
      expect(first, 'https://private.invalid/signed-1');
      expect(storage.urlCalls, 1);

      owner = null;
      expect(await cache.urlFor(photo), isNull);
      expect(await cache.refreshAfterLoadFailure(photo, first!), isNull);
      expect(storage.urlCalls, 1);

      owner = _owner;
      storage.nextUrl = 'https://private.invalid/signed-2';
      expect(await cache.urlFor(photo), 'https://private.invalid/signed-2');
      expect(storage.urlCalls, 2);
      cache.clear();
    },
  );

  testWidgets('populated gallery exposes unique AppBar and FAB upload keys', (
    tester,
  ) async {
    final metadata = _Metadata([_photo(_id1, DateTime.utc(2026, 12, 1))]);
    await tester.pumpWidget(
      _app(ProgressPhotoHistoryPage(repositories: _repositories(metadata))),
    );
    await tester.pumpAndSettle();

    final appBarAdd = find.byKey(const Key('progress_photo_history_add'));
    final fabAdd = find.byKey(const Key('progress_photo_history_add_fab'));
    expect(appBarAdd, findsOneWidget);
    expect(fabAdd, findsOneWidget);

    await tester.tap(fabAdd);
    await tester.pumpAndSettle();
    expect(find.text('Add progress photo'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(appBarAdd);
    await tester.pumpAndSettle();
    expect(find.text('Add progress photo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'gallery repository replacement clears cache and ignores stale response',
    (tester) async {
      final gate = Completer<ProgressPhotoResult<ProgressPhotoPage>>();
      final oldMetadata = _Metadata([
        _photo(_id1, DateTime.utc(2026, 12, 1), note: 'old repo photo'),
      ])..firstPageGate = gate;
      final oldStorage = _Storage()..nextUrl = 'https://private.invalid/old';
      final oldRepositories = ProgressPhotoRepositories(
        metadata: oldMetadata,
        storage: oldStorage,
        authenticatedUserId: () => _owner,
      );

      final newMetadata = _Metadata([
        _photo(_id2, DateTime.utc(2026, 12, 2), note: 'new repo photo'),
      ]);
      final newStorage = _Storage()..nextUrl = 'https://private.invalid/new';
      final newRepositories = ProgressPhotoRepositories(
        metadata: newMetadata,
        storage: newStorage,
        authenticatedUserId: () => _owner,
      );

      await tester.pumpWidget(
        _app(ProgressPhotoHistoryPage(repositories: oldRepositories)),
      );
      await tester.pump();
      expect(oldMetadata.pageCalls, 1);

      await tester.pumpWidget(
        _app(ProgressPhotoHistoryPage(repositories: newRepositories)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey(_id2)), findsOneWidget);
      expect(newStorage.urlCalls, greaterThanOrEqualTo(1));

      gate.complete(
        ProgressPhotoSuccess(
          ProgressPhotoPage(
            photos: [oldMetadata.photos.single],
            hasMore: false,
            nextDate: null,
            nextId: null,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey(_id1)), findsNothing);
      expect(find.byKey(const ValueKey(_id2)), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('disposing gallery during signed URL load does not throw', (
    tester,
  ) async {
    final storage = _Storage()
      ..urlGate = Completer<ProgressPhotoStorageResult<String>>();
    final repositories = ProgressPhotoRepositories(
      metadata: _Metadata([_photo(_id1, DateTime.utc(2026, 12, 1))]),
      storage: storage,
      authenticatedUserId: () => _owner,
    );
    await tester.pumpWidget(
      _app(ProgressPhotoHistoryPage(repositories: repositories)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.pumpWidget(const SizedBox.shrink());
    storage.urlGate!.complete(
      const ProgressPhotoStorageSuccess('https://private.invalid/late'),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'comparison returns mutation result and retries failed initial image URL',
    (tester) async {
      final metadata = _Metadata([
        _photo(_id1, DateTime.utc(2026, 12, 1)),
        _photo(_id2, DateTime.utc(2026, 12, 2)),
      ])..deleteSucceeds = true;
      final storage = _Storage()
        ..urlResponse = const ProgressPhotoStorageFailure(
          ProgressPhotoFailureKind.storageFailure,
        );
      final repositories = ProgressPhotoRepositories(
        metadata: metadata,
        storage: storage,
        authenticatedUserId: () => _owner,
      );
      bool? poppedChanged;

      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  poppedChanged = await Navigator.of(context).push<bool>(
                    MaterialPageRoute<bool>(
                      builder: (_) => ProgressPhotoComparisonPage(
                        repositories: repositories,
                      ),
                    ),
                  );
                },
                child: const Text('Open compare'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open compare'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(poppedChanged, isFalse);

      await tester.tap(find.text('Open compare'));
      await tester.pumpAndSettle();
      await _chooseComparisonPhoto(tester, _id1, 'Use as earlier');
      await _chooseComparisonPhoto(tester, _id2, 'Use as later');
      final initialCalls = storage.urlCalls;
      expect(find.text('Retry image'), findsNWidgets(2));
      await tester.tap(find.text('Retry image').first);
      await tester.pumpAndSettle();
      expect(storage.urlCalls, greaterThan(initialCalls));

      final comparisonScrollable = _scrollViewScrollable(
        find.byKey(const Key('progress_photo_comparison_scroll')),
      );
      final row = find.byKey(const Key('comparison_timeline_$_id2'));
      final detailsButton = find.descendant(
        of: row,
        matching: find.byTooltip('View photo details'),
      );
      if (detailsButton.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          row,
          150,
          scrollable: comparisonScrollable,
        );
      }
      await tester.ensureVisible(detailsButton);
      await tester.pumpAndSettle();
      await tester.tap(detailsButton);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Photo actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(poppedChanged, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'detail page gates Retry on failure kind rather than message text',
    (tester) async {
      final metadata = _Metadata([])
        ..getResponse = const ProgressPhotoFailure(
          ProgressPhotoFailureKind.invalidData,
        );
      final repositories = _repositories(metadata);
      await tester.pumpWidget(
        _app(
          ProgressPhotoDetailPage(
            photoId: _id1,
            repositories: repositories,
            urlCache: ProgressPhotoUrlCache(
              storage: repositories.storage,
              currentOwnerId: () => _owner,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Retry to load them.'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);

      metadata.getResponse = const ProgressPhotoFailure(
        ProgressPhotoFailureKind.unavailable,
      );
      await tester.pumpWidget(
        _app(
          ProgressPhotoDetailPage(
            key: const ValueKey('retryable-detail'),
            photoId: _id1,
            repositories: repositories,
            urlCache: ProgressPhotoUrlCache(
              storage: repositories.storage,
              currentOwnerId: () => _owner,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);

      metadata.getResponse = const ProgressPhotoFailure(
        ProgressPhotoFailureKind.permissionDenied,
      );
      await tester.pumpWidget(
        _app(
          ProgressPhotoDetailPage(
            key: const ValueKey('denied-detail'),
            photoId: _id1,
            repositories: repositories,
            urlCache: ProgressPhotoUrlCache(
              storage: repositories.storage,
              currentOwnerId: () => _owner,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('This photo is unavailable for the current account.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsNothing);
    },
  );

  testWidgets(
    'disposing detail page during pending metadata load does not throw',
    (tester) async {
      final gate = Completer<ProgressPhotoResult<ProgressPhoto?>>();
      final metadata = _Metadata([])..getGate = gate;
      final repositories = _repositories(metadata);
      await tester.pumpWidget(
        _app(
          ProgressPhotoDetailPage(
            photoId: _id1,
            repositories: repositories,
            urlCache: ProgressPhotoUrlCache(
              storage: repositories.storage,
              currentOwnerId: () => _owner,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      gate.complete(
        ProgressPhotoSuccess(_photo(_id1, DateTime.utc(2026, 12, 1))),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ProgressPhotoSection notifies only when gallery mutates photos',
    (tester) async {
      final metadata = _Metadata([
        _photo(_id1, DateTime.utc(2026, 12, 1)),
        _photo(_id2, DateTime.utc(2026, 12, 2)),
      ])..deleteSucceeds = true;
      final repositories = _repositories(metadata);
      var notifications = 0;

      await tester.pumpWidget(
        _app(
          Scaffold(
            body: ProgressPhotoSection(
              repositories: repositories,
              onPhotosChanged: () => notifications++,
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('progress_photo_view_all')));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(notifications, 0);

      await tester.tap(find.byKey(const Key('progress_photo_view_all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey(_id2)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Photo actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(notifications, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'compact section distinguishes loading, empty, error, and populated states',
    (tester) async {
      final gate = Completer<ProgressPhotoResult<ProgressPhotoPage>>();
      final metadata = _Metadata([])..firstPageGate = gate;
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: ProgressPhotoSection(
                  repositories: _repositories(metadata),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('progress_photo_section_loading')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('progress_photo_compare')), findsNothing);

      gate.complete(
        ProgressPhotoSuccess(
          ProgressPhotoPage(
            photos: [],
            hasMore: false,
            nextDate: null,
            nextId: null,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('progress_photo_section_empty')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('progress_photo_section_error')),
        findsNothing,
      );
      expect(find.byKey(const Key('progress_photo_compare')), findsNothing);

      // Unavailable state is distinct from empty and supports >=48x48 Retry.
      metadata.failure = true;
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.dark,
            home: Scaffold(
              body: SingleChildScrollView(
                child: ProgressPhotoSection(
                  key: const ValueKey('error_section'),
                  repositories: _repositories(metadata),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('progress_photo_section_error')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('progress_photo_section_empty')),
        findsNothing,
      );
      final retryFinder = find.byKey(const Key('progress_photo_section_retry'));
      expect(retryFinder, findsOneWidget);
      expect(tester.getSize(retryFinder).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(retryFinder).width, greaterThanOrEqualTo(48));

      // Populated with 2 photos on same date keeps Compare hidden.
      metadata
        ..failure = false
        ..photos.addAll([
          _photo(_id1, DateTime.utc(2026, 12, 1)),
          _photo(_id2, DateTime.utc(2026, 12, 1)),
        ]);
      await tester.tap(retryFinder);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('progress_photo_section_thumbnails')),
        findsOneWidget,
      );
      expect(find.textContaining('2 photos · Latest '), findsOneWidget);
      expect(find.byKey(const Key('progress_photo_compare')), findsNothing);

      // Adding a distinct capture date shows Compare and meets 48x48 target.
      metadata.photos.add(_photo(_id3, DateTime.utc(2026, 12, 3)));
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: ProgressPhotoSection(
                  key: const ValueKey('populated_compare_section'),
                  repositories: _repositories(metadata),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final compareFinder = find.byKey(const Key('progress_photo_compare'));
      expect(compareFinder, findsOneWidget);
      expect(tester.getSize(compareFinder).height, greaterThanOrEqualTo(48));
      expect(
        tester.getSize(find.byKey(const Key('progress_photo_add'))).height,
        greaterThanOrEqualTo(48),
      );
      expect(
        tester.getSize(find.byKey(const Key('progress_photo_view_all'))).height,
        greaterThanOrEqualTo(48),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'section thumbnails and gallery tiles use bounded ResizeImagePolicy.fit decoding',
    (tester) async {
      final storage = _Storage()..nextUrl = 'https://private.invalid/decode';
      final repositories = ProgressPhotoRepositories(
        metadata: _Metadata([
          _photo(_id1, DateTime.utc(2026, 12, 1)),
          _photo(_id2, DateTime.utc(2026, 12, 2)),
        ]),
        storage: storage,
        authenticatedUserId: () => _owner,
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ProgressPhotoSection(repositories: repositories),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      final sectionImages = tester.widgetList<Image>(find.byType(Image));
      expect(sectionImages, isNotEmpty);
      for (final img in sectionImages) {
        final provider = img.image;
        expect(provider, isA<ResizeImage>());
        final resized = provider as ResizeImage;
        expect(resized.policy, ResizeImagePolicy.fit);
        expect(resized.width, isNotNull);
        expect(resized.height, isNotNull);
        expect(resized.width!, lessThanOrEqualTo(512));
        expect(resized.height!, lessThanOrEqualTo(512));
      }

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: ProgressPhotoHistoryPage(repositories: repositories),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      final galleryImages = tester.widgetList<Image>(find.byType(Image));
      expect(galleryImages, isNotEmpty);
      for (final img in galleryImages) {
        final provider = img.image;
        expect(provider, isA<ResizeImage>());
        final resized = provider as ResizeImage;
        expect(resized.policy, ResizeImagePolicy.fit);
        expect(resized.width, isNotNull);
        expect(resized.height, isNotNull);
        expect(resized.width!, lessThanOrEqualTo(1024));
        expect(resized.height!, lessThanOrEqualTo(1024));
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'gallery adapts AppBar and grid across 320px, 360px, and 840px in light/dark themes and text scales',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      final metadata = _Metadata([
        _photo(_id1, DateTime.utc(2026, 12, 1)),
        _photo(_id2, DateTime.utc(2026, 12, 2)),
      ]);
      final repositories = ProgressPhotoRepositories(
        metadata: metadata,
        storage: _Storage()
          ..urlResponse = const ProgressPhotoStorageFailure(
            ProgressPhotoFailureKind.storageFailure,
          ),
        authenticatedUserId: () => _owner,
      );

      for (final width in [320.0, 360.0, 840.0]) {
        tester.view.physicalSize = Size(width, 900);
        for (final scale in [1.0, 1.5, 2.0]) {
          for (final theme in [AppTheme.light, AppTheme.dark]) {
            await tester.pumpWidget(
              _reducedMotionApp(
                MaterialApp(
                  theme: theme,
                  home: MediaQuery(
                    data: MediaQueryData(
                      size: Size(width, 900),
                      textScaler: TextScaler.linear(scale),
                    ),
                    child: ProgressPhotoHistoryPage(repositories: repositories),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            if (width < 520) {
              expect(
                find.byKey(const Key('progress_photo_history_more')),
                findsOneWidget,
              );
              expect(
                find.byKey(const Key('progress_photo_history_add')),
                findsOneWidget,
              );
            } else {
              expect(
                find.byKey(const Key('progress_photo_history_more')),
                findsNothing,
              );
              expect(
                find.byKey(const Key('progress_photo_history_compare')),
                findsOneWidget,
              );
            }
            expect(
              find.byKey(const Key('progress_photo_history_add_fab')),
              findsOneWidget,
            );
            expect(tester.takeException(), isNull);
          }
        }
      }

      // Empty gallery renders accessible Add action.
      tester.view.physicalSize = const Size(320, 800);
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: ProgressPhotoHistoryPage(
              repositories: _repositories(_Metadata([])),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final emptyAdd = find.byKey(
        const Key('progress_photo_history_empty_add'),
      );
      expect(emptyAdd, findsOneWidget);
      expect(tester.getSize(emptyAdd).height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'comparison and detail stay readable at 320px with 2.0x text scaling, light/dark themes, and exposed selected semantics',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      final photos = [
        _photo(_id1, DateTime.utc(2026, 12, 1), note: 'first note'),
        _photo(_id2, DateTime.utc(2026, 12, 4), note: 'second note'),
      ];
      final repositories = ProgressPhotoRepositories(
        metadata: _Metadata(photos),
        storage: _Storage()
          ..urlResponse = const ProgressPhotoStorageFailure(
            ProgressPhotoFailureKind.storageFailure,
          ),
        authenticatedUserId: () => _owner,
      );

      for (final scale in [1.0, 1.5, 2.0]) {
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                home: MediaQuery(
                  data: MediaQueryData(
                    size: const Size(320, 900),
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: ProgressPhotoComparisonPage(
                    repositories: repositories,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      }

      await _chooseComparisonPhoto(tester, _id1, 'Use as earlier');
      await _chooseComparisonPhoto(tester, _id2, 'Use as later');
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.selected == true,
        ),
        findsWidgets,
      );
      expect(find.text('Retry image'), findsNWidgets(2));
      expect(
        tester
            .getSize(
              find
                  .ancestor(
                    of: find.text('Retry image').first,
                    matching: find.byWidgetPredicate(
                      (widget) => widget is TextButton,
                    ),
                  )
                  .first,
            )
            .height,
        greaterThanOrEqualTo(48),
      );
      expect(tester.takeException(), isNull);

      for (final scale in [1.0, 1.5, 2.0]) {
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                home: MediaQuery(
                  data: MediaQueryData(
                    size: const Size(320, 900),
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: ProgressPhotoDetailPage(
                    photoId: _id2,
                    repositories: repositories,
                    urlCache: ProgressPhotoUrlCache(
                      storage: repositories.storage,
                      currentOwnerId: () => _owner,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Retry'), findsOneWidget);
          expect(
            tester
                .getSize(
                  find
                      .ancestor(
                        of: find.text('Retry'),
                        matching: find.byWidgetPredicate(
                          (widget) => widget is TextButton,
                        ),
                      )
                      .first,
                )
                .height,
            greaterThanOrEqualTo(48),
          );
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets(
    'photo section, gallery, comparison, and detail recover cleanly when repositories throw Errors',
    (tester) async {
      final metadata = _Metadata([
        _photo(_id1, DateTime.utc(2026, 12, 1)),
        _photo(_id2, DateTime.utc(2026, 12, 2)),
      ])..pageThrow = StateError('page error');
      final repositories = _repositories(metadata);

      await tester.pumpWidget(
        _app(
          Scaffold(
            body: SingleChildScrollView(
              child: ProgressPhotoSection(repositories: repositories),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('progress_photo_section_error')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('progress_photo_section_loading')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        _app(ProgressPhotoHistoryPage(repositories: repositories)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      expect(tester.takeException(), isNull);

      metadata
        ..pageThrow = null
        ..getThrow = StateError('get error');
      await tester.pumpWidget(
        _app(ProgressPhotoComparisonPage(repositories: repositories)),
      );
      await tester.pumpAndSettle();
      await _chooseComparisonPhoto(tester, _id1, 'Use as earlier');
      expect(tester.takeException(), isNull);

      // Verify _selectingPhotoId reset after StateError so a subsequent selection succeeds.
      metadata.getThrow = null;
      await _chooseComparisonPhoto(tester, _id2, 'Use as later');
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.selected == true,
        ),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);

      metadata.getThrow = StateError('detail error');
      await tester.pumpWidget(
        _app(
          ProgressPhotoDetailPage(
            photoId: _id1,
            repositories: repositories,
            urlCache: ProgressPhotoUrlCache(
              storage: repositories.storage,
              currentOwnerId: () => _owner,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'edit photo dialog clamps captureDate into local DatePicker bounds',
    (tester) async {
      final now = DateTime.now();
      for (final boundaryDate in [
        DateTime.utc(1899, 12, 31),
        DateTime.utc(now.year, now.month, now.day),
      ]) {
        final photo = _photo(_id1, boundaryDate);
        final metadata = _Metadata([photo]);
        final repositories = _repositories(metadata);
        final expectedLabel =
            '${boundaryDate.year.toString().padLeft(4, '0')}-'
            '${boundaryDate.month.toString().padLeft(2, '0')}-'
            '${boundaryDate.day.toString().padLeft(2, '0')}';

        await tester.pumpWidget(
          _app(
            ProgressPhotoDetailPage(
              key: ValueKey('edit-${boundaryDate.toIso8601String()}'),
              photoId: _id1,
              repositories: repositories,
              urlCache: ProgressPhotoUrlCache(
                storage: repositories.storage,
                currentOwnerId: () => _owner,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Photo actions'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit details'));
        await tester.pumpAndSettle();

        await tester.tap(find.text(expectedLabel));
        await tester.pumpAndSettle();
        expect(find.byType(DatePickerDialog), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Cancel').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel').last);
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'detail page keeps photo visible on same-owner auth events while loading and after load',
    (tester) async {
      final session = _Session();
      addTearDown(session.dispose);
      final gate = Completer<ProgressPhotoResult<ProgressPhoto?>>();
      final photo = _photo(_id1, DateTime.utc(2026, 12, 2), note: 'kept note');
      final metadata = _Metadata([photo])
        ..ownerId = () => session.userId
        ..getGate = gate;
      final storage = _Storage();
      final repositories = ProgressPhotoRepositories(
        metadata: metadata,
        storage: storage,
        authenticatedUserId: () => session.userId,
        authenticatedUserChanges: session.changes.stream,
      );
      await tester.pumpWidget(
        _app(
          ProgressPhotoDetailPage(
            photoId: _id1,
            repositories: repositories,
            urlCache: ProgressPhotoUrlCache(
              storage: storage,
              currentOwnerId: () => session.userId,
            ),
          ),
        ),
      );

      // Same-owner event (exact and uppercase) during metadata load keeps load alive.
      session.changeOwner(_owner);
      session.changeOwner(_owner.toUpperCase());
      await tester.pump();

      gate.complete(ProgressPhotoSuccess(photo));
      await tester.pumpAndSettle();

      expect(
        find.text('This photo is unavailable for the current account.'),
        findsNothing,
      );
      expect(find.text('Photo details'), findsOneWidget);
      final detailList = find.descendant(
        of: find.byType(ProgressPhotoDetailPage),
        matching: find.byType(ListView),
      );
      final noteFinder = find.descendant(
        of: detailList,
        matching: find.text('kept note'),
      );
      await tester.scrollUntilVisible(
        noteFinder,
        100,
        scrollable: _scrollViewScrollable(detailList),
      );
      expect(noteFinder, findsOneWidget);

      // Same-owner events after load (exact and uppercase) do not clear photo.
      session.changeOwner(_owner);
      session.changeOwner(_owner.toUpperCase());
      await tester.pumpAndSettle();
      expect(
        find.text('This photo is unavailable for the current account.'),
        findsNothing,
      );
      expect(noteFinder, findsOneWidget);
      // Signed URL was loaded and refreshed once after test-network image failure.
      expect(storage.urlCalls, greaterThanOrEqualTo(1));
    },
  );

  testWidgets(
    'detail page clears photo on genuine switch or sign-out and rejects stale metadata',
    (tester) async {
      final session = _Session();
      addTearDown(session.dispose);
      final gate = Completer<ProgressPhotoResult<ProgressPhoto?>>();
      final oldPhoto = _photo(
        _id1,
        DateTime.utc(2026, 12, 1),
        note: 'old owner private',
      );
      final metadata = _Metadata([oldPhoto])
        ..ownerId = () => session.userId
        ..getGate = gate;
      final storage = _Storage();
      final cache = ProgressPhotoUrlCache(
        storage: storage,
        currentOwnerId: () => session.userId,
      );
      await tester.pumpWidget(
        _app(
          ProgressPhotoDetailPage(
            photoId: _id1,
            repositories: ProgressPhotoRepositories(
              metadata: metadata,
              storage: storage,
              authenticatedUserId: () => session.userId,
              authenticatedUserChanges: session.changes.stream,
            ),
            urlCache: cache,
          ),
        ),
      );

      // Genuine switch before metadata resolves clears and rejects stale result.
      session.changeOwner(_other);
      await tester.pump();
      gate.complete(ProgressPhotoSuccess(oldPhoto));
      await tester.pumpAndSettle();
      expect(
        find.text('This photo is unavailable for the current account.'),
        findsOneWidget,
      );
      expect(find.text('old owner private'), findsNothing);

      // Sign-out clears an already-loaded photo.
      session.changeOwner(_owner);
      await tester.pumpWidget(
        _app(
          ProgressPhotoDetailPage(
            key: const ValueKey('sign-out-detail'),
            photoId: _id1,
            repositories: ProgressPhotoRepositories(
              metadata: metadata,
              storage: storage,
              authenticatedUserId: () => session.userId,
              authenticatedUserChanges: session.changes.stream,
            ),
            urlCache: cache,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('This photo is unavailable for the current account.'),
        findsNothing,
      );

      session.signOut();
      await tester.pumpAndSettle();
      expect(
        find.text('This photo is unavailable for the current account.'),
        findsOneWidget,
      );
      expect(find.text('old owner private'), findsNothing);
    },
  );

  testWidgets(
    'opening detail from history and comparison survives same-owner auth event',
    (tester) async {
      final session = _Session();
      addTearDown(session.dispose);
      final photos = [
        _photo(_id1, DateTime.utc(2026, 12, 1), note: 'earlier note'),
        _photo(_id2, DateTime.utc(2026, 12, 2), note: 'newest note'),
      ];
      final metadata = _Metadata(photos)..ownerId = () => session.userId;
      final storage = _Storage();
      final repositories = ProgressPhotoRepositories(
        metadata: metadata,
        storage: storage,
        authenticatedUserId: () => session.userId,
        authenticatedUserChanges: session.changes.stream,
      );

      await tester.pumpWidget(
        _app(ProgressPhotoHistoryPage(repositories: repositories)),
      );
      await tester.pumpAndSettle();

      // Open from History and emit same-owner event (simulating initialSession/tokenRefresh).
      await tester.tap(find.byKey(const ValueKey(_id2)));
      await tester.pump();
      session.changeOwner(_owner.toUpperCase());
      await tester.pumpAndSettle();
      expect(find.text('Photo details'), findsOneWidget);
      expect(
        find.text('This photo is unavailable for the current account.'),
        findsNothing,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Open from Comparison and emit same-owner event.
      await tester.tap(find.byKey(const Key('progress_photo_history_compare')));
      await tester.pumpAndSettle();
      final comparisonScrollable = _scrollViewScrollable(
        find.byKey(const Key('progress_photo_comparison_scroll')),
      );
      final row = find.byKey(const Key('comparison_timeline_$_id2'));
      final detailsButton = find.descendant(
        of: row,
        matching: find.byTooltip('View photo details'),
      );
      if (detailsButton.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          row,
          150,
          scrollable: comparisonScrollable,
        );
      }
      await tester.ensureVisible(detailsButton);
      await tester.pumpAndSettle();
      await tester.tap(detailsButton);
      await tester.pump();
      session.changeOwner(_owner);
      await tester.pumpAndSettle();
      expect(find.text('Photo details'), findsOneWidget);
      expect(
        find.text('This photo is unavailable for the current account.'),
        findsNothing,
      );
    },
  );
}

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Widget _app(Widget child) => _reducedMotionApp(MaterialApp(home: child));

ProgressPhotoRepositories _repositories(_Metadata metadata) =>
    ProgressPhotoRepositories(
      metadata: metadata,
      storage: _Storage(),
      authenticatedUserId: () => _owner,
    );

ProgressPhoto _photo(
  String id,
  DateTime date, {
  String owner = _owner,
  String? note,
}) => ProgressPhoto(
  id: id,
  ownerUserId: owner,
  storageObjectPath: '$owner/$id.jpg',
  captureDate: date,
  createdAt: DateTime.utc(2026, 12, 3),
  updatedAt: DateTime.utc(2026, 12, 3),
  mimeType: 'image/jpeg',
  fileSizeBytes: 300,
  imageWidth: 800,
  imageHeight: 600,
  note: note ?? (date.day == 2 ? 'newest note' : null),
);

class _Session {
  String? userId = _owner;
  final changes = StreamController<String?>.broadcast();
  void changeOwner(String id) {
    userId = id;
    changes.add(id);
  }

  void signOut() {
    userId = null;
    changes.add(null);
  }

  void dispose() => changes.close();
}

class _Metadata implements ProgressPhotoRepository {
  _Metadata(this.photos);
  final List<ProgressPhoto> photos;
  bool failure = false;
  bool deleteSucceeds = false;
  Object? pageThrow;
  Object? getThrow;
  int pageCalls = 0;
  ProgressPhotoFilter? lastFilter;
  String? Function() ownerId = () => _owner;
  Completer<ProgressPhotoResult<ProgressPhotoPage>>? firstPageGate;
  Completer<ProgressPhotoResult<ProgressPhotoPage>>? olderPageGate;
  Completer<ProgressPhotoResult<ProgressPhoto?>>? getGate;
  ProgressPhotoResult<ProgressPhoto?>? getResponse;
  @override
  Future<ProgressPhotoResult<ProgressPhotoPage>> page(
    ProgressPhotoFilter filter,
  ) async {
    pageCalls++;
    lastFilter = filter;
    if (pageThrow != null) throw pageThrow!;
    if (filter.beforeDate == null && firstPageGate != null) {
      final gate = firstPageGate!;
      firstPageGate = null;
      return gate.future;
    }
    if (filter.beforeDate != null && olderPageGate != null) {
      return olderPageGate!.future;
    }
    if (failure) {
      return const ProgressPhotoFailure(ProgressPhotoFailureKind.unavailable);
    }
    final rows =
        photos.where((photo) => photo.ownerUserId == ownerId()).toList()
          ..sort((a, b) {
            final date = b.captureDate.compareTo(a.captureDate);
            return date != 0 ? date : b.id.compareTo(a.id);
          });
    final filtered = rows
        .where(
          (photo) =>
              filter.beforeDate == null ||
              photo.captureDate.isBefore(filter.beforeDate!) ||
              (photo.captureDate == filter.beforeDate &&
                  photo.id.compareTo(filter.beforeId!) < 0),
        )
        .where(
          (photo) =>
              (filter.from == null ||
                  !photo.captureDate.isBefore(filter.from!)) &&
              (filter.through == null ||
                  !photo.captureDate.isAfter(filter.through!)),
        )
        .take(filter.limit)
        .toList();
    final last = filtered.isEmpty ? null : filtered.last;
    final hasMore = filtered.length == filter.limit;
    return ProgressPhotoSuccess(
      ProgressPhotoPage(
        photos: filtered,
        hasMore: hasMore,
        nextDate: hasMore ? last?.captureDate : null,
        nextId: hasMore ? last?.id : null,
      ),
    );
  }

  @override
  Future<ProgressPhotoResult<ProgressPhoto?>> get(String id) async {
    if (getThrow != null) throw getThrow!;
    final gate = getGate;
    if (gate != null) {
      getGate = null;
      return gate.future;
    }
    final response = getResponse;
    if (response != null) return response;
    return ProgressPhotoSuccess(
      photos.where((photo) => photo.id == id).firstOrNull,
    );
  }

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
  }) async {
    if (!deleteSucceeds) {
      return const ProgressPhotoFailure(ProgressPhotoFailureKind.unavailable);
    }
    photos.removeWhere((photo) => photo.id == id);
    return const ProgressPhotoSuccess(null);
  }
}

class _Storage implements ProgressPhotoStorageRepository {
  int urlCalls = 0;
  Completer<ProgressPhotoStorageResult<String>>? urlGate;
  String nextUrl = 'https://private.invalid/image';
  ProgressPhotoStorageResult<String>? urlResponse;
  @override
  Future<ProgressPhotoStorageResult<String>> signedViewUrl(
    ProgressPhoto photo, {
    Duration lifetime = const Duration(minutes: 10),
  }) {
    urlCalls++;
    return urlGate?.future ??
        Future.value(urlResponse ?? ProgressPhotoStorageSuccess(nextUrl));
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

Finder _scrollViewScrollable(Finder scrollView) => find.descendant(
  of: scrollView,
  matching: find.ancestor(
    of: find.descendant(of: scrollView, matching: find.byType(Viewport)),
    matching: find.byType(Scrollable),
  ),
);

Future<void> _chooseComparisonPhoto(
  WidgetTester tester,
  String id,
  String action, {
  bool waitForResult = true,
}) async {
  final comparisonScrollable = _scrollViewScrollable(
    find.byKey(const Key('progress_photo_comparison_scroll')),
  );
  final row = find.byKey(Key('comparison_timeline_$id'));
  final menu = find.descendant(
    of: row,
    matching: find.byWidgetPredicate((widget) => widget is PopupMenuButton),
  );
  if (menu.evaluate().isEmpty) {
    await tester.scrollUntilVisible(row, 150, scrollable: comparisonScrollable);
  }
  await tester.ensureVisible(menu);
  await tester.pumpAndSettle();
  await tester.tap(menu);
  await tester.pumpAndSettle();
  final actionItem = find.text(action);
  await tester.ensureVisible(actionItem);
  await tester.pump();
  await tester.tap(actionItem);
  await tester.pump();
  if (waitForResult) await tester.pumpAndSettle();
}
