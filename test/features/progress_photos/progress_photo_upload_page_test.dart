import 'dart:async';
import 'dart:typed_data';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo_repository.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_detail_page.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_picker.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_history_page.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_upload_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image_lib;

const _owner = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const _otherOwner = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
const _otherId = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';

void main() {
  testWidgets('picker cancellation is silent', (tester) async {
    await tester.pumpWidget(_app(_Picker(const ProgressPhotoPickCancelled())));
    await _showAction(tester, 'progress_photo_choose');
    await tester.tap(find.byKey(const Key('progress_photo_choose')));
    await tester.pumpAndSettle();
    expect(find.textContaining('access'), findsNothing);
    expect(find.text('No image selected'), findsOneWidget);
  });

  testWidgets('permission denial gives safe recovery guidance', (tester) async {
    await tester.pumpWidget(
      _app(_Picker(const ProgressPhotoPickDenied(permanentlyDenied: true))),
    );
    await _showAction(tester, 'progress_photo_choose');
    await tester.tap(find.byKey(const Key('progress_photo_choose')));
    await tester.pumpAndSettle();
    expect(find.textContaining('device settings'), findsOneWidget);
  });

  testWidgets('unsupported type is rejected before upload', (tester) async {
    await tester.pumpWidget(
      _app(_Picker(const ProgressPhotoPicked(_Image('bad.gif')))),
    );
    await _showAction(tester, 'progress_photo_choose');
    await tester.tap(find.byKey(const Key('progress_photo_choose')));
    await tester.pumpAndSettle();
    await _showAction(tester, 'progress_photo_upload');
    expect(find.text('Choose a JPEG, PNG, or WebP image.'), findsOneWidget);
    expect(find.byKey(const Key('progress_photo_upload')), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('progress_photo_upload')))
          .onPressed,
      isNull,
    );
  });

  testWidgets('valid image uses lifecycle and reports success', (tester) async {
    final repository = _Repository();
    await tester.pumpWidget(
      _app(
        _Picker(const ProgressPhotoPicked(_Image('progress.jpg'))),
        repository: repository,
      ),
    );
    await _showAction(tester, 'progress_photo_choose');
    await tester.tap(find.byKey(const Key('progress_photo_choose')));
    await tester.pumpAndSettle();
    await _showAction(tester, 'progress_photo_upload');
    await tester.tap(find.byKey(const Key('progress_photo_upload')));
    await tester.pumpAndSettle();
    expect(repository.created, 1);
    expect(find.text('Photo uploaded successfully'), findsOneWidget);
  });

  testWidgets('upload remains loading and duplicate submissions run once', (
    tester,
  ) async {
    final gate = Completer<ProgressPhotoStorageResult<void>>();
    final repository = _Repository();
    final storage = _Storage(uploadGate: gate);
    await tester.pumpWidget(
      _app(
        _Picker(const ProgressPhotoPicked(_Image('progress.jpg'))),
        repository: repository,
        storage: storage,
      ),
    );
    await _showAction(tester, 'progress_photo_choose');
    await tester.tap(find.byKey(const Key('progress_photo_choose')));
    await tester.pumpAndSettle();
    await _showAction(tester, 'progress_photo_upload');
    await tester.tap(find.byKey(const Key('progress_photo_upload')));
    await tester.pump();
    await tester.pump();
    expect(repository.created, 1);
    expect(storage.uploadCalls, 1);
    expect(find.text('Uploading securely…'), findsOneWidget);
    expect(find.text('Photo uploaded successfully'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('progress_photo_upload')))
          .onPressed,
      isNull,
    );
    await tester.tap(
      find.byKey(const Key('progress_photo_upload')),
      warnIfMissed: false,
    );
    expect(repository.created, 1);
    gate.complete(const ProgressPhotoStorageSuccess(null));
    await tester.pumpAndSettle();
    expect(find.text('Photo uploaded successfully'), findsOneWidget);
    expect(storage.uploadCalls, 1);
  });

  testWidgets('compensated upload failure is distinct from partial recovery', (
    tester,
  ) async {
    final repository = _Repository();
    await tester.pumpWidget(
      _app(
        _Picker(const ProgressPhotoPicked(_Image('progress.jpg'))),
        repository: repository,
        storage: _Storage(uploadFails: true),
      ),
    );
    await _showAction(tester, 'progress_photo_choose');
    await tester.tap(find.byKey(const Key('progress_photo_choose')));
    await tester.pumpAndSettle();
    await _showAction(tester, 'progress_photo_upload');
    await tester.tap(find.byKey(const Key('progress_photo_upload')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('temporary metadata was removed'),
      findsOneWidget,
    );
    expect(find.textContaining('needs recovery'), findsNothing);
    await _showAction(tester, 'progress_photo_upload');
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('progress_photo_upload')))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('account change during upload clears old selection and result', (
    tester,
  ) async {
    final session = _PhotoSession();
    final gate = Completer<ProgressPhotoStorageResult<void>>();
    final repository = _Repository(session: session);
    final storage = _Storage(uploadGate: gate);
    await tester.pumpWidget(
      _app(
        _Picker(const ProgressPhotoPicked(_Image('progress.jpg'))),
        repository: repository,
        storage: storage,
        session: session,
      ),
    );
    await _showAction(tester, 'progress_photo_choose');
    await tester.tap(find.byKey(const Key('progress_photo_choose')));
    await tester.pumpAndSettle();
    await _showAction(tester, 'progress_photo_upload');
    await tester.tap(find.byKey(const Key('progress_photo_upload')));
    await tester.pump();
    await tester.pump();
    session.userId = _otherOwner;
    gate.complete(const ProgressPhotoStorageSuccess(null));
    await tester.pumpAndSettle();
    expect(find.text('Photo uploaded successfully'), findsNothing);
    expect(find.text('No image selected'), findsOneWidget);
    expect(find.textContaining('account changed'), findsOneWidget);
  });

  testWidgets('successful deletion removes object and visible metadata row', (
    tester,
  ) async {
    final session = _PhotoSession();
    final row = _photo(_owner, _id, 'first account photo');
    final repository = _Repository(session: session, photos: [row]);
    final storage = _Storage(session: session);
    await tester.pumpWidget(_managementApp(session, repository, storage));
    await tester.pumpAndSettle();
    await _openPhotoFromHistory(tester, _id);
    final noteFinder = await _scrollDetailToText(tester, 'first account photo');
    expect(noteFinder, findsOneWidget);
    await tester.tap(find.byTooltip('Photo actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(storage.deleteCalls, 1);
    expect(repository.deleteCalls, 1);
    expect(repository.photos, isEmpty);
    expect(find.text('first account photo'), findsNothing);
    expect(find.text('No progress photos yet'), findsOneWidget);
  });

  testWidgets('successful detail edit refreshes the gallery on return', (
    tester,
  ) async {
    final session = _PhotoSession();
    final repository = _Repository(
      session: session,
      photos: [_photo(_owner, _id, 'before edit')],
    );
    await tester.pumpWidget(
      _managementApp(session, repository, _Storage(session: session)),
    );
    await tester.pumpAndSettle();
    final initialReads = repository.pageCalls;
    await _openPhotoFromHistory(tester, _id);
    await tester.tap(find.byTooltip('Photo actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit details'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'after edit');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Photo details saved.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(repository.pageCalls, greaterThan(initialReads));
    await _openPhotoFromHistory(tester, _id);
    final noteFinder = await _scrollDetailToText(tester, 'after edit');
    expect(noteFinder, findsOneWidget);
  });

  testWidgets(
    'account switch during edit discards stale result and shows new owner only',
    (tester) async {
      final session = _PhotoSession();
      final oldRow = _photo(_owner, _id, 'old owner secret');
      final newRow = _photo(_otherOwner, _otherId, 'new owner photo');
      final repository = _Repository(
        session: session,
        photos: [oldRow, newRow],
      );
      final gate = Completer<ProgressPhotoResult<ProgressPhoto>>();
      repository.updateGate = gate;
      await tester.pumpWidget(
        _managementApp(session, repository, _Storage(session: session)),
      );
      await tester.pumpAndSettle();
      await _openPhotoFromHistory(tester, _id);
      final noteFinder = await _scrollDetailToText(tester, 'old owner secret');
      expect(noteFinder, findsOneWidget);
      await tester.tap(find.byTooltip('Photo actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit details'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pump();
      session.changeOwner(_otherOwner);
      await tester.pumpAndSettle();
      expect(
        find.text('This photo is unavailable for the current account.'),
        findsOneWidget,
      );
      expect(find.text('old owner secret'), findsNothing);
      gate.complete(
        ProgressPhotoFailure(ProgressPhotoFailureKind.ownershipMismatch),
      );
      await tester.pumpAndSettle();
      expect(find.text('old owner secret'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey(_otherId)), findsOneWidget);
    },
  );

  testWidgets(
    'account switch during delete discards stale completion and reloads current owner',
    (tester) async {
      final session = _PhotoSession();
      final oldRow = _photo(_owner, _id, 'old owner secret');
      final newRow = _photo(_otherOwner, _otherId, 'new owner photo');
      final repository = _Repository(
        session: session,
        photos: [oldRow, newRow],
      );
      final gate = Completer<ProgressPhotoStorageResult<void>>();
      final storage = _Storage(session: session, deleteGate: gate);
      await tester.pumpWidget(_managementApp(session, repository, storage));
      await tester.pumpAndSettle();
      await _openPhotoFromHistory(tester, _id);
      await tester.tap(find.byTooltip('Photo actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pump();
      session.changeOwner(_otherOwner);
      await tester.pumpAndSettle();
      expect(
        find.text('This photo is unavailable for the current account.'),
        findsOneWidget,
      );
      expect(find.text('old owner secret'), findsNothing);
      gate.complete(
        const ProgressPhotoStorageFailure(
          ProgressPhotoFailureKind.ownershipMismatch,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('old owner secret'), findsNothing);
      expect(repository.deleteCalls, 0);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey(_otherId)), findsOneWidget);
    },
  );

  testWidgets('partial upload failure blocks retry until Progress refresh', (
    tester,
  ) async {
    final repository = _Repository();
    await tester.pumpWidget(
      _app(
        _Picker(const ProgressPhotoPicked(_Image('progress.jpg'))),
        repository: repository,
        storage: _Storage(uploadFails: true, deleteFails: true),
      ),
    );
    await _showAction(tester, 'progress_photo_choose');
    await tester.tap(find.byKey(const Key('progress_photo_choose')));
    await tester.pumpAndSettle();
    await _showAction(tester, 'progress_photo_upload');
    await tester.tap(find.byKey(const Key('progress_photo_upload')));
    await tester.pumpAndSettle();
    expect(find.textContaining('needs recovery'), findsOneWidget);
    await _showAction(tester, 'progress_photo_upload');
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('progress_photo_upload')))
          .onPressed,
      isNull,
    );
    await _showAction(tester, 'progress_photo_recovery_return');
    expect(find.text('Return to Progress and refresh'), findsOneWidget);
  });

  testWidgets('recovery return refreshes the existing Progress photo list', (
    tester,
  ) async {
    final session = _PhotoSession();
    final repository = _Repository(session: session);
    final storage = _Storage(
      session: session,
      uploadFails: true,
      deleteFails: true,
    );
    await tester.pumpWidget(
      _managementApp(
        session,
        repository,
        storage,
        picker: _Picker(const ProgressPhotoPicked(_Image('progress.jpg'))),
      ),
    );
    await tester.pumpAndSettle();
    final initialReads = repository.pageCalls;
    await tester.tap(find.byKey(const Key('progress_photo_history_add')));
    await tester.pumpAndSettle();
    await _showAction(tester, 'progress_photo_choose');
    await tester.tap(find.byKey(const Key('progress_photo_choose')));
    await tester.pumpAndSettle();
    await _showAction(tester, 'progress_photo_upload');
    await tester.tap(find.byKey(const Key('progress_photo_upload')));
    await tester.pumpAndSettle();
    expect(find.textContaining('needs recovery'), findsOneWidget);
    await _showAction(tester, 'progress_photo_upload');
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('progress_photo_upload')))
          .onPressed,
      isNull,
    );
    await _showAction(tester, 'progress_photo_recovery_return');
    await tester.tap(find.byKey(const Key('progress_photo_recovery_return')));
    await tester.pumpAndSettle();
    expect(repository.pageCalls, greaterThan(initialReads));
    expect(find.textContaining('needs recovery'), findsNothing);
  });

  testWidgets(
    'upload page handles narrow widths, light/dark themes, text scales, and 48x48 targets',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      final repositories = ProgressPhotoRepositories(
        metadata: _Repository(),
        storage: _Storage(),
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
                    size: const Size(320, 800),
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: ProgressPhotoUploadPage(
                    repositories: repositories,
                    picker: const _Picker(ProgressPhotoPickCancelled()),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await _showAction(tester, 'progress_photo_choose');
          expect(
            tester
                .getSize(find.byKey(const Key('progress_photo_choose')))
                .height,
            greaterThanOrEqualTo(48),
          );
          await _showAction(tester, 'progress_photo_upload');
          expect(
            tester
                .getSize(find.byKey(const Key('progress_photo_upload')))
                .height,
            greaterThanOrEqualTo(48),
          );
          expect(tester.takeException(), isNull);
        }
      }
    },
  );
}

