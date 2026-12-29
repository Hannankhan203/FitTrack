package com.example.fittrack.steps

import android.content.Context
import android.content.SharedPreferences
import java.util.Locale

/**
 * Bounded non-secret outcome values for Android boot-restoration attempts.
 */
enum class BootRestoreStatus(val id: String) {
    NONE("none"),
    STARTED("started"),
    ALREADY_RUNNING("already_running"),
    SKIPPED_DISABLED("skipped_disabled"),
    SKIPPED_NO_OWNER("skipped_no_owner"),
    SKIPPED_ROLLOVER_BLOCKED("skipped_rollover_blocked"),
    PERMISSION_DENIED("permission_denied"),
    SENSOR_UNAVAILABLE("sensor_unavailable"),
    START_NOT_ALLOWED("start_not_allowed"),
    ERROR("error");

    companion object {
        fun fromId(raw: String?): BootRestoreStatus? {
            val normalized = raw?.trim()?.lowercase(Locale.ROOT) ?: return null
            return entries.firstOrNull { it.id == normalized }
        }
    }
}

/**
 * Result status for [StepBootRestoreStore] write and clear operations.
 */
enum class BootRestoreStoreStatus(val id: String) {
    OK("ok"),
    CLEARED("cleared"),
    NOT_ACTIVE("not_active"),
    INVALID_OWNER("invalid_owner"),
    OWNER_MISMATCH("owner_mismatch"),
    TRACKING_DISABLED("tracking_disabled"),
    INVALID_DATE("invalid_date"),
    UNSUPPORTED_SCHEMA("unsupported_schema"),
    STORAGE_UNAVAILABLE("storage_unavailable"),
    WRITE_FAILED("write_failed"),
}

/**
 * Immutable versioned metadata record persisted in credential-protected
 * SharedPreferences (`fittrack_step_boot_restore`).
 *
 * Intentionally contains NO step totals, sensor counter values, buffered
 * readings, authentication tokens, passwords, or duplicate checkpoint data.
 * A stored [authorizedOwnerUserId] is provisional restoration authorization
 * only — it is never proof of a currently valid Supabase session.
 */
data class StepBootRestoreRecord(
    val schemaVersion: Int = StepBootRestoreStore.SCHEMA_VERSION,
    val authorizedOwnerUserId: String? = null,
    val trackingEnabled: Boolean = false,
    val hasPendingPriorDayBlock: Boolean = false,
    val lastKnownStepDate: String? = null,
    val lastAuthorizedAtMs: Long = 0L,
    val pendingRestore: Boolean = false,
    val lastRestoreStatus: String? = null,
    val lastRestoreMessage: String? = null,
    val lastRestoreAtMs: Long = 0L,
    val isSchemaSupported: Boolean = true,
) {
    val isEligibleForRestore: Boolean
        get() = isSchemaSupported &&
            schemaVersion == StepBootRestoreStore.SCHEMA_VERSION &&
            authorizedOwnerUserId != null &&
            trackingEnabled &&
            !hasPendingPriorDayBlock
}

data class BootRestoreWriteResult(
    val status: BootRestoreStoreStatus,
    val record: StepBootRestoreRecord,
) {
    val succeeded: Boolean
        get() = status == BootRestoreStoreStatus.OK ||
            status == BootRestoreStoreStatus.CLEARED ||
            status == BootRestoreStoreStatus.NOT_ACTIVE
}

/**
 * Dedicated credential-protected SharedPreferences store holding the minimum
 * non-secret, owner-scoped metadata required to safely decide whether FitTrack
 * may provisionally restore automatic step tracking after an Android reboot.
 *
 * Security and storage constraints:
 * - Always uses `context.applicationContext` (never requires an Activity).
 * - Never uses device-protected storage.
 * - Never reads or stores Supabase tokens, passwords, or auth secrets.
 * - Never logs owner IDs or personal data.
 * - Never stores step totals, sensor counters, or buffered readings.
 */
