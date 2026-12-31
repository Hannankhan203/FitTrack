package com.example.fittrack.nutrition

import java.util.Locale

/**
 * Approved wall-clock time-window bounds and default time for a single meal
 * reminder. All times are expressed as minutes since local midnight (`0..1439`).
 */
data class NutritionMealTimeWindow(
    val minMinuteOfDay: Int,
    val maxMinuteOfDay: Int,
    val defaultMinuteOfDay: Int,
    val stepMinutes: Int = NutritionReminderSettings.TIME_INCREMENT_MINUTES,
) {
    init {
        require(minMinuteOfDay in NutritionReminderSettings.MIN_MINUTE_OF_DAY..NutritionReminderSettings.MAX_MINUTE_OF_DAY) {
            "minMinuteOfDay out of bounds: $minMinuteOfDay"
        }
        require(maxMinuteOfDay in NutritionReminderSettings.MIN_MINUTE_OF_DAY..NutritionReminderSettings.MAX_MINUTE_OF_DAY) {
            "maxMinuteOfDay out of bounds: $maxMinuteOfDay"
        }
        require(minMinuteOfDay <= maxMinuteOfDay) {
            "minMinuteOfDay ($minMinuteOfDay) must be <= maxMinuteOfDay ($maxMinuteOfDay)"
        }
        require(stepMinutes > 0) {
            "stepMinutes must be positive: $stepMinutes"
        }
        require(minMinuteOfDay % stepMinutes == 0 && maxMinuteOfDay % stepMinutes == 0) {
            "Window bounds ($minMinuteOfDay..$maxMinuteOfDay) must align to step $stepMinutes"
        }
        require(isValidMinute(defaultMinuteOfDay)) {
            "defaultMinuteOfDay ($defaultMinuteOfDay) must lie within $minMinuteOfDay..$maxMinuteOfDay on $stepMinutes-minute increments"
        }
    }

    fun isValidMinute(minuteOfDay: Int): Boolean =
        minuteOfDay in minMinuteOfDay..maxMinuteOfDay && minuteOfDay % stepMinutes == 0
}

/**
 * Supported daily meal reminder categories aligned with FitTrack's nutrition
 * `MealType` identifiers and backed by the approved fixed window configuration.
 */
enum class NutritionMealType(
    val id: String,
    val label: String,
    val window: NutritionMealTimeWindow,
) {
    BREAKFAST(
        id = "breakfast",
        label = "Breakfast",
        window = NutritionMealTimeWindow(
            minMinuteOfDay = 5 * 60, // 05:00
            maxMinuteOfDay = 11 * 60, // 11:00
            defaultMinuteOfDay = 8 * 60, // 08:00
        ),
    ),
    LUNCH(
        id = "lunch",
        label = "Lunch",
        window = NutritionMealTimeWindow(
            minMinuteOfDay = 11 * 60, // 11:00
            maxMinuteOfDay = 15 * 60, // 15:00
            defaultMinuteOfDay = 12 * 60 + 30, // 12:30
        ),
    ),
    DINNER(
        id = "dinner",
        label = "Dinner",
        window = NutritionMealTimeWindow(
            minMinuteOfDay = 17 * 60, // 17:00
            maxMinuteOfDay = 23 * 60, // 23:00
            defaultMinuteOfDay = 19 * 60, // 19:00
        ),
    ),
    SNACKS(
        id = "snacks",
        label = "Snacks",
        window = NutritionMealTimeWindow(
            minMinuteOfDay = 14 * 60, // 14:00
            maxMinuteOfDay = 19 * 60, // 19:00
            defaultMinuteOfDay = 16 * 60 + 30, // 16:30
        ),
    );

    val minMinuteOfDay: Int
        get() = window.minMinuteOfDay

    val maxMinuteOfDay: Int
        get() = window.maxMinuteOfDay

    val defaultMinuteOfDay: Int
        get() = window.defaultMinuteOfDay

    val stepMinutes: Int
        get() = window.stepMinutes

    fun isValidMinute(minuteOfDay: Int): Boolean = window.isValidMinute(minuteOfDay)

    companion object {
        fun fromId(raw: String?): NutritionMealType? {
            val normalized = raw?.trim()?.lowercase(Locale.ROOT) ?: return null
            return entries.firstOrNull { it.id == normalized }
        }
    }
}

