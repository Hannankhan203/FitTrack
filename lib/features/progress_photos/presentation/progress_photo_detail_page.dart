import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_card.dart';
import '../domain/progress_photo.dart';
import '../domain/progress_photo_repository.dart';
import '../domain/progress_photo_values.dart';
import 'progress_photo_url_cache.dart';

class ProgressPhotoDetailPage extends StatefulWidget {
  const ProgressPhotoDetailPage({
    required this.photoId,
    required this.repositories,
    required this.urlCache,
    super.key,
  });

  final String photoId;
  final ProgressPhotoRepositories repositories;
  final ProgressPhotoUrlCache urlCache;

  @override
  State<ProgressPhotoDetailPage> createState() =>
      _ProgressPhotoDetailPageState();
}

class _ProgressPhotoDetailPageState extends State<ProgressPhotoDetailPage> {
  StreamSubscription<String?>? _ownerSubscription;
  ProgressPhoto? _photo;
  String? _owner;
  String? _url;
  String? _error;
  bool _loading = true;
  bool _imageRefreshTried = false;
  bool _imageRefreshScheduled = false;
  bool _busy = false;
  bool _changed = false;
  bool _canRetry = false;
  int _request = 0;
  int _imageRequest = 0;

  @override
  void initState() {
    super.initState();
    _owner = widget.repositories.currentUserId;
    _ownerSubscription = widget.repositories.authenticatedUserChanges?.listen(
      (_) => _handleOwnerChange(),
    );
    _load();
  }

