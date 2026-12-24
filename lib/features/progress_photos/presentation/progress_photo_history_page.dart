import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_iconography.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../domain/progress_photo.dart';
import '../domain/progress_photo_repository.dart';
import '../domain/progress_photo_values.dart';
import 'progress_photo_detail_page.dart';
import 'progress_photo_comparison_page.dart';
import 'progress_photo_picker.dart';
import 'progress_photo_upload_page.dart';
import 'progress_photo_url_cache.dart';

const progressPhotoHistoryPageSize = 30;

class ProgressPhotoHistoryPage extends StatefulWidget {
  const ProgressPhotoHistoryPage({
    required this.repositories,
    this.picker,
    this.refreshVersion = 0,
    this.visible = true,
    super.key,
  });

  final ProgressPhotoRepositories repositories;
  final ProgressPhotoPicker? picker;
  final int refreshVersion;
  final bool visible;

  @override
  State<ProgressPhotoHistoryPage> createState() =>
      _ProgressPhotoHistoryPageState();
}

class _ProgressPhotoHistoryPageState extends State<ProgressPhotoHistoryPage> {
  late final ScrollController _scrollController = ScrollController()
    ..addListener(_onScroll);
  late ProgressPhotoUrlCache _urls = _createUrlCache();
  StreamSubscription<String?>? _ownerSubscription;
  List<ProgressPhoto> _photos = const [];
  String? _owner;
  String? _error;
  DateTime? _nextDate;
  String? _nextId;
  DateTime? _fromDate;
  DateTime? _throughDate;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _changed = false;
  int _request = 0;
  int _imageGeneration = 0;

  ProgressPhotoUrlCache _createUrlCache() => ProgressPhotoUrlCache(
    storage: widget.repositories.storage,
    currentOwnerId: () => widget.repositories.currentUserId,
  );

  @override
  void initState() {
    super.initState();
    _owner = widget.repositories.currentUserId;
    _urls.bindOwner(_owner);
    _ownerSubscription = widget.repositories.authenticatedUserChanges?.listen(
      (_) => _handleOwnerChange(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadFirstPage();
    });
  }