/**
 * Per-meal reminder preference independent of the master switch.
 */
data class NutritionMealReminderConfig(
    val meal: NutritionMealType,
    val enabled: Boolean = NutritionReminderSettings.DEFAULT_MEAL_ENABLED,
    val minuteOfDay: Int = meal.defaultMinuteOfDay,
) {
    init {
        require(minuteOfDay in NutritionReminderSettings.MIN_MINUTE_OF_DAY..NutritionReminderSettings.MAX_MINUTE_OF_DAY) {
            "${meal.id} minuteOfDay must be in ${NutritionReminderSettings.MIN_MINUTE_OF_DAY}..${NutritionReminderSettings.MAX_MINUTE_OF_DAY} (was $minuteOfDay)."
        }
        require(meal.isValidMinute(minuteOfDay)) {
            "${meal.id} minuteOfDay ($minuteOfDay) must be within ${meal.minMinuteOfDay}..${meal.maxMinuteOfDay} in ${meal.stepMinutes}-minute increments."
        }
    }

    companion object {
        fun defaultFor(meal: NutritionMealType): NutritionMealReminderConfig =
            NutritionMealReminderConfig(
                meal = meal,
                enabled = NutritionReminderSettings.DEFAULT_MEAL_ENABLED,
                minuteOfDay = meal.defaultMinuteOfDay,
            )
    }
}

/**
 * Validation failure codes for [NutritionReminderSettings].
 */
enum class NutritionSettingsValidationError(val id: String) {
    INVALID_MEAL_TYPE("invalid_meal_type"),
    INVALID_MINUTE_OF_DAY("invalid_minute_of_day"),
    TIME_OUTSIDE_WINDOW("time_outside_window"),
    TIME_INVALID_INCREMENT("time_invalid_increment"),
    INVALID_SCHEDULE_REVISION("invalid_schedule_revision"),
}

sealed class NutritionSettingsValidationResult {
    data class Valid(val settings: NutritionReminderSettings) : NutritionSettingsValidationResult()

    data class Invalid(
        val error: NutritionSettingsValidationError,
        val message: String,
        val meal: NutritionMealType? = null,
    ) : NutritionSettingsValidationResult()
}

sealed class NutritionMealConfigValidationResult {
    data class Valid(val config: NutritionMealReminderConfig) : NutritionMealConfigValidationResult()

    data class Invalid(
        val error: NutritionSettingsValidationError,
        val message: String,
        val meal: NutritionMealType,
    ) : NutritionMealConfigValidationResult()
}

/**
 * Validated per-owner nutrition meal reminder settings.
 *
 * The [masterEnabled] switch governs whether alarms are active without erasing
 * or mutating any individual meal's enabled flag or configured reminder time.
 * Completely independent of Flutter, meal logs, nutrition goals, and Supabase.
 */
