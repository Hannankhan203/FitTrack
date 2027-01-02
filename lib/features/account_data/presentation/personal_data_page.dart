import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../../auth/domain/auth_session.dart';
import '../../auth/domain/auth_session_controller.dart';
import '../../auth/presentation/auth_repository_scope.dart';
import '../data/supabase_personal_data_repository.dart';
import '../domain/account_data_repository.dart';
import '../domain/personal_data_export.dart';
import '../domain/personal_data_report_common.dart';
import '../domain/personal_data_restore.dart';
import 'personal_data_archive_sharer.dart';
import 'personal_data_repository_scope.dart';

typedef PersonalDataBackupFilePicker = Future<List<int>?> Function();

class PersonalDataPage extends StatelessWidget {
  const PersonalDataPage({
    this.archiveSharer,
    this.exportCancellationFactory,
    this.backupFilePicker,
    super.key,
  });

  final PersonalDataArchiveSharer? archiveSharer;
  final PersonalDataExportCancellation Function()? exportCancellationFactory;
  final PersonalDataBackupFilePicker? backupFilePicker;

  @override
  Widget build(BuildContext context) {
    final repository = PersonalDataRepositoryScope.maybeOf(context);
    final controller = AuthRepositoryScope.maybeControllerOf(context);
    if (controller == null) {
      return _buildScaffold(
        context,
        repository: repository,
        controller: null,
        authenticated: false,
      );
    }
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => _buildScaffold(
        context,
        repository: repository,
        controller: controller,
        authenticated:
            controller.status == AuthSessionStatus.authenticated &&
            controller.userId != null,
      ),
    );
  }

  static const _compactPaddingBreakpoint = 360.0;

  Widget _buildScaffold(
    BuildContext context, {
    required PersonalDataRepository? repository,
    required AuthSessionController? controller,
    required bool authenticated,
  }) {
    final theme = Theme.of(context);
    final mutedBody = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Personal data')),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) => SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: viewport.maxWidth < _compactPaddingBreakpoint
                  ? AppSpacing.md
                  : AppSpacing.lg,
              vertical: AppSpacing.lg,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentReading,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Your data belongs to you. Export a copy or permanently delete your account and its data.',
                      style: mutedBody,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SectionHeader(title: 'Export your data'),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            'Export a full lossless ZIP backup, selected CSV spreadsheet tables, or a printable PDF report. Empty and unavailable categories are identified separately.',
                            style: mutedBody,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          if (repository == null || !authenticated)
                            Text(
                              'Sign in to access your personal data.',
                              style: mutedBody,
                            )
                          else
                            _ExportPanel(
                              repository: repository,
                              ownerId: controller!.userId!,
                              generation: controller.generation,
                              currentOwner: () => controller.userId,
                              currentGeneration: () => controller.generation,
                              archiveSharer: archiveSharer,
                              cancellationFactory: exportCancellationFactory,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SectionHeader(title: 'Restore from backup'),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            'Restore records and progress photos from a FitTrack ZIP backup (fittrack-personal-data-zip-v1). Backups are validated before any data is written, and existing records are kept and skipped.',
                            style: mutedBody,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          if (repository == null || !authenticated)
                            Text(
                              'Sign in to restore a backup to your account.',
                              style: mutedBody,
                            )
                          else
                            _RestorePanel(
                              repository: repository,
                              ownerId: controller!.userId!,
                              generation: controller.generation,
                              currentOwner: () => controller.userId,
                              currentGeneration: () => controller.generation,
                              backupFilePicker: backupFilePicker,
                              cancellationFactory: exportCancellationFactory,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SectionHeader(title: 'Delete your account'),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            'Deletion is permanent. It includes your account email, profile and goals, custom exercises and foods, workouts, cardio, steps, meals, hydration, weight history, and private progress photos.',
                            style: mutedBody,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            'Deletion requires your current password and confirmation. The app reports completion only after the trusted deletion service confirms it. Device-local appearance preferences and feature-specific local notification and tracking settings remain on this installation.',
                            style: mutedBody,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          AppActionButton(
                            key: const Key('personal_data_delete_account'),
                            variant: AppButtonVariant.destructive,
                            leadingIcon: Icons.delete_forever_outlined,
                            label: 'Continue to account deletion',
                            expand: true,
                            onPressed: repository == null || !authenticated
                                ? null
                                : () => Navigator.of(context).push<void>(
                                    MaterialPageRoute<void>(
                                      builder: (_) => const DeleteAccountPage(),
                                    ),
                                  ),
                          ),
                        ],
                      ),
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
}

class _ExportPanel extends StatefulWidget {
  const _ExportPanel({
    required this.repository,
    required this.ownerId,
    required this.generation,
    required this.currentOwner,
    required this.currentGeneration,
    required this.archiveSharer,
    this.cancellationFactory,
  });
  final PersonalDataRepository repository;
  final String ownerId;
  final int generation;
  final String? Function() currentOwner;
  final int Function() currentGeneration;
  final PersonalDataArchiveSharer? archiveSharer;
  final PersonalDataExportCancellation Function()? cancellationFactory;
  @override
  State<_ExportPanel> createState() => _ExportPanelState();
}

