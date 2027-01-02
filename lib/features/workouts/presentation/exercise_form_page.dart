import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../auth/presentation/auth_repository_scope.dart';
import '../data/exercise_repository.dart';
import '../data/local_custom_exercise_media_store.dart';
import '../domain/exercise.dart';
import '../domain/exercise_category.dart';
import '../domain/exercise_repository.dart';
import 'custom_exercise_video_picker.dart';
import 'exercise_category_icons.dart';
import 'exercise_library_filter.dart';
import 'exercise_media_scope.dart';
import 'exercise_repository_scope.dart';
import 'exercise_video_player.dart';
import 'workout_load_formatting.dart';

/// Create or edit a custom exercise. Ownership is always assigned/verified by
/// the injected repository.
class ExerciseFormPage extends StatefulWidget {
  const ExerciseFormPage({
    this.initialExercise,
    this.initialCategoryId,
    super.key,
  });

  final Exercise? initialExercise;
  final String? initialCategoryId;

  @override
  State<ExerciseFormPage> createState() => _ExerciseFormPageState();
}

class _TextListEntry {
  _TextListEntry({required this.id, String text = ''})
    : controller = TextEditingController(text: text);

  final int id;
  final TextEditingController controller;

  void dispose() => controller.dispose();
}

class _ExerciseFormPageState extends State<ExerciseFormPage> {
  static const int _minInstructions = Exercise.minStrengthInstructions;
  static const int _maxInstructions = Exercise.maxInstructions;
  static const int _maxPrimaryMuscles = Exercise.maxPrimaryMuscles;
  static const int _maxSecondaryMuscles = Exercise.maxSecondaryMuscles;
  static const int _maxSafetyTips = Exercise.maxSafetyTips;
  static const int _maxCommonMistakes = Exercise.maxCommonMistakes;
  static const List<int> _restPresetSeconds = [60, 90, 120, 150, 180];

  final _formKey = GlobalKey<FormState>();
  final _basicSectionKey = GlobalKey();
  final _classificationSectionKey = GlobalKey();
  final _musclesSectionKey = GlobalKey();
  final _trainingDefaultsSectionKey = GlobalKey();
  final _instructionsSectionKey = GlobalKey();
  final _guidanceSectionKey = GlobalKey();

  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _primaryMuscleInput;
  late final TextEditingController _secondaryMuscleInput;
  late final TextEditingController _defaultRestSeconds;
  late final List<String> _primaryMuscles;
  late final List<String> _secondaryMuscles;
  late final List<_TextListEntry> _instructionEntries;
  late final List<_TextListEntry> _safetyTipEntries;
  late final List<_TextListEntry> _commonMistakeEntries;

  int _nextEntryId = 0;
  int _categorySyncCount = 0;
  int _typeSyncCount = 0;
  int _loadBasisSyncCount = 0;
  String? _categoryId;
  late ExerciseDifficulty _difficulty;
  late ExerciseType _type;
  bool _typeManuallySelected = false;
  late Set<Equipment> _equipment;
  WorkoutLoadType? _defaultLoadType;
  WorkoutLoadBasis? _defaultLoadBasis;
  bool _guidanceExpanded = false;
  bool _saving = false;
  bool _submitted = false;
  String? _primaryMuscleError;
  String? _secondaryMuscleError;
  String? _instructionsError;
  String? _safetyTipsError;
  String? _commonMistakesError;
  String? _error;

  CustomExerciseVideoAttachment? _videoAttachment;
  ResolvedCustomExerciseMedia? _resolvedVideoPreview;
  final List<CustomExerciseVideoAttachment> _stagedVideoAttachments = [];
  LocalCustomExerciseMediaStore? _boundMediaStore;
  CustomExerciseVideoPicker? _fallbackVideoPicker;
  String? _videoOwnerUserId;
  bool _pickingVideo = false;
  bool _resolvingVideoPreview = false;
  bool _savedSuccessfully = false;
  int _videoPreviewGeneration = 0;
  String? _videoError;

  bool get _editing => widget.initialExercise != null;

  bool _isCardioCategory(
    String? categoryId,
    List<ExerciseCategory> categories,
  ) {
    if (categoryId == null) return false;
    for (final category in categories) {
      if (category.id == categoryId) {
        return category.id == 'cardio' ||
            category.displayName.trim().toLowerCase() == 'cardio';
      }
    }
    return categoryId == 'cardio';
  }

