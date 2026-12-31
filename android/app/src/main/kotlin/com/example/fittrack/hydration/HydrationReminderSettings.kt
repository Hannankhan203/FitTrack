package com.example.fittrack.hydration

import java.util.Locale

/**
 * Supported hydration reminder interval presets (in minutes).
 *
 * Kept extensible via an explicit discrete preset set rather than accepting
 * arbitrary unvalidated minute values.
 */
enum class HydrationReminderIntervalPreset(
    val minutes: Int,
    val label: String,
    val isDiagnosticOnly: Boolean = false,
) {
    EVERY_30_MINUTES(30, "Every 30 minutes"),
    EVERY_60_MINUTES(60, "Every 1 hour"),
    EVERY_120_MINUTES(120, "Every 2 hours"),
    EVERY_180_MINUTES(180, "Every 3 hours"),

    /**
     * TEMPORARY DIAGNOSTIC MODE:
     * Five-minute interval strictly for real-device hydration alarm and
     * notification reliability verification without waiting 30 minutes.
     *
     * Android schedules inexact alarms (`setAndAllowWhileIdle` / `set`); five-
     * minute delivery cannot be guaranteed under Doze or battery restrictions.
     * Remove this entry to disable diagnostic mode cleanly.
     */
    EVERY_5_MINUTES_DIAGNOSTIC(5, "5 minutes (Diagnostic Only)", isDiagnosticOnly = true);

    companion object {
        val PRODUCTION_ENTRIES: List<HydrationReminderIntervalPreset> =
            entries.filter { !it.isDiagnosticOnly }

        val PRODUCTION_MINUTES: Set<Int> =
            PRODUCTION_ENTRIES.map { it.minutes }.toSet()

        val SUPPORTED_MINUTES: Set<Int> = entries.map { it.minutes }.toSet()

        fun fromMinutes(minutes: Int?): HydrationReminderIntervalPreset? =
            if (minutes == null) null else entries.firstOrNull { it.minutes == minutes }

        fun isSupported(minutes: Int): Boolean = minutes in SUPPORTED_MINUTES
    }
}

/**
 * Supported quick-snooze durations (in minutes) for hydration reminders.
 */
enum class HydrationSnoozeDuration(
    val minutes: Int,
    val actionLabel: String,
) {
    MINUTES_15(15, "Snooze 15m"),
    MINUTES_30(30, "Snooze 30m"),
    MINUTES_60(60, "Snooze 1h");

    val durationMs: Long
        get() = minutes.toLong() * 60_000L

    companion object {
        val SUPPORTED_MINUTES: Set<Int> = entries.map { it.minutes }.toSet()

        fun fromMinutes(minutes: Int?): HydrationSnoozeDuration? =
            if (minutes == null) null else entries.firstOrNull { it.minutes == minutes }
    }
}

/**
 * Validation failure codes for [HydrationReminderSettings].
 */
enum class HydrationSettingsValidationError(val id: String) {
    INVALID_START_MINUTE("invalid_start_minute"),
    INVALID_END_MINUTE("invalid_end_minute"),
    EQUAL_START_AND_END("equal_start_and_end"),
    UNSUPPORTED_INTERVAL("unsupported_interval"),
    INVALID_SCHEDULE_REVISION("invalid_schedule_revision"),
}

sealed class HydrationSettingsValidationResult {
    data class Valid(val settings: HydrationReminderSettings) : HydrationSettingsValidationResult()

    data class Invalid(
        val error: HydrationSettingsValidationError,
        val message: String,
    ) : HydrationSettingsValidationResult()
}

/**
 * Validated per-owner hydration reminder configuration.
 *
 * Intentionally does NOT assume or embed a default daily hydration target;
 * goals remain explicitly user-configured elsewhere in FitTrack.
 */