enum _DatePreset {
  allTime('All dates'),
  last30Days('Last 30 days'),
  last90Days('Last 90 days'),
  custom('Custom');

  const _DatePreset(this.label);
  final String label;
}

class _ExportPanelState extends State<_ExportPanel> {
  PersonalDataExportFormat _format = PersonalDataExportFormat.zip;
  final Set<PersonalDataReportCategory> _selectedCategories = Set.of(
    PersonalDataReportCategory.values,
  );
  _DatePreset _datePreset = _DatePreset.allTime;
  PersonalDataDateRange? _customRange;
  bool _loading = false;
  bool _sharing = false;
  bool _canceling = false;
  String? _status;
  String? _error;
  PersonalDataExportCancellation? _cancellation;
  late final PersonalDataArchiveSharer _archiveSharer =
      widget.archiveSharer ?? PersonalDataArchiveSharer();

  @override
  void dispose() {
    try {
      _cancellation?.cancel();
    } catch (_) {
      // Ignore cancellation errors during teardown.
    }
    unawaited(_cleanupOnDispose());
    super.dispose();
  }

  Future<void> _cleanupOnDispose() async {
    try {
      await _archiveSharer.cleanup();
    } on PersonalArchiveCleanupFailure {
      // The page is already gone, so there is no safe UI surface to report to.
      // The OS may still purge its temporary directory according to policy.
    }
  }

  PersonalDataDateRange _effectiveDateRange() {
    final now = DateTime.now().toUtc();
    final today = DateTime.utc(now.year, now.month, now.day);
    return switch (_datePreset) {
      _DatePreset.allTime => PersonalDataDateRange.allTime,
      _DatePreset.last30Days => PersonalDataDateRange(
        startDate: today.subtract(const Duration(days: 29)),
        endDate: today,
      ),
      _DatePreset.last90Days => PersonalDataDateRange(
        startDate: today.subtract(const Duration(days: 89)),
        endDate: today,
      ),
      _DatePreset.custom => _customRange ?? PersonalDataDateRange.allTime,
    };
  }

