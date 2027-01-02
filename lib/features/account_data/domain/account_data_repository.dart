import 'personal_data_export.dart';
import 'personal_data_report_common.dart';
import 'personal_data_restore.dart';

enum AccountDeletionState {
  requestAccepted,
  storageCleanupInProgress,
  storageCleanupCompleted,
  databaseCleanupInProgress,
  databaseCleanupCompleted,
  authDeletionInProgress,
  retryableFailure,
  completed,
}

sealed class AccountDeletionResult {
  const AccountDeletionResult();
}

class AccountDeletionProgress extends AccountDeletionResult {
  const AccountDeletionProgress(this.state, {required this.operationId});
  final AccountDeletionState state;
  final String operationId;
}

class AccountDeletionFailure extends AccountDeletionResult {
  const AccountDeletionFailure(this.message, {this.retryable = false});
  final String message;
  final bool retryable;
}

abstract interface class PersonalDataRepository {
  String? get currentUserId;
  int get identityRevision;
  String? get accountEmail;
  Future<PersonalDataExport> exportPersonalData(
    String expectedUserId, {
    PersonalDataExportCancellation? cancellation,
    void Function(int completedCategories, int totalCategories)? onProgress,
  });
  Future<PersonalDataFormattedExport> exportPersonalDataCsv(
    String expectedUserId, {
    required Set<PersonalDataReportCategory> categories,
    PersonalDataDateRange? dateRange,
    PersonalDataExportCancellation? cancellation,
    void Function(int completed, int total)? onProgress,
  });
  Future<PersonalDataFormattedExport> exportPersonalDataPdf(
    String expectedUserId, {
    required Set<PersonalDataReportCategory> categories,
    PersonalDataDateRange? dateRange,
    PersonalDataExportCancellation? cancellation,
    void Function(int completed, int total)? onProgress,
  });
  Future<PersonalDataRestoreResult> restorePersonalData(
    String expectedUserId,
    PersonalDataBackupValidationResult validation, {
    PersonalDataExportCancellation? cancellation,
    void Function(String stage)? onStage,
    void Function()? onCommitStarted,
  });
  Future<AccountDeletionResult> requestAccountDeletion({
    required String expectedUserId,
    required String currentPassword,
    required String operationId,
  });
  Future<AccountDeletionResult> getAccountDeletionStatus(String operationId);
}

abstract interface class DisposablePersonalDataRepository
    implements PersonalDataRepository {
  Future<void> dispose();
}