class StepBootRestoreStore(
    context: Context,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
) {
    private val appContext: Context = context.applicationContext
    private val lock = Any()

    /**
     * Reads and validates the persisted record.
     *
     * Returns an uninitialized record when storage is empty. Returns a safe,
     * non-eligible record with [StepBootRestoreRecord.isSchemaSupported] set to
     * `false` if the stored schema version is missing or unsupported, without
     * overwriting incompatible data.
     */
    fun read(): StepBootRestoreRecord = synchronized(lock) {
        readLocked()
    }

    /**
     * Authorizes or updates boot-restoration eligibility for [ownerUserId].
     *
     * Enforces:
     * - [ownerUserId] must be a valid UUID (normalized lowercase).
     * - [lastKnownStepDate], when supplied and non-blank, must be a valid ISO
     *   calendar date (`yyyy-MM-dd`).
     * - An existing record owned by a different owner cannot be overwritten.
     * - Passing `trackingEnabled = false` clears eligibility for the matching
     *   owner instead of storing a disabled owner record.
     */
    fun authorizeOrUpdate(
        ownerUserId: String?,
        trackingEnabled: Boolean,
        hasPendingPriorDayBlock: Boolean,
        lastKnownStepDate: String?,
        authorizedAtMs: Long = clockMs(),
    ): BootRestoreWriteResult {
        val normalizedOwner = normalizeOwnerUuid(ownerUserId)
            ?: return BootRestoreWriteResult(
                status = BootRestoreStoreStatus.INVALID_OWNER,
                record = read(),
            )

        val trimmedDate = lastKnownStepDate?.trim()?.takeIf { it.isNotEmpty() }
        val normalizedDate = if (trimmedDate != null) {
            normalizeIsoDate(trimmedDate)
                ?: return BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.INVALID_DATE,
                    record = read(),
                )
        } else {
            null
        }

        return synchronized(lock) {
            val prefs = getPreferencesOrNull()
                ?: return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.STORAGE_UNAVAILABLE,
                    record = unavailableSchemaRecord(),
                )
            val current = readFromPreferences(prefs)
            if (!current.isSchemaSupported) {
                return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.UNSUPPORTED_SCHEMA,
                    record = current,
                )
            }
            if (current.authorizedOwnerUserId != null &&
                current.authorizedOwnerUserId != normalizedOwner
            ) {
                return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.OWNER_MISMATCH,
                    record = current,
                )
            }
            if (!trackingEnabled) {
                if (current.authorizedOwnerUserId == normalizedOwner) {
                    return@synchronized clearAllLocked(prefs, current)
                }
                return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.TRACKING_DISABLED,
                    record = current,
                )
            }

            val isSameExistingOwner = current.authorizedOwnerUserId == normalizedOwner
            val updated = StepBootRestoreRecord(
                schemaVersion = SCHEMA_VERSION,
                authorizedOwnerUserId = normalizedOwner,
                trackingEnabled = true,
                hasPendingPriorDayBlock = hasPendingPriorDayBlock,
                lastKnownStepDate = normalizedDate,
                lastAuthorizedAtMs = authorizedAtMs.coerceAtLeast(0L),
                pendingRestore = if (isSameExistingOwner) current.pendingRestore else false,
                lastRestoreStatus = if (isSameExistingOwner) {
                    current.lastRestoreStatus
                } else {
                    BootRestoreStatus.NONE.id
                },
                lastRestoreMessage = if (isSameExistingOwner) current.lastRestoreMessage else null,
                lastRestoreAtMs = if (isSameExistingOwner) current.lastRestoreAtMs else 0L,
                isSchemaSupported = true,
            )

            val committed = commitRecord(prefs, updated)
            if (!committed) {
                return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.WRITE_FAILED,
                    record = current,
                )
            }
            BootRestoreWriteResult(
                status = BootRestoreStoreStatus.OK,
                record = updated,
            )
        }
    }

    /**
     * Clears persisted eligibility ONLY when the currently stored owner matches
     * [ownerUserId], ensuring stale cleanup for Owner A can never erase Owner B.
     */
    fun clearForOwner(ownerUserId: String?): BootRestoreWriteResult {
        val normalizedOwner = normalizeOwnerUuid(ownerUserId)
            ?: return BootRestoreWriteResult(
                status = BootRestoreStoreStatus.INVALID_OWNER,
                record = read(),
            )

        return synchronized(lock) {
            val prefs = getPreferencesOrNull()
                ?: return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.STORAGE_UNAVAILABLE,
                    record = unavailableSchemaRecord(),
                )
            val current = readFromPreferences(prefs)
            if (!current.isSchemaSupported) {
                return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.UNSUPPORTED_SCHEMA,
                    record = current,
                )
            }
            if (current.authorizedOwnerUserId == null) {
                return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.NOT_ACTIVE,
                    record = current,
                )
            }
            if (current.authorizedOwnerUserId != normalizedOwner) {
                return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.OWNER_MISMATCH,
                    record = current,
                )
            }
            clearAllLocked(prefs, current)
        }
    }

    /**
     * Revokes persisted boot-restoration eligibility for [ownerUserId] on
     * confirmed OS permission revocation while preserving the sanitized
     * [BootRestoreStatus.PERMISSION_DENIED] diagnostic outcome.
     *
     * Enforces owner isolation so revocation for [ownerUserId] never overwrites
     * a different owner's persisted record.
     */
    fun revokeEligibilityOnPermissionDenied(
        ownerUserId: String?,
        message: String? = null,
        revokedAtMs: Long = clockMs(),
    ): BootRestoreWriteResult {
        val normalizedOwner = normalizeOwnerUuid(ownerUserId)
            ?: return BootRestoreWriteResult(
                status = BootRestoreStoreStatus.INVALID_OWNER,
                record = read(),
            )
        val sanitizedMessage = sanitizeDiagnosticMessage(message)

        return synchronized(lock) {
            val prefs = getPreferencesOrNull()
                ?: return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.STORAGE_UNAVAILABLE,
                    record = unavailableSchemaRecord(),
                )
            val current = readFromPreferences(prefs)
            if (!current.isSchemaSupported) {
                return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.UNSUPPORTED_SCHEMA,
                    record = current,
                )
            }
            if (current.authorizedOwnerUserId == null) {
                return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.NOT_ACTIVE,
                    record = current,
                )
            }
            if (current.authorizedOwnerUserId != normalizedOwner) {
                return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.OWNER_MISMATCH,
                    record = current,
                )
            }

            val updated = StepBootRestoreRecord(
                schemaVersion = SCHEMA_VERSION,
                authorizedOwnerUserId = null,
                trackingEnabled = false,
                hasPendingPriorDayBlock = false,
                lastKnownStepDate = null,
                lastAuthorizedAtMs = 0L,
                pendingRestore = false,
                lastRestoreStatus = BootRestoreStatus.PERMISSION_DENIED.id,
                lastRestoreMessage = sanitizedMessage,
                lastRestoreAtMs = revokedAtMs.coerceAtLeast(0L),
                isSchemaSupported = true,
            )
            val committed = commitRecord(prefs, updated)
            if (!committed) {
                return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.WRITE_FAILED,
                    record = current,
                )
            }
            BootRestoreWriteResult(
                status = BootRestoreStoreStatus.OK,
                record = updated,
            )
        }
    }

    /**
     * Global reset reserved ONLY for an explicitly justified native reset path
     * (never for ordinary Activity teardown, service destruction, or sign-out).
     */
    fun forceGlobalClear(): BootRestoreWriteResult = synchronized(lock) {
        val prefs = getPreferencesOrNull()
            ?: return@synchronized BootRestoreWriteResult(
                status = BootRestoreStoreStatus.STORAGE_UNAVAILABLE,
                record = unavailableSchemaRecord(),
            )
        val current = readFromPreferences(prefs)
        clearAllLocked(prefs, current)
    }

    /**
     * Records a bounded boot-restoration attempt outcome and whether the next
     * eligible foreground launch should retry restoration.
     *
     * Never clears existing owner authorization merely because a restore attempt
     * failed. When [expectedOwnerUserId] is provided, rejects mismatches so a
     * stale attempt cannot overwrite another owner's diagnostic state.
     */
    fun recordRestoreOutcome(
        status: BootRestoreStatus,
        pendingRestore: Boolean,
        message: String? = null,
        restoreAtMs: Long = clockMs(),
        expectedOwnerUserId: String? = null,
    ): BootRestoreWriteResult {
        val normalizedExpected = if (expectedOwnerUserId != null) {
            normalizeOwnerUuid(expectedOwnerUserId)
                ?: return BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.INVALID_OWNER,
                    record = read(),
                )
        } else {
            null
        }

        val sanitizedMessage = sanitizeDiagnosticMessage(message)

        return synchronized(lock) {
            val prefs = getPreferencesOrNull()
                ?: return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.STORAGE_UNAVAILABLE,
                    record = unavailableSchemaRecord(),
                )
            val current = readFromPreferences(prefs)
            if (!current.isSchemaSupported) {
                return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.UNSUPPORTED_SCHEMA,
                    record = current,
                )
            }
            if (normalizedExpected != null &&
                current.authorizedOwnerUserId != normalizedExpected
            ) {
                return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.OWNER_MISMATCH,
                    record = current,
                )
            }

            val updated = current.copy(
                schemaVersion = SCHEMA_VERSION,
                pendingRestore = pendingRestore,
                lastRestoreStatus = status.id,
                lastRestoreMessage = sanitizedMessage,
                lastRestoreAtMs = restoreAtMs.coerceAtLeast(0L),
            )
            val committed = commitRestoreOutcome(prefs, updated)
            if (!committed) {
                return@synchronized BootRestoreWriteResult(
                    status = BootRestoreStoreStatus.WRITE_FAILED,
                    record = current,
                )
            }
            BootRestoreWriteResult(
                status = BootRestoreStoreStatus.OK,
                record = updated,
            )
        }
    }

    private fun readLocked(): StepBootRestoreRecord {
        val prefs = getPreferencesOrNull() ?: return unavailableSchemaRecord()
        return readFromPreferences(prefs)
    }

    private fun getPreferencesOrNull(): SharedPreferences? = try {
        appContext.getSharedPreferences(PREFERENCES_NAME, Context.MODE_PRIVATE)
    } catch (_: RuntimeException) {
        // Fails safely if credential-protected storage cannot be opened (e.g., locked state).
        null
    }

    private fun readFromPreferences(prefs: SharedPreferences): StepBootRestoreRecord = try {
        val allEntries = prefs.all
        if (allEntries.isEmpty()) {
            StepBootRestoreRecord()
        } else if (!allEntries.containsKey(KEY_SCHEMA_VERSION)) {
            StepBootRestoreRecord(
                schemaVersion = UNKNOWN_SCHEMA_VERSION,
                isSchemaSupported = false,
            )
        } else {
            val rawVersion = prefs.getInt(KEY_SCHEMA_VERSION, UNKNOWN_SCHEMA_VERSION)
            if (rawVersion != SCHEMA_VERSION) {
                StepBootRestoreRecord(
                    schemaVersion = rawVersion,
                    isSchemaSupported = false,
                )
            } else {
                val rawOwner = prefs.getString(KEY_AUTHORIZED_OWNER_USER_ID, null)
                val owner = normalizeOwnerUuid(rawOwner)
                val enabled = owner != null && prefs.getBoolean(KEY_TRACKING_ENABLED, false)
                val rolloverBlocked = prefs.getBoolean(KEY_HAS_PENDING_PRIOR_DAY_BLOCK, false)
                val lastKnownDate = normalizeIsoDate(
                    prefs.getString(KEY_LAST_KNOWN_STEP_DATE, null),
                )
                val lastAuthorizedAtMs = prefs.getLong(KEY_LAST_AUTHORIZED_AT_MS, 0L)
                    .coerceAtLeast(0L)
                val pendingRestore = prefs.getBoolean(KEY_PENDING_RESTORE, false)
                val restoreStatus = BootRestoreStatus.fromId(
                    prefs.getString(KEY_LAST_RESTORE_STATUS, null),
                )?.id
                val restoreMessage = sanitizeDiagnosticMessage(
                    prefs.getString(KEY_LAST_RESTORE_MESSAGE, null),
                )
                val lastRestoreAtMs = prefs.getLong(KEY_LAST_RESTORE_AT_MS, 0L)
                    .coerceAtLeast(0L)

                StepBootRestoreRecord(
                    schemaVersion = SCHEMA_VERSION,
                    authorizedOwnerUserId = owner,
                    trackingEnabled = enabled,
                    hasPendingPriorDayBlock = rolloverBlocked,
                    lastKnownStepDate = lastKnownDate,
                    lastAuthorizedAtMs = lastAuthorizedAtMs,
                    pendingRestore = pendingRestore,
                    lastRestoreStatus = restoreStatus,
                    lastRestoreMessage = restoreMessage,
                    lastRestoreAtMs = lastRestoreAtMs,
                    isSchemaSupported = true,
                )
            }
        }
    } catch (_: ClassCastException) {
        unavailableSchemaRecord()
    } catch (_: RuntimeException) {
        unavailableSchemaRecord()
    }

    private fun clearAllLocked(
        prefs: SharedPreferences,
        fallbackCurrent: StepBootRestoreRecord,
    ): BootRestoreWriteResult {
        val committed = try {
            prefs.edit().clear().commit()
        } catch (_: RuntimeException) {
            false
        }
        return if (committed) {
            BootRestoreWriteResult(
                status = BootRestoreStoreStatus.CLEARED,
                record = StepBootRestoreRecord(),
            )
        } else {
            BootRestoreWriteResult(
                status = BootRestoreStoreStatus.WRITE_FAILED,
                record = fallbackCurrent,
            )
        }
    }

    private fun commitRecord(
        prefs: SharedPreferences,
        record: StepBootRestoreRecord,
    ): Boolean = try {
        val editor = prefs.edit()
            .putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
            .putBoolean(KEY_TRACKING_ENABLED, record.trackingEnabled)
            .putBoolean(KEY_HAS_PENDING_PRIOR_DAY_BLOCK, record.hasPendingPriorDayBlock)
            .putLong(KEY_LAST_AUTHORIZED_AT_MS, record.lastAuthorizedAtMs.coerceAtLeast(0L))
            .putBoolean(KEY_PENDING_RESTORE, record.pendingRestore)
            .putLong(KEY_LAST_RESTORE_AT_MS, record.lastRestoreAtMs.coerceAtLeast(0L))

        if (record.authorizedOwnerUserId != null) {
            editor.putString(KEY_AUTHORIZED_OWNER_USER_ID, record.authorizedOwnerUserId)
        } else {
            editor.remove(KEY_AUTHORIZED_OWNER_USER_ID)
        }

        if (record.lastKnownStepDate != null) {
            editor.putString(KEY_LAST_KNOWN_STEP_DATE, record.lastKnownStepDate)
        } else {
            editor.remove(KEY_LAST_KNOWN_STEP_DATE)
        }
        if (record.lastRestoreStatus != null) {
            editor.putString(KEY_LAST_RESTORE_STATUS, record.lastRestoreStatus)
        } else {
            editor.remove(KEY_LAST_RESTORE_STATUS)
        }
        if (record.lastRestoreMessage != null) {
            editor.putString(KEY_LAST_RESTORE_MESSAGE, record.lastRestoreMessage)
        } else {
            editor.remove(KEY_LAST_RESTORE_MESSAGE)
        }
        editor.commit()
    } catch (_: RuntimeException) {
        false
    }

    private fun commitRestoreOutcome(
        prefs: SharedPreferences,
        record: StepBootRestoreRecord,
    ): Boolean = try {
        val editor = prefs.edit()
            .putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
            .putBoolean(KEY_PENDING_RESTORE, record.pendingRestore)
            .putLong(KEY_LAST_RESTORE_AT_MS, record.lastRestoreAtMs.coerceAtLeast(0L))

        if (record.lastRestoreStatus != null) {
            editor.putString(KEY_LAST_RESTORE_STATUS, record.lastRestoreStatus)
        } else {
            editor.remove(KEY_LAST_RESTORE_STATUS)
        }
        if (record.lastRestoreMessage != null) {
            editor.putString(KEY_LAST_RESTORE_MESSAGE, record.lastRestoreMessage)
        } else {
            editor.remove(KEY_LAST_RESTORE_MESSAGE)
        }
        editor.commit()
    } catch (_: RuntimeException) {
        false
    }

    private fun unavailableSchemaRecord(): StepBootRestoreRecord = StepBootRestoreRecord(
        schemaVersion = UNKNOWN_SCHEMA_VERSION,
        isSchemaSupported = false,
    )

    companion object {
        const val PREFERENCES_NAME = "fittrack_step_boot_restore"
        const val SCHEMA_VERSION = 1
        const val UNKNOWN_SCHEMA_VERSION = 0
        const val MAX_RESTORE_MESSAGE_LENGTH = 160

        const val KEY_SCHEMA_VERSION = "schema_version"
        const val KEY_AUTHORIZED_OWNER_USER_ID = "authorized_owner_user_id"
        const val KEY_TRACKING_ENABLED = "tracking_enabled"
        const val KEY_HAS_PENDING_PRIOR_DAY_BLOCK = "has_pending_prior_day_block"
        const val KEY_LAST_KNOWN_STEP_DATE = "last_known_step_date"
        const val KEY_LAST_AUTHORIZED_AT_MS = "last_authorized_at_ms"
        const val KEY_PENDING_RESTORE = "pending_restore"
        const val KEY_LAST_RESTORE_STATUS = "last_restore_status"
        const val KEY_LAST_RESTORE_MESSAGE = "last_restore_message"
        const val KEY_LAST_RESTORE_AT_MS = "last_restore_at_ms"

        private val UUID_REGEX = Regex(
            "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$",
        )
        private val UUID_SUBSTRING_REGEX = Regex(
            "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}",
        )
        private val ISO_DATE_REGEX = Regex("^(\\d{4})-(\\d{2})-(\\d{2})$")
        private val CONTROL_AND_WHITESPACE_REGEX = Regex("[\\p{Cntrl}\\s]+")

        /**
         * Validates and normalizes [rawOwnerId] to a canonical lowercase UUID.
         */
        fun normalizeOwnerUuid(rawOwnerId: String?): String? {
            val candidate = rawOwnerId?.trim()?.lowercase(Locale.ROOT) ?: return null
            if (!UUID_REGEX.matches(candidate)) {
                return null
            }
            return candidate
        }

        /**
         * Validates [rawDate] as a real ISO calendar date (`yyyy-MM-dd`).
         */
        fun normalizeIsoDate(rawDate: String?): String? {
            val candidate = rawDate?.trim() ?: return null
            val match = ISO_DATE_REGEX.matchEntire(candidate) ?: return null
            val year = match.groupValues[1].toIntOrNull() ?: return null
            val month = match.groupValues[2].toIntOrNull() ?: return null
            val day = match.groupValues[3].toIntOrNull() ?: return null
            if (year < 1 || month !in 1..12) {
                return null
            }
            val maxDay = daysInMonth(year, month)
            if (day !in 1..maxDay) {
                return null
            }
            return candidate
        }

        /**
         * Sanitizes a diagnostic message into a bounded single-line string with
         * UUID substrings redacted so personal/owner identifiers are not stored.
         */
        fun sanitizeDiagnosticMessage(raw: String?): String? {
            val trimmed = raw?.trim() ?: return null
            if (trimmed.isEmpty()) {
                return null
            }
            val redacted = UUID_SUBSTRING_REGEX.replace(trimmed, "[redacted]")
            val normalized = CONTROL_AND_WHITESPACE_REGEX.replace(redacted, " ").trim()
            if (normalized.isEmpty()) {
                return null
            }
            return if (normalized.length > MAX_RESTORE_MESSAGE_LENGTH) {
                normalized.substring(0, MAX_RESTORE_MESSAGE_LENGTH).trimEnd()
            } else {
                normalized
            }
        }

        private fun daysInMonth(year: Int, month: Int): Int = when (month) {
            1, 3, 5, 7, 8, 10, 12 -> 31
            4, 6, 9, 11 -> 30
            2 -> if (isLeapYear(year)) 29 else 28
            else -> 0
        }

        private fun isLeapYear(year: Int): Boolean =
            (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
    }
}