  Future<void> _pickCustomDateRange() async {
    final now = DateTime.now();
    final initial = _customRange;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: initial?.startDate != null && initial?.endDate != null
          ? DateTimeRange(start: initial!.startDate!, end: initial.endDate!)
          : null,
    );
    if (!mounted || picked == null) return;
    setState(() {
      _datePreset = _DatePreset.custom;
      _customRange = PersonalDataDateRange(
        startDate: picked.start,
        endDate: picked.end,
      );
      _error = null;
    });
  }

  void _requestCancellation() {
    if (!_loading || _sharing || _canceling) return;
    final cancellation = _cancellation;
    if (cancellation == null) return;
    setState(() {
      _canceling = true;
      _error = null;
      _status = 'Canceling export…';
    });
    try {
      cancellation.cancel();
    } catch (_) {
      if (!mounted ||
          widget.currentOwner() != widget.ownerId ||
          widget.currentGeneration() != widget.generation) {
        return;
      }
      setState(() {
        _canceling = false;
        _error = 'Could not cancel the export. You can try again.';
      });
    }
  }

  void _clearArchiveBytes(List<int> bytes) {
    if (bytes.isEmpty) return;
    try {
      bytes.fillRange(0, bytes.length, 0);
    } on UnsupportedError {
      // Unmodifiable byte views cannot be zeroed in place.
    }
  }

  Future<void> _export() async {
    if (_loading) return;
    if (_format != PersonalDataExportFormat.zip &&
        _selectedCategories.isEmpty) {
      setState(() {
        _error = 'Select at least one category to export.';
        _status = null;
      });
      return;
    }
    final cancellation =
        (widget.cancellationFactory ?? PersonalDataExportCancellation.new)();
    setState(() {
      _loading = true;
      _canceling = false;
      _error = null;
      _status = null;
    });
    _cancellation = cancellation;
    var cleanupFailureReported = false;
    try {
      if (_format == PersonalDataExportFormat.zip) {
        final result = await widget.repository.exportPersonalData(
          widget.ownerId,
          cancellation: cancellation,
          onProgress: (completed, total) {
            if (mounted &&
                !_canceling &&
                widget.currentOwner() == widget.ownerId &&
                widget.currentGeneration() == widget.generation) {
              setState(
                () => _status = 'Exporting category $completed of $total…',
              );
            }
          },
        );
        try {
          if (!mounted ||
              widget.currentOwner() != widget.ownerId ||
              widget.currentGeneration() != widget.generation) {
            return;
          }
          if (cancellation.isCancelled) {
            throw const PersonalDataExportCancelled();
          }
          final sharing = _archiveSharer.shareArchive(result.archiveBytes);
          _clearArchiveBytes(result.archiveBytes);
          if (!mounted ||
              widget.currentOwner() != widget.ownerId ||
              widget.currentGeneration() != widget.generation) {
            unawaited(
              sharing.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
            );
            return;
          }
          setState(() {
            _sharing = true;
            _status = result.isComplete
                ? 'Opening the share sheet for your ZIP archive…'
                : 'This ZIP is partial. Unavailable categories are listed in its manifest: ${result.unavailableCategories.join(', ')}';
          });
          final shareStatus = await sharing;
          if (!mounted ||
              widget.currentOwner() != widget.ownerId ||
              widget.currentGeneration() != widget.generation) {
            return;
          }
          setState(
            () => _status = [
              if (!result.isComplete)
                'Partial export. Unavailable categories: ${result.unavailableCategories.join(', ')}.',
              shareStatus == PersonalArchiveShareOutcome.dismissed
                  ? 'Sharing was canceled. The temporary archive has been removed.'
                  : 'The share sheet closed. Check the destination you selected.',
            ].join(' '),
          );
        } finally {
          _clearArchiveBytes(result.archiveBytes);
        }
      } else {
        final range = _effectiveDateRange();
        final categories = Set<PersonalDataReportCategory>.of(
          _selectedCategories,
        );
        void onProgress(int completed, int total) {
          if (mounted &&
              !_canceling &&
              widget.currentOwner() == widget.ownerId &&
              widget.currentGeneration() == widget.generation) {
            setState(
              () => _status = 'Preparing table $completed of $total…',
            );
          }
        }

        final formatted = _format == PersonalDataExportFormat.csv
            ? await widget.repository.exportPersonalDataCsv(
                widget.ownerId,
                categories: categories,
                dateRange: range,
                cancellation: cancellation,
                onProgress: onProgress,
              )
            : await widget.repository.exportPersonalDataPdf(
                widget.ownerId,
                categories: categories,
                dateRange: range,
                cancellation: cancellation,
                onProgress: onProgress,
              );
        try {
          if (!mounted ||
              widget.currentOwner() != widget.ownerId ||
              widget.currentGeneration() != widget.generation) {
            return;
          }
          if (cancellation.isCancelled) {
            throw const PersonalDataExportCancelled();
          }
          final sharing = _archiveSharer.shareFile(
            formatted.bytes,
            filename: formatted.filename,
            mimeType: formatted.mimeType,
            title: formatted.title,
          );
          _clearArchiveBytes(formatted.bytes);
          if (!mounted ||
              widget.currentOwner() != widget.ownerId ||
              widget.currentGeneration() != widget.generation) {
            unawaited(
              sharing.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
            );
            return;
          }
          final label = _format == PersonalDataExportFormat.csv
              ? 'CSV export'
              : 'PDF report';
          setState(() {
            _sharing = true;
            _status = 'Opening the share sheet for your $label…';
          });
          final shareStatus = await sharing;
          if (!mounted ||
              widget.currentOwner() != widget.ownerId ||
              widget.currentGeneration() != widget.generation) {
            return;
          }
          setState(
            () => _status = [
              if (formatted.unavailableCategories.isNotEmpty)
                'Partial export. Unavailable categories: ${formatted.unavailableCategories.join(', ')}.',
              if (formatted.truncatedSections.isNotEmpty)
                'Some sections were capped in this PDF (${formatted.truncatedSections.join(', ')}). Export CSV or ZIP for all rows.',
              shareStatus == PersonalArchiveShareOutcome.dismissed
                  ? 'Sharing was canceled. The temporary file has been removed.'
                  : 'The share sheet closed. Check the destination you selected.',
            ].join(' '),
          );
        } finally {
          _clearArchiveBytes(formatted.bytes);
        }
      }
    } on PersonalDataExportCancelled {
      if (mounted &&
          widget.currentOwner() == widget.ownerId &&
          widget.currentGeneration() == widget.generation) {
        setState(() => _status = 'Export canceled; partial data was cleared.');
      }
    } on PersonalDataIdentityChanged {
      if (mounted && widget.currentOwner() == widget.ownerId) {
        setState(
          () =>
              _error = 'The signed-in account changed. Start the export again.',
        );
      }
    } on PersonalArchiveCleanupFailure {
      cleanupFailureReported = true;
      if (mounted &&
          widget.currentOwner() == widget.ownerId &&
          widget.currentGeneration() == widget.generation) {
        setState(
          () => _error = 'The share sheet may have completed, but removal of the temporary file could not be confirmed. Check app storage before retrying.',
        );
      }
    } on Object {
      if (mounted &&
          widget.currentOwner() == widget.ownerId &&
          widget.currentGeneration() == widget.generation) {
        setState(
          () => _error = 'We could not prepare your export. Please retry.',
        );
      }
    } finally {
      if (!cleanupFailureReported) {
        try {
          await _archiveSharer.cleanup();
        } on PersonalArchiveCleanupFailure {
          if (mounted &&
              widget.currentOwner() == widget.ownerId &&
              widget.currentGeneration() == widget.generation) {
            setState(
              () => _error = 'The temporary export file could not be removed from app storage. Check app storage before retrying.',
            );
          }
        }
      }
      _sharing = false;
      _canceling = false;
      _cancellation = null;
      if (mounted &&
          widget.currentOwner() == widget.ownerId &&
          widget.currentGeneration() == widget.generation) {
        setState(() => _loading = false);
      }
    }
  }

  String _exportButtonLabel() {
    if (_loading) {
      if (_canceling) return 'Canceling export…';
      if (_sharing) return 'Sharing export…';
      return 'Preparing export…';
    }
    return switch (_format) {
      PersonalDataExportFormat.zip => 'Prepare and share ZIP export',
      PersonalDataExportFormat.csv => 'Prepare and share CSV export',
      PersonalDataExportFormat.pdf => 'Prepare and share PDF report',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic =
        theme.extension<AppSemanticColors>() ??
        (theme.brightness == Brightness.dark
            ? AppSemanticColors.dark
            : AppSemanticColors.light);
    final labelStyle = theme.textTheme.labelMedium?.copyWith(
      color: colors.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Format', style: labelStyle),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final format in PersonalDataExportFormat.values)
              ChoiceChip(
                key: Key('personal_data_export_format_${format.name}'),
                label: Text(format.label),
                selected: _format == format,
                onSelected: _loading
                    ? null
                    : (selected) {
                        if (selected) {
                          setState(() {
                            _format = format;
                            _error = null;
                          });
                        }
                      },
              ),
          ],
        ),
        if (_format != PersonalDataExportFormat.zip) ...[
          const SizedBox(height: AppSpacing.md),
          Text('Categories', style: labelStyle),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final category in PersonalDataReportCategory.values)
                FilterChip(
                  key: Key('personal_data_export_category_${category.fileSlug}'),
                  label: Text(category.label),
                  selected: _selectedCategories.contains(category),
                  onSelected: _loading
                      ? null
                      : (selected) {
                          setState(() {
                            if (selected) {
                              _selectedCategories.add(category);
                            } else {
                              _selectedCategories.remove(category);
                            }
                            _error = null;
                          });
                        },
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text('Date range', style: labelStyle),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final preset in _DatePreset.values)
                ChoiceChip(
                  key: Key('personal_data_export_range_${preset.name}'),
                  label: Text(preset.label),
                  selected: _datePreset == preset,
                  onSelected: _loading
                      ? null
                      : (selected) {
                          if (!selected) return;
                          if (preset == _DatePreset.custom) {
                            unawaited(_pickCustomDateRange());
                          } else {
                            setState(() {
                              _datePreset = preset;
                              _error = null;
                            });
                          }
                        },
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _format == PersonalDataExportFormat.pdf
                ? 'Period: ${_effectiveDateRange().describe()}. PDF omits account IDs, Storage paths, and photo binaries.'
                : 'Period: ${_effectiveDateRange().describe()}. Multiple categories are bundled into one ZIP.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        AppActionButton(
          key: const Key('personal_data_export'),
          variant: AppButtonVariant.primary,
          leadingIcon: Icons.download_outlined,
          isLoading: _loading,
          expand: true,
          onPressed: _loading ? null : _export,
          label: _exportButtonLabel(),
        ),
        if (_loading && !_sharing) ...[
          const SizedBox(height: AppSpacing.xs),
          AppActionButton(
            key: const Key('personal_data_export_cancel'),
            variant: AppButtonVariant.text,
            expand: true,
            onPressed: _canceling ? null : _requestCancellation,
            label: _canceling ? 'Canceling export…' : 'Cancel export',
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          _PersonalDataFeedbackBanner(
            messageKey: const Key('personal_data_export_error'),
            message: _error!,
            icon: Icons.error_outline,
            background: colors.errorContainer,
            foreground: colors.onErrorContainer,
          ),
        ],
        if (_status != null) ...[
          const SizedBox(height: AppSpacing.sm),
          _PersonalDataFeedbackBanner(
            messageKey: const Key('personal_data_export_status'),
            message: _status!,
            icon: Icons.info_outline,
            background: semantic.infoContainer,
            foreground: semantic.onInfoContainer,
          ),
        ],
      ],
    );
  }
}

