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

data class HydrationReminderActiveState(
    val activeOwnerUserId: String? = null,
    val settings: HydrationReminderSettings? = null,
    val hydrationSnapshot: HydrationDailySnapshot? = null,
    val snoozeUntilEpochMs: Long? = null,
    val lastFiredSlotEpochMs: Long? = null,
    val nextPlannedTriggerEpochMs: Long? = null,
    val isSchemaSupported: Boolean = true,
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

    private val lock = Any()

    /**
     * Reads the active owner's configuration and runtime state.
     *
     * When no owner is active (signed out), [HydrationReminderActiveState.activeOwnerUserId],
     * `settings`, `hydrationSnapshot`, `snoozeUntilEpochMs`, `lastFiredSlotEpochMs`,
     * and `nextPlannedTriggerEpochMs` are all `null`.
     */
    fun readActiveState(): HydrationReminderActiveState = synchronized(lock) {
        readActiveStateLocked()
    }

    /**
     * Reads dormant or active reminder configuration for a specific [ownerUserId]
     * without activating that owner or exposing active runtime data.
     */
    fun readOwnerSettings(ownerUserId: String?): HydrationStoreResult<HydrationReminderSettings?> {
        val normalizedOwner = HydrationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return HydrationStoreResult(HydrationStoreStatus.INVALID_OWNER, null)

        return synchronized(lock) {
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

        return synchronized(lock) {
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
    fun signOut(): HydrationStoreResult<HydrationReminderActiveState> = synchronized(lock) {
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

        return synchronized(lock) {
            if (!isSchemaSupportedLocked()) {
                return@synchronized HydrationStoreResult(
                    status = HydrationStoreStatus.UNSUPPORTED_SCHEMA,
                    value = null,
                )
            }
            val previous = readOwnerSettingsLocked(normalizedOwner)
            val nextRevision = (previous.scheduleRevision + 1L)
                .coerceAtLeast(HydrationReminderSettings.INITIAL_SCHEDULE_REVISION)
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
                if (isActiveOwner && !enabled) {
                    editor.remove(KEY_SNOOZE_UNTIL_EPOCH_MS)
                    editor.remove(KEY_NEXT_PLANNED_TRIGGER_EPOCH_MS)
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

        return synchronized(lock) {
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
     * Updates active scheduling/snooze timestamps for [ownerUserId], verifying
     * active-owner match before persisting.
     */
    fun updateScheduleRuntimeState(
        ownerUserId: String?,
        snoozeUntilEpochMs: Long? = null,
        clearSnooze: Boolean = false,
        lastFiredSlotEpochMs: Long? = null,
        clearLastFiredSlot: Boolean = false,
        nextPlannedTriggerEpochMs: Long? = null,
        clearNextPlannedTrigger: Boolean = false,
    ): HydrationStoreResult<HydrationReminderActiveState> {
        val normalizedOwner = HydrationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return HydrationStoreResult(HydrationStoreStatus.INVALID_OWNER, readActiveState())

        return synchronized(lock) {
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

                if (clearNextPlannedTrigger) {
                    editor.remove(KEY_NEXT_PLANNED_TRIGGER_EPOCH_MS)
                } else if (nextPlannedTriggerEpochMs != null && nextPlannedTriggerEpochMs > 0L) {
                    editor.putLong(KEY_NEXT_PLANNED_TRIGGER_EPOCH_MS, nextPlannedTriggerEpochMs)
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

        return synchronized(lock) {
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

        return synchronized(lock) {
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
        val nextPlanned = storage.getLong(KEY_NEXT_PLANNED_TRIGGER_EPOCH_MS)?.takeIf { it > 0L }

        return HydrationReminderActiveState(
            activeOwnerUserId = activeOwner,
            settings = settings,
            hydrationSnapshot = snapshot,
            snoozeUntilEpochMs = snoozeUntil,
            lastFiredSlotEpochMs = lastFired,
            nextPlannedTriggerEpochMs = nextPlanned,
            isSchemaSupported = true,
        )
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

        val validated = HydrationReminderSettings.validate(
            enabled = rawEnabled,
            startMinuteOfDay = rawStart,
            endMinuteOfDay = rawEnd,
            intervalMinutes = rawInterval,
            pauseWhenDailyGoalReached = rawPause,
            scheduleRevision = revision,
        )
        return when (validated) {
            is HydrationSettingsValidationResult.Valid -> validated.settings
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

    private fun clearTransientRuntimeKeys(editor: HydrationPreferenceEditor) {
        editor.remove(KEY_CACHED_DATE_KEY)
        editor.remove(KEY_CACHED_CONSUMED_ML)
        editor.remove(KEY_CACHED_TARGET_ML)
        editor.remove(KEY_CACHE_UPDATED_AT_EPOCH_MS)
        editor.remove(KEY_SNOOZE_UNTIL_EPOCH_MS)
        editor.remove(KEY_LAST_FIRED_SLOT_EPOCH_MS)
        editor.remove(KEY_NEXT_PLANNED_TRIGGER_EPOCH_MS)
    }

    private fun ownerPrefix(normalizedOwner: String): String = "owner.$normalizedOwner."

    companion object {
        const val PREFERENCES_NAME = "fittrack_hydration_reminders"
        const val SCHEMA_VERSION = 1

        const val KEY_SCHEMA_VERSION = "schema_version"
        const val KEY_ACTIVE_OWNER_USER_ID = "active_owner_user_id"

        const val KEY_CACHED_DATE_KEY = "cached_date_key"
        const val KEY_CACHED_CONSUMED_ML = "cached_consumed_ml"
        const val KEY_CACHED_TARGET_ML = "cached_target_ml"
        const val KEY_CACHE_UPDATED_AT_EPOCH_MS = "cache_updated_at_epoch_ms"
        const val KEY_SNOOZE_UNTIL_EPOCH_MS = "snooze_until_epoch_ms"
        const val KEY_LAST_FIRED_SLOT_EPOCH_MS = "last_fired_slot_epoch_ms"
        const val KEY_NEXT_PLANNED_TRIGGER_EPOCH_MS = "next_planned_trigger_epoch_ms"

        const val SUFFIX_ENABLED = "enabled"
        const val SUFFIX_START_MINUTE_OF_DAY = "start_minute_of_day"
        const val SUFFIX_END_MINUTE_OF_DAY = "end_minute_of_day"
        const val SUFFIX_INTERVAL_MINUTES = "interval_minutes"
        const val SUFFIX_PAUSE_WHEN_GOAL_REACHED = "pause_when_goal_reached"
        const val SUFFIX_SCHEDULE_REVISION = "schedule_revision"
    }
}
