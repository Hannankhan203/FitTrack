package com.example.fittrack.nutrition

import android.content.Context
import android.content.SharedPreferences

/**
 * Minimal persistence abstraction over Android [SharedPreferences] so
 * [NutritionReminderStore] can be tested deterministically on the JVM without
 * requiring an Android runtime or instrumentation harness.
 */
interface NutritionPreferenceStorage {
    fun getAllKeys(): Set<String>
    fun contains(key: String): Boolean
    fun getInt(key: String): Int?
    fun getLong(key: String): Long?
    fun getBoolean(key: String): Boolean?
    fun getString(key: String): String?
    fun edit(block: (NutritionPreferenceEditor) -> Unit): Boolean
}

interface NutritionPreferenceEditor {
    fun putInt(key: String, value: Int)
    fun putLong(key: String, value: Long)
    fun putBoolean(key: String, value: Boolean)
    fun putString(key: String, value: String)
    fun remove(key: String)
    fun clear()
}

/**
 * Production [NutritionPreferenceStorage] backed by credential-protected
 * `MODE_PRIVATE` Android [SharedPreferences].
 */
class SharedPreferencesNutritionStorage(
    context: Context,
    private val preferencesName: String = NutritionReminderStore.PREFERENCES_NAME,
) : NutritionPreferenceStorage {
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

    override fun edit(block: (NutritionPreferenceEditor) -> Unit): Boolean = try {
        val prefs = prefsOrNull() ?: return false
        val editor = prefs.edit()
        block(
            object : NutritionPreferenceEditor {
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

enum class NutritionStoreStatus(val id: String) {
    OK("ok"),
    INVALID_OWNER("invalid_owner"),
    OWNER_MISMATCH("owner_mismatch"),
    INVALID_SETTINGS("invalid_settings"),
    UNSUPPORTED_SCHEMA("unsupported_schema"),
    WRITE_FAILED("write_failed"),
}

data class NutritionStoreResult<T>(
    val status: NutritionStoreStatus,
    val value: T,
) {
    val succeeded: Boolean
        get() = status == NutritionStoreStatus.OK
}

/**
 * Per-meal duplicate-delivery and scheduling runtime state persisted per owner.
 */
data class NutritionMealRuntimeState(
    val lastFiredDateKey: String? = null,
    val lastFiredSlotEpochMs: Long? = null,
    val nextPlannedTriggerEpochMs: Long? = null,
    val lastScheduledRevision: Long? = null,
)

/**
 * Snapshot of the currently active owner's nutrition reminder configuration and
 * per-meal runtime tracking state.
 */
data class NutritionReminderActiveState(
    val isSchemaSupported: Boolean,
    val activeOwnerUserId: String?,
    val settings: NutritionReminderSettings?,
    val mealRuntimeStates: Map<NutritionMealType, NutritionMealRuntimeState> = emptyMap(),
) {
    val hasActiveOwner: Boolean
        get() = activeOwnerUserId != null

    fun runtimeStateFor(meal: NutritionMealType): NutritionMealRuntimeState =
        mealRuntimeStates[meal] ?: NutritionMealRuntimeState()
}

/**
 * Dedicated local, owner-isolated [SharedPreferences] store for FitTrack
 * Nutrition Meal Reminders (`fittrack_nutrition_reminders`).
 *
 * Guarantees:
 * - Strict lowercase UUID owner scoping so separate accounts on the same device
 *   never overwrite or leak each other's preferences.
 * - Master switch updates never erase or modify individual meal enabled states
 *   or configured reminder times.
 * - Single-meal updates never affect the other three meals.
 * - Synchronized via [EXECUTION_LOCK] mirroring `HydrationReminderStore`.
 * - Never accesses Supabase, auth tokens, or network APIs.
 */
class NutritionReminderStore(
    private val storage: NutritionPreferenceStorage,
) {
    constructor(context: Context) : this(
        storage = SharedPreferencesNutritionStorage(context.applicationContext),
    )

    fun readActiveState(): NutritionReminderActiveState = synchronized(EXECUTION_LOCK) {
        readActiveStateLocked()
    }

    fun readOwnerSettings(ownerUserId: String): NutritionStoreResult<NutritionReminderSettings?> =
        synchronized(EXECUTION_LOCK) {
            if (!isSchemaSupportedLocked()) {
                return@synchronized NutritionStoreResult(
                    status = NutritionStoreStatus.UNSUPPORTED_SCHEMA,
                    value = null,
                )
            }
            val normalizedOwner = NutritionIdentifiers.normalizeOwnerUuid(ownerUserId)
                ?: return@synchronized NutritionStoreResult(
                    status = NutritionStoreStatus.INVALID_OWNER,
                    value = null,
                )
            NutritionStoreResult(
                status = NutritionStoreStatus.OK,
                value = readOwnerSettingsLocked(normalizedOwner),
            )
        }

    fun readMealRuntimeState(
        ownerUserId: String,
        meal: NutritionMealType,
    ): NutritionMealRuntimeState = synchronized(EXECUTION_LOCK) {
        val normalizedOwner = NutritionIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@synchronized NutritionMealRuntimeState()
        readMealRuntimeStateLocked(normalizedOwner, meal)
    }

    /**
     * Marks [ownerUserId] as the active owner without erasing or altering any
     * other owner's saved meal preferences.
     */
    fun activateOwner(ownerUserId: String): NutritionStoreResult<NutritionReminderActiveState> =
        synchronized(EXECUTION_LOCK) {
            if (!isSchemaSupportedLocked()) {
                return@synchronized NutritionStoreResult(
                    status = NutritionStoreStatus.UNSUPPORTED_SCHEMA,
                    value = readActiveStateLocked(),
                )
            }
            val normalizedOwner = NutritionIdentifiers.normalizeOwnerUuid(ownerUserId)
                ?: return@synchronized NutritionStoreResult(
                    status = NutritionStoreStatus.INVALID_OWNER,
                    value = readActiveStateLocked(),
                )

            val saved = storage.edit { editor ->
                ensureSchemaVersionWritten(editor)
                editor.putString(KEY_ACTIVE_OWNER_USER_ID, normalizedOwner)
            }
            if (!saved) {
                return@synchronized NutritionStoreResult(
                    status = NutritionStoreStatus.WRITE_FAILED,
                    value = readActiveStateLocked(),
                )
            }
            NutritionStoreResult(
                status = NutritionStoreStatus.OK,
                value = readActiveStateLocked(),
            )
        }

    /**
     * Clears only the active owner marker on sign-out while preserving every
     * account's saved preferences for future sign-ins.
     */
    fun signOut(): NutritionStoreResult<NutritionReminderActiveState> =
        synchronized(EXECUTION_LOCK) {
            val saved = storage.edit { editor ->
                editor.remove(KEY_ACTIVE_OWNER_USER_ID)
            }
            val status = if (saved) NutritionStoreStatus.OK else NutritionStoreStatus.WRITE_FAILED
            NutritionStoreResult(status = status, value = readActiveStateLocked())
        }

    /**
     * Saves the complete validated [NutritionReminderSettings] record for
     * [ownerUserId], bumping `scheduleRevision` atomically.
     */
    fun saveOwnerSettings(
        ownerUserId: String,
        settings: NutritionReminderSettings,
        clearFiredTrackingFor: Set<NutritionMealType> = emptySet(),
    ): NutritionStoreResult<NutritionReminderSettings?> = synchronized(EXECUTION_LOCK) {
        if (!isSchemaSupportedLocked()) {
            return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.UNSUPPORTED_SCHEMA,
                value = null,
            )
        }
        val normalizedOwner = NutritionIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.INVALID_OWNER,
                value = null,
            )
        val activeOwner = readActiveOwnerLocked()
        if (activeOwner != null && activeOwner != normalizedOwner) {
            return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.OWNER_MISMATCH,
                value = null,
            )
        }

        val existing = readOwnerSettingsLocked(normalizedOwner)
        val nextRevision = maxOf(
            existing.scheduleRevision + 1L,
            settings.scheduleRevision,
            NutritionReminderSettings.INITIAL_SCHEDULE_REVISION,
        )
        val validation = NutritionReminderSettings.validate(
            masterEnabled = settings.masterEnabled,
            breakfastEnabled = settings.breakfast.enabled,
            breakfastMinuteOfDay = settings.breakfast.minuteOfDay,
            lunchEnabled = settings.lunch.enabled,
            lunchMinuteOfDay = settings.lunch.minuteOfDay,
            dinnerEnabled = settings.dinner.enabled,
            dinnerMinuteOfDay = settings.dinner.minuteOfDay,
            snacksEnabled = settings.snacks.enabled,
            snacksMinuteOfDay = settings.snacks.minuteOfDay,
            scheduleRevision = nextRevision,
        )
        if (validation !is NutritionSettingsValidationResult.Valid) {
            return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.INVALID_SETTINGS,
                value = null,
            )
        }
        val toPersist = validation.settings

        val written = storage.edit { editor ->
            ensureSchemaVersionWritten(editor)
            editor.putString(KEY_ACTIVE_OWNER_USER_ID, normalizedOwner)
            editor.putBoolean(ownerKey(normalizedOwner, SUFFIX_MASTER_ENABLED), toPersist.masterEnabled)
            editor.putLong(ownerKey(normalizedOwner, SUFFIX_SCHEDULE_REVISION), toPersist.scheduleRevision)
            for (config in toPersist.allMealConfigs()) {
                editor.putBoolean(mealKey(normalizedOwner, config.meal, SUFFIX_ENABLED), config.enabled)
                editor.putInt(mealKey(normalizedOwner, config.meal, SUFFIX_MINUTE_OF_DAY), config.minuteOfDay)
            }
            for (meal in clearFiredTrackingFor) {
                editor.remove(mealKey(normalizedOwner, meal, SUFFIX_LAST_FIRED_DATE_KEY))
                editor.remove(mealKey(normalizedOwner, meal, SUFFIX_LAST_FIRED_SLOT_EPOCH_MS))
            }
        }
        if (!written) {
            return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.WRITE_FAILED,
                value = null,
            )
        }
        NutritionStoreResult(status = NutritionStoreStatus.OK, value = toPersist)
    }

    /**
     * Updates only the master enabled switch for [ownerUserId] without touching
     * any individual meal's enabled flag or configured reminder time.
     */
    fun setMasterEnabled(
        ownerUserId: String,
        masterEnabled: Boolean,
    ): NutritionStoreResult<NutritionReminderSettings?> = synchronized(EXECUTION_LOCK) {
        if (!isSchemaSupportedLocked()) {
            return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.UNSUPPORTED_SCHEMA,
                value = null,
            )
        }
        val normalizedOwner = NutritionIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.INVALID_OWNER,
                value = null,
            )
        val activeOwner = readActiveOwnerLocked()
        if (activeOwner != null && activeOwner != normalizedOwner) {
            return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.OWNER_MISMATCH,
                value = null,
            )
        }

        val current = readOwnerSettingsLocked(normalizedOwner)
        val updated = current.copy(
            masterEnabled = masterEnabled,
            scheduleRevision = current.scheduleRevision + 1L,
        )
        val written = storage.edit { editor ->
            ensureSchemaVersionWritten(editor)
            editor.putString(KEY_ACTIVE_OWNER_USER_ID, normalizedOwner)
            editor.putBoolean(ownerKey(normalizedOwner, SUFFIX_MASTER_ENABLED), updated.masterEnabled)
            editor.putLong(ownerKey(normalizedOwner, SUFFIX_SCHEDULE_REVISION), updated.scheduleRevision)
        }
        if (!written) {
            return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.WRITE_FAILED,
                value = null,
            )
        }
        NutritionStoreResult(status = NutritionStoreStatus.OK, value = updated)
    }

    /**
     * Updates a single meal's enabled flag and/or reminder time for [ownerUserId]
     * without modifying the master switch or the other three meals.
     */
    fun updateMealConfig(
        ownerUserId: String,
        meal: NutritionMealType,
        enabled: Boolean,
        minuteOfDay: Int,
        clearFiredTracking: Boolean = false,
    ): NutritionStoreResult<NutritionReminderSettings?> = synchronized(EXECUTION_LOCK) {
        if (!isSchemaSupportedLocked()) {
            return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.UNSUPPORTED_SCHEMA,
                value = null,
            )
        }
        val normalizedOwner = NutritionIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.INVALID_OWNER,
                value = null,
            )
        val activeOwner = readActiveOwnerLocked()
        if (activeOwner != null && activeOwner != normalizedOwner) {
            return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.OWNER_MISMATCH,
                value = null,
            )
        }
        val mealValidation = NutritionReminderSettings.validateMealConfig(
            meal = meal,
            enabled = enabled,
            minuteOfDay = minuteOfDay,
        )
        if (mealValidation !is NutritionMealConfigValidationResult.Valid) {
            return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.INVALID_SETTINGS,
                value = null,
            )
        }

        val current = readOwnerSettingsLocked(normalizedOwner)
        val updated = current
            .withMealConfig(mealValidation.config)
            .copy(scheduleRevision = current.scheduleRevision + 1L)

        val written = storage.edit { editor ->
            ensureSchemaVersionWritten(editor)
            editor.putString(KEY_ACTIVE_OWNER_USER_ID, normalizedOwner)
            editor.putBoolean(mealKey(normalizedOwner, meal, SUFFIX_ENABLED), mealValidation.config.enabled)
            editor.putInt(mealKey(normalizedOwner, meal, SUFFIX_MINUTE_OF_DAY), mealValidation.config.minuteOfDay)
            editor.putLong(ownerKey(normalizedOwner, SUFFIX_SCHEDULE_REVISION), updated.scheduleRevision)
            if (clearFiredTracking) {
                editor.remove(mealKey(normalizedOwner, meal, SUFFIX_LAST_FIRED_DATE_KEY))
                editor.remove(mealKey(normalizedOwner, meal, SUFFIX_LAST_FIRED_SLOT_EPOCH_MS))
            }
        }
        if (!written) {
            return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.WRITE_FAILED,
                value = null,
            )
        }
        NutritionStoreResult(status = NutritionStoreStatus.OK, value = updated)
    }

    /**
     * Persists scheduling and duplicate-delivery runtime state for a single meal.
     */
    fun updateMealRuntimeState(
        ownerUserId: String,
        meal: NutritionMealType,
        lastFiredDateKey: String? = null,
        clearLastFiredDateKey: Boolean = false,
        lastFiredSlotEpochMs: Long? = null,
        clearLastFiredSlotEpochMs: Boolean = false,
        nextPlannedTriggerEpochMs: Long? = null,
        clearNextPlannedTrigger: Boolean = false,
        lastScheduledRevision: Long? = null,
        clearLastScheduledRevision: Boolean = false,
    ): NutritionStoreResult<NutritionReminderActiveState> = synchronized(EXECUTION_LOCK) {
        if (!isSchemaSupportedLocked()) {
            return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.UNSUPPORTED_SCHEMA,
                value = readActiveStateLocked(),
            )
        }
        val normalizedOwner = NutritionIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.INVALID_OWNER,
                value = readActiveStateLocked(),
            )
        val activeOwner = readActiveOwnerLocked()
        if (activeOwner != normalizedOwner) {
            return@synchronized NutritionStoreResult(
                status = NutritionStoreStatus.OWNER_MISMATCH,
                value = readActiveStateLocked(),
            )
        }

        val normalizedDate = if (lastFiredDateKey != null && !clearLastFiredDateKey) {
            NutritionIdentifiers.normalizeIsoDate(lastFiredDateKey)
                ?: return@synchronized NutritionStoreResult(
                    status = NutritionStoreStatus.INVALID_SETTINGS,
                    value = readActiveStateLocked(),
                )
        } else {
            null
        }

        val written = storage.edit { editor ->
            when {
                clearLastFiredDateKey -> editor.remove(mealKey(normalizedOwner, meal, SUFFIX_LAST_FIRED_DATE_KEY))
                normalizedDate != null -> editor.putString(mealKey(normalizedOwner, meal, SUFFIX_LAST_FIRED_DATE_KEY), normalizedDate)
            }
            when {
                clearLastFiredSlotEpochMs -> editor.remove(mealKey(normalizedOwner, meal, SUFFIX_LAST_FIRED_SLOT_EPOCH_MS))
                lastFiredSlotEpochMs != null && lastFiredSlotEpochMs > 0L ->
                    editor.putLong(mealKey(normalizedOwner, meal, SUFFIX_LAST_FIRED_SLOT_EPOCH_MS), lastFiredSlotEpochMs)
            }
            when {
                clearNextPlannedTrigger -> editor.remove(mealKey(normalizedOwner, meal, SUFFIX_NEXT_PLANNED_TRIGGER_EPOCH_MS))
                nextPlannedTriggerEpochMs != null && nextPlannedTriggerEpochMs > 0L ->
                    editor.putLong(mealKey(normalizedOwner, meal, SUFFIX_NEXT_PLANNED_TRIGGER_EPOCH_MS), nextPlannedTriggerEpochMs)
            }
            when {
                clearLastScheduledRevision -> editor.remove(mealKey(normalizedOwner, meal, SUFFIX_LAST_SCHEDULED_REVISION))
                lastScheduledRevision != null && lastScheduledRevision >= NutritionReminderSettings.INITIAL_SCHEDULE_REVISION ->
                    editor.putLong(mealKey(normalizedOwner, meal, SUFFIX_LAST_SCHEDULED_REVISION), lastScheduledRevision)
            }
        }
        val status = if (written) NutritionStoreStatus.OK else NutritionStoreStatus.WRITE_FAILED
        NutritionStoreResult(status = status, value = readActiveStateLocked())
    }

    /**
     * Convenience helper for recording a delivered meal notification to prevent
     * duplicate same-day delivery.
     */
    fun recordMealFired(
        ownerUserId: String,
        meal: NutritionMealType,
        firedDateKey: String,
        firedSlotEpochMs: Long,
    ): NutritionStoreResult<NutritionReminderActiveState> = updateMealRuntimeState(
        ownerUserId = ownerUserId,
        meal = meal,
        lastFiredDateKey = firedDateKey,
        lastFiredSlotEpochMs = firedSlotEpochMs,
    )

    private fun readActiveStateLocked(): NutritionReminderActiveState {
        if (!isSchemaSupportedLocked()) {
            return NutritionReminderActiveState(
                isSchemaSupported = false,
                activeOwnerUserId = null,
                settings = null,
                mealRuntimeStates = emptyMap(),
            )
        }
        val ownerId = readActiveOwnerLocked()
            ?: return NutritionReminderActiveState(
                isSchemaSupported = true,
                activeOwnerUserId = null,
                settings = null,
                mealRuntimeStates = emptyMap(),
            )
        val settings = readOwnerSettingsLocked(ownerId)
        val runtimeStates = linkedMapOf<NutritionMealType, NutritionMealRuntimeState>()
        for (meal in NutritionMealType.entries) {
            runtimeStates[meal] = readMealRuntimeStateLocked(ownerId, meal)
        }
        return NutritionReminderActiveState(
            isSchemaSupported = true,
            activeOwnerUserId = ownerId,
            settings = settings,
            mealRuntimeStates = runtimeStates,
        )
    }

    private fun isSchemaSupportedLocked(): Boolean {
        if (!storage.contains(KEY_SCHEMA_VERSION)) {
            return true
        }
        val version = storage.getInt(KEY_SCHEMA_VERSION) ?: return false
        return version == SCHEMA_VERSION
    }

    private fun readActiveOwnerLocked(): String? =
        NutritionIdentifiers.normalizeOwnerUuid(storage.getString(KEY_ACTIVE_OWNER_USER_ID))

    /**
     * Reads and validates an owner's saved settings. Any malformed or
     * out-of-window field safely falls back to its approved default without
     * crashing or discarding valid fields for the other meals.
     */
    private fun readOwnerSettingsLocked(ownerUserId: String): NutritionReminderSettings {
        val defaults = NutritionReminderSettings.defaults()
        val masterEnabled = storage.getBoolean(ownerKey(ownerUserId, SUFFIX_MASTER_ENABLED))
            ?: defaults.masterEnabled
        val rawRevision = storage.getLong(ownerKey(ownerUserId, SUFFIX_SCHEDULE_REVISION))
        val revision = rawRevision?.takeIf {
            it >= NutritionReminderSettings.INITIAL_SCHEDULE_REVISION
        } ?: defaults.scheduleRevision

        val mealConfigs = linkedMapOf<NutritionMealType, NutritionMealReminderConfig>()
        for (meal in NutritionMealType.entries) {
            val enabled = storage.getBoolean(mealKey(ownerUserId, meal, SUFFIX_ENABLED))
                ?: NutritionReminderSettings.DEFAULT_MEAL_ENABLED
            val rawMinute = storage.getInt(mealKey(ownerUserId, meal, SUFFIX_MINUTE_OF_DAY))
            val safeMinute = rawMinute?.takeIf { meal.isValidMinute(it) }
                ?: meal.defaultMinuteOfDay
            mealConfigs[meal] = NutritionMealReminderConfig(
                meal = meal,
                enabled = enabled,
                minuteOfDay = safeMinute,
            )
        }

        return NutritionReminderSettings(
            masterEnabled = masterEnabled,
            breakfast = mealConfigs.getValue(NutritionMealType.BREAKFAST),
            lunch = mealConfigs.getValue(NutritionMealType.LUNCH),
            dinner = mealConfigs.getValue(NutritionMealType.DINNER),
            snacks = mealConfigs.getValue(NutritionMealType.SNACKS),
            scheduleRevision = revision,
        )
    }

    private fun readMealRuntimeStateLocked(
        ownerUserId: String,
        meal: NutritionMealType,
    ): NutritionMealRuntimeState {
        val rawDate = storage.getString(mealKey(ownerUserId, meal, SUFFIX_LAST_FIRED_DATE_KEY))
        val safeDate = NutritionIdentifiers.normalizeIsoDate(rawDate)
        val lastFiredSlot = storage.getLong(mealKey(ownerUserId, meal, SUFFIX_LAST_FIRED_SLOT_EPOCH_MS))
            ?.takeIf { it > 0L }
        val nextPlanned = storage.getLong(mealKey(ownerUserId, meal, SUFFIX_NEXT_PLANNED_TRIGGER_EPOCH_MS))
            ?.takeIf { it > 0L }
        val lastRevision = storage.getLong(mealKey(ownerUserId, meal, SUFFIX_LAST_SCHEDULED_REVISION))
            ?.takeIf { it >= NutritionReminderSettings.INITIAL_SCHEDULE_REVISION }
        return NutritionMealRuntimeState(
            lastFiredDateKey = safeDate,
            lastFiredSlotEpochMs = lastFiredSlot,
            nextPlannedTriggerEpochMs = nextPlanned,
            lastScheduledRevision = lastRevision,
        )
    }

    private fun ensureSchemaVersionWritten(editor: NutritionPreferenceEditor) {
        if (!storage.contains(KEY_SCHEMA_VERSION)) {
            editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
        }
    }

    companion object {
        private val EXECUTION_LOCK = Any()

        /**
         * Shared process-local synchronization lock serializing store reads/writes,
         * scheduler syncs, and future alarm receiver execution in Prompt 3.
         */
        internal fun <T> withExecutionLock(block: () -> T): T = synchronized(EXECUTION_LOCK) {
            block()
        }

        const val PREFERENCES_NAME = "fittrack_nutrition_reminders"
        const val SCHEMA_VERSION = 1

        const val KEY_SCHEMA_VERSION = "schema_version"
        const val KEY_ACTIVE_OWNER_USER_ID = "active_owner_user_id"

        const val SUFFIX_MASTER_ENABLED = "master_enabled"
        const val SUFFIX_SCHEDULE_REVISION = "schedule_revision"
        const val SUFFIX_ENABLED = "enabled"
        const val SUFFIX_MINUTE_OF_DAY = "minute_of_day"
        const val SUFFIX_LAST_FIRED_DATE_KEY = "last_fired_date_key"
        const val SUFFIX_LAST_FIRED_SLOT_EPOCH_MS = "last_fired_slot_epoch_ms"
        const val SUFFIX_NEXT_PLANNED_TRIGGER_EPOCH_MS = "next_planned_trigger_epoch_ms"
        const val SUFFIX_LAST_SCHEDULED_REVISION = "last_scheduled_revision"

        fun ownerKey(ownerUserId: String, suffix: String): String =
            "owner_${ownerUserId}_$suffix"

        fun mealKey(ownerUserId: String, meal: NutritionMealType, suffix: String): String =
            "owner_${ownerUserId}_${meal.id}_$suffix"
    }
}