Finder _scrollViewScrollable(Finder scrollView) => find.descendant(
  of: scrollView,
  matching: find.ancestor(
    of: find.descendant(of: scrollView, matching: find.byType(Viewport)),
    matching: find.byType(Scrollable),
  ),
);

Future<void> _showAction(WidgetTester tester, String key) async {
  await tester.pumpAndSettle();
  final uploadList = find.descendant(
    of: find.byType(ProgressPhotoUploadPage),
    matching: find.byType(ListView),
  );
  final uploadScrollable = _scrollViewScrollable(uploadList);
  final target = find.descendant(
    of: uploadList,
    matching: find.byKey(Key(key)),
  );
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 250, scrollable: uploadScrollable);
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

Future<void> _openPhotoFromHistory(WidgetTester tester, String photoId) async {
  final historyScroll = find.byKey(const Key('progress_photo_history_scroll'));
  final historyScrollable = _scrollViewScrollable(historyScroll);
  final tile = find.descendant(
    of: historyScroll,
    matching: find.byKey(ValueKey(photoId)),
  );
  if (tile.evaluate().isEmpty) {
    await tester.scrollUntilVisible(tile, 150, scrollable: historyScrollable);
  }
  await tester.ensureVisible(tile);
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

Future<Finder> _scrollDetailToText(WidgetTester tester, String text) async {
  final detailList = find.descendant(
    of: find.byType(ProgressPhotoDetailPage),
    matching: find.byType(ListView),
  );
  final detailScrollable = _scrollViewScrollable(detailList);
  final target = find.descendant(of: detailList, matching: find.text(text));
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 100, scrollable: detailScrollable);
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  return target;
}

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Widget _app(
  ProgressPhotoPicker picker, {
  _Repository? repository,
  _Storage? storage,
  _PhotoSession? session,
}) => _reducedMotionApp(
  MaterialApp(
    home: ProgressPhotoUploadPage(
      repositories: ProgressPhotoRepositories(
        metadata: repository ?? _Repository(),
        storage: storage ?? _Storage(),
        authenticatedUserId: () => session?.userId ?? _owner,
      ),
      picker: picker,
    ),
  ),
);