data class NutritionReminderSettings(
    val masterEnabled: Boolean = DEFAULT_MASTER_ENABLED,
    val breakfast: NutritionMealReminderConfig = NutritionMealReminderConfig.defaultFor(NutritionMealType.BREAKFAST),
    val lunch: NutritionMealReminderConfig = NutritionMealReminderConfig.defaultFor(NutritionMealType.LUNCH),
    val dinner: NutritionMealReminderConfig = NutritionMealReminderConfig.defaultFor(NutritionMealType.DINNER),
    val snacks: NutritionMealReminderConfig = NutritionMealReminderConfig.defaultFor(NutritionMealType.SNACKS),
    val scheduleRevision: Long = INITIAL_SCHEDULE_REVISION,
) {
    init {
        require(breakfast.meal == NutritionMealType.BREAKFAST) {
            "breakfast config must have meal BREAKFAST (was ${breakfast.meal})."
        }
        require(lunch.meal == NutritionMealType.LUNCH) {
            "lunch config must have meal LUNCH (was ${lunch.meal})."
        }
        require(dinner.meal == NutritionMealType.DINNER) {
            "dinner config must have meal DINNER (was ${dinner.meal})."
        }
        require(snacks.meal == NutritionMealType.SNACKS) {
            "snacks config must have meal SNACKS (was ${snacks.meal})."
        }
        require(scheduleRevision >= INITIAL_SCHEDULE_REVISION) {
            "scheduleRevision must be >= $INITIAL_SCHEDULE_REVISION (was $scheduleRevision)."
        }
    }

    fun configFor(meal: NutritionMealType): NutritionMealReminderConfig = when (meal) {
        NutritionMealType.BREAKFAST -> breakfast
        NutritionMealType.LUNCH -> lunch
        NutritionMealType.DINNER -> dinner
        NutritionMealType.SNACKS -> snacks
    }

    fun allMealConfigs(): List<NutritionMealReminderConfig> =
        listOf(breakfast, lunch, dinner, snacks)

    fun isMealActive(meal: NutritionMealType): Boolean =
        masterEnabled && configFor(meal).enabled

    fun activeMeals(): List<NutritionMealReminderConfig> =
        if (!masterEnabled) emptyList() else allMealConfigs().filter { it.enabled }

    fun withMealConfig(config: NutritionMealReminderConfig): NutritionReminderSettings =
        when (config.meal) {
            NutritionMealType.BREAKFAST -> copy(breakfast = config)
            NutritionMealType.LUNCH -> copy(lunch = config)
            NutritionMealType.DINNER -> copy(dinner = config)
            NutritionMealType.SNACKS -> copy(snacks = config)
        }

    fun nextRevision(): NutritionReminderSettings =
        copy(scheduleRevision = scheduleRevision + 1L)

    companion object {
        const val MIN_MINUTE_OF_DAY = 0
        const val MAX_MINUTE_OF_DAY = 1439
        const val MINUTES_PER_DAY = 1440
        const val TIME_INCREMENT_MINUTES = 15

        const val DEFAULT_MASTER_ENABLED = false
        const val DEFAULT_MEAL_ENABLED = true
        const val INITIAL_SCHEDULE_REVISION = 1L

        fun defaults(
            masterEnabled: Boolean = DEFAULT_MASTER_ENABLED,
            scheduleRevision: Long = INITIAL_SCHEDULE_REVISION,
        ): NutritionReminderSettings = NutritionReminderSettings(
            masterEnabled = masterEnabled,
            breakfast = NutritionMealReminderConfig.defaultFor(NutritionMealType.BREAKFAST),
            lunch = NutritionMealReminderConfig.defaultFor(NutritionMealType.LUNCH),
            dinner = NutritionMealReminderConfig.defaultFor(NutritionMealType.DINNER),
            snacks = NutritionMealReminderConfig.defaultFor(NutritionMealType.SNACKS),
            scheduleRevision = scheduleRevision,
        )

        fun validateMealConfig(
            meal: NutritionMealType,
            enabled: Boolean,
            minuteOfDay: Int,
        ): NutritionMealConfigValidationResult {
            if (minuteOfDay !in MIN_MINUTE_OF_DAY..MAX_MINUTE_OF_DAY) {
                return NutritionMealConfigValidationResult.Invalid(
                    error = NutritionSettingsValidationError.INVALID_MINUTE_OF_DAY,
                    message = "${meal.label} reminder time must be between 00:00 and 23:59.",
                    meal = meal,
                )
            }
            if (minuteOfDay !in meal.minMinuteOfDay..meal.maxMinuteOfDay) {
                return NutritionMealConfigValidationResult.Invalid(
                    error = NutritionSettingsValidationError.TIME_OUTSIDE_WINDOW,
                    message = "${meal.label} reminder time must be within the allowed window (${formatMinuteOfDay(meal.minMinuteOfDay)}–${formatMinuteOfDay(meal.maxMinuteOfDay)}).",
                    meal = meal,
                )
            }
            if (minuteOfDay % meal.stepMinutes != 0) {
                return NutritionMealConfigValidationResult.Invalid(
                    error = NutritionSettingsValidationError.TIME_INVALID_INCREMENT,
                    message = "${meal.label} reminder time must be on a ${meal.stepMinutes}-minute increment.",
                    meal = meal,
                )
            }
            return NutritionMealConfigValidationResult.Valid(
                NutritionMealReminderConfig(
                    meal = meal,
                    enabled = enabled,
                    minuteOfDay = minuteOfDay,
                ),
            )
        }

        fun validate(
            masterEnabled: Boolean,
            breakfastEnabled: Boolean,
            breakfastMinuteOfDay: Int,
            lunchEnabled: Boolean,
            lunchMinuteOfDay: Int,
            dinnerEnabled: Boolean,
            dinnerMinuteOfDay: Int,
            snacksEnabled: Boolean,
            snacksMinuteOfDay: Int,
            scheduleRevision: Long = INITIAL_SCHEDULE_REVISION,
        ): NutritionSettingsValidationResult {
            if (scheduleRevision < INITIAL_SCHEDULE_REVISION) {
                return NutritionSettingsValidationResult.Invalid(
                    error = NutritionSettingsValidationError.INVALID_SCHEDULE_REVISION,
                    message = "Schedule revision must be at least $INITIAL_SCHEDULE_REVISION.",
                )
            }
            val breakfastResult = validateMealConfig(
                NutritionMealType.BREAKFAST,
                breakfastEnabled,
                breakfastMinuteOfDay,
            )
            if (breakfastResult is NutritionMealConfigValidationResult.Invalid) {
                return NutritionSettingsValidationResult.Invalid(
                    error = breakfastResult.error,
                    message = breakfastResult.message,
                    meal = breakfastResult.meal,
                )
            }
            val lunchResult = validateMealConfig(
                NutritionMealType.LUNCH,
                lunchEnabled,
                lunchMinuteOfDay,
            )
            if (lunchResult is NutritionMealConfigValidationResult.Invalid) {
                return NutritionSettingsValidationResult.Invalid(
                    error = lunchResult.error,
                    message = lunchResult.message,
                    meal = lunchResult.meal,
                )
            }
            val dinnerResult = validateMealConfig(
                NutritionMealType.DINNER,
                dinnerEnabled,
                dinnerMinuteOfDay,
            )
            if (dinnerResult is NutritionMealConfigValidationResult.Invalid) {
                return NutritionSettingsValidationResult.Invalid(
                    error = dinnerResult.error,
                    message = dinnerResult.message,
                    meal = dinnerResult.meal,
                )
            }
            val snacksResult = validateMealConfig(
                NutritionMealType.SNACKS,
                snacksEnabled,
                snacksMinuteOfDay,
            )
            if (snacksResult is NutritionMealConfigValidationResult.Invalid) {
                return NutritionSettingsValidationResult.Invalid(
                    error = snacksResult.error,
                    message = snacksResult.message,
                    meal = snacksResult.meal,
                )
            }
            return NutritionSettingsValidationResult.Valid(
                NutritionReminderSettings(
                    masterEnabled = masterEnabled,
                    breakfast = (breakfastResult as NutritionMealConfigValidationResult.Valid).config,
                    lunch = (lunchResult as NutritionMealConfigValidationResult.Valid).config,
                    dinner = (dinnerResult as NutritionMealConfigValidationResult.Valid).config,
                    snacks = (snacksResult as NutritionMealConfigValidationResult.Valid).config,
                    scheduleRevision = scheduleRevision,
                ),
            )
        }

        internal fun formatMinuteOfDay(minuteOfDay: Int): String = String.format(
            Locale.ROOT,
            "%02d:%02d",
            minuteOfDay / 60,
            minuteOfDay % 60,
        )
    }
}

/**
 * Canonical UUID, meal identifier, and ISO-8601 date (`yyyy-MM-dd`) helpers
 * isolated within `com.example.fittrack.nutrition`.
 */
object NutritionIdentifiers {
    private val UUID_REGEX = Regex(
        "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$",
    )
    private val ISO_DATE_REGEX = Regex("^(\\d{4})-(\\d{2})-(\\d{2})$")

    fun normalizeOwnerUuid(rawOwnerId: String?): String? {
        val candidate = rawOwnerId?.trim()?.lowercase(Locale.ROOT) ?: return null
        return if (UUID_REGEX.matches(candidate)) candidate else null
    }

    fun normalizeMealType(rawMealId: String?): NutritionMealType? =
        NutritionMealType.fromId(rawMealId)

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
