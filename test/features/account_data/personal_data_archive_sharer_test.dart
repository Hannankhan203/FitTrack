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
}
