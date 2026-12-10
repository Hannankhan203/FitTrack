import 'dart:io';
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

import '../data/supabase_personal_data_repository.dart';

typedef PersonalArchiveShare = Future<ShareResultStatus> Function(File file);

enum PersonalArchiveShareOutcome { shared, dismissed }

/// Writes an export only for the duration of the OS share sheet and removes
/// it on completion, failure, or page disposal.
class PersonalDataArchiveSharer {
  PersonalDataArchiveSharer({
    Directory? temporaryDirectory,
    PersonalArchiveShare? share,
  }) : _temporaryDirectory = temporaryDirectory ?? Directory.systemTemp,
       _share = share ?? _shareWithSystem;

  final Directory _temporaryDirectory;
  final PersonalArchiveShare _share;
  File? _activeFile;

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
        await file.writeAsBytes(privateBytes, flush: true);
      } finally {
        privateBytes.fillRange(0, privateBytes.length, 0);
      }
      final result = await _share(file);
      return result == ShareResultStatus.dismissed
          ? PersonalArchiveShareOutcome.dismissed
          : PersonalArchiveShareOutcome.shared;
    } finally {
      await cleanup();
    }
  }

  Future<void> cleanup() async {
    final file = _activeFile;
    _activeFile = null;
    if (file != null) {
      await file.delete().then<void>((_) {}, onError: (Object _) {});
    }
  }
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