  @override
  void didUpdateWidget(covariant ProgressPhotoDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repositories != widget.repositories ||
        oldWidget.urlCache != widget.urlCache ||
        oldWidget.photoId != widget.photoId) {
      unawaited(_ownerSubscription?.cancel());
      _owner = widget.repositories.currentUserId;
      _ownerSubscription = widget.repositories.authenticatedUserChanges?.listen(
        (_) => _handleOwnerChange(),
      );
      _photo = null;
      _url = null;
      _error = null;
      _imageRefreshTried = false;
      _imageRefreshScheduled = false;
      _busy = false;
      _changed = false;
      _canRetry = false;
      _imageRequest++;
      _load();
    }
  }

  @override
  void dispose() {
    _request++;
    _imageRequest++;
    unawaited(_ownerSubscription?.cancel());
    super.dispose();
  }

  void _handleOwnerChange() {
    if (!mounted) return;
    final owner = widget.repositories.currentUserId;
    if (_sameOwner(owner, _owner)) return;
    _owner = owner;
    _request++;
    _imageRequest++;
    widget.urlCache.bindOwner(owner);
    setState(() {
      _photo = null;
      _url = null;
      _loading = false;
      _busy = false;
      _canRetry = false;
      _changed = false;
      _imageRefreshScheduled = false;
      _error = 'This photo is unavailable for the current account.';
    });
  }

  bool _sameOwner(String? left, String? right) =>
      left == null ? right == null : left.toLowerCase() == right?.toLowerCase();

  Future<void> _load() async {
    final request = ++_request;
    _imageRequest++;
    final repositories = widget.repositories;
    final urlCache = widget.urlCache;
    final owner = repositories.currentUserId;
    _owner = owner;
    urlCache.bindOwner(owner);
    if (owner == null) {
      setState(() {
        _photo = null;
        _url = null;
        _loading = false;
        _canRetry = false;
        _error = 'This photo is unavailable for the current account.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _canRetry = false;
      _imageRefreshTried = false;
      _imageRefreshScheduled = false;
    });
    late final ProgressPhotoResult<ProgressPhoto?> result;
    try {
      result = await repositories.metadata.get(widget.photoId);
    } on Object {
      if (!mounted ||
          request != _request ||
          !identical(repositories, widget.repositories) ||
          !identical(urlCache, widget.urlCache)) {
        return;
      }
      setState(() {
        _photo = null;
        _url = null;
        _loading = false;
        _canRetry = true;
        _error =
            'Photo details are temporarily unavailable. Retry to load them.';
      });
      return;
    }
    if (!mounted ||
        request != _request ||
        !identical(repositories, widget.repositories) ||
        !identical(urlCache, widget.urlCache)) {
      return;
    }
    if (!_sameOwner(owner, repositories.currentUserId)) {
      _handleOwnerChange();
      return;
    }
    if (result case ProgressPhotoFailure<ProgressPhoto?>(:final kind)) {
      final retryable = _isRetryableLoadFailure(kind);
      setState(() {
        _photo = null;
        _url = null;
        _loading = false;
        _canRetry = retryable;
        _error = switch (kind) {
          ProgressPhotoFailureKind.notFound =>
            'This photo record could not be found.',
          ProgressPhotoFailureKind.unauthenticated ||
          ProgressPhotoFailureKind.ownershipMismatch ||
          ProgressPhotoFailureKind.permissionDenied =>
            'This photo is unavailable for the current account.',
          _ => 'Photo details are temporarily unavailable. Retry to load them.',
        };
      });
      return;
    }
    final photo = (result as ProgressPhotoSuccess<ProgressPhoto?>).value;
    if (photo == null) {
      setState(() {
        _photo = null;
        _url = null;
        _loading = false;
        _canRetry = false;
        _error = 'This photo record could not be found.';
      });
      return;
    }
    if (!_sameOwner(photo.ownerUserId, owner)) {
      setState(() {
        _photo = null;
        _url = null;
        _loading = false;
        _canRetry = false;
        _error = 'This photo is unavailable for the current account.';
      });
      return;
    }
    String? url;
    try {
      url = await urlCache.urlFor(photo);
    } on Object {
      url = null;
    }
    if (!mounted ||
        request != _request ||
        !identical(repositories, widget.repositories) ||
        !identical(urlCache, widget.urlCache)) {
      return;
    }
    if (!_sameOwner(owner, repositories.currentUserId)) {
      _handleOwnerChange();
      return;
    }
    setState(() {
      _photo = photo;
      _url = url;
      _loading = false;
      _canRetry = false;
      _error = null;
    });
  }

  bool _isRetryableLoadFailure(ProgressPhotoFailureKind kind) => switch (kind) {
    ProgressPhotoFailureKind.unavailable ||
    ProgressPhotoFailureKind.unexpected ||
    ProgressPhotoFailureKind.storageFailure ||
    ProgressPhotoFailureKind.partialFailure ||
    ProgressPhotoFailureKind.conflict => true,
    ProgressPhotoFailureKind.notFound ||
    ProgressPhotoFailureKind.unauthenticated ||
    ProgressPhotoFailureKind.ownershipMismatch ||
    ProgressPhotoFailureKind.permissionDenied ||
    ProgressPhotoFailureKind.invalidData => false,
  };

  Future<void> _refreshImage(String failedUrl) async {
    final photo = _photo;
    if (_imageRefreshTried || photo == null || _busy || failedUrl != _url) {
      return;
    }
    _imageRefreshTried = true;
    final request = _request;
    final imageRequest = ++_imageRequest;
    final repositories = widget.repositories;
    final urlCache = widget.urlCache;
    final owner = repositories.currentUserId;
    String? url;
    try {
      url = await urlCache.refreshAfterLoadFailure(photo, failedUrl);
    } on Object {
      url = null;
    }
    if (!mounted ||
        request != _request ||
        imageRequest != _imageRequest ||
        !identical(repositories, widget.repositories) ||
        !identical(urlCache, widget.urlCache) ||
        _photo?.id != photo.id) {
      return;
    }
    if (!_sameOwner(owner, repositories.currentUserId)) {
      _handleOwnerChange();
      return;
    }
    setState(() => _url = url);
  }

  Future<void> _edit() async {
    final photo = _photo;
    if (photo == null || _busy) return;
    final repositories = widget.repositories;
    final request = _request;
    final update = await showDialog<({DateTime captureDate, String? note})>(
      context: context,
      builder: (_) => _EditPhotoDialog(photo: photo),
    );
    if (update == null ||
        !mounted ||
        request != _request ||
        !identical(repositories, widget.repositories)) {
      return;
    }
    setState(() => _busy = true);
    final owner = repositories.currentUserId;
    late final ProgressPhotoResult<ProgressPhoto> result;
    try {
      result = await repositories.metadata.update(
        photo.id,
        ProgressPhotoUpdate(captureDate: update.captureDate, note: update.note),
        expectedUpdatedAt: photo.updatedAt,
      );
    } on Object {
      if (!mounted ||
          request != _request ||
          !identical(repositories, widget.repositories)) {
        return;
      }
      setState(() {
        _busy = false;
        _error = 'Photo details could not be saved. Your changes are still available; retry.';
      });
      return;
    }
    if (!mounted ||
        request != _request ||
        !identical(repositories, widget.repositories)) {
      return;
    }
    if (!_sameOwner(owner, repositories.currentUserId)) {
      _handleOwnerChange();
      return;
    }
    if (result case ProgressPhotoFailure<ProgressPhoto>(:final kind)) {
      setState(() {
        _busy = false;
        _error = kind == ProgressPhotoFailureKind.conflict
            ? 'Photo details changed elsewhere. Reload and retry.'
            : 'Photo details could not be saved. Your changes are still available; retry.';
      });
      return;
    }
    final updated = (result as ProgressPhotoSuccess<ProgressPhoto>).value;
    if (!_sameOwner(updated.ownerUserId, owner) ||
        updated.id != photo.id ||
        updated.storageObjectPath != photo.storageObjectPath) {
      setState(() {
        _busy = false;
        _error = 'Photo details are unavailable for this account.';
      });
      return;
    }
    setState(() {
      _photo = updated;
      _busy = false;
      _error = null;
      _changed = true;
    });
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Photo details saved.')));
    }
  }

  Future<void> _delete() async {
    final photo = _photo;
    if (photo == null || _busy) return;
    final repositories = widget.repositories;
    final request = _request;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return AlertDialog(
          title: const Text('Delete progress photo?'),
          content: const Text(
            'This permanently removes the photo and its details.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              style: TextButton.styleFrom(
                minimumSize: const Size(
                  AppSizes.minimumTapTarget,
                  AppSizes.buttonHeight,
                ),
              ),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
                minimumSize: const Size(
                  AppSizes.minimumTapTarget,
                  AppSizes.buttonHeight,
                ),
              ),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
    if (confirmed != true ||
        !mounted ||
        request != _request ||
        !identical(repositories, widget.repositories)) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final owner = repositories.currentUserId;
    late final ProgressPhotoResult<void> result;
    try {
      result = await repositories.lifecycle.delete(photo);
    } on Object {
      if (!mounted ||
          request != _request ||
          !identical(repositories, widget.repositories)) {
        return;
      }
      setState(() {
        _busy = false;
        _error = 'The photo could not be deleted. It is still available; retry when ready.';
      });
      return;
    }
    if (!mounted ||
        request != _request ||
        !identical(repositories, widget.repositories)) {
      return;
    }
    if (!_sameOwner(owner, repositories.currentUserId)) {
      _handleOwnerChange();
      return;
    }
    if (result is ProgressPhotoFailure<void>) {
      final message = result.kind == ProgressPhotoFailureKind.partialFailure
          ? 'The image was removed but its record needs recovery. Retry safely to finish cleanup.'
          : 'The photo could not be deleted. It is still available; retry when ready.';
      setState(() {
        _busy = false;
        _error = message;
      });
      return;
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  String _sizeLabel(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final localizations = MaterialLocalizations.of(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final spokenCaptureDate = photo == null
        ? ''
        : localizations.formatFullDate(photo.captureDate);
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mounted) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Photo details',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            if (photo != null)
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: AppSizes.minimumTapTarget,
                  minHeight: AppSizes.minimumTapTarget,
                ),
                child: PopupMenuButton<String>(
                  tooltip: 'Photo actions',
                  enabled: !_busy,
                  onSelected: (value) => value == 'edit' ? _edit() : _delete(),
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              Icons.edit_outlined,
                              size: AppIconSizes.standard,
                            ),
                          ),
                          SizedBox(width: AppSpacing.sm),
                          Flexible(child: Text('Edit details')),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              Icons.delete_outline,
                              size: AppIconSizes.standard,
                              color: colors.error,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Flexible(
                            child: Text(
                              'Delete photo',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.error,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        body: SafeArea(
          child: _loading
              ? Center(
                  child: Semantics(
                    liveRegion: true,
                    label: 'Loading photo details',
                    child: const CircularProgressIndicator(),
                  ),
                )
              : photo == null
              ? _UnavailableDetails(
                  message: _error ?? 'Photo details are unavailable.',
                  onRetry: _canRetry ? _load : null,
                )
              : ListView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadii.card),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest,
                        ),
                        child: _url == null
                            ? _InlineImageUnavailable(
                                message:
                                    'The saved photo image is unavailable.',
                                onRetry: _load,
                              )
                            : AspectRatio(
                                aspectRatio: 4 / 3,
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final cacheWidth =
                                        constraints.maxWidth.isFinite &&
                                            constraints.maxWidth > 0
                                        ? (constraints.maxWidth * dpr * 2)
                                              .round()
                                              .clamp(1, 2048)
                                        : 1280;
                                    final cacheHeight =
                                        constraints.maxHeight.isFinite &&
                                            constraints.maxHeight > 0
                                        ? (constraints.maxHeight * dpr * 2)
                                              .round()
                                              .clamp(1, 2048)
                                        : 1280;
                                    return InteractiveViewer(
                                      minScale: 1,
                                      maxScale: 4,
                                      child: Image(
                                        image: ResizeImage(
                                          NetworkImage(_url!),
                                          width: cacheWidth,
                                          height: cacheHeight,
                                          policy: ResizeImagePolicy.fit,
                                        ),
                                        fit: BoxFit.contain,
                                        frameBuilder: (context, child, frame, sync) {
                                          if (sync || frame != null) {
                                            return Semantics(
                                              image: true,
                                              label:
                                                  'Progress photo captured $spokenCaptureDate',
                                              child: child,
                                            );
                                          }
                                          return child;
                                        },
                                        loadingBuilder:
                                            (
                                              context,
                                              child,
                                              progress,
                                            ) => progress == null
                                            ? child
                                            : Center(
                                                child: Semantics(
                                                  liveRegion: true,
                                                  label: 'Loading progress photo image',
                                                  child:
                                                      const CircularProgressIndicator(),
                                                ),
                                              ),
                                        errorBuilder: (_, _, _) {
                                          final failedUrl = _url;
                                          if (failedUrl != null &&
                                              !_imageRefreshTried &&
                                              !_imageRefreshScheduled) {
                                            _imageRefreshScheduled = true;
                                            WidgetsBinding.instance
                                                .addPostFrameCallback(
                                                  (_) =>
                                                      _refreshImage(failedUrl),
                                                );
                                          }
                                          return _InlineImageUnavailable(
                                            message: 'The saved photo image is unavailable.',
                                            onRetry: _load,
                                          );
                                        },
                                      ),
                                    );
                                  },
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.xs,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _MetadataRow(
                            label: 'Capture date',
                            value: progressPhotoDateString(photo.captureDate),
                            semanticValue: spokenCaptureDate,
                          ),
                          const Divider(height: 1),
                          _MetadataRow(
                            label: 'Note',
                            value: photo.note?.isNotEmpty == true
                                ? photo.note!
                                : 'No note',
                          ),
                          const Divider(height: 1),
                          _MetadataRow(
                            label: 'Added',
                            value: localizations.formatMediumDate(
                              photo.createdAt.toLocal(),
                            ),
                            semanticValue: localizations.formatFullDate(
                              photo.createdAt.toLocal(),
                            ),
                          ),
                          if (photo.imageWidth != null &&
                              photo.imageHeight != null) ...[
                            const Divider(height: 1),
                            _MetadataRow(
                              label: 'Image size',
                              value:
                                  '${photo.imageWidth} × ${photo.imageHeight} px',
                            ),
                          ],
                          const Divider(height: 1),
                          _MetadataRow(
                            label: 'File size',
                            value: _sizeLabel(photo.fileSizeBytes),
                          ),
                        ],
                      ),
                    ),
                    if (_busy)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.md),
                        child: Semantics(
                          liveRegion: true,
                          child: const LinearProgressIndicator(
                            semanticsLabel: 'Saving photo changes',
                          ),
                        ),
                      ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.md),
                        child: Semantics(
                          liveRegion: true,
                          child: Container(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            decoration: BoxDecoration(
                              color: colors.errorContainer,
                              borderRadius: BorderRadius.circular(
                                AppRadii.control,
                              ),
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
                      ),
                    const SizedBox(height: AppSpacing.xl),
                  ],
                ),
        ),
      ),
    );
  }
}

