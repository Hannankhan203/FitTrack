package com.example.fittrack.workout

import android.content.Context
import android.content.SharedPreferences

/**
 * Minimal persistence abstraction over Android [SharedPreferences] so
 * [WorkoutReminderStore] can be tested deterministically on the JVM without
 * requiring an Android runtime or instrumentation harness.
 */
interface WorkoutPreferenceStorage {
    fun getAllKeys(): Set<String>
    fun contains(key: String): Boolean
    fun getInt(key: String): Int?
    fun getLong(key: String): Long?
    fun getBoolean(key: String): Boolean?
    fun getString(key: String): String?
    fun edit(block: (WorkoutPreferenceEditor) -> Unit): Boolean
}

interface WorkoutPreferenceEditor {
    fun putInt(key: String, value: Int)
    fun putLong(key: String, value: Long)
    fun putBoolean(key: String, value: Boolean)
    fun putString(key: String, value: String)
    fun remove(key: String)
    fun clear()
}

/**
 * Production [WorkoutPreferenceStorage] backed by credential-protected
 * `MODE_PRIVATE` Android [SharedPreferences].
 */
class SharedPreferencesWorkoutStorage(
    context: Context,
    private val preferencesName: String = WorkoutReminderStore.PREFERENCES_NAME,
) : WorkoutPreferenceStorage {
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

    override fun edit(block: (WorkoutPreferenceEditor) -> Unit): Boolean = try {
        val prefs = prefsOrNull() ?: return false
        val editor = prefs.edit()
        block(
            object : WorkoutPreferenceEditor {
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
            },
        )
        editor.commit()
    } catch (_: RuntimeException) {
        false
    }
}

enum class WorkoutStoreStatus(val id: String) {
    OK("ok"),
    INVALID_OWNER("invalid_owner"),
    OWNER_MISMATCH("owner_mismatch"),
    INVALID_SETTINGS("invalid_settings"),
    INVALID_SNAPSHOT("invalid_snapshot"),
    INVALID_SLOTS("invalid_slots"),
    UNSUPPORTED_SCHEMA("unsupported_schema"),
    WRITE_FAILED("write_failed"),
}

data class WorkoutStoreResult<T>(
    val status: WorkoutStoreStatus,
    val value: T,
) {
    val succeeded: Boolean
        get() = status == WorkoutStoreStatus.OK
}

/**
 * Owner-scoped runtime scheduling, daily randomized slot cache, and workout
 * completion snapshot persisted alongside workout reminder settings.
 */
data class WorkoutReminderRuntimeState(
    val dailySlots: WorkoutPersistedDailySlots? = null,
    val completionSnapshot: WorkoutDailyCompletionSnapshot? = null,
    val lastFiredDateKey: String? = null,
    val lastFiredSlotEpochMs: Long? = null,
    val nextPlannedTriggerEpochMs: Long? = null,
    val lastScheduledRevision: Long? = null,
)

/**
 * Active owner snapshot returned by [WorkoutReminderStore.readActiveState].
 * When signed out or schema is unsupported, settings and runtime state are
 * never leaked from any dormant owner.
 */
data class WorkoutReminderActiveState(
    val isSchemaSupported: Boolean,
    val activeOwnerUserId: String?,
    val settings: WorkoutReminderSettings?,
    val runtimeState: WorkoutReminderRuntimeState = WorkoutReminderRuntimeState(),
) {
    val hasActiveOwner: Boolean
        get() = activeOwnerUserId != null
}

/**
 * Thread-safe, owner-isolated persistence for Gym and Cardio Reminders.
 *
 * Uses dedicated preferences namespace [PREFERENCES_NAME] (`fittrack_workout_reminders`)
 * with [SCHEMA_VERSION] = 1. Every owner's preferences, daily randomized slots,
 * completion snapshot, and runtime markers live under `owner_<uuid>_*` keys so
 * switching accounts or signing out never deletes dormant owners' settings and
 * never leaks one owner's state into another's session.
 */
