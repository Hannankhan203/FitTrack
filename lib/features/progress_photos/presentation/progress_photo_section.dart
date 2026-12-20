import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/progress_photo_repository.dart';
import 'progress_photo_history_page.dart';
import 'progress_photo_comparison_page.dart';
import 'progress_photo_picker.dart';
import 'progress_photo_upload_page.dart';

/// Compact entry point in Progress; chronological browsing lives on its page.
class ProgressPhotoSection extends StatelessWidget {
  const ProgressPhotoSection({
    required this.repositories,
    this.refreshVersion = 0,
    this.picker,
    this.onPhotosChanged,
    super.key,
  });

  final ProgressPhotoRepositories repositories;
  final int refreshVersion;
  final ProgressPhotoPicker? picker;
  final VoidCallback? onPhotosChanged;

  Future<void> _openGallery(BuildContext context) async {
    final repo = repositories;
    final owner = repo.currentUserId;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ProgressPhotoHistoryPage(
          repositories: repo,
          picker: picker,
          refreshVersion: refreshVersion,
        ),
      ),
    );
    if (context.mounted && changed == true && owner == repo.currentUserId) {
      onPhotosChanged?.call();
    }
  }

  Future<void> _addPhoto(BuildContext context) async {
    final repo = repositories;
    final owner = repo.currentUserId;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            ProgressPhotoUploadPage(repositories: repo, picker: picker),
      ),
    );
    if (context.mounted && saved == true && owner == repo.currentUserId) {
      onPhotosChanged?.call();
      await _openGallery(context);
    }
  }

  Future<void> _comparePhotos(BuildContext context) async {
    final repo = repositories;
    final owner = repo.currentUserId;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ProgressPhotoComparisonPage(
          repositories: repo,
          fromDate: null,
          throughDate: null,
        ),
      ),
    );
    if (context.mounted && changed == true && owner == repo.currentUserId) {
      onPhotosChanged?.call();
    }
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
          const Text('Your private chronological photo history.'),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              FilledButton.icon(
                key: const Key('progress_photo_view_all'),
                onPressed: () => _openGallery(context),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('View all photos'),
              ),
              OutlinedButton.icon(
                key: const Key('progress_photo_add'),
                onPressed: () => _addPhoto(context),
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('Add progress photo'),
              ),
              OutlinedButton.icon(
                key: const Key('progress_photo_compare'),
                onPressed: () => _comparePhotos(context),
                icon: const Icon(Icons.compare_outlined),
                label: const Text('Compare photos'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