class _Picker implements ProgressPhotoPicker {
  const _Picker(this.result);
  final ProgressPhotoPickResult result;
  @override
  Future<ProgressPhotoPickResult> pickFromGallery() async => result;
}

class _PhotoSession extends ChangeNotifier {
  String userId = _owner;
  int generation = 0;
  final changes = StreamController<String?>.broadcast();
  void changeOwner(String value) {
    userId = value;
    generation++;
    changes.add(value);
    notifyListeners();
  }

  @override
  void dispose() {
    changes.close();
    super.dispose();
  }
}

class _Image implements ProgressPhotoImage {
  const _Image(this.name);
  @override
  final String name;
  @override
  String get path => 'missing-local-preview.jpg';
  @override
  Future<int> length() async => _validJpeg().length;
  @override
  Future<Uint8List> readAsBytes() async => _validJpeg();
}

Uint8List _validJpeg() =>
    image_lib.encodeJpg(image_lib.Image(width: 2, height: 2));

class _Repository implements ProgressPhotoRepository {
  _Repository({this.session, List<ProgressPhoto>? photos}) {
    if (photos != null) this.photos.addAll(photos);
  }
  final _PhotoSession? session;
  int created = 0;
  int deleteCalls = 0;
  int pageCalls = 0;
  Completer<ProgressPhotoResult<ProgressPhoto>>? updateGate;
  final photos = <ProgressPhoto>[];
  @override
  Future<ProgressPhotoResult<ProgressPhoto>> create(
    ProgressPhotoDraft draft,
  ) async {
    created++;
    final photo = ProgressPhoto(
      id: _id,
      ownerUserId: session?.userId ?? _owner,
      storageObjectPath: '${session?.userId ?? _owner}/$_id.jpg',
      captureDate: draft.captureDate,
      createdAt: DateTime.utc(2026, 1),
      updatedAt: DateTime.utc(2026, 1),
      mimeType: draft.mimeType,
      fileSizeBytes: draft.fileSizeBytes,
      imageWidth: null,
      imageHeight: null,
      note: draft.note,
    );
    photos.add(photo);
    return ProgressPhotoSuccess(photo);
  }