  @override
  void didUpdateWidget(covariant ProgressPhotoHistoryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repositories != widget.repositories) {
      _request++;
      _imageGeneration++;
      unawaited(_ownerSubscription?.cancel());
      _urls.clear();
      _urls = _createUrlCache();
      _owner = widget.repositories.currentUserId;
      _urls.bindOwner(_owner);
      _changed = false;
      _ownerSubscription = widget.repositories.authenticatedUserChanges?.listen(
        (_) => _handleOwnerChange(),
      );
      _loadFirstPage();
    } else if (oldWidget.refreshVersion != widget.refreshVersion) {
      _reloadPreservingScroll();
    }
  }

  @override
  void dispose() {
    _request++;
    unawaited(_ownerSubscription?.cancel());
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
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
    _changed = false;
    _urls.bindOwner(owner);
    setState(() {
      _photos = const [];
      _error = null;
      _hasMore = false;
      _nextDate = null;
      _nextId = null;
      _loading = owner != null;
      _loadingMore = false;
    });
    if (owner == null) {
      setState(() {
        _loading = false;
        _error = 'Sign in to view progress photos.';
      });
      return;
    }
    _loadFirstPage();
  }

  Future<void> _loadFirstPage() async {
    final request = ++_request;
    final repositories = widget.repositories;
    final owner = repositories.currentUserId;
    _owner = owner;
    _urls.bindOwner(owner);
    if (owner == null) {
      setState(() {
        _photos = const [];
        _loading = false;
        _hasMore = false;
        _error = 'Sign in to view progress photos.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _loadingMore = false;
      _photos = const [];
      _nextDate = null;
      _nextId = null;
      _hasMore = false;
      _error = null;
    });
    late final ProgressPhotoResult<ProgressPhotoPage> result;
    try {
      result = await repositories.metadata.page(
        ProgressPhotoFilter(
          from: _fromDate,
          through: _throughDate,
          limit: progressPhotoHistoryPageSize,
        ),
      );
    } on Object {
      if (!mounted ||
          request != _request ||
          !identical(repositories, widget.repositories)) {
        return;
      }
      setState(() {
        _loading = false;
        _error =
            'Progress photos are temporarily unavailable. Retry to reload.';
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
        _loading = false;
        _error = _failureMessage(kind);
      });
      return;
    }
    final page = (result as ProgressPhotoSuccess<ProgressPhotoPage>).value;
    if (page.photos.any((photo) => !_sameOwner(photo.ownerUserId, owner))) {
      setState(() {
        _loading = false;
        _error = 'Photo history is unavailable for this account.';
      });
      return;
    }
    final unique = _unique(page.photos);
    setState(() {
      _photos = unique;
      _hasMore = page.hasMore;
      _nextDate = page.nextDate;
      _nextId = page.nextId;
      _loading = false;
    });
  }

  Future<void> _loadMore() async {
    if (_loading ||
        _loadingMore ||
        !_hasMore ||
        _nextDate == null ||
        _nextId == null) {
      return;
    }
    final request = _request;
    final repositories = widget.repositories;
    final owner = _owner;
    if (owner == null || !_sameOwner(owner, repositories.currentUserId)) {
      _handleOwnerChange();
      return;
    }
    final cursorDate = _nextDate!;
    final cursorId = _nextId!;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    late final ProgressPhotoResult<ProgressPhotoPage> result;
    try {
      result = await repositories.metadata.page(
        ProgressPhotoFilter(
          from: _fromDate,
          through: _throughDate,
          beforeDate: cursorDate,
          beforeId: cursorId,
          limit: progressPhotoHistoryPageSize,
        ),
      );
    } on Object {
      if (!mounted ||
          request != _request ||
          !identical(repositories, widget.repositories)) {
        return;
      }
      setState(() {
        _loadingMore = false;
        _error =
            'Progress photos are temporarily unavailable. Retry to reload.';
      });
      return;
    }
    if (!mounted ||
        request != _request ||
        !identical(repositories, widget.repositories)) {
      return;
    }
    if (owner == null || !_sameOwner(owner, repositories.currentUserId)) {
      _handleOwnerChange();
      return;
    }
    if (result case ProgressPhotoFailure<ProgressPhotoPage>(:final kind)) {
      setState(() {
        _loadingMore = false;
        _error = _failureMessage(kind);
      });
      return;
    }
    final page = (result as ProgressPhotoSuccess<ProgressPhotoPage>).value;
    if (page.photos.any((photo) => !_sameOwner(photo.ownerUserId, owner))) {
      setState(() {
        _photos = const [];
        _loadingMore = false;
        _hasMore = false;
        _error = 'Photo history is unavailable for this account.';
      });
      return;
    }
    final newRows = <ProgressPhoto>[];
    final knownIds = _photos.map((photo) => photo.id).toSet();
    for (final photo in page.photos) {
      if (knownIds.add(photo.id)) newRows.add(photo);
    }
    if (newRows.isNotEmpty && !_advances(cursorDate, cursorId, newRows.first)) {
      setState(() {
        _loadingMore = false;
        _error = 'Photo history could not advance safely. Retry loading older photos.';
      });
      return;
    }
    setState(() {
      _photos = List.unmodifiable([..._photos, ...newRows]);
      _hasMore = page.hasMore;
      _nextDate = page.nextDate;
      _nextId = page.nextId;
      _loadingMore = false;
    });
  }

  List<ProgressPhoto> _unique(Iterable<ProgressPhoto> source) {
    final seen = <String>{};
    return List.unmodifiable(source.where((photo) => seen.add(photo.id)));
  }

  bool _advances(DateTime date, String id, ProgressPhoto photo) =>
      photo.captureDate.isBefore(date) ||
      (photo.captureDate == date && photo.id.compareTo(id) < 0);

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.extentAfter < 500) unawaited(_loadMore());
  }

  Future<void> _openDetail(ProgressPhoto photo) async {
    final owner = _owner;
    final repositories = widget.repositories;
    if (owner == null) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ProgressPhotoDetailPage(
          photoId: photo.id,
          repositories: repositories,
          urlCache: _urls,
        ),
      ),
    );
    if (!mounted ||
        changed != true ||
        !identical(repositories, widget.repositories)) {
      return;
    }
    if (!_sameOwner(owner, repositories.currentUserId)) {
      _handleOwnerChange();
      return;
    }
    _changed = true;
    _urls.clear();
    setState(() => _imageGeneration++);
    await _reloadPreservingScroll();
  }

  Future<void> _openComparison() async {
    final owner = _owner;
    final repositories = widget.repositories;
    if (owner == null) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ProgressPhotoComparisonPage(
          repositories: repositories,
          urlCache: _urls,
          initialPhotos: _photos,
          initialHasMore: _hasMore,
          initialNextDate: _nextDate,
          initialNextId: _nextId,
          fromDate: _fromDate,
          throughDate: _throughDate,
        ),
      ),
    );
    if (!mounted || !identical(repositories, widget.repositories)) return;
    if (!_sameOwner(owner, repositories.currentUserId)) {
      _handleOwnerChange();
      return;
    }
    if (changed != true) return;
    _changed = true;
    _urls.clear();
    setState(() => _imageGeneration++);
    await _reloadPreservingScroll();
  }

  Future<void> _addPhoto() async {
    final owner = _owner;
    final repositories = widget.repositories;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ProgressPhotoUploadPage(
          repositories: repositories,
          picker: widget.picker,
        ),
      ),
    );
    if (!mounted ||
        saved != true ||
        !identical(repositories, widget.repositories)) {
      return;
    }
    if (!_sameOwner(owner, repositories.currentUserId)) {
      _handleOwnerChange();
      return;
    }
    _changed = true;
    await _reloadPreservingScroll();
  }

  Future<void> _reloadPreservingScroll() async {
    final offset = _scrollController.hasClients
        ? _scrollController.offset
        : 0.0;
    await _loadFirstPage();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final max = _scrollController.position.maxScrollExtent;
      _scrollController.jumpTo(offset.clamp(0.0, max));
    });
  }

  Future<void> _selectDateRange() async {
    final today = DateTime.now();
    final firstDate = DateTime(1900);
    final lastDate = DateTime(today.year, today.month, today.day);
    DateTimeRange? initialRange;
    if (_fromDate != null && _throughDate != null) {
      var start = DateTime(_fromDate!.year, _fromDate!.month, _fromDate!.day);
      var end = DateTime(
        _throughDate!.year,
        _throughDate!.month,
        _throughDate!.day,
      );
      if (start.isBefore(firstDate)) start = firstDate;
      if (start.isAfter(lastDate)) start = lastDate;
      if (end.isBefore(firstDate)) end = firstDate;
      if (end.isAfter(lastDate)) end = lastDate;
      if (start.isAfter(end)) start = end;
      initialRange = DateTimeRange(start: start, end: end);
    }
    final selected = await showDateRangePicker(
      context: context,
      firstDate: firstDate,
      lastDate: lastDate,
      initialDateRange: initialRange,
      helpText: 'Filter progress photos by capture date',
    );
    if (!mounted || selected == null) return;
    setState(() {
      _fromDate = DateTime.utc(
        selected.start.year,
        selected.start.month,
        selected.start.day,
      );
      _throughDate = DateTime.utc(
        selected.end.year,
        selected.end.month,
        selected.end.day,
      );
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    await _loadFirstPage();
  }

  Future<void> _clearDateRange() async {
    setState(() {
      _fromDate = null;
      _throughDate = null;
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    await _loadFirstPage();
  }

  String _failureMessage(ProgressPhotoFailureKind kind) => switch (kind) {
    ProgressPhotoFailureKind.unauthenticated =>
      'Sign in to view progress photos.',
    ProgressPhotoFailureKind.ownershipMismatch ||
    ProgressPhotoFailureKind.permissionDenied =>
      'Photo history is unavailable for this account.',
    ProgressPhotoFailureKind.invalidData =>
      'Some saved photo details could not be read.',
    ProgressPhotoFailureKind.notFound =>
      'Photo history is no longer available.',
    ProgressPhotoFailureKind.conflict =>
      'Photo history changed. Refresh and retry.',
    ProgressPhotoFailureKind.unavailable ||
    ProgressPhotoFailureKind.unexpected ||
    ProgressPhotoFailureKind.storageFailure ||
    ProgressPhotoFailureKind.partialFailure =>
      'Photo history is temporarily unavailable. Please retry.',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final compactAppBar = screenWidth < 520;
    final availableGalleryWidth = screenWidth - AppSpacing.md * 2;
    final galleryColumns =
        ((availableGalleryWidth + AppSpacing.sm) / (170 + AppSpacing.sm))
            .floor()
            .clamp(1, 6)
            .toInt();
    final tileWidth =
        (availableGalleryWidth - AppSpacing.sm * (galleryColumns - 1)) /
        galleryColumns;
    final textScaler = MediaQuery.textScalerOf(context);
    final footerHeight = textScaler.scale(18) + AppSpacing.sm * 2 + 8;
    final imageHeight = (tileWidth * 1.05).clamp(160.0, 260.0);
    final hasFilter = _fromDate != null || _throughDate != null;
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mounted) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Progress photo history',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            if (!compactAppBar) ...[
              IconButton(
                key: const Key('progress_photo_history_compare'),
                tooltip: 'Compare photos',
                onPressed: _loading ? null : _openComparison,
                icon: const Icon(Icons.compare_outlined),
              ),
              IconButton(
                key: const Key('progress_photo_history_filter'),
                tooltip: 'Filter photos by date',
                onPressed: _loading ? null : _selectDateRange,
                icon: const Icon(Icons.date_range_outlined),
              ),
              if (hasFilter)
                IconButton(
                  key: const Key('progress_photo_history_clear_filter'),
                  tooltip: 'Clear date filter',
                  onPressed: _loading ? null : _clearDateRange,
                  icon: const Icon(Icons.filter_alt_off_outlined),
                ),
              IconButton(
                tooltip: 'Refresh photo history',
                onPressed: _loading ? null : _loadFirstPage,
                icon: const Icon(Icons.refresh),
              ),
            ],
            IconButton(
              key: const Key('progress_photo_history_add'),
              tooltip: 'Add progress photo',
              onPressed: _addPhoto,
              icon: const Icon(Icons.add_a_photo_outlined),
            ),
            if (compactAppBar)
              PopupMenuButton<String>(
                key: const Key('progress_photo_history_more'),
                tooltip: 'More photo actions',
                onSelected: (value) {
                  switch (value) {
                    case 'compare':
                      if (!_loading) _openComparison();
                    case 'filter':
                      if (!_loading) _selectDateRange();
                    case 'clear_filter':
                      if (!_loading) _clearDateRange();
                    case 'refresh':
                      if (!_loading) _loadFirstPage();
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    key: const Key('progress_photo_history_compare'),
                    value: 'compare',
                    enabled: !_loading,
                    child: const Text('Compare photos'),
                  ),
                  PopupMenuItem(
                    key: const Key('progress_photo_history_filter'),
                    value: 'filter',
                    enabled: !_loading,
                    child: const Text('Filter photos by date'),
                  ),
                  if (hasFilter)
                    PopupMenuItem(
                      key: const Key('progress_photo_history_clear_filter'),
                      value: 'clear_filter',
                      enabled: !_loading,
                      child: const Text('Clear date filter'),
                    ),
                  PopupMenuItem(
                    value: 'refresh',
                    enabled: !_loading,
                    child: const Text('Refresh photo history'),
                  ),
                ],
              ),
          ],
        ),
        body: SafeArea(
          child: RefreshIndicator(
            onRefresh: _loadFirstPage,
            child: CustomScrollView(
              key: const Key('progress_photo_history_scroll'),
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.sm,
                      AppSpacing.md,
                      0,
                    ),
                    child: AmbientMotionHost(
                      key: const Key('progress_photos_gallery_motion_host'),
                      visible: widget.visible,
                      duration: FitTrackMotion.ambientDrift,
                      isolateRepaint: false,
                      builder: (context, sharedProgress) =>
                          FitTrackAmbientBackdrop(
                            key: const Key(
                              'progress_photos_gallery_motion_backdrop',
                            ),
                            progress: sharedProgress,
                            primaryStyle: FitTrackAmbientStyle.animatedGradient,
                            secondaryStyle: FitTrackAmbientStyle.flowingLines,
                            accentColor: theme.colorScheme.primary,
                            intensity: 0.28,
                            opacity: theme.brightness == Brightness.dark
                                ? 0.12
                                : 0.07,
                            borderRadius: BorderRadius.circular(
                              AppRadii.control,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                              vertical: AppSpacing.sm,
                            ),
                            visible: widget.visible,
                            child: Row(
                              children: [
                                ExcludeSemantics(
                                  child: Icon(
                                    Icons.photo_library_outlined,
                                    size: AppIconSizes.standard,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    'Private chronological gallery',
                                    style: theme.textTheme.titleSmall,
                                  ),
                                ),
                              ],
                            ),
                          ),
                    ),
                  ),
                ),
                if (_fromDate != null && _throughDate != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.sm,
                        AppSpacing.md,
                        0,
                      ),
                      child: Semantics(
                        label:
                            'Date filter ${progressPhotoDateString(_fromDate!)} through ${progressPhotoDateString(_throughDate!)}',
                        child: Chip(
                          avatar: const ExcludeSemantics(
                            child: Icon(
                              Icons.filter_alt_outlined,
                              size: AppIconSizes.small,
                            ),
                          ),
                          label: Text(
                            '${progressPhotoDateString(_fromDate!)} – ${progressPhotoDateString(_throughDate!)}',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_loading && _photos.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Semantics(
                        liveRegion: true,
                        label: 'Loading progress photo history',
                        child: const CircularProgressIndicator(),
                      ),
                    ),
                  )
                else if (_error != null && _photos.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _HistoryError(
                      message: _error!,
                      onRetry: _loadFirstPage,
                    ),
                  )
                else if (_photos.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _HistoryEmpty(
                      filtered: hasFilter,
                      onAdd: _addPhoto,
                      onClearFilter: hasFilter ? _clearDateRange : null,
                    ),
                  )
                else ...[
                  SliverPadding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    sliver: SliverGrid(
                      key: const Key('progress_photo_gallery_grid'),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final photo = _photos[index];
                          return _PhotoGalleryTile(
                            key: ValueKey(photo.id),
                            photo: photo,
                            urls: _urls,
                            owner: _owner,
                            imageGeneration: _imageGeneration,
                            onTap: () => _openDetail(photo),
                          );
                        },
                        childCount: _photos.length,
                        addAutomaticKeepAlives: false,
                      ),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: galleryColumns,
                        mainAxisExtent: imageHeight + footerHeight,
                        crossAxisSpacing: AppSpacing.sm,
                        mainAxisSpacing: AppSpacing.sm,
                      ),
                    ),
                  ),
                  if (_error != null)
                    SliverToBoxAdapter(
                      child: _HistoryError(
                        message: _error!,
                        onRetry: _loadMore,
                      ),
                    ),
                  if (_loadingMore)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Center(
                          child: Semantics(
                            liveRegion: true,
                            label: 'Loading older progress photos',
                            child: const CircularProgressIndicator(),
                          ),
                        ),
                      ),
                    ),
                  if (_hasMore && !_loadingMore && _error == null)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: OutlinedButton.icon(
                          key: const Key('progress_photo_load_more'),
                          onPressed: _loadMore,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(
                              AppSizes.minimumTapTarget,
                              AppSizes.buttonHeight,
                            ),
                          ),
                          icon: const ExcludeSemantics(
                            child: Icon(
                              Icons.expand_more,
                              size: AppIconSizes.standard,
                            ),
                          ),
                          label: const Text('Load older photos'),
                        ),
                      ),
                    ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.md),
                  ),
                ],
              ],
            ),
          ),
        ),
        floatingActionButton: _photos.isEmpty || _loading
            ? null
            : FloatingActionButton.extended(
                key: const Key('progress_photo_history_add_fab'),
                onPressed: _addPhoto,
                icon: const ExcludeSemantics(
                  child: Icon(
                    Icons.add_a_photo_outlined,
                    size: AppIconSizes.standard,
                  ),
                ),
                label: const Text('Add photo'),
                backgroundColor: colors.primaryContainer,
                foregroundColor: colors.onPrimaryContainer,
              ),
      ),
    );
  }
}

