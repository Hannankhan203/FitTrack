import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/progress_photo.dart';
import '../domain/progress_photo_repository.dart';
import '../domain/progress_photo_values.dart';
import 'progress_photo_picker.dart';
import 'progress_photo_upload_page.dart';

/// Small recent-photo management entry point; full history is intentionally deferred.
class ProgressPhotoSection extends StatefulWidget {
  const ProgressPhotoSection({
    required this.repositories,
    this.refreshVersion = 0,
    this.picker,
    super.key,
  });
  final ProgressPhotoRepositories repositories;
  final int refreshVersion;
  final ProgressPhotoPicker? picker;
  @override
  State<ProgressPhotoSection> createState() => _ProgressPhotoSectionState();
}

class _ProgressPhotoSectionState extends State<ProgressPhotoSection> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<(ProgressPhoto, String)> _photos = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ProgressPhotoSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshVersion != widget.refreshVersion ||
        oldWidget.repositories.currentUserId !=
            widget.repositories.currentUserId) {
      _load();
    }
  }

  Future<void> _load() async {
    final owner = widget.repositories.currentUserId;
    setState(() {
      _loading = true;
      _error = null;
      _photos = const [];
    });
    if (owner == null) {
      setState(() {
        _loading = false;
        _error = 'Sign in to manage progress photos.';
      });
      return;
    }
    final requestOwner = owner;
    final result = await widget.repositories.metadata.page(
      ProgressPhotoFilter(limit: 3),
    );
    if (!mounted || requestOwner != widget.repositories.currentUserId) return;
    if (result case ProgressPhotoFailure<ProgressPhotoPage>()) {
      setState(() {
        _loading = false;
        _error = 'Recent photos are unavailable. Retry to refresh.';
      });
      return;
    }
    final rows =
        (result as ProgressPhotoSuccess<ProgressPhotoPage>).value.photos;
    final values = <(ProgressPhoto, String)>[];
    for (final photo in rows) {
      if (!mounted || requestOwner != widget.repositories.currentUserId) return;
      final signed = await widget.repositories.storage.signedViewUrl(photo);
      if (!mounted || requestOwner != widget.repositories.currentUserId) return;
      if (signed case ProgressPhotoStorageSuccess<String>(:final value)) {
        values.add((photo, value));
      }
    }
    setState(() {
      _photos = values;
      _loading = false;
      _error = null;
    });
  }

  Future<void> _add() async {
    if (_busy) return;
    final owner = widget.repositories.currentUserId;
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ProgressPhotoUploadPage(
          repositories: widget.repositories,
          picker: widget.picker,
        ),
      ),
    );
    if (mounted &&
        owner == widget.repositories.currentUserId &&
        result == true) {
      await _load();
    }
  }

  Future<void> _edit(ProgressPhoto photo) async {
    final note = TextEditingController(text: photo.note ?? '');
    var date = photo.captureDate;
    final changed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Edit photo details'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton.icon(
                onPressed: () async {
                  final today = DateTime.now();
                  final selected = await showDatePicker(
                    context: context,
                    initialDate: date,
                    firstDate: DateTime(1900),
                    lastDate: DateTime(today.year, today.month, today.day),
                  );
                  if (selected != null) {
                    setDialogState(
                      () => date = DateTime.utc(
                        selected.year,
                        selected.month,
                        selected.day,
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text('Capture date · ${_date(date)}'),
              ),
              TextField(
                controller: note,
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
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (changed != true || !mounted) {
      note.dispose();
      return;
    }
    setState(() => _busy = true);
    final owner = widget.repositories.currentUserId;
    final result = await widget.repositories.metadata.update(
      photo.id,
      ProgressPhotoUpdate(
        captureDate: date,
        note: note.text.trim().isEmpty ? null : note.text.trim(),
      ),
      expectedUpdatedAt: photo.updatedAt,
    );
    note.dispose();
    if (!mounted) return;
    if (owner != widget.repositories.currentUserId) {
      setState(() => _busy = false);
      await _load();
      return;
    }
    setState(() {
      _busy = false;
      _error = result is ProgressPhotoFailure<ProgressPhoto>
          ? result.kind == ProgressPhotoFailureKind.conflict
                ? 'Photo details changed elsewhere. Refresh and try again.'
                : 'Photo details could not be saved. Your image is unchanged.'
          : null;
    });
    if (result is ProgressPhotoSuccess<ProgressPhoto>) await _load();
  }

  Future<void> _delete(ProgressPhoto photo) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete progress photo?'),
        content: const Text(
          'This permanently removes the photo and its saved details.',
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
    if (confirm != true || !mounted) return;
    setState(() => _busy = true);
    final owner = widget.repositories.currentUserId;
    final result = await widget.repositories.lifecycle.delete(photo);
    if (!mounted) return;
    if (owner != widget.repositories.currentUserId) {
      setState(() => _busy = false);
      await _load();
      return;
    }
    if (result is ProgressPhotoFailure<void>) {
      final message = result.kind == ProgressPhotoFailureKind.partialFailure
          ? 'The image was removed but its record needs reconciliation. Retry safely to finish cleanup.'
          : 'The photo could not be deleted. It remains listed; retry when your connection is available.';
      setState(() {
        _busy = false;
        _error = message;
      });
      return;
    }
    setState(() => _busy = false);
    await _load();
  }

  @override
  Widget build(BuildContext context) => Card(
    key: const Key('progress_photo_section'),
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Progress photos',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: AppSpacing.xs),
          const Text('Private photos for your personal progress.'),
          const SizedBox(height: AppSpacing.sm),
          FilledButton.icon(
            key: const Key('progress_photo_add'),
            onPressed: _busy ? null : _add,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: const Text('Add progress photo'),
          ),
          if (_loading)
            const LinearProgressIndicator(
              semanticsLabel: 'Loading recent photos',
            ),
          if (_error != null) ...[
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            TextButton(
              onPressed: _busy ? null : _load,
              child: const Text('Retry'),
            ),
          ],
          if (!_loading && _error == null && _photos.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: AppSpacing.sm),
              child: Text('No progress photos yet.'),
            ),
          for (final (photo, url) in _photos)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  url,
                  width: 56,
                  height: 56,
                  fit: BoxFit.cover,
                  semanticLabel: 'Progress photo preview',
                  errorBuilder: (_, _, _) => const SizedBox(
                    width: 56,
                    height: 56,
                    child: Icon(Icons.image_not_supported_outlined),
                  ),
                ),
              ),
              title: Text(_date(photo.captureDate)),
              subtitle: Text(
                photo.note?.isNotEmpty == true ? photo.note! : 'No note',
              ),
              trailing: PopupMenuButton<String>(
                tooltip: 'Photo actions',
                enabled: !_busy,
                onSelected: (value) =>
                    value == 'edit' ? _edit(photo) : _delete(photo),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit details')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
