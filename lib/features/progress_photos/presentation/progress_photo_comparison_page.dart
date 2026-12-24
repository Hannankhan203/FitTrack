import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../domain/progress_photo.dart';
import '../domain/progress_photo_comparison.dart';
import '../domain/progress_photo_repository.dart';
import 'progress_photo_detail_page.dart';
import 'progress_photo_url_cache.dart';

const progressPhotoComparisonPageSize = 30;

enum _ComparisonSlot { earlier, later }

class ProgressPhotoComparisonPage extends StatefulWidget {
  const ProgressPhotoComparisonPage({
    required this.repositories,
    this.urlCache,
    this.initialPhotos = const [],
    this.initialHasMore = false,
    this.initialNextDate,
    this.initialNextId,
    this.fromDate,
    this.throughDate,
    super.key,
  });

  final ProgressPhotoRepositories repositories;
  final ProgressPhotoUrlCache? urlCache;
  final List<ProgressPhoto> initialPhotos;
  final bool initialHasMore;
  final DateTime? initialNextDate;
  final String? initialNextId;
  final DateTime? fromDate;
  final DateTime? throughDate;

  @override
  State<ProgressPhotoComparisonPage> createState() =>
      _ProgressPhotoComparisonPageState();
}

class _ProgressPhotoComparisonPageState
    extends State<ProgressPhotoComparisonPage> {
  late final ScrollController _scrollController = ScrollController()
    ..addListener(_onScroll);
  late ProgressPhotoUrlCache _urls = _resolveUrlCache();
  StreamSubscription<String?>? _ownerSubscription;
  late DateTime? _fromDate = widget.fromDate;
  late DateTime? _throughDate = widget.throughDate;
  List<ProgressPhoto> _photos = const [];
  ProgressPhoto? _earlier;
  ProgressPhoto? _later;
  String? _owner;
  String? _error;
  String? _selectionMessage;
  String? _selectingPhotoId;
  DateTime? _nextDate;
  String? _nextId;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _changed = false;
  int _request = 0;
  int _selectionRequest = 0;
  int _imageGeneration = 0;

  bool get _ownsUrlCache => widget.urlCache == null;

  ProgressPhotoUrlCache _resolveUrlCache() =>
      widget.urlCache ??
      ProgressPhotoUrlCache(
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
    _photos = _ownedUnique(widget.initialPhotos, _owner);
    _hasMore = widget.initialHasMore;
    _nextDate = widget.initialNextDate;
    _nextId = widget.initialNextId;
    _loading = _photos.isEmpty && _owner != null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _photos.isEmpty) _loadFirstPage();
    });
  }

  @override
  void didUpdateWidget(covariant ProgressPhotoComparisonPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repositories != widget.repositories ||
        oldWidget.urlCache != widget.urlCache) {
      _request++;
      _selectionRequest++;
      _imageGeneration++;
      unawaited(_ownerSubscription?.cancel());
      if (oldWidget.urlCache == null) {
        _urls.clear();
      }
      _urls = _resolveUrlCache();
      _fromDate = widget.fromDate;
      _throughDate = widget.throughDate;
      _owner = widget.repositories.currentUserId;
      _urls.bindOwner(_owner);
      _earlier = null;
      _later = null;
      _selectionMessage = null;
      _selectingPhotoId = null;
      _changed = false;
      _ownerSubscription = widget.repositories.authenticatedUserChanges?.listen(
        (_) => _handleOwnerChange(),
      );
      _loadFirstPage();
    }
  }

  @override
  void dispose() {
    _request++;
    _selectionRequest++;
    unawaited(_ownerSubscription?.cancel());
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    if (_ownsUrlCache) _urls.clear();
    super.dispose();
  }

  bool _sameOwner(String? left, String? right) =>
      left == null ? right == null : left.toLowerCase() == right?.toLowerCase();

  List<ProgressPhoto> _ownedUnique(
    Iterable<ProgressPhoto> photos,
    String? owner,
  ) {
    if (owner == null) return const [];
    final seen = <String>{};
    return List.unmodifiable(
      photos.where(
        (photo) => _sameOwner(photo.ownerUserId, owner) && seen.add(photo.id),
      ),
    );
  }

  void _handleOwnerChange() {
    if (!mounted) return;
    final owner = widget.repositories.currentUserId;
    if (_sameOwner(owner, _owner)) return;
    _request++;
    _selectionRequest++;
    _imageGeneration++;
    _owner = owner;
    _changed = false;
    _urls.bindOwner(owner);
    setState(() {
      _photos = const [];
      _earlier = null;
      _later = null;
      _error = owner == null ? 'Sign in to compare progress photos.' : null;
      _selectionMessage = null;
      _selectingPhotoId = null;
      _nextDate = null;
      _nextId = null;
      _hasMore = false;
      _loadingMore = false;
      _loading = owner != null;
    });
    if (owner != null) _loadFirstPage();
  }

  Future<void> _loadFirstPage() async {
    final repositories = widget.repositories;
    final owner = repositories.currentUserId;
    final request = ++_request;
    _owner = owner;
    _urls.bindOwner(owner);
    if (owner == null) {
      setState(() {
        _photos = const [];
        _earlier = null;
        _later = null;
        _loading = false;
        _hasMore = false;
        _error = 'Sign in to compare progress photos.';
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
          limit: progressPhotoComparisonPageSize,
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
    if (!_sameOwner(owner, repositories.currentUserId)) {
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
    setState(() {
      _photos = _ownedUnique(page.photos, owner);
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
          limit: progressPhotoComparisonPageSize,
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
        _earlier = null;
        _later = null;
        _loadingMore = false;
        _hasMore = false;
        _error = 'Photo history is unavailable for this account.';
      });
      return;
    }
    final known = _photos.map((photo) => photo.id).toSet();
    final added = page.photos.where((photo) => known.add(photo.id)).toList();
    if (added.isNotEmpty && !_advances(cursorDate, cursorId, added.first)) {
      setState(() {
        _loadingMore = false;
        _error = 'Photo history could not advance safely. Retry loading older photos.';
      });
      return;
    }
    setState(() {
      _photos = List.unmodifiable([..._photos, ...added]);
      _hasMore = page.hasMore;
      _nextDate = page.nextDate;
      _nextId = page.nextId;
      _loadingMore = false;
    });
  }

  bool _advances(DateTime date, String id, ProgressPhoto photo) =>
      photo.captureDate.isBefore(date) ||
      (photo.captureDate == date && photo.id.compareTo(id) < 0);

  void _onScroll() {
    if (_scrollController.hasClients &&
        _scrollController.position.extentAfter < 450) {
      unawaited(_loadMore());
    }
  }

  Future<void> _selectPhoto(_ComparisonSlot slot, ProgressPhoto photo) async {
    if (_selectingPhotoId != null) return;
    final repositories = widget.repositories;
    final owner = repositories.currentUserId;
    if (owner == null || !_sameOwner(owner, _owner)) {
      _handleOwnerChange();
      return;
    }
    final selectionRequest = ++_selectionRequest;
    setState(() {
      _selectingPhotoId = photo.id;
      _selectionMessage = null;
    });
    late final ProgressPhotoResult<ProgressPhoto?> result;
    try {
      result = await repositories.metadata.get(photo.id);
    } on Object {
      if (!mounted ||
          selectionRequest != _selectionRequest ||
          !identical(repositories, widget.repositories)) {
        return;
      }
      setState(() {
        _selectingPhotoId = null;
        _selectionMessage =
            'This photo could not be verified. Refresh and try again.';
      });
      return;
    }
    if (!mounted ||
        selectionRequest != _selectionRequest ||
        !identical(repositories, widget.repositories)) {
      return;
    }
    if (!_sameOwner(owner, repositories.currentUserId)) {
      _handleOwnerChange();
      return;
    }
    if (result case ProgressPhotoFailure<ProgressPhoto?>(:final kind)) {
      setState(() {
        _selectingPhotoId = null;
        _selectionMessage = kind == ProgressPhotoFailureKind.notFound
            ? 'This photo is no longer available. Refresh the timeline.'
            : 'This photo could not be verified. Refresh and try again.';
      });
      return;
    }
    final current = (result as ProgressPhotoSuccess<ProgressPhoto?>).value;
    if (current == null || !_sameOwner(current.ownerUserId, owner)) {
      setState(() {
        _selectingPhotoId = null;
        _selectionMessage =
            'This photo is no longer available. Refresh the timeline.';
      });
      return;
    }
    final same = slot == _ComparisonSlot.earlier ? _later : _earlier;
    if (same?.id == current.id) {
      setState(() {
        _selectingPhotoId = null;
        _selectionMessage = 'Choose two different photos.';
      });
      return;
    }
    final incompatible = slot == _ComparisonSlot.earlier
        ? _later != null && !current.captureDate.isBefore(_later!.captureDate)
        : _earlier != null &&
              !current.captureDate.isAfter(_earlier!.captureDate);
    if (incompatible) {
      setState(() {
        _selectingPhotoId = null;
        _selectionMessage = slot == _ComparisonSlot.earlier
            ? 'The earlier photo must have an earlier capture date.'
            : 'The later photo must have a later capture date.';
      });
      return;
    }
    setState(() {
      if (slot == _ComparisonSlot.earlier) {
        _earlier = current;
      } else {
        _later = current;
      }
      _selectionMessage = null;
      _selectingPhotoId = null;
    });
  }

  Future<void> _openDetails(ProgressPhoto photo) async {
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
    if (!mounted || !identical(repositories, widget.repositories)) return;
    if (!_sameOwner(owner, repositories.currentUserId)) {
      _handleOwnerChange();
      return;
    }
    if (changed == true) {
      _changed = true;
      _urls.clear();
      setState(() => _imageGeneration++);
      await _refreshHistory();
    }
  }

  Future<void> _refreshHistory() async {
    final repositories = widget.repositories;
    final owner = repositories.currentUserId;
    if (owner == null) {
      _handleOwnerChange();
      return;
    }
    final request = ++_request;
    final selectedIds = [_earlier?.id, _later?.id].whereType<String>();
    final reads = await Future.wait(
      selectedIds.map((id) async {
        try {
          return await repositories.metadata.get(id);
        } on Object {
          return const ProgressPhotoFailure<ProgressPhoto?>(
            ProgressPhotoFailureKind.unexpected,
          );
        }
      }),
    );
    if (!mounted ||
        request != _request ||
        !identical(repositories, widget.repositories)) {
      return;
    }
    if (!_sameOwner(owner, repositories.currentUserId)) {
      _handleOwnerChange();
      return;
    }
    final refreshed = <String, ProgressPhoto>{};
    var invalidated = false;
    for (final result in reads) {
      if (result case ProgressPhotoSuccess<ProgressPhoto?>(:final value)
          when value != null && _sameOwner(value.ownerUserId, owner)) {
        refreshed[value.id] = value;
      } else {
        invalidated = true;
      }
    }
    setState(() {
      _earlier = _earlier == null ? null : refreshed[_earlier!.id];
      _later = _later == null ? null : refreshed[_later!.id];
      _selectionMessage = invalidated
          ? 'A selected photo is no longer available. Select a replacement.'
          : null;
    });
    await _loadFirstPage();
  }

  String _failureMessage(ProgressPhotoFailureKind kind) => switch (kind) {
    ProgressPhotoFailureKind.unauthenticated =>
      'Sign in to compare progress photos.',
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
    final earlier = _earlier;
    final later = _later;
    ProgressPhotoComparison? comparison;
    if (earlier != null && later != null) {
      try {
        comparison = ProgressPhotoComparison(earlier: earlier, later: later);
      } on ProgressPhotoComparisonValidationException {
        comparison = null;
      }
    }
    final timeline = chronologicalProgressPhotos(_photos);
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mounted) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Compare progress photos'),
          actions: [
            IconButton(
              key: const Key('progress_photo_comparison_refresh'),
              tooltip: 'Refresh photos and selected pair',
              onPressed: _loading ? null : _refreshHistory,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          child: CustomScrollView(
            key: const Key('progress_photo_comparison_scroll'),
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Select two photos captured on different dates. Choose an earlier photo, then a later photo.',
                        style: theme.textTheme.bodyLarge,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _SelectionSummary(
                        earlier: earlier,
                        later: later,
                        onClearEarlier: () => setState(() {
                          _earlier = null;
                          _selectionMessage = null;
                        }),
                        onClearLater: () => setState(() {
                          _later = null;
                          _selectionMessage = null;
                        }),
                      ),
                      if (_selectionMessage != null)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.sm),
                          child: Semantics(
                            liveRegion: true,
                            child: Container(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.errorContainer,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.control,
                                ),
                                border: Border.all(
                                  color: theme.colorScheme.error.withValues(
                                    alpha: 0.35,
                                  ),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ExcludeSemantics(
                                    child: Icon(
                                      Icons.error_outline,
                                      size: AppIconSizes.standard,
                                      color: theme.colorScheme.onErrorContainer,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(
                                    child: Text(
                                      _selectionMessage!,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onErrorContainer,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (comparison != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        _ComparisonView(
                          comparison: comparison,
                          urls: _urls,
                          owner: _owner,
                          imageGeneration: _imageGeneration,
                        ),
                      ],
                      const SizedBox(height: AppSpacing.lg),
                      Text('Photo timeline', style: theme.textTheme.titleLarge),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Photos are listed by capture date, oldest first.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_loading && _photos.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Semantics(
                      liveRegion: true,
                      label: 'Loading photo timeline',
                      child: const CircularProgressIndicator(),
                    ),
                  ),
                )
              else if (_error != null && _photos.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _ComparisonError(
                    message: _error!,
                    onRetry: _loadFirstPage,
                  ),
                )
              else if (_photos.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: _ComparisonEmpty(),
                )
              else ...[
                SliverList.builder(
                  itemCount: timeline.length,
                  itemBuilder: (context, index) {
                    final photo = timeline[index];
                    return _TimelinePhotoRow(
                      key: ValueKey('compare_timeline_${photo.id}'),
                      photo: photo,
                      earlierSelected: earlier?.id == photo.id,
                      laterSelected: later?.id == photo.id,
                      selecting: _selectingPhotoId == photo.id,
                      onChoose: (slot) => _selectPhoto(slot, photo),
                      onOpenDetails: () => _openDetails(photo),
                    );
                  },
                ),
                if (_error != null)
                  SliverToBoxAdapter(
                    child: _ComparisonError(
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
                          label: 'Loading older photos',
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
                        key: const Key('progress_photo_comparison_load_more'),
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
    );
  }
}

class _SelectionSummary extends StatelessWidget {
  const _SelectionSummary({
    required this.earlier,
    required this.later,
    required this.onClearEarlier,
    required this.onClearLater,
  });

  final ProgressPhoto? earlier;
  final ProgressPhoto? later;
  final VoidCallback onClearEarlier;
  final VoidCallback onClearLater;

  @override
  Widget build(BuildContext context) {
    final dates = MaterialLocalizations.of(context);
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        _SelectedPhotoChip(
          label: 'Earlier',
          photo: earlier,
          formatDate: dates.formatMediumDate,
          onClear: onClearEarlier,
        ),
        _SelectedPhotoChip(
          label: 'Later',
          photo: later,
          formatDate: dates.formatMediumDate,
          onClear: onClearLater,
        ),
      ],
    );
  }
}

class _SelectedPhotoChip extends StatelessWidget {
  const _SelectedPhotoChip({
    required this.label,
    required this.photo,
    required this.formatDate,
    required this.onClear,
  });
  final String label;
  final ProgressPhoto? photo;
  final String Function(DateTime) formatDate;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = photo != null;
    final displayText = selected
        ? '$label · ${formatDate(photo!.captureDate)}'
        : '$label photo: Not selected';
    return Semantics(
      selected: selected,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSizes.minimumTapTarget),
        child: InputChip(
          key: Key('comparison_selected_${label.toLowerCase()}'),
          selected: selected,
          selectedColor: colors.primaryContainer,
          checkmarkColor: colors.onPrimaryContainer,
          avatar: ExcludeSemantics(
            child: Icon(
              label == 'Earlier' ? Icons.first_page : Icons.last_page,
              size: AppIconSizes.small,
              color: selected
                  ? colors.onPrimaryContainer
                  : colors.onSurfaceVariant,
            ),
          ),
          label: Text(
            displayText,
            softWrap: true,
            style: theme.textTheme.labelLarge?.copyWith(
              color: selected ? colors.onPrimaryContainer : colors.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          onDeleted: selected ? onClear : null,
          deleteButtonTooltipMessage: 'Remove $label photo',
        ),
      ),
    );
  }
}

class _TimelinePhotoRow extends StatelessWidget {
  const _TimelinePhotoRow({
    required this.photo,
    required this.earlierSelected,
    required this.laterSelected,
    required this.selecting,
    required this.onChoose,
    required this.onOpenDetails,
    super.key,
  });
  final ProgressPhoto photo;
  final bool earlierSelected;
  final bool laterSelected;
  final bool selecting;
  final ValueChanged<_ComparisonSlot> onChoose;
  final VoidCallback onOpenDetails;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final localizations = MaterialLocalizations.of(context);
    final selected = earlierSelected || laterSelected;
    final selectedLabel = earlierSelected
        ? 'Earlier photo selected'
        : laterSelected
        ? 'Later photo selected'
        : null;
    final formattedDate = localizations.formatMediumDate(photo.captureDate);
    final spokenDate = localizations.formatFullDate(photo.captureDate);
    final subtitleText = selectedLabel ?? photo.note ?? 'Progress photo';

    final actions = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.xs,
      children: [
        if (selecting)
          const SizedBox(
            width: AppSizes.minimumTapTarget,
            height: AppSizes.minimumTapTarget,
            child: Center(
              child: SizedBox.square(
                dimension: AppIconSizes.standard,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: AppSizes.minimumTapTarget,
              minHeight: AppSizes.minimumTapTarget,
            ),
            child: PopupMenuButton<_ComparisonSlot>(
              tooltip: 'Select photo for comparison',
              onSelected: onChoose,
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: _ComparisonSlot.earlier,
                  child: Text(
                    earlierSelected ? 'Earlier selected' : 'Use as earlier',
                  ),
                ),
                PopupMenuItem(
                  value: _ComparisonSlot.later,
                  child: Text(
                    laterSelected ? 'Later selected' : 'Use as later',
                  ),
                ),
              ],
            ),
          ),
        IconButton(
          tooltip: 'View photo details',
          onPressed: onOpenDetails,
          style: IconButton.styleFrom(
            minimumSize: const Size(
              AppSizes.minimumTapTarget,
              AppSizes.minimumTapTarget,
            ),
          ),
          icon: const Icon(Icons.info_outline, size: AppIconSizes.standard),
        ),
      ],
    );

    final leading = ExcludeSemantics(
      child: CircleAvatar(
        backgroundColor: selected
            ? colors.primaryContainer
            : colors.surfaceContainerHighest,
        foregroundColor: selected
            ? colors.onPrimaryContainer
            : colors.onSurfaceVariant,
        child: Text(
          '${photo.captureDate.day}',
          style: theme.textTheme.labelLarge?.copyWith(
            color: selected
                ? colors.onPrimaryContainer
                : colors.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );

    final metadata = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          label: selectedLabel == null
              ? spokenDate
              : '$spokenDate, $selectedLabel',
          child: ExcludeSemantics(
            child: Text(
              formattedDate,
              style: theme.textTheme.titleMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs / 2),
        Text(
          subtitleText,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: selected ? colors.primary : colors.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ],
    );

    return Card(
      key: Key('comparison_timeline_${photo.id}'),
      margin: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
        side: BorderSide(
          color: selected
              ? colors.primary
              : colors.outlineVariant.withValues(alpha: 0.6),
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Semantics(
        selected: selected,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final largeText = MediaQuery.textScalerOf(context).scale(16) > 21;
              if (constraints.maxWidth < 400 || largeText) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        leading,
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: metadata),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: actions,
                    ),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  leading,
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: metadata),
                  const SizedBox(width: AppSpacing.sm),
                  actions,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ComparisonView extends StatelessWidget {
  const _ComparisonView({
    required this.comparison,
    required this.urls,
    required this.owner,
    required this.imageGeneration,
  });
  final ProgressPhotoComparison comparison;
  final ProgressPhotoUrlCache urls;
  final String? owner;
  final int imageGeneration;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 620;
      final earlier = _ComparisonPhotoPanel(
        label: 'Earlier photo',
        photo: comparison.earlier,
        urls: urls,
        owner: owner,
        imageGeneration: imageGeneration,
      );
      final later = _ComparisonPhotoPanel(
        label: 'Later photo',
        photo: comparison.later,
        urls: urls,
        owner: owner,
        imageGeneration: imageGeneration,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            label:
                '${comparison.elapsedCalendarDays} calendar days between photos',
            child: Text(
              _elapsedLabel(comparison.elapsedCalendarDays),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (wide)
            Row(
              key: const Key('progress_photo_comparison_wide'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: earlier),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: later),
              ],
            )
          else ...[
            Column(
              key: const Key('progress_photo_comparison_stacked'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                earlier,
                const SizedBox(height: AppSpacing.sm),
                later,
              ],
            ),
          ],
        ],
      );
    },
  );

  String _elapsedLabel(int days) {
    return '$days ${days == 1 ? 'calendar day' : 'calendar days'} between photos';
  }
}

class _ComparisonPhotoPanel extends StatefulWidget {
  const _ComparisonPhotoPanel({
    required this.label,
    required this.photo,
    required this.urls,
    required this.owner,
    required this.imageGeneration,
  });
  final String label;
  final ProgressPhoto photo;
  final ProgressPhotoUrlCache urls;
  final String? owner;
  final int imageGeneration;

  @override
  State<_ComparisonPhotoPanel> createState() => _ComparisonPhotoPanelState();
}

class _ComparisonPhotoPanelState extends State<_ComparisonPhotoPanel> {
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
  void didUpdateWidget(covariant _ComparisonPhotoPanel oldWidget) {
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

  Future<void> _refresh(String failedUrl) async {
    if (_refreshTried || !mounted || failedUrl != _url) return;
    _refreshTried = true;
    final request = ++_urlRequest;
    final photo = widget.photo;
    final urls = widget.urls;
    final owner = widget.owner;
    setState(() => _loading = true);
    String? url;
    try {
      url = await urls.refreshAfterLoadFailure(photo, failedUrl);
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
    });
  }

  Future<void> _retryImage() async {
    _refreshTried = false;
    _refreshScheduled = false;
    final currentUrl = _url;
    if (currentUrl == null) {
      if (mounted) setState(() => _loading = true);
      await _resolve();
      return;
    }
    final request = ++_urlRequest;
    final photo = widget.photo;
    final urls = widget.urls;
    final owner = widget.owner;
    setState(() => _loading = true);
    String? refreshed;
    try {
      refreshed = await urls.refreshAfterLoadFailure(photo, currentUrl);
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
    final photo = widget.photo;
    final localizations = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final mediumDate = localizations.formatMediumDate(photo.captureDate);
    final spokenDate = localizations.formatFullDate(photo.captureDate);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Semantics(
              label: '${widget.label}, $spokenDate',
              child: ExcludeSemantics(
                child: Text(
                  '${widget.label} · $mediumDate',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
          AspectRatio(
            aspectRatio: 4 / 3,
            child: ColoredBox(
              color: colors.surfaceContainerHighest,
              child: _loading
                  ? Center(
                      child: Semantics(
                        liveRegion: true,
                        label: 'Loading ${widget.label.toLowerCase()}',
                        child: const CircularProgressIndicator(),
                      ),
                    )
                  : _url == null
                  ? _ComparisonImageUnavailable(
                      label: widget.label,
                      onRetry: _retryImage,
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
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
                                label: '${widget.label}, captured $spokenDate',
                                child: child,
                              );
                            }
                            return child;
                          },
                          loadingBuilder: (context, child, progress) =>
                              progress == null
                              ? child
                              : Center(
                                  child: Semantics(
                                    liveRegion: true,
                                    label:
                                        'Loading ${widget.label.toLowerCase()}',
                                    child: const CircularProgressIndicator(),
                                  ),
                                ),
                          errorBuilder: (_, _, _) {
                            final failedUrl = _url;
                            if (failedUrl != null &&
                                !_refreshTried &&
                                !_refreshScheduled) {
                              _refreshScheduled = true;
                              WidgetsBinding.instance.addPostFrameCallback(
                                (_) => _refresh(failedUrl),
                              );
                            }
                            return _ComparisonImageUnavailable(
                              label: widget.label,
                              onRetry: _retryImage,
                            );
                          },
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ComparisonImageUnavailable extends StatelessWidget {
  const _ComparisonImageUnavailable({this.label, this.onRetry});
  final String? label;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.sm),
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
            Semantics(
              label: label == null
                  ? 'Image unavailable'
                  : '$label image unavailable',
              child: ExcludeSemantics(
                child: Text(
                  'Image unavailable',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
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
                label: const Text('Retry image'),
              ),
          ],
        ),
      ),
    );
  }
}

class _ComparisonEmpty extends StatelessWidget {
  const _ComparisonEmpty();
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.compare_outlined,
                size: AppIconSizes.illustration,
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'At least two photos with different capture dates are required to compare progress.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ComparisonError extends StatelessWidget {
  const _ComparisonError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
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
              const SizedBox(height: AppSpacing.xs),
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onErrorContainer,
                ),
              ),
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
    );
  }
}