  @override
  Future<ProgressPhotoResult<ProgressPhoto?>> get(String id) async {
    final value = photos.where((photo) => photo.id == id).firstOrNull;
    if (value != null && value.ownerUserId != (session?.userId ?? _owner)) {
      return const ProgressPhotoSuccess(null);
    }
    return ProgressPhotoSuccess(value);
  }

  @override
  Future<ProgressPhotoResult<ProgressPhotoPage>> page(
    ProgressPhotoFilter filter,
  ) async {
    pageCalls++;
    final rows = photos
        .where((photo) => photo.ownerUserId == (session?.userId ?? _owner))
        .toList();
    return ProgressPhotoSuccess(
      ProgressPhotoPage(
        photos: rows
          ..sort((a, b) {
            final date = b.captureDate.compareTo(a.captureDate);
            return date != 0 ? date : b.id.compareTo(a.id);
          }),
        hasMore: false,
        nextDate: null,
        nextId: null,
      ),
    );
  }

  @override
  Future<ProgressPhotoResult<ProgressPhoto>> update(
    String id,
    ProgressPhotoUpdate update, {
    required DateTime expectedUpdatedAt,
  }) async {
    if (updateGate != null) return updateGate!.future;
    final current = photos.where((photo) => photo.id == id).firstOrNull;
    if (current == null || current.ownerUserId != (session?.userId ?? _owner)) {
      return const ProgressPhotoFailure(
        ProgressPhotoFailureKind.ownershipMismatch,
      );
    }
    final updated = _photo(
      current.ownerUserId,
      current.id,
      update.note ?? '',
      date: update.captureDate,
    );
    photos[photos.indexOf(current)] = updated;
    return ProgressPhotoSuccess(updated);
  }