class _HistoryEmpty extends StatelessWidget {
  const _HistoryEmpty({this.filtered = false, this.onAdd, this.onClearFilter});

  final bool filtered;
  final VoidCallback? onAdd;
  final VoidCallback? onClearFilter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Icon(
                  Icons.photo_library_outlined,
                  size: AppIconSizes.illustration,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Semantics(
                header: true,
                child: Text(
                  filtered
                      ? 'No photos in this date range'
                      : 'No progress photos yet',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                filtered
                    ? 'Try another date range or clear the filter to view all photos.'
                    : 'Add a private photo to begin your chronological history.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                alignment: WrapAlignment.center,
                children: [
                  if (filtered && onClearFilter != null)
                    OutlinedButton.icon(
                      onPressed: onClearFilter,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(
                          AppSizes.minimumTapTarget,
                          AppSizes.buttonHeight,
                        ),
                      ),
                      icon: const ExcludeSemantics(
                        child: Icon(
                          Icons.filter_alt_off_outlined,
                          size: AppIconSizes.standard,
                        ),
                      ),
                      label: const Text('Clear date filter'),
                    ),
                  if (onAdd != null)
                    FilledButton.icon(
                      key: const Key('progress_photo_history_empty_add'),
                      onPressed: onAdd,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(
                          AppSizes.minimumTapTarget,
                          AppSizes.buttonHeight,
                        ),
                      ),
                      icon: const ExcludeSemantics(
                        child: Icon(
                          Icons.add_a_photo_outlined,
                          size: AppIconSizes.standard,
                        ),
                      ),
                      label: const Text('Add progress photo'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryError extends StatelessWidget {
  const _HistoryError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Semantics(
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(AppRadii.control),
                border: Border.all(color: colors.error.withValues(alpha: 0.35)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Icons.cloud_off_outlined,
                      size: AppIconSizes.standard,
                      color: colors.onErrorContainer,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onErrorContainer,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  TextButton.icon(
                    onPressed: onRetry,
                    style: TextButton.styleFrom(
                      foregroundColor: colors.onErrorContainer,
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
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PhotoGalleryTile extends StatefulWidget {
  const _PhotoGalleryTile({
    required this.photo,
    required this.urls,
    required this.owner,
    required this.imageGeneration,
    required this.onTap,
    super.key,
  });
  final ProgressPhoto photo;
  final ProgressPhotoUrlCache urls;
  final String? owner;
  final int imageGeneration;
  final VoidCallback onTap;
  @override
  State<_PhotoGalleryTile> createState() => _PhotoGalleryTileState();
}

class _PhotoGalleryTileState extends State<_PhotoGalleryTile> {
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
  void didUpdateWidget(covariant _PhotoGalleryTile oldWidget) {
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

  Future<void> _imageFailed(String failedUrl) async {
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final date = progressPhotoDateString(widget.photo.captureDate);
    final spokenDate = MaterialLocalizations.of(context)
        .formatFullDate(widget.photo.captureDate);
    final description =
        'Progress photo captured $spokenDate${widget.photo.note == null ? '' : ', ${widget.photo.note}'}';
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        label: description,
        child: InkWell(
          onTap: widget.onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest,
                  ),
                  child: _loading
                      ? Center(
                          child: Semantics(
                            liveRegion: true,
                            label: 'Loading photo',
                            child: const CircularProgressIndicator(),
                          ),
                        )
                      : _url == null
                      ? const _UnavailablePhoto()
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            final cacheWidth =
                                constraints.maxWidth.isFinite &&
                                    constraints.maxWidth > 0
                                ? (constraints.maxWidth * dpr).round().clamp(
                                    1,
                                    1024,
                                  )
                                : 360;
                            final cacheHeight =
                                constraints.maxHeight.isFinite &&
                                    constraints.maxHeight > 0
                                ? (constraints.maxHeight * dpr).round().clamp(
                                    1,
                                    1024,
                                  )
                                : 420;
                            return ExcludeSemantics(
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
                                        child: CircularProgressIndicator(),
                                      ),
                                errorBuilder: (_, _, _) {
                                  final failedUrl = _url;
                                  if (failedUrl != null &&
                                      !_refreshTried &&
                                      !_refreshScheduled) {
                                    _refreshScheduled = true;
                                    WidgetsBinding.instance
                                        .addPostFrameCallback(
                                          (_) => _imageFailed(failedUrl),
                                        );
                                  }
                                  return const _UnavailablePhoto();
                                },
                              ),
                            );
                          },
                        ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: ExcludeSemantics(
                  child: Text(
                    date,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UnavailablePhoto extends StatelessWidget {
  const _UnavailablePhoto();
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xs),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.broken_image_outlined,
                size: AppIconSizes.standard,
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Image unavailable',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
