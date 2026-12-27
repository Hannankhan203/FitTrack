import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_entrance.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_card.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../domain/progress_photo.dart';
import '../domain/progress_photo_repository.dart';
import '../domain/progress_photo_values.dart';
import 'progress_photo_comparison_page.dart';
import 'progress_photo_detail_page.dart';
import 'progress_photo_history_page.dart';
import 'progress_photo_picker.dart';
import 'progress_photo_upload_page.dart';
import 'progress_photo_url_cache.dart';

const int _compactPreviewLimit = 4;
const int _visibleThumbnailCount = 3;

/// Compact entry point in Progress; chronological browsing lives on its page.
class ProgressPhotoSection extends StatefulWidget {
  const ProgressPhotoSection({
    required this.repositories,
    this.refreshVersion = 0,
    this.picker,
    this.onPhotosChanged,
    this.visible = true,
    super.key,
  });

  final ProgressPhotoRepositories repositories;
  final int refreshVersion;
  final ProgressPhotoPicker? picker;
  final VoidCallback? onPhotosChanged;
  final bool visible;

  @override
  State<ProgressPhotoSection> createState() => _ProgressPhotoSectionState();
}

class _ProgressPhotoSectionState extends State<ProgressPhotoSection> {
  late ProgressPhotoUrlCache _urls = _createUrlCache();
  StreamSubscription<String?>? _ownerSubscription;
  List<ProgressPhoto> _photos = const [];
  String? _owner;
  String? _error;
  bool _loading = true;
  bool _hasMore = false;
  int _request = 0;
  int _imageGeneration = 0;

  ProgressPhotoUrlCache _createUrlCache() => ProgressPhotoUrlCache(
    storage: widget.repositories.storage,
    currentOwnerId: () => widget.repositories.currentUserId,
  );

  bool get _canCompare =>
      _photos.map((photo) => photo.captureDate).toSet().length >= 2;

  @override
  void initState() {
    super.initState();
    _owner = widget.repositories.currentUserId;
    _urls.bindOwner(_owner);
    _ownerSubscription = widget.repositories.authenticatedUserChanges?.listen(
      (_) => _handleOwnerChange(),
    );
    _loadPreview();
  }

