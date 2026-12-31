package com.example.fittrack.hydration

import android.content.Context
import android.content.SharedPreferences

/**
 * Minimal persistence abstraction over Android [SharedPreferences] so
 * [HydrationReminderStore] can be tested deterministically on the JVM without
 * requiring an Android runtime or instrumentation harness.
 */
interface HydrationPreferenceStorage {
    fun getAllKeys(): Set<String>
    fun contains(key: String): Boolean
    fun getInt(key: String): Int?
    fun getLong(key: String): Long?
    fun getBoolean(key: String): Boolean?
    fun getString(key: String): String?
    fun edit(block: (HydrationPreferenceEditor) -> Unit): Boolean
}

interface HydrationPreferenceEditor {
    fun putInt(key: String, value: Int)
    fun putLong(key: String, value: Long)
    fun putBoolean(key: String, value: Boolean)
    fun putString(key: String, value: String)
    fun remove(key: String)
    fun clear()
}

/**
 * Production [HydrationPreferenceStorage] backed by credential-protected
 * `MODE_PRIVATE` Android [SharedPreferences].
 */
class SharedPreferencesHydrationStorage(
    context: Context,
    private val preferencesName: String = HydrationReminderStore.PREFERENCES_NAME,
) : HydrationPreferenceStorage {
    private val appContext: Context = context.applicationContext

    private fun prefsOrNull(): SharedPreferences? = try {
        appContext.getSharedPreferences(preferencesName, Context.MODE_PRIVATE)
    } catch (_: RuntimeException) {
        null
    }

    override fun getAllKeys(): Set<String> = try {
        prefsOrNull()?.all?.keys?.toSet() ?: emptySet()
    } catch (_: RuntimeException) {
        emptySet()
    }

    override fun contains(key: String): Boolean = try {
        prefsOrNull()?.contains(key) == true
    } catch (_: RuntimeException) {
        false
    }

    override fun getInt(key: String): Int? = try {
        val prefs = prefsOrNull() ?: return null
        if (!prefs.contains(key)) return null
        prefs.getInt(key, Int.MIN_VALUE).takeIf { prefs.all[key] is Int }
    } catch (_: ClassCastException) {
        null
    } catch (_: RuntimeException) {
        null
    }

    override fun getLong(key: String): Long? = try {
        val prefs = prefsOrNull() ?: return null
        if (!prefs.contains(key)) return null
        when (val raw = prefs.all[key]) {
            is Long -> raw
            is Int -> raw.toLong()
            else -> null
        }
    } catch (_: ClassCastException) {
        null
    } catch (_: RuntimeException) {
        null
    }

    override fun getBoolean(key: String): Boolean? = try {
        val prefs = prefsOrNull() ?: return null
        if (!prefs.contains(key)) return null
        if (prefs.all[key] is Boolean) prefs.getBoolean(key, false) else null
    } catch (_: ClassCastException) {
        null
    } catch (_: RuntimeException) {
        null
    }

    override fun getString(key: String): String? = try {
        val prefs = prefsOrNull() ?: return null
        if (!prefs.contains(key)) return null
        if (prefs.all[key] is String) prefs.getString(key, null) else null
    } catch (_: ClassCastException) {
        null
    } catch (_: RuntimeException) {
        null
    }

    override fun edit(block: (HydrationPreferenceEditor) -> Unit): Boolean {
        val prefs = prefsOrNull() ?: return false
        return try {
            val editor = prefs.edit()
            val adapter = object : HydrationPreferenceEditor {
                override fun putInt(key: String, value: Int) {
                    editor.putInt(key, value)
                }

                override fun putLong(key: String, value: Long) {
                    editor.putLong(key, value)
                }

                override fun putBoolean(key: String, value: Boolean) {
                    editor.putBoolean(key, value)
                }

                override fun putString(key: String, value: String) {
                    editor.putString(key, value)
                }

                override fun remove(key: String) {
                    editor.remove(key)
                }

                override fun clear() {
                    editor.clear()
                }
            }
            block(adapter)
            editor.commit()
        } catch (_: RuntimeException) {
            false
        }
    }
}

enum class HydrationStoreStatus(val id: String) {
    OK("ok"),
    INVALID_OWNER("invalid_owner"),
    OWNER_MISMATCH("owner_mismatch"),
    INVALID_SETTINGS("invalid_settings"),
    INVALID_SNAPSHOT("invalid_snapshot"),
    UNSUPPORTED_SCHEMA("unsupported_schema"),
    WRITE_FAILED("write_failed"),
}

enum class HydrationDeliveryOutcome(val id: String) {
    ALARM_SCHEDULED("alarm_scheduled"),
    ALARM_RECEIVED("alarm_received"),
    SUPPRESSED_NO_ACTIVE_OWNER("suppressed_no_active_owner"),
    SUPPRESSED_OWNER_MISMATCH("suppressed_owner_mismatch"),
    SUPPRESSED_DISABLED("suppressed_disabled"),
    SUPPRESSED_STALE_REVISION("suppressed_stale_revision"),
    SUPPRESSED_GOAL_REACHED("suppressed_goal_reached"),
    SUPPRESSED_OUTSIDE_ACTIVE_WINDOW("suppressed_outside_active_window"),
    SUPPRESSED_SNOOZE_ACTIVE("suppressed_snooze_active"),
    SUPPRESSED_DUPLICATE_SLOT("suppressed_duplicate_slot"),
    SUPPRESSED_PERMISSION_DENIED("suppressed_permission_denied"),
    SUPPRESSED_CHANNEL_DISABLED("suppressed_channel_disabled"),
    NOTIFICATION_POSTED("notification_posted"),
    NOTIFICATION_POST_FAILED("notification_post_failed"),
    NEXT_ALARM_SCHEDULE_FAILED("next_alarm_schedule_failed"),
    OVERDUE_ALARM_PRESERVED("overdue_alarm_preserved"),
    OVERDUE_ALARM_CAUGHT_UP("overdue_alarm_caught_up"),
    OVERDUE_ALARM_SUPERSEDED("overdue_alarm_superseded");

    val isSchedulingOutcome: Boolean
        get() = this == ALARM_SCHEDULED || this == NEXT_ALARM_SCHEDULE_FAILED

    companion object {
        fun fromId(raw: String?): HydrationDeliveryOutcome? =
            raw?.let { candidate -> entries.firstOrNull { it.id == candidate } }
    }
}

/**
 * Privacy-safe bounded history entry capturing a single scheduling or delivery
 * event without user identifiers, intake totals, targets, or raw exceptions.
 */
data class HydrationDeliveryEvent(
    val eventEpochMs: Long,
    val plannedSlotEpochMs: Long? = null,
    val outcome: HydrationDeliveryOutcome,
    val errorCategory: String? = null,
) {
    internal fun sanitized(): HydrationDeliveryEvent? {
        if (eventEpochMs <= 0L) {
            return null
        }
        return HydrationDeliveryEvent(
            eventEpochMs = eventEpochMs,
            plannedSlotEpochMs = plannedSlotEpochMs?.takeIf { it > 0L },
            outcome = outcome,
            errorCategory = HydrationDiagnosticErrorCategory.sanitize(errorCategory),
        )
    }
}

/**
 * Strict allowlist of sanitized diagnostic error categories.
 *
 * Raw exception messages are never persisted so potentially sensitive OS or
 * account details cannot leak into local storage or platform channel payloads.
 */
object HydrationDiagnosticErrorCategory {
    const val PERMISSION_DENIED = "permission_denied"
    const val APP_NOTIFICATIONS_DISABLED = "app_notifications_disabled"
    const val CHANNEL_DISABLED = "channel_disabled"
    const val CHANNEL_MISSING = "channel_missing"
    const val CHANNEL_CHECK_FAILED = "channel_check_failed"
    const val POST_NOTIFICATIONS_DENIED = "post_notifications_denied"
    const val SECURITY_EXCEPTION = "security_exception"
    const val NOTIFICATION_MANAGER_UNAVAILABLE = "notification_manager_unavailable"
    const val ALARM_MANAGER_UNAVAILABLE = "alarm_manager_unavailable"
    const val PENDING_INTENT_FAILED = "pending_intent_failed"
    const val ALARM_CANCEL_FAILED = "alarm_cancel_failed"
    const val ALARM_SCHEDULE_FAILED = "alarm_schedule_failed"
    const val ALARM_MISSING = "alarm_missing"
    const val RECEIVER_RUNTIME_ERROR = "receiver_runtime_error"
    const val SYSTEM_RECOVERY_ERROR = "system_recovery_error"
    const val SNOOZE_RUNTIME_ERROR = "snooze_runtime_error"
    const val RUNTIME_EXCEPTION = "runtime_exception"

