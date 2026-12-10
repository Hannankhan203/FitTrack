import 'personal_data_export.dart';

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
  Future<PersonalDataExport> exportPersonalData(
    String expectedUserId, {
    PersonalDataExportCancellation? cancellation,
    void Function(int completedCategories, int totalCategories)? onProgress,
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