class _RestorePanel extends StatefulWidget {
  const _RestorePanel({
    required this.repository,
    required this.ownerId,
    required this.generation,
    required this.currentOwner,
    required this.currentGeneration,
    this.backupFilePicker,
    this.cancellationFactory,
  });

  final PersonalDataRepository repository;
  final String ownerId;
  final int generation;
  final String? Function() currentOwner;
  final int Function() currentGeneration;
  final PersonalDataBackupFilePicker? backupFilePicker;
  final PersonalDataExportCancellation Function()? cancellationFactory;

  @override
  State<_RestorePanel> createState() => _RestorePanelState();
}

class _RestorePanelState extends State<_RestorePanel> {
  bool _validating = false;
  bool _restoring = false;
  bool _commitStarted = false;
  bool _canceling = false;
  PersonalDataBackupValidationResult? _validation;
  PersonalDataExportCancellation? _cancellation;
  String? _status;
  String? _error;

  @override
  void dispose() {
    _validation?.disposeBuffers();
    try {
      _cancellation?.cancel();
    } catch (_) {
      // Ignore cancellation errors during teardown.
    }
    super.dispose();
  }

  Future<List<int>?> _defaultPickBackupZip() async {
    const zipGroup = XTypeGroup(
      label: 'FitTrack backup ZIP',
      extensions: ['zip'],
      mimeTypes: ['application/zip'],
    );
    final file = await openFile(acceptedTypeGroups: const [zipGroup]);
    if (file == null) return null;
    final length = await file.length();
    if (length > PersonalDataRestoreLimits.maxCompressedBytes) {
      return Uint8List(PersonalDataRestoreLimits.maxCompressedBytes + 1);
    }
    return file.readAsBytes();
  }