class WorkoutReminderStore(
    private val storage: WorkoutPreferenceStorage,
) {
    fun readActiveState(): WorkoutReminderActiveState = withExecutionLock {
        if (!isSchemaSupportedInternal()) {
            return@withExecutionLock WorkoutReminderActiveState(
                isSchemaSupported = false,
                activeOwnerUserId = null,
                settings = null,
            )
        }
        val activeOwner = WorkoutIdentifiers.normalizeOwnerUuid(
            storage.getString(KEY_ACTIVE_OWNER_USER_ID),
        ) ?: return@withExecutionLock WorkoutReminderActiveState(
            isSchemaSupported = true,
            activeOwnerUserId = null,
            settings = null,
        )
        WorkoutReminderActiveState(
            isSchemaSupported = true,
            activeOwnerUserId = activeOwner,
            settings = readOwnerSettingsInternal(activeOwner),
            runtimeState = readOwnerRuntimeStateInternal(activeOwner),
        )
    }

    fun readOwnerSettings(ownerUserId: String): WorkoutStoreResult<WorkoutReminderSettings?> =
        withExecutionLock {
            if (!isSchemaSupportedInternal()) {
                return@withExecutionLock WorkoutStoreResult(
                    WorkoutStoreStatus.UNSUPPORTED_SCHEMA,
                    null,
                )
            }
            val owner = WorkoutIdentifiers.normalizeOwnerUuid(ownerUserId)
                ?: return@withExecutionLock WorkoutStoreResult(
                    WorkoutStoreStatus.INVALID_OWNER,
                    null,
                )
            WorkoutStoreResult(WorkoutStoreStatus.OK, readOwnerSettingsInternal(owner))
        }

    fun readOwnerRuntimeState(ownerUserId: String): WorkoutStoreResult<WorkoutReminderRuntimeState?> =
        withExecutionLock {
            if (!isSchemaSupportedInternal()) {
                return@withExecutionLock WorkoutStoreResult(
                    WorkoutStoreStatus.UNSUPPORTED_SCHEMA,
                    null,
                )
            }
            val owner = WorkoutIdentifiers.normalizeOwnerUuid(ownerUserId)
                ?: return@withExecutionLock WorkoutStoreResult(
                    WorkoutStoreStatus.INVALID_OWNER,
                    null,
                )
            WorkoutStoreResult(WorkoutStoreStatus.OK, readOwnerRuntimeStateInternal(owner))
        }

    /**
     * Activates [ownerUserId] as the current authenticated owner while keeping
     * all dormant owners' persisted preferences intact.
     */
    fun activateOwner(ownerUserId: String): WorkoutStoreResult<WorkoutReminderActiveState> =
        withExecutionLock {
            if (!isSchemaSupportedInternal()) {
                return@withExecutionLock WorkoutStoreResult(
                    WorkoutStoreStatus.UNSUPPORTED_SCHEMA,
                    WorkoutReminderActiveState(
                        isSchemaSupported = false,
                        activeOwnerUserId = null,
                        settings = null,
                    ),
                )
            }
            val owner = WorkoutIdentifiers.normalizeOwnerUuid(ownerUserId)
                ?: return@withExecutionLock WorkoutStoreResult(
                    WorkoutStoreStatus.INVALID_OWNER,
                    WorkoutReminderActiveState(
                        isSchemaSupported = true,
                        activeOwnerUserId = null,
                        settings = null,
                    ),
                )
            val saved = storage.edit { editor ->
                editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
                editor.putString(KEY_ACTIVE_OWNER_USER_ID, owner)
            }
            if (!saved) {
                return@withExecutionLock WorkoutStoreResult(
                    WorkoutStoreStatus.WRITE_FAILED,
                    WorkoutReminderActiveState(
                        isSchemaSupported = true,
                        activeOwnerUserId = null,
                        settings = null,
                    ),
                )
            }
            WorkoutStoreResult(
                WorkoutStoreStatus.OK,
                WorkoutReminderActiveState(
                    isSchemaSupported = true,
                    activeOwnerUserId = owner,
                    settings = readOwnerSettingsInternal(owner),
                    runtimeState = readOwnerRuntimeStateInternal(owner),
                ),
            )
        }

    /**
     * Clears only the active owner marker on sign-out so dormant per-owner
     * workout preferences remain preserved for the next sign-in of that account.
     */
    fun signOut(): WorkoutStoreResult<Unit> = withExecutionLock {
        if (!isSchemaSupportedInternal()) {
            return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.UNSUPPORTED_SCHEMA,
                Unit,
            )
        }
        val saved = storage.edit { editor ->
            editor.remove(KEY_ACTIVE_OWNER_USER_ID)
        }
        if (!saved) {
            return@withExecutionLock WorkoutStoreResult(WorkoutStoreStatus.WRITE_FAILED, Unit)
        }
        WorkoutStoreResult(WorkoutStoreStatus.OK, Unit)
    }

    fun saveOwnerSettings(
        ownerUserId: String,
        settings: WorkoutReminderSettings,
    ): WorkoutStoreResult<WorkoutReminderSettings?> = withExecutionLock {
        if (!isSchemaSupportedInternal()) {
            return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.UNSUPPORTED_SCHEMA,
                null,
            )
        }
        val owner = WorkoutIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.INVALID_OWNER,
                null,
            )
        if (!settings.validate().isValid) {
            return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.INVALID_SETTINGS,
                null,
            )
        }
        val normalizedHistory =
            WorkoutEffectiveScheduleResolver.normalizeHistory(settings.scheduleHistory)
                ?: return@withExecutionLock WorkoutStoreResult(
                    WorkoutStoreStatus.INVALID_SETTINGS,
                    null,
                )
        val normalizedSettings = settings.copy(
            weekdays = settings.weekdays.toSortedSet().toSet(),
            scheduleHistory = normalizedHistory,
        )
        val saved = storage.edit { editor ->
            editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
            writeOwnerSettings(editor, owner, normalizedSettings)
        }
        if (!saved) {
            return@withExecutionLock WorkoutStoreResult(WorkoutStoreStatus.WRITE_FAILED, null)
        }
        WorkoutStoreResult(WorkoutStoreStatus.OK, normalizedSettings)
    }

    fun setMasterEnabled(
        ownerUserId: String,
        masterEnabled: Boolean,
    ): WorkoutStoreResult<WorkoutReminderSettings?> = withExecutionLock {
        if (!isSchemaSupportedInternal()) {
            return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.UNSUPPORTED_SCHEMA,
                null,
            )
        }
        val owner = WorkoutIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.INVALID_OWNER,
                null,
            )
        val current = readOwnerSettingsInternal(owner)
        val updated = if (current.masterEnabled == masterEnabled) {
            current
        } else {
            current.copy(
                masterEnabled = masterEnabled,
                scheduleRevision = current.scheduleRevision + 1L,
            )
        }
        val saved = storage.edit { editor ->
            editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
            writeOwnerSettings(editor, owner, updated)
        }
        if (!saved) {
            return@withExecutionLock WorkoutStoreResult(WorkoutStoreStatus.WRITE_FAILED, null)
        }
        WorkoutStoreResult(WorkoutStoreStatus.OK, updated)
    }

    fun updateWeekdays(
        ownerUserId: String,
        weekdays: Set<Int>,
        effectiveFromDateKey: String? = null,
    ): WorkoutStoreResult<WorkoutReminderSettings?> = withExecutionLock {
        if (!isSchemaSupportedInternal()) {
            return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.UNSUPPORTED_SCHEMA,
                null,
            )
        }
        val owner = WorkoutIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.INVALID_OWNER,
                null,
            )
        if (!weekdays.all(WorkoutIdentifiers::isValidIsoWeekday)) {
            return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.INVALID_SETTINGS,
                null,
            )
        }
        val normalizedDate = if (effectiveFromDateKey == null) {
            null
        } else {
            WorkoutIdentifiers.normalizeIsoDate(effectiveFromDateKey)
                ?: return@withExecutionLock WorkoutStoreResult(
                    WorkoutStoreStatus.INVALID_SETTINGS,
                    null,
                )
        }
        val current = readOwnerSettingsInternal(owner)
        val updated = current.withWeekdays(
            newWeekdays = weekdays,
            effectiveFromDateKey = normalizedDate,
            nextRevision = current.scheduleRevision + 1L,
        )
        val saved = storage.edit { editor ->
            editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
            writeOwnerSettings(editor, owner, updated)
        }
        if (!saved) {
            return@withExecutionLock WorkoutStoreResult(WorkoutStoreStatus.WRITE_FAILED, null)
        }
        WorkoutStoreResult(WorkoutStoreStatus.OK, updated)
    }

    fun updateCompletionSnapshot(
        ownerUserId: String,
        snapshot: WorkoutDailyCompletionSnapshot,
    ): WorkoutStoreResult<WorkoutDailyCompletionSnapshot?> = withExecutionLock {
        if (!isSchemaSupportedInternal()) {
            return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.UNSUPPORTED_SCHEMA,
                null,
            )
        }
        val owner = WorkoutIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.INVALID_OWNER,
                null,
            )
        if (!snapshot.isValid()) {
            return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.INVALID_SNAPSHOT,
                null,
            )
        }
        if (snapshot.ownerUserId != owner) {
            return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.OWNER_MISMATCH,
                null,
            )
        }
        val saved = storage.edit { editor ->
            editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
            editor.putString(completionOwnerKey(owner), snapshot.ownerUserId)
            editor.putString(completionDateKey(owner), snapshot.dateKey)
            editor.putBoolean(completionCompletedKey(owner), snapshot.completed)
            editor.putLong(completionCapturedAtKey(owner), snapshot.capturedAtEpochMs)
        }
        if (!saved) {
            return@withExecutionLock WorkoutStoreResult(WorkoutStoreStatus.WRITE_FAILED, null)
        }
        WorkoutStoreResult(WorkoutStoreStatus.OK, snapshot)
    }

    fun clearCompletionSnapshot(ownerUserId: String): WorkoutStoreResult<Unit> =
        withExecutionLock {
            if (!isSchemaSupportedInternal()) {
                return@withExecutionLock WorkoutStoreResult(
                    WorkoutStoreStatus.UNSUPPORTED_SCHEMA,
                    Unit,
                )
            }
            val owner = WorkoutIdentifiers.normalizeOwnerUuid(ownerUserId)
                ?: return@withExecutionLock WorkoutStoreResult(
                    WorkoutStoreStatus.INVALID_OWNER,
                    Unit,
                )
            val saved = storage.edit { editor ->
                editor.remove(completionOwnerKey(owner))
                editor.remove(completionDateKey(owner))
                editor.remove(completionCompletedKey(owner))
                editor.remove(completionCapturedAtKey(owner))
            }
            if (!saved) {
                return@withExecutionLock WorkoutStoreResult(WorkoutStoreStatus.WRITE_FAILED, Unit)
            }
            WorkoutStoreResult(WorkoutStoreStatus.OK, Unit)
        }

    fun saveDailySlots(
        ownerUserId: String,
        slots: WorkoutPersistedDailySlots,
    ): WorkoutStoreResult<WorkoutPersistedDailySlots?> = withExecutionLock {
        if (!isSchemaSupportedInternal()) {
            return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.UNSUPPORTED_SCHEMA,
                null,
            )
        }
        val owner = WorkoutIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.INVALID_OWNER,
                null,
            )
        if (!slots.isValid()) {
            return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.INVALID_SLOTS,
                null,
            )
        }
        val saved = storage.edit { editor ->
            editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
            editor.putString(slotsDateKey(owner), slots.dateKey)
            editor.putLong(slotsRevisionKey(owner), slots.scheduleRevision)
            editor.putString(slotsTimeZoneIdKey(owner), slots.timeZoneId)
            editor.putString(slotsConfigSignatureKey(owner), slots.configSignature)
            editor.putString(
                slotsEpochMsCsvKey(owner),
                WorkoutPersistedDailySlots.encodeSlotEpochMsCsv(slots.slotEpochMsList),
            )
        }
        if (!saved) {
            return@withExecutionLock WorkoutStoreResult(WorkoutStoreStatus.WRITE_FAILED, null)
        }
        WorkoutStoreResult(WorkoutStoreStatus.OK, slots)
    }

    fun clearDailySlots(ownerUserId: String): WorkoutStoreResult<Unit> = withExecutionLock {
        if (!isSchemaSupportedInternal()) {
            return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.UNSUPPORTED_SCHEMA,
                Unit,
            )
        }
        val owner = WorkoutIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.INVALID_OWNER,
                Unit,
            )
        val saved = storage.edit { editor ->
            editor.remove(slotsDateKey(owner))
            editor.remove(slotsRevisionKey(owner))
            editor.remove(slotsTimeZoneIdKey(owner))
            editor.remove(slotsConfigSignatureKey(owner))
            editor.remove(slotsEpochMsCsvKey(owner))
        }
        if (!saved) {
            return@withExecutionLock WorkoutStoreResult(WorkoutStoreStatus.WRITE_FAILED, Unit)
        }
        WorkoutStoreResult(WorkoutStoreStatus.OK, Unit)
    }

    fun updateRuntimeState(
        ownerUserId: String,
        nextPlannedTriggerEpochMs: Long?,
        lastScheduledRevision: Long?,
    ): WorkoutStoreResult<WorkoutReminderRuntimeState?> = withExecutionLock {
        if (!isSchemaSupportedInternal()) {
            return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.UNSUPPORTED_SCHEMA,
                null,
            )
        }
        val owner = WorkoutIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.INVALID_OWNER,
                null,
            )
        val saved = storage.edit { editor ->
            editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
            if (nextPlannedTriggerEpochMs != null && nextPlannedTriggerEpochMs > 0L) {
                editor.putLong(nextPlannedTriggerKey(owner), nextPlannedTriggerEpochMs)
            } else {
                editor.remove(nextPlannedTriggerKey(owner))
            }
            if (
                lastScheduledRevision != null &&
                lastScheduledRevision >= WorkoutReminderSettings.INITIAL_SCHEDULE_REVISION
            ) {
                editor.putLong(lastScheduledRevisionKey(owner), lastScheduledRevision)
            } else {
                editor.remove(lastScheduledRevisionKey(owner))
            }
        }
        if (!saved) {
            return@withExecutionLock WorkoutStoreResult(WorkoutStoreStatus.WRITE_FAILED, null)
        }
        WorkoutStoreResult(WorkoutStoreStatus.OK, readOwnerRuntimeStateInternal(owner))
    }

    fun recordSlotFired(
        ownerUserId: String,
        firedDateKey: String,
        firedSlotEpochMs: Long,
        nextPlannedTriggerEpochMs: Long?,
        lastScheduledRevision: Long?,
    ): WorkoutStoreResult<WorkoutReminderRuntimeState?> = withExecutionLock {
        if (!isSchemaSupportedInternal()) {
            return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.UNSUPPORTED_SCHEMA,
                null,
            )
        }
        val owner = WorkoutIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.INVALID_OWNER,
                null,
            )
        val normalizedDate = WorkoutIdentifiers.normalizeIsoDate(firedDateKey)
            ?: return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.INVALID_SLOTS,
                null,
            )
        if (firedSlotEpochMs <= 0L) {
            return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.INVALID_SLOTS,
                null,
            )
        }
        val saved = storage.edit { editor ->
            editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
            editor.putString(lastFiredDateKey(owner), normalizedDate)
            editor.putLong(lastFiredSlotKey(owner), firedSlotEpochMs)
            if (nextPlannedTriggerEpochMs != null && nextPlannedTriggerEpochMs > 0L) {
                editor.putLong(nextPlannedTriggerKey(owner), nextPlannedTriggerEpochMs)
            } else {
                editor.remove(nextPlannedTriggerKey(owner))
            }
            if (
                lastScheduledRevision != null &&
                lastScheduledRevision >= WorkoutReminderSettings.INITIAL_SCHEDULE_REVISION
            ) {
                editor.putLong(lastScheduledRevisionKey(owner), lastScheduledRevision)
            } else {
                editor.remove(lastScheduledRevisionKey(owner))
            }
        }
        if (!saved) {
            return@withExecutionLock WorkoutStoreResult(WorkoutStoreStatus.WRITE_FAILED, null)
        }
        WorkoutStoreResult(WorkoutStoreStatus.OK, readOwnerRuntimeStateInternal(owner))
    }

    /**
     * Clears persisted `lastFiredDateKey` and `lastFiredSlotEpochMs` for [ownerUserId]
     * only when the stored `lastFiredSlotEpochMs` is strictly greater than [thresholdEpochMs],
     * recovering cleanly from backward clock jumps without disturbing ordinary
     * duplicate suppression.
     */
    fun clearFutureLastFired(
        ownerUserId: String,
        thresholdEpochMs: Long,
    ): WorkoutStoreResult<Boolean> = withExecutionLock {
        if (!isSchemaSupportedInternal()) {
            return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.UNSUPPORTED_SCHEMA,
                false,
            )
        }
        val owner = WorkoutIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withExecutionLock WorkoutStoreResult(
                WorkoutStoreStatus.INVALID_OWNER,
                false,
            )
        val currentLastFired = storage.getLong(lastFiredSlotKey(owner))?.takeIf { it > 0L }
        if (currentLastFired == null || currentLastFired <= thresholdEpochMs) {
            return@withExecutionLock WorkoutStoreResult(WorkoutStoreStatus.OK, false)
        }
        val saved = storage.edit { editor ->
            editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
            editor.remove(lastFiredDateKey(owner))
            editor.remove(lastFiredSlotKey(owner))
        }
        if (!saved) {
            return@withExecutionLock WorkoutStoreResult(WorkoutStoreStatus.WRITE_FAILED, false)
        }
        WorkoutStoreResult(WorkoutStoreStatus.OK, true)
    }

    private fun isSchemaSupportedInternal(): Boolean {
        if (!storage.contains(KEY_SCHEMA_VERSION)) return true
        val storedVersion = storage.getInt(KEY_SCHEMA_VERSION) ?: return false
        return storedVersion == SCHEMA_VERSION
    }

    private fun writeOwnerSettings(
        editor: WorkoutPreferenceEditor,
        owner: String,
        settings: WorkoutReminderSettings,
    ) {
        editor.putBoolean(masterEnabledKey(owner), settings.masterEnabled)
        editor.putInt(startMinuteKey(owner), settings.startMinuteOfDay)
        editor.putInt(endMinuteKey(owner), settings.endMinuteOfDay)
        editor.putInt(remindersPerDayKey(owner), settings.remindersPerDay)
        editor.putInt(minSpacingKey(owner), settings.minSpacingMinutes)
        editor.putString(weekdaysKey(owner), WorkoutIdentifiers.encodeWeekdays(settings.weekdays))
        editor.putString(
            scheduleHistoryKey(owner),
            WorkoutEffectiveScheduleResolver.encodeHistory(settings.scheduleHistory),
        )
        editor.putLong(scheduleRevisionKey(owner), settings.scheduleRevision)
    }

    private fun readOwnerSettingsInternal(owner: String): WorkoutReminderSettings {
        val masterEnabled = storage.getBoolean(masterEnabledKey(owner))
            ?: WorkoutReminderSettings.DEFAULT_MASTER_ENABLED

        val rawStart = storage.getInt(startMinuteKey(owner))
        val rawEnd = storage.getInt(endMinuteKey(owner))
        val windowValid = rawStart != null &&
            rawEnd != null &&
            rawStart in WorkoutReminderSettings.MIN_MINUTE_OF_DAY..WorkoutReminderSettings.MAX_MINUTE_OF_DAY &&
            rawEnd in WorkoutReminderSettings.MIN_MINUTE_OF_DAY..WorkoutReminderSettings.MAX_MINUTE_OF_DAY &&
            rawStart < rawEnd
        val startMinute = if (windowValid) {
            rawStart!!
        } else {
            WorkoutReminderSettings.DEFAULT_START_MINUTE_OF_DAY
        }
        val endMinute = if (windowValid) {
            rawEnd!!
        } else {
            WorkoutReminderSettings.DEFAULT_END_MINUTE_OF_DAY
        }

        val rawSpacing = storage.getInt(minSpacingKey(owner))
        val minSpacing = rawSpacing?.takeIf {
            it in WorkoutReminderSettings.MIN_SPACING_LOWER_BOUND..WorkoutReminderSettings.MIN_SPACING_UPPER_BOUND
        } ?: WorkoutReminderSettings.DEFAULT_MIN_SPACING_MINUTES

        val effectiveMax = WorkoutReminderSettings.effectiveMaxRemindersForWindow(
            windowDurationMinutes = endMinute - startMinute,
            minSpacingMinutes = minSpacing,
        ).coerceAtLeast(WorkoutReminderSettings.MIN_REMINDERS_PER_DAY)

        val rawRemindersPerDay = storage.getInt(remindersPerDayKey(owner))
        val remindersPerDay = rawRemindersPerDay?.takeIf {
            it in WorkoutReminderSettings.MIN_REMINDERS_PER_DAY..WorkoutReminderSettings.MAX_REMINDERS_PER_DAY
        }?.coerceAtMost(effectiveMax)
            ?: WorkoutReminderSettings.DEFAULT_REMINDERS_PER_DAY.coerceAtMost(effectiveMax)

        val weekdays = WorkoutIdentifiers.decodeWeekdays(storage.getString(weekdaysKey(owner)))
            ?: emptySet()

        val scheduleHistory = WorkoutEffectiveScheduleResolver.decodeHistory(
            storage.getString(scheduleHistoryKey(owner)),
        ) ?: emptyList()

        val revision = storage.getLong(scheduleRevisionKey(owner))?.takeIf {
            it >= WorkoutReminderSettings.INITIAL_SCHEDULE_REVISION
        } ?: WorkoutReminderSettings.INITIAL_SCHEDULE_REVISION

        return WorkoutReminderSettings(
            masterEnabled = masterEnabled,
            startMinuteOfDay = startMinute,
            endMinuteOfDay = endMinute,
            remindersPerDay = remindersPerDay,
            minSpacingMinutes = minSpacing,
            weekdays = weekdays,
            scheduleHistory = scheduleHistory,
            scheduleRevision = revision,
        )
    }

    private fun readOwnerRuntimeStateInternal(owner: String): WorkoutReminderRuntimeState {
        val dailySlots = readDailySlotsInternal(owner)
        val completionSnapshot = readCompletionSnapshotInternal(owner)
        val lastFiredDate = WorkoutIdentifiers.normalizeIsoDate(storage.getString(lastFiredDateKey(owner)))
        val lastFiredSlot = storage.getLong(lastFiredSlotKey(owner))?.takeIf { it > 0L }
        val nextPlannedTrigger = storage.getLong(nextPlannedTriggerKey(owner))?.takeIf { it > 0L }
        val lastScheduledRev = storage.getLong(lastScheduledRevisionKey(owner))?.takeIf {
            it >= WorkoutReminderSettings.INITIAL_SCHEDULE_REVISION
        }
        return WorkoutReminderRuntimeState(
            dailySlots = dailySlots,
            completionSnapshot = completionSnapshot,
            lastFiredDateKey = lastFiredDate,
            lastFiredSlotEpochMs = lastFiredSlot,
            nextPlannedTriggerEpochMs = nextPlannedTrigger,
            lastScheduledRevision = lastScheduledRev,
        )
    }

    private fun readDailySlotsInternal(owner: String): WorkoutPersistedDailySlots? {
        val dateKey = WorkoutIdentifiers.normalizeIsoDate(storage.getString(slotsDateKey(owner)))
            ?: return null
        val revision = storage.getLong(slotsRevisionKey(owner))?.takeIf {
            it >= WorkoutReminderSettings.INITIAL_SCHEDULE_REVISION
        } ?: return null
        val timeZoneId = WorkoutIdentifiers.normalizeTimeZoneId(
            storage.getString(slotsTimeZoneIdKey(owner)),
        ) ?: return null
        val signature = storage.getString(slotsConfigSignatureKey(owner))?.takeIf {
            it.isNotBlank()
        } ?: return null
        val rawCsv = storage.getString(slotsEpochMsCsvKey(owner)) ?: return null
        val decodedSlots = WorkoutPersistedDailySlots.decodeSlotEpochMsCsv(rawCsv) ?: return null
        val slots = WorkoutPersistedDailySlots(
            dateKey = dateKey,
            scheduleRevision = revision,
            timeZoneId = timeZoneId,
            slotEpochMsList = decodedSlots,
            configSignature = signature,
        )
        return slots.takeIf { it.isValid() }
    }

    /**
     * Corrupt, incomplete, or owner-mismatched completion snapshots always
     * resolve to `null` (unknown) — never as proof of completion.
     */
    private fun readCompletionSnapshotInternal(owner: String): WorkoutDailyCompletionSnapshot? {
        val snapOwner = WorkoutIdentifiers.normalizeOwnerUuid(
            storage.getString(completionOwnerKey(owner)),
        ) ?: return null
        if (snapOwner != owner) return null
        val dateKey = WorkoutIdentifiers.normalizeIsoDate(
            storage.getString(completionDateKey(owner)),
        ) ?: return null
        val completed = storage.getBoolean(completionCompletedKey(owner)) ?: return null
        val capturedAt = storage.getLong(completionCapturedAtKey(owner))?.takeIf { it >= 0L }
            ?: return null
        return WorkoutDailyCompletionSnapshot(
            ownerUserId = snapOwner,
            dateKey = dateKey,
            completed = completed,
            capturedAtEpochMs = capturedAt,
        )
    }

    private fun ownerPrefix(owner: String): String = "owner_${owner}_"
    private fun masterEnabledKey(owner: String): String = "${ownerPrefix(owner)}master_enabled"
    private fun startMinuteKey(owner: String): String = "${ownerPrefix(owner)}start_minute_of_day"
    private fun endMinuteKey(owner: String): String = "${ownerPrefix(owner)}end_minute_of_day"
    private fun remindersPerDayKey(owner: String): String = "${ownerPrefix(owner)}reminders_per_day"
    private fun minSpacingKey(owner: String): String = "${ownerPrefix(owner)}min_spacing_minutes"
    private fun weekdaysKey(owner: String): String = "${ownerPrefix(owner)}weekdays"
    private fun scheduleHistoryKey(owner: String): String = "${ownerPrefix(owner)}schedule_history"
    private fun scheduleRevisionKey(owner: String): String = "${ownerPrefix(owner)}schedule_revision"

    private fun slotsDateKey(owner: String): String = "${ownerPrefix(owner)}slots_date_key"
    private fun slotsRevisionKey(owner: String): String = "${ownerPrefix(owner)}slots_revision"
    private fun slotsTimeZoneIdKey(owner: String): String = "${ownerPrefix(owner)}slots_time_zone_id"
    private fun slotsConfigSignatureKey(owner: String): String =
        "${ownerPrefix(owner)}slots_config_signature"
    private fun slotsEpochMsCsvKey(owner: String): String = "${ownerPrefix(owner)}slots_epoch_ms_csv"

    private fun completionOwnerKey(owner: String): String =
        "${ownerPrefix(owner)}completion_owner_user_id"
    private fun completionDateKey(owner: String): String = "${ownerPrefix(owner)}completion_date_key"
    private fun completionCompletedKey(owner: String): String =
        "${ownerPrefix(owner)}completion_completed"
    private fun completionCapturedAtKey(owner: String): String =
        "${ownerPrefix(owner)}completion_captured_at_epoch_ms"

    private fun lastFiredDateKey(owner: String): String = "${ownerPrefix(owner)}last_fired_date_key"
    private fun lastFiredSlotKey(owner: String): String =
        "${ownerPrefix(owner)}last_fired_slot_epoch_ms"
    private fun nextPlannedTriggerKey(owner: String): String =
        "${ownerPrefix(owner)}next_planned_trigger_epoch_ms"
    private fun lastScheduledRevisionKey(owner: String): String =
        "${ownerPrefix(owner)}last_scheduled_revision"

    companion object {
        const val PREFERENCES_NAME = "fittrack_workout_reminders"
        const val SCHEMA_VERSION = 1

        private const val KEY_SCHEMA_VERSION = "schema_version"
        private const val KEY_ACTIVE_OWNER_USER_ID = "active_owner_user_id"

        /**
         * Shared process-local lock coordinating reads and mutations across
         * future sync, receiver, and boot-restore entry points.
         */
        private val EXECUTION_LOCK = Any()

        internal fun <T> withExecutionLock(block: () -> T): T =
            synchronized(EXECUTION_LOCK) { block() }
    }
}
