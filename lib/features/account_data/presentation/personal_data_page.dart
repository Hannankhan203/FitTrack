import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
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
import 'personal_data_archive_sharer.dart';
import 'personal_data_repository_scope.dart';

class PersonalDataPage extends StatelessWidget {
  const PersonalDataPage({
    this.archiveSharer,
    this.exportCancellationFactory,
    super.key,
  });

  final PersonalDataArchiveSharer? archiveSharer;
  final PersonalDataExportCancellation Function()? exportCancellationFactory;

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

  Widget _buildScaffold(
    BuildContext context, {
    required PersonalDataRepository? repository,
    required AuthSessionController? controller,
    required bool authenticated,
  }) => Scaffold(
    appBar: AppBar(title: const Text('Personal data')),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSizes.pageContentReading,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Your data belongs to you. Export a copy or permanently delete your account and its data.',
                ),
                const SizedBox(height: AppSpacing.md),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SectionHeader(title: 'Export your data'),
                      const SizedBox(height: AppSpacing.sm),
                      const Text(
                        'Creates a portable ZIP with a manifest, separate structured JSON data files, documentation, and private progress-photo files when available. Empty and unavailable categories are identified separately.',
                      ),
                      const SizedBox(height: AppSpacing.md),
                      if (repository == null || !authenticated)
                        const Text('Sign in to access your personal data.')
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
                      const SectionHeader(title: 'Delete your account'),
                      const SizedBox(height: AppSpacing.sm),
                      const Text(
                        'Deletion is permanent. It includes your account email, profile and goals, custom exercises and foods, workouts, cardio, steps, meals, hydration, weight history, and private progress photos.',
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      const Text(
                        'Deletion requires your current password and confirmation. The app reports completion only after the trusted deletion service confirms it. Device-local appearance and reminder preferences remain on this installation.',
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
  );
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

class _ExportPanelState extends State<_ExportPanel> {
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

  Future<void> _export() async {
    if (_loading) return;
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
        result.archiveBytes.fillRange(0, result.archiveBytes.length, 0);
        if (!mounted ||
            widget.currentOwner() != widget.ownerId ||
            widget.currentGeneration() != widget.generation) {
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
        result.archiveBytes.fillRange(0, result.archiveBytes.length, 0);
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
          () => _error = 'The share sheet may have completed, but removal of the temporary ZIP could not be confirmed. Check app storage before retrying.',
        );
      }
    } on Exception {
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
              () => _error = 'The temporary ZIP could not be removed from app storage. Check app storage before retrying.',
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppActionButton(
          key: const Key('personal_data_export'),
          variant: AppButtonVariant.primary,
          leadingIcon: Icons.download_outlined,
          isLoading: _loading,
          expand: true,
          onPressed: _loading ? null : _export,
          label: _loading
              ? (_canceling
                    ? 'Canceling export…'
                    : _sharing
                    ? 'Sharing export…'
                    : 'Preparing export…')
              : 'Prepare and share ZIP export',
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
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Semantics(
              container: true,
              liveRegion: true,
              label: _error!,
              child: ExcludeSemantics(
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
                        Icon(
                          Icons.error_outline,
                          size: 18,
                          color: colors.onErrorContainer,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            _error!,
                            key: const Key('personal_data_export_error'),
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
            ),
          ),
        if (_status != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Semantics(
              container: true,
              liveRegion: true,
              label: _status!,
              child: ExcludeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: semantic?.infoContainer ?? colors.primaryContainer,
                    borderRadius: BorderRadius.circular(AppRadii.control),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline,
                          size: 18,
                          color:
                              semantic?.onInfoContainer ??
                              colors.onPrimaryContainer,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            _status!,
                            key: const Key('personal_data_export_status'),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color:
                                  semantic?.onInfoContainer ??
                                  colors.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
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
  final _password = TextEditingController();
  bool _busy = false;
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
    } on Exception {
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
    } on Exception {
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
      if (mounted &&
          (controller == null ||
              (controller.userId == owner &&
                  controller.generation == generation))) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _finish() async {
    final controller = AuthRepositoryScope.maybeControllerOf(context);
    if (controller == null || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final result = await controller.signOut();
    if (!mounted) return;
    if (result is AuthOperationSuccess) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    } else {
      setState(() {
        _busy = false;
        _message =
            'Your account has been permanently deleted, but local sign-out could not be completed. Your deleted account data cannot be restored. Try signing out again when possible.';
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
    final semantic = theme.extension<AppSemanticColors>();
    final warningBackground =
        semantic?.warningContainer ?? colors.errorContainer;
    final warningForeground =
        semantic?.onWarningContainer ?? colors.onErrorContainer;
    final infoBackground = semantic?.infoContainer ?? colors.primaryContainer;
    final infoForeground =
        semantic?.onInfoContainer ?? colors.onPrimaryContainer;
    final successForeground = semantic?.success ?? colors.primary;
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
            child: SingleChildScrollView(
              key: const Key('account_deletion_complete_scroll'),
              padding: const EdgeInsets.all(AppSpacing.lg),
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
                            size: 52,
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
                        const Text(
                          'The trusted deletion service confirmed storage cleanup, database cleanup, and Auth identity deletion. This action is permanent.',
                        ),
                        if (_message != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          _DeletionFeedbackBanner(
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
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentCompact,
                ),
                child: AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SectionHeader(title: 'Permanent account deletion'),
                      const SizedBox(height: AppSpacing.md),
                      const Text(
                        'This permanently deletes your Auth identity, email, profile, goals, custom exercises and foods, workout plans and history, cardio, steps, meals and saved nutrient snapshots, hydration, weight history, photo metadata, and private progress-photo files.',
                      ),
                      const SizedBox(height: AppSpacing.md),
                      const Text(
                        'Cleanup runs in a trusted backend. Private photo objects are removed before database records, and the Auth identity is deleted last. Once accepted, account data access is paused until cleanup finishes. If cleanup partially fails, sign in again and retry. Local appearance and reminder preferences remain on this device. A minimal operation status may remain without the account ID after completion. Provider backups may follow separate retention periods; FitTrack cannot promise immediate purge from those copies.',
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      TextField(
                        key: const Key('account_deletion_password'),
                        controller: _password,
                        onChanged: (_) => setState(() {}),
                        obscureText: true,
                        enabled: !_busy,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.password],
                        decoration: const InputDecoration(
                          labelText: 'Current password',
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
                        _DeletionFeedbackBanner(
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
                          _state != AccountDeletionState.retryableFailure) ...[
                        const SizedBox(height: AppSpacing.md),
                        _DeletionFeedbackBanner(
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
                        _DeletionFeedbackBanner(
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
    );
  }
}

class _DeletionFeedbackBanner extends StatelessWidget {
  const _DeletionFeedbackBanner({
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
              Icon(icon, color: foreground),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  key: messageKey,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: foreground),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
