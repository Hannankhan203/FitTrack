import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/progress_photo.dart';
import '../domain/progress_photo_privacy.dart';
import '../domain/progress_photo_repository.dart';
import '../domain/progress_photo_values.dart';
import 'progress_photo_picker.dart';

class ProgressPhotoUploadPage extends StatefulWidget {
  const ProgressPhotoUploadPage({
    required this.repositories,
    this.picker,
    super.key,
  });

  final ProgressPhotoRepositories repositories;
  final ProgressPhotoPicker? picker;

  @override
  State<ProgressPhotoUploadPage> createState() =>
      _ProgressPhotoUploadPageState();
}

class _ProgressPhotoUploadPageState extends State<ProgressPhotoUploadPage> {
  late final ProgressPhotoPicker _picker =
      widget.picker ?? DeviceProgressPhotoPicker();
  ProgressPhotoImage? _image;
  DateTime _captureDate = _today();
  final _note = TextEditingController();
  String? _error;
  bool _busy = false;
  bool _complete = false;
  bool _requiresRecovery = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _chooseImage() async {
    if (_busy) return;
    setState(() => _error = null);
    final result = await _picker.pickFromGallery();
    if (!mounted) return;
    switch (result) {
      case ProgressPhotoPickCancelled():
        return;
      case ProgressPhotoPickDenied(:final permanentlyDenied):
        setState(
          () => _error = permanentlyDenied
              ? 'Photo access is unavailable. Allow photo access in your device settings and try again.'
              : 'Allow photo access to choose an image.',
        );
      case ProgressPhotoPickUnavailable():
        setState(
          () => _error = 'The photo picker is unavailable. Please try again.',
        );
      case ProgressPhotoPicked(:final image):
        final extension = _extension(image.name);
        final mime = _mimeForExtension(extension);
        if (mime == null) {
          setState(() => _error = 'Choose a JPEG, PNG, or WebP image.');
          return;
        }
        try {
          final size = await image.length();
          validateProgressPhotoSize(size);
          if (!mounted) return;
          setState(() {
            _image = image;
            _error = null;
            _complete = false;
          });
        } on ProgressPhotoValidationException {
          setState(
            () =>
                _error = 'The image must be smaller than 10 MiB and not empty.',
          );
        } on Exception {
          setState(
            () =>
                _error = 'This image is no longer available. Choose it again.',
          );
        }
    }
  }

  Future<void> _chooseDate() async {
    final today = _today();
    final selected = await showDatePicker(
      context: context,
      initialDate: _captureDate,
      firstDate: DateTime(1900),
      lastDate: today,
      helpText: 'Choose capture date',
    );
    if (selected != null && mounted) {
      setState(
        () => _captureDate = DateTime.utc(
          selected.year,
          selected.month,
          selected.day,
        ),
      );
    }
  }

