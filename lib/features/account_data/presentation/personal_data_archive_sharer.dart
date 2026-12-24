import 'dart:io';
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

import '../data/supabase_personal_data_repository.dart';

typedef PersonalArchiveShare = Future<ShareResultStatus> Function(File file);
typedef PersonalArchiveWrite = Future<void> Function(
  File file,
  Uint8List bytes,
);
typedef PersonalArchiveExists = Future<bool> Function(File file);
typedef PersonalArchiveDelete = Future<void> Function(File file);

enum PersonalArchiveShareOutcome { shared, dismissed }

final class PersonalArchiveCleanupFailure implements Exception {
  const PersonalArchiveCleanupFailure();
}

/// Writes an export only for the duration of the OS share sheet and removes
/// it on completion, failure, or page disposal.
class PersonalDataArchiveSharer {
  PersonalDataArchiveSharer({
    Directory? temporaryDirectory,
    PersonalArchiveShare? share,
    PersonalArchiveWrite? writeFile,
    PersonalArchiveExists? fileExists,
    PersonalArchiveDelete? deleteFile,
  }) : _temporaryDirectory = temporaryDirectory ?? Directory.systemTemp,
       _share = share ?? _shareWithSystem,
       _writeFile = writeFile ?? _writeArchiveFile,
       _fileExists = fileExists ?? _archiveFileExists,
       _deleteFile = deleteFile ?? _deleteArchiveFile;

  final Directory _temporaryDirectory;
  final PersonalArchiveShare _share;
  final PersonalArchiveWrite _writeFile;
  final PersonalArchiveExists _fileExists;
  final PersonalArchiveDelete _deleteFile;
  File? _activeFile;
  Future<void>? _cleanupInFlight;

  Future<PersonalArchiveShareOutcome> shareArchive(
    List<int> archiveBytes,
  ) async {
    if (_activeFile != null) {
      throw StateError('An export share is already in progress.');
    }
    final file = File(
      '${_temporaryDirectory.path}${Platform.pathSeparator}'
      'fittrack_${SupabasePersonalDataRepository.createOperationId()}.zip',
    );
    _activeFile = file;
    final privateBytes = Uint8List.fromList(archiveBytes);
    try {
      try {
        await _writeFile(file, privateBytes);
      } finally {
        privateBytes.fillRange(0, privateBytes.length, 0);
      }
      final result = await _share(file);
      final outcome = result == ShareResultStatus.dismissed
          ? PersonalArchiveShareOutcome.dismissed
          : PersonalArchiveShareOutcome.shared;
      return outcome;
    } finally {
      await cleanup();
    }
  }

  Future<void> cleanup() {
    final inFlight = _cleanupInFlight;
    if (inFlight != null) return inFlight;
    final file = _activeFile;
    if (file == null) return Future<void>.value();
    final future = _performCleanup(file);
    _cleanupInFlight = future;
    return future;
  }

  Future<void> _performCleanup(File file) async {
    try {
      if (await _fileExists(file)) await _deleteFile(file);
      _activeFile = null;
    } on Object {
      throw const PersonalArchiveCleanupFailure();
    } finally {
      _cleanupInFlight = null;
    }
  }
}

Future<void> _writeArchiveFile(File file, Uint8List bytes) async {
  await file.writeAsBytes(bytes, flush: true);
}

Future<bool> _archiveFileExists(File file) => file.exists();

Future<void> _deleteArchiveFile(File file) async {
  await file.delete();
}

Future<ShareResultStatus> _shareWithSystem(File file) => SharePlus.instance
    .share(
      ShareParams(
        title: 'FitTrack personal data export',
        files: [
          XFile(
            file.path,
            mimeType: 'application/zip',
            name: 'fittrack-personal-data.zip',
          ),
        ],
      ),
    )
    .then((result) => result.status);
