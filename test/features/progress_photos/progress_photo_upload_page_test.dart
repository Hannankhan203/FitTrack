import 'dart:async';
import 'dart:typed_data';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo_repository.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo_values.dart';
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

  testWidgets(
    'valid image preview uses MemoryImage bytes with blob or missing path and reuses bytes on upload',
    (tester) async {
      final image = _TrackingImage(
        'progress.jpg',
        path: 'blob:https://example.invalid/progress-preview',
        bytes: _validJpeg(),
      );
      final repository = _Repository();
      final storage = _Storage();
      await tester.pumpWidget(
        _app(
          _Picker(ProgressPhotoPicked(image)),
          repository: repository,
          storage: storage,
        ),
      );
      await _showAction(tester, 'progress_photo_choose');
      await tester.tap(find.byKey(const Key('progress_photo_choose')));
      await tester.pumpAndSettle();

      expect(
        find.text('Preview unavailable. The original may have moved.'),
        findsNothing,
      );
      final previewImage = tester.widget<Image>(find.byType(Image));
      expect(previewImage.image, isA<ResizeImage>());
      final resized = previewImage.image as ResizeImage;
      expect(resized.policy, ResizeImagePolicy.fit);
      expect(resized.imageProvider, isA<MemoryImage>());
      expect((resized.imageProvider as MemoryImage).bytes, image.lastBytes);
      expect(image.readCalls, 1);

      await _showAction(tester, 'progress_photo_upload');
      await tester.tap(find.byKey(const Key('progress_photo_upload')));
      await tester.pumpAndSettle();

      expect(image.readCalls, 1);
      expect(repository.created, 1);
      expect(storage.uploadCalls, 1);
      expect(storage.lastUploadedBytes, isNotNull);
      expect(storage.lastUploadedBytes, isNotEmpty);
      expect(image.lastBytes!.every((byte) => byte == 0), isTrue);
      expect(find.text('Photo uploaded successfully'), findsOneWidget);
    },
  );

  testWidgets(
    'corrupted, mismatched, unreadable, and oversized selections show safe errors',
    (tester) async {
      // Mismatched content signature is rejected during selection and zeroed.
      final mismatched = _TrackingImage(
        'spoofed.jpg',
        path: 'blob:https://example.invalid/spoofed',
        bytes: Uint8List.fromList([1, 2, 3, 4]),
      );
      await tester.pumpWidget(_app(_Picker(ProgressPhotoPicked(mismatched))));
      await _showAction(tester, 'progress_photo_choose');
      await tester.tap(find.byKey(const Key('progress_photo_choose')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('does not match its file type'),
        findsOneWidget,
      );
      expect(
        find.text('Preview unavailable. The original may have moved.'),
        findsNothing,
      );
      expect(mismatched.lastBytes!.every((byte) => byte == 0), isTrue);
      expect(find.text('No image selected'), findsOneWidget);

      // Oversized file is rejected before reading bytes.
      final oversized = _TrackingImage(
        'huge.jpg',
        declaredLength: maxProgressPhotoBytes + 1,
        bytes: _validJpeg(),
      );
      await tester.pumpWidget(
        _app(_Picker(ProgressPhotoPicked(oversized)), key: const ValueKey('s')),
      );
      await _showAction(tester, 'progress_photo_choose');
      await tester.tap(find.byKey(const Key('progress_photo_choose')));
      await tester.pumpAndSettle();
      expect(
        find.text('The image must be smaller than 10 MiB and not empty.'),
        findsOneWidget,
      );
      expect(oversized.readCalls, 0);

      // Unreadable bytes fail gracefully without leaving a broken preview.
      final unreadable = _TrackingImage('broken.jpg', throwOnRead: true);
      await tester.pumpWidget(
        _app(
          _Picker(ProgressPhotoPicked(unreadable)),
          key: const ValueKey('u'),
        ),
      );
      await _showAction(tester, 'progress_photo_choose');
      await tester.tap(find.byKey(const Key('progress_photo_choose')));
      await tester.pumpAndSettle();
      expect(
        find.text('This image is no longer available. Choose it again.'),
        findsOneWidget,
      );
      expect(
        find.text('Preview unavailable. The original may have moved.'),
        findsNothing,
      );

      // Valid JPEG header with undecodable body triggers safe preview fallback.
      final undecodable = _TrackingImage(
        'corrupt.jpg',
        path: 'blob:https://example.invalid/corrupt',
        bytes: Uint8List.fromList([0xff, 0xd8, 0xff, 0x00, 0x01, 0x02]),
      );
      await tester.pumpWidget(
        _app(
          _Picker(ProgressPhotoPicked(undecodable)),
          key: const ValueKey('c'),
        ),
      );
      await _showAction(tester, 'progress_photo_choose');
      await tester.tap(find.byKey(const Key('progress_photo_choose')));
      await tester.pumpAndSettle();
      expect(
        find.text('Preview unavailable. This image could not be decoded.'),
        findsOneWidget,
      );
      expect(
        find.text('Preview unavailable. The original may have moved.'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'replacing selected image displays new bytes and clears previous buffer',
    (tester) async {
      final first = _TrackingImage(
        'first.jpg',
        path: 'blob:https://example.invalid/first',
        bytes: _validJpeg(colorRgb: (200, 40, 40)),
      );
      final second = _TrackingImage(
        'second.jpg',
        path: 'blob:https://example.invalid/second',
        bytes: _validJpeg(colorRgb: (40, 120, 220)),
      );
      final picker = _SequencePicker([
        ProgressPhotoPicked(first),
        ProgressPhotoPicked(second),
      ]);
      await tester.pumpWidget(_app(picker));

      await _showAction(tester, 'progress_photo_choose');
      await tester.tap(find.byKey(const Key('progress_photo_choose')));
      await tester.pumpAndSettle();
      final firstProvider =
          (tester.widget<Image>(find.byType(Image)).image as ResizeImage)
                  .imageProvider
              as MemoryImage;
      expect(identical(firstProvider.bytes, first.lastBytes), isTrue);

      await _showAction(tester, 'progress_photo_choose');
      await tester.tap(find.byKey(const Key('progress_photo_choose')));
      await tester.pumpAndSettle();
      final secondProvider =
          (tester.widget<Image>(find.byType(Image)).image as ResizeImage)
                  .imageProvider
              as MemoryImage;
      expect(identical(secondProvider.bytes, second.lastBytes), isTrue);
      expect(first.lastBytes!.every((byte) => byte == 0), isTrue);

      // Disposing the page clears the active preview buffer.
      await tester.pumpWidget(const SizedBox.shrink());
      expect(second.lastBytes!.every((byte) => byte == 0), isTrue);
    },
  );

  testWidgets(
    'stale image selection and account change clear sensitive preview bytes safely',
    (tester) async {
      final session = _PhotoSession();
      addTearDown(session.dispose);
      final slowRead = Completer<Uint8List>();
      final staleImage = _TrackingImage(
        'stale.jpg',
        path: 'blob:https://example.invalid/stale',
        readGate: slowRead,
      );
      final freshImage = _TrackingImage(
        'fresh.jpg',
        path: 'blob:https://example.invalid/fresh',
        bytes: _validJpeg(colorRgb: (20, 180, 90)),
      );
      final picker = _SequencePicker([
        ProgressPhotoPicked(staleImage),
        ProgressPhotoPicked(freshImage),
      ]);
      await tester.pumpWidget(
        _app(picker, session: session, subscribeToOwnerChanges: true),
      );

      // Start slow first selection, then start and finish a newer selection.
      await _showAction(tester, 'progress_photo_choose');
      await tester.tap(find.byKey(const Key('progress_photo_choose')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('progress_photo_choose')));
      await tester.pumpAndSettle();

      final staleBytes = _validJpeg(colorRgb: (250, 10, 10));
      slowRead.complete(staleBytes);
      await tester.pumpAndSettle();

      expect(staleBytes.every((byte) => byte == 0), isTrue);
      final previewProvider =
          (tester.widget<Image>(find.byType(Image)).image as ResizeImage)
                  .imageProvider
              as MemoryImage;
      expect(identical(previewProvider.bytes, freshImage.lastBytes), isTrue);

      // Same-owner event keeps the selected preview intact.
      session.changes.add(_owner.toUpperCase());
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsOneWidget);
      expect(freshImage.lastBytes!.any((byte) => byte != 0), isTrue);

      // Genuine owner change clears and zeroes the selected preview buffer.
      session.changeOwner(_otherOwner);
      await tester.pumpAndSettle();
      expect(find.text('No image selected'), findsOneWidget);
      expect(find.textContaining('account changed'), findsOneWidget);
      expect(freshImage.lastBytes!.every((byte) => byte == 0), isTrue);
    },
  );

  testWidgets(
    'upload displays actual staged labels through metadata save and upload',
    (tester) async {
      final createGate = Completer<ProgressPhotoResult<ProgressPhoto>>();
      final uploadGate = Completer<ProgressPhotoStorageResult<void>>();
      final repository = _Repository(createGate: createGate);
      final storage = _Storage(uploadGate: uploadGate);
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
      expect(storage.uploadCalls, 0);
      expect(find.text('Saving photo details…'), findsOneWidget);
      expect(find.text('Uploading securely…'), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('progress_photo_upload')),
            )
            .onPressed,
        isNull,
      );

      final createdPhoto = _photo(_owner, _id, '');
      createGate.complete(ProgressPhotoSuccess(createdPhoto));
      await tester.pump();
      await tester.pump();

      expect(storage.uploadCalls, 1);
      expect(find.text('Saving photo details…'), findsNothing);
      expect(find.text('Uploading securely…'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('progress_photo_upload')),
            )
            .onPressed,
        isNull,
      );

      uploadGate.complete(const ProgressPhotoStorageSuccess(null));
      await tester.pumpAndSettle();

      expect(find.text('Uploading securely…'), findsNothing);
      expect(find.text('Photo uploaded successfully'), findsOneWidget);
    },
  );

  testWidgets(
    'storage failure keeps MemoryImage preview intact for retry and clears upload stage',
    (tester) async {
      final image = _TrackingImage(
        'retry.jpg',
        path: 'blob:https://example.invalid/retry',
        bytes: _validJpeg(colorRgb: (80, 140, 200)),
      );
      final repository = _Repository();
      final storage = _Storage(uploadFails: true);
      await tester.pumpWidget(
        _app(
          _Picker(ProgressPhotoPicked(image)),
          repository: repository,
          storage: storage,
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
      expect(find.text('Preparing photo…'), findsNothing);
      expect(find.text('Removing image metadata…'), findsNothing);
      expect(find.text('Saving photo details…'), findsNothing);
      expect(find.text('Uploading securely…'), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(
                const Key('progress_photo_upload'),
                skipOffstage: false,
              ),
            )
            .onPressed,
        isNotNull,
      );
      expect(find.byType(Image), findsOneWidget);
      final provider =
          (tester.widget<Image>(find.byType(Image)).image as ResizeImage)
                  .imageProvider
              as MemoryImage;
      expect(identical(provider.bytes, image.lastBytes), isTrue);
      expect(image.lastBytes!.any((byte) => byte != 0), isTrue);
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
  Key? key,
  _Repository? repository,
  _Storage? storage,
  _PhotoSession? session,
  bool subscribeToOwnerChanges = false,
}) => _reducedMotionApp(
  MaterialApp(
    home: ProgressPhotoUploadPage(
      key: key,
      repositories: ProgressPhotoRepositories(
        metadata: repository ?? _Repository(),
        storage: storage ?? _Storage(),
        authenticatedUserId: () => session?.userId ?? _owner,
        authenticatedUserChanges: subscribeToOwnerChanges
            ? session?.changes.stream
            : null,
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

class _SequencePicker implements ProgressPhotoPicker {
  _SequencePicker(this.results);
  final List<ProgressPhotoPickResult> results;
  int _index = 0;

  @override
  Future<ProgressPhotoPickResult> pickFromGallery() async =>
      results[_index++ % results.length];
}

class _TrackingImage implements ProgressPhotoImage {
  _TrackingImage(
    this.name, {
    this.path = 'missing-local-preview.jpg',
    this._bytes,
    this.declaredLength,
    this.throwOnRead = false,
    this.readGate,
  });

  @override
  final String name;
  @override
  final String path;
  final Uint8List? _bytes;
  final int? declaredLength;
  final bool throwOnRead;
  final Completer<Uint8List>? readGate;
  int readCalls = 0;
  Uint8List? lastBytes;

  @override
  Future<int> length() async =>
      declaredLength ?? _bytes?.length ?? _validJpeg().length;

  @override
  Future<Uint8List> readAsBytes() async {
    readCalls++;
    if (throwOnRead) throw StateError('unreadable image');
    final bytes = readGate != null
        ? await readGate!.future
        : (_bytes ?? _validJpeg());
    lastBytes = bytes;
    return bytes;
  }
}

Uint8List _validJpeg({(int, int, int)? colorRgb}) {
  final image = image_lib.Image(width: 2, height: 2);
  if (colorRgb != null) {
    image.setPixelRgb(0, 0, colorRgb.$1, colorRgb.$2, colorRgb.$3);
  }
  return Uint8List.fromList(image_lib.encodeJpg(image));
}

class _Repository implements ProgressPhotoRepository {
  _Repository({this.session, List<ProgressPhoto>? photos, this.createGate}) {
    if (photos != null) this.photos.addAll(photos);
  }
  final _PhotoSession? session;
  final Completer<ProgressPhotoResult<ProgressPhoto>>? createGate;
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
    if (createGate != null) return createGate!.future;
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
  Uint8List? lastUploadedBytes;
  @override
  Future<ProgressPhotoStorageResult<void>> upload(
    ProgressPhoto photo,
    Uint8List bytes,
  ) async {
    uploadCalls++;
    lastUploadedBytes = Uint8List.fromList(bytes);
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