  Future<void> _upload() async {
    final image = _image;
    if (_busy || image == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _complete = false;
      _requiresRecovery = false;
    });
    Uint8List? bytes;
    try {
      final extension = _extension(image.name);
      final mime = _mimeForExtension(extension);
      if (mime == null) {
        throw const ProgressPhotoValidationException('mime_type');
      }
      final sourceSize = await image.length();
      validateProgressPhotoSize(sourceSize);
      final sourceBytes = await image.readAsBytes();
      if (sourceBytes.length != sourceSize ||
          !progressPhotoContentMatches(sourceBytes, mime)) {
        throw const ProgressPhotoValidationException('content');
      }
      late final Uint8List sanitizedBytes;
      try {
        sanitizedBytes = sanitizeProgressPhotoMetadata(
          sourceBytes,
          mimeType: mime,
        );
      } finally {
        sourceBytes.fillRange(0, sourceBytes.length, 0);
      }
      bytes = sanitizedBytes;
      final size = sanitizedBytes.length;
      validateProgressPhotoSize(size);
      final draft = ProgressPhotoDraft(
        captureDate: _captureDate,
        mimeType: mime,
        fileSizeBytes: size,
        fileExtension: extension,
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      );
      final lifecycle = widget.repositories.lifecycle;
      final ownerBefore = widget.repositories.currentUserId;
      final result = await lifecycle.create(draft, sanitizedBytes);
      if (!mounted) return;
      if (ownerBefore != widget.repositories.currentUserId) {
        setState(() {
          _image = null;
          _note.clear();
          _complete = false;
          _requiresRecovery = false;
          _error =
              'Your account changed. Choose a photo again for this account.';
        });
        return;
      }
      switch (result) {
        case ProgressPhotoSuccess<ProgressPhoto>():
          setState(() => _complete = true);
        case ProgressPhotoFailure<ProgressPhoto>(
          kind: ProgressPhotoFailureKind.partialFailure,
        ):
          _requiresRecovery = true;
          setState(
            () => _error = 'The upload needs recovery. Check your recent photos before retrying to avoid creating a duplicate.',
          );
        case ProgressPhotoFailure<ProgressPhoto>(:final kind):
          setState(() => _error = _failureText(kind));
      }
    } on ProgressPhotoValidationException catch (error) {
      if (mounted) {
        setState(
          () => _error = error.field == 'capture_date'
              ? 'Choose today or an earlier capture date.'
              : 'The selected image is empty, too large, or does not match its file type. Choose another image.',
        );
      }
    } on Exception {
      if (mounted) {
        setState(
          () => _error =
              'The image could not be read. Choose it again and retry.',
        );
      }
    } finally {
      bytes?.fillRange(0, bytes.length, 0);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Add progress photo')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            Text(
              'Keep a private record of your progress.',
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'New uploads have embedded image metadata removed before they are stored. Existing photos are not changed.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            Semantics(
              label: _image == null
                  ? 'No photo selected'
                  : 'Selected photo preview',
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: _image == null
                      ? const Center(child: Text('No image selected'))
                      : Image.file(
                          File(_image!.path),
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const Center(
                            child: Text(
                              'Preview unavailable. The original may have moved.',
                            ),
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton.icon(
              key: const Key('progress_photo_choose'),
              onPressed: _busy ? null : _chooseImage,
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(
                _image == null ? 'Choose from gallery' : 'Choose another image',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            OutlinedButton.icon(
              onPressed: _busy ? null : _chooseDate,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text('Capture date · ${_dateText(_captureDate)}'),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _note,
              maxLength: maxProgressPhotoNoteLength,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Personal note (optional)',
                alignLabelWithHint: true,
              ),
            ),
            if (_busy) ...[
              const LinearProgressIndicator(
                semanticsLabel: 'Uploading progress photo',
              ),
              const SizedBox(height: AppSpacing.sm),
              const Text('Uploading securely…'),
            ],
            if (_complete)
              Semantics(
                liveRegion: true,
                child: ListTile(
                  leading: Icon(Icons.check_circle_outline),
                  title: Text('Photo uploaded successfully'),
                ),
              ),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            FilledButton(
              key: const Key('progress_photo_upload'),
              onPressed:
                  _busy || _complete || _requiresRecovery || _image == null
                  ? null
                  : _upload,
              child: const Text('Upload photo'),
            ),
            if (_complete || _requiresRecovery)
              TextButton(
                key: const Key('progress_photo_recovery_return'),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(
                  _complete
                      ? 'Return to Progress'
                      : 'Return to Progress and refresh',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

DateTime _today() {
  final now = DateTime.now();
  return DateTime.utc(now.year, now.month, now.day);
}

String _dateText(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
String _extension(String name) =>
    name.contains('.') ? name.split('.').last.toLowerCase() : '';
String? _mimeForExtension(String extension) => switch (extension) {
  'jpg' || 'jpeg' => 'image/jpeg',
  'png' => 'image/png',
  'webp' => 'image/webp',
  _ => null,
};

String _failureText(ProgressPhotoFailureKind kind) => switch (kind) {
  ProgressPhotoFailureKind.unauthenticated =>
    'Sign in again before uploading a photo.',
  ProgressPhotoFailureKind.ownershipMismatch =>
    'Your account changed. Refresh Progress before retrying.',
  ProgressPhotoFailureKind.permissionDenied =>
    'Photo upload was not permitted for this account.',
  ProgressPhotoFailureKind.notFound =>
    'The photo record is no longer available.',
  ProgressPhotoFailureKind.invalidData =>
    'The photo details could not be validated. Choose the image again.',
  ProgressPhotoFailureKind.conflict =>
    'The photo changed during upload. Refresh before retrying.',
  ProgressPhotoFailureKind.unavailable || ProgressPhotoFailureKind.unexpected =>
    'Photo upload failed. Check your connection and retry.',
  ProgressPhotoFailureKind.storageFailure => 'The image could not be uploaded; temporary metadata was removed. You can retry.',
  ProgressPhotoFailureKind.partialFailure =>
    'Recovery is required. Check recent photos before retrying.',
};