data class HydrationReminderSettings(
    val enabled: Boolean = DEFAULT_ENABLED,
    val startMinuteOfDay: Int = DEFAULT_START_MINUTE_OF_DAY,
    val endMinuteOfDay: Int = DEFAULT_END_MINUTE_OF_DAY,
    val intervalMinutes: Int = DEFAULT_INTERVAL_MINUTES,
    val pauseWhenDailyGoalReached: Boolean = DEFAULT_PAUSE_WHEN_DAILY_GOAL_REACHED,
    val scheduleRevision: Long = INITIAL_SCHEDULE_REVISION,
) {
    init {
        require(startMinuteOfDay in MIN_MINUTE_OF_DAY..MAX_MINUTE_OF_DAY) {
            "startMinuteOfDay must be in $MIN_MINUTE_OF_DAY..$MAX_MINUTE_OF_DAY (was $startMinuteOfDay)."
        }
        require(endMinuteOfDay in MIN_MINUTE_OF_DAY..MAX_MINUTE_OF_DAY) {
            "endMinuteOfDay must be in $MIN_MINUTE_OF_DAY..$MAX_MINUTE_OF_DAY (was $endMinuteOfDay)."
        }
        require(startMinuteOfDay != endMinuteOfDay) {
            "startMinuteOfDay and endMinuteOfDay must not be equal ($startMinuteOfDay)."
        }
        require(HydrationReminderIntervalPreset.isSupported(intervalMinutes)) {
            "Unsupported intervalMinutes: $intervalMinutes. Supported: ${HydrationReminderIntervalPreset.SUPPORTED_MINUTES}."
        }
        require(scheduleRevision >= INITIAL_SCHEDULE_REVISION) {
            "scheduleRevision must be >= $INITIAL_SCHEDULE_REVISION (was $scheduleRevision)."
        }
    }

    val crossesMidnight: Boolean
        get() = startMinuteOfDay > endMinuteOfDay

    val windowDurationMinutes: Int
        get() = if (!crossesMidnight) {
            endMinuteOfDay - startMinuteOfDay
        } else {
            (MINUTES_PER_DAY - startMinuteOfDay) + endMinuteOfDay
        }

    val intervalPreset: HydrationReminderIntervalPreset
        get() = HydrationReminderIntervalPreset.fromMinutes(intervalMinutes)
            ?: error("Validated intervalMinutes must map to a preset: $intervalMinutes")

    fun nextRevision(): HydrationReminderSettings =
        copy(scheduleRevision = scheduleRevision + 1L)

    companion object {
        const val MIN_MINUTE_OF_DAY = 0
        const val MAX_MINUTE_OF_DAY = 1439
        const val MINUTES_PER_DAY = 1440

        const val DEFAULT_ENABLED = false
        const val DEFAULT_START_MINUTE_OF_DAY = 8 * 60 // 08:00
        const val DEFAULT_END_MINUTE_OF_DAY = 21 * 60 // 21:00
        const val DEFAULT_INTERVAL_MINUTES = 60
        const val DEFAULT_PAUSE_WHEN_DAILY_GOAL_REACHED = true
        const val INITIAL_SCHEDULE_REVISION = 1L

        fun defaults(
            enabled: Boolean = DEFAULT_ENABLED,
            scheduleRevision: Long = INITIAL_SCHEDULE_REVISION,
        ): HydrationReminderSettings = HydrationReminderSettings(
            enabled = enabled,
            startMinuteOfDay = DEFAULT_START_MINUTE_OF_DAY,
            endMinuteOfDay = DEFAULT_END_MINUTE_OF_DAY,
            intervalMinutes = DEFAULT_INTERVAL_MINUTES,
            pauseWhenDailyGoalReached = DEFAULT_PAUSE_WHEN_DAILY_GOAL_REACHED,
            scheduleRevision = scheduleRevision,
        )

        fun validate(
            enabled: Boolean = DEFAULT_ENABLED,
            startMinuteOfDay: Int,
            endMinuteOfDay: Int,
            intervalMinutes: Int,
            pauseWhenDailyGoalReached: Boolean = DEFAULT_PAUSE_WHEN_DAILY_GOAL_REACHED,
            scheduleRevision: Long = INITIAL_SCHEDULE_REVISION,
        ): HydrationSettingsValidationResult {
            if (startMinuteOfDay !in MIN_MINUTE_OF_DAY..MAX_MINUTE_OF_DAY) {
                return HydrationSettingsValidationResult.Invalid(
                    error = HydrationSettingsValidationError.INVALID_START_MINUTE,
                    message = "Start time must be between 00:00 and 23:59.",
                )
            }
            if (endMinuteOfDay !in MIN_MINUTE_OF_DAY..MAX_MINUTE_OF_DAY) {
                return HydrationSettingsValidationResult.Invalid(
                    error = HydrationSettingsValidationError.INVALID_END_MINUTE,
                    message = "End time must be between 00:00 and 23:59.",
                )
            }
            if (startMinuteOfDay == endMinuteOfDay) {
                return HydrationSettingsValidationResult.Invalid(
                    error = HydrationSettingsValidationError.EQUAL_START_AND_END,
                    message = "Start time and end time must be different.",
                )
            }
            if (!HydrationReminderIntervalPreset.isSupported(intervalMinutes)) {
                return HydrationSettingsValidationResult.Invalid(
                    error = HydrationSettingsValidationError.UNSUPPORTED_INTERVAL,
                    message = "Reminder interval must be one of ${HydrationReminderIntervalPreset.SUPPORTED_MINUTES.sorted()} minutes.",
                )
            }
            if (scheduleRevision < INITIAL_SCHEDULE_REVISION) {
                return HydrationSettingsValidationResult.Invalid(
                    error = HydrationSettingsValidationError.INVALID_SCHEDULE_REVISION,
                    message = "Schedule revision must be at least $INITIAL_SCHEDULE_REVISION.",
                )
            }
            return HydrationSettingsValidationResult.Valid(
                HydrationReminderSettings(
                    enabled = enabled,
                    startMinuteOfDay = startMinuteOfDay,
                    endMinuteOfDay = endMinuteOfDay,
                    intervalMinutes = intervalMinutes,
                    pauseWhenDailyGoalReached = pauseWhenDailyGoalReached,
                    scheduleRevision = scheduleRevision,
                ),
            )
        }
    }
}