  void _clearSelection() {
    _validation?.disposeBuffers();
    setState(() {
      _validation = null;
      _error = null;
      _status = null;
    });
  }

  Future<void> _selectAndValidate() async {
    if (_validating || _restoring) return;
    _validation?.disposeBuffers();
    setState(() {
      _validating = true;
      _validation = null;
      _error = null;
      _status = 'Validating backup archive…';
    });
    try {
      final picker = widget.backupFilePicker ?? _defaultPickBackupZip;
      final bytes = await picker();
      if (!mounted ||
          widget.currentOwner() != widget.ownerId ||
          widget.currentGeneration() != widget.generation) {
        return;
      }
      if (bytes == null) {
        setState(() => _status = null);
        return;
      }
      final result = validatePersonalDataBackupArchive(
        bytes,
        currentAccountEmail: widget.repository.accountEmail,
      );
      if (bytes is Uint8List && bytes.isNotEmpty) {
        try {
          bytes.fillRange(0, bytes.length, 0);
        } on UnsupportedError {
          // Ignore unmodifiable views.
        }
      }
      if (!mounted ||
          widget.currentOwner() != widget.ownerId ||
          widget.currentGeneration() != widget.generation) {
        result.disposeBuffers();
        return;
      }
      setState(() {
        _validation = result;
        _status = null;
        _error = result.isValid
            ? null
            : (result.errors.isNotEmpty
                  ? result.errors.first
                  : 'The selected backup archive is invalid.');
      });
    } on Object {
      if (mounted &&
          widget.currentOwner() == widget.ownerId &&
          widget.currentGeneration() == widget.generation) {
        setState(() {
          _status = null;
          _error = 'Could not read the selected backup file. Please try again.';
        });
      }
    } finally {
      if (mounted &&
          widget.currentOwner() == widget.ownerId &&
          widget.currentGeneration() == widget.generation) {
        setState(() => _validating = false);
      }
    }
  }

  void _requestCancel() {
    if (!_restoring || _commitStarted || _canceling) return;
    final cancellation = _cancellation;
    if (cancellation == null) return;
    setState(() {
      _canceling = true;
      _status = 'Canceling restore…';
    });
    cancellation.cancel();
  }

