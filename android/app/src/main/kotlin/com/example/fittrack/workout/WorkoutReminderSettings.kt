package com.example.fittrack.workout

import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone

/**
 * Strict identifier, date, weekday, timezone, and compact serialization helpers
 * for Workout and Cardio Reminders. Uses only JDK APIs compatible across all
 * supported Android API levels.
 */
object WorkoutIdentifiers {
    private val UUID_REGEX =
        Regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
    private val ISO_DATE_REGEX = Regex("^(\\d{4})-(\\d{2})-(\\d{2})$")
    private val GMT_OFFSET_REGEX = Regex("^GMT[+-](?:0\\d|1\\d|2[0-3]):[0-5]\\d$")
    private val VALID_TIME_ZONE_IDS: Set<String> = TimeZone.getAvailableIDs().toSet()
    private val UTC_TIME_ZONE: TimeZone = TimeZone.getTimeZone("UTC")

    const val ISO_MONDAY = 1
    const val ISO_TUESDAY = 2
    const val ISO_WEDNESDAY = 3
    const val ISO_THURSDAY = 4
    const val ISO_FRIDAY = 5
    const val ISO_SATURDAY = 6
    const val ISO_SUNDAY = 7

    val ALL_ISO_WEEKDAYS: Set<Int> = setOf(
        ISO_MONDAY,
        ISO_TUESDAY,
        ISO_WEDNESDAY,
        ISO_THURSDAY,
        ISO_FRIDAY,
        ISO_SATURDAY,
        ISO_SUNDAY,
    )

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
        if (month !in 1..12 || day !in 1..31) return null
        val cal = GregorianCalendar(UTC_TIME_ZONE, Locale.ROOT).apply {
            isLenient = false
            clear()
            set(year, month - 1, day, 12, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }
        return try {
            val resolvedYear = cal.get(Calendar.YEAR)
            val resolvedMonth = cal.get(Calendar.MONTH) + 1
            val resolvedDay = cal.get(Calendar.DAY_OF_MONTH)
            if (resolvedYear == year && resolvedMonth == month && resolvedDay == day) {
                formatLocalDate(year, month, day)
            } else {
                null
            }
        } catch (_: IllegalArgumentException) {
            null
        }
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
        val clamped = minuteOfDay.coerceIn(0, WorkoutReminderSettings.MAX_MINUTE_OF_DAY)
        return String.format(Locale.ROOT, "%02d:%02d", clamped / 60, clamped % 60)
    }

    fun isValidIsoWeekday(day: Int): Boolean = day in ISO_MONDAY..ISO_SUNDAY

    fun toIsoWeekday(calendarDayOfWeek: Int): Int = when (calendarDayOfWeek) {
        Calendar.MONDAY -> ISO_MONDAY
        Calendar.TUESDAY -> ISO_TUESDAY
        Calendar.WEDNESDAY -> ISO_WEDNESDAY
        Calendar.THURSDAY -> ISO_THURSDAY
        Calendar.FRIDAY -> ISO_FRIDAY
        Calendar.SATURDAY -> ISO_SATURDAY
        Calendar.SUNDAY -> ISO_SUNDAY
        else -> throw IllegalArgumentException("Unsupported Calendar.DAY_OF_WEEK: $calendarDayOfWeek")
    }

