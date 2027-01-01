package com.example.fittrack.motivation

import java.util.Locale
import java.util.TimeZone

/**
 * Isolated identifier namespace and strict input validation / formatting helpers
 * for Personalized Motivational Notifications (`45xxx` / `35xxx` series).
 *
 * Completely independent from Steps (`41xxx` / `31xxx`), Hydration (`42xxx` / `32xxx`),
 * Nutrition (`43xxx` / `33xxx`), and Workouts (`44xxx` / `34xxx`). Uses only JDK APIs
 * compatible across all supported Android API levels.
 */
object MotivationIdentifiers {
    const val CHANNEL_ID = "fittrack_motivational_notifications"
    const val NOTIFICATION_ID = 45001
    const val NOTIFICATION_GROUP_KEY = "fittrack_motivation"

    const val CONTENT_INTENT_REQUEST_CODE = 45002
    const val ALARM_INTENT_REQUEST_CODE = 45003
    const val ALT_ALARM_INTENT_REQUEST_CODE = 45004
    const val REQUEST_CODE_POST_NOTIFICATIONS = 35043

    const val METHOD_CHANNEL_NAME = "com.example.fittrack/motivational_notification"
    const val PREFERENCES_NAME = "fittrack_motivational_notifications"

    private val UUID_REGEX =
        Regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
    private val ISO_DATE_REGEX = Regex("^(\\d{4})-(\\d{2})-(\\d{2})$")
    private val GMT_OFFSET_REGEX = Regex("^GMT[+-](?:0\\d|1\\d|2[0-3]):[0-5]\\d$")
    private val VALID_TIME_ZONE_IDS: Set<String> = TimeZone.getAvailableIDs().toSet()

    private val DAYS_IN_MONTH = intArrayOf(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)

    fun normalizeOwnerUuid(raw: String?): String? {
        val normalized = raw?.trim()?.lowercase(Locale.ROOT) ?: return null
        return normalized.takeIf { UUID_REGEX.matches(it) }
    }

    fun normalizeIsoDate(raw: String?): String? {
        val trimmed = raw?.trim() ?: return null
        val match = ISO_DATE_REGEX.matchEntire(trimmed) ?: return null
        val year = match.groupValues[1].toIntOrNull() ?: return null
        val month = match.groupValues[2].toIntOrNull() ?: return null
        val day = match.groupValues[3].toIntOrNull() ?: return null
        if (year < 1 || month !in 1..12) return null
        val maxDay = if (month == 2 && isLeapYear(year)) 29 else DAYS_IN_MONTH[month - 1]
        if (day !in 1..maxDay) return null
        return formatLocalDate(year, month, day)
    }

    fun normalizeTimeZoneId(raw: String?): String? {
        val trimmed = raw?.trim() ?: return null
        if (trimmed.isEmpty()) return null
        return if (trimmed in VALID_TIME_ZONE_IDS || GMT_OFFSET_REGEX.matches(trimmed)) {
            trimmed
        } else {
            null
        }
    }

    fun formatLocalDate(year: Int, month: Int, day: Int): String =
        String.format(Locale.ROOT, "%04d-%02d-%02d", year, month, day)

    fun formatMinuteOfDay(minuteOfDay: Int): String {
        val clamped = minuteOfDay.coerceIn(
            MotivationalNotificationSettings.MIN_MINUTE_OF_DAY,
            MotivationalNotificationSettings.MAX_MINUTE_OF_DAY,
        )
        return String.format(Locale.ROOT, "%02d:%02d", clamped / 60, clamped % 60)
    }

