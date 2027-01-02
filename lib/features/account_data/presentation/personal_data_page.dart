import 'dart:async';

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
import '../../workouts/presentation/exercise_media_scope.dart';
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
                            'Creates a portable ZIP with a manifest, separate structured JSON data files, documentation, and private progress-photo files when available. Empty and unavailable categories are identified separately.',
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
    final semantic =
        theme.extension<AppSemanticColors>() ??
        (theme.brightness == Brightness.dark
            ? AppSemanticColors.dark
            : AppSemanticColors.light);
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
        if (state == AccountDeletionState.completed) {
          await _purgeLocalCustomExerciseMedia(userId);
          if (!mounted) return;
        }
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

  Future<void> _purgeLocalCustomExerciseMedia(String? ownerUserId) async {
    if (ownerUserId == null || ownerUserId.trim().isEmpty || !mounted) return;
    final mediaScope = ExerciseMediaScope.maybeOf(context);
    if (mediaScope == null) return;
    try {
      await mediaScope.mediaStore.purgeOwnerData(ownerUserId);
    } on Object {
      // Local custom media cleanup is best-effort after confirmed backend deletion.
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
        if (state == AccountDeletionState.completed) {
          await _purgeLocalCustomExerciseMedia(owner);
          if (!mounted) return;
        }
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