    fun isoWeekdayForDateKey(dateKey: String): Int? {
        val normalized = normalizeIsoDate(dateKey) ?: return null
        val parts = normalized.split('-')
        val year = parts[0].toInt()
        val month = parts[1].toInt()
        val day = parts[2].toInt()
        val cal = GregorianCalendar(UTC_TIME_ZONE, Locale.ROOT).apply {
            isLenient = false
            clear()
            set(year, month - 1, day, 12, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }
        return toIsoWeekday(cal.get(Calendar.DAY_OF_WEEK))
    }

    fun encodeWeekdays(weekdays: Set<Int>): String =
        weekdays.asSequence()
            .filter(::isValidIsoWeekday)
            .sorted()
            .joinToString(",")

    fun decodeWeekdays(raw: String?): Set<Int>? {
        val value = raw ?: return null
        val trimmed = value.trim()
        if (trimmed.isEmpty()) return emptySet()
        val result = sortedSetOf<Int>()
        for (token in trimmed.split(',')) {
            val day = token.trim().toIntOrNull() ?: return null
            if (!isValidIsoWeekday(day)) return null
            result.add(day)
        }
        return result.toSet()
    }
}

/**
 * Effective-dated weekday configuration matching `TrackingScheduleCategory.training`
 * semantics in Dart (`TrackingSchedule.resolveForDate`):
 * - `effectiveFromDateKey == null`: undated baseline/fallback entry.
 * - `effectiveFromDateKey != null`: inclusive ISO `yyyy-MM-dd` start date.
 * - `weekdays`: ISO 8601 weekdays (`1 = Monday .. 7 = Sunday`). Empty means no
 *   scheduled workout days starting at this entry.
 */
data class WorkoutWeekdayScheduleEntry(
    val effectiveFromDateKey: String?,
    val weekdays: Set<Int>,
) {
    fun isValid(): Boolean {
        val dateValid = effectiveFromDateKey == null ||
            WorkoutIdentifiers.normalizeIsoDate(effectiveFromDateKey) == effectiveFromDateKey
        return dateValid && weekdays.all(WorkoutIdentifiers::isValidIsoWeekday)
    }

    fun normalized(): WorkoutWeekdayScheduleEntry = copy(
        effectiveFromDateKey = effectiveFromDateKey?.let(WorkoutIdentifiers::normalizeIsoDate),
        weekdays = weekdays.toSortedSet().toSet(),
    )
}

/**
 * Resolves effective weekday schedules for a local ISO date key and provides
 * strict, dependency-free persistence encoding/decoding.
 *
 * Mirrors `TrackingSchedule.resolveForDate` in
 * `lib/features/progress/domain/tracking_schedule.dart`:
 * 1. Prefer the dated entry with the latest `effectiveFromDateKey <= targetDateKey`.
 * 2. Fall back to the undated entry (`effectiveFromDateKey == null`) only when no
 *    dated entry applies on or before `targetDateKey`.
 * 3. If history is non-empty and neither applies (e.g. date is strictly before the
 *    earliest dated entry and no undated entry exists), return empty (inactive).
 * 4. If history is empty, use the flat `fallbackWeekdays` set.
 */
object WorkoutEffectiveScheduleResolver {
    fun normalizeHistory(
        entries: List<WorkoutWeekdayScheduleEntry>,
    ): List<WorkoutWeekdayScheduleEntry>? {
        if (entries.isEmpty()) return emptyList()
        val seenKeys = HashSet<String?>(entries.size)
        val normalized = ArrayList<WorkoutWeekdayScheduleEntry>(entries.size)
        for (entry in entries) {
            val rawDate = entry.effectiveFromDateKey
            val normalizedDate = if (rawDate == null) {
                null
            } else {
                WorkoutIdentifiers.normalizeIsoDate(rawDate) ?: return null
            }
            if (!entry.weekdays.all(WorkoutIdentifiers::isValidIsoWeekday)) {
                return null
            }
            if (!seenKeys.add(normalizedDate)) {
                return null
            }
            normalized.add(
                WorkoutWeekdayScheduleEntry(
                    effectiveFromDateKey = normalizedDate,
                    weekdays = entry.weekdays.toSortedSet().toSet(),
                ),
            )
        }
        return normalized.sortedWith(
            compareBy<WorkoutWeekdayScheduleEntry>(
                { it.effectiveFromDateKey != null },
                { it.effectiveFromDateKey ?: "" },
            ),
        )
    }

    fun resolveEntryForDate(
        dateKey: String,
        history: List<WorkoutWeekdayScheduleEntry>,
    ): WorkoutWeekdayScheduleEntry? {
        val targetDateKey = WorkoutIdentifiers.normalizeIsoDate(dateKey) ?: return null
        if (history.isEmpty()) return null
        var bestDated: WorkoutWeekdayScheduleEntry? = null
        var undatedFallback: WorkoutWeekdayScheduleEntry? = null
        for (entry in history) {
            if (!entry.isValid()) continue
            val effectiveFrom = entry.effectiveFromDateKey
            if (effectiveFrom == null) {
                undatedFallback = entry
            } else if (effectiveFrom <= targetDateKey) {
                if (bestDated == null || effectiveFrom > bestDated.effectiveFromDateKey!!) {
                    bestDated = entry
                }
            }
        }
        return bestDated ?: undatedFallback
    }

    fun resolveForDate(
        dateKey: String,
        history: List<WorkoutWeekdayScheduleEntry>,
        fallbackWeekdays: Set<Int>,
    ): Set<Int> {
        val targetDateKey = WorkoutIdentifiers.normalizeIsoDate(dateKey) ?: return emptySet()
        if (history.isEmpty()) {
            return fallbackWeekdays.asSequence()
                .filter(WorkoutIdentifiers::isValidIsoWeekday)
                .toSortedSet()
                .toSet()
        }
        val entry = resolveEntryForDate(targetDateKey, history) ?: return emptySet()
        return entry.weekdays.asSequence()
            .filter(WorkoutIdentifiers::isValidIsoWeekday)
            .toSortedSet()
            .toSet()
    }