  @override
  void didUpdateWidget(covariant ProgressPhotoSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repositories != widget.repositories) {
      _request++;
      _imageGeneration++;
      unawaited(_ownerSubscription?.cancel());
      _urls.clear();
      _urls = _createUrlCache();
      _owner = widget.repositories.currentUserId;
      _urls.bindOwner(_owner);
      _ownerSubscription = widget.repositories.authenticatedUserChanges?.listen(
        (_) => _handleOwnerChange(),
      );
      _loadPreview();
    } else if (oldWidget.refreshVersion != widget.refreshVersion) {
      _urls.clear();
      _imageGeneration++;
      _loadPreview();
    }
  }

  @override
  void dispose() {
    _request++;
    unawaited(_ownerSubscription?.cancel());
    _urls.clear();
    super.dispose();
  }

  bool _sameOwner(String? left, String? right) =>
      left == null ? right == null : left.toLowerCase() == right?.toLowerCase();

  void _handleOwnerChange() {
    if (!mounted) return;
    final owner = widget.repositories.currentUserId;
    if (_sameOwner(owner, _owner)) return;
    _request++;
    _imageGeneration++;
    _owner = owner;
    _urls.bindOwner(owner);
    setState(() {
      _photos = const [];
      _hasMore = false;
      _error = owner == null ? 'Sign in to view progress photos.' : null;
      _loading = owner != null;
    });
    if (owner != null) {
      _loadPreview();
    }
  }

  Future<void> _loadPreview() async {
    final request = ++_request;
    final repositories = widget.repositories;
    final owner = repositories.currentUserId;
    _owner = owner;
    _urls.bindOwner(owner);
    if (owner == null) {
      setState(() {
        _photos = const [];
        _hasMore = false;
        _loading = false;
        _error = 'Sign in to view progress photos.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    late final ProgressPhotoResult<ProgressPhotoPage> result;
    try {
      result = await repositories.metadata.page(
        ProgressPhotoFilter(limit: _compactPreviewLimit),
      );
    } on Object {
      if (!mounted ||
          request != _request ||
          !identical(repositories, widget.repositories)) {
        return;
      }
      setState(() {
        _photos = const [];
        _hasMore = false;
        _loading = false;
        _error = 'Progress photos are temporarily unavailable. Please retry.';
      });
      return;
    }
    if (!mounted ||
        request != _request ||
        !identical(repositories, widget.repositories)) {
      return;
    }
    if (!_sameOwner(repositories.currentUserId, owner)) {
      _handleOwnerChange();
      return;
    }
    if (result case ProgressPhotoFailure<ProgressPhotoPage>(:final kind)) {
      setState(() {
        _photos = const [];
        _hasMore = false;
        _loading = false;
        _error = _failureMessage(kind);
      });
      return;
    }
    final page = (result as ProgressPhotoSuccess<ProgressPhotoPage>).value;
    if (page.photos.any((photo) => !_sameOwner(photo.ownerUserId, owner))) {
      setState(() {
        _photos = const [];
        _hasMore = false;
        _loading = false;
        _error = 'Progress photos are unavailable for this account.';
      });
      return;
    }
    final seen = <String>{};
    final unique = List<ProgressPhoto>.unmodifiable(
      page.photos.where((photo) => seen.add(photo.id)),
    );
    setState(() {
      _photos = unique;
      _hasMore = page.hasMore;
      _loading = false;
      _error = null;
    });
  }

  String _failureMessage(ProgressPhotoFailureKind kind) => switch (kind) {
    ProgressPhotoFailureKind.unauthenticated =>
      'Sign in to view progress photos.',
    ProgressPhotoFailureKind.ownershipMismatch ||
    ProgressPhotoFailureKind.permissionDenied =>
      'Progress photos are unavailable for this account.',
    ProgressPhotoFailureKind.invalidData =>
      'Some saved photo details could not be read.',
    ProgressPhotoFailureKind.notFound =>
      'Progress photos are no longer available.',
    ProgressPhotoFailureKind.conflict =>
      'Progress photos changed. Retry to refresh.',
    ProgressPhotoFailureKind.unavailable ||
    ProgressPhotoFailureKind.unexpected ||
    ProgressPhotoFailureKind.storageFailure ||
    ProgressPhotoFailureKind.partialFailure =>
      'Progress photos are temporarily unavailable. Please retry.',
  };

  Future<void> _openGallery() async {
    final repo = widget.repositories;
    final owner = repo.currentUserId;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ProgressPhotoHistoryPage(
          repositories: repo,
          picker: widget.picker,
          refreshVersion: widget.refreshVersion,
        ),
      ),
    );
    if (!mounted || !identical(repo, widget.repositories)) return;
    if (changed == true && _sameOwner(owner, repo.currentUserId)) {
      _urls.clear();
      _imageGeneration++;
      widget.onPhotosChanged?.call();
      await _loadPreview();
    }
  }

  Future<void> _addPhoto() async {
    final repo = widget.repositories;
    final owner = repo.currentUserId;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            ProgressPhotoUploadPage(repositories: repo, picker: widget.picker),
      ),
    );
    if (!mounted || !identical(repo, widget.repositories)) return;
    if (saved == true && _sameOwner(owner, repo.currentUserId)) {
      _urls.clear();
      _imageGeneration++;
      widget.onPhotosChanged?.call();
      await _loadPreview();
      if (mounted) await _openGallery();
    }
  }

  Future<void> _comparePhotos() async {
    final repo = widget.repositories;
    final owner = repo.currentUserId;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ProgressPhotoComparisonPage(
          repositories: repo,
          urlCache: _urls,
          fromDate: null,
          throughDate: null,
        ),
      ),
    );
    if (!mounted || !identical(repo, widget.repositories)) return;
    if (changed == true && _sameOwner(owner, repo.currentUserId)) {
      _urls.clear();
      _imageGeneration++;
      widget.onPhotosChanged?.call();
      await _loadPreview();
    }
  }

  Future<void> _openDetail(ProgressPhoto photo) async {
    final repo = widget.repositories;
    final owner = repo.currentUserId;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ProgressPhotoDetailPage(
          photoId: photo.id,
          repositories: repo,
          urlCache: _urls,
        ),
      ),
    );
    if (!mounted || !identical(repo, widget.repositories)) return;
    if (changed == true && _sameOwner(owner, repo.currentUserId)) {
      _urls.clear();
      _imageGeneration++;
      widget.onPhotosChanged?.call();
      await _loadPreview();
    }
  }

  String _statusMetadata(BuildContext context) {
    if (_loading) return 'Loading recent photos…';
    if (_error != null) return 'Status unavailable';
    if (_photos.isEmpty) return 'No photos yet';
    final countText = _hasMore
        ? '${_photos.length}+ recent photos'
        : _photos.length == 1
        ? '1 photo'
        : '${_photos.length} photos';
    final latestDate = MaterialLocalizations.of(context)
        .formatMediumDate(_photos.first.captureDate);
    return '$countText · Latest $latestDate';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final previewPhotos = _photos.take(_visibleThumbnailCount).toList();
    final canCompare = !_loading && _error == null && _canCompare;

    Widget wrapResolvedBody(Widget bodyChild, {required bool animateBodyOnly}) {
      if (!animateBodyOnly || _loading) {
        return bodyChild;
      }
      return FitTrackEntranceItem(
        offsetY: 10.0,
        child: bodyChild,
      );
    }

    return FitTrackViewportEntranceHost(
      visible: widget.visible,
      ready: !_loading,
      builder: (context, animateBodyOnly) {
        final card = AppCard(
          key: const Key('progress_photo_section'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AmbientMotionHost(
                key: const Key('progress_photos_section_motion_host'),
                visible: widget.visible,
                duration: FitTrackMotion.ambientDrift,
                isolateRepaint: false,
                builder: (context, sharedProgress) => FitTrackAmbientBackdrop(
                  key: const Key('progress_photos_section_motion_backdrop'),
                  progress: sharedProgress,
                  primaryStyle: FitTrackAmbientStyle.animatedGradient,
                  accentColor: colors.primary,
                  intensity: 0.30,
                  opacity: isDark ? 0.12 : 0.07,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  ),
                  visible: widget.visible,
                  child: SectionHeader(
                    title: 'Progress photos',
                    subtitle: 'Your private chronological photo history.',
                    metadata: _statusMetadata(context),
                    semanticHeader: true,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (_loading)
                Semantics(
                  liveRegion: true,
                  label: 'Loading progress photos',
                  child: const Column(
                    key: Key('progress_photo_section_loading'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LinearProgressIndicator(),
                      SizedBox(height: AppSpacing.sm),
                      Text('Checking your recent photos…'),
                    ],
                  ),
                )
              else if (_error != null)
                wrapResolvedBody(
                  Semantics(
                    key: const Key('progress_photo_section_error'),
                    liveRegion: true,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: colors.errorContainer,
                        borderRadius: BorderRadius.circular(AppRadii.control),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ExcludeSemantics(
                                child: Icon(
                                  Icons.cloud_off_outlined,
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
                          const SizedBox(height: AppSpacing.xs),
                          TextButton.icon(
                            key: const Key('progress_photo_section_retry'),
                            onPressed: _loadPreview,
                            style: TextButton.styleFrom(
                              foregroundColor: colors.onErrorContainer,
                              minimumSize: const Size(
                                AppSizes.minimumTapTarget,
                                AppSizes.buttonHeight,
                              ),
                            ),
                            icon: const ExcludeSemantics(
                              child: Icon(
                                Icons.refresh,
                                size: AppIconSizes.standard,
                              ),
                            ),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  animateBodyOnly: animateBodyOnly,
                )
              else if (_photos.isEmpty)
                wrapResolvedBody(
                  Semantics(
                    key: const Key('progress_photo_section_empty'),
                    label:
                        'No progress photos yet. Add your first photo to start tracking visual progress.',
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(AppRadii.control),
                        border: Border.all(
                          color: colors.outlineVariant.withValues(alpha: 0.7),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              Icons.photo_library_outlined,
                              size: AppIconSizes.standard,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: ExcludeSemantics(
                              child: Text(
                                'No progress photos yet. Add your first private photo to begin tracking visual changes over time.',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  animateBodyOnly: animateBodyOnly,
                )
              else
                wrapResolvedBody(
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final maxThumbWidth =
                          ((constraints.maxWidth -
                                      AppSpacing.sm *
                                          (previewPhotos.length - 1)) /
                                  previewPhotos.length)
                              .clamp(72.0, 128.0);
                      final thumbWidth = constraints.maxWidth < 260
                          ? constraints.maxWidth
                          : maxThumbWidth;
                      return Wrap(
                        key: const Key('progress_photo_section_thumbnails'),
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          for (final photo in previewPhotos)
                            _SectionThumbnail(
                              key: ValueKey('section_thumb_${photo.id}'),
                              photo: photo,
                              urls: _urls,
                              owner: _owner,
                              imageGeneration: _imageGeneration,
                              width: thumbWidth,
                              onTap: () => _openDetail(photo),
                            ),
                        ],
                      );
                    },
                  ),
                  animateBodyOnly: animateBodyOnly,
                ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  if (_photos.isEmpty && !_loading && _error == null) ...[
                    FilledButton.icon(
                      key: const Key('progress_photo_add'),
                      onPressed: _addPhoto,
                      icon: const ExcludeSemantics(
                        child: Icon(
                          Icons.add_photo_alternate_outlined,
                          size: AppIconSizes.standard,
                        ),
                      ),
                      label: const Text('Add progress photo'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('progress_photo_view_all'),
                      onPressed: _openGallery,
                      icon: const ExcludeSemantics(
                        child: Icon(
                          Icons.photo_library_outlined,
                          size: AppIconSizes.standard,
                        ),
                      ),
                      label: const Text('View all photos'),
                    ),
                  ] else ...[
                    FilledButton.icon(
                      key: const Key('progress_photo_view_all'),
                      onPressed: _openGallery,
                      icon: const ExcludeSemantics(
                        child: Icon(
                          Icons.photo_library_outlined,
                          size: AppIconSizes.standard,
                        ),
                      ),
                      label: const Text('View all photos'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('progress_photo_add'),
                      onPressed: _addPhoto,
                      icon: const ExcludeSemantics(
                        child: Icon(
                          Icons.add_photo_alternate_outlined,
                          size: AppIconSizes.standard,
                        ),
                      ),
                      label: const Text('Add progress photo'),
                    ),
                  ],
                  if (canCompare)
                    OutlinedButton.icon(
                      key: const Key('progress_photo_compare'),
                      onPressed: _comparePhotos,
                      icon: const ExcludeSemantics(
                        child: Icon(
                          Icons.compare_outlined,
                          size: AppIconSizes.standard,
                        ),
                      ),
                      label: const Text('Compare photos'),
                    ),
                ],
              ),
            ],
          ),
        );
        if (animateBodyOnly) {
          return card;
        }
        return FitTrackEntranceItem(
          offsetY: 10.0,
          child: card,
        );
      },
    );
  }
}

class _SectionThumbnail extends StatefulWidget {
  const _SectionThumbnail({
    required this.photo,
    required this.urls,
    required this.owner,
    required this.imageGeneration,
    required this.width,
    required this.onTap,
    super.key,
  });

  final ProgressPhoto photo;
  final ProgressPhotoUrlCache urls;
  final String? owner;
  final int imageGeneration;
  final double width;
  final VoidCallback onTap;

  @override
  State<_SectionThumbnail> createState() => _SectionThumbnailState();
}

class _SectionThumbnailState extends State<_SectionThumbnail> {
  String? _url;
  bool _loading = true;
  bool _refreshTried = false;
  bool _refreshScheduled = false;
  int _urlRequest = 0;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _SectionThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photo.id != widget.photo.id ||
        oldWidget.owner != widget.owner ||
        oldWidget.imageGeneration != widget.imageGeneration ||
        oldWidget.urls != widget.urls) {
      _urlRequest++;
      _url = null;
      _loading = true;
      _refreshTried = false;
      _refreshScheduled = false;
      _resolve();
    }
  }

  @override
  void dispose() {
    _urlRequest++;
    super.dispose();
  }

  Future<void> _resolve() async {
    final request = ++_urlRequest;
    final photo = widget.photo;
    final urls = widget.urls;
    final owner = widget.owner;
    String? url;
    try {
      url = await urls.urlFor(photo);
    } on Object {
      url = null;
    }
    if (!mounted ||
        request != _urlRequest ||
        !identical(urls, widget.urls) ||
        photo.id != widget.photo.id ||
        owner != widget.owner) {
      return;
    }
    setState(() {
      _url = url;
      _loading = false;
      _refreshScheduled = false;
    });
  }

  Future<void> _refreshImage(String failedUrl) async {
    if (_refreshTried || !mounted || failedUrl != _url) return;
    _refreshTried = true;
    final request = ++_urlRequest;
    final photo = widget.photo;
    final urls = widget.urls;
    final owner = widget.owner;
    setState(() => _loading = true);
    String? refreshed;
    try {
      refreshed = await urls.refreshAfterLoadFailure(photo, failedUrl);
    } on Object {
      refreshed = null;
    }
    if (!mounted ||
        request != _urlRequest ||
        !identical(urls, widget.urls) ||
        photo.id != widget.photo.id ||
        owner != widget.owner) {
      return;
    }
    setState(() {
      _url = refreshed;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final localizations = MaterialLocalizations.of(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final thumbHeight = (widget.width * 0.95).clamp(72.0, 112.0);
    final cacheWidth = (widget.width * dpr).round().clamp(1, 512);
    final cacheHeight = (thumbHeight * dpr).round().clamp(1, 512);
    final shortDate = progressPhotoDateString(widget.photo.captureDate);
    final announcedDate = localizations.formatFullDate(
      widget.photo.captureDate,
    );

    return SizedBox(
      width: widget.width,
      child: Semantics(
        button: true,
        label: 'Progress photo captured $announcedDate',
        child: Material(
          color: colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(AppRadii.control),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: thumbHeight,
                  child: _loading
                      ? const Center(
                          child: SizedBox.square(
                            dimension: AppIconSizes.standard,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : _url == null
                      ? ExcludeSemantics(
                          child: Center(
                            child: Icon(
                              Icons.broken_image_outlined,
                              size: AppIconSizes.standard,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ExcludeSemantics(
                          child: Image(
                            image: ResizeImage(
                              NetworkImage(_url!),
                              width: cacheWidth,
                              height: cacheHeight,
                              policy: ResizeImagePolicy.fit,
                            ),
                            fit: BoxFit.contain,
                            loadingBuilder: (context, child, progress) =>
                                progress == null
                                ? child
                                : const Center(
                                    child: SizedBox.square(
                                      dimension: AppIconSizes.standard,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  ),
                            errorBuilder: (_, _, _) {
                              final failedUrl = _url;
                              if (failedUrl != null &&
                                  !_refreshTried &&
                                  !_refreshScheduled) {
                                _refreshScheduled = true;
                                WidgetsBinding.instance.addPostFrameCallback(
                                  (_) => _refreshImage(failedUrl),
                                );
                              }
                              return Center(
                                child: Icon(
                                  Icons.broken_image_outlined,
                                  size: AppIconSizes.standard,
                                  color: colors.onSurfaceVariant,
                                ),
                              );
                            },
                          ),
                        ),
                ),
                Container(
                  color: colors.surfaceContainerLow,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                    vertical: AppSpacing.xs,
                  ),
                  child: ExcludeSemantics(
                    child: Text(
                      shortDate,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