    private val ALLOWED_CATEGORIES: Set<String> = setOf(
        PERMISSION_DENIED,
        APP_NOTIFICATIONS_DISABLED,
        CHANNEL_DISABLED,
        CHANNEL_MISSING,
        CHANNEL_CHECK_FAILED,
        POST_NOTIFICATIONS_DENIED,
        SECURITY_EXCEPTION,
        NOTIFICATION_MANAGER_UNAVAILABLE,
        ALARM_MANAGER_UNAVAILABLE,
        PENDING_INTENT_FAILED,
        ALARM_CANCEL_FAILED,
        ALARM_SCHEDULE_FAILED,
        ALARM_MISSING,
        RECEIVER_RUNTIME_ERROR,
        SYSTEM_RECOVERY_ERROR,
        SNOOZE_RUNTIME_ERROR,
        RUNTIME_EXCEPTION,
    )

    fun sanitize(raw: String?): String? =
        raw?.takeIf { it in ALLOWED_CATEGORIES }
}

data class HydrationReminderActiveState(
    val activeOwnerUserId: String? = null,
    val settings: HydrationReminderSettings? = null,
    val hydrationSnapshot: HydrationDailySnapshot? = null,
    val snoozeUntilEpochMs: Long? = null,
    val lastFiredSlotEpochMs: Long? = null,
    val lastAttemptedSlotEpochMs: Long? = null,
    val nextPlannedTriggerEpochMs: Long? = null,
    val lastScheduledRevision: Long? = null,
    val lastScheduledTriggerKind: String? = null,
    val lastDeliveryOutcome: String? = null,
    val lastAlarmReceivedEpochMs: Long? = null,
    val lastAlarmPlannedEpochMs: Long? = null,
    val lastNotificationPostedEpochMs: Long? = null,
    val lastErrorCategory: String? = null,
    val isSchemaSupported: Boolean = true,
    val lastDeliveryAttemptEpochMs: Long? = null,
    val lastScheduleOutcome: String? = null,
    val lastScheduleErrorCategory: String? = null,
    val lastScheduleUpdatedEpochMs: Long? = null,
    val deliveryEventHistory: List<HydrationDeliveryEvent> = emptyList(),
    val nextPlannedRequestCode: Int? = null,
    val preservedOverdueTriggerEpochMs: Long? = null,
    val preservedOverdueRevision: Long? = null,
    val preservedOverdueTriggerKind: String? = null,
    val preservedOverdueRequestCode: Int? = null,
) {
    val hasActiveOwner: Boolean
        get() = isSchemaSupported && activeOwnerUserId != null
}

data class HydrationStoreResult<T>(
    val status: HydrationStoreStatus,
    val value: T,
) {
    val succeeded: Boolean
        get() = status == HydrationStoreStatus.OK
}

/**
 * Owner-scoped native store for FitTrack hydration reminder configuration
 * and active scheduling runtime state.
 *
 * Security & isolation guarantees:
 * - Never persists auth tokens, passwords, emails, or credentials.
 * - Normalizes and validates every owner UUID before reading/activating state.
 * - Isolates per-owner reminder settings (`owner.<uuid>.*`) so switching
 *   accounts preserves dormant per-owner configuration without exposing any
 *   intake, goal, snooze, or trigger timestamps from a previous user.
 * - Signing out (`clearActiveOwner`) clears active owner and transient runtime
 *   state immediately while keeping dormant per-owner preferences intact.
 * - Unknown hydration progress remains explicitly `null` (never `0`).
 */