    /**
     * Compact deterministic encoding:
     * `":1,3,5;2026-01-12:2,4,6;2026-02-01:"`
     * where an empty left-hand side represents an undated baseline entry and an
     * empty right-hand side represents no selected weekdays.
     */
    fun encodeHistory(entries: List<WorkoutWeekdayScheduleEntry>): String {
        val normalized = normalizeHistory(entries)
            ?: throw IllegalArgumentException("Cannot encode invalid workout schedule history")
        return normalized.joinToString(";") { entry ->
            val datePart = entry.effectiveFromDateKey ?: ""
            val daysPart = WorkoutIdentifiers.encodeWeekdays(entry.weekdays)
            "$datePart:$daysPart"
        }
    }

    fun decodeHistory(raw: String?): List<WorkoutWeekdayScheduleEntry>? {
        val value = raw ?: return null
        val trimmed = value.trim()
        if (trimmed.isEmpty()) return emptyList()
        val parsed = ArrayList<WorkoutWeekdayScheduleEntry>()
        for (segment in trimmed.split(';')) {
            val parts = segment.split(':')
            if (parts.size != 2) return null
            val rawDate = parts[0].trim()
            val effectiveFrom = if (rawDate.isEmpty()) {
                null
            } else {
                WorkoutIdentifiers.normalizeIsoDate(rawDate) ?: return null
            }
            val weekdays = WorkoutIdentifiers.decodeWeekdays(parts[1]) ?: return null
            parsed.add(
                WorkoutWeekdayScheduleEntry(
                    effectiveFromDateKey = effectiveFrom,
                    weekdays = weekdays,
                ),
            )
        }
        return normalizeHistory(parsed)
    }
}

enum class WorkoutSettingsValidationError(val id: String) {
    INVALID_TIME_WINDOW("invalid_time_window"),
    INVALID_REMINDERS_PER_DAY("invalid_reminders_per_day"),
    INVALID_MIN_SPACING("invalid_min_spacing"),
    INVALID_WEEKDAY("invalid_weekday"),
    INVALID_SCHEDULE_HISTORY("invalid_schedule_history"),
    INVALID_SCHEDULE_REVISION("invalid_schedule_revision"),
}

data class WorkoutSettingsValidationResult(
    val errors: List<WorkoutSettingsValidationError>,
) {
    val isValid: Boolean
        get() = errors.isEmpty()
}

/**
 * Validated configuration for Gym and Cardio Reminders based on selected ISO weekdays.
 */
data class WorkoutReminderSettings(
    val masterEnabled: Boolean = DEFAULT_MASTER_ENABLED,
    val startMinuteOfDay: Int = DEFAULT_START_MINUTE_OF_DAY,
    val endMinuteOfDay: Int = DEFAULT_END_MINUTE_OF_DAY,
    val remindersPerDay: Int = DEFAULT_REMINDERS_PER_DAY,
    val minSpacingMinutes: Int = DEFAULT_MIN_SPACING_MINUTES,
    val weekdays: Set<Int> = emptySet(),
    val scheduleHistory: List<WorkoutWeekdayScheduleEntry> = emptyList(),
    val scheduleRevision: Long = INITIAL_SCHEDULE_REVISION,
) {
    val windowDurationMinutes: Int
        get() = (endMinuteOfDay - startMinuteOfDay).coerceAtLeast(0)

    fun maxPossibleSlots(): Int =
        maxSlotsForWindow(windowDurationMinutes, minSpacingMinutes)

    fun effectiveMaxRemindersPerDay(): Int =
        effectiveMaxRemindersForWindow(windowDurationMinutes, minSpacingMinutes)

    fun effectiveRemindersPerDay(): Int =
        remindersPerDay.coerceIn(0, effectiveMaxRemindersPerDay())

    fun validate(): WorkoutSettingsValidationResult {
        val errors = ArrayList<WorkoutSettingsValidationError>()
        val hasValidTimeWindow =
            startMinuteOfDay in MIN_MINUTE_OF_DAY..MAX_MINUTE_OF_DAY &&
                endMinuteOfDay in MIN_MINUTE_OF_DAY..MAX_MINUTE_OF_DAY &&
                startMinuteOfDay < endMinuteOfDay
        val hasValidMinSpacing =
            minSpacingMinutes in MIN_SPACING_LOWER_BOUND..MIN_SPACING_UPPER_BOUND

        if (!hasValidTimeWindow) {
            errors.add(WorkoutSettingsValidationError.INVALID_TIME_WINDOW)
        }
        val effectiveMax = if (hasValidTimeWindow && hasValidMinSpacing) {
            effectiveMaxRemindersForWindow(
                windowDurationMinutes = endMinuteOfDay - startMinuteOfDay,
                minSpacingMinutes = minSpacingMinutes,
            )
        } else {
            MAX_REMINDERS_PER_DAY
        }
        if (remindersPerDay !in MIN_REMINDERS_PER_DAY..effectiveMax) {
            errors.add(WorkoutSettingsValidationError.INVALID_REMINDERS_PER_DAY)
        }
        if (!hasValidMinSpacing) {
            errors.add(WorkoutSettingsValidationError.INVALID_MIN_SPACING)
        }
        if (!weekdays.all(WorkoutIdentifiers::isValidIsoWeekday)) {
            errors.add(WorkoutSettingsValidationError.INVALID_WEEKDAY)
        }
        if (WorkoutEffectiveScheduleResolver.normalizeHistory(scheduleHistory) == null) {
            errors.add(WorkoutSettingsValidationError.INVALID_SCHEDULE_HISTORY)
        }
        if (scheduleRevision < INITIAL_SCHEDULE_REVISION) {
            errors.add(WorkoutSettingsValidationError.INVALID_SCHEDULE_REVISION)
        }
        return WorkoutSettingsValidationResult(errors)
    }

    fun resolvedWeekdaysForDate(dateKey: String): Set<Int> =
        WorkoutEffectiveScheduleResolver.resolveForDate(
            dateKey = dateKey,
            history = scheduleHistory,
            fallbackWeekdays = weekdays,
        )

    fun isDateScheduled(dateKey: String, isoWeekday: Int): Boolean =
        WorkoutIdentifiers.isValidIsoWeekday(isoWeekday) &&
            isoWeekday in resolvedWeekdaysForDate(dateKey)

    /**
     * Canonical signature capturing every input that determines whether persisted
     * randomized daily reminder slots for `(dateKey, timeZoneId)` remain valid.
     * Any change to date, timezone, window, count, spacing, effective weekday
     * selection, or schedule revision alters this signature and forces a single
     * fresh generation.
     */
    fun effectiveConfigSignature(dateKey: String, timeZoneId: String): String {
        val effectiveDays = WorkoutIdentifiers.encodeWeekdays(resolvedWeekdaysForDate(dateKey))
        return buildString {
            append("d=").append(dateKey)
            append("|tz=").append(timeZoneId)
            append("|s=").append(startMinuteOfDay)
            append("|e=").append(endMinuteOfDay)
            append("|n=").append(remindersPerDay)
            append("|sp=").append(minSpacingMinutes)
            append("|wd=").append(effectiveDays)
            append("|r=").append(scheduleRevision)
        }
    }

    /**
     * Returns a copy with updated weekday selection and incremented revision.
     *
     * When [effectiveFromDateKey] is non-null:
     * - Inserts or replaces the entry starting at that inclusive ISO date.
     * - If [scheduleHistory] was previously empty, seeds an undated baseline entry
     *   from the existing [weekdays] so historical dates before the new effective
     *   date preserve their previous schedule.
     */
    fun withWeekdays(
        newWeekdays: Set<Int>,
        effectiveFromDateKey: String? = null,
        nextRevision: Long = scheduleRevision + 1L,
    ): WorkoutReminderSettings {
        val sortedNewDays = newWeekdays.asSequence()
            .filter(WorkoutIdentifiers::isValidIsoWeekday)
            .toSortedSet()
            .toSet()
        if (effectiveFromDateKey == null) {
            val updatedHistory = if (scheduleHistory.isEmpty()) {
                emptyList()
            } else {
                val withoutUndated = scheduleHistory.filter { it.effectiveFromDateKey != null }
                val baseline = WorkoutWeekdayScheduleEntry(
                    effectiveFromDateKey = null,
                    weekdays = sortedNewDays,
                )
                WorkoutEffectiveScheduleResolver.normalizeHistory(withoutUndated + baseline)
                    ?: scheduleHistory
            }
            return copy(
                weekdays = sortedNewDays,
                scheduleHistory = updatedHistory,
                scheduleRevision = nextRevision,
            )
        }

        val normalizedDate = WorkoutIdentifiers.normalizeIsoDate(effectiveFromDateKey)
            ?: throw IllegalArgumentException("Invalid effectiveFromDateKey: $effectiveFromDateKey")
        val baseHistory = if (scheduleHistory.isEmpty()) {
            listOf(
                WorkoutWeekdayScheduleEntry(
                    effectiveFromDateKey = null,
                    weekdays = weekdays.toSortedSet().toSet(),
                ),
            )
        } else {
            scheduleHistory
        }
        val replaced = baseHistory.filter { it.effectiveFromDateKey != normalizedDate } +
            WorkoutWeekdayScheduleEntry(
                effectiveFromDateKey = normalizedDate,
                weekdays = sortedNewDays,
            )
        val normalizedHistory = WorkoutEffectiveScheduleResolver.normalizeHistory(replaced)
            ?: throw IllegalArgumentException("Unable to normalize updated schedule history")
        return copy(
            weekdays = sortedNewDays,
            scheduleHistory = normalizedHistory,
            scheduleRevision = nextRevision,
        )
    }

    companion object {
        const val DEFAULT_MASTER_ENABLED = false
        const val DEFAULT_START_MINUTE_OF_DAY = 9 * 60 // 09:00
        const val DEFAULT_END_MINUTE_OF_DAY = 20 * 60 // 20:00
        const val DEFAULT_REMINDERS_PER_DAY = 3
        const val DEFAULT_MIN_SPACING_MINUTES = 90

        const val MIN_MINUTE_OF_DAY = 0
        const val MAX_MINUTE_OF_DAY = 1439 // 23:59
        const val MIN_REMINDERS_PER_DAY = 1
        const val MAX_REMINDERS_PER_DAY = 12
        const val MIN_SPACING_LOWER_BOUND = 15
        const val MIN_SPACING_UPPER_BOUND = 720
        const val INITIAL_SCHEDULE_REVISION = 1L

        fun maxSlotsForWindow(windowDurationMinutes: Int, minSpacingMinutes: Int): Int {
            if (windowDurationMinutes < 0 || minSpacingMinutes <= 0) return 0
            return (windowDurationMinutes / minSpacingMinutes) + 1
        }

        fun effectiveMaxRemindersForWindow(windowDurationMinutes: Int, minSpacingMinutes: Int): Int {
            if (windowDurationMinutes < 0 || minSpacingMinutes <= 0) return 0
            return minOf(
                MAX_REMINDERS_PER_DAY,
                maxSlotsForWindow(windowDurationMinutes, minSpacingMinutes),
            )
        }
    }
}

/**
 * Validated daily workout completion snapshot for a specific authenticated owner
 * and local ISO date. Only an authoritative snapshot matching both the active
 * owner and target date with `completed == true` may suppress reminders.
 */
data class WorkoutDailyCompletionSnapshot(
    val ownerUserId: String,
    val dateKey: String,
    val completed: Boolean,
    val capturedAtEpochMs: Long,
) {
    fun isValid(): Boolean {
        val validOwner = WorkoutIdentifiers.normalizeOwnerUuid(ownerUserId) == ownerUserId
        val validDate = WorkoutIdentifiers.normalizeIsoDate(dateKey) == dateKey
        return validOwner && validDate && capturedAtEpochMs >= 0L
    }

    fun isAuthoritativeFor(activeOwnerUserId: String?, targetDateKey: String?): Boolean {
        if (!isValid() || !completed) return false
        val normalizedOwner = WorkoutIdentifiers.normalizeOwnerUuid(activeOwnerUserId) ?: return false
        val normalizedDate = WorkoutIdentifiers.normalizeIsoDate(targetDateKey) ?: return false
        return ownerUserId == normalizedOwner && dateKey == normalizedDate
    }
}

/**
 * Persisted randomized daily reminder slots bound to a specific local date,
 * schedule revision, timezone ID, and effective configuration signature so
 * repeated planning, sync, restart, or reboot never re-roll the day's schedule.
 */
data class WorkoutPersistedDailySlots(
    val dateKey: String,
    val scheduleRevision: Long,
    val timeZoneId: String,
    val slotEpochMsList: List<Long>,
    val configSignature: String,
) {
    fun isValid(): Boolean {
        if (WorkoutIdentifiers.normalizeIsoDate(dateKey) != dateKey) return false
        if (scheduleRevision < WorkoutReminderSettings.INITIAL_SCHEDULE_REVISION) return false
        if (WorkoutIdentifiers.normalizeTimeZoneId(timeZoneId) != timeZoneId) return false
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