  @override
  Future<ProgressPhotoResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) async {
    deleteCalls++;
    final current = photos.where((photo) => photo.id == id).firstOrNull;
    if (current == null || current.ownerUserId != (session?.userId ?? _owner)) {
      return const ProgressPhotoFailure(
        ProgressPhotoFailureKind.ownershipMismatch,
      );
    }
    photos.remove(current);
    return const ProgressPhotoSuccess(null);
  }
}

class _Storage implements ProgressPhotoStorageRepository {
  _Storage({
    this.uploadFails = false,
    this.deleteFails = false,
    this.uploadGate,
    this.session,
    this.deleteGate,
  });
  final bool uploadFails;
  final bool deleteFails;
  final Completer<ProgressPhotoStorageResult<void>>? uploadGate;
  final Completer<ProgressPhotoStorageResult<void>>? deleteGate;
  final _PhotoSession? session;
  int uploadCalls = 0;
  int deleteCalls = 0;
  @override
  Future<ProgressPhotoStorageResult<void>> upload(
    ProgressPhoto photo,
    Uint8List bytes,
  ) async {
    uploadCalls++;
    if (uploadGate != null) return uploadGate!.future;
    return uploadFails
        ? const ProgressPhotoStorageFailure(
            ProgressPhotoFailureKind.storageFailure,
          )
        : const ProgressPhotoStorageSuccess(null);
  }

  @override
  Future<ProgressPhotoStorageResult<String>> signedViewUrl(
    ProgressPhoto photo, {
    Duration lifetime = const Duration(minutes: 10),
  }) async =>
      const ProgressPhotoStorageSuccess('https://example.invalid/private');
  @override
  Future<ProgressPhotoStorageResult<void>> delete(ProgressPhoto photo) async {
    deleteCalls++;
    if (deleteGate != null) {
      final result = await deleteGate!.future;
      if (session != null && session!.userId != photo.ownerUserId) {
        return const ProgressPhotoStorageFailure(
          ProgressPhotoFailureKind.ownershipMismatch,
        );
      }
      return result;
    }
    if (session != null && session!.userId != photo.ownerUserId) {
      return const ProgressPhotoStorageFailure(
        ProgressPhotoFailureKind.ownershipMismatch,
      );
    }
    return deleteFails
        ? const ProgressPhotoStorageFailure(
            ProgressPhotoFailureKind.storageFailure,
          )
        : const ProgressPhotoStorageSuccess(null);
  }
}

Widget _managementApp(
  _PhotoSession session,
  _Repository repository,
  _Storage storage, {
  ProgressPhotoPicker? picker,
}) => _reducedMotionApp(
  MaterialApp(
    home: ProgressPhotoHistoryPage(
      repositories: ProgressPhotoRepositories(
        metadata: repository,
        storage: storage,
        authenticatedUserId: () => session.userId,
        authenticatedUserChanges: session.changes.stream,
      ),
      picker: picker,
    ),
  ),
);

ProgressPhoto _photo(String owner, String id, String note, {DateTime? date}) =>
    ProgressPhoto(
      id: id,
      ownerUserId: owner,
      storageObjectPath: '$owner/$id.jpg',
      captureDate: date ?? DateTime.utc(2026, 1, 1),
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
      mimeType: 'image/jpeg',
      fileSizeBytes: 3,
      imageWidth: null,
      imageHeight: null,
      note: note,
    );