class _MetadataRow extends StatelessWidget {
  const _MetadataRow({
    required this.label,
    required this.value,
    this.semanticValue,
  });
  final String label;
  final String value;
  final String? semanticValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      label: '$label: ${semanticValue ?? value}',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
              if (constraints.maxWidth < 320 || largeText) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs / 2),
                    Text(
                      value,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 116,
                    child: Text(
                      label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      value,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _EditPhotoDialog extends StatefulWidget {
  const _EditPhotoDialog({required this.photo});
  final ProgressPhoto photo;

  @override
  State<_EditPhotoDialog> createState() => _EditPhotoDialogState();
}

class _EditPhotoDialogState extends State<_EditPhotoDialog> {
  late final TextEditingController _note = TextEditingController(
    text: widget.photo.note ?? '',
  );
  late DateTime _captureDate = widget.photo.captureDate;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spokenDate = MaterialLocalizations.of(context)
        .formatFullDate(_captureDate);
    return AlertDialog(
      scrollable: true,
      title: const Text('Edit photo details'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            label: 'Capture date, $spokenDate. Tap to change.',
            child: TextButton.icon(
              onPressed: () async {
                final now = DateTime.now();
                final firstDate = DateTime(1900);
                final lastDate = DateTime(now.year, now.month, now.day);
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
              },
              style: TextButton.styleFrom(
                alignment: AlignmentDirectional.centerStart,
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
                    progressPhotoDateString(_captureDate),
                    style: DefaultTextStyle.of(context).style.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _note,
            maxLength: maxProgressPhotoNoteLength,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Personal note (optional)',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          style: TextButton.styleFrom(
            minimumSize: const Size(
              AppSizes.minimumTapTarget,
              AppSizes.buttonHeight,
            ),
          ),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (
            captureDate: _captureDate,
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
          )),
          style: FilledButton.styleFrom(
            minimumSize: const Size(
              AppSizes.minimumTapTarget,
              AppSizes.buttonHeight,
            ),
          ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _InlineImageUnavailable extends StatelessWidget {
  const _InlineImageUnavailable({required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 180),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Icon(
                  Icons.image_not_supported_outlined,
                  size: AppIconSizes.emptyState,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (onRetry != null) ...[
                const SizedBox(height: AppSpacing.xs),
                TextButton.icon(
                  onPressed: onRetry,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(
                      AppSizes.minimumTapTarget,
                      AppSizes.buttonHeight,
                    ),
                  ),
                  icon: const ExcludeSemantics(
                    child: Icon(Icons.refresh, size: AppIconSizes.standard),
                  ),
                  label: const Text('Retry'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _UnavailableDetails extends StatelessWidget {
  const _UnavailableDetails({required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.image_not_supported_outlined,
                size: AppIconSizes.emptyState,
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            if (onRetry != null)
              TextButton.icon(
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  minimumSize: const Size(
                    AppSizes.minimumTapTarget,
                    AppSizes.buttonHeight,
                  ),
                ),
                icon: const ExcludeSemantics(
                  child: Icon(Icons.refresh, size: AppIconSizes.standard),
                ),
                label: const Text('Retry'),
              ),
            TextButton(
              onPressed: Navigator.of(context).maybePop,
              style: TextButton.styleFrom(
                minimumSize: const Size(
                  AppSizes.minimumTapTarget,
                  AppSizes.buttonHeight,
                ),
              ),
              child: const Text('Back to history'),
            ),
          ],
        ),
      ),
    );
  }
}
