import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../workouts/data/local_custom_exercise_cache.dart';
import '../domain/account_data_repository.dart';
import '../domain/personal_data_csv_export.dart';
import '../domain/personal_data_export.dart';
import '../domain/personal_data_pdf_export.dart';
import '../domain/personal_data_report_common.dart';
import '../domain/personal_data_restore.dart';

class SupabasePersonalDataRepository
    implements
        DisposablePersonalDataRepository,
        PersonalDataExportGateway,
        PersonalDataRestoreGateway {
  SupabasePersonalDataRepository(
    this._client, {
    this._customExerciseCache,
  }) {
    _observedUserId = currentUserId;
    _authSubscription = _client.auth.onAuthStateChange.listen((event) {
      final next = event.session?.user.id;
      if (!_sameUuid(next, _observedUserId)) {
        _observedUserId = next;
        _identityRevision++;
      }
    });
  }

  final SupabaseClient _client;
  final LocalCustomExerciseCache? _customExerciseCache;
  late final StreamSubscription<AuthState> _authSubscription;
  String? _observedUserId;
  int _identityRevision = 0;

  @override
  String? get currentUserId => _client.auth.currentUser?.id;

  @override
  int get identityRevision => _identityRevision;

  @override
  Future<PersonalDataExport> exportPersonalData(
    String expectedUserId, {
    PersonalDataExportCancellation? cancellation,
    void Function(int completedCategories, int totalCategories)? onProgress,
  }) => PersonalDataExportService(
    this,
  ).export(expectedUserId, cancellation: cancellation, onProgress: onProgress);

  @override
  Future<PersonalDataFormattedExport> exportPersonalDataCsv(
    String expectedUserId, {
    required Set<PersonalDataReportCategory> categories,
    PersonalDataDateRange? dateRange,
    PersonalDataExportCancellation? cancellation,
    void Function(int completed, int total)? onProgress,
  }) => PersonalDataCsvExportService(this).export(
    expectedUserId,
    categories: categories,
    dateRange: dateRange,
    cancellation: cancellation,
    onProgress: onProgress,
  );

  @override
  Future<PersonalDataFormattedExport> exportPersonalDataPdf(
    String expectedUserId, {
    required Set<PersonalDataReportCategory> categories,
    PersonalDataDateRange? dateRange,
    PersonalDataExportCancellation? cancellation,
    void Function(int completed, int total)? onProgress,
  }) => PersonalDataPdfExportService(this).export(
    expectedUserId,
    categories: categories,
    dateRange: dateRange,
    cancellation: cancellation,
    onProgress: onProgress,
  );

  @override
  Future<PersonalDataRestoreResult> restorePersonalData(
    String expectedUserId,
    PersonalDataBackupValidationResult validation, {
    PersonalDataExportCancellation? cancellation,
    void Function(String stage)? onStage,
    void Function()? onCommitStarted,
  }) => PersonalDataRestoreService(this).restoreFromValidatedBackup(
    expectedUserId,
    validation,
    cancellation: cancellation,
    onStage: onStage,
    onCommitStarted: onCommitStarted,
  );

  Future<void> _clearLocalOwnerCustomExerciseCache(String? ownerId) async {
    if (ownerId == null || ownerId.trim().isEmpty) return;
    await _customExerciseCache?.clearExercises(ownerId);
  }

  @override
  String? get accountEmail => _client.auth.currentUser?.email;

  @override
  String? get accountCreatedAt => _client.auth.currentUser?.createdAt;

  @override
  String? get accountDisplayName {
    final value = _client.auth.currentUser?.userMetadata?['full_name'];
    return value is String ? value : null;
  }

  @override
  Future<List<Map<String, dynamic>>> listOwnedRows({
    required String table,
    required String ownerColumn,
    required String ownerId,
    required int offset,
    required int limit,
  }) async {
    if (!_sameUuid(currentUserId, ownerId)) {
      throw const PersonalDataIdentityChanged();
    }
    final rows = await _client
        .from(table)
        .select()
        .eq(ownerColumn, ownerId)
        .range(offset, offset + limit - 1);
    if (!_sameUuid(currentUserId, ownerId)) {
      throw const PersonalDataIdentityChanged();
    }
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  @override
  Future<List<int>> downloadPrivatePhoto(String storagePath) async {
    final user = _client.auth.currentUser;
    if (user == null ||
        !storagePath.toLowerCase().startsWith('${user.id.toLowerCase()}/')) {
      throw const PersonalDataIdentityChanged();
    }
    final bytes = await _client.storage
        .from('progress-photos')
        .download(storagePath);
    if (!_sameUuid(currentUserId, user.id)) {
      throw const PersonalDataIdentityChanged();
    }
    return bytes;
  }

  @override
  Future<bool> uploadPrivatePhoto({
    required String storagePath,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null ||
        !storagePath.toLowerCase().startsWith('${user.id.toLowerCase()}/')) {
      throw const PersonalDataIdentityChanged();
    }
    try {
      await _client.storage
          .from('progress-photos')
          .uploadBinary(
            storagePath,
            bytes,
            fileOptions: FileOptions(contentType: mimeType, upsert: false),
          );
      if (!_sameUuid(currentUserId, user.id)) {
        throw const PersonalDataIdentityChanged();
      }
      return true;
    } on StorageException catch (error) {
      final status = error.statusCode;
      final lower = error.message.toLowerCase();
      if (status == '409' ||
          lower.contains('already exists') ||
          lower.contains('duplicate')) {
        return false;
      }
      rethrow;
    }
  }

  @override
  Future<void> deletePrivatePhoto(String storagePath) async {
    final user = _client.auth.currentUser;
    if (user == null ||
        !storagePath.toLowerCase().startsWith('${user.id.toLowerCase()}/')) {
      throw const PersonalDataIdentityChanged();
    }
    await _client.storage.from('progress-photos').remove([storagePath]);
  }

  @override
  Future<Map<String, dynamic>> restorePersonalDataRpc({
    required Map<String, List<Map<String, dynamic>>> payload,
    String mode = 'skip_existing',
  }) async {
    if (currentUserId == null) {
      throw const PersonalDataIdentityChanged();
    }
    final response = await _client.rpc(
      'fittrack_restore_personal_data_v1',
      params: {'p_payload': payload, 'p_mode': mode},
    );
    if (response is Map) {
      return Map<String, dynamic>.from(response);
    }
    throw StateError('Unexpected response from restore RPC.');
  }

  @override
  Future<void> onRestoreCompleted(String ownerUserId) =>
      _clearLocalOwnerCustomExerciseCache(ownerUserId);

  @override
  Future<AccountDeletionResult> requestAccountDeletion({
    required String expectedUserId,
    required String currentPassword,
    required String operationId,
  }) async {
    if (currentPassword.isEmpty || !_sameUuid(currentUserId, expectedUserId)) {
      return const AccountDeletionFailure(
        'Your account changed or the password was not provided. Sign in again and retry.',
      );
    }
    final startRevision = identityRevision;
    final email = _client.auth.currentUser?.email;
    if (email == null) {
      return const AccountDeletionFailure(
        'We could not verify your account. Sign in again and retry.',
      );
    }
    try {
      final authResponse = await _client.auth.signInWithPassword(
        email: email,
        password: currentPassword,
      );
      if (!_sameUuid(authResponse.session?.user.id, expectedUserId) ||
          !_sameUuid(currentUserId, expectedUserId) ||
          identityRevision != startRevision) {
        return const AccountDeletionFailure(
          'Your signed-in account changed. Reopen Settings and try again.',
        );
      }
    } on AuthException {
      return const AccountDeletionFailure(
        'The password could not be verified. Check it and try again.',
      );
    } on Object {
      return const AccountDeletionFailure(
        'We could not verify your account right now. Please try again.',
        retryable: true,
      );
    }

    try {
      final response = await _client.functions.invoke(
        'delete-account',
        body: {'intent': 'DELETE_MY_ACCOUNT', 'operation_id': operationId},
      );
      if (!_sameUuid(currentUserId, expectedUserId) ||
          identityRevision != startRevision) {
        return const AccountDeletionFailure(
          'Your signed-in account changed. Check deletion status after signing in again.',
          retryable: true,
        );
      }
      final parsed = _parseDeletionResponse(response.data, operationId);
      if (parsed case AccountDeletionProgress(
        state: AccountDeletionState.completed,
      )) {
        await _clearLocalOwnerCustomExerciseCache(expectedUserId);
      }
      return parsed;
    } on FunctionException {
      if (!_sameUuid(currentUserId, expectedUserId) ||
          identityRevision != startRevision) {
        return const AccountDeletionFailure(
          'Your signed-in account changed. Check deletion status after signing in again.',
          retryable: true,
        );
      }
      return getAccountDeletionStatus(operationId);
    } on Object {
      return const AccountDeletionFailure(
        'Deletion status could not be confirmed. Retry using the same operation.',
        retryable: true,
      );
    }
  }

  @override
  Future<AccountDeletionResult> getAccountDeletionStatus(
    String operationId,
  ) async {
    final startUserId = currentUserId;
    try {
      final response = await _client.functions.invoke(
        'delete-account',
        method: HttpMethod.get,
        queryParameters: {'operation_id': operationId},
      );
      final latestUserId = currentUserId;
      if (startUserId != null &&
          latestUserId != null &&
          !_sameUuid(latestUserId, startUserId)) {
        return const AccountDeletionFailure(
          'Your signed-in account changed. Check deletion status after signing in again.',
          retryable: true,
        );
      }
      final parsed = _parseDeletionResponse(response.data, operationId);
      if (parsed case AccountDeletionProgress(
        state: AccountDeletionState.completed,
      )) {
        await _clearLocalOwnerCustomExerciseCache(startUserId ?? latestUserId);
      }
      return parsed;
    } on Object {
      return const AccountDeletionFailure(
        'Deletion status is not available yet. Check again later.',
        retryable: true,
      );
    }
  }

  AccountDeletionResult _parseDeletionResponse(
    dynamic data,
    String operationId,
  ) {
    if (data is! Map) {
      return const AccountDeletionFailure(
        'Deletion status could not be confirmed. Retry using the same operation.',
        retryable: true,
      );
    }
    final rawState = data['state'];
    for (final state in AccountDeletionState.values) {
      if (state.name == rawState) {
        final actualOperationId = data['operation_id'];
        return AccountDeletionProgress(
          state,
          operationId: actualOperationId is String
              ? actualOperationId
              : operationId,
        );
      }
    }
    return const AccountDeletionFailure(
      'Deletion status could not be confirmed. Retry using the same operation.',
      retryable: true,
    );
  }

  @override
  Future<void> dispose() => _authSubscription.cancel();

  static String createOperationId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  static bool _sameUuid(String? left, String? right) =>
      (left == null && right == null) ||
      (left != null &&
          right != null &&
          left.toLowerCase() == right.toLowerCase());
}