  @override
  void initState() {
    super.initState();
    final exercise = widget.initialExercise;
    _name = TextEditingController(text: exercise?.name ?? '');
    _description = TextEditingController(text: exercise?.description ?? '');
    _primaryMuscleInput = TextEditingController();
    _secondaryMuscleInput = TextEditingController();
    _defaultRestSeconds = TextEditingController(
      text: exercise?.defaultRestSeconds?.toString() ?? '',
    );
    _primaryMuscles = _dedupeMuscles(exercise?.primaryMuscles ?? const []);
    _secondaryMuscles = _dedupeMuscles(exercise?.secondaryMuscles ?? const []);

    final initialSteps = exercise?.instructions ?? const <String>[];
    _instructionEntries = [
      for (final step in initialSteps)
        _TextListEntry(id: _nextEntryId++, text: step),
    ];
    if (exercise == null || !exercise.isCardio) {
      while (_instructionEntries.length < _minInstructions) {
        _instructionEntries.add(_TextListEntry(id: _nextEntryId++));
      }
    }

    _safetyTipEntries = [
      for (final tip in exercise?.safetyTips ?? const <String>[])
        _TextListEntry(id: _nextEntryId++, text: tip),
    ];
    _commonMistakeEntries = [
      for (final mistake in exercise?.commonMistakes ?? const <String>[])
        _TextListEntry(id: _nextEntryId++, text: mistake),
    ];
    _guidanceExpanded =
        _safetyTipEntries.isNotEmpty || _commonMistakeEntries.isNotEmpty;

    _categoryId = exercise?.categoryId ?? widget.initialCategoryId;
    _difficulty = exercise?.difficulty ?? ExerciseDifficulty.beginner;
    _typeManuallySelected = exercise != null;
    _type =
        exercise?.type ??
        (_categoryId == 'cardio' ? ExerciseType.cardio : ExerciseType.strength);
    _equipment = exercise?.equipment.toSet() ?? <Equipment>{Equipment.none};
    _defaultLoadType = exercise?.defaultLoadType;
    _defaultLoadBasis =
        exercise?.defaultLoadBasis == WorkoutLoadBasis.legacyUnspecified
        ? null
        : exercise?.defaultLoadBasis;
    _videoAttachment = exercise?.localVideoAttachment;
    _videoOwnerUserId = exercise?.ownerUserId;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = ExerciseRepositoryScope.of(context);
    final categories = repository.categories;
    final mediaScope = ExerciseMediaScope.maybeOf(context);
    final nextStore =
        mediaScope?.mediaStore ??
        (repository is LocalExerciseRepository
            ? repository.customMediaStore
            : null) ??
        _boundMediaStore ??
        LocalCustomExerciseMediaStore();
    final storeChanged = !identical(_boundMediaStore, nextStore);
    _boundMediaStore = nextStore;
    final resolvedOwner = _resolveActiveOwnerUserId(context);
    if (resolvedOwner != null) {
      _videoOwnerUserId = resolvedOwner;
    }
    if (storeChanged && _videoAttachment != null) {
      unawaited(_refreshVideoPreview());
    }
    if (categories.isEmpty) return;
    final current = _categoryId;
    if (current == null ||
        !categories.any((category) => category.id == current)) {
      final preferredCategory =
          widget.initialExercise?.categoryId ?? widget.initialCategoryId;
      if (preferredCategory != null &&
          categories.any((category) => category.id == preferredCategory)) {
        _categoryId = preferredCategory;
      } else {
        _categoryId = categories.first.id;
      }
      if (!_editing &&
          !_typeManuallySelected &&
          _isCardioCategory(_categoryId, categories)) {
        _type = ExerciseType.cardio;
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _primaryMuscleInput.dispose();
    _secondaryMuscleInput.dispose();
    _defaultRestSeconds.dispose();
    for (final entry in _instructionEntries) {
      entry.dispose();
    }
    for (final entry in _safetyTipEntries) {
      entry.dispose();
    }
    for (final entry in _commonMistakeEntries) {
      entry.dispose();
    }
    if (!_savedSuccessfully && _stagedVideoAttachments.isNotEmpty) {
      final store = _boundMediaStore;
      final owner = _videoOwnerUserId;
      final staged = List<CustomExerciseVideoAttachment>.of(
        _stagedVideoAttachments,
      );
      if (store != null && owner != null) {
        for (final attachment in staged) {
          unawaited(
            store.discardUnboundAttachment(
              ownerUserId: owner,
              attachment: attachment,
            ),
          );
        }
      }
    }
    super.dispose();
  }

  String? _resolveActiveOwnerUserId(BuildContext context) {
    final mediaScopeOwner = ExerciseMediaScope.maybeOf(
      context,
    )?.activeUserIdProvider?.call();
    if (mediaScopeOwner != null && mediaScopeOwner.trim().isNotEmpty) {
      return mediaScopeOwner;
    }
    final authOwner = AuthRepositoryScope.maybeControllerOf(context)?.userId;
    if (authOwner != null && authOwner.trim().isNotEmpty) {
      return authOwner;
    }
    final repository = ExerciseRepositoryScope.maybeOf(context);
    if (repository is LocalExerciseRepository) {
      final gatewayOwner = repository.customGateway?.authenticatedUserId;
      if (gatewayOwner != null && gatewayOwner.trim().isNotEmpty) {
        return gatewayOwner;
      }
    }
    return widget.initialExercise?.ownerUserId;
  }

  Future<void> _refreshVideoPreview() async {
    final attachment = _videoAttachment;
    final generation = ++_videoPreviewGeneration;
    if (attachment == null) {
      if (mounted) {
        setState(() {
          _resolvedVideoPreview = null;
          _resolvingVideoPreview = false;
        });
      }
      return;
    }
    final store = _boundMediaStore;
    if (store == null) return;
    final activeOwner = _videoOwnerUserId ?? _resolveActiveOwnerUserId(context);
    final exerciseOwner = widget.initialExercise?.ownerUserId ?? activeOwner;
    if (mounted) {
      setState(() => _resolvingVideoPreview = true);
    }
    final resolved = await store.resolvePlayableAttachment(
      activeUserId: activeOwner,
      exerciseOwnerUserId: exerciseOwner,
      attachment: attachment,
    );
    if (!mounted || generation != _videoPreviewGeneration) return;
    setState(() {
      _resolvedVideoPreview = resolved;
      _resolvingVideoPreview = false;
    });
  }

  Future<void> _pickVideo() async {
    if (_saving || _pickingVideo) return;
    FocusScope.of(context).unfocus();
    final mediaScope = ExerciseMediaScope.maybeOf(context);
    final store = _boundMediaStore ?? LocalCustomExerciseMediaStore();
    _boundMediaStore = store;
    final picker =
        mediaScope?.videoPicker ??
        (_fallbackVideoPicker ??= DeviceCustomExerciseVideoPicker());
    final ownerId = _resolveActiveOwnerUserId(context) ?? _videoOwnerUserId;
    if (ownerId == null || ownerId.trim().isEmpty) {
      setState(() {
        _videoError =
            'Sign in to attach a device-local demonstration video to this exercise.';
      });
      return;
    }
    _videoOwnerUserId = ownerId;
    setState(() {
      _pickingVideo = true;
      _videoError = null;
    });

    final pickResult = await picker.pickFromGallery();
    if (!mounted) return;

    switch (pickResult) {
      case CustomExerciseVideoPickCancelled():
        setState(() => _pickingVideo = false);
      case CustomExerciseVideoPickDenied(:final permanentlyDenied):
        setState(() {
          _pickingVideo = false;
          _videoError = permanentlyDenied
              ? 'Video library permission is denied. Enable media access in device settings to attach a video.'
              : 'Video library permission is required to select a demonstration video.';
        });
      case CustomExerciseVideoPickUnavailable():
        setState(() {
          _pickingVideo = false;
          _videoError =
              'Video selection is unavailable on this device right now.';
        });
      case CustomExerciseVideoPicked(:final video):
        try {
          final size = await video.length();
          final header = await video.readHeaderBytes();
          final imported = await store.importPickedVideo(
            ownerUserId: ownerId,
            fileName: video.name,
            fileSizeBytes: size,
            headerBytes: header,
            sourceFilePath: video.path,
            readAllBytes: video.readAsBytes,
          );
          if (!mounted) return;
          switch (imported) {
            case CustomExerciseVideoImportFailure(:final message):
              setState(() {
                _pickingVideo = false;
                _videoError = message;
              });
            case CustomExerciseVideoImportSuccess(:final attachment):
              _stagedVideoAttachments.add(attachment);
              setState(() {
                _pickingVideo = false;
                _videoError = null;
                _videoAttachment = attachment;
              });
              await _refreshVideoPreview();
          }
        } on Object {
          if (!mounted) return;
          setState(() {
            _pickingVideo = false;
            _videoError =
                'Could not read the selected video file. Please try another clip.';
          });
        }
    }
  }

  void _removeVideo() {
    if (_saving || _pickingVideo) return;
    setState(() {
      _videoAttachment = null;
      _resolvedVideoPreview = null;
      _videoError = null;
    });
  }

  Widget _buildVideoAttachmentSection(
    BuildContext context, {
    required bool canManage,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mediaScope = ExerciseMediaScope.maybeOf(context);
    final attachment = _videoAttachment;
    final preview = _resolvedVideoPreview;
    final canPick = !_saving && !_pickingVideo && canManage;

    return _FormSectionCard(
      key: const Key('exercise_form_section_video'),
      title: 'Demonstration video (optional)',
      subtitle:
          'Attach a short video from this device (MP4, MOV, or WebM up to 50 MB). Stored privately on this device and never uploaded.',
      children: [
        if (_videoError != null) ...[
          Semantics(
            liveRegion: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        Icons.error_outline,
                        size: AppIconSizes.small,
                        color: colors.onErrorContainer,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        _videoError!,
                        key: const Key('custom_exercise_video_error'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (attachment == null) ...[
          OutlinedButton.icon(
            key: const Key('custom_exercise_pick_video'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(
                AppSizes.minimumTapTarget,
                AppSizes.minimumTapTarget,
              ),
            ),
            onPressed: canPick ? _pickVideo : null,
            icon: _pickingVideo
                ? const SizedBox.square(
                    dimension: AppIconSizes.small,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.video_library_outlined),
            label: Text(_pickingVideo ? 'Importing video…' : 'Attach video'),
          ),
        ] else ...[
          if (_resolvingVideoPreview)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (preview case CustomExerciseMediaReady(
            :final absolutePath,
            :final attachment,
          ))
            ExerciseVideoPlayerCard(
              key: ValueKey('form_video_${attachment.mediaId}'),
              keyPrefix: 'custom_exercise_form_video',
              source: LocalFileVideoSource(
                absolutePath: absolutePath,
                attachment: attachment,
              ),
              backend: mediaScope?.videoPlayerBackend,
            )
          else if (preview is CustomExerciseMediaMissing)
            DecoratedBox(
              key: const Key('custom_exercise_video_missing'),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Local video file missing',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      '${attachment.fileName} could not be found on this device. Replace it or remove the attachment.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (preview is CustomExerciseMediaAccessDenied)
            DecoratedBox(
              key: const Key('custom_exercise_video_denied'),
              decoration: BoxDecoration(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(
                  'This local video cannot be accessed by the active account.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onErrorContainer,
                  ),
                ),
              ),
            )
          else if (preview is CustomExerciseMediaUnsupportedPlatform)
            DecoratedBox(
              key: const Key('custom_exercise_video_unsupported'),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(
                  '${attachment.fileName} (${attachment.formattedFileSize}) is saved on mobile or desktop installations.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              OutlinedButton.icon(
                key: const Key('custom_exercise_replace_video'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(
                    AppSizes.minimumTapTarget,
                    AppSizes.minimumTapTarget,
                  ),
                ),
                onPressed: canPick ? _pickVideo : null,
                icon: const Icon(Icons.swap_horiz_rounded),
                label: const Text('Replace video'),
              ),
              TextButton.icon(
                key: const Key('custom_exercise_remove_video'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(
                    AppSizes.minimumTapTarget,
                    AppSizes.minimumTapTarget,
                  ),
                  foregroundColor: colors.error,
                ),
                onPressed: _saving || _pickingVideo ? null : _removeVideo,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Remove video'),
              ),
            ],
          ),
        ],
      ],
    );
  }

  List<String> _dedupeMuscles(List<String> values) {
    final result = <String>[];
    for (final raw in values) {
      final cleaned = raw.trim();
      if (cleaned.isEmpty) continue;
      final exists = result.any(
        (item) => item.toLowerCase() == cleaned.toLowerCase(),
      );
      if (!exists) result.add(cleaned);
    }
    return result;
  }

  String _resolvedCategoryId(List<ExerciseCategory> categories) {
    final current = _categoryId;
    if (current != null &&
        categories.any((category) => category.id == current)) {
      return current;
    }
    return categories.first.id;
  }

  Exercise? _matchingBuiltInByName(
    ExerciseRepository repository,
    String rawName,
  ) {
    final normalized = rawName.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    for (final builtIn in repository.getAllBuiltInExercises()) {
      if (builtIn.name.trim().toLowerCase() == normalized) {
        return builtIn;
      }
    }
    return null;
  }

  List<String> _muscleSuggestions(
    ExerciseRepository repository,
    String categoryId, {
    required List<String> excluded,
    int limit = 8,
  }) {
    if (limit <= 0) return const <String>[];

    final excludedNormalized = <String>{};
    for (final selected in excluded) {
      final normalized = selected.trim().toLowerCase();
      if (normalized.isNotEmpty) {
        excludedNormalized.add(normalized);
      }
    }

    final suggestions = <String>[];
    final collectedNormalized = <String>{};

    bool collectMuscle(String muscle) {
      final trimmed = muscle.trim();
      if (trimmed.isEmpty) return false;
      final normalized = trimmed.toLowerCase();
      if (excludedNormalized.contains(normalized)) return false;
      if (!collectedNormalized.add(normalized)) return false;
      suggestions.add(trimmed);
      return suggestions.length >= limit;
    }

    void collectFrom(Iterable<Exercise> exercises) {
      if (suggestions.length >= limit) return;
      for (final exercise in exercises) {
        for (final muscle in exercise.primaryMuscles) {
          if (collectMuscle(muscle)) return;
        }
        for (final muscle in exercise.secondaryMuscles) {
          if (collectMuscle(muscle)) return;
        }
      }
    }

    collectFrom(repository.getBuiltInExercisesByCategory(categoryId));
    if (suggestions.length < limit) {
      collectFrom(repository.getAllBuiltInExercises());
    }
    return List<String>.unmodifiable(suggestions);
  }

  bool _overlapsOtherRole(String candidate, List<String> otherRoleMuscles) {
    final lower = candidate.toLowerCase();
    if (otherRoleMuscles.any((item) => item.toLowerCase() == lower)) {
      return true;
    }
    final candidateGroups = MuscleTaxonomy.resolveLabel(candidate);
    if (candidateGroups.isEmpty) return false;
    final otherGroups = MuscleTaxonomy.resolveLabels(otherRoleMuscles).toSet();
    return candidateGroups.any(otherGroups.contains);
  }

  List<String> _overlappingSecondaryLabels() {
    final primaryLower = _primaryMuscles
        .map((label) => label.toLowerCase())
        .toSet();
    final primaryGroups = MuscleTaxonomy.resolveLabels(_primaryMuscles).toSet();
    return _secondaryMuscles
        .where((label) {
          if (primaryLower.contains(label.toLowerCase())) return true;
          final resolved = MuscleTaxonomy.resolveLabel(label);
          return resolved.any(primaryGroups.contains);
        })
        .toList(growable: false);
  }

  bool _addMuscleEntries(
    String raw, {
    required bool isPrimary,
    bool showDuplicateMessage = true,
  }) {
    final parts = raw
        .split(',')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
    if (parts.isEmpty) return true;

    final target = isPrimary ? _primaryMuscles : _secondaryMuscles;
    final other = isPrimary ? _secondaryMuscles : _primaryMuscles;
    final maxAllowed = isPrimary ? _maxPrimaryMuscles : _maxSecondaryMuscles;
    String? errorMessage;
    for (final part in parts) {
      if (part.length > Exercise.maxMuscleLabelLength) {
        errorMessage =
            'Muscle names must be ${Exercise.maxMuscleLabelLength} characters or fewer.';
        break;
      }
      final duplicate = target.any(
        (existing) => existing.toLowerCase() == part.toLowerCase(),
      );
      if (duplicate) {
        if (showDuplicateMessage) {
          errorMessage = '“$part” is already added.';
        }
        continue;
      }
      if (_overlapsOtherRole(part, other)) {
        errorMessage = isPrimary
            ? '“$part” is already listed as a secondary muscle.'
            : '“$part” is already listed as a primary muscle.';
        continue;
      }
      if (target.length >= maxAllowed) {
        errorMessage = isPrimary
            ? 'Enter up to $_maxPrimaryMuscles primary muscles.'
            : 'Enter up to $_maxSecondaryMuscles secondary muscles.';
        break;
      }
      target.add(part);
    }

    setState(() {
      if (isPrimary) {
        _primaryMuscleError = errorMessage;
        if (errorMessage == null) _primaryMuscleInput.clear();
      } else {
        _secondaryMuscleError = errorMessage;
        if (errorMessage == null) _secondaryMuscleInput.clear();
      }
      _error = null;
    });
    return errorMessage == null;
  }

  void _removeMuscle(String muscle, {required bool isPrimary}) {
    final categories = ExerciseRepositoryScope.of(context).categories;
    final isCardio =
        _isCardioCategory(_resolvedCategoryId(categories), categories) &&
        _type == ExerciseType.cardio;
    setState(() {
      final target = isPrimary ? _primaryMuscles : _secondaryMuscles;
      target.removeWhere((item) => item == muscle);
      if (isPrimary) {
        _primaryMuscleError = !isCardio && _primaryMuscles.isEmpty && _submitted
            ? 'Select or add at least 1 primary muscle.'
            : null;
      } else {
        _secondaryMuscleError = null;
      }
      _error = null;
    });
  }

  Future<void> _openCanonicalMusclePicker({required bool isPrimary}) async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    final target = isPrimary ? _primaryMuscles : _secondaryMuscles;
    final other = isPrimary ? _secondaryMuscles : _primaryMuscles;
    final maxAllowed = isPrimary ? _maxPrimaryMuscles : _maxSecondaryMuscles;
    final initialSelected = MuscleTaxonomy.resolveLabels(target).toSet();
    final blockedByOther = MuscleTaxonomy.resolveLabels(other).toSet();
    final unmatchedCount = MuscleTaxonomy.resolveWithUnmatched(
      target,
    ).unmatched.length;

    final updatedSelection = await showModalBottomSheet<Set<MuscleGroup>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _CanonicalMusclePickerSheet(
        title: isPrimary
            ? 'Select primary muscle groups'
            : 'Select secondary muscle groups',
        opposingRoleLabel: isPrimary ? 'secondary' : 'primary',
        initialSelected: initialSelected,
        blockedGroups: blockedByOther,
        maxGroups: math.max(0, maxAllowed - unmatchedCount),
      ),
    );
    if (!mounted || updatedSelection == null) return;

    setState(() {
      // Remove any existing labels whose single canonical group was deselected.
      target.removeWhere((label) {
        final resolved = MuscleTaxonomy.resolveLabel(label);
        if (resolved.isEmpty) return false;
        return !resolved.every(updatedSelection.contains);
      });
      // Add display names for newly selected canonical muscle groups.
      final alreadyCovered = MuscleTaxonomy.resolveLabels(target).toSet();
      for (final group in MuscleGroup.values) {
        if (!updatedSelection.contains(group)) continue;
        if (alreadyCovered.contains(group)) continue;
        if (target.length >= maxAllowed) break;
        target.add(group.displayName);
      }
      if (isPrimary) {
        _primaryMuscleError = null;
      } else {
        _secondaryMuscleError = null;
      }
      _error = null;
    });
  }

  void _toggleEquipment(Equipment equipment, bool selected) {
    setState(() {
      if (equipment == Equipment.none) {
        _equipment = selected ? {Equipment.none} : <Equipment>{};
      } else {
        _equipment.remove(Equipment.none);
        if (selected) {
          _equipment.add(equipment);
        } else {
          _equipment.remove(equipment);
        }
      }
      _error = null;
    });
  }

  void _selectRestPreset(int? seconds) {
    setState(() {
      _defaultRestSeconds.text = seconds?.toString() ?? '';
      _error = null;
    });
    if (_submitted) {
      _formKey.currentState?.validate();
    }
  }

  void _onDefaultLoadTypeChanged(WorkoutLoadType? nextType) {
    setState(() {
      _defaultLoadType = nextType;
      if (nextType == null) {
        _defaultLoadBasis = null;
      } else if (nextType == WorkoutLoadType.mass) {
        if (_defaultLoadBasis != WorkoutLoadBasis.total &&
            _defaultLoadBasis != WorkoutLoadBasis.perHand) {
          _defaultLoadBasis = null;
        }
      } else {
        _defaultLoadBasis = WorkoutLoadBasis.notApplicable;
      }
      _loadBasisSyncCount++;
      _error = null;
    });
  }

  void _addInstructionStep() {
    if (_instructionEntries.length >= _maxInstructions) return;
    setState(() {
      _instructionEntries.add(_TextListEntry(id: _nextEntryId++));
      _instructionsError = null;
      _error = null;
    });
  }

  void _removeInstructionStep(int index, {required bool isCardio}) {
    if (!isCardio && _instructionEntries.length <= _minInstructions) return;
    if (index < 0 || index >= _instructionEntries.length) return;
    setState(() {
      final removed = _instructionEntries.removeAt(index);
      removed.dispose();
      _instructionsError = null;
      _error = null;
    });
  }

  void _moveInstructionStep(int index, int delta) {
    final target = index + delta;
    if (index < 0 ||
        index >= _instructionEntries.length ||
        target < 0 ||
        target >= _instructionEntries.length) {
      return;
    }
    setState(() {
      final entry = _instructionEntries.removeAt(index);
      _instructionEntries.insert(target, entry);
      _instructionsError = null;
      _error = null;
    });
  }

  void _addSafetyTip() {
    if (_safetyTipEntries.length >= _maxSafetyTips) return;
    setState(() {
      _guidanceExpanded = true;
      _safetyTipEntries.add(_TextListEntry(id: _nextEntryId++));
      _safetyTipsError = null;
      _error = null;
    });
  }

  void _removeSafetyTip(int index) {
    if (index < 0 || index >= _safetyTipEntries.length) return;
    setState(() {
      final removed = _safetyTipEntries.removeAt(index);
      removed.dispose();
      _safetyTipsError = null;
      _error = null;
    });
  }

  void _addCommonMistake() {
    if (_commonMistakeEntries.length >= _maxCommonMistakes) return;
    setState(() {
      _guidanceExpanded = true;
      _commonMistakeEntries.add(_TextListEntry(id: _nextEntryId++));
      _commonMistakesError = null;
      _error = null;
    });
  }

  void _removeCommonMistake(int index) {
    if (index < 0 || index >= _commonMistakeEntries.length) return;
    setState(() {
      final removed = _commonMistakeEntries.removeAt(index);
      removed.dispose();
      _commonMistakesError = null;
      _error = null;
    });
  }

  int? _parseDefaultRestSeconds() {
    final raw = _defaultRestSeconds.text.trim();
    if (raw.isEmpty) return null;
    return int.tryParse(raw);
  }

  String? _validateDefaultRestInput(String? rawValue, {required bool isCardio}) {
    if (isCardio) return null;
    final trimmed = rawValue?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final parsed = int.tryParse(trimmed);
    if (parsed == null ||
        parsed < Exercise.minDefaultRestSeconds ||
        parsed > Exercise.maxDefaultRestSeconds) {
      return 'Enter a whole number between ${Exercise.minDefaultRestSeconds} and ${Exercise.maxDefaultRestSeconds} seconds.';
    }
    return null;
  }

  void _scrollToSection(GlobalKey sectionKey) {
    final targetContext = sectionKey.currentContext;
    if (targetContext == null) return;
    Scrollable.ensureVisible(
      targetContext,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      alignment: 0.08,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final repository = ExerciseRepositoryScope.of(context);
    final categories = repository.categories;
    final selectedCategoryId = _resolvedCategoryId(categories);
    final isCardioCategory = _isCardioCategory(selectedCategoryId, categories);
    final isCardio = isCardioCategory && _type == ExerciseType.cardio;
    final cardioMismatch = isCardioCategory != (_type == ExerciseType.cardio);
    final initialExercise = widget.initialExercise;

    if (initialExercise != null &&
        !repository.canManageExercise(initialExercise)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Exercise unavailable')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(AppSpacing.lg),
            child: Text('Only your own custom exercises can be edited.'),
          ),
        ),
      );
    }

    final primarySuggestions = _muscleSuggestions(
      repository,
      selectedCategoryId,
      excluded: _primaryMuscles,
    );
    final secondarySuggestions = _muscleSuggestions(
      repository,
      selectedCategoryId,
      excluded: [..._primaryMuscles, ..._secondaryMuscles],
    );

    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit exercise' : 'Add exercise')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          autovalidateMode: _submitted
              ? AutovalidateMode.onUserInteraction
              : AutovalidateMode.disabled,
          child: SingleChildScrollView(
            key: const Key('exercise_form_scroll'),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentReading,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!repository.canManageCustomExercises) ...[
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.secondaryContainer,
                          borderRadius: BorderRadius.circular(AppRadii.control),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ExcludeSemantics(
                                child: Icon(
                                  Icons.info_outline,
                                  size: AppIconSizes.standard,
                                  color: colors.onSecondaryContainer,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  'Custom exercise management requires an authenticated account and an active connection. Your entries will not be saved locally.',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.onSecondaryContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    _FormSectionCard(
                      key: const Key('exercise_form_section_basic'),
                      sectionKey: _basicSectionKey,
                      title: 'Basic details',
                      subtitle: 'Required fields are marked with *.',
                      children: [
                        TextFormField(
                          key: const Key('custom_exercise_name'),
                          controller: _name,
                          style: theme.textTheme.titleMedium,
                          maxLength: Exercise.maxNameLength,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Exercise name *',
                            hintText: 'e.g., Incline Dumbbell Press',
                          ),
                          validator: (value) {
                            final text = value?.trim() ?? '';
                            if (text.isEmpty) return 'This field is required.';
                            if (text.length > Exercise.maxNameLength) {
                              return 'Use no more than 100 characters.';
                            }
                            return null;
                          },
                        ),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _name,
                          builder: (context, value, _) {
                            final builtInMatch = _matchingBuiltInByName(
                              repository,
                              value.text,
                            );
                            if (builtInMatch == null) {
                              return const SizedBox.shrink();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.xs,
                              ),
                              child: Semantics(
                                liveRegion: true,
                                child: DecoratedBox(
                                  key: const Key(
                                    'custom_exercise_builtin_name_warning',
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.tertiaryContainer,
                                    borderRadius: BorderRadius.circular(
                                      AppRadii.control,
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(
                                      AppSpacing.sm,
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        ExcludeSemantics(
                                          child: Icon(
                                            Icons.warning_amber_rounded,
                                            size: AppIconSizes.standard,
                                            color: colors.onTertiaryContainer,
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.sm),
                                        Expanded(
                                          child: Text(
                                            'A built-in exercise named “${builtInMatch.name}” already exists. You can still save, or choose a distinct name.',
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  color: colors
                                                      .onTertiaryContainer,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          key: const Key('custom_exercise_description'),
                          controller: _description,
                          minLines: 2,
                          maxLines: 4,
                          maxLength: Exercise.maxDescriptionLength,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Description *',
                            hintText:
                                'Summarize the movement focus and key form intent.',
                            alignLabelWithHint: true,
                          ),
                          validator: (value) {
                            final text = value?.trim() ?? '';
                            if (text.isEmpty) return 'This field is required.';
                            if (text.length > Exercise.maxDescriptionLength) {
                              return 'Use no more than 600 characters.';
                            }
                            return null;
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _FormSectionCard(
                      key: const Key('exercise_form_section_classification'),
                      sectionKey: _classificationSectionKey,
                      title: 'Classification',
                      children: [
                        KeyedSubtree(
                          key: ValueKey(
                            'custom_exercise_category_sync_$_categorySyncCount',
                          ),
                          child: DropdownButtonFormField<String>(
                            key: const Key('custom_exercise_category'),
                            initialValue: selectedCategoryId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Category *',
                            ),
                            items: [
                              for (final category in categories)
                                DropdownMenuItem(
                                  value: category.id,
                                  child: _CategoryMenuRow(category: category),
                                ),
                            ],
                            selectedItemBuilder: (context) => [
                              for (final category in categories)
                                _CategoryMenuRow(category: category),
                            ],
                            onChanged: (value) {
                              if (value == null) return;
                              final nextIsCardio = _isCardioCategory(
                                value,
                                categories,
                              );
                              setState(() {
                                _categoryId = value;
                                if (nextIsCardio) {
                                  if (_type != ExerciseType.cardio) {
                                    _type = ExerciseType.cardio;
                                    _typeSyncCount++;
                                  }
                                  if (_primaryMuscles.length <=
                                      _maxPrimaryMuscles) {
                                    _primaryMuscleError = null;
                                  }
                                  if (_instructionEntries.length <=
                                      _maxInstructions) {
                                    _instructionsError = null;
                                  }
                                } else {
                                  if (_type == ExerciseType.cardio) {
                                    _type = ExerciseType.strength;
                                    _typeSyncCount++;
                                  }
                                  while (_instructionEntries.length <
                                      _minInstructions) {
                                    _instructionEntries.add(
                                      _TextListEntry(id: _nextEntryId++),
                                    );
                                  }
                                }
                                _error = null;
                              });
                              if (_submitted) {
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  if (mounted) {
                                    _formKey.currentState?.validate();
                                  }
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final textScale = math.max(
                              1.0,
                              MediaQuery.textScalerOf(context).scale(14) / 14,
                            );
                            final sideBySide =
                                constraints.maxWidth >= 420 && textScale < 1.5;
                            final difficultyField =
                                DropdownButtonFormField<ExerciseDifficulty>(
                                  key: const Key('custom_exercise_difficulty'),
                                  initialValue: _difficulty,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Difficulty *',
                                  ),
                                  items: [
                                    for (final value
                                        in ExerciseDifficulty.values)
                                      DropdownMenuItem(
                                        value: value,
                                        child: Text(
                                          exerciseDifficultyLabel(value),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (value) {
                                    if (value == null) return;
                                    setState(() {
                                      _difficulty = value;
                                      _error = null;
                                    });
                                  },
                                );
                            final typeField = KeyedSubtree(
                              key: ValueKey(
                                'custom_exercise_type_sync_$_typeSyncCount',
                              ),
                              child: DropdownButtonFormField<ExerciseType>(
                                key: const Key('custom_exercise_type'),
                                initialValue: _type,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Exercise type *',
                                ),
                                items: [
                                  for (final value in ExerciseType.values)
                                    DropdownMenuItem(
                                      value: value,
                                      child: Text(
                                        _typeLabel(value),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: (value) {
                                  if (value == null) return;
                                  final hasCardioCategory = categories.any(
                                    (category) => category.id == 'cardio',
                                  );
                                  setState(() {
                                    _type = value;
                                    _typeManuallySelected = true;
                                    if (value == ExerciseType.cardio &&
                                        hasCardioCategory &&
                                        !_isCardioCategory(
                                          _categoryId,
                                          categories,
                                        )) {
                                      _categoryId = 'cardio';
                                      _categorySyncCount++;
                                      if (_primaryMuscles.length <=
                                          _maxPrimaryMuscles) {
                                        _primaryMuscleError = null;
                                      }
                                      if (_instructionEntries.length <=
                                          _maxInstructions) {
                                        _instructionsError = null;
                                      }
                                    } else if (value != ExerciseType.cardio) {
                                      while (_instructionEntries.length <
                                          _minInstructions) {
                                        _instructionEntries.add(
                                          _TextListEntry(id: _nextEntryId++),
                                        );
                                      }
                                    }
                                    _error = null;
                                  });
                                },
                              ),
                            );
                            if (sideBySide) {
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: difficultyField),
                                  const SizedBox(width: AppSpacing.md),
                                  Expanded(child: typeField),
                                ],
                              );
                            }
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                difficultyField,
                                const SizedBox(height: AppSpacing.md),
                                typeField,
                              ],
                            );
                          },
                        ),
                        if (cardioMismatch) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              isCardioCategory
                                  ? 'Cardio category requires the Cardio exercise type. Choose a non-cardio category or switch Exercise type back to Cardio.'
                                  : 'Cardio exercise type requires the Cardio category.',
                              key: const Key(
                                'custom_exercise_cardio_compatibility_error',
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.error,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _FormSectionCard(
                      key: const Key('exercise_form_section_muscles'),
                      sectionKey: _musclesSectionKey,
                      title: 'Muscles targeted',
                      subtitle:
                          'Select suggestions, browse canonical muscle groups, or add custom muscle names.',
                      children: [
                        _MuscleEditorSubsection(
                          title: isCardio
                              ? 'Primary muscles (optional)'
                              : 'Primary muscles *',
                          inputLabel: 'Add primary muscle',
                          statusLabel: isCardio
                              ? (_primaryMuscles.isEmpty
                                    ? 'Optional · none selected'
                                    : 'Optional · ${_primaryMuscles.length} of $_maxPrimaryMuscles selected')
                              : 'Required · ${_primaryMuscles.length} of $_maxPrimaryMuscles selected',
                          selectedMuscles: _primaryMuscles,
                          suggestions: primarySuggestions,
                          controller: _primaryMuscleInput,
                          fieldKey: const Key(
                            'custom_exercise_primary_muscles',
                          ),
                          addButtonKey: const Key('add_primary_muscle'),
                          browseButtonKey: const Key('browse_primary_muscles'),
                          suggestionsKey: const Key(
                            'primary_muscle_suggestions',
                          ),
                          hintText: 'e.g., Chest',
                          inlineError: _primaryMuscleError,
                          canEdit: !_saving,
                          canAdd:
                              !_saving &&
                              _primaryMuscles.length < _maxPrimaryMuscles,
                          onInputChanged: () {
                            if (_primaryMuscleError != null) {
                              setState(() => _primaryMuscleError = null);
                            }
                          },
                          onAddSubmitted: (value) =>
                              _addMuscleEntries(value, isPrimary: true),
                          onRemoveMuscle: (muscle) =>
                              _removeMuscle(muscle, isPrimary: true),
                          onSelectSuggestion: (muscle) =>
                              _addMuscleEntries(muscle, isPrimary: true),
                          onBrowseCanonical: () =>
                              _openCanonicalMusclePicker(isPrimary: true),
                          validator: (value) {
                            if (!isCardio &&
                                _primaryMuscles.isEmpty &&
                                (value?.trim().isEmpty ?? true)) {
                              return 'This field is required.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        _MuscleEditorSubsection(
                          title: 'Secondary muscles (optional)',
                          inputLabel: 'Add secondary muscle',
                          statusLabel: _secondaryMuscles.isEmpty
                              ? 'Optional · none selected'
                              : 'Optional · ${_secondaryMuscles.length} of $_maxSecondaryMuscles selected',
                          selectedMuscles: _secondaryMuscles,
                          suggestions: secondarySuggestions,
                          controller: _secondaryMuscleInput,
                          fieldKey: const Key(
                            'custom_exercise_secondary_muscles',
                          ),
                          addButtonKey: const Key('add_secondary_muscle'),
                          browseButtonKey: const Key(
                            'browse_secondary_muscles',
                          ),
                          suggestionsKey: const Key(
                            'secondary_muscle_suggestions',
                          ),
                          hintText: 'e.g., Triceps',
                          inlineError: _secondaryMuscleError,
                          canEdit: !_saving,
                          canAdd:
                              !_saving &&
                              _secondaryMuscles.length < _maxSecondaryMuscles,
                          onInputChanged: () {
                            if (_secondaryMuscleError != null) {
                              setState(() => _secondaryMuscleError = null);
                            }
                          },
                          onAddSubmitted: (value) =>
                              _addMuscleEntries(value, isPrimary: false),
                          onRemoveMuscle: (muscle) =>
                              _removeMuscle(muscle, isPrimary: false),
                          onSelectSuggestion: (muscle) =>
                              _addMuscleEntries(muscle, isPrimary: false),
                          onBrowseCanonical: () =>
                              _openCanonicalMusclePicker(isPrimary: false),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _FormSectionCard(
                      key: const Key('exercise_form_section_equipment'),
                      title: 'Equipment',
                      subtitle: isCardio
                          ? 'Optional. Select any equipment used, or leave none selected.'
                          : 'Select all required equipment. Selecting No equipment clears other choices.',
                      children: [
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            for (final equipment in Equipment.values)
                              FilterChip(
                                key: Key('equipment_chip_${equipment.name}'),
                                avatar: ExcludeSemantics(
                                  child: Icon(
                                    _equipmentIcon(equipment),
                                    size: AppIconSizes.small,
                                  ),
                                ),
                                label: Text(_equipmentLabel(equipment)),
                                selected: _equipment.contains(equipment),
                                onSelected: _saving
                                    ? null
                                    : (selected) =>
                                          _toggleEquipment(equipment, selected),
                              ),
                          ],
                        ),
                        if (_equipment.isEmpty) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            'No equipment selected — this exercise will save without required equipment.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _FormSectionCard(
                      key: const Key('exercise_form_section_training_defaults'),
                      sectionKey: _trainingDefaultsSectionKey,
                      title: 'Training defaults',
                      subtitle: isCardio
                          ? 'Cardio exercises do not use strength rest or load defaults.'
                          : 'Optional rest and load defaults used alongside your exercise details.',
                      children: [
                        if (isCardio)
                          Text(
                            'Default rest duration and resistance load defaults stay unset for cardio exercises.',
                            key: const Key(
                              'custom_exercise_cardio_defaults_note',
                            ),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          )
                        else ...[
                          TextFormField(
                            key: const Key(
                              'custom_exercise_default_rest_seconds',
                            ),
                            controller: _defaultRestSeconds,
                            enabled: !_saving,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Default rest duration (seconds)',
                              hintText: 'e.g., 90 (15–600s)',
                            ),
                            validator: (value) => _validateDefaultRestInput(
                              value,
                              isCardio: isCardio,
                            ),
                            onChanged: (_) {
                              if (_error != null) {
                                setState(() => _error = null);
                              }
                            },
                          ),
                          ValueListenableBuilder<TextEditingValue>(
                            valueListenable: _defaultRestSeconds,
                            builder: (context, value, _) {
                              final parsed = int.tryParse(value.text.trim());
                              final valid =
                                  parsed != null &&
                                  parsed >= Exercise.minDefaultRestSeconds &&
                                  parsed <= Exercise.maxDefaultRestSeconds;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const SizedBox(height: AppSpacing.xs),
                                  Text(
                                    valid
                                        ? 'Rest preview: ${formatWorkoutDurationValue(parsed)} (${parsed}s)'
                                        : 'Optional · leave blank if unset (${Exercise.minDefaultRestSeconds}–${Exercise.maxDefaultRestSeconds} seconds).',
                                    key: const Key(
                                      'custom_exercise_rest_preview',
                                    ),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  Wrap(
                                    key: const Key('rest_duration_presets'),
                                    spacing: AppSpacing.xs,
                                    runSpacing: AppSpacing.xs,
                                    children: [
                                      for (final preset in _restPresetSeconds)
                                        ChoiceChip(
                                          key: Key('rest_preset_$preset'),
                                          label: Text(
                                            formatWorkoutDurationValue(preset),
                                          ),
                                          selected: parsed == preset,
                                          onSelected: _saving
                                              ? null
                                              : (selected) => _selectRestPreset(
                                                  selected ? preset : null,
                                                ),
                                        ),
                                      if (value.text.trim().isNotEmpty)
                                        ActionChip(
                                          key: const Key('rest_preset_clear'),
                                          label: const Text('Clear'),
                                          onPressed: _saving
                                              ? null
                                              : () => _selectRestPreset(null),
                                        ),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: AppSpacing.md),
                          DropdownButtonFormField<WorkoutLoadType?>(
                            key: const Key('custom_exercise_default_load_type'),
                            initialValue: _defaultLoadType,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Default load type (optional)',
                            ),
                            items: [
                              const DropdownMenuItem<WorkoutLoadType?>(
                                value: null,
                                child: Text(
                                  'Not set',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              for (final loadType in WorkoutLoadType.values)
                                DropdownMenuItem<WorkoutLoadType?>(
                                  value: loadType,
                                  child: Text(
                                    _defaultLoadTypeLabel(loadType),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: _saving
                                ? null
                                : _onDefaultLoadTypeChanged,
                          ),
                          if (_defaultLoadType == WorkoutLoadType.mass) ...[
                            const SizedBox(height: AppSpacing.md),
                            KeyedSubtree(
                              key: ValueKey(
                                'custom_exercise_load_basis_sync_$_loadBasisSyncCount',
                              ),
                              child: DropdownButtonFormField<WorkoutLoadBasis?>(
                                key: const Key(
                                  'custom_exercise_default_load_basis',
                                ),
                                initialValue:
                                    (_defaultLoadBasis ==
                                            WorkoutLoadBasis.total ||
                                        _defaultLoadBasis ==
                                            WorkoutLoadBasis.perHand)
                                    ? _defaultLoadBasis
                                    : null,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Default load basis (optional)',
                                ),
                                items: const [
                                  DropdownMenuItem<WorkoutLoadBasis?>(
                                    value: null,
                                    child: Text(
                                      'Not set',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  DropdownMenuItem<WorkoutLoadBasis?>(
                                    value: WorkoutLoadBasis.total,
                                    child: Text(
                                      'Total load',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  DropdownMenuItem<WorkoutLoadBasis?>(
                                    value: WorkoutLoadBasis.perHand,
                                    child: Text(
                                      'Per hand',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                                onChanged: _saving
                                    ? null
                                    : (value) {
                                        setState(() {
                                          _defaultLoadBasis = value;
                                          _error = null;
                                        });
                                      },
                              ),
                            ),
                          ] else if (_defaultLoadType != null) ...[
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              'Load basis is set to not applicable for ${_defaultLoadTypeLabel(_defaultLoadType!).toLowerCase()} exercises.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _FormSectionCard(
                      key: const Key('exercise_form_section_instructions'),
                      sectionKey: _instructionsSectionKey,
                      title: 'Instructions',
                      subtitle: isCardio
                          ? 'Optional. Add up to $_maxInstructions instructions.'
                          : 'Add $_minInstructions to $_maxInstructions ordered steps.',
                      trailing: _StepCountLabel(
                        count: _instructionEntries.length,
                        max: _maxInstructions,
                        isCardio: isCardio,
                      ),
                      children: [
                        Column(
                          key: const Key('custom_exercise_instructions'),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (isCardio && _instructionEntries.isEmpty)
                              Text(
                                'No instructions added yet. Add optional guidance below.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            for (
                              var index = 0;
                              index < _instructionEntries.length;
                              index++
                            )
                              KeyedSubtree(
                                key: ValueKey(_instructionEntries[index].id),
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    bottom:
                                        index == _instructionEntries.length - 1
                                        ? 0
                                        : AppSpacing.md,
                                  ),
                                  child: _InstructionStepField(
                                    index: index,
                                    totalSteps: _instructionEntries.length,
                                    controller:
                                        _instructionEntries[index].controller,
                                    isCardio: isCardio,
                                    canMoveUp: !_saving && index > 0,
                                    canMoveDown:
                                        !_saving &&
                                        index < _instructionEntries.length - 1,
                                    canRemove:
                                        !_saving &&
                                        (isCardio ||
                                            _instructionEntries.length >
                                                _minInstructions),
                                    validateEmpty: _submitted && !isCardio,
                                    onMoveUp: () =>
                                        _moveInstructionStep(index, -1),
                                    onMoveDown: () =>
                                        _moveInstructionStep(index, 1),
                                    onRemove: () => _removeInstructionStep(
                                      index,
                                      isCardio: isCardio,
                                    ),
                                    onChanged: () {
                                      if (_instructionsError != null) {
                                        setState(
                                          () => _instructionsError = null,
                                        );
                                      }
                                    },
                                  ),
                                ),
                              ),
                            if (_instructionsError case final stepError?) ...[
                              const SizedBox(height: AppSpacing.sm),
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  stepError,
                                  key: const Key(
                                    'custom_exercise_instructions_error',
                                  ),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.error,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.md),
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                OutlinedButton.icon(
                                  key: const Key('add_instruction_step'),
                                  onPressed:
                                      _saving ||
                                          _instructionEntries.length >=
                                              _maxInstructions
                                      ? null
                                      : _addInstructionStep,
                                  icon: const Icon(Icons.add),
                                  label: Text(
                                    isCardio ? 'Add instruction' : 'Add step',
                                  ),
                                ),
                                if (_instructionEntries.length >=
                                    _maxInstructions)
                                  Text(
                                    isCardio
                                        ? 'Maximum of $_maxInstructions instructions reached.'
                                        : 'Maximum of $_maxInstructions steps reached.',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _FormSectionCard(
                      key: const Key('exercise_form_section_guidance'),
                      sectionKey: _guidanceSectionKey,
                      title: 'Coaching & safety (optional)',
                      subtitle:
                          'Add optional safety tips and common form mistakes.',
                      trailing: TextButton.icon(
                        key: const Key('toggle_guidance_section'),
                        onPressed: () => setState(
                          () => _guidanceExpanded = !_guidanceExpanded,
                        ),
                        icon: Icon(
                          _guidanceExpanded
                              ? Icons.expand_less
                              : Icons.expand_more,
                        ),
                        label: Text(_guidanceExpanded ? 'Hide' : 'Show'),
                      ),
                      children: [
                        if (!_guidanceExpanded)
                          Text(
                            _safetyTipEntries.isEmpty &&
                                    _commonMistakeEntries.isEmpty
                                ? 'No safety tips or common mistakes added yet.'
                                : '${_safetyTipEntries.length} safety tips · ${_commonMistakeEntries.length} common mistakes',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          )
                        else ...[
                          _GuidanceListSubsection(
                            title: 'Safety tips',
                            subtitle:
                                'Up to $_maxSafetyTips reminders (max ${Exercise.maxGuidanceItemLength} characters each).',
                            listKey: const Key('custom_exercise_safety_tips'),
                            errorKey: const Key(
                              'custom_exercise_safety_tips_error',
                            ),
                            addButtonKey: const Key('add_safety_tip'),
                            itemKeyPrefix: 'custom_exercise_safety_tip_',
                            removeKeyPrefix: 'remove_safety_tip_',
                            itemLabelPrefix: 'Safety tip',
                            hintText:
                                'e.g., Keep wrists stacked over elbows throughout each rep.',
                            addButtonLabel: 'Add safety tip',
                            entries: _safetyTipEntries,
                            maxEntries: _maxSafetyTips,
                            errorText: _safetyTipsError,
                            canEdit: !_saving,
                            onAdd: _addSafetyTip,
                            onRemove: _removeSafetyTip,
                            onChanged: () {
                              if (_safetyTipsError != null) {
                                setState(() => _safetyTipsError = null);
                              }
                            },
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          _GuidanceListSubsection(
                            title: 'Common mistakes',
                            subtitle:
                                'Up to $_maxCommonMistakes form pitfalls (max ${Exercise.maxGuidanceItemLength} characters each).',
                            listKey: const Key(
                              'custom_exercise_common_mistakes',
                            ),
                            errorKey: const Key(
                              'custom_exercise_common_mistakes_error',
                            ),
                            addButtonKey: const Key('add_common_mistake'),
                            itemKeyPrefix: 'custom_exercise_common_mistake_',
                            removeKeyPrefix: 'remove_common_mistake_',
                            itemLabelPrefix: 'Common mistake',
                            hintText:
                                'e.g., Letting shoulders shrug toward ears at the top.',
                            addButtonLabel: 'Add common mistake',
                            entries: _commonMistakeEntries,
                            maxEntries: _maxCommonMistakes,
                            errorText: _commonMistakesError,
                            canEdit: !_saving,
                            onAdd: _addCommonMistake,
                            onRemove: _removeCommonMistake,
                            onChanged: () {
                              if (_commonMistakesError != null) {
                                setState(() => _commonMistakesError = null);
                              }
                            },
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _buildVideoAttachmentSection(
                      context,
                      canManage: repository.canManageCustomExercises,
                    ),
                    if (_error case final error?) ...[
                      const SizedBox(height: AppSpacing.md),
                      Semantics(
                        liveRegion: true,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.errorContainer,
                            borderRadius: BorderRadius.circular(
                              AppRadii.control,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.md),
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
                                    error,
                                    key: const Key(
                                      'custom_exercise_form_error',
                                    ),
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
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cancel = OutlinedButton(
                          key: const Key('custom_exercise_cancel'),
                          onPressed: _saving
                              ? null
                              : () => Navigator.of(context).pop(false),
                          child: const Text('Cancel'),
                        );
                        final save = FilledButton.icon(
                          key: const Key('custom_exercise_save'),
                          onPressed: _saving ? null : _save,
                          icon: _saving
                              ? const SizedBox.square(
                                  dimension: AppIconSizes.small,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(
                                  _editing
                                      ? Icons.save_outlined
                                      : Icons.add_circle_outline,
                                ),
                          label: Text(
                            _saving
                                ? 'Saving…'
                                : _editing
                                ? 'Save changes'
                                : 'Create exercise',
                          ),
                        );
                        if (constraints.maxWidth < 420) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              save,
                              const SizedBox(height: AppSpacing.sm),
                              cancel,
                            ],
                          );
                        }
                        return Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            cancel,
                            const SizedBox(width: AppSpacing.md),
                            save,
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _submitted = true;
      _error = null;
      _instructionsError = null;
      _safetyTipsError = null;
      _commonMistakesError = null;
    });

    final primaryCommitted = _addMuscleEntries(
      _primaryMuscleInput.text,
      isPrimary: true,
    );
    final secondaryCommitted = _addMuscleEntries(
      _secondaryMuscleInput.text,
      isPrimary: false,
    );

    final repository = ExerciseRepositoryScope.of(context);
    final categories = repository.categories;
    final categoryId = _resolvedCategoryId(categories);
    final isCardioCategory = _isCardioCategory(categoryId, categories);
    final cardioMismatch = isCardioCategory != (_type == ExerciseType.cardio);
    final isCardio = isCardioCategory && _type == ExerciseType.cardio;

    final formValid = _formKey.currentState?.validate() ?? false;
    final restValidationError = _validateDefaultRestInput(
      _defaultRestSeconds.text,
      isCardio: isCardio,
    );
    final instructions = _instructionEntries
        .map((entry) => entry.controller.text.trim())
        .where((step) => step.isNotEmpty)
        .toList(growable: false);
    final hasBlankStep = _instructionEntries.any(
      (entry) => entry.controller.text.trim().isEmpty,
    );
    final hasTooLongStep = instructions.any(
      (step) => step.length > Exercise.maxInstructionLength,
    );

    final safetyTips = _safetyTipEntries
        .map((entry) => entry.controller.text.trim())
        .where((tip) => tip.isNotEmpty)
        .toList(growable: false);
    final hasBlankSafetyTip = _safetyTipEntries.any(
      (entry) => entry.controller.text.trim().isEmpty,
    );
    final hasTooLongSafetyTip = safetyTips.any(
      (tip) => tip.length > Exercise.maxGuidanceItemLength,
    );

    final commonMistakes = _commonMistakeEntries
        .map((entry) => entry.controller.text.trim())
        .where((mistake) => mistake.isNotEmpty)
        .toList(growable: false);
    final hasBlankCommonMistake = _commonMistakeEntries.any(
      (entry) => entry.controller.text.trim().isEmpty,
    );
    final hasTooLongCommonMistake = commonMistakes.any(
      (mistake) => mistake.length > Exercise.maxGuidanceItemLength,
    );

    String? primaryError;
    if (!primaryCommitted) {
      primaryError = _primaryMuscleError;
    } else if (!isCardio && _primaryMuscles.isEmpty) {
      primaryError = 'Select or add at least 1 primary muscle.';
    } else if (_primaryMuscles.length > _maxPrimaryMuscles) {
      primaryError = isCardio
          ? 'Enter up to $_maxPrimaryMuscles primary muscles.'
          : 'Enter between 1 and $_maxPrimaryMuscles primary muscles.';
    }

    String? secondaryError;
    final overlappingSecondary = _overlappingSecondaryLabels();
    if (!secondaryCommitted) {
      secondaryError = _secondaryMuscleError;
    } else if (_secondaryMuscles.length > _maxSecondaryMuscles) {
      secondaryError = 'Enter up to $_maxSecondaryMuscles secondary muscles.';
    } else if (overlappingSecondary.isNotEmpty) {
      secondaryError =
          'Remove muscles from secondary that are already listed as primary: ${overlappingSecondary.join(', ')}.';
    }

    String? stepError;
    if (hasTooLongStep) {
      stepError =
          'Each instruction step must be ${Exercise.maxInstructionLength} characters or fewer.';
    } else if (isCardio) {
      if (instructions.length > _maxInstructions) {
        stepError = 'Enter up to $_maxInstructions instructions.';
      }
    } else if (instructions.length < _minInstructions ||
        instructions.length > _maxInstructions) {
      stepError =
          'Enter between $_minInstructions and $_maxInstructions non-empty instruction steps.';
    } else if (hasBlankStep) {
      stepError = 'Fill in or remove blank instruction steps.';
    }

    String? safetyError;
    if (safetyTips.length > _maxSafetyTips) {
      safetyError = 'Enter up to $_maxSafetyTips safety tips.';
    } else if (hasBlankSafetyTip) {
      safetyError = 'Fill in or remove blank safety tips.';
    } else if (hasTooLongSafetyTip) {
      safetyError =
          'Each safety tip must be ${Exercise.maxGuidanceItemLength} characters or fewer.';
    }

    String? mistakesError;
    if (commonMistakes.length > _maxCommonMistakes) {
      mistakesError = 'Enter up to $_maxCommonMistakes common mistakes.';
    } else if (hasBlankCommonMistake) {
      mistakesError = 'Fill in or remove blank common mistakes.';
    } else if (hasTooLongCommonMistake) {
      mistakesError =
          'Each common mistake must be ${Exercise.maxGuidanceItemLength} characters or fewer.';
    }

    if (!formValid ||
        cardioMismatch ||
        !primaryCommitted ||
        !secondaryCommitted ||
        primaryError != null ||
        secondaryError != null ||
        restValidationError != null ||
        stepError != null ||
        safetyError != null ||
        mistakesError != null) {
      setState(() {
        _primaryMuscleError = primaryError;
        _secondaryMuscleError = secondaryError;
        _instructionsError = stepError;
        _safetyTipsError = safetyError;
        _commonMistakesError = mistakesError;
        if (safetyError != null || mistakesError != null) {
          _guidanceExpanded = true;
        }
      });
      final nameValid =
          _name.text.trim().isNotEmpty &&
          _name.text.trim().length <= Exercise.maxNameLength;
      final descValid =
          _description.text.trim().isNotEmpty &&
          _description.text.trim().length <= Exercise.maxDescriptionLength;
      if (!nameValid || !descValid) {
        _scrollToSection(_basicSectionKey);
      } else if (cardioMismatch) {
        _scrollToSection(_classificationSectionKey);
      } else if (primaryError != null ||
          secondaryError != null ||
          !secondaryCommitted) {
        _scrollToSection(_musclesSectionKey);
      } else if (restValidationError != null) {
        _scrollToSection(_trainingDefaultsSectionKey);
      } else if (stepError != null) {
        _scrollToSection(_instructionsSectionKey);
      } else if (safetyError != null || mistakesError != null) {
        _scrollToSection(_guidanceSectionKey);
      }
      return;
    }

    final resolvedPrimaryGroups = MuscleTaxonomy.resolveLabels(_primaryMuscles);
    final resolvedSecondaryGroups = MuscleTaxonomy.resolveLabels(
      _secondaryMuscles,
    );
    final resolvedRestSeconds = isCardio ? null : _parseDefaultRestSeconds();
    final WorkoutLoadType? resolvedLoadType = isCardio
        ? null
        : _defaultLoadType;
    final WorkoutLoadBasis? resolvedLoadBasis = isCardio
        ? null
        : switch (resolvedLoadType) {
            null => null,
            WorkoutLoadType.mass =>
              (_defaultLoadBasis == WorkoutLoadBasis.total ||
                      _defaultLoadBasis == WorkoutLoadBasis.perHand)
                  ? _defaultLoadBasis
                  : null,
            WorkoutLoadType.plateCount ||
            WorkoutLoadType.resistanceLevel ||
            WorkoutLoadType.bodyweight => WorkoutLoadBasis.notApplicable,
          };

    setState(() {
      _saving = true;
      _error = null;
    });
    final initial = widget.initialExercise;
    ExerciseRepositoryResult<Exercise> result;
    try {
      result = initial == null
          ? await repository.createCustomExercise(
              ExerciseDraft(
                name: _name.text.trim(),
                categoryId: categoryId,
                description: _description.text.trim(),
                instructions: instructions,
                primaryMuscles: List.unmodifiable(_primaryMuscles),
                secondaryMuscles: List.unmodifiable(_secondaryMuscles),
                primaryMuscleGroups: resolvedPrimaryGroups,
                secondaryMuscleGroups: resolvedSecondaryGroups,
                equipment: _equipment.toList(growable: false),
                difficulty: _difficulty,
                type: _type,
                defaultLoadType: resolvedLoadType,
                defaultLoadBasis: resolvedLoadBasis,
                defaultRestSeconds: resolvedRestSeconds,
                safetyTips: safetyTips,
                commonMistakes: commonMistakes,
                localVideoAttachment: _videoAttachment,
              ),
            )
          : await repository.updateCustomExercise(
              Exercise(
                id: initial.id,
                name: _name.text.trim(),
                categoryId: categoryId,
                description: _description.text.trim(),
                instructions: instructions,
                primaryMuscles: List.unmodifiable(_primaryMuscles),
                secondaryMuscles: List.unmodifiable(_secondaryMuscles),
                primaryMuscleGroups: resolvedPrimaryGroups,
                secondaryMuscleGroups: resolvedSecondaryGroups,
                equipment: _equipment.toList(growable: false),
                difficulty: _difficulty,
                type: _type,
                source: ExerciseSource.custom,
                ownerUserId: initial.ownerUserId,
                defaultLoadType: resolvedLoadType,
                defaultLoadBasis: resolvedLoadBasis,
                defaultRestSeconds: resolvedRestSeconds,
                safetyTips: safetyTips,
                commonMistakes: commonMistakes,
                localVideoAttachment: _videoAttachment,
                createdAt: initial.createdAt,
                updatedAt: initial.updatedAt,
              ),
            );
    } catch (_) {
      result = const ExerciseRepositoryFailure(
        ExerciseRepositoryFailureKind.unexpected,
      );
    }
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case ExerciseRepositorySuccess<Exercise>():
        _savedSuccessfully = true;
        final store = _boundMediaStore;
        final owner = _videoOwnerUserId;
        if (store != null && owner != null) {
          for (final staged in _stagedVideoAttachments) {
            if (staged.relativePath != _videoAttachment?.relativePath) {
              unawaited(
                store.discardUnboundAttachment(
                  ownerUserId: owner,
                  attachment: staged,
                ),
              );
            }
          }
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_editing ? 'Exercise updated.' : 'Exercise created.'),
          ),
        );
        Navigator.of(context).pop(true);
      case ExerciseRepositoryFailure<Exercise>(:final kind):
        setState(() => _error = _failureMessage(kind));
    }
  }
}

class _FormSectionCard extends StatelessWidget {
  const _FormSectionCard({
    required this.title,
    required this.children,
    this.subtitle,
    this.trailing,
    this.sectionKey,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final GlobalKey? sectionKey;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return KeyedSubtree(
      key: sectionKey,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.card),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Builder(
                builder: (context) {
                  final heading = Semantics(
                    container: true,
                    header: true,
                    label: title,
                    child: ExcludeSemantics(
                      child: Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  );
                  if (trailing == null) return heading;
                  return LayoutBuilder(
                    builder: (context, constraints) {
                      final textScale = math.max(
                        1.0,
                        MediaQuery.textScalerOf(context).scale(14) / 14,
                      );
                      final stacked = constraints.maxWidth < 280 * textScale;
                      if (stacked) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            heading,
                            const SizedBox(height: AppSpacing.xs),
                            trailing!,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: heading),
                          const SizedBox(width: AppSpacing.sm),
                          Flexible(child: trailing!),
                        ],
                      );
                    },
                  );
                },
              ),
              if (subtitle != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  subtitle!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryMenuRow extends StatelessWidget {
  const _CategoryMenuRow({required this.category});

  final ExerciseCategory category;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        ExcludeSemantics(
          child: Icon(
            exerciseCategoryIcon(category),
            size: AppIconSizes.standard,
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            category.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _MuscleEditorSubsection extends StatelessWidget {
  const _MuscleEditorSubsection({
    required this.title,
    required this.inputLabel,
    required this.statusLabel,
    required this.selectedMuscles,
    required this.suggestions,
    required this.controller,
    required this.fieldKey,
    required this.addButtonKey,
    required this.browseButtonKey,
    required this.suggestionsKey,
    required this.hintText,
    required this.canEdit,
    required this.canAdd,
    required this.onInputChanged,
    required this.onAddSubmitted,
    required this.onRemoveMuscle,
    required this.onSelectSuggestion,
    required this.onBrowseCanonical,
    this.inlineError,
    this.validator,
  });

  final String title;
  final String inputLabel;
  final String statusLabel;
  final List<String> selectedMuscles;
  final List<String> suggestions;
  final TextEditingController controller;
  final Key fieldKey;
  final Key addButtonKey;
  final Key browseButtonKey;
  final Key suggestionsKey;
  final String hintText;
  final String? inlineError;
  final bool canEdit;
  final bool canAdd;
  final VoidCallback onInputChanged;
  final ValueChanged<String> onAddSubmitted;
  final ValueChanged<String> onRemoveMuscle;
  final ValueChanged<String> onSelectSuggestion;
  final VoidCallback onBrowseCanonical;
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          header: true,
          label: title,
          child: ExcludeSemantics(
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          statusLabel,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        if (selectedMuscles.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final muscle in selectedMuscles)
                InputChip(
                  label: Text(muscle),
                  backgroundColor: colors.secondaryContainer,
                  labelStyle: theme.textTheme.labelLarge?.copyWith(
                    color: colors.onSecondaryContainer,
                  ),
                  deleteIconColor: colors.onSecondaryContainer,
                  deleteButtonTooltipMessage: 'Remove $muscle',
                  onDeleted: canEdit ? () => onRemoveMuscle(muscle) : null,
                ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        LayoutBuilder(
          builder: (context, constraints) {
            final textScale = math.max(
              1.0,
              MediaQuery.textScalerOf(context).scale(14) / 14,
            );
            final input = TextFormField(
              key: fieldKey,
              controller: controller,
              enabled: canAdd,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: inputLabel,
                hintText: hintText,
                errorText: inlineError,
              ),
              onChanged: (_) => onInputChanged(),
              onFieldSubmitted: onAddSubmitted,
              validator: validator,
            );
            final addButton = ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSizes.buttonHeight,
              ),
              child: OutlinedButton(
                key: addButtonKey,
                onPressed: canAdd
                    ? () => onAddSubmitted(controller.text)
                    : null,
                child: const Text('Add'),
              ),
            );
            if (constraints.maxWidth < 300 && textScale >= 1.5) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  input,
                  const SizedBox(height: AppSpacing.sm),
                  Align(alignment: Alignment.centerLeft, child: addButton),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: input),
                const SizedBox(width: AppSpacing.sm),
                addButton,
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: browseButtonKey,
            onPressed: canEdit ? onBrowseCanonical : null,
            icon: const Icon(Icons.list_alt_outlined),
            label: const Text('Browse muscle groups'),
          ),
        ),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Suggestions',
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            key: suggestionsKey,
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final suggestion in suggestions)
                ActionChip(
                  avatar: const ExcludeSemantics(
                    child: Icon(Icons.add, size: AppIconSizes.small),
                  ),
                  label: Text(suggestion),
                  onPressed: canAdd
                      ? () => onSelectSuggestion(suggestion)
                      : null,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _CanonicalMusclePickerSheet extends StatefulWidget {
  const _CanonicalMusclePickerSheet({
    required this.title,
    required this.opposingRoleLabel,
    required this.initialSelected,
    required this.blockedGroups,
    required this.maxGroups,
  });

  final String title;
  final String opposingRoleLabel;
  final Set<MuscleGroup> initialSelected;
  final Set<MuscleGroup> blockedGroups;
  final int maxGroups;

  @override
  State<_CanonicalMusclePickerSheet> createState() =>
      _CanonicalMusclePickerSheetState();
}

class _CanonicalMusclePickerSheetState
    extends State<_CanonicalMusclePickerSheet> {
  late final Set<MuscleGroup> _selected;

  @override
  void initState() {
    super.initState();
    _selected = Set<MuscleGroup>.of(widget.initialSelected);
  }

  void _toggle(MuscleGroup group, bool next) {
    if (widget.blockedGroups.contains(group)) return;
    setState(() {
      if (next) {
        if (_selected.length < widget.maxGroups) {
          _selected.add(group);
        }
      } else {
        _selected.remove(group);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final groupsByRegion = <MuscleRegion, List<MuscleGroup>>{};
    for (final group in MuscleGroup.values) {
      groupsByRegion.putIfAbsent(group.region, () => []).add(group);
    }

    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        top: AppSpacing.md,
        bottom: AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close muscle picker',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Text(
            '${_selected.length} of ${widget.maxGroups} selected. Disabled muscles are already listed as ${widget.opposingRoleLabel}.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Flexible(
            child: SingleChildScrollView(
              key: const Key('canonical_muscle_picker_scroll'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final region in MuscleRegion.values)
                    if (groupsByRegion[region] case final groups?) ...[
                      Text(
                        _muscleRegionLabel(region),
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: [
                          for (final group in groups)
                            FilterChip(
                              key: Key('canonical_muscle_${group.id}'),
                              label: Text(group.displayName),
                              selected: _selected.contains(group),
                              onSelected:
                                  widget.blockedGroups.contains(group) ||
                                      (!_selected.contains(group) &&
                                          _selected.length >= widget.maxGroups)
                                  ? null
                                  : (value) => _toggle(group, value),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: AppSpacing.sm),
              FilledButton(
                key: const Key('canonical_muscle_picker_apply'),
                onPressed: () => Navigator.of(context).pop(_selected),
                child: const Text('Apply'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GuidanceListSubsection extends StatelessWidget {
  const _GuidanceListSubsection({
    required this.title,
    required this.subtitle,
    required this.listKey,
    required this.errorKey,
    required this.addButtonKey,
    required this.itemKeyPrefix,
    required this.removeKeyPrefix,
    required this.itemLabelPrefix,
    required this.hintText,
    required this.addButtonLabel,
    required this.entries,
    required this.maxEntries,
    required this.canEdit,
    required this.onAdd,
    required this.onRemove,
    required this.onChanged,
    this.errorText,
  });

  final String title;
  final String subtitle;
  final Key listKey;
  final Key errorKey;
  final Key addButtonKey;
  final String itemKeyPrefix;
  final String removeKeyPrefix;
  final String itemLabelPrefix;
  final String hintText;
  final String addButtonLabel;
  final List<_TextListEntry> entries;
  final int maxEntries;
  final String? errorText;
  final bool canEdit;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      key: listKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          header: true,
          label: title,
          child: ExcludeSemantics(
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        if (entries.isNotEmpty) const SizedBox(height: AppSpacing.sm),
        for (var index = 0; index < entries.length; index++)
          KeyedSubtree(
            key: ValueKey(entries[index].id),
            child: Padding(
              padding: EdgeInsets.only(
                bottom: index == entries.length - 1 ? 0 : AppSpacing.sm,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      key: Key('$itemKeyPrefix${index + 1}'),
                      controller: entries[index].controller,
                      enabled: canEdit,
                      minLines: 1,
                      maxLines: 3,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: '$itemLabelPrefix ${index + 1}',
                        hintText: hintText,
                        alignLabelWithHint: true,
                      ),
                      onChanged: (_) => onChanged(),
                      validator: (value) {
                        final text = value?.trim() ?? '';
                        if (text.length > Exercise.maxGuidanceItemLength) {
                          return 'Use no more than ${Exercise.maxGuidanceItemLength} characters.';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: IconButton(
                      key: Key('$removeKeyPrefix${index + 1}'),
                      tooltip: 'Remove $itemLabelPrefix ${index + 1}',
                      onPressed: canEdit ? () => onRemove(index) : null,
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (errorText case final error?) ...[
          const SizedBox(height: AppSpacing.xs),
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              key: errorKey,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              key: addButtonKey,
              onPressed: canEdit && entries.length < maxEntries ? onAdd : null,
              icon: const Icon(Icons.add),
              label: Text(addButtonLabel),
            ),
            if (entries.length >= maxEntries)
              Text(
                'Maximum of $maxEntries items reached.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _StepCountLabel extends StatelessWidget {
  const _StepCountLabel({
    required this.count,
    required this.max,
    required this.isCardio,
  });

  final int count;
  final int max;
  final bool isCardio;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadii.compact),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: Text(
          '$count / $max ${isCardio ? 'instructions' : 'steps'}',
          style: theme.textTheme.labelMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _InstructionStepField extends StatelessWidget {
  const _InstructionStepField({
    required this.index,
    required this.totalSteps,
    required this.controller,
    required this.isCardio,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.canRemove,
    required this.validateEmpty,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onRemove,
    required this.onChanged,
  });

  final int index;
  final int totalSteps;
  final TextEditingController controller;
  final bool isCardio;
  final bool canMoveUp;
  final bool canMoveDown;
  final bool canRemove;
  final bool validateEmpty;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onRemove;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final stepNumber = index + 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.xs),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: Text(
                        '$stepNumber',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: colors.onPrimaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const Spacer(),
            if (totalSteps > 1) ...[
              IconButton(
                key: Key('move_up_instruction_step_$stepNumber'),
                tooltip: isCardio
                    ? 'Move instruction $stepNumber up'
                    : 'Move step $stepNumber up',
                onPressed: canMoveUp ? onMoveUp : null,
                icon: const Icon(Icons.arrow_upward),
              ),
              IconButton(
                key: Key('move_down_instruction_step_$stepNumber'),
                tooltip: isCardio
                    ? 'Move instruction $stepNumber down'
                    : 'Move step $stepNumber down',
                onPressed: canMoveDown ? onMoveDown : null,
                icon: const Icon(Icons.arrow_downward),
              ),
            ],
            IconButton(
              key: Key('remove_instruction_step_$stepNumber'),
              tooltip: canRemove
                  ? (isCardio
                        ? 'Remove instruction $stepNumber'
                        : 'Remove step $stepNumber')
                  : (isCardio
                        ? 'Cannot remove while saving'
                        : 'At least 2 steps are required'),
              onPressed: canRemove ? onRemove : null,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        TextFormField(
          key: Key('custom_exercise_instruction_$stepNumber'),
          controller: controller,
          minLines: 2,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.newline,
          decoration: InputDecoration(
            labelText: isCardio
                ? 'Instruction $stepNumber'
                : 'Step $stepNumber *',
            hintText: isCardio
                ? (stepNumber == 1
                      ? 'Optional: describe setup, target pace, or warm-up.'
                      : 'Optional: describe effort intervals, cadence, or cool-down.')
                : (stepNumber == 1
                      ? 'Describe the setup, grip, or starting posture.'
                      : 'Describe the movement path, tempo, or stopping cue.'),
            alignLabelWithHint: true,
          ),
          onChanged: (_) => onChanged(),
          validator: (value) {
            final text = value?.trim() ?? '';
            if (validateEmpty && text.isEmpty) {
              return 'This field is required.';
            }
            if (text.length > Exercise.maxInstructionLength) {
              return 'Use no more than ${Exercise.maxInstructionLength} characters.';
            }
            return null;
          },
        ),
      ],
    );
  }
}

String _failureMessage(ExerciseRepositoryFailureKind kind) => switch (kind) {
  ExerciseRepositoryFailureKind.unauthenticated =>
    'Sign in again before saving custom exercises.',
  ExerciseRepositoryFailureKind.unavailable =>
    'Custom exercises are temporarily unavailable. Your changes are still here; retry when available.',
  ExerciseRepositoryFailureKind.permissionDenied ||
  ExerciseRepositoryFailureKind.ownershipMismatch =>
    'This exercise cannot be changed by the current account.',
  ExerciseRepositoryFailureKind.invalidData =>
    'Some exercise values are invalid. Review the fields and try again.',
  ExerciseRepositoryFailureKind.duplicateName =>
    'You already have a custom exercise with this name.',
  ExerciseRepositoryFailureKind.unexpected =>
    'The exercise could not be saved. Your entries are still here; please retry.',
};

String _typeLabel(ExerciseType type) => switch (type) {
  ExerciseType.strength => 'Strength',
  ExerciseType.cardio => 'Cardio',
  ExerciseType.bodyweight => 'Bodyweight',
};

String _defaultLoadTypeLabel(WorkoutLoadType type) => switch (type) {
  WorkoutLoadType.mass => 'Mass (weight)',
  WorkoutLoadType.plateCount => 'Plate count',
  WorkoutLoadType.resistanceLevel => 'Resistance level',
  WorkoutLoadType.bodyweight => 'Bodyweight load',
};

String _muscleRegionLabel(MuscleRegion region) => switch (region) {
  MuscleRegion.chest => 'Chest',
  MuscleRegion.back => 'Back',
  MuscleRegion.shoulders => 'Shoulders',
  MuscleRegion.arms => 'Arms',
  MuscleRegion.forearms => 'Forearms',
  MuscleRegion.legs => 'Legs',
  MuscleRegion.glutes => 'Glutes',
  MuscleRegion.calves => 'Calves',
  MuscleRegion.core => 'Core',
  MuscleRegion.stabilizers => 'Stabilizers',
};

String _equipmentLabel(Equipment equipment) => equipment == Equipment.none
    ? 'No equipment'
    : exerciseEquipmentLabel(equipment);

IconData _equipmentIcon(Equipment equipment) => switch (equipment) {
  Equipment.none => Icons.self_improvement_outlined,
  Equipment.barbell || Equipment.weightPlate => Icons.fitness_center_outlined,
  Equipment.dumbbell ||
  Equipment.kettlebell => Icons.sports_gymnastics_outlined,
  Equipment.cableMachine || Equipment.machine => Icons.settings_outlined,
  Equipment.bench => Icons.weekend_outlined,
  Equipment.pullUpBar => Icons.horizontal_rule,
  Equipment.resistanceBand => Icons.linear_scale,
  Equipment.jumpRope => Icons.replay_outlined,
  Equipment.treadmill => Icons.directions_run,
  Equipment.stationaryBike => Icons.directions_bike,
  Equipment.rower => Icons.rowing,
  Equipment.medicineBall => Icons.sports_baseball_outlined,
};
