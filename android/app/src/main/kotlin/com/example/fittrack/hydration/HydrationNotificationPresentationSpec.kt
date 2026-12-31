package com.example.fittrack.hydration

import java.text.DateFormat
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * Pure-Kotlin formatter for the subtle scheduled-versus-actual delivery timing
 * line shown on hydration reminder notifications.
 *
 * Keeps epoch-millisecond values authoritative and formats strictly with the
 * supplied timezone, locale, and 12/24-hour preference.
 */
internal object HydrationDeliveryTimestampFormatter {
    private const val PATTERN_12_HOUR = "h:mm a"
    private const val PATTERN_24_HOUR = "HH:mm"
    private const val PATTERN_DATE_12_HOUR = "MMM d, h:mm a"
    private const val PATTERN_DATE_24_HOUR = "MMM d, HH:mm"

    fun isLocale24HourDefault(locale: Locale = Locale.getDefault()): Boolean {
        val formatter = DateFormat.getTimeInstance(DateFormat.SHORT, locale)
        if (formatter is SimpleDateFormat) {
            val pattern = formatter.toPattern()
            return pattern.contains('H') || pattern.contains('k')
        }
        return false
    }

    fun formatTimingLine(
        scheduledEpochMs: Long?,
        deliveredEpochMs: Long?,
        timeZone: TimeZone = TimeZone.getDefault(),
        locale: Locale = Locale.getDefault(),
        is24HourFormat: Boolean = isLocale24HourDefault(locale),
    ): String? {
        val validDelivered = deliveredEpochMs?.takeIf { it > 0L } ?: return null
        val validScheduled = scheduledEpochMs?.takeIf { it > 0L }
        if (validScheduled == null) {
            val timePattern = if (is24HourFormat) PATTERN_24_HOUR else PATTERN_12_HOUR
            return "Delivered ${formatEpoch(validDelivered, timePattern, timeZone, locale)}"
        }

        val includeDate = !isSameLocalCalendarDate(validScheduled, validDelivered, timeZone, locale)
        val pattern = when {
            includeDate && is24HourFormat -> PATTERN_DATE_24_HOUR
            includeDate -> PATTERN_DATE_12_HOUR
            is24HourFormat -> PATTERN_24_HOUR
            else -> PATTERN_12_HOUR
        }
        val scheduledText = formatEpoch(validScheduled, pattern, timeZone, locale)
        val deliveredText = formatEpoch(validDelivered, pattern, timeZone, locale)
        return "Scheduled $scheduledText · Delivered $deliveredText"
    }

    fun appendToBigText(baseBigText: String, timingLine: String?): String {
        if (timingLine.isNullOrBlank()) {
            return baseBigText
        }
        return "$baseBigText\n$timingLine"
    }

    private fun isSameLocalCalendarDate(
        firstEpochMs: Long,
        secondEpochMs: Long,
        timeZone: TimeZone,
        locale: Locale,
    ): Boolean {
        val first = Calendar.getInstance(timeZone, locale).apply { timeInMillis = firstEpochMs }
        val second = Calendar.getInstance(timeZone, locale).apply { timeInMillis = secondEpochMs }
        return first.get(Calendar.YEAR) == second.get(Calendar.YEAR) &&
            first.get(Calendar.DAY_OF_YEAR) == second.get(Calendar.DAY_OF_YEAR)
    }

    private fun formatEpoch(
        epochMs: Long,
        pattern: String,
        timeZone: TimeZone,
        locale: Locale,
    ): String = SimpleDateFormat(pattern, locale).apply {
        this.timeZone = timeZone
    }.format(Date(epochMs))
}

/**
 * Compact view model data for rendering a FitTrack hydration reminder
 * notification in Prompt 3 without coupling domain formatting to `RemoteViews`.
 */
data class HydrationCompactNotificationSpec(
    val hasFreshIntake: Boolean,
    val hasGoal: Boolean,
    val primaryText: String,
    val secondaryText: String,
    val fallbackText: String,
    val showProgressBar: Boolean,
    val progressPercent: Int,
    val showPercent: Boolean,
    val percentText: String,
    val timingText: String? = null,
)

/**
 * Expanded view model data for rendering FitTrack's hydration reminder card
 * layout in Prompt 3.
 */
data class HydrationExpandedNotificationSpec(
    val hasFreshIntake: Boolean,
    val hasGoal: Boolean,
    val headlineText: String,
    val subtitle: String,
    val fallbackText: String,
    val showPercentChip: Boolean,
    val percentChipText: String,
    val showProgressBar: Boolean,
    val progressPercent: Int,
    val goalStatusText: String,
    val showGoalTarget: Boolean,
    val goalTargetText: String,
    val loggedLabel: String,
    val loggedValue: String,
    val secondaryMetricLabel: String,
    val secondaryMetricValue: String,
    val goalReached: Boolean,
    val timingText: String? = null,
)

