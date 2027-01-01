package com.example.fittrack.motivation

import android.content.Context
import android.content.SharedPreferences

/**
 * Minimal persistence abstraction over Android [SharedPreferences] so
 * [MotivationalNotificationStore] can be tested deterministically on the JVM
 * without requiring an Android runtime or instrumentation harness.
 */
interface MotivationalPreferenceStorage {
    fun getAllKeys(): Set<String>
    fun contains(key: String): Boolean
    fun getInt(key: String): Int?
    fun getLong(key: String): Long?
    fun getBoolean(key: String): Boolean?
    fun getString(key: String): String?
    fun edit(block: (MotivationalPreferenceEditor) -> Unit): Boolean
}

interface MotivationalPreferenceEditor {
    fun putInt(key: String, value: Int)
    fun putLong(key: String, value: Long)
    fun putBoolean(key: String, value: Boolean)
    fun putString(key: String, value: String)
    fun remove(key: String)
    fun clear()
}

/**
 * Production [MotivationalPreferenceStorage] backed by credential-protected
 * `MODE_PRIVATE` Android [SharedPreferences].
 */
class SharedPreferencesMotivationalStorage(
    context: Context,
    private val preferencesName: String = MotivationalNotificationStore.PREFERENCES_NAME,
) : MotivationalPreferenceStorage {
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

    override fun edit(block: (MotivationalPreferenceEditor) -> Unit): Boolean = try {
        val prefs = prefsOrNull() ?: return false
        val editor = prefs.edit()
        block(
            object : MotivationalPreferenceEditor {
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

enum class MotivationalStoreStatus(val id: String) {
    OK("ok"),
    INVALID_OWNER("invalid_owner"),
    INVALID_SETTINGS("invalid_settings"),
    INVALID_SLOTS("invalid_slots"),
    INVALID_DELIVERY("invalid_delivery"),
    UNSUPPORTED_SCHEMA("unsupported_schema"),
    WRITE_FAILED("write_failed"),
}

data class MotivationalStoreResult<T>(
    val status: MotivationalStoreStatus,
    val value: T,
) {
    val succeeded: Boolean
        get() = status == MotivationalStoreStatus.OK
}

/**
 * Owner-scoped runtime scheduling state, daily randomized slots, and recent
 * motivational message delivery history.
 */
data class MotivationalNotificationRuntimeState(
    val dailySlots: MotivationalPersistedDailySlots? = null,
    val lastFiredDateKey: String? = null,
    val lastFiredSlotEpochMs: Long? = null,
    val nextPlannedTriggerEpochMs: Long? = null,
    val lastScheduledRevision: Long? = null,
    val recentMessageIds: List<String> = emptyList(),
    val lastDeliveredCategory: MotivationalCategory? = null,
    val lastDeliveredDateKey: String? = null,
)

/**
 * Active owner snapshot returned by [MotivationalNotificationStore.readActiveState].
 * When signed out or schema is unsupported, no dormant owner's settings or
 * message history are exposed.
 */
data class MotivationalNotificationActiveState(
    val isSchemaSupported: Boolean,
    val activeOwnerUserId: String?,
    val settings: MotivationalNotificationSettings?,
    val runtimeState: MotivationalNotificationRuntimeState = MotivationalNotificationRuntimeState(),
) {
    val hasActiveOwner: Boolean
        get() = activeOwnerUserId != null
}

/**
 * Thread-safe, owner-isolated persistence for Personalized Motivational Notifications.
 *
 * Uses dedicated preferences namespace [PREFERENCES_NAME] (`fittrack_motivational_notifications`)
 * with [SCHEMA_VERSION] = 1. Every owner's preferences, daily slots, runtime markers,
 * and motivational message delivery history live under `owner_<uuid>_*` keys.
 *
 * Lock ordering invariant: [EXECUTION_LOCK] is always acquired before [STORE_LOCK],
 * and [STORE_LOCK] is strictly a leaf lock that never invokes callbacks, alarm APIs,
 * notification APIs, or MethodChannel code.
 */
class MotivationalNotificationStore(
    private val storage: MotivationalPreferenceStorage,
) {
    fun readActiveState(): MotivationalNotificationActiveState = withStoreLock {
        if (!isSchemaSupportedLocked()) {
            return@withStoreLock MotivationalNotificationActiveState(
                isSchemaSupported = false,
                activeOwnerUserId = null,
                settings = null,
            )
        }
        val activeOwner = MotivationIdentifiers.normalizeOwnerUuid(
            storage.getString(KEY_ACTIVE_OWNER_USER_ID),
        ) ?: return@withStoreLock MotivationalNotificationActiveState(
            isSchemaSupported = true,
            activeOwnerUserId = null,
            settings = null,
        )
        MotivationalNotificationActiveState(
            isSchemaSupported = true,
            activeOwnerUserId = activeOwner,
            settings = readOwnerSettingsLocked(activeOwner),
            runtimeState = readOwnerRuntimeStateLocked(activeOwner),
        )
    }

    fun readOwnerSettings(
        ownerUserId: String,
    ): MotivationalStoreResult<MotivationalNotificationSettings?> = withStoreLock {
        if (!isSchemaSupportedLocked()) {
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.UNSUPPORTED_SCHEMA,
                null,
            )
        }
        val owner = MotivationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_OWNER,
                null,
            )
        MotivationalStoreResult(MotivationalStoreStatus.OK, readOwnerSettingsLocked(owner))
    }

    fun readOwnerRuntimeState(
        ownerUserId: String,
    ): MotivationalStoreResult<MotivationalNotificationRuntimeState?> = withStoreLock {
        if (!isSchemaSupportedLocked()) {
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.UNSUPPORTED_SCHEMA,
                null,
            )
        }
        val owner = MotivationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_OWNER,
                null,
            )
        MotivationalStoreResult(MotivationalStoreStatus.OK, readOwnerRuntimeStateLocked(owner))
    }

    /**
     * Activates [ownerUserId] as the current authenticated owner while preserving
     * all dormant owners' persisted preferences and message histories intact.
     */
    fun activateOwner(
        ownerUserId: String,
    ): MotivationalStoreResult<MotivationalNotificationActiveState> = withStoreLock {
        if (!isSchemaSupportedLocked()) {
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.UNSUPPORTED_SCHEMA,
                MotivationalNotificationActiveState(
                    isSchemaSupported = false,
                    activeOwnerUserId = null,
                    settings = null,
                ),
            )
        }
        val owner = MotivationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_OWNER,
                MotivationalNotificationActiveState(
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
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.WRITE_FAILED,
                MotivationalNotificationActiveState(
                    isSchemaSupported = true,
                    activeOwnerUserId = null,
                    settings = null,
                ),
            )
        }
        MotivationalStoreResult(
            MotivationalStoreStatus.OK,
            MotivationalNotificationActiveState(
                isSchemaSupported = true,
                activeOwnerUserId = owner,
                settings = readOwnerSettingsLocked(owner),
                runtimeState = readOwnerRuntimeStateLocked(owner),
            ),
        )
    }

    /**
     * Clears only the active owner marker on sign-out so dormant per-owner
     * settings and recent-message histories stay preserved for each user.
     */
    fun signOut(): MotivationalStoreResult<Unit> = withStoreLock {
        if (!isSchemaSupportedLocked()) {
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.UNSUPPORTED_SCHEMA,
                Unit,
            )
        }
        val saved = storage.edit { editor ->
            editor.remove(KEY_ACTIVE_OWNER_USER_ID)
        }
        if (!saved) {
            return@withStoreLock MotivationalStoreResult(MotivationalStoreStatus.WRITE_FAILED, Unit)
        }
        MotivationalStoreResult(MotivationalStoreStatus.OK, Unit)
    }

    fun saveOwnerSettings(
        ownerUserId: String,
        settings: MotivationalNotificationSettings,
    ): MotivationalStoreResult<MotivationalNotificationSettings?> = withStoreLock {
        if (!isSchemaSupportedLocked()) {
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.UNSUPPORTED_SCHEMA,
                null,
            )
        }
        val owner = MotivationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_OWNER,
                null,
            )
        if (!settings.validate().isValid) {
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_SETTINGS,
                null,
            )
        }
        val saved = storage.edit { editor ->
            editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
            writeOwnerSettings(editor, owner, settings)
        }
        if (!saved) {
            return@withStoreLock MotivationalStoreResult(MotivationalStoreStatus.WRITE_FAILED, null)
        }
        MotivationalStoreResult(MotivationalStoreStatus.OK, settings)
    }

    fun setEnabled(
        ownerUserId: String,
        enabled: Boolean,
    ): MotivationalStoreResult<MotivationalNotificationSettings?> = withStoreLock {
        if (!isSchemaSupportedLocked()) {
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.UNSUPPORTED_SCHEMA,
                null,
            )
        }
        val owner = MotivationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_OWNER,
                null,
            )
        val current = readOwnerSettingsLocked(owner)
        val updated = if (current.enabled == enabled) {
            current
        } else {
            current.copy(
                enabled = enabled,
                scheduleRevision = current.scheduleRevision + 1L,
            )
        }
        val saved = storage.edit { editor ->
            editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
            writeOwnerSettings(editor, owner, updated)
        }
        if (!saved) {
            return@withStoreLock MotivationalStoreResult(MotivationalStoreStatus.WRITE_FAILED, null)
        }
        MotivationalStoreResult(MotivationalStoreStatus.OK, updated)
    }

    fun saveDailySlots(
        ownerUserId: String,
        slots: MotivationalPersistedDailySlots,
    ): MotivationalStoreResult<MotivationalPersistedDailySlots?> = withStoreLock {
        if (!isSchemaSupportedLocked()) {
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.UNSUPPORTED_SCHEMA,
                null,
            )
        }
        val owner = MotivationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_OWNER,
                null,
            )
        if (!slots.isValid()) {
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_SLOTS,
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
                MotivationalPersistedDailySlots.encodeSlotEpochMsCsv(slots.slotEpochMsList),
            )
        }
        if (!saved) {
            return@withStoreLock MotivationalStoreResult(MotivationalStoreStatus.WRITE_FAILED, null)
        }
        MotivationalStoreResult(MotivationalStoreStatus.OK, slots)
    }

    fun clearDailySlots(ownerUserId: String): MotivationalStoreResult<Unit> = withStoreLock {
        if (!isSchemaSupportedLocked()) {
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.UNSUPPORTED_SCHEMA,
                Unit,
            )
        }
        val owner = MotivationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_OWNER,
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
            return@withStoreLock MotivationalStoreResult(MotivationalStoreStatus.WRITE_FAILED, Unit)
        }
        MotivationalStoreResult(MotivationalStoreStatus.OK, Unit)
    }

    fun updateRuntimeState(
        ownerUserId: String,
        nextPlannedTriggerEpochMs: Long?,
        lastScheduledRevision: Long?,
    ): MotivationalStoreResult<MotivationalNotificationRuntimeState?> = withStoreLock {
        if (!isSchemaSupportedLocked()) {
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.UNSUPPORTED_SCHEMA,
                null,
            )
        }
        val owner = MotivationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_OWNER,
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
                lastScheduledRevision >= MotivationalNotificationSettings.INITIAL_SCHEDULE_REVISION
            ) {
                editor.putLong(lastScheduledRevisionKey(owner), lastScheduledRevision)
            } else {
                editor.remove(lastScheduledRevisionKey(owner))
            }
        }
        if (!saved) {
            return@withStoreLock MotivationalStoreResult(MotivationalStoreStatus.WRITE_FAILED, null)
        }
        MotivationalStoreResult(MotivationalStoreStatus.OK, readOwnerRuntimeStateLocked(owner))
    }

    /**
     * Atomically records a confirmed slot firing alongside the delivered motivational
     * message ID and category for [ownerUserId], while updating the next planned trigger.
     */
    fun recordSlotDelivered(
        ownerUserId: String,
        firedDateKey: String,
        firedSlotEpochMs: Long,
        deliveredMessageId: String,
        deliveredCategory: MotivationalCategory,
        nextPlannedTriggerEpochMs: Long?,
        lastScheduledRevision: Long?,
    ): MotivationalStoreResult<MotivationalNotificationRuntimeState?> = withStoreLock {
        if (!isSchemaSupportedLocked()) {
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.UNSUPPORTED_SCHEMA,
                null,
            )
        }
        val owner = MotivationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_OWNER,
                null,
            )
        val normalizedDate = MotivationIdentifiers.normalizeIsoDate(firedDateKey)
            ?: return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_DELIVERY,
                null,
            )
        if (firedSlotEpochMs <= 0L) {
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_DELIVERY,
                null,
            )
        }
        val message = MotivationalMessageCatalog.byId(deliveredMessageId)
            ?: return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_DELIVERY,
                null,
            )
        if (message.category != deliveredCategory) {
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_DELIVERY,
                null,
            )
        }

        val existingHistory = MotivationalMessageCatalog.decodeRecentHistory(
            storage.getString(recentMessageIdsKey(owner)),
        )
        val updatedHistory = MotivationalMessageCatalog.sanitizeRecentHistory(
            existingHistory + message.id,
        )

        val saved = storage.edit { editor ->
            editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
            editor.putString(lastFiredDateKey(owner), normalizedDate)
            editor.putLong(lastFiredSlotKey(owner), firedSlotEpochMs)
            editor.putString(
                recentMessageIdsKey(owner),
                MotivationalMessageCatalog.encodeRecentHistory(updatedHistory),
            )
            editor.putString(lastDeliveredCategoryKey(owner), deliveredCategory.id)
            editor.putString(lastDeliveredDateKey(owner), normalizedDate)
            if (nextPlannedTriggerEpochMs != null && nextPlannedTriggerEpochMs > 0L) {
                editor.putLong(nextPlannedTriggerKey(owner), nextPlannedTriggerEpochMs)
            } else {
                editor.remove(nextPlannedTriggerKey(owner))
            }
            if (
                lastScheduledRevision != null &&
                lastScheduledRevision >= MotivationalNotificationSettings.INITIAL_SCHEDULE_REVISION
            ) {
                editor.putLong(lastScheduledRevisionKey(owner), lastScheduledRevision)
            } else {
                editor.remove(lastScheduledRevisionKey(owner))
            }
        }
        if (!saved) {
            return@withStoreLock MotivationalStoreResult(MotivationalStoreStatus.WRITE_FAILED, null)
        }
        MotivationalStoreResult(MotivationalStoreStatus.OK, readOwnerRuntimeStateLocked(owner))
    }

    /**
     * Clears persisted `lastFiredDateKey` and `lastFiredSlotEpochMs` for [ownerUserId]
     * only when stored `lastFiredSlotEpochMs > thresholdEpochMs`, allowing clean recovery
     * after backward clock adjustments without disturbing normal duplicate suppression.
     */
    fun clearFutureLastFired(
        ownerUserId: String,
        thresholdEpochMs: Long,
    ): MotivationalStoreResult<Boolean> = withStoreLock {
        if (!isSchemaSupportedLocked()) {
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.UNSUPPORTED_SCHEMA,
                false,
            )
        }
        val owner = MotivationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_OWNER,
                false,
            )
        val currentLastFired = storage.getLong(lastFiredSlotKey(owner))?.takeIf { it > 0L }
        if (currentLastFired == null || currentLastFired <= thresholdEpochMs) {
            return@withStoreLock MotivationalStoreResult(MotivationalStoreStatus.OK, false)
        }
        val saved = storage.edit { editor ->
            editor.putInt(KEY_SCHEMA_VERSION, SCHEMA_VERSION)
            editor.remove(lastFiredDateKey(owner))
            editor.remove(lastFiredSlotKey(owner))
        }
        if (!saved) {
            return@withStoreLock MotivationalStoreResult(MotivationalStoreStatus.WRITE_FAILED, false)
        }
        MotivationalStoreResult(MotivationalStoreStatus.OK, true)
    }

    /**
     * Deletes all persisted motivational notification preferences and history for [ownerUserId]
     * without affecting any other owner's data.
     */
    fun clearOwner(ownerUserId: String): MotivationalStoreResult<Unit> = withStoreLock {
        if (!isSchemaSupportedLocked()) {
            return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.UNSUPPORTED_SCHEMA,
                Unit,
            )
        }
        val owner = MotivationIdentifiers.normalizeOwnerUuid(ownerUserId)
            ?: return@withStoreLock MotivationalStoreResult(
                MotivationalStoreStatus.INVALID_OWNER,
                Unit,
            )
        val prefix = ownerPrefix(owner)
        val keysToRemove = storage.getAllKeys().filter { it.startsWith(prefix) }
        val activeOwner = MotivationIdentifiers.normalizeOwnerUuid(
            storage.getString(KEY_ACTIVE_OWNER_USER_ID),
        )
        val saved = storage.edit { editor ->
            for (key in keysToRemove) {
                editor.remove(key)
            }
            if (activeOwner == owner) {
                editor.remove(KEY_ACTIVE_OWNER_USER_ID)
            }
        }
        if (!saved) {
            return@withStoreLock MotivationalStoreResult(MotivationalStoreStatus.WRITE_FAILED, Unit)
        }
        MotivationalStoreResult(MotivationalStoreStatus.OK, Unit)
    }

    private fun isSchemaSupportedLocked(): Boolean {
        if (!storage.contains(KEY_SCHEMA_VERSION)) return true
        val storedVersion = storage.getInt(KEY_SCHEMA_VERSION) ?: return false
        return storedVersion == SCHEMA_VERSION
    }

    private fun writeOwnerSettings(
        editor: MotivationalPreferenceEditor,
        owner: String,
        settings: MotivationalNotificationSettings,
    ) {
        editor.putBoolean(enabledKey(owner), settings.enabled)
        editor.putInt(startMinuteKey(owner), settings.startMinuteOfDay)
        editor.putInt(endMinuteKey(owner), settings.endMinuteOfDay)
        editor.putInt(notificationsPerDayKey(owner), settings.notificationsPerDay)
        editor.putInt(minSpacingKey(owner), settings.minSpacingMinutes)
        editor.putLong(scheduleRevisionKey(owner), settings.scheduleRevision)
    }

    /**
     * Reads and safely normalizes persisted settings for [owner] in memory without
     * rewriting storage keys during reads.
     */
    private fun readOwnerSettingsLocked(owner: String): MotivationalNotificationSettings {
        val enabled = storage.getBoolean(enabledKey(owner))
            ?: MotivationalNotificationSettings.DEFAULT_ENABLED

        val rawStart = storage.getInt(startMinuteKey(owner))
        val rawEnd = storage.getInt(endMinuteKey(owner))
        val windowValid = rawStart != null &&
            rawEnd != null &&
            rawStart in MotivationalNotificationSettings.MIN_MINUTE_OF_DAY..MotivationalNotificationSettings.MAX_MINUTE_OF_DAY &&
            rawEnd in MotivationalNotificationSettings.MIN_MINUTE_OF_DAY..MotivationalNotificationSettings.MAX_MINUTE_OF_DAY &&
            rawStart < rawEnd
        val startMinute = if (windowValid) {
            rawStart!!
        } else {
            MotivationalNotificationSettings.DEFAULT_START_MINUTE_OF_DAY
        }
        val endMinute = if (windowValid) {
            rawEnd!!
        } else {
            MotivationalNotificationSettings.DEFAULT_END_MINUTE_OF_DAY
        }

        val rawSpacing = storage.getInt(minSpacingKey(owner))
        val minSpacing = rawSpacing?.takeIf {
            it in MotivationalNotificationSettings.MIN_SPACING_LOWER_BOUND..MotivationalNotificationSettings.MIN_SPACING_UPPER_BOUND
        } ?: MotivationalNotificationSettings.DEFAULT_MIN_SPACING_MINUTES

        val effectiveMax = MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(
            windowDurationMinutes = endMinute - startMinute,
            minSpacingMinutes = minSpacing,
        ).coerceAtLeast(MotivationalNotificationSettings.MIN_NOTIFICATIONS_PER_DAY)

        val rawPerDay = storage.getInt(notificationsPerDayKey(owner))
        val notificationsPerDay = rawPerDay?.takeIf {
            it in MotivationalNotificationSettings.MIN_NOTIFICATIONS_PER_DAY..MotivationalNotificationSettings.MAX_NOTIFICATIONS_PER_DAY
        }?.coerceAtMost(effectiveMax)
            ?: MotivationalNotificationSettings.DEFAULT_NOTIFICATIONS_PER_DAY.coerceAtMost(effectiveMax)

        val revision = storage.getLong(scheduleRevisionKey(owner))?.takeIf {
            it >= MotivationalNotificationSettings.INITIAL_SCHEDULE_REVISION
        } ?: MotivationalNotificationSettings.INITIAL_SCHEDULE_REVISION

        return MotivationalNotificationSettings(
            enabled = enabled,
            startMinuteOfDay = startMinute,
            endMinuteOfDay = endMinute,
            notificationsPerDay = notificationsPerDay,
            minSpacingMinutes = minSpacing,
            scheduleRevision = revision,
        )
    }

    private fun readOwnerRuntimeStateLocked(owner: String): MotivationalNotificationRuntimeState {
        val dailySlots = readDailySlotsLocked(owner)
        val lastFiredDate = MotivationIdentifiers.normalizeIsoDate(storage.getString(lastFiredDateKey(owner)))
        val lastFiredSlot = storage.getLong(lastFiredSlotKey(owner))?.takeIf { it > 0L }
        val nextPlannedTrigger = storage.getLong(nextPlannedTriggerKey(owner))?.takeIf { it > 0L }
        val lastScheduledRev = storage.getLong(lastScheduledRevisionKey(owner))?.takeIf {
            it >= MotivationalNotificationSettings.INITIAL_SCHEDULE_REVISION
        }
        val recentMessageIds = MotivationalMessageCatalog.decodeRecentHistory(
            storage.getString(recentMessageIdsKey(owner)),
        )
        val lastDeliveredCategory = MotivationalCategory.fromId(
            storage.getString(lastDeliveredCategoryKey(owner)),
        )
        val lastDeliveredDateKey = MotivationIdentifiers.normalizeIsoDate(
            storage.getString(lastDeliveredDateKey(owner)),
        )
        return MotivationalNotificationRuntimeState(
            dailySlots = dailySlots,
            lastFiredDateKey = lastFiredDate,
            lastFiredSlotEpochMs = lastFiredSlot,
            nextPlannedTriggerEpochMs = nextPlannedTrigger,
            lastScheduledRevision = lastScheduledRev,
            recentMessageIds = recentMessageIds,
            lastDeliveredCategory = lastDeliveredCategory,
            lastDeliveredDateKey = lastDeliveredDateKey,
        )
    }

    private fun readDailySlotsLocked(owner: String): MotivationalPersistedDailySlots? {
        val dateKey = MotivationIdentifiers.normalizeIsoDate(storage.getString(slotsDateKey(owner)))
            ?: return null
        val revision = storage.getLong(slotsRevisionKey(owner))?.takeIf {
            it >= MotivationalNotificationSettings.INITIAL_SCHEDULE_REVISION
        } ?: return null
        val timeZoneId = MotivationIdentifiers.normalizeTimeZoneId(
            storage.getString(slotsTimeZoneIdKey(owner)),
        ) ?: return null
        val signature = storage.getString(slotsConfigSignatureKey(owner))?.takeIf {
            it.isNotBlank()
        } ?: return null
        val rawCsv = storage.getString(slotsEpochMsCsvKey(owner)) ?: return null
        val decodedSlots = MotivationalPersistedDailySlots.decodeSlotEpochMsCsv(rawCsv) ?: return null
        val slots = MotivationalPersistedDailySlots(
            dateKey = dateKey,
            scheduleRevision = revision,
            timeZoneId = timeZoneId,
            slotEpochMsList = decodedSlots,
            configSignature = signature,
        )
        return slots.takeIf { it.isValid() }
    }

    private fun ownerPrefix(owner: String): String = "owner_${owner}_"
    private fun enabledKey(owner: String): String = "${ownerPrefix(owner)}enabled"
    private fun startMinuteKey(owner: String): String = "${ownerPrefix(owner)}start_minute_of_day"
    private fun endMinuteKey(owner: String): String = "${ownerPrefix(owner)}end_minute_of_day"
    private fun notificationsPerDayKey(owner: String): String =
        "${ownerPrefix(owner)}notifications_per_day"
    private fun minSpacingKey(owner: String): String = "${ownerPrefix(owner)}min_spacing_minutes"
    private fun scheduleRevisionKey(owner: String): String =
        "${ownerPrefix(owner)}schedule_revision"

    private fun slotsDateKey(owner: String): String = "${ownerPrefix(owner)}slots_date_key"
    private fun slotsRevisionKey(owner: String): String = "${ownerPrefix(owner)}slots_revision"
    private fun slotsTimeZoneIdKey(owner: String): String = "${ownerPrefix(owner)}slots_time_zone_id"
    private fun slotsConfigSignatureKey(owner: String): String =
        "${ownerPrefix(owner)}slots_config_signature"
    private fun slotsEpochMsCsvKey(owner: String): String =
        "${ownerPrefix(owner)}slots_epoch_ms_csv"

    private fun lastFiredDateKey(owner: String): String =
        "${ownerPrefix(owner)}last_fired_date_key"
    private fun lastFiredSlotKey(owner: String): String =
        "${ownerPrefix(owner)}last_fired_slot_epoch_ms"
    private fun nextPlannedTriggerKey(owner: String): String =
        "${ownerPrefix(owner)}next_planned_trigger_epoch_ms"
    private fun lastScheduledRevisionKey(owner: String): String =
        "${ownerPrefix(owner)}last_scheduled_revision"

    private fun recentMessageIdsKey(owner: String): String =
        "${ownerPrefix(owner)}recent_message_ids"
    private fun lastDeliveredCategoryKey(owner: String): String =
        "${ownerPrefix(owner)}last_delivered_category"
    private fun lastDeliveredDateKey(owner: String): String =
        "${ownerPrefix(owner)}last_delivered_date_key"

    companion object {
        const val PREFERENCES_NAME = MotivationIdentifiers.PREFERENCES_NAME
        const val SCHEMA_VERSION = 1

        private const val KEY_SCHEMA_VERSION = "schema_version"
        private const val KEY_ACTIVE_OWNER_USER_ID = "active_owner_user_id"

        // Lock ordering invariant: EXECUTION_LOCK must always be acquired before STORE_LOCK.
        // STORE_LOCK is strictly a leaf lock and never calls external components.
        private val EXECUTION_LOCK = Any()
        private val STORE_LOCK = Any()

        internal fun <T> withExecutionLock(block: () -> T): T = synchronized(EXECUTION_LOCK) {
            block()
        }

        private fun <T> withStoreLock(block: () -> T): T =
            withExecutionLock {
                synchronized(STORE_LOCK) {
                    block()
                }
            }
    }
}
