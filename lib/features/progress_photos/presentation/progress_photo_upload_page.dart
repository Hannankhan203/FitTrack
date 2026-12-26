import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../domain/progress_photo.dart';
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
  StreamSubscription<String?>? _ownerSubscription;
  String? _owner;
  ProgressPhotoImage? _image;
  Uint8List? _previewBytes;
  String? _previewMime;
  String? _previewExtension;
  ResizeImage? _previewProvider;
  Uint8List? _previewProviderBytes;
  int? _previewCacheWidth;
  int? _previewCacheHeight;
  Uint8List? _uploadingBytes;
  DateTime _captureDate = _today();
  final _note = TextEditingController();
  String? _error;
  bool _busy = false;
  ProgressPhotoUploadStage? _uploadStage;
  bool _complete = false;
  bool _requiresRecovery = false;
  int _selectionRequest = 0;
  int _uploadRequest = 0;

  @override
  void initState() {
    super.initState();
    _owner = widget.repositories.currentUserId;
    _ownerSubscription = widget.repositories.authenticatedUserChanges?.listen(
      (_) => _handleOwnerChange(),
    );
  }

  @override
  void didUpdateWidget(covariant ProgressPhotoUploadPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repositories != widget.repositories) {
      unawaited(_ownerSubscription?.cancel());
      _selectionRequest++;
      _uploadRequest++;
      final hadActiveState =
          _image != null ||
          _previewBytes != null ||
          _busy ||
          _complete ||
          _requiresRecovery;
      final previousOwner = _owner;
      _owner = widget.repositories.currentUserId;
      _ownerSubscription = widget.repositories.authenticatedUserChanges?.listen(
        (_) => _handleOwnerChange(),
      );
      if (!_sameOwner(previousOwner, _owner)) {
        _resetForAccountChange(showMessage: hadActiveState);
      } else if (hadActiveState) {
        _clearSelection();
        _busy = false;
        _uploadStage = null;
        _complete = false;
        _requiresRecovery = false;
      }
    }
  }

  @override
  void dispose() {
    _selectionRequest++;
    _uploadRequest++;
    unawaited(_ownerSubscription?.cancel());
    _clearSelection();
    _note.dispose();
    super.dispose();
  }

  bool _sameOwner(String? left, String? right) =>
      left == null ? right == null : left.toLowerCase() == right?.toLowerCase();

  void _zeroBufferIfUnused(Uint8List? buffer) {
    if (buffer == null ||
        identical(buffer, _previewBytes) ||
        identical(buffer, _uploadingBytes)) {
      return;
    }
    buffer.fillRange(0, buffer.length, 0);
  }

  void _evictPreviewProvider() {
    final provider = _previewProvider;
    _previewProvider = null;
    _previewProviderBytes = null;
    _previewCacheWidth = null;
    _previewCacheHeight = null;
    if (provider != null) {
      unawaited(provider.evict());
    }
  }

  void _clearSelection() {
    final previousBytes = _previewBytes;
    _image = null;
    _previewBytes = null;
    _previewMime = null;
    _previewExtension = null;
    _evictPreviewProvider();
    _zeroBufferIfUnused(previousBytes);
  }

  void _resetForAccountChange({required bool showMessage}) {
    _selectionRequest++;
    _uploadRequest++;
    _clearSelection();
    _note.clear();
    _busy = false;
    _uploadStage = null;
    _complete = false;
    _requiresRecovery = false;
    _error = showMessage
        ? 'Your account changed. Choose a photo again for this account.'
        : null;
  }

  void _handleOwnerChange() {
    if (!mounted) return;
    final owner = widget.repositories.currentUserId;
    if (_sameOwner(owner, _owner)) return;
    _owner = owner;
    final hadActiveState =
        _image != null ||
        _previewBytes != null ||
        _busy ||
        _complete ||
        _requiresRecovery;
    setState(() => _resetForAccountChange(showMessage: hadActiveState));
  }

  ResizeImage _previewProviderFor(
    Uint8List bytes,
    int cacheWidth,
    int cacheHeight,
  ) {
    final existing = _previewProvider;
    if (existing != null &&
        identical(_previewProviderBytes, bytes) &&
        _previewCacheWidth == cacheWidth &&
        _previewCacheHeight == cacheHeight) {
      return existing;
    }
    _evictPreviewProvider();
    final provider = ResizeImage(
      MemoryImage(bytes),
      width: cacheWidth,
      height: cacheHeight,
      policy: ResizeImagePolicy.fit,
    );
    _previewProvider = provider;
    _previewProviderBytes = bytes;
    _previewCacheWidth = cacheWidth;
    _previewCacheHeight = cacheHeight;
    return provider;
  }

  Future<void> _chooseImage() async {
    if (_busy) return;
    final selectionRequest = ++_selectionRequest;
    final repositories = widget.repositories;
    final owner = repositories.currentUserId;
    _owner = owner;
    setState(() => _error = null);
    late final ProgressPhotoPickResult result;
    try {
      result = await _picker.pickFromGallery();
    } on Object {
      if (!mounted ||
          selectionRequest != _selectionRequest ||
          !identical(repositories, widget.repositories) ||
          _busy) {
        return;
      }
      if (!_sameOwner(owner, repositories.currentUserId)) {
        _handleOwnerChange();
        return;
      }
      setState(
        () => _error = 'The photo picker is unavailable. Please try again.',
      );
      return;
    }
    if (!mounted ||
        selectionRequest != _selectionRequest ||
        !identical(repositories, widget.repositories) ||
        _busy) {
      return;
    }
    if (!_sameOwner(owner, repositories.currentUserId)) {
      _handleOwnerChange();
      return;
    }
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
        Uint8List? selectedBytes;
        try {
          final size = await image.length();
          if (!mounted ||
              selectionRequest != _selectionRequest ||
              !identical(repositories, widget.repositories) ||
              _busy) {
            return;
          }
          if (!_sameOwner(owner, repositories.currentUserId)) {
            _handleOwnerChange();
            return;
          }
          validateProgressPhotoSize(size);
          final readBytes = await image.readAsBytes();
          if (!mounted ||
              selectionRequest != _selectionRequest ||
              !identical(repositories, widget.repositories) ||
              _busy) {
            _zeroBufferIfUnused(readBytes);
            return;
          }
          if (!_sameOwner(owner, repositories.currentUserId)) {
            _zeroBufferIfUnused(readBytes);
            _handleOwnerChange();
            return;
          }
          if (readBytes.length != size ||
              !progressPhotoContentMatches(readBytes, mime)) {
            _zeroBufferIfUnused(readBytes);
            throw const ProgressPhotoValidationException('content');
          }
          validateProgressPhotoSize(readBytes.length);
          selectedBytes = readBytes;
          final previousBytes = _previewBytes;
          setState(() {
            _image = image;
            _previewBytes = readBytes;
            _previewMime = mime;
            _previewExtension = extension;
            _evictPreviewProvider();
            _error = null;
            _complete = false;
            _requiresRecovery = false;
          });
          selectedBytes = null;
          _zeroBufferIfUnused(previousBytes);
        } on ProgressPhotoValidationException catch (error) {
          _zeroBufferIfUnused(selectedBytes);
          if (!mounted ||
              selectionRequest != _selectionRequest ||
              !identical(repositories, widget.repositories) ||
              _busy) {
            return;
          }
          setState(
            () => _error = error.field == 'file_size_bytes'
                ? 'The image must be smaller than 10 MiB and not empty.'
                : 'The selected image is empty, too large, or does not match its file type. Choose another image.',
          );
        } on Object {
          _zeroBufferIfUnused(selectedBytes);
          if (!mounted ||
              selectionRequest != _selectionRequest ||
              !identical(repositories, widget.repositories) ||
              _busy) {
            return;
          }
          setState(
            () =>
                _error = 'This image is no longer available. Choose it again.',
          );
        }
    }
  }

  Future<void> _chooseDate() async {
    final today = _today();
    final firstDate = DateTime(1900);
    final lastDate = DateTime(today.year, today.month, today.day);
    var initialDate = DateTime(
      _captureDate.year,
      _captureDate.month,
      _captureDate.day,
    );
    if (initialDate.isBefore(firstDate)) initialDate = firstDate;
    if (initialDate.isAfter(lastDate)) initialDate = lastDate;
    final selected = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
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
    final sourceBytes = _previewBytes;
    if (_busy || image == null || sourceBytes == null) return;
    final uploadRequest = ++_uploadRequest;
    final repositories = widget.repositories;
    final ownerBefore = repositories.currentUserId;
    _owner = ownerBefore;
    _uploadingBytes = sourceBytes;
    setState(() {
      _busy = true;
      _uploadStage = ProgressPhotoUploadStage.preparing;
      _error = null;
      _complete = false;
      _requiresRecovery = false;
    });
    try {
      final extension = _previewExtension ?? _extension(image.name);
      final mime = _previewMime ?? _mimeForExtension(extension);
      if (mime == null) {
        throw const ProgressPhotoValidationException('mime_type');
      }
      final sourceSize = sourceBytes.length;
      validateProgressPhotoSize(sourceSize);
      if (!progressPhotoContentMatches(sourceBytes, mime)) {
        throw const ProgressPhotoValidationException('content');
      }
      final draft = ProgressPhotoDraft(
        captureDate: _captureDate,
        mimeType: mime,
        fileSizeBytes: sourceSize,
        fileExtension: extension,
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      );
      final lifecycle = repositories.lifecycle;
      final result = await lifecycle.createWithProgress(
        draft,
        sourceBytes,
        onStage: (stage) {
          if (!mounted ||
              uploadRequest != _uploadRequest ||
              !identical(repositories, widget.repositories) ||
              _uploadStage == stage) {
            return;
          }
          setState(() => _uploadStage = stage);
        },
      );
      if (!mounted ||
          uploadRequest != _uploadRequest ||
          !identical(repositories, widget.repositories)) {
        return;
      }
      final ownerAfter = repositories.currentUserId;
      if (!_sameOwner(ownerBefore, ownerAfter)) {
        _owner = ownerAfter;
        setState(() => _resetForAccountChange(showMessage: true));
        return;
      }
      switch (result) {
        case ProgressPhotoSuccess<ProgressPhoto>():
          setState(() {
            _clearSelection();
            _complete = true;
          });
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
      if (mounted &&
          uploadRequest == _uploadRequest &&
          identical(repositories, widget.repositories)) {
        setState(
          () => _error = error.field == 'capture_date'
              ? 'Choose today or an earlier capture date.'
              : 'The selected image is empty, too large, or does not match its file type. Choose another image.',
        );
      }
    } on Object {
      if (mounted &&
          uploadRequest == _uploadRequest &&
          identical(repositories, widget.repositories)) {
        setState(
          () => _error =
              'The image could not be read. Choose it again and retry.',
        );
      }
    } finally {
      if (identical(_uploadingBytes, sourceBytes)) {
        _uploadingBytes = null;
      }
      _zeroBufferIfUnused(sourceBytes);
      if (mounted &&
          uploadRequest == _uploadRequest &&
          identical(repositories, widget.repositories)) {
        setState(() {
          _busy = false;
          _uploadStage = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final localizations = MaterialLocalizations.of(context);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final horizontalPadding = screenWidth < 360 ? AppSpacing.md : AppSpacing.lg;
    final spokenDate = localizations.formatFullDate(_captureDate);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Add progress photo',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: AppSpacing.md,
          ),
          children: [
            Text(
              'Keep a private record of your progress.',
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'New uploads have embedded image metadata removed before they are stored. Existing photos are not changed.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            AspectRatio(
              aspectRatio: 4 / 3,
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: ColoredBox(
                  color: colors.surfaceContainerHighest,
                  child: _previewBytes == null
                      ? Semantics(
                          label: 'No photo selected',
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ExcludeSemantics(
                                  child: Icon(
                                    Icons.add_photo_alternate_outlined,
                                    size: AppIconSizes.emptyState,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                ExcludeSemantics(
                                  child: Text(
                                    'No image selected',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            final previewBytes = _previewBytes!;
                            final cacheWidth =
                                constraints.maxWidth.isFinite &&
                                    constraints.maxWidth > 0
                                ? (constraints.maxWidth * dpr).round().clamp(
                                    1,
                                    1440,
                                  )
                                : 720;
                            final cacheHeight =
                                constraints.maxHeight.isFinite &&
                                    constraints.maxHeight > 0
                                ? (constraints.maxHeight * dpr).round().clamp(
                                    1,
                                    1440,
                                  )
                                : 540;
                            return Image(
                              key: ValueKey<Uint8List>(previewBytes),
                              image: _previewProviderFor(
                                previewBytes,
                                cacheWidth,
                                cacheHeight,
                              ),
                              fit: BoxFit.cover,
                              frameBuilder: (context, child, frame, sync) {
                                if (sync || frame != null) {
                                  return Semantics(
                                    image: true,
                                    label: 'Selected photo preview',
                                    child: child,
                                  );
                                }
                                return child;
                              },
                              errorBuilder: (_, _, _) => Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(AppSpacing.md),
                                  child: Text(
                                    'Preview unavailable. This image could not be decoded.',
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton.icon(
              key: const Key('progress_photo_choose'),
              onPressed: _busy ? null : _chooseImage,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(
                  AppSizes.minimumTapTarget,
                  AppSizes.buttonHeight,
                ),
              ),
              icon: const ExcludeSemantics(
                child: Icon(
                  Icons.photo_library_outlined,
                  size: AppIconSizes.standard,
                ),
              ),
              label: Text(
                _image == null ? 'Choose from gallery' : 'Choose another image',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Semantics(
              button: true,
              label: 'Capture date, $spokenDate. Tap to change.',
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _chooseDate,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(
                    AppSizes.minimumTapTarget,
                    AppSizes.buttonHeight,
                  ),
                ),
                icon: const ExcludeSemantics(
                  child: Icon(
                    Icons.calendar_today_outlined,
                    size: AppIconSizes.standard,
                  ),
                ),
                label: ExcludeSemantics(
                  child: Builder(
                    builder: (context) => Text(
                      'Capture date · ${_dateText(_captureDate)}',
                      style: DefaultTextStyle.of(context).style.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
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
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LinearProgressIndicator(
                      semanticsLabel: _uploadStageText(_uploadStage),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      _uploadStageText(_uploadStage),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_complete) ...[
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                liveRegion: true,
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color:
                        semantic?.successContainer ?? colors.primaryContainer,
                    borderRadius: BorderRadius.circular(AppRadii.control),
                    border: Border.all(
                      color: (semantic?.success ?? colors.primary).withValues(
                        alpha: 0.35,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          Icons.check_circle_outline,
                          size: AppIconSizes.standard,
                          color:
                              semantic?.onSuccessContainer ??
                              colors.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          'Photo uploaded successfully',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color:
                                semantic?.onSuccessContainer ??
                                colors.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                liveRegion: true,
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: colors.errorContainer,
                    borderRadius: BorderRadius.circular(AppRadii.control),
                    border: Border.all(
                      color: colors.error.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          Icons.error_outline,
                          size: AppIconSizes.standard,
                          color: colors.onErrorContainer,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          _error!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            FilledButton(
              key: const Key('progress_photo_upload'),
              onPressed:
                  _busy ||
                      _complete ||
                      _requiresRecovery ||
                      _image == null ||
                      _previewBytes == null
                  ? null
                  : _upload,
              style: FilledButton.styleFrom(
                minimumSize: const Size(
                  AppSizes.minimumTapTarget,
                  AppSizes.buttonHeight,
                ),
              ),
              child: const Text('Upload photo'),
            ),
            if (_complete || _requiresRecovery) ...[
              const SizedBox(height: AppSpacing.xs),
              TextButton(
                key: const Key('progress_photo_recovery_return'),
                onPressed: () => Navigator.of(context).pop(true),
                style: TextButton.styleFrom(
                  minimumSize: const Size(
                    AppSizes.minimumTapTarget,
                    AppSizes.buttonHeight,
                  ),
                ),
                child: Text(
                  _complete
                      ? 'Return to Progress'
                      : 'Return to Progress and refresh',
                ),
              ),
            ],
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

String _uploadStageText(ProgressPhotoUploadStage? stage) => switch (stage) {
  ProgressPhotoUploadStage.preparing || null => 'Preparing photo…',
  ProgressPhotoUploadStage.sanitizing => 'Removing image metadata…',
  ProgressPhotoUploadStage.savingMetadata => 'Saving photo details…',
  ProgressPhotoUploadStage.uploading => 'Uploading securely…',
};