/**
 * Platform-independent hydration notification presentation specification.
 *
 * Guarantees:
 * - Uses integer milliliters (`ml`) matching FitTrack's hydration domain.
 * - Never fabricates `0 ml` when today's intake is unknown.
 * - Never displays yesterday's intake as today's progress.
 * - Provides a privacy-safe lockscreen public version hiding personal intake
 *   and goal totals (and omitting delivery timestamps).
 */
data class HydrationNotificationPresentationSpec(
    val title: String,
    val contentText: String,
    val bigText: String,
    val publicTitle: String,
    val publicBody: String,
    val compactSpec: HydrationCompactNotificationSpec,
    val expandedSpec: HydrationExpandedNotificationSpec,
    val snoozeOptions: List<HydrationSnoozeDuration> = HydrationSnoozeDuration.entries,
    val hasFreshIntake: Boolean,
    val hasGoal: Boolean,
    val consumedMl: Int?,
    val targetMl: Int?,
    val remainingMl: Int?,
    val exceededMl: Int?,
    val achievedPercent: Int?,
    val visualProgressPercent: Int?,
    val goalReached: Boolean,
    val scheduledEpochMs: Long? = null,
    val deliveredEpochMs: Long? = null,
    val timingLine: String? = null,
) {
    /**
     * Returns a copy with [deliveredAtEpochMs] attached and all timing displays
     * (compact, expanded, and BigTextStyle fallback) formatted from [contentText]
     * while preserving [scheduledEpochMs] and keeping public lockscreen fields unchanged.
     */
    fun withDeliveryTimestamp(
        deliveredAtEpochMs: Long,
        timeZone: TimeZone = TimeZone.getDefault(),
        locale: Locale = Locale.getDefault(),
        is24HourFormat: Boolean = HydrationDeliveryTimestampFormatter.isLocale24HourDefault(locale),
    ): HydrationNotificationPresentationSpec {
        val validDelivered = deliveredAtEpochMs.takeIf { it > 0L }
        val formattedTiming = HydrationDeliveryTimestampFormatter.formatTimingLine(
            scheduledEpochMs = scheduledEpochMs,
            deliveredEpochMs = validDelivered,
            timeZone = timeZone,
            locale = locale,
            is24HourFormat = is24HourFormat,
        )
        return copy(
            bigText = HydrationDeliveryTimestampFormatter.appendToBigText(contentText, formattedTiming),
            compactSpec = compactSpec.copy(timingText = formattedTiming),
            expandedSpec = expandedSpec.copy(timingText = formattedTiming),
            deliveredEpochMs = validDelivered,
            timingLine = formattedTiming,
        )
    }

    companion object {
        const val DEFAULT_TITLE = "Time to hydrate"
        const val PUBLIC_TITLE = "FitTrack hydration reminder"
        const val PUBLIC_BODY = "Time to check in on your hydration"
        const val FALLBACK_NO_GOAL_BODY = "Tap to log water intake"
        const val UNAVAILABLE_LABEL = "—"

        private val THOUSANDS_REGEX = Regex("(\\d)(?=(\\d{3})+(?!\\d))")

        fun fromSnapshot(
            todayDateKey: String,
            snapshot: HydrationDailySnapshot?,
            scheduledEpochMs: Long? = null,
            deliveredEpochMs: Long? = null,
            timeZone: TimeZone = TimeZone.getDefault(),
            locale: Locale = Locale.getDefault(),
            is24HourFormat: Boolean = HydrationDeliveryTimestampFormatter.isLocale24HourDefault(locale),
        ): HydrationNotificationPresentationSpec {
            val normalizedToday = HydrationIdentifiers.normalizeIsoDate(todayDateKey)
            val freshIntake = normalizedToday != null &&
                snapshot != null &&
                snapshot.isFreshForDate(normalizedToday)
            val consumedMl = if (freshIntake) snapshot?.consumedMl else null
            val targetMl = snapshot?.validGoalMl()
            val validScheduled = scheduledEpochMs?.takeIf { it > 0L }
            val validDelivered = deliveredEpochMs?.takeIf { it > 0L }

            val baseSpec = build(
                consumedMl = consumedMl,
                targetMl = targetMl,
            )
            val specWithScheduled = baseSpec.copy(scheduledEpochMs = validScheduled)
            return if (validDelivered != null) {
                specWithScheduled.withDeliveryTimestamp(
                    deliveredAtEpochMs = validDelivered,
                    timeZone = timeZone,
                    locale = locale,
                    is24HourFormat = is24HourFormat,
                )
            } else {
                specWithScheduled
            }
        }

        private fun build(
            consumedMl: Int?,
            targetMl: Int?,
        ): HydrationNotificationPresentationSpec {
            // Case 1: Fresh same-day intake + explicit daily goal
            if (consumedMl != null && targetMl != null) {
                val rawPercent = ((consumedMl.toLong() * 100L) / targetMl.toLong())
                    .coerceAtMost(Int.MAX_VALUE.toLong())
                    .toInt()
                val visualPercent = rawPercent.coerceIn(0, 100)
                val remaining = (targetMl.toLong() - consumedMl.toLong())
                    .coerceAtLeast(0L)
                    .toInt()
                val exceeded = (consumedMl.toLong() - targetMl.toLong())
                    .coerceAtLeast(0L)
                    .coerceAtMost(Int.MAX_VALUE.toLong())
                    .toInt()
                val goalReached = consumedMl >= targetMl

                val formattedConsumed = formatMl(consumedMl)
                val formattedGoal = formatMl(targetMl)
                val formattedRemaining = formatMl(remaining)
                val formattedExceeded = formatMl(exceeded)

                val statusSummary = when {
                    exceeded > 0 -> "$formattedExceeded over goal"
                    goalReached -> "Goal reached"
                    else -> "$formattedRemaining left"
                }
                val contentText = "${formatNumber(consumedMl)} / $formattedGoal · $statusSummary"
                val goalStatusText = when {
                    exceeded > 0 -> "Goal reached · +$formattedExceeded"
                    goalReached -> "Goal reached"
                    else -> "$rawPercent% of daily goal"
                }
                val secondaryCardLabel = when {
                    exceeded > 0 -> "Over goal"
                    goalReached -> "Status"
                    else -> "Remaining"
                }
                val secondaryCardValue = when {
                    exceeded > 0 -> "+$formattedExceeded"
                    goalReached -> "Done"
                    else -> formattedRemaining
                }

                return HydrationNotificationPresentationSpec(
                    title = DEFAULT_TITLE,
                    contentText = contentText,
                    bigText = contentText,
                    publicTitle = PUBLIC_TITLE,
                    publicBody = PUBLIC_BODY,
                    compactSpec = HydrationCompactNotificationSpec(
                        hasFreshIntake = true,
                        hasGoal = true,
                        primaryText = "${formatNumber(consumedMl)} / $formattedGoal",
                        secondaryText = statusSummary,
                        fallbackText = contentText,
                        showProgressBar = true,
                        progressPercent = visualPercent,
                        showPercent = true,
                        percentText = "$rawPercent%",
                    ),
                    expandedSpec = HydrationExpandedNotificationSpec(
                        hasFreshIntake = true,
                        hasGoal = true,
                        headlineText = formattedConsumed,
                        subtitle = "Logged today",
                        fallbackText = contentText,
                        showPercentChip = true,
                        percentChipText = "$rawPercent%",
                        showProgressBar = true,
                        progressPercent = visualPercent,
                        goalStatusText = goalStatusText,
                        showGoalTarget = true,
                        goalTargetText = "Goal $formattedGoal",
                        loggedLabel = "Logged",
                        loggedValue = formattedConsumed,
                        secondaryMetricLabel = secondaryCardLabel,
                        secondaryMetricValue = secondaryCardValue,
                        goalReached = goalReached,
                    ),
                    hasFreshIntake = true,
                    hasGoal = true,
                    consumedMl = consumedMl,
                    targetMl = targetMl,
                    remainingMl = remaining,
                    exceededMl = exceeded,
                    achievedPercent = rawPercent,
                    visualProgressPercent = visualPercent,
                    goalReached = goalReached,
                )
            }

            // Case 2: Fresh same-day intake without a daily goal
            if (consumedMl != null) {
                val formattedConsumed = formatMl(consumedMl)
                val contentText = "$formattedConsumed logged today · Tap to log water"
                return HydrationNotificationPresentationSpec(
                    title = DEFAULT_TITLE,
                    contentText = contentText,
                    bigText = contentText,
                    publicTitle = PUBLIC_TITLE,
                    publicBody = PUBLIC_BODY,
                    compactSpec = HydrationCompactNotificationSpec(
                        hasFreshIntake = true,
                        hasGoal = false,
                        primaryText = formattedConsumed,
                        secondaryText = "Logged today",
                        fallbackText = contentText,
                        showProgressBar = false,
                        progressPercent = 0,
                        showPercent = false,
                        percentText = "",
                    ),
                    expandedSpec = HydrationExpandedNotificationSpec(
                        hasFreshIntake = true,
                        hasGoal = false,
                        headlineText = formattedConsumed,
                        subtitle = "Logged today",
                        fallbackText = contentText,
                        showPercentChip = false,
                        percentChipText = "",
                        showProgressBar = false,
                        progressPercent = 0,
                        goalStatusText = "No daily goal set",
                        showGoalTarget = false,
                        goalTargetText = "",
                        loggedLabel = "Logged",
                        loggedValue = formattedConsumed,
                        secondaryMetricLabel = "Goal",
                        secondaryMetricValue = "Not set",
                        goalReached = false,
                    ),
                    hasFreshIntake = true,
                    hasGoal = false,
                    consumedMl = consumedMl,
                    targetMl = null,
                    remainingMl = null,
                    exceededMl = null,
                    achievedPercent = null,
                    visualProgressPercent = null,
                    goalReached = false,
                )
            }

            // Case 3: Stale or missing intake with an explicit daily goal
            if (targetMl != null) {
                val formattedGoal = formatMl(targetMl)
                val contentText = "Daily goal: $formattedGoal · Tap to log water"
                return HydrationNotificationPresentationSpec(
                    title = DEFAULT_TITLE,
                    contentText = contentText,
                    bigText = contentText,
                    publicTitle = PUBLIC_TITLE,
                    publicBody = PUBLIC_BODY,
                    compactSpec = HydrationCompactNotificationSpec(
                        hasFreshIntake = false,
                        hasGoal = true,
                        primaryText = DEFAULT_TITLE,
                        secondaryText = "Daily goal: $formattedGoal",
                        fallbackText = contentText,
                        showProgressBar = false,
                        progressPercent = 0,
                        showPercent = false,
                        percentText = "",
                    ),
                    expandedSpec = HydrationExpandedNotificationSpec(
                        hasFreshIntake = false,
                        hasGoal = true,
                        headlineText = DEFAULT_TITLE,
                        subtitle = "Daily goal: $formattedGoal",
                        fallbackText = contentText,
                        showPercentChip = false,
                        percentChipText = "",
                        showProgressBar = false,
                        progressPercent = 0,
                        goalStatusText = "Open Hydration to sync today's intake",
                        showGoalTarget = true,
                        goalTargetText = "Goal $formattedGoal",
                        loggedLabel = "Logged",
                        loggedValue = UNAVAILABLE_LABEL,
                        secondaryMetricLabel = "Goal",
                        secondaryMetricValue = formattedGoal,
                        goalReached = false,
                    ),
                    hasFreshIntake = false,
                    hasGoal = true,
                    consumedMl = null,
                    targetMl = targetMl,
                    remainingMl = null,
                    exceededMl = null,
                    achievedPercent = null,
                    visualProgressPercent = null,
                    goalReached = false,
                )
            }

            // Case 4: Stale or missing intake without a goal
            return HydrationNotificationPresentationSpec(
                title = DEFAULT_TITLE,
                contentText = FALLBACK_NO_GOAL_BODY,
                bigText = FALLBACK_NO_GOAL_BODY,
                publicTitle = PUBLIC_TITLE,
                publicBody = PUBLIC_BODY,
                compactSpec = HydrationCompactNotificationSpec(
                    hasFreshIntake = false,
                    hasGoal = false,
                    primaryText = DEFAULT_TITLE,
                    secondaryText = FALLBACK_NO_GOAL_BODY,
                    fallbackText = FALLBACK_NO_GOAL_BODY,
                    showProgressBar = false,
                    progressPercent = 0,
                    showPercent = false,
                    percentText = "",
                ),
                expandedSpec = HydrationExpandedNotificationSpec(
                    hasFreshIntake = false,
                    hasGoal = false,
                    headlineText = DEFAULT_TITLE,
                    subtitle = FALLBACK_NO_GOAL_BODY,
                    fallbackText = FALLBACK_NO_GOAL_BODY,
                    showPercentChip = false,
                    percentChipText = "",
                    showProgressBar = false,
                    progressPercent = 0,
                    goalStatusText = "No daily goal set",
                    showGoalTarget = false,
                    goalTargetText = "",
                    loggedLabel = "Logged",
                    loggedValue = UNAVAILABLE_LABEL,
                    secondaryMetricLabel = "Goal",
                    secondaryMetricValue = "Not set",
                    goalReached = false,
                ),
                hasFreshIntake = false,
                hasGoal = false,
                consumedMl = null,
                targetMl = null,
                remainingMl = null,
                exceededMl = null,
                achievedPercent = null,
                visualProgressPercent = null,
                goalReached = false,
            )
        }

        fun formatNumber(value: Int): String =
            value.toString().replace(THOUSANDS_REGEX, "$1,")

        fun formatMl(value: Int): String = "${formatNumber(value)} ml"
    }
}
