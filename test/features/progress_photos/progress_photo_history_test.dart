import 'dart:async';
import 'dart:typed_data';

import 'package:fittrack/features/progress_photos/domain/progress_photo.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo_repository.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_detail_page.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_history_page.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_section.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_url_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _other = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const _id1 = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
const _id2 = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';

void main() {
  testWidgets('Progress photo entry opens full history without another tab', (
    tester,
  ) async {
    final repositories = _repositories(_Metadata([]));
    await tester.pumpWidget(
      _app(Scaffold(body: ProgressPhotoSection(repositories: repositories))),
    );
    await tester.tap(find.byKey(const Key('progress_photo_view_all')));
    await tester.pumpAndSettle();
    expect(find.text('Progress photo history'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('progress_photo_view_all')), findsOneWidget);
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
    await tester.tap(find.byKey(const ValueKey(_id2)));
    await tester.pumpAndSettle();
    expect(find.text('Photo details'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('newest note'), 100);
    expect(find.text('newest note'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Progress photo history'), findsOneWidget);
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
        MaterialApp(
          theme: ThemeData(
            colorSchemeSeed: Colors.teal,
            brightness: brightness,
          ),
          home: ProgressPhotoHistoryPage(
            repositories: _repositories(_Metadata([])),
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
}

Widget _app(Widget child) => MaterialApp(home: child);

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
  String userId = _owner;
  final changes = StreamController<String?>.broadcast();
  void changeOwner(String id) {
    userId = id;
    changes.add(id);
  }

  void dispose() => changes.close();
}

class _Metadata implements ProgressPhotoRepository {
  _Metadata(this.photos);
  final List<ProgressPhoto> photos;
  bool failure = false;
  int pageCalls = 0;
  ProgressPhotoFilter? lastFilter;
  String? Function() ownerId = () => _owner;
  Completer<ProgressPhotoResult<ProgressPhotoPage>>? olderPageGate;
  @override
  Future<ProgressPhotoResult<ProgressPhotoPage>> page(
    ProgressPhotoFilter filter,
  ) async {
    pageCalls++;
    lastFilter = filter;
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
  Future<ProgressPhotoResult<ProgressPhoto?>> get(String id) async =>
      ProgressPhotoSuccess(photos.where((photo) => photo.id == id).firstOrNull);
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
  int urlCalls = 0;
  Completer<ProgressPhotoStorageResult<String>>? urlGate;
  String nextUrl = 'https://private.invalid/image';
  @override
  Future<ProgressPhotoStorageResult<String>> signedViewUrl(
    ProgressPhoto photo, {
    Duration lifetime = const Duration(minutes: 10),
  }) {
    urlCalls++;
    return urlGate?.future ??
        Future.value(ProgressPhotoStorageSuccess(nextUrl));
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