  Future<void> _confirmRestore() async {
    final validation = _validation;
    if (validation == null || !validation.canRestore || _restoring) return;
    final cancellation =
        (widget.cancellationFactory ?? PersonalDataExportCancellation.new)();
    _cancellation = cancellation;
    setState(() {
      _restoring = true;
      _commitStarted = false;
      _canceling = false;
      _error = null;
      _status = 'Preparing restore…';
    });
    try {
      final result = await widget.repository.restorePersonalData(
        widget.ownerId,
        validation,
        cancellation: cancellation,
        onStage: (stage) {
          if (mounted &&
              !_canceling &&
              widget.currentOwner() == widget.ownerId &&
              widget.currentGeneration() == widget.generation) {
            setState(() => _status = stage);
          }
        },
        onCommitStarted: () {
          if (mounted &&
              widget.currentOwner() == widget.ownerId &&
              widget.currentGeneration() == widget.generation) {
            setState(() => _commitStarted = true);
          }
        },
      );
      if (!mounted ||
          widget.currentOwner() != widget.ownerId ||
          widget.currentGeneration() != widget.generation) {
        return;
      }
      validation.disposeBuffers();
      setState(() {
        _validation = null;
        _status =
            'Restore complete: ${result.totalInserted} inserted, ${result.totalSkipped} skipped'
            '${result.photosUploaded > 0 ? ', ${result.photosUploaded} photo(s) uploaded' : ''}.';
      });
    } on PersonalDataExportCancelled {
      if (mounted &&
          widget.currentOwner() == widget.ownerId &&
          widget.currentGeneration() == widget.generation) {
        setState(
          () => _status =
              'Restore canceled before database commit. No existing records were changed.',
        );
      }
    } on PersonalDataIdentityChanged {
      if (mounted && widget.currentOwner() == widget.ownerId) {
        setState(
          () => _error =
              'The signed-in account changed. Restart the restore after verifying your account.',
        );
      }
    } on PersonalDataRestoreValidationException catch (error) {
      if (mounted &&
          widget.currentOwner() == widget.ownerId &&
          widget.currentGeneration() == widget.generation) {
        setState(() => _error = error.message);
      }
    } on PersonalDataRestoreFailure catch (error) {
      if (mounted &&
          widget.currentOwner() == widget.ownerId &&
          widget.currentGeneration() == widget.generation) {
        final warning = error.compensationWarning;
        setState(
          () => _error = warning == null
              ? error.message
              : '${error.message} $warning',
        );
      }
    } on Object {
      if (mounted &&
          widget.currentOwner() == widget.ownerId &&
          widget.currentGeneration() == widget.generation) {
        setState(
          () => _error =
              'Restore failed and changes were rolled back. Existing records were not modified.',
        );
      }
    } finally {
      _cancellation = null;
      _commitStarted = false;
      _canceling = false;
      if (mounted &&
          widget.currentOwner() == widget.ownerId &&
          widget.currentGeneration() == widget.generation) {
        setState(() => _restoring = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic =
        theme.extension<AppSemanticColors>() ??
        (theme.brightness == Brightness.dark
            ? AppSemanticColors.dark
            : AppSemanticColors.light);
    final validation = _validation;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (validation == null || !validation.isValid)
          AppActionButton(
            key: const Key('personal_data_restore_select'),
            variant: AppButtonVariant.secondary,
            leadingIcon: Icons.upload_file_outlined,
            isLoading: _validating,
            expand: true,
            onPressed: _validating || _restoring ? null : _selectAndValidate,
            label: _validating ? 'Validating backup…' : 'Select backup ZIP',
          ),
        if (validation != null && validation.isValid) ...[
          Container(
            key: const Key('personal_data_restore_summary'),
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Backup summary',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Source account: ${validation.sourceEmail ?? 'Not recorded'}',
                  style: theme.textTheme.bodySmall,
                ),
                if (validation.generatedAt != null)
                  Text(
                    'Created (UTC): ${validation.generatedAt}',
                    style: theme.textTheme.bodySmall,
                  ),
                Text(
                  'Records ready to check: ${validation.totalRecordCount} across ${validation.categoryCounts.length} categories',
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  'Conflict policy: Existing records are kept and skipped.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (validation.unavailableCategories.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Unavailable in backup: ${validation.unavailableCategories.join(', ')}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.error,
                    ),
                  ),
                ],
                if (validation.warnings.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  for (final warning in validation.warnings)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        warning,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: validation.accountMismatch
                              ? colors.error
                              : semantic.onWarningContainer,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppActionButton(
            key: const Key('personal_data_restore_confirm'),
            variant: AppButtonVariant.primary,
            leadingIcon: Icons.restore_outlined,
            isLoading: _restoring,
            expand: true,
            onPressed: _restoring || !validation.canRestore
                ? null
                : _confirmRestore,
            label: _restoring ? 'Restoring backup…' : 'Restore backup',
          ),
          const SizedBox(height: AppSpacing.xs),
          if (_restoring && !_commitStarted)
            AppActionButton(
              key: const Key('personal_data_restore_cancel'),
              variant: AppButtonVariant.text,
              expand: true,
              onPressed: _canceling ? null : _requestCancel,
              label: _canceling ? 'Canceling restore…' : 'Cancel restore',
            )
          else if (!_restoring)
            AppActionButton(
              key: const Key('personal_data_restore_clear'),
              variant: AppButtonVariant.text,
              expand: true,
              onPressed: _clearSelection,
              label: 'Choose a different backup',
            ),
        ],
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          _PersonalDataFeedbackBanner(
            messageKey: const Key('personal_data_restore_error'),
            message: _error!,
            icon: Icons.error_outline,
            background: colors.errorContainer,
            foreground: colors.onErrorContainer,
          ),
        ],
        if (_status != null) ...[
          const SizedBox(height: AppSpacing.sm),
          _PersonalDataFeedbackBanner(
            messageKey: const Key('personal_data_restore_status'),
            message: _status!,
            icon: Icons.info_outline,
            background: semantic.infoContainer,
            foreground: semantic.onInfoContainer,
          ),
        ],
      ],
    );
  }
}

class DeleteAccountPage extends StatefulWidget {
  const DeleteAccountPage({super.key});
  @override
  State<DeleteAccountPage> createState() => _DeleteAccountPageState();
}

class _DeleteAccountPageState extends State<DeleteAccountPage> {
  static const _compactPaddingBreakpoint = 360.0;

  final _password = TextEditingController();
  bool _busy = false;
  bool _passwordVisible = false;
  String _confirmation = '';
  String? _message;
  String? _operationId;
  AccountDeletionState? _state;
  AccountDeletionResult? _failure;
  bool get _complete => _state == AccountDeletionState.completed;