class HydrationReminderStore internal constructor(
    private val storage: HydrationPreferenceStorage,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
) {
    constructor(
        context: Context,
        clockMs: () -> Long = { System.currentTimeMillis() },
    ) : this(
        storage = SharedPreferencesHydrationStorage(context),
        clockMs = clockMs,
    )

    /**
     * Reads the active owner's configuration and runtime state.
     *
     * When no owner is active (signed out), [HydrationReminderActiveState.activeOwnerUserId],
     * `settings`, `hydrationSnapshot`, `snoozeUntilEpochMs`, `lastFiredSlotEpochMs`,
     * and `nextPlannedTriggerEpochMs` are all `null`.
     */
    fun readActiveState(): HydrationReminderActiveState = synchronized(STORE_LOCK) {
        readActiveStateLocked()
    }

    /**
     * Reads dormant or active reminder configuration for a specific [ownerUserId]
     * without activating that owner or exposing active runtime data.
     */
    fun readOwnerSettings(ownerUserId: String?): HydrationStoreResult<HydrationReminderSettings?> {
        val normalizedOwner = HydrationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return HydrationStoreResult(HydrationStoreStatus.INVALID_OWNER, null)

        return synchronized(STORE_LOCK) {
            if (!isSchemaSupportedLocked()) {
                return@synchronized HydrationStoreResult(HydrationStoreStatus.UNSUPPORTED_SCHEMA, null)
            }
            HydrationStoreResult(
                status = HydrationStoreStatus.OK,
                value = readOwnerSettingsLocked(normalizedOwner),
            )
        }
    }

    /**
     * Activates [ownerUserId] for native reminder evaluation and scheduling.
     *
     * If a different owner was previously active, all active transient state
     * (hydration progress snapshot, snooze, last-fired, next-planned trigger)
     * is immediately cleared before switching owners.
     */
    fun activateOwner(ownerUserId: String?): HydrationStoreResult<HydrationReminderActiveState> {
        val normalizedOwner = HydrationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return HydrationStoreResult(
                status = HydrationStoreStatus.INVALID_OWNER,
                value = readActiveState(),
            )

        return synchronized(STORE_LOCK) {
            if (!isSchemaSupportedLocked()) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.UNSUPPORTED_SCHEMA,
                    value = HydrationReminderActiveState(isSchemaSupported = false),
                )
            }
            val currentOwner = readActiveOwnerLocked()
            if (currentOwner == normalizedOwner) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.OK,
                    value = readActiveStateLocked(),
                )
            }

            val committed = storage.edit { editor ->
                editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
                editor.putString(KEY_ACTIVE_OWNER_USER_ID, normalizedOwner)
                clearTransientRuntimeKeys(editor)
            }
            if (!committed) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.WRITE_FAILED,
                    value = readActiveStateLocked(),
                )
            }
            HydrationStoreResult(
                status = HydrationStoreStatus.OK,
                value = readActiveStateLocked(),
            )
        }
    }

    /**
     * Clears the active owner and all transient runtime state (cached intake,
     * cached goal, snooze, last-fired, next-planned trigger), while preserving
     * dormant per-owner reminder preferences.
     */
    fun signOut(): HydrationStoreResult<HydrationReminderActiveState> = synchronized(STORE_LOCK) {
        if (!isSchemaSupportedLocked()) {
            return@synchronized HydrationStoreResult(
                status = HydrationStoreStatus.UNSUPPORTED_SCHEMA,
                value = HydrationReminderActiveState(isSchemaSupported = false),
            )
        }
        val committed = storage.edit { editor ->
            editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
            editor.remove(KEY_ACTIVE_OWNER_USER_ID)
            clearTransientRuntimeKeys(editor)
        }
        if (!committed) {
            return@synchronized HydrationStoreResult(
                status = HydrationStoreStatus.WRITE_FAILED,
                value = readActiveStateLocked(),
            )
        }
        HydrationStoreResult(
            status = HydrationStoreStatus.OK,
            value = readActiveStateLocked(),
        )
    }

    /**
     * Persists reminder settings for [ownerUserId], automatically incrementing
     * `scheduleRevision` when schedule-affecting fields change so stale alarms
     * can be rejected.
     *
     * Requires [ownerUserId] to be valid; does NOT automatically switch the
     * active owner if another owner is currently active unless [activateIfIdle]
     * is true and no owner is currently active.
     */
    fun saveOwnerSettings(
        ownerUserId: String?,
        enabled: Boolean,
        startMinuteOfDay: Int,
        endMinuteOfDay: Int,
        intervalMinutes: Int,
        pauseWhenDailyGoalReached: Boolean,
        activateIfIdle: Boolean = false,
    ): HydrationStoreResult<HydrationReminderSettings?> {
        val normalizedOwner = HydrationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return HydrationStoreResult(HydrationStoreStatus.INVALID_OWNER, null)

        val preValidated = HydrationReminderSettings.validate(
            enabled = enabled,
            startMinuteOfDay = startMinuteOfDay,
            endMinuteOfDay = endMinuteOfDay,
            intervalMinutes = intervalMinutes,
            pauseWhenDailyGoalReached = pauseWhenDailyGoalReached,
        )
        if (preValidated is HydrationSettingsValidationResult.Invalid) {
            return HydrationStoreResult(HydrationStoreStatus.INVALID_SETTINGS, null)
        }

        return synchronized(STORE_LOCK) {
            if (!isSchemaSupportedLocked()) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.UNSUPPORTED_SCHEMA,
                    value = null,
                )
            }
            val hasExisting = hasPersistedOwnerSettingsLocked(normalizedOwner)
            val previous = readOwnerSettingsLocked(normalizedOwner)
            val scheduleFieldsChanged =
                !hasExisting ||
                    previous.enabled != enabled ||
                    previous.startMinuteOfDay != startMinuteOfDay ||
                    previous.endMinuteOfDay != endMinuteOfDay ||
                    previous.intervalMinutes != intervalMinutes ||
                    previous.pauseWhenDailyGoalReached != pauseWhenDailyGoalReached
            val windowOrEnabledChanged =
                !hasExisting ||
                    previous.enabled != enabled ||
                    previous.startMinuteOfDay != startMinuteOfDay ||
                    previous.endMinuteOfDay != endMinuteOfDay ||
                    previous.intervalMinutes != intervalMinutes
            val nextRevision = if (scheduleFieldsChanged) {
                (previous.scheduleRevision + 1L)
                    .coerceAtLeast(HydrationReminderSettings.INITIAL_SCHEDULE_REVISION)
            } else {
                previous.scheduleRevision
            }
            val updated = HydrationReminderSettings(
                enabled = enabled,
                startMinuteOfDay = startMinuteOfDay,
                endMinuteOfDay = endMinuteOfDay,
                intervalMinutes = intervalMinutes,
                pauseWhenDailyGoalReached = pauseWhenDailyGoalReached,
                scheduleRevision = nextRevision,
            )

            val currentActiveOwner = readActiveOwnerLocked()
            val shouldActivate = activateIfIdle && currentActiveOwner == null
            val isActiveOwner = currentActiveOwner == normalizedOwner || shouldActivate

            val committed = storage.edit { editor ->
                editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
                writeOwnerSettings(editor, normalizedOwner, updated)
                if (shouldActivate) {
                    editor.putString(KEY_ACTIVE_OWNER_USER_ID, normalizedOwner)
                }
                if (isActiveOwner) {
                    if (scheduleFieldsChanged) {
                        editor.remove(KEY_LAST_FIRED_SLOT_EPOCH_MS)
                        editor.remove(KEY_LAST_ATTEMPTED_SLOT_EPOCH_MS)
                    }
                    if (windowOrEnabledChanged) {
                        editor.remove(KEY_SNOOZE_UNTIL_EPOCH_MS)
                    }
                    if (!enabled) {
                        editor.remove(KEY_SNOOZE_UNTIL_EPOCH_MS)
                        editor.remove(KEY_NEXT_PLANNED_TRIGGER_EPOCH_MS)
                        editor.remove(KEY_NEXT_PLANNED_REQUEST_CODE)
                        editor.remove(KEY_LAST_SCHEDULED_REVISION)
                        editor.remove(KEY_LAST_SCHEDULED_TRIGGER_KIND)
                        clearPreservedOverdueKeys(editor)
                    }
                }
            }
            if (!committed) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.WRITE_FAILED,
                    value = previous,
                )
            }
            HydrationStoreResult(HydrationStoreStatus.OK, updated)
        }
    }

    /**
     * Atomically activates [ownerUserId], persists validated reminder settings,
     * and optionally updates the cached daily hydration snapshot in a single
     * storage commit so a snapshot validation or write failure can never leave
     * newly committed settings paired with an unreconciled alarm revision.
     */
    fun saveOwnerSettingsAndSnapshot(
        ownerUserId: String?,
        enabled: Boolean,
        startMinuteOfDay: Int,
        endMinuteOfDay: Int,
        intervalMinutes: Int,
        pauseWhenDailyGoalReached: Boolean,
        updateSnapshot: Boolean,
        dateKey: String? = null,
        consumedMl: Int? = null,
        targetMl: Int? = null,
        capturedAtEpochMs: Long = clockMs(),
    ): HydrationStoreResult<HydrationReminderSettings?> {
        val normalizedOwner = HydrationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return HydrationStoreResult(HydrationStoreStatus.INVALID_OWNER, null)

        val preValidated = HydrationReminderSettings.validate(
            enabled = enabled,
            startMinuteOfDay = startMinuteOfDay,
            endMinuteOfDay = endMinuteOfDay,
            intervalMinutes = intervalMinutes,
            pauseWhenDailyGoalReached = pauseWhenDailyGoalReached,
        )
        if (preValidated is HydrationSettingsValidationResult.Invalid) {
            return HydrationStoreResult(HydrationStoreStatus.INVALID_SETTINGS, null)
        }

        var normalizedDate: String? = null
        if (updateSnapshot) {
            normalizedDate = if (dateKey != null) {
                HydrationIdentifiers.normalizeIsoDate(dateKey)
                    ?: return HydrationStoreResult(HydrationStoreStatus.INVALID_SNAPSHOT, null)
            } else {
                null
            }
            if (consumedMl != null && (consumedMl < 0 || consumedMl > HydrationDailySnapshot.MAX_CONSUMED_ML)) {
                return HydrationStoreResult(HydrationStoreStatus.INVALID_SNAPSHOT, null)
            }
            if (targetMl != null && targetMl !in HydrationDailySnapshot.MIN_GOAL_ML..HydrationDailySnapshot.MAX_GOAL_ML) {
                return HydrationStoreResult(HydrationStoreStatus.INVALID_SNAPSHOT, null)
            }
            if (consumedMl != null && normalizedDate == null) {
                return HydrationStoreResult(HydrationStoreStatus.INVALID_SNAPSHOT, null)
            }
        }

        val sanitizedCapturedAt = capturedAtEpochMs.coerceAtLeast(0L)

        return synchronized(STORE_LOCK) {
            if (!isSchemaSupportedLocked()) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.UNSUPPORTED_SCHEMA,
                    value = null,
                )
            }
            val currentActiveOwner = readActiveOwnerLocked()
            val ownerChanged = currentActiveOwner != normalizedOwner
            val hasExisting = hasPersistedOwnerSettingsLocked(normalizedOwner)
            val previous = readOwnerSettingsLocked(normalizedOwner)
            val scheduleFieldsChanged =
                !hasExisting ||
                    previous.enabled != enabled ||
                    previous.startMinuteOfDay != startMinuteOfDay ||
                    previous.endMinuteOfDay != endMinuteOfDay ||
                    previous.intervalMinutes != intervalMinutes ||
                    previous.pauseWhenDailyGoalReached != pauseWhenDailyGoalReached
            val windowOrEnabledChanged =
                !hasExisting ||
                    previous.enabled != enabled ||
                    previous.startMinuteOfDay != startMinuteOfDay ||
                    previous.endMinuteOfDay != endMinuteOfDay ||
                    previous.intervalMinutes != intervalMinutes
            val nextRevision = if (scheduleFieldsChanged) {
                (previous.scheduleRevision + 1L)
                    .coerceAtLeast(HydrationReminderSettings.INITIAL_SCHEDULE_REVISION)
            } else {
                previous.scheduleRevision
            }
            val updated = HydrationReminderSettings(
                enabled = enabled,
                startMinuteOfDay = startMinuteOfDay,
                endMinuteOfDay = endMinuteOfDay,
                intervalMinutes = intervalMinutes,
                pauseWhenDailyGoalReached = pauseWhenDailyGoalReached,
                scheduleRevision = nextRevision,
            )

            val committed = storage.edit { editor ->
                editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
                if (ownerChanged) {
                    clearTransientRuntimeKeys(editor)
                }
                editor.putString(KEY_ACTIVE_OWNER_USER_ID, normalizedOwner)
                writeOwnerSettings(editor, normalizedOwner, updated)

                if (updateSnapshot) {
                    if (normalizedDate != null) {
                        editor.putString(KEY_CACHED_DATE_KEY, normalizedDate)
                    } else {
                        editor.remove(KEY_CACHED_DATE_KEY)
                    }
                    if (consumedMl != null) {
                        editor.putInt(KEY_CACHED_CONSUMED_ML, consumedMl)
                    } else {
                        editor.remove(KEY_CACHED_CONSUMED_ML)
                    }
                    if (targetMl != null) {
                        editor.putInt(KEY_CACHED_TARGET_ML, targetMl)
                    } else {
                        editor.remove(KEY_CACHED_TARGET_ML)
                    }
                    editor.putLong(KEY_CACHE_UPDATED_AT_EPOCH_MS, sanitizedCapturedAt)
                }

                if (scheduleFieldsChanged) {
                    editor.remove(KEY_LAST_FIRED_SLOT_EPOCH_MS)
                    editor.remove(KEY_LAST_ATTEMPTED_SLOT_EPOCH_MS)
                } else if (enabled) {
                    // Explicit Save & Activate clears a previously failed attempt for
                    // recovery while preserving lastFiredSlotEpochMs so already-delivered
                    // slots never duplicate.
                    editor.remove(KEY_LAST_ATTEMPTED_SLOT_EPOCH_MS)
                }
                if (windowOrEnabledChanged) {
                    editor.remove(KEY_SNOOZE_UNTIL_EPOCH_MS)
                }
                if (!enabled) {
                    editor.remove(KEY_SNOOZE_UNTIL_EPOCH_MS)
                    editor.remove(KEY_NEXT_PLANNED_TRIGGER_EPOCH_MS)
                    editor.remove(KEY_NEXT_PLANNED_REQUEST_CODE)
                    editor.remove(KEY_LAST_SCHEDULED_REVISION)
                    editor.remove(KEY_LAST_SCHEDULED_TRIGGER_KIND)
                    clearPreservedOverdueKeys(editor)
                }
            }
            if (!committed) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.WRITE_FAILED,
                    value = previous,
                )
            }
            HydrationStoreResult(HydrationStoreStatus.OK, updated)
        }
    }

    /**
     * Updates the cached daily hydration snapshot for [ownerUserId].
     *
     * Rejects updates if another owner (or no owner) is currently active so
     * stale background responses for Owner A can never overwrite Owner B.
     */
    fun updateHydrationSnapshot(
        ownerUserId: String?,
        dateKey: String?,
        consumedMl: Int?,
        targetMl: Int?,
        capturedAtEpochMs: Long = clockMs(),
    ): HydrationStoreResult<HydrationDailySnapshot?> {
        val normalizedOwner = HydrationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return HydrationStoreResult(HydrationStoreStatus.INVALID_OWNER, null)

        val normalizedDate = if (dateKey != null) {
            HydrationIdentifiers.normalizeIsoDate(dateKey)
                ?: return HydrationStoreResult(HydrationStoreStatus.INVALID_SNAPSHOT, null)
        } else {
            null
        }
        if (consumedMl != null && (consumedMl < 0 || consumedMl > HydrationDailySnapshot.MAX_CONSUMED_ML)) {
            return HydrationStoreResult(HydrationStoreStatus.INVALID_SNAPSHOT, null)
        }
        if (targetMl != null && targetMl !in HydrationDailySnapshot.MIN_GOAL_ML..HydrationDailySnapshot.MAX_GOAL_ML) {
            return HydrationStoreResult(HydrationStoreStatus.INVALID_SNAPSHOT, null)
        }
        if (consumedMl != null && normalizedDate == null) {
            return HydrationStoreResult(HydrationStoreStatus.INVALID_SNAPSHOT, null)
        }

        val sanitizedCapturedAt = capturedAtEpochMs.coerceAtLeast(0L)

        return synchronized(STORE_LOCK) {
            if (!isSchemaSupportedLocked()) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.UNSUPPORTED_SCHEMA,
                    value = null,
                )
            }
            val currentOwner = readActiveOwnerLocked()
            if (currentOwner != normalizedOwner) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.OWNER_MISMATCH,
                    value = null,
                )
            }

            val snapshot = HydrationDailySnapshot(
                dateKey = normalizedDate,
                consumedMl = consumedMl,
                targetMl = targetMl,
                capturedAtEpochMs = sanitizedCapturedAt,
            )

            val committed = storage.edit { editor ->
                editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
                if (normalizedDate != null) {
                    editor.putString(KEY_CACHED_DATE_KEY, normalizedDate)
                } else {
                    editor.remove(KEY_CACHED_DATE_KEY)
                }
                if (consumedMl != null) {
                    editor.putInt(KEY_CACHED_CONSUMED_ML, consumedMl)
                } else {
                    editor.remove(KEY_CACHED_CONSUMED_ML)
                }
                if (targetMl != null) {
                    editor.putInt(KEY_CACHED_TARGET_ML, targetMl)
                } else {
                    editor.remove(KEY_CACHED_TARGET_ML)
                }
                editor.putLong(KEY_CACHE_UPDATED_AT_EPOCH_MS, sanitizedCapturedAt)
            }
            if (!committed) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.WRITE_FAILED,
                    value = readHydrationSnapshotLocked(),
                )
            }
            HydrationStoreResult(HydrationStoreStatus.OK, snapshot)
        }
    }

    /**
     * Updates active scheduling/snooze timestamps and optional separated
     * scheduling diagnostics for [ownerUserId], verifying active-owner match
     * before persisting. Never overwrites reminder delivery outcomes.
     */
    fun updateScheduleRuntimeState(
        ownerUserId: String?,
        snoozeUntilEpochMs: Long? = null,
        clearSnooze: Boolean = false,
        lastFiredSlotEpochMs: Long? = null,
        clearLastFiredSlot: Boolean = false,
        lastAttemptedSlotEpochMs: Long? = null,
        clearLastAttemptedSlot: Boolean = false,
        nextPlannedTriggerEpochMs: Long? = null,
        clearNextPlannedTrigger: Boolean = false,
        lastScheduledRevision: Long? = null,
        lastScheduledTriggerKind: String? = null,
        clearLastScheduledMetadata: Boolean = false,
        lastScheduleOutcome: HydrationDeliveryOutcome? = null,
        scheduleErrorCategory: String? = null,
        clearScheduleErrorCategory: Boolean = false,
        lastScheduleUpdatedEpochMs: Long? = null,
        scheduleEvent: HydrationDeliveryEvent? = null,
        nextPlannedRequestCode: Int? = null,
        clearNextPlannedRequestCode: Boolean = false,
        preservedOverdueTriggerEpochMs: Long? = null,
        preservedOverdueRevision: Long? = null,
        preservedOverdueTriggerKind: String? = null,
        preservedOverdueRequestCode: Int? = null,
        clearPreservedOverdue: Boolean = false,
        additionalScheduleEvents: List<HydrationDeliveryEvent> = emptyList(),
    ): HydrationStoreResult<HydrationReminderActiveState> {
        val normalizedOwner = HydrationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return HydrationStoreResult(HydrationStoreStatus.INVALID_OWNER, readActiveState())
        val sanitizedScheduleOutcome = lastScheduleOutcome?.takeIf { it.isSchedulingOutcome }
        val sanitizedScheduleError = HydrationDiagnosticErrorCategory.sanitize(scheduleErrorCategory)

        return synchronized(STORE_LOCK) {
            if (!isSchemaSupportedLocked()) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.UNSUPPORTED_SCHEMA,
                    value = HydrationReminderActiveState(isSchemaSupported = false),
                )
            }
            val currentOwner = readActiveOwnerLocked()
            if (currentOwner != normalizedOwner) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.OWNER_MISMATCH,
                    value = readActiveStateLocked(),
                )
            }

            val committed = storage.edit { editor ->
                editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
                if (clearSnooze) {
                    editor.remove(KEY_SNOOZE_UNTIL_EPOCH_MS)
                } else if (snoozeUntilEpochMs != null && snoozeUntilEpochMs > 0L) {
                    editor.putLong(KEY_SNOOZE_UNTIL_EPOCH_MS, snoozeUntilEpochMs)
                }

                if (clearLastFiredSlot) {
                    editor.remove(KEY_LAST_FIRED_SLOT_EPOCH_MS)
                } else if (lastFiredSlotEpochMs != null && lastFiredSlotEpochMs > 0L) {
                    editor.putLong(KEY_LAST_FIRED_SLOT_EPOCH_MS, lastFiredSlotEpochMs)
                }

                if (clearLastAttemptedSlot) {
                    editor.remove(KEY_LAST_ATTEMPTED_SLOT_EPOCH_MS)
                } else if (lastAttemptedSlotEpochMs != null && lastAttemptedSlotEpochMs > 0L) {
                    editor.putLong(KEY_LAST_ATTEMPTED_SLOT_EPOCH_MS, lastAttemptedSlotEpochMs)
                }

                if (clearNextPlannedTrigger) {
                    editor.remove(KEY_NEXT_PLANNED_TRIGGER_EPOCH_MS)
                    editor.remove(KEY_NEXT_PLANNED_REQUEST_CODE)
                } else {
                    if (nextPlannedTriggerEpochMs != null && nextPlannedTriggerEpochMs > 0L) {
                        editor.putLong(KEY_NEXT_PLANNED_TRIGGER_EPOCH_MS, nextPlannedTriggerEpochMs)
                    }
                    if (clearNextPlannedRequestCode) {
                        editor.remove(KEY_NEXT_PLANNED_REQUEST_CODE)
                    } else if (nextPlannedRequestCode != null && nextPlannedRequestCode > 0) {
                        editor.putInt(KEY_NEXT_PLANNED_REQUEST_CODE, nextPlannedRequestCode)
                    }
                }

                if (clearLastScheduledMetadata) {
                    editor.remove(KEY_LAST_SCHEDULED_REVISION)
                    editor.remove(KEY_LAST_SCHEDULED_TRIGGER_KIND)
                } else {
                    if (lastScheduledRevision != null &&
                        lastScheduledRevision >= HydrationReminderSettings.INITIAL_SCHEDULE_REVISION
                    ) {
                        editor.putLong(KEY_LAST_SCHEDULED_REVISION, lastScheduledRevision)
                    }
                    if (lastScheduledTriggerKind != null) {
                        HydrationTriggerKind.fromId(lastScheduledTriggerKind)?.let { validKind ->
                            editor.putString(KEY_LAST_SCHEDULED_TRIGGER_KIND, validKind.id)
                        }
                    }
                }

                if (clearPreservedOverdue) {
                    clearPreservedOverdueKeys(editor)
                } else {
                    if (preservedOverdueTriggerEpochMs != null && preservedOverdueTriggerEpochMs > 0L) {
                        editor.putLong(KEY_PRESERVED_OVERDUE_TRIGGER_EPOCH_MS, preservedOverdueTriggerEpochMs)
                    }
                    if (preservedOverdueRevision != null &&
                        preservedOverdueRevision >= HydrationReminderSettings.INITIAL_SCHEDULE_REVISION
                    ) {
                        editor.putLong(KEY_PRESERVED_OVERDUE_REVISION, preservedOverdueRevision)
                    }
                    if (preservedOverdueTriggerKind != null) {
                        HydrationTriggerKind.fromId(preservedOverdueTriggerKind)?.let { validKind ->
                            editor.putString(KEY_PRESERVED_OVERDUE_TRIGGER_KIND, validKind.id)
                        }
                    }
                    if (preservedOverdueRequestCode != null && preservedOverdueRequestCode > 0) {
                        editor.putInt(KEY_PRESERVED_OVERDUE_REQUEST_CODE, preservedOverdueRequestCode)
                    }
                }

                if (sanitizedScheduleOutcome != null) {
                    editor.putString(KEY_LAST_SCHEDULE_OUTCOME, sanitizedScheduleOutcome.id)
                }
                if (clearScheduleErrorCategory) {
                    editor.remove(KEY_LAST_SCHEDULE_ERROR_CATEGORY)
                } else if (sanitizedScheduleError != null) {
                    editor.putString(KEY_LAST_SCHEDULE_ERROR_CATEGORY, sanitizedScheduleError)
                }
                if (lastScheduleUpdatedEpochMs != null && lastScheduleUpdatedEpochMs > 0L) {
                    editor.putLong(KEY_LAST_SCHEDULE_UPDATED_EPOCH_MS, lastScheduleUpdatedEpochMs)
                }
                val combinedScheduleEvents = buildList {
                    if (scheduleEvent != null) add(scheduleEvent)
                    addAll(additionalScheduleEvents)
                }
                if (combinedScheduleEvents.isNotEmpty()) {
                    appendDeliveryEventsLocked(editor, combinedScheduleEvents)
                }
            }
            if (!committed) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.WRITE_FAILED,
                    value = readActiveStateLocked(),
                )
            }
            HydrationStoreResult(HydrationStoreStatus.OK, readActiveStateLocked())
        }
    }

    /**
     * Explicitly clears [KEY_LAST_ATTEMPTED_SLOT_EPOCH_MS] for a deliberate user
     * retry or recovery operation while preserving [KEY_LAST_FIRED_SLOT_EPOCH_MS]
     * so already-delivered slots remain deduplicated.
     */
    fun clearFailedAttempt(
        ownerUserId: String?,
    ): HydrationStoreResult<HydrationReminderActiveState> = updateScheduleRuntimeState(
        ownerUserId = ownerUserId,
        clearLastAttemptedSlot = true,
    )

    /**
     * Atomically records the full alarm delivery evaluation result (runtime slot/snooze
     * state, privacy-safe delivery diagnostics, and bounded chronological events) in
     * a single storage commit without overwriting separated scheduling outcomes.
     */
    fun recordAlarmDeliveryResult(
        ownerUserId: String?,
        recordAlarmReceived: Boolean = false,
        alarmReceivedEpochMs: Long? = null,
        alarmPlannedEpochMs: Long? = null,
        clearAlarmPlanned: Boolean = false,
        lastDeliveryAttemptEpochMs: Long? = null,
        clearSnooze: Boolean = false,
        lastFiredSlotEpochMs: Long? = null,
        lastAttemptedSlotEpochMs: Long? = null,
        clearLastAttemptedSlot: Boolean = false,
        deliveryOutcome: HydrationDeliveryOutcome? = null,
        lastNotificationPostedEpochMs: Long? = null,
        errorCategory: String? = null,
        clearErrorCategory: Boolean = false,
        clearPreservedOverdue: Boolean = false,
        eventsToAppend: List<HydrationDeliveryEvent> = emptyList(),
    ): HydrationStoreResult<HydrationReminderActiveState> {
        val normalizedOwner = HydrationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return HydrationStoreResult(HydrationStoreStatus.INVALID_OWNER, readActiveState())
        val sanitizedCategory = HydrationDiagnosticErrorCategory.sanitize(errorCategory)

        return synchronized(STORE_LOCK) {
            if (!isSchemaSupportedLocked()) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.UNSUPPORTED_SCHEMA,
                    value = HydrationReminderActiveState(isSchemaSupported = false),
                )
            }
            val currentOwner = readActiveOwnerLocked()
            if (currentOwner != normalizedOwner) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.OWNER_MISMATCH,
                    value = readActiveStateLocked(),
                )
            }

            val committed = storage.edit { editor ->
                editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
                if (clearSnooze) {
                    editor.remove(KEY_SNOOZE_UNTIL_EPOCH_MS)
                }
                if (lastFiredSlotEpochMs != null && lastFiredSlotEpochMs > 0L) {
                    editor.putLong(KEY_LAST_FIRED_SLOT_EPOCH_MS, lastFiredSlotEpochMs)
                }
                if (clearLastAttemptedSlot) {
                    editor.remove(KEY_LAST_ATTEMPTED_SLOT_EPOCH_MS)
                } else if (lastAttemptedSlotEpochMs != null && lastAttemptedSlotEpochMs > 0L) {
                    editor.putLong(KEY_LAST_ATTEMPTED_SLOT_EPOCH_MS, lastAttemptedSlotEpochMs)
                }
                if (recordAlarmReceived) {
                    if (alarmReceivedEpochMs != null && alarmReceivedEpochMs > 0L) {
                        editor.putLong(KEY_LAST_ALARM_RECEIVED_EPOCH_MS, alarmReceivedEpochMs)
                    }
                    if (clearAlarmPlanned) {
                        editor.remove(KEY_LAST_ALARM_PLANNED_EPOCH_MS)
                    } else if (alarmPlannedEpochMs != null && alarmPlannedEpochMs > 0L) {
                        editor.putLong(KEY_LAST_ALARM_PLANNED_EPOCH_MS, alarmPlannedEpochMs)
                    }
                }
                if (lastDeliveryAttemptEpochMs != null && lastDeliveryAttemptEpochMs > 0L) {
                    editor.putLong(KEY_LAST_DELIVERY_ATTEMPT_EPOCH_MS, lastDeliveryAttemptEpochMs)
                }
                if (deliveryOutcome != null) {
                    editor.putString(KEY_LAST_DELIVERY_OUTCOME, deliveryOutcome.id)
                }
                if (lastNotificationPostedEpochMs != null && lastNotificationPostedEpochMs > 0L) {
                    editor.putLong(KEY_LAST_NOTIFICATION_POSTED_EPOCH_MS, lastNotificationPostedEpochMs)
                }
                if (clearErrorCategory) {
                    editor.remove(KEY_LAST_ERROR_CATEGORY)
                } else if (sanitizedCategory != null) {
                    editor.putString(KEY_LAST_ERROR_CATEGORY, sanitizedCategory)
                }
                if (clearPreservedOverdue) {
                    clearPreservedOverdueKeys(editor)
                }
                if (eventsToAppend.isNotEmpty()) {
                    appendDeliveryEventsLocked(editor, eventsToAppend)
                }
            }
            if (!committed) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.WRITE_FAILED,
                    value = readActiveStateLocked(),
                )
            }
            HydrationStoreResult(HydrationStoreStatus.OK, readActiveStateLocked())
        }
    }

    /**
     * Persists privacy-safe delivery diagnostics for the currently active owner.
     *
     * Never stores hydration intake totals, hydration targets, emails, names,
     * tokens, or raw exception messages.
     */
    fun updateDeliveryDiagnostics(
        ownerUserId: String?,
        outcome: HydrationDeliveryOutcome? = null,
        lastAlarmReceivedEpochMs: Long? = null,
        lastAlarmPlannedEpochMs: Long? = null,
        clearLastAlarmPlanned: Boolean = false,
        lastNotificationPostedEpochMs: Long? = null,
        errorCategory: String? = null,
        clearErrorCategory: Boolean = false,
        lastDeliveryAttemptEpochMs: Long? = null,
        plannedSlotEpochMs: Long? = null,
        eventTimestampEpochMs: Long? = null,
        recordEvent: Boolean = true,
    ): HydrationStoreResult<HydrationReminderActiveState> {
        val normalizedOwner = HydrationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return HydrationStoreResult(HydrationStoreStatus.INVALID_OWNER, readActiveState())
        val sanitizedCategory = HydrationDiagnosticErrorCategory.sanitize(errorCategory)

        return synchronized(STORE_LOCK) {
            if (!isSchemaSupportedLocked()) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.UNSUPPORTED_SCHEMA,
                    value = HydrationReminderActiveState(isSchemaSupported = false),
                )
            }
            val currentOwner = readActiveOwnerLocked()
            if (currentOwner != normalizedOwner) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.OWNER_MISMATCH,
                    value = readActiveStateLocked(),
                )
            }

            val committed = storage.edit { editor ->
                editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
                if (outcome != null) {
                    editor.putString(KEY_LAST_DELIVERY_OUTCOME, outcome.id)
                }
                if (lastAlarmReceivedEpochMs != null && lastAlarmReceivedEpochMs > 0L) {
                    editor.putLong(KEY_LAST_ALARM_RECEIVED_EPOCH_MS, lastAlarmReceivedEpochMs)
                }
                if (clearLastAlarmPlanned) {
                    editor.remove(KEY_LAST_ALARM_PLANNED_EPOCH_MS)
                } else if (lastAlarmPlannedEpochMs != null && lastAlarmPlannedEpochMs > 0L) {
                    editor.putLong(KEY_LAST_ALARM_PLANNED_EPOCH_MS, lastAlarmPlannedEpochMs)
                }
                if (lastNotificationPostedEpochMs != null && lastNotificationPostedEpochMs > 0L) {
                    editor.putLong(KEY_LAST_NOTIFICATION_POSTED_EPOCH_MS, lastNotificationPostedEpochMs)
                }
                if (lastDeliveryAttemptEpochMs != null && lastDeliveryAttemptEpochMs > 0L) {
                    editor.putLong(KEY_LAST_DELIVERY_ATTEMPT_EPOCH_MS, lastDeliveryAttemptEpochMs)
                }
                if (clearErrorCategory) {
                    editor.remove(KEY_LAST_ERROR_CATEGORY)
                } else if (sanitizedCategory != null) {
                    editor.putString(KEY_LAST_ERROR_CATEGORY, sanitizedCategory)
                }
                if (recordEvent && outcome != null) {
                    val eventTs = (eventTimestampEpochMs ?: clockMs()).takeIf { it > 0L }
                    val effectiveSlot = plannedSlotEpochMs?.takeIf { it > 0L }
                        ?: lastAlarmPlannedEpochMs?.takeIf { it > 0L }
                        ?: storage.getLong(KEY_LAST_ALARM_PLANNED_EPOCH_MS)?.takeIf { it > 0L }
                    if (eventTs != null) {
                        appendDeliveryEventsLocked(
                            editor,
                            listOf(
                                HydrationDeliveryEvent(
                                    eventEpochMs = eventTs,
                                    plannedSlotEpochMs = effectiveSlot,
                                    outcome = outcome,
                                    errorCategory = if (clearErrorCategory) null else sanitizedCategory,
                                ),
                            ),
                        )
                    }
                }
            }
            if (!committed) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.WRITE_FAILED,
                    value = readActiveStateLocked(),
                )
            }
            HydrationStoreResult(HydrationStoreStatus.OK, readActiveStateLocked())
        }
    }

    /**
     * Best-effort sanitized diagnostic write for unexpected receiver exceptions
     * when the caller only knows the currently active owner (if any).
     */
    fun recordActiveOwnerErrorBestEffort(
        outcome: HydrationDeliveryOutcome,
        errorCategory: String,
    ) {
        val activeOwner = readActiveState().activeOwnerUserId ?: return
        try {
            val nowMs = clockMs()
            if (outcome.isSchedulingOutcome) {
                updateScheduleRuntimeState(
                    ownerUserId = activeOwner,
                    lastScheduleOutcome = outcome,
                    scheduleErrorCategory = errorCategory,
                    lastScheduleUpdatedEpochMs = nowMs.takeIf { it > 0L },
                    scheduleEvent = nowMs.takeIf { it > 0L }?.let { ts ->
                        HydrationDeliveryEvent(
                            eventEpochMs = ts,
                            plannedSlotEpochMs = null,
                            outcome = outcome,
                            errorCategory = errorCategory,
                        )
                    },
                )
            } else {
                updateDeliveryDiagnostics(
                    ownerUserId = activeOwner,
                    outcome = outcome,
                    errorCategory = errorCategory,
                    eventTimestampEpochMs = nowMs,
                )
            }
        } catch (_: RuntimeException) {
            // Diagnostics must never crash background receivers.
        }
    }

    /**
     * Clears transient hydration progress, snooze, last-fired, and next-planned
     * runtime keys without erasing per-owner reminder preferences.
     */
    fun clearTransientRuntimeState(
        expectedOwnerUserId: String? = null,
    ): HydrationStoreResult<HydrationReminderActiveState> {
        val normalizedExpected = if (expectedOwnerUserId != null) {
            HydrationIdentifiers.normalizeOwnerUuid(expectedOwnerUserId)
                ?: return HydrationStoreResult(HydrationStoreStatus.INVALID_OWNER, readActiveState())
        } else {
            null
        }

        return synchronized(STORE_LOCK) {
            if (!isSchemaSupportedLocked()) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.UNSUPPORTED_SCHEMA,
                    value = HydrationReminderActiveState(isSchemaSupported = false),
                )
            }
            val currentOwner = readActiveOwnerLocked()
            if (normalizedExpected != null && currentOwner != normalizedExpected) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.OWNER_MISMATCH,
                    value = readActiveStateLocked(),
                )
            }

            val committed = storage.edit { editor ->
                editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
                clearTransientRuntimeKeys(editor)
            }
            if (!committed) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.WRITE_FAILED,
                    value = readActiveStateLocked(),
                )
            }
            HydrationStoreResult(HydrationStoreStatus.OK, readActiveStateLocked())
        }
    }

    /**
     * Removes all stored preferences and runtime state for [ownerUserId]
     * (e.g., local cleanup on explicit account removal). Never touches another
     * owner's keys.
     */
    fun clearOwner(ownerUserId: String?): HydrationStoreResult<HydrationReminderActiveState> {
        val normalizedOwner = HydrationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return HydrationStoreResult(HydrationStoreStatus.INVALID_OWNER, readActiveState())

        return synchronized(STORE_LOCK) {
            if (!isSchemaSupportedLocked()) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.UNSUPPORTED_SCHEMA,
                    value = HydrationReminderActiveState(isSchemaSupported = false),
                )
            }
            val currentOwner = readActiveOwnerLocked()
            val prefix = ownerPrefix(normalizedOwner)
            val keysToRemove = storage.getAllKeys().filter { it.startsWith(prefix) }
            val committed = storage.edit { editor ->
                for (key in keysToRemove) {
                    editor.remove(key)
                }
                if (currentOwner == normalizedOwner) {
                    editor.remove(KEY_ACTIVE_OWNER_USER_ID)
                    clearTransientRuntimeKeys(editor)
                }
            }
            if (!committed) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.WRITE_FAILED,
                    value = readActiveStateLocked(),
                )
            }
            HydrationStoreResult(HydrationStoreStatus.OK, readActiveStateLocked())
        }
    }

    private fun isSchemaSupportedLocked(): Boolean {
        val keys = storage.getAllKeys()
        if (keys.isEmpty()) {
            return true
        }
        if (!storage.contains(KEY_SCHEMA_VERSION)) {
            return false
        }
        return storage.getInt(KEY_SCHEMA_VERSION) == SCHEMA_VERSION
    }

    private fun readActiveOwnerLocked(): String? =
        HydrationIdentifiers.normalizeOwnerUuid(storage.getString(KEY_ACTIVE_OWNER_USER_ID))

    private fun readActiveStateLocked(): HydrationReminderActiveState {
        if (!isSchemaSupportedLocked()) {
            return HydrationReminderActiveState(isSchemaSupported = false)
        }
        val activeOwner = readActiveOwnerLocked()
            ?: return HydrationReminderActiveState(isSchemaSupported = true)

        val settings = readOwnerSettingsLocked(activeOwner)
        val snapshot = readHydrationSnapshotLocked()
        val snoozeUntil = storage.getLong(KEY_SNOOZE_UNTIL_EPOCH_MS)?.takeIf { it > 0L }
        val lastFired = storage.getLong(KEY_LAST_FIRED_SLOT_EPOCH_MS)?.takeIf { it > 0L }
        val lastAttempted = storage.getLong(KEY_LAST_ATTEMPTED_SLOT_EPOCH_MS)?.takeIf { it > 0L }
        val nextPlanned = storage.getLong(KEY_NEXT_PLANNED_TRIGGER_EPOCH_MS)?.takeIf { it > 0L }
        val lastScheduledRevision = storage.getLong(KEY_LAST_SCHEDULED_REVISION)
            ?.takeIf { it >= HydrationReminderSettings.INITIAL_SCHEDULE_REVISION }
        val lastScheduledTriggerKind = HydrationTriggerKind.fromId(
            storage.getString(KEY_LAST_SCHEDULED_TRIGGER_KIND),
        )?.id
        val lastDeliveryOutcome = HydrationDeliveryOutcome.fromId(
            storage.getString(KEY_LAST_DELIVERY_OUTCOME),
        )?.id
        val lastAlarmReceived = storage.getLong(KEY_LAST_ALARM_RECEIVED_EPOCH_MS)?.takeIf { it > 0L }
        val lastAlarmPlanned = storage.getLong(KEY_LAST_ALARM_PLANNED_EPOCH_MS)?.takeIf { it > 0L }
        val lastNotificationPosted = storage.getLong(KEY_LAST_NOTIFICATION_POSTED_EPOCH_MS)?.takeIf { it > 0L }
        val lastErrorCategory = HydrationDiagnosticErrorCategory.sanitize(
            storage.getString(KEY_LAST_ERROR_CATEGORY),
        )
        val lastDeliveryAttempt = storage.getLong(KEY_LAST_DELIVERY_ATTEMPT_EPOCH_MS)?.takeIf { it > 0L }
        val lastScheduleOutcome = HydrationDeliveryOutcome.fromId(
            storage.getString(KEY_LAST_SCHEDULE_OUTCOME),
        )?.takeIf { it.isSchedulingOutcome }?.id
        val lastScheduleErrorCategory = HydrationDiagnosticErrorCategory.sanitize(
            storage.getString(KEY_LAST_SCHEDULE_ERROR_CATEGORY),
        )
        val lastScheduleUpdated = storage.getLong(KEY_LAST_SCHEDULE_UPDATED_EPOCH_MS)?.takeIf { it > 0L }
        val deliveryEventHistory = decodeDeliveryEventHistoryLocked()
        val nextPlannedRequestCode = storage.getInt(KEY_NEXT_PLANNED_REQUEST_CODE)?.takeIf { it > 0 }
        val preservedOverdueTriggerEpochMs = storage.getLong(KEY_PRESERVED_OVERDUE_TRIGGER_EPOCH_MS)?.takeIf { it > 0L }
        val preservedOverdueRevision = storage.getLong(KEY_PRESERVED_OVERDUE_REVISION)
            ?.takeIf { it >= HydrationReminderSettings.INITIAL_SCHEDULE_REVISION }
        val preservedOverdueTriggerKind = HydrationTriggerKind.fromId(
            storage.getString(KEY_PRESERVED_OVERDUE_TRIGGER_KIND),
        )?.id
        val preservedOverdueRequestCode = storage.getInt(KEY_PRESERVED_OVERDUE_REQUEST_CODE)?.takeIf { it > 0 }

        return HydrationReminderActiveState(
            activeOwnerUserId = activeOwner,
            settings = settings,
            hydrationSnapshot = snapshot,
            snoozeUntilEpochMs = snoozeUntil,
            lastFiredSlotEpochMs = lastFired,
            lastAttemptedSlotEpochMs = lastAttempted,
            nextPlannedTriggerEpochMs = nextPlanned,
            lastScheduledRevision = lastScheduledRevision,
            lastScheduledTriggerKind = lastScheduledTriggerKind,
            lastDeliveryOutcome = lastDeliveryOutcome,
            lastAlarmReceivedEpochMs = lastAlarmReceived,
            lastAlarmPlannedEpochMs = lastAlarmPlanned,
            lastNotificationPostedEpochMs = lastNotificationPosted,
            lastErrorCategory = lastErrorCategory,
            isSchemaSupported = true,
            lastDeliveryAttemptEpochMs = lastDeliveryAttempt,
            lastScheduleOutcome = lastScheduleOutcome,
            lastScheduleErrorCategory = lastScheduleErrorCategory,
            lastScheduleUpdatedEpochMs = lastScheduleUpdated,
            deliveryEventHistory = deliveryEventHistory,
            nextPlannedRequestCode = nextPlannedRequestCode,
            preservedOverdueTriggerEpochMs = preservedOverdueTriggerEpochMs,
            preservedOverdueRevision = preservedOverdueRevision,
            preservedOverdueTriggerKind = preservedOverdueTriggerKind,
            preservedOverdueRequestCode = preservedOverdueRequestCode,
        )
    }

    private fun hasPersistedOwnerSettingsLocked(normalizedOwner: String): Boolean {
        val prefix = ownerPrefix(normalizedOwner)
        return storage.contains(prefix + SUFFIX_ENABLED) &&
            storage.contains(prefix + SUFFIX_START_MINUTE_OF_DAY) &&
            storage.contains(prefix + SUFFIX_END_MINUTE_OF_DAY) &&
            storage.contains(prefix + SUFFIX_INTERVAL_MINUTES) &&
            storage.contains(prefix + SUFFIX_PAUSE_WHEN_GOAL_REACHED)
    }

    private fun readOwnerSettingsLocked(normalizedOwner: String): HydrationReminderSettings {
        val prefix = ownerPrefix(normalizedOwner)
        val revision = storage.getLong(prefix + SUFFIX_SCHEDULE_REVISION)
            ?.takeIf { it >= HydrationReminderSettings.INITIAL_SCHEDULE_REVISION }
            ?: HydrationReminderSettings.INITIAL_SCHEDULE_REVISION

        val rawEnabled = storage.getBoolean(prefix + SUFFIX_ENABLED)
        val rawStart = storage.getInt(prefix + SUFFIX_START_MINUTE_OF_DAY)
        val rawEnd = storage.getInt(prefix + SUFFIX_END_MINUTE_OF_DAY)
        val rawInterval = storage.getInt(prefix + SUFFIX_INTERVAL_MINUTES)
        val rawPause = storage.getBoolean(prefix + SUFFIX_PAUSE_WHEN_GOAL_REACHED)

        if (rawEnabled == null || rawStart == null || rawEnd == null || rawInterval == null || rawPause == null) {
            return HydrationReminderSettings.defaults(
                enabled = false,
                scheduleRevision = revision,
            )
        }

        val effectiveInterval = if (rawInterval == LEGACY_DIAGNOSTIC_INTERVAL_MINUTES) {
            MIGRATED_LEGACY_INTERVAL_MINUTES
        } else {
            rawInterval
        }

        val validated = HydrationReminderSettings.validate(
            enabled = rawEnabled,
            startMinuteOfDay = rawStart,
            endMinuteOfDay = rawEnd,
            intervalMinutes = effectiveInterval,
            pauseWhenDailyGoalReached = rawPause,
            scheduleRevision = revision,
        )
        return when (validated) {
            is HydrationSettingsValidationResult.Valid -> {
                if (rawInterval == LEGACY_DIAGNOSTIC_INTERVAL_MINUTES) {
                    try {
                        storage.edit { editor ->
                            editor.putInt(
                                prefix + SUFFIX_INTERVAL_MINUTES,
                                MIGRATED_LEGACY_INTERVAL_MINUTES,
                            )
                        }
                    } catch (_: RuntimeException) {
                        // Return the migrated settings even if persisting the migration fails.
                    }
                }
                validated.settings
            }
            is HydrationSettingsValidationResult.Invalid -> HydrationReminderSettings.defaults(
                enabled = false,
                scheduleRevision = revision,
            )
        }
    }

    private fun readHydrationSnapshotLocked(): HydrationDailySnapshot? {
        val dateKey = HydrationIdentifiers.normalizeIsoDate(storage.getString(KEY_CACHED_DATE_KEY))
        val rawConsumed = storage.getInt(KEY_CACHED_CONSUMED_ML)
            ?.takeIf { it in 0..HydrationDailySnapshot.MAX_CONSUMED_ML }
        val consumedMl = if (dateKey != null) rawConsumed else null
        val targetMl = storage.getInt(KEY_CACHED_TARGET_ML)
            ?.takeIf { it in HydrationDailySnapshot.MIN_GOAL_ML..HydrationDailySnapshot.MAX_GOAL_ML }
        val capturedAt = storage.getLong(KEY_CACHE_UPDATED_AT_EPOCH_MS)
            ?.takeIf { it >= 0L }
            ?: 0L

        if (dateKey == null && consumedMl == null && targetMl == null) {
            return null
        }

        return HydrationDailySnapshot(
            dateKey = dateKey,
            consumedMl = consumedMl,
            targetMl = targetMl,
            capturedAtEpochMs = capturedAt,
        )
    }

    private fun writeOwnerSettings(
        editor: HydrationPreferenceEditor,
        normalizedOwner: String,
        settings: HydrationReminderSettings,
    ) {
        val prefix = ownerPrefix(normalizedOwner)
        editor.putBoolean(prefix + SUFFIX_ENABLED, settings.enabled)
        editor.putInt(prefix + SUFFIX_START_MINUTE_OF_DAY, settings.startMinuteOfDay)
        editor.putInt(prefix + SUFFIX_END_MINUTE_OF_DAY, settings.endMinuteOfDay)
        editor.putInt(prefix + SUFFIX_INTERVAL_MINUTES, settings.intervalMinutes)
        editor.putBoolean(
            prefix + SUFFIX_PAUSE_WHEN_GOAL_REACHED,
            settings.pauseWhenDailyGoalReached,
        )
        editor.putLong(prefix + SUFFIX_SCHEDULE_REVISION, settings.scheduleRevision)
    }

    private fun appendDeliveryEventsLocked(
        editor: HydrationPreferenceEditor,
        eventsToAppend: List<HydrationDeliveryEvent>,
    ) {
        val sanitizedNew = eventsToAppend.mapNotNull { it.sanitized() }
        if (sanitizedNew.isEmpty()) {
            return
        }
        val merged = (decodeDeliveryEventHistoryLocked() + sanitizedNew)
            .sortedBy { it.eventEpochMs }
            .takeLast(MAX_DELIVERY_EVENT_HISTORY)
        if (merged.isEmpty()) {
            editor.remove(KEY_DELIVERY_EVENT_HISTORY)
        } else {
            editor.putString(KEY_DELIVERY_EVENT_HISTORY, encodeDeliveryEventHistory(merged))
        }
    }

    private fun decodeDeliveryEventHistoryLocked(): List<HydrationDeliveryEvent> =
        decodeDeliveryEventHistory(storage.getString(KEY_DELIVERY_EVENT_HISTORY))

    private fun clearTransientRuntimeKeys(editor: HydrationPreferenceEditor) {
        editor.remove(KEY_CACHED_DATE_KEY)
        editor.remove(KEY_CACHED_CONSUMED_ML)
        editor.remove(KEY_CACHED_TARGET_ML)
        editor.remove(KEY_CACHE_UPDATED_AT_EPOCH_MS)
        editor.remove(KEY_SNOOZE_UNTIL_EPOCH_MS)
        editor.remove(KEY_LAST_FIRED_SLOT_EPOCH_MS)
        editor.remove(KEY_LAST_ATTEMPTED_SLOT_EPOCH_MS)
        editor.remove(KEY_NEXT_PLANNED_TRIGGER_EPOCH_MS)
        editor.remove(KEY_LAST_SCHEDULED_REVISION)
        editor.remove(KEY_LAST_SCHEDULED_TRIGGER_KIND)
        editor.remove(KEY_LAST_DELIVERY_OUTCOME)
        editor.remove(KEY_LAST_ALARM_RECEIVED_EPOCH_MS)
        editor.remove(KEY_LAST_ALARM_PLANNED_EPOCH_MS)
        editor.remove(KEY_LAST_NOTIFICATION_POSTED_EPOCH_MS)
        editor.remove(KEY_LAST_ERROR_CATEGORY)
        editor.remove(KEY_LAST_DELIVERY_ATTEMPT_EPOCH_MS)
        editor.remove(KEY_LAST_SCHEDULE_OUTCOME)
        editor.remove(KEY_LAST_SCHEDULE_ERROR_CATEGORY)
        editor.remove(KEY_LAST_SCHEDULE_UPDATED_EPOCH_MS)
        editor.remove(KEY_DELIVERY_EVENT_HISTORY)
        editor.remove(KEY_NEXT_PLANNED_REQUEST_CODE)
        clearPreservedOverdueKeys(editor)
    }

    private fun clearPreservedOverdueKeys(editor: HydrationPreferenceEditor) {
        editor.remove(KEY_PRESERVED_OVERDUE_TRIGGER_EPOCH_MS)
        editor.remove(KEY_PRESERVED_OVERDUE_REVISION)
        editor.remove(KEY_PRESERVED_OVERDUE_TRIGGER_KIND)
        editor.remove(KEY_PRESERVED_OVERDUE_REQUEST_CODE)
    }

    private fun ownerPrefix(normalizedOwner: String): String = "owner.$normalizedOwner."

    companion object {
        // Lock ordering invariant: EXECUTION_LOCK must always be acquired before
        // STORE_LOCK (and before leaf locks such as destinationLock). STORE_LOCK
        // never calls back into scheduler, notification, or MethodChannel code.
        private val EXECUTION_LOCK = Any()
        private val STORE_LOCK = Any()

        /**
         * Serializes state-changing hydration scheduling, delivery, system
         * recovery, snooze, and MethodChannel operations across threads.
         */
        internal fun <T> withExecutionLock(block: () -> T): T = synchronized(EXECUTION_LOCK) {
            block()
        }

        const val PREFERENCES_NAME = "fittrack_hydration_reminders"
        const val SCHEMA_VERSION = 1
        const val MAX_DELIVERY_EVENT_HISTORY = 20
        private const val LEGACY_DIAGNOSTIC_INTERVAL_MINUTES = 5
        private const val MIGRATED_LEGACY_INTERVAL_MINUTES = 30

        const val KEY_SCHEMA_VERSION = "schema_version"
        const val KEY_ACTIVE_OWNER_USER_ID = "active_owner_user_id"

        const val KEY_CACHED_DATE_KEY = "cached_date_key"
        const val KEY_CACHED_CONSUMED_ML = "cached_consumed_ml"
        const val KEY_CACHED_TARGET_ML = "cached_target_ml"
        const val KEY_CACHE_UPDATED_AT_EPOCH_MS = "cache_updated_at_epoch_ms"
        const val KEY_SNOOZE_UNTIL_EPOCH_MS = "snooze_until_epoch_ms"
        const val KEY_LAST_FIRED_SLOT_EPOCH_MS = "last_fired_slot_epoch_ms"
        const val KEY_LAST_ATTEMPTED_SLOT_EPOCH_MS = "last_attempted_slot_epoch_ms"
        const val KEY_NEXT_PLANNED_TRIGGER_EPOCH_MS = "next_planned_trigger_epoch_ms"
        const val KEY_LAST_SCHEDULED_REVISION = "last_scheduled_revision"
        const val KEY_LAST_SCHEDULED_TRIGGER_KIND = "last_scheduled_trigger_kind"
        const val KEY_LAST_DELIVERY_OUTCOME = "last_delivery_outcome"
        const val KEY_LAST_ALARM_RECEIVED_EPOCH_MS = "last_alarm_received_epoch_ms"
        const val KEY_LAST_ALARM_PLANNED_EPOCH_MS = "last_alarm_planned_epoch_ms"
        const val KEY_LAST_NOTIFICATION_POSTED_EPOCH_MS = "last_notification_posted_epoch_ms"
        const val KEY_LAST_ERROR_CATEGORY = "last_error_category"
        const val KEY_LAST_DELIVERY_ATTEMPT_EPOCH_MS = "last_delivery_attempt_epoch_ms"
        const val KEY_LAST_SCHEDULE_OUTCOME = "last_schedule_outcome"
        const val KEY_LAST_SCHEDULE_ERROR_CATEGORY = "last_schedule_error_category"
        const val KEY_LAST_SCHEDULE_UPDATED_EPOCH_MS = "last_schedule_updated_epoch_ms"
        const val KEY_DELIVERY_EVENT_HISTORY = "delivery_event_history"
        const val KEY_NEXT_PLANNED_REQUEST_CODE = "next_planned_request_code"
        const val KEY_PRESERVED_OVERDUE_TRIGGER_EPOCH_MS = "preserved_overdue_trigger_epoch_ms"
        const val KEY_PRESERVED_OVERDUE_REVISION = "preserved_overdue_revision"
        const val KEY_PRESERVED_OVERDUE_TRIGGER_KIND = "preserved_overdue_trigger_kind"
        const val KEY_PRESERVED_OVERDUE_REQUEST_CODE = "preserved_overdue_request_code"

        const val SUFFIX_ENABLED = "enabled"
        const val SUFFIX_START_MINUTE_OF_DAY = "start_minute_of_day"
        const val SUFFIX_END_MINUTE_OF_DAY = "end_minute_of_day"
        const val SUFFIX_INTERVAL_MINUTES = "interval_minutes"
        const val SUFFIX_PAUSE_WHEN_GOAL_REACHED = "pause_when_goal_reached"
        const val SUFFIX_SCHEDULE_REVISION = "schedule_revision"

        internal fun encodeDeliveryEventHistory(events: List<HydrationDeliveryEvent>): String =
            events.mapNotNull { it.sanitized() }
                .sortedBy { it.eventEpochMs }
                .takeLast(MAX_DELIVERY_EVENT_HISTORY)
                .joinToString("\n") { event ->
                    val slotToken = event.plannedSlotEpochMs?.toString().orEmpty()
                    val errorToken = event.errorCategory.orEmpty()
                    "${event.eventEpochMs}|$slotToken|${event.outcome.id}|$errorToken"
                }

        internal fun decodeDeliveryEventHistory(raw: String?): List<HydrationDeliveryEvent> {
            if (raw.isNullOrBlank()) {
                return emptyList()
            }
            return raw.split('\n')
                .mapNotNull { line ->
                    val trimmed = line.trim()
                    if (trimmed.isEmpty()) {
                        return@mapNotNull null
                    }
                    val parts = trimmed.split('|')
                    if (parts.size != 4) {
                        return@mapNotNull null
                    }
                    val eventMs = parts[0].trim().toLongOrNull()?.takeIf { it > 0L }
                        ?: return@mapNotNull null
                    val rawSlot = parts[1].trim()
                    val plannedSlotMs = if (rawSlot.isEmpty()) {
                        null
                    } else {
                        rawSlot.toLongOrNull()?.takeIf { it > 0L } ?: return@mapNotNull null
                    }
                    val outcome = HydrationDeliveryOutcome.fromId(parts[2].trim())
                        ?: return@mapNotNull null
                    val rawError = parts[3].trim()
                    val errorCategory = if (rawError.isEmpty()) {
                        null
                    } else {
                        HydrationDiagnosticErrorCategory.sanitize(rawError)
                    }
                    HydrationDeliveryEvent(
                        eventEpochMs = eventMs,
                        plannedSlotEpochMs = plannedSlotMs,
                        outcome = outcome,
                        errorCategory = errorCategory,
                    )
                }
                .sortedBy { it.eventEpochMs }
                .takeLast(MAX_DELIVERY_EVENT_HISTORY)
        }
    }
}