/**
 * Cached non-secret snapshot of a user's hydration intake and daily goal for
 * a specific local calendar date (`yyyy-MM-dd`).
 *
 * Missing or stale intake (`consumedMl == null` or `dateKey != todayDateKey`)
 * MUST be treated as unknown rather than fabricated as `0 ml`.
 */
data class HydrationDailySnapshot(
    val dateKey: String? = null,
    val consumedMl: Int? = null,
    val targetMl: Int? = null,
    val capturedAtEpochMs: Long = 0L,
) {
    fun isFreshForDate(currentLocalDateKey: String): Boolean =
        dateKey != null &&
            dateKey == currentLocalDateKey &&
            consumedMl != null &&
            consumedMl >= 0

    fun validGoalMl(): Int? =
        targetMl?.takeIf { it in MIN_GOAL_ML..MAX_GOAL_ML }

    fun isGoalReachedForDate(currentLocalDateKey: String): Boolean {
        if (!isFreshForDate(currentLocalDateKey)) {
            return false
        }
        val goal = validGoalMl() ?: return false
        return (consumedMl ?: 0) >= goal
    }

    companion object {
        const val MIN_GOAL_ML = 1
        const val MAX_GOAL_ML = 15_000
        const val MAX_CONSUMED_ML = Int.MAX_VALUE
    }
}

/**
 * Canonical UUID and ISO-8601 date (`yyyy-MM-dd`) validation helpers aligned
 * with FitTrack's existing native stores (`StepBootRestoreStore`).
 */
object HydrationIdentifiers {
    private val UUID_REGEX = Regex(
        "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$",
    )
    private val ISO_DATE_REGEX = Regex("^(\\d{4})-(\\d{2})-(\\d{2})$")

    fun normalizeOwnerUuid(rawOwnerId: String?): String? {
        val candidate = rawOwnerId?.trim()?.lowercase(Locale.ROOT) ?: return null
        return if (UUID_REGEX.matches(candidate)) candidate else null
    }

    fun normalizeIsoDate(rawDate: String?): String? {
        val candidate = rawDate?.trim() ?: return null
        val match = ISO_DATE_REGEX.matchEntire(candidate) ?: return null
        val year = match.groupValues[1].toIntOrNull() ?: return null
        val month = match.groupValues[2].toIntOrNull() ?: return null
        val day = match.groupValues[3].toIntOrNull() ?: return null
        if (year < 1 || month !in 1..12) {
            return null
        }
        if (day !in 1..daysInMonth(year, month)) {
            return null
        }
        return candidate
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