    private fun isLeapYear(year: Int): Boolean =
        (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
}

enum class MotivationalSettingsValidationError(val id: String) {
    INVALID_TIME_WINDOW("invalid_time_window"),
    INVALID_NOTIFICATIONS_PER_DAY("invalid_notifications_per_day"),
    INVALID_MIN_SPACING("invalid_min_spacing"),
    INVALID_SCHEDULE_REVISION("invalid_schedule_revision"),
}

data class MotivationalSettingsValidationResult(
    val errors: List<MotivationalSettingsValidationError>,
) {
    val isValid: Boolean
        get() = errors.isEmpty()
}

/**
 * Validated per-owner configuration for Personalized Motivational Notifications.
 *
 * Keeps start and end strictly within the same local calendar day and constrains
 * daily notification frequency dynamically against the configured time window and
 * minimum spacing interval.
 */
data class MotivationalNotificationSettings(
    val enabled: Boolean = DEFAULT_ENABLED,
    val startMinuteOfDay: Int = DEFAULT_START_MINUTE_OF_DAY,
    val endMinuteOfDay: Int = DEFAULT_END_MINUTE_OF_DAY,
    val notificationsPerDay: Int = DEFAULT_NOTIFICATIONS_PER_DAY,
    val minSpacingMinutes: Int = DEFAULT_MIN_SPACING_MINUTES,
    val scheduleRevision: Long = INITIAL_SCHEDULE_REVISION,
) {
    val hasValidTimeWindow: Boolean
        get() = startMinuteOfDay in MIN_MINUTE_OF_DAY..MAX_MINUTE_OF_DAY &&
            endMinuteOfDay in MIN_MINUTE_OF_DAY..MAX_MINUTE_OF_DAY &&
            startMinuteOfDay < endMinuteOfDay

    val hasValidMinSpacing: Boolean
        get() = minSpacingMinutes in MIN_SPACING_LOWER_BOUND..MIN_SPACING_UPPER_BOUND

    val windowDurationMinutes: Int
        get() = if (hasValidTimeWindow) endMinuteOfDay - startMinuteOfDay else 0

    fun maxPossibleSlots(): Int =
        if (!hasValidTimeWindow || !hasValidMinSpacing) {
            0
        } else {
            maxSlotsForWindow(windowDurationMinutes, minSpacingMinutes)
        }

    fun effectiveMaxNotificationsPerDay(): Int =
        if (!hasValidTimeWindow || !hasValidMinSpacing) {
            0
        } else {
            effectiveMaxNotificationsForWindow(windowDurationMinutes, minSpacingMinutes)
        }

    fun effectiveNotificationsPerDay(): Int {
        val max = effectiveMaxNotificationsPerDay()
        if (max < MIN_NOTIFICATIONS_PER_DAY) return 0
        return notificationsPerDay.coerceIn(MIN_NOTIFICATIONS_PER_DAY, max)
    }

    fun validate(): MotivationalSettingsValidationResult {
        val errors = ArrayList<MotivationalSettingsValidationError>()
        if (!hasValidTimeWindow) {
            errors.add(MotivationalSettingsValidationError.INVALID_TIME_WINDOW)
        }
        val effectiveMax = if (hasValidTimeWindow && hasValidMinSpacing) {
            effectiveMaxNotificationsForWindow(
                windowDurationMinutes = endMinuteOfDay - startMinuteOfDay,
                minSpacingMinutes = minSpacingMinutes,
            )
        } else {
            MAX_NOTIFICATIONS_PER_DAY
        }
        if (notificationsPerDay !in MIN_NOTIFICATIONS_PER_DAY..effectiveMax) {
            errors.add(MotivationalSettingsValidationError.INVALID_NOTIFICATIONS_PER_DAY)
        }
        if (!hasValidMinSpacing) {
            errors.add(MotivationalSettingsValidationError.INVALID_MIN_SPACING)
        }
        if (scheduleRevision < INITIAL_SCHEDULE_REVISION) {
            errors.add(MotivationalSettingsValidationError.INVALID_SCHEDULE_REVISION)
        }
        return MotivationalSettingsValidationResult(errors)
    }

    /**
     * Canonical configuration signature binding persisted daily randomized slots
     * to a specific local date, timezone, window, frequency, spacing, and revision.
     */
    fun effectiveConfigSignature(dateKey: String, timeZoneId: String): String = buildString {
        append("d=").append(dateKey)
        append("|tz=").append(timeZoneId)
        append("|s=").append(startMinuteOfDay)
        append("|e=").append(endMinuteOfDay)
        append("|n=").append(notificationsPerDay)
        append("|sp=").append(minSpacingMinutes)
        append("|r=").append(scheduleRevision)
    }

    companion object {
        const val DEFAULT_ENABLED = false
        const val DEFAULT_START_MINUTE_OF_DAY = 9 * 60 // 09:00
        const val DEFAULT_END_MINUTE_OF_DAY = 20 * 60 // 20:00
        const val DEFAULT_NOTIFICATIONS_PER_DAY = 3
        const val DEFAULT_MIN_SPACING_MINUTES = 90

        const val MIN_MINUTE_OF_DAY = 0
        const val MAX_MINUTE_OF_DAY = 1439 // 23:59
        const val MIN_NOTIFICATIONS_PER_DAY = 1
        const val MAX_NOTIFICATIONS_PER_DAY = 12
        const val MIN_SPACING_LOWER_BOUND = 15
        const val MIN_SPACING_UPPER_BOUND = 720
        const val INITIAL_SCHEDULE_REVISION = 1L

        fun defaults(
            enabled: Boolean = DEFAULT_ENABLED,
            scheduleRevision: Long = INITIAL_SCHEDULE_REVISION,
        ): MotivationalNotificationSettings = MotivationalNotificationSettings(
            enabled = enabled,
            scheduleRevision = scheduleRevision.coerceAtLeast(INITIAL_SCHEDULE_REVISION),
        )

        fun maxSlotsForWindow(windowDurationMinutes: Int, minSpacingMinutes: Int): Int {
            if (windowDurationMinutes <= 0 || minSpacingMinutes <= 0) return 0
            return (windowDurationMinutes / minSpacingMinutes) + 1
        }

        fun effectiveMaxNotificationsForWindow(
            windowDurationMinutes: Int,
            minSpacingMinutes: Int,
        ): Int {
            if (windowDurationMinutes <= 0 || minSpacingMinutes <= 0) return 0
            return minOf(
                MAX_NOTIFICATIONS_PER_DAY,
                maxSlotsForWindow(windowDurationMinutes, minSpacingMinutes),
            )
        }
    }
}

/**
 * Persisted randomized daily notification slots bound to a local calendar date,
 * schedule revision, timezone ID, and configuration signature so repeated planning,
 * syncs, or restarts never re-roll the day's remaining schedule.
 */
data class MotivationalPersistedDailySlots(
    val dateKey: String,
    val scheduleRevision: Long,
    val timeZoneId: String,
    val slotEpochMsList: List<Long>,
    val configSignature: String,
) {
    fun isValid(): Boolean {
        if (MotivationIdentifiers.normalizeIsoDate(dateKey) != dateKey) return false
        if (scheduleRevision < MotivationalNotificationSettings.INITIAL_SCHEDULE_REVISION) return false
        if (MotivationIdentifiers.normalizeTimeZoneId(timeZoneId) != timeZoneId) return false
        if (configSignature.isBlank()) return false
        var prev = 0L
        for (slot in slotEpochMsList) {
            if (slot <= 0L || slot <= prev) return false
            prev = slot
        }
        return true
    }

    fun matches(
        dateKey: String,
        scheduleRevision: Long,
        timeZoneId: String,
        configSignature: String,
    ): Boolean =
        isValid() &&
            this.dateKey == dateKey &&
            this.scheduleRevision == scheduleRevision &&
            this.timeZoneId == timeZoneId &&
            this.configSignature == configSignature

    companion object {
        fun encodeSlotEpochMsCsv(slots: List<Long>): String =
            slots.joinToString(",")

        fun decodeSlotEpochMsCsv(raw: String?): List<Long>? {
            val value = raw ?: return null
            val trimmed = value.trim()
            if (trimmed.isEmpty()) return emptyList()
            val parsed = ArrayList<Long>()
            var prev = 0L
            for (token in trimmed.split(',')) {
                val epochMs = token.trim().toLongOrNull() ?: return null
                if (epochMs <= 0L || epochMs <= prev) return null
                prev = epochMs
                parsed.add(epochMs)
            }
            return parsed
        }
    }
}
