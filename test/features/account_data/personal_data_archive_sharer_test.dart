import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fittrack/features/account_data/presentation/personal_data_archive_sharer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';

void main() {
  late Directory directory;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('fittrack_export_test_');
  });
  tearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test(
    'archive exists only during sharing and is deleted after success',
    () async {
      final source = Uint8List.fromList([1, 2, 3, 4]);
      final sharer = PersonalDataArchiveSharer(
        temporaryDirectory: directory,
        share: (file) async {
          expect(await file.exists(), isTrue);
          expect(await file.readAsBytes(), [1, 2, 3, 4]);
          return ShareResultStatus.success;
        },
      );

      await sharer.shareArchive(source);

      expect(source, [1, 2, 3, 4]);
      expect(await directory.list().isEmpty, isTrue);
    },
  );

  test('share failure still deletes the temporary archive', () async {
    final sharer = PersonalDataArchiveSharer(
      temporaryDirectory: directory,
      share: (_) async => throw StateError('private test error'),
    );

    await expectLater(
      sharer.shareArchive(Uint8List.fromList([5, 6])),
      throwsStateError,
    );
    expect(await directory.list().isEmpty, isTrue);
  });

  test(
    'cleanup failure is surfaced and the retained file can be retried',
    () async {
      var failDelete = true;
      final sharer = PersonalDataArchiveSharer(
        temporaryDirectory: directory,
        share: (_) async => ShareResultStatus.success,
        deleteFile: (file) async {
          if (failDelete) throw const FileSystemException('delete failed');
          await file.delete();
        },
      );

      await expectLater(
        sharer.shareArchive(Uint8List.fromList([9, 8, 7])),
        throwsA(isA<PersonalArchiveCleanupFailure>()),
      );
      expect(await directory.list().isEmpty, isFalse);

      failDelete = false;
      await sharer.cleanup();
      expect(await directory.list().isEmpty, isTrue);
    },
  );

  test(
    'cleanup on page disposal removes an archive during pending sharing',
    () async {
      final started = Completer<void>();
      final shareResult = Completer<ShareResultStatus>();
      final sharer = PersonalDataArchiveSharer(
        temporaryDirectory: directory,
        share: (file) {
          expect(file.existsSync(), isTrue);
          started.complete();
          return shareResult.future;
        },
      );

      final sharing = sharer.shareArchive(Uint8List.fromList([7, 8]));
      await started.future;
      await sharer.cleanup();
      expect(await directory.list().isEmpty, isTrue);
      shareResult.complete(ShareResultStatus.success);
      await sharing;
      expect(await directory.list().isEmpty, isTrue);
    },
  );

  test('concurrent cleanup calls coalesce into a single delete', () async {
    final sharingStarted = Completer<void>();
    final finishShare = Completer<ShareResultStatus>();
    final deleteStarted = Completer<void>();
    final finishDelete = Completer<void>();
    var deleteCalls = 0;
    final sharer = PersonalDataArchiveSharer(
      temporaryDirectory: directory,
      share: (_) {
        sharingStarted.complete();
        return finishShare.future;
      },
      deleteFile: (file) async {
        deleteCalls++;
        deleteStarted.complete();
        await finishDelete.future;
        await file.delete();
      },
    );

    final sharing = sharer.shareArchive(Uint8List.fromList([1, 2, 3]));
    await sharingStarted.future;

    final firstCleanup = sharer.cleanup();
    await deleteStarted.future;
    final secondCleanup = sharer.cleanup();
    finishDelete.complete();
    await Future.wait([firstCleanup, secondCleanup]);

    finishShare.complete(ShareResultStatus.success);
    await sharing;
    expect(deleteCalls, 1);
    expect(await directory.list().isEmpty, isTrue);
  });

  test('shareFile passes custom CSV/PDF metadata and deletes temp file', () async {
    String? capturedFilename;
    String? capturedMime;
    String? capturedTitle;
    String? capturedExtension;
    final sharer = PersonalDataArchiveSharer(
      temporaryDirectory: directory,
      shareWithMetadata: (
        file, {
        required filename,
        required mimeType,
        required title,
      }) async {
        expect(await file.exists(), isTrue);
        capturedExtension = file.path.split('.').last;
        capturedFilename = filename;
        capturedMime = mimeType;
        capturedTitle = title;
        return ShareResultStatus.success;
      },
    );

    await sharer.shareFile(
      Uint8List.fromList([65, 66, 67]),
      filename: 'fittrack-workouts.csv',
      mimeType: 'text/csv',
      title: 'FitTrack workouts CSV',
    );
    expect(capturedExtension, 'csv');
    expect(capturedFilename, 'fittrack-workouts.csv');
    expect(capturedMime, 'text/csv');
    expect(capturedTitle, 'FitTrack workouts CSV');
    expect(await directory.list().isEmpty, isTrue);

    await sharer.shareFile(
      Uint8List.fromList([37, 80, 68, 70]),
      filename: 'fittrack-report.pdf',
      mimeType: 'application/pdf',
      title: 'FitTrack report PDF',
    );
    expect(capturedExtension, 'pdf');
    expect(capturedFilename, 'fittrack-report.pdf');
    expect(capturedMime, 'application/pdf');
    expect(capturedTitle, 'FitTrack report PDF');
    expect(await directory.list().isEmpty, isTrue);
  });
}
