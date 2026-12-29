package com.example.fittrack.steps

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Receives `android.intent.action.BOOT_COMPLETED` (after first user unlock;
 * never Direct Boot) and delegates strictly to existing FitTrack runtime
 * components to provisionally restore background step tracking when authorized.
 *
 * Strict boundaries:
 * - Never initializes Flutter, accesses an Activity, reads Supabase tokens,
 *   creates a sensor listener directly, calculates steps, or writes daily totals.
 * - Never clears persisted owner authorization on skip or recoverable failure.
 * - Never retries in a loop from the receiver; recoverable failures set
 *   `pendingRestore = true` for foreground reconciliation on next app launch.
 */
class StepTrackingBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null || intent.action != Intent.ACTION_BOOT_COMPLETED) {
            return
        }

        val appContext = context.applicationContext
        val runtime = try {
            StepTrackingRuntime.getInstance(appContext)
        } catch (_: RuntimeException) {
            return
        }

        var reservedOwner: String? = null
        try {
            val record = runtime.getBootRestoreRecord()
            if (!record.isSchemaSupported) {
                // Never reinterpret or overwrite incompatible stored schema data.
                return
            }

            val rawOwner = record.authorizedOwnerUserId
            val ownerUserId = StepBootRestoreStore.normalizeOwnerUuid(rawOwner)
            if (ownerUserId == null) {
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.SKIPPED_NO_OWNER,
                    pendingRestore = false,
                    message = "No authorized owner configured for boot restoration.",
                )
                return
            }

            if (!record.trackingEnabled) {
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.SKIPPED_DISABLED,
                    pendingRestore = false,
                    message = "Automatic step tracking is disabled.",
                    expectedOwnerUserId = ownerUserId,
                )
                return
            }

            if (record.hasPendingPriorDayBlock) {
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.SKIPPED_ROLLOVER_BLOCKED,
                    pendingRestore = false,
                    message = "Prior-day step checkpoint synchronization is pending.",
                    expectedOwnerUserId = ownerUserId,
                )
                return
            }

            val currentSnapshot = runtime.snapshot()
            if (currentSnapshot.activeOwnerUserId != null &&
                currentSnapshot.activeOwnerUserId != ownerUserId
            ) {
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.ERROR,
                    pendingRestore = false,
                    message = "Another owner session is already active.",
                    expectedOwnerUserId = ownerUserId,
                )
                return
            }

            if (!runtime.hasSupportedStepSensor()) {
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.SENSOR_UNAVAILABLE,
                    pendingRestore = false,
                    message = "Device has no supported step sensor.",
                    expectedOwnerUserId = ownerUserId,
                )
                return
            }

            when (runtime.checkPermissionAllowedResult()) {
                StepPermissionManager.PermissionCheckOutcome.ALLOWED -> Unit
                StepPermissionManager.PermissionCheckOutcome.DENIED -> {
                    runtime.revokeBootRestoreOnPermissionDenied(
                        ownerUserId = ownerUserId,
                        message = "ACTIVITY_RECOGNITION permission is not granted.",
                    )
                    return
                }
                StepPermissionManager.PermissionCheckOutcome.ERROR -> {
                    runtime.recordBootRestoreOutcome(
                        status = BootRestoreStatus.ERROR,
                        pendingRestore = true,
                        message = "Temporary permission check failure after boot.",
                        expectedOwnerUserId = ownerUserId,
                    )
                    return
                }
            }

            if (currentSnapshot.isReady && currentSnapshot.activeOwnerUserId == ownerUserId) {
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.ALREADY_RUNNING,
                    pendingRestore = false,
                    message = "Background tracking service is already ready.",
                    expectedOwnerUserId = ownerUserId,
                )
                return
            }

            val prepareResult = runtime.prepareBootRestoreSession(
                expectedOwnerUserId = ownerUserId,
            )
            if (!prepareResult.canDispatch) {
                recordNonDispatchPrepareOutcome(
                    runtime = runtime,
                    ownerUserId = ownerUserId,
                    status = prepareResult.status,
                )
                return
            }

            reservedOwner = ownerUserId
            val startIntent = StepTrackingForegroundService.createStartIntent(
                context = appContext,
                ownerUserId = ownerUserId,
                trackingEnabled = true,
                title = StepNotificationManager.DEFAULT_TITLE,
                body = StepNotificationManager.FALLBACK_BODY,
                restoredFromBoot = true,
                startGeneration = prepareResult.dispatchGeneration,
            )
            val dispatchResult = StepTrackingForegroundService.dispatch(
                context = appContext,
                intent = startIntent,
            )
            if (dispatchResult.status != ServiceDispatchStatus.DISPATCHED) {
                val (bootStatus, pendingRetry, failureKey, defaultMessage) =
                    mapDispatchFailure(runtime, dispatchResult.status)
                val diagnostic = dispatchResult.message ?: defaultMessage
                runtime.releaseBootRestoreReservation(
                    ownerUserId = ownerUserId,
                    failureStatus = failureKey,
                    failureMessage = diagnostic,
                )
                if (bootStatus == BootRestoreStatus.PERMISSION_DENIED) {
                    runtime.revokeBootRestoreOnPermissionDenied(
                        ownerUserId = ownerUserId,
                        message = diagnostic,
                    )
                } else {
                    runtime.recordBootRestoreOutcome(
                        status = bootStatus,
                        pendingRestore = pendingRetry,
                        message = diagnostic,
                        expectedOwnerUserId = ownerUserId,
                    )
                }
            }
            // On DISPATCHED, StepTrackingForegroundService records STARTED with
            // pendingRestore = false ONLY after foreground promotion and sensor
            // ownership both succeed.
        } catch (error: RuntimeException) {
            val message = "Unexpected error during boot restoration dispatch."
            if (reservedOwner != null) {
                runtime.releaseBootRestoreReservation(
                    ownerUserId = reservedOwner,
                    failureStatus = "error",
                    failureMessage = message,
                )
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.ERROR,
                    pendingRestore = true,
                    message = message,
                    expectedOwnerUserId = reservedOwner,
                )
            }
        }
    }

    private fun recordNonDispatchPrepareOutcome(
        runtime: StepTrackingRuntime,
        ownerUserId: String,
        status: BootRestorePrepareStatus,
    ) {
        when (status) {
            BootRestorePrepareStatus.ALREADY_RUNNING -> {
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.ALREADY_RUNNING,
                    pendingRestore = false,
                    message = "Background tracking service is already ready.",
                    expectedOwnerUserId = ownerUserId,
                )
            }
            BootRestorePrepareStatus.SKIPPED_NO_OWNER,
            BootRestorePrepareStatus.INVALID_OWNER,
            -> {
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.SKIPPED_NO_OWNER,
                    pendingRestore = false,
                    message = "No valid authorized owner available for boot restoration.",
                )
            }
            BootRestorePrepareStatus.SKIPPED_DISABLED -> {
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.SKIPPED_DISABLED,
                    pendingRestore = false,
                    message = "Automatic step tracking is disabled.",
                    expectedOwnerUserId = ownerUserId,
                )
            }
            BootRestorePrepareStatus.SKIPPED_ROLLOVER_BLOCKED -> {
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.SKIPPED_ROLLOVER_BLOCKED,
                    pendingRestore = false,
                    message = "Prior-day step checkpoint synchronization is pending.",
                    expectedOwnerUserId = ownerUserId,
                )
            }
            BootRestorePrepareStatus.PERMISSION_DENIED -> {
                runtime.revokeBootRestoreOnPermissionDenied(
                    ownerUserId = ownerUserId,
                    message = "ACTIVITY_RECOGNITION permission is not granted.",
                )
            }
            BootRestorePrepareStatus.PERMISSION_CHECK_ERROR -> {
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.ERROR,
                    pendingRestore = true,
                    message = "Temporary permission check failure after boot.",
                    expectedOwnerUserId = ownerUserId,
                )
            }
            BootRestorePrepareStatus.SENSOR_UNAVAILABLE -> {
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.SENSOR_UNAVAILABLE,
                    pendingRestore = false,
                    message = "Device has no supported step sensor.",
                    expectedOwnerUserId = ownerUserId,
                )
            }
            BootRestorePrepareStatus.OWNER_MISMATCH -> {
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.ERROR,
                    pendingRestore = false,
                    message = "Another owner session is already active.",
                    expectedOwnerUserId = ownerUserId,
                )
            }
            BootRestorePrepareStatus.IN_PROGRESS,
            BootRestorePrepareStatus.PREPARED,
            -> Unit
        }
    }

    private fun mapDispatchFailure(
        runtime: StepTrackingRuntime,
        status: ServiceDispatchStatus,
    ): DispatchFailureMapping = when (status) {
        ServiceDispatchStatus.START_NOT_ALLOWED -> DispatchFailureMapping(
            bootStatus = BootRestoreStatus.START_NOT_ALLOWED,
            pendingRetry = true,
            failureKey = "start_not_allowed",
            defaultMessage = "Android blocked foreground service start after boot.",
        )
        ServiceDispatchStatus.SECURITY_EXCEPTION -> {
            if (runtime.checkPermissionAllowedResult() ==
                StepPermissionManager.PermissionCheckOutcome.DENIED
            ) {
                DispatchFailureMapping(
                    bootStatus = BootRestoreStatus.PERMISSION_DENIED,
                    pendingRetry = false,
                    failureKey = "permission_denied",
                    defaultMessage = "ACTIVITY_RECOGNITION permission is required after boot.",
                )
            } else {
                DispatchFailureMapping(
                    bootStatus = BootRestoreStatus.ERROR,
                    pendingRetry = true,
                    failureKey = "security_exception",
                    defaultMessage = "SecurityException dispatching foreground service after boot.",
                )
            }
        }
        ServiceDispatchStatus.INVALID_ARGUMENT -> DispatchFailureMapping(
            bootStatus = BootRestoreStatus.ERROR,
            pendingRetry = false,
            failureKey = "invalid_argument",
            defaultMessage = "Invalid boot-restoration service intent.",
        )
        ServiceDispatchStatus.FAILED,
        ServiceDispatchStatus.DISPATCHED,
        -> DispatchFailureMapping(
            bootStatus = BootRestoreStatus.ERROR,
            pendingRetry = true,
            failureKey = "error",
            defaultMessage = "Failed to dispatch foreground service after boot.",
        )
    }

    private data class DispatchFailureMapping(
        val bootStatus: BootRestoreStatus,
        val pendingRetry: Boolean,
        val failureKey: String,
        val defaultMessage: String,
    )
}