  @override
  void dispose() {
    _password.clear();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || _confirmation != 'DELETE') return;
    final repository = PersonalDataRepositoryScope.maybeOf(context);
    final controller = AuthRepositoryScope.maybeControllerOf(context);
    final userId = controller?.userId;
    final generation = controller?.generation;
    if (repository == null ||
        controller == null ||
        userId == null ||
        controller.status != AuthSessionStatus.authenticated) {
      setState(() => _message = 'Sign in again before requesting deletion.');
      return;
    }
    final operation =
        _operationId ?? SupabasePersonalDataRepository.createOperationId();
    setState(() {
      _busy = true;
      _message = null;
      _failure = null;
      _operationId = operation;
    });
    final password = _password.text;
    _password.clear();
    try {
      final result = await repository.requestAccountDeletion(
        expectedUserId: userId,
        currentPassword: password,
        operationId: operation,
      );
      if (!mounted ||
          controller.userId != userId ||
          controller.generation != generation) {
        return;
      }
      if (result case AccountDeletionProgress(
        :final state,
        :final operationId,
      )) {
        setState(() {
          _state = state;
          _operationId = operationId;
          _failure = null;
        });
      } else {
        setState(() {
          _failure = result;
        });
      }
    } on Object {
      if (mounted &&
          controller.userId == userId &&
          controller.generation == generation) {
        setState(
          () => _failure = const AccountDeletionFailure(
            'Deletion status could not be confirmed. Check status or retry with the same operation.',
            retryable: true,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkStatus() async {
    final repository = PersonalDataRepositoryScope.maybeOf(context);
    final controller = AuthRepositoryScope.maybeControllerOf(context);
    final operation = _operationId;
    if (repository == null || operation == null || _busy) return;
    final owner = controller?.userId;
    final generation = controller?.generation;
    setState(() => _busy = true);
    try {
      final result = await repository.getAccountDeletionStatus(operation);
      if (!mounted ||
          (controller != null &&
              (controller.userId != owner ||
                  controller.generation != generation))) {
        return;
      }
      if (result case AccountDeletionProgress(
        :final state,
        :final operationId,
      )) {
        setState(() {
          _state = state;
          _operationId = operationId;
          _failure = null;
        });
      } else {
        setState(() => _failure = result);
      }
    } on Object {
      if (mounted &&
          (controller == null ||
              (controller.userId == owner &&
                  controller.generation == generation))) {
        setState(
          () => _failure = const AccountDeletionFailure(
            'Deletion status is not available yet. Check again later.',
            retryable: true,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finish() async {
    final controller = AuthRepositoryScope.maybeControllerOf(context);
    if (controller == null || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    var signedOut = false;
    try {
      final result = await controller.signOut();
      signedOut = result is AuthOperationSuccess;
    } on Object {
      signedOut = false;
    }
    if (!mounted) return;
    if (signedOut) {
      setState(() => _busy = false);
      Navigator.of(context).popUntil((route) => route.isFirst);
    } else {
      setState(() {
        _busy = false;
        _message = 'Your account has been permanently deleted, but local sign-out could not be completed. Your deleted account data cannot be restored. Try signing out again when possible.';
      });
    }
  }

  String _deletionStatusLabel(AccountDeletionState state) => switch (state) {
    AccountDeletionState.requestAccepted =>
      'Deletion request accepted and queued.',
    AccountDeletionState.storageCleanupInProgress =>
      'Removing private progress-photo files.',
    AccountDeletionState.storageCleanupCompleted =>
      'Private progress-photo files removed.',
    AccountDeletionState.databaseCleanupInProgress =>
      'Removing account records.',
    AccountDeletionState.databaseCleanupCompleted => 'Account records removed.',
    AccountDeletionState.authDeletionInProgress =>
      'Removing sign-in account identity.',
    AccountDeletionState.retryableFailure =>
      'Deletion paused after a temporary issue. You can retry.',
    AccountDeletionState.completed => 'Account deletion completed.',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mutedBody = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final semantic =
        theme.extension<AppSemanticColors>() ??
        (theme.brightness == Brightness.dark
            ? AppSemanticColors.dark
            : AppSemanticColors.light);
    final warningBackground = semantic.warningContainer;
    final warningForeground = semantic.onWarningContainer;
    final infoBackground = semantic.infoContainer;
    final infoForeground = semantic.onInfoContainer;
    final successForeground = semantic.success;
    final canDismiss = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    final backButton = canDismiss
        ? BackButton(
            onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
          )
        : null;
    if (_complete) {
      return PopScope(
        canPop: !_busy,
        child: Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: false,
            leading: backButton,
            title: const Text('Account deletion'),
          ),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, viewport) => SingleChildScrollView(
                key: const Key('account_deletion_complete_scroll'),
                padding: EdgeInsets.symmetric(
                  horizontal: viewport.maxWidth < _compactPaddingBreakpoint
                      ? AppSpacing.md
                      : AppSpacing.lg,
                  vertical: AppSpacing.lg,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSizes.pageContentCompact,
                    ),
                    child: AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              Icons.check_circle_outline,
                              size: AppIconSizes.illustration,
                              color: successForeground,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Semantics(
                            container: true,
                            header: true,
                            label: 'Account deletion completed',
                            child: ExcludeSemantics(
                              child: Text(
                                'Account deletion completed',
                                style: theme.textTheme.titleLarge,
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Text(
                            'The trusted deletion service confirmed storage cleanup, database cleanup, and Auth identity deletion. This action is permanent.',
                            style: mutedBody,
                          ),
                          if (_message != null) ...[
                            const SizedBox(height: AppSpacing.md),
                            _PersonalDataFeedbackBanner(
                              messageKey: const Key('account_deletion_message'),
                              message: _message!,
                              icon: Icons.warning_amber_rounded,
                              background: warningBackground,
                              foreground: warningForeground,
                            ),
                          ],
                          const SizedBox(height: AppSpacing.xl),
                          AppActionButton(
                            key: const Key('account_deletion_finish'),
                            label: _busy
                                ? 'Signing out…'
                                : _message != null
                                ? 'Retry sign out'
                                : 'Return to sign in',
                            isLoading: _busy,
                            expand: true,
                            onPressed: _busy ? null : _finish,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    final confirmationError =
        _confirmation.isNotEmpty && _confirmation != 'DELETE'
        ? 'Type DELETE in capital letters to confirm.'
        : null;
    final canSubmit =
        !_busy && _confirmation == 'DELETE' && _password.text.isNotEmpty;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: backButton,
          title: const Text('Delete account'),
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, viewport) => SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: viewport.maxWidth < _compactPaddingBreakpoint
                    ? AppSpacing.md
                    : AppSpacing.lg,
                vertical: AppSpacing.lg,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSizes.pageContentCompact,
                  ),
                  child: AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SectionHeader(
                          title: 'Permanent account deletion',
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          'This permanently deletes your Auth identity, email, profile, goals, custom exercises and foods, workout plans and history, cardio, steps, meals and saved nutrient snapshots, hydration, weight history, photo metadata, and private progress-photo files.',
                          style: mutedBody,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          'Cleanup runs in a trusted backend. Private photo objects are removed before database records, and the Auth identity is deleted last. Once accepted, account data access is paused until cleanup finishes. If cleanup partially fails, sign in again and retry. Local appearance preferences and feature-specific local notification and tracking settings remain on this device. A minimal operation status may remain without the account ID after completion. Provider backups may follow separate retention periods; FitTrack cannot promise immediate purge from those copies.',
                          style: mutedBody,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        TextField(
                          key: const Key('account_deletion_password'),
                          controller: _password,
                          onChanged: (_) => setState(() {}),
                          obscureText: !_passwordVisible,
                          autocorrect: false,
                          enableSuggestions: false,
                          enabled: !_busy,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.password],
                          decoration: InputDecoration(
                            labelText: 'Current password',
                            hintText: 'Enter your current password',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              tooltip: _passwordVisible
                                  ? 'Hide current password'
                                  : 'Show current password',
                              onPressed: _busy
                                  ? null
                                  : () => setState(
                                      () =>
                                          _passwordVisible = !_passwordVisible,
                                    ),
                              icon: Icon(
                                _passwordVisible
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextField(
                          key: const Key('account_deletion_confirmation'),
                          enabled: !_busy,
                          textInputAction: TextInputAction.done,
                          onChanged: (value) =>
                              setState(() => _confirmation = value),
                          onSubmitted: (_) {
                            if (canSubmit) _submit();
                          },
                          decoration: InputDecoration(
                            labelText: 'Type DELETE to confirm',
                            helperText: 'Case-sensitive confirmation.',
                            errorText: confirmationError,
                            errorMaxLines: 2,
                          ),
                        ),
                        if (_failure != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          _PersonalDataFeedbackBanner(
                            messageKey: const Key('account_deletion_error'),
                            message: _failure is AccountDeletionFailure
                                ? (_failure as AccountDeletionFailure).message
                                : 'Deletion is still in progress.',
                            icon: Icons.error_outline,
                            background: colors.errorContainer,
                            foreground: colors.onErrorContainer,
                          ),
                        ],
                        if (_state != null &&
                            _state !=
                                AccountDeletionState.retryableFailure) ...[
                          const SizedBox(height: AppSpacing.md),
                          _PersonalDataFeedbackBanner(
                            messageKey: const Key('account_deletion_status'),
                            message:
                                'Deletion status: ${_deletionStatusLabel(_state!)}',
                            icon: Icons.info_outline,
                            background: infoBackground,
                            foreground: infoForeground,
                          ),
                        ],
                        if (_message != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          _PersonalDataFeedbackBanner(
                            messageKey: const Key('account_deletion_message'),
                            message: _message!,
                            icon: Icons.warning_amber_rounded,
                            background: warningBackground,
                            foreground: warningForeground,
                          ),
                        ],
                        const SizedBox(height: AppSpacing.lg),
                        AppActionButton(
                          key: const Key('account_deletion_submit'),
                          variant: AppButtonVariant.destructive,
                          leadingIcon: Icons.delete_forever,
                          label: _busy
                              ? 'Processing deletion…'
                              : _operationId == null
                              ? 'Permanently delete my account'
                              : 'Retry deletion',
                          isLoading: _busy,
                          expand: true,
                          onPressed: canSubmit ? _submit : null,
                        ),
                        if (_operationId != null) ...[
                          const SizedBox(height: AppSpacing.xs),
                          AppActionButton(
                            key: const Key('account_deletion_check_status'),
                            label: 'Check deletion status',
                            variant: AppButtonVariant.text,
                            expand: true,
                            onPressed: _busy ? null : _checkStatus,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PersonalDataFeedbackBanner extends StatelessWidget {
  const _PersonalDataFeedbackBanner({
    required this.messageKey,
    required this.message,
    required this.icon,
    required this.background,
    required this.foreground,
  });

  final Key messageKey;
  final String message;
  final IconData icon;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    label: message,
    child: ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: AppIconSizes.standard, color: foreground),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  key: messageKey,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: foreground),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
