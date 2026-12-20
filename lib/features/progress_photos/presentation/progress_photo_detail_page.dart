import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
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
  String? _url;
  String? _error;
  bool _loading = true;
  bool _imageRefreshTried = false;
  bool _busy = false;
  bool _changed = false;
  bool _canRetry = false;
  int _request = 0;
  int _imageRequest = 0;

  @override
  void initState() {
    super.initState();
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
      _ownerSubscription = widget.repositories.authenticatedUserChanges?.listen(
        (_) => _handleOwnerChange(),
      );
      _photo = null;
      _url = null;
      _error = null;
      _imageRefreshTried = false;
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
    _request++;
    _imageRequest++;
    widget.urlCache.bindOwner(widget.repositories.currentUserId);
    setState(() {
      _photo = null;
      _url = null;
      _loading = false;
      _busy = false;
      _canRetry = false;
      _changed = false;
      _error = 'This photo is unavailable for the current account.';
    });
  }

  Future<void> _load() async {
    final request = ++_request;
    _imageRequest++;
    final repositories = widget.repositories;
    final urlCache = widget.urlCache;
    final owner = repositories.currentUserId;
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
    });
    final result = await repositories.metadata.get(widget.photoId);
    if (!mounted ||
        request != _request ||
        !identical(repositories, widget.repositories) ||
        !identical(urlCache, widget.urlCache)) {
      return;
    }
    if (owner != repositories.currentUserId) {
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
          _ =>
            'Photo details are temporarily unavailable. Retry to load them.',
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
    if (photo.ownerUserId != owner) {
      setState(() {
        _photo = null;
        _url = null;
        _loading = false;
        _canRetry = false;
        _error = 'This photo is unavailable for the current account.';
      });
      return;
    }
    final url = await urlCache.urlFor(photo);
    if (!mounted ||
        request != _request ||
        !identical(repositories, widget.repositories) ||
        !identical(urlCache, widget.urlCache)) {
      return;
    }
    if (owner != repositories.currentUserId) {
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
    final url = await urlCache.refreshAfterLoadFailure(photo, failedUrl);
    if (!mounted ||
        request != _request ||
        imageRequest != _imageRequest ||
        !identical(repositories, widget.repositories) ||
        !identical(urlCache, widget.urlCache) ||
        _photo?.id != photo.id) {
      return;
    }
    if (owner != repositories.currentUserId) {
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
    final result = await repositories.metadata.update(
      photo.id,
      ProgressPhotoUpdate(captureDate: update.captureDate, note: update.note),
      expectedUpdatedAt: photo.updatedAt,
    );
    if (!mounted ||
        request != _request ||
        !identical(repositories, widget.repositories)) {
      return;
    }
    if (owner != repositories.currentUserId) {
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
    if (updated.ownerUserId != owner ||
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
      builder: (context) => AlertDialog(
        title: const Text('Delete progress photo?'),
        content: const Text(
          'This permanently removes the photo and its details.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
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
    final result = await repositories.lifecycle.delete(photo);
    if (!mounted ||
        request != _request ||
        !identical(repositories, widget.repositories)) {
      return;
    }
    if (owner != repositories.currentUserId) {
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
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mounted) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Photo details'),
          actions: [
            if (photo != null)
              PopupMenuButton<String>(
                tooltip: 'Photo actions',
                enabled: !_busy,
                onSelected: (value) => value == 'edit' ? _edit() : _delete(),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit details')),
                  PopupMenuItem(value: 'delete', child: Text('Delete photo')),
                ],
              ),
          ],
        ),
        body: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : photo == null
              ? _UnavailableDetails(
                  message: _error ?? 'Photo details are unavailable.',
                  onRetry: _canRetry ? _load : null,
                )
              : ListView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  children: [
                    AspectRatio(
                      aspectRatio: 4 / 3,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                        ),
                        child: _url == null
                            ? _UnavailableDetails(
                                message:
                                    'The saved photo image is unavailable.',
                                onRetry: _load,
                              )
                            : Semantics(
                                label:
                                    'Progress photo captured ${progressPhotoDateString(photo.captureDate)}',
                                child: InteractiveViewer(
                                  minScale: 1,
                                  maxScale: 4,
                                  child: Image.network(
                                    _url!,
                                    fit: BoxFit.contain,
                                    loadingBuilder:
                                        (context, child, progress) =>
                                            progress == null
                                            ? child
                                            : const Center(
                                                child:
                                                    CircularProgressIndicator(),
                                              ),
                                    errorBuilder: (_, _, _) {
                                      final failedUrl = _url;
                                      if (failedUrl != null) {
                                        WidgetsBinding.instance
                                            .addPostFrameCallback(
                                              (_) => _refreshImage(failedUrl),
                                            );
                                      }
                                      return _UnavailableDetails(
                                        message: 'The saved photo image is unavailable.',
                                        onRetry: _load,
                                      );
                                    },
                                  ),
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _MetadataRow(
                      label: 'Capture date',
                      value: progressPhotoDateString(photo.captureDate),
                    ),
                    _MetadataRow(
                      label: 'Note',
                      value: photo.note?.isNotEmpty == true
                          ? photo.note!
                          : 'No note',
                    ),
                    _MetadataRow(
                      label: 'Added',
                      value: MaterialLocalizations.of(context)
                          .formatMediumDate(photo.createdAt.toLocal()),
                    ),
                    if (photo.imageWidth != null && photo.imageHeight != null)
                      _MetadataRow(
                        label: 'Image size',
                        value: '${photo.imageWidth} × ${photo.imageHeight} px',
                      ),
                    _MetadataRow(
                      label: 'File size',
                      value: _sizeLabel(photo.fileSizeBytes),
                    ),
                    if (_busy)
                      const LinearProgressIndicator(
                        semanticsLabel: 'Saving photo changes',
                      ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.md),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            _error!,
                            style: TextStyle(color: theme.colorScheme.error),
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
  const _MetadataRow({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 116,
          child: Text(label, style: Theme.of(context).textTheme.titleSmall),
        ),
        Expanded(child: Text(value)),
      ],
    ),
  );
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
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Edit photo details'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton.icon(
          onPressed: () async {
            final now = DateTime.now();
            final selected = await showDatePicker(
              context: context,
              initialDate: _captureDate,
              firstDate: DateTime(1900),
              lastDate: DateTime(now.year, now.month, now.day),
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
          icon: const Icon(Icons.calendar_today_outlined),
          label: Text(progressPhotoDateString(_captureDate)),
        ),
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
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, (
          captureDate: _captureDate,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        )),
        child: const Text('Save'),
      ),
    ],
  );
}

class _UnavailableDetails extends StatelessWidget {
  const _UnavailableDetails({required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.image_not_supported_outlined, size: 40),
          const SizedBox(height: AppSpacing.sm),
          Text(message, textAlign: TextAlign.center),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          TextButton(
            onPressed: Navigator.of(context).maybePop,
            child: const Text('Back to history'),
          ),
        ],
      ),
    ),
  );
}
