import 'dart:io';
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

import '../data/supabase_personal_data_repository.dart';

typedef PersonalArchiveShare = Future<ShareResultStatus> Function(File file);
typedef PersonalExportFileShare = Future<ShareResultStatus> Function(
  File file, {
  required String filename,
  required String mimeType,
  required String title,
});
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
    this._share,
    PersonalExportFileShare? shareWithMetadata,
    PersonalArchiveWrite? writeFile,
    PersonalArchiveExists? fileExists,
    PersonalArchiveDelete? deleteFile,
  }) : _temporaryDirectory = temporaryDirectory ?? Directory.systemTemp,
       _shareWithMetadata = shareWithMetadata ?? _shareWithSystem,
       _writeFile = writeFile ?? _writeArchiveFile,
       _fileExists = fileExists ?? _archiveFileExists,
       _deleteFile = deleteFile ?? _deleteArchiveFile;

  final Directory _temporaryDirectory;
  final PersonalArchiveShare? _share;
  final PersonalExportFileShare _shareWithMetadata;
  final PersonalArchiveWrite _writeFile;
  final PersonalArchiveExists _fileExists;
  final PersonalArchiveDelete _deleteFile;
  File? _activeFile;
  Future<void>? _cleanupInFlight;

  Future<PersonalArchiveShareOutcome> shareArchive(List<int> archiveBytes) =>
      shareFile(
        archiveBytes,
        filename: 'fittrack-personal-data.zip',
        mimeType: 'application/zip',
        title: 'FitTrack personal data export',
      );

  Future<PersonalArchiveShareOutcome> shareFile(
    List<int> fileBytes, {
    required String filename,
    required String mimeType,
    required String title,
  }) async {
    if (_activeFile != null) {
      throw StateError('An export share is already in progress.');
    }
    final extension = _safeFileExtension(filename);
    final file = File(
      '${_temporaryDirectory.path}${Platform.pathSeparator}'
      'fittrack_${SupabasePersonalDataRepository.createOperationId()}.$extension',
    );
    _activeFile = file;
    final privateBytes = Uint8List.fromList(fileBytes);
    try {
      try {
        await _writeFile(file, privateBytes);
      } finally {
        privateBytes.fillRange(0, privateBytes.length, 0);
      }
      final result = _share != null
          ? await _share(file)
          : await _shareWithMetadata(
              file,
              filename: filename,
              mimeType: mimeType,
              title: title,
            );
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

String _safeFileExtension(String filename) {
  final dot = filename.lastIndexOf('.');
  if (dot < 0 || dot == filename.length - 1) return 'bin';
  final raw = filename.substring(dot + 1).toLowerCase();
  if (RegExp(r'^[a-z0-9]{1,8}$').hasMatch(raw)) return raw;
  return 'bin';
}

Future<void> _writeArchiveFile(File file, Uint8List bytes) async {
  await file.writeAsBytes(bytes, flush: true);
}

Future<bool> _archiveFileExists(File file) => file.exists();

Future<void> _deleteArchiveFile(File file) async {
  await file.delete();
}

Future<ShareResultStatus> _shareWithSystem(
  File file, {
  required String filename,
  required String mimeType,
  required String title,
}) => SharePlus.instance
    .share(
      ShareParams(
        title: title,
        files: [XFile(file.path, mimeType: mimeType, name: filename)],
      ),
    )
    .then((result) => result.status);
