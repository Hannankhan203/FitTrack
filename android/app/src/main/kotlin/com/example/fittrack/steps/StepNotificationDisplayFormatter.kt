package com.example.fittrack.steps

import java.util.Locale
import kotlin.math.abs

/**
 * Measurement unit preference mirroring Dart's `MeasurementSystem`.
 */
internal enum class StepMeasurementUnit(val id: String) {
    METRIC("metric"),
    IMPERIAL("imperial");

    companion object {
        fun fromId(raw: String?): StepMeasurementUnit? {
            val normalized = raw?.trim()?.lowercase(Locale.ROOT) ?: return null
            return entries.firstOrNull { it.id == normalized }
        }
    }
}

/**
 * Pure-Kotlin estimator and formatter for temporary detached step notification
 * display content.
 *
 * Mirrors FitTrack's Dart implementations:
 * - `lib/features/steps/domain/step_metrics_estimator.dart`
 * - `lib/features/steps/presentation/step_formatters.dart`
 * - `lib/features/steps/presentation/step_notification_content.dart`
 *
 * Used strictly for temporary display projection while Flutter is detached; it
 * never persists totals or alters authoritative step accumulation.
 */
internal object StepNotificationDisplayFormatter {
    const val WALKING_STEP_LENGTH_HEIGHT_FACTOR = 0.00414
    const val FALLBACK_WALKING_STEP_LENGTH_METERS = 0.72
    const val KILOMETERS_PER_MILE = 1.609344
    const val WALKING_ACTIVE_KCAL_PER_KG_PER_KM = 0.50

    const val MIN_HEIGHT_CM = 30.0
    const val MAX_HEIGHT_CM = 300.0
    const val MIN_WEIGHT_KG = 0.01
    const val MAX_WEIGHT_KG = 1000.00
    const val MAX_STEP_COUNT = Int.MAX_VALUE

    const val UNAVAILABLE_LABEL = "—"
    private const val WEIGHT_SCALE = 100.0
    private const val WEIGHT_EPSILON = 0.000001
    private val THOUSANDS_REGEX = Regex("(\\d)(?=(\\d{3})+(?!\\d))")

    fun isValidHeightCm(heightCm: Double): Boolean =
        heightCm.isFinite() && heightCm in MIN_HEIGHT_CM..MAX_HEIGHT_CM

    /**
     * Validates canonical kilogram weight matching Dart's `validateWeightKg`
     * (finite, `[0.01, 1000.00]`, at most 2 decimal places).
     */
    fun validateWeightKg(weightKg: Double): Double? {
        if (!weightKg.isFinite() || weightKg < MIN_WEIGHT_KG || weightKg > MAX_WEIGHT_KG) {
            return null
        }
        val scaled = weightKg * WEIGHT_SCALE
        val rounded = Math.round(scaled)
        if (abs(scaled - rounded.toDouble()) > WEIGHT_EPSILON) {
            return null
        }
        return rounded.toDouble() / WEIGHT_SCALE
    }

    fun formatStepCount(value: Int): String = formatCount(value.toLong())

    fun formatWalkingDistance(
        distance: Double,
        unit: StepMeasurementUnit,
    ): String {
        if (!distance.isFinite() || distance < 0.0) {
            return UNAVAILABLE_LABEL
        }
        val suffix = if (unit == StepMeasurementUnit.IMPERIAL) "mi" else "km"
        if (distance == 0.0) {
            return "0 $suffix"
        }
        val useOneDecimal =
            distance >= 10.0 ||
                (distance >= 9.99 && roundHalfUpDecimal(distance, 2).first >= 10L)
        val decimals = if (useOneDecimal) 1 else 2
        val (whole, fraction) = roundHalfUpDecimal(distance, decimals)
        return "${formatCount(whole)}.$fraction $suffix"
    }

    fun formatWalkingDistanceKm(distanceKm: Double): String =
        formatWalkingDistance(distanceKm, StepMeasurementUnit.METRIC)

    fun formatWalkingDistanceMiles(distanceMiles: Double): String =
        formatWalkingDistance(distanceMiles, StepMeasurementUnit.IMPERIAL)

    fun formatActiveCaloriesKcal(caloriesKcal: Double): String {
        if (!caloriesKcal.isFinite() || caloriesKcal < 0.0) {
            return UNAVAILABLE_LABEL
        }
        return "${formatCount(Math.round(caloriesKcal))} kcal"
    }

    fun formatNotificationBody(
        steps: Int?,
        heightCm: Double?,
        weightKg: Double?,
        unit: StepMeasurementUnit = StepMeasurementUnit.METRIC,
        dailyGoal: Int? = null,
    ): String = formatNotificationContent(
        steps = steps,
        heightCm = heightCm,
        weightKg = weightKg,
        unit = unit,
        dailyGoal = dailyGoal,
    ).body

    fun formatNotificationContent(
        steps: Int?,
        heightCm: Double?,
        weightKg: Double?,
        unit: StepMeasurementUnit = StepMeasurementUnit.METRIC,
        dailyGoal: Int? = null,
    ): StepNotificationContent {
        if (steps == null || steps < 0 || steps > MAX_STEP_COUNT) {
            return StepTrackingRuntime.defaultNotificationContent()
        }

        val validatedWeightKg = weightKg?.let(::validateWeightKg)
        val stepsText = "${formatStepCount(steps)} steps"
        if (steps == 0) {
            val zeroDistanceText = formatWalkingDistance(0.0, unit)
            val snapshot = StepNotificationDisplaySnapshot.create(
                stepCount = 0,
                distanceText = zeroDistanceText,
                // Never fabricate 0 kcal in the redesigned UI when valid weight is missing.
                caloriesText = if (validatedWeightKg != null) formatActiveCaloriesKcal(0.0) else null,
                measurementUnit = unit,
                dailyGoal = dailyGoal,
            )
            return StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "$stepsText · Est. $zeroDistanceText · ~0 kcal",
                displaySnapshot = snapshot,
            )
        }

        val stepLengthMeters = if (heightCm != null && isValidHeightCm(heightCm)) {
            heightCm * WALKING_STEP_LENGTH_HEIGHT_FACTOR
        } else {
            FALLBACK_WALKING_STEP_LENGTH_METERS
        }

        val distanceMeters = steps.toDouble() * stepLengthMeters
        val distanceKm = distanceMeters / 1000.0
        val distanceMiles = distanceKm / KILOMETERS_PER_MILE
        if (!distanceMeters.isFinite() ||
            !distanceKm.isFinite() ||
            !distanceMiles.isFinite() ||
            distanceMeters < 0.0 ||
            distanceKm < 0.0
        ) {
            return StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = stepsText,
                displaySnapshot = StepNotificationDisplaySnapshot.create(
                    stepCount = steps,
                    distanceText = null,
                    caloriesText = null,
                    measurementUnit = unit,
                    dailyGoal = dailyGoal,
                ),
            )
        }

        val distanceForUnit = if (unit == StepMeasurementUnit.IMPERIAL) {
            distanceMiles
        } else {
            distanceKm
        }
        val distanceText = formatWalkingDistance(distanceForUnit, unit)

        val activeCaloriesKcal = if (validatedWeightKg != null) {
            validatedWeightKg * distanceKm * WALKING_ACTIVE_KCAL_PER_KG_PER_KM
        } else {
            null
        }
        val caloriesText = if (activeCaloriesKcal != null &&
            activeCaloriesKcal.isFinite() &&
            activeCaloriesKcal >= 0.0
        ) {
            formatActiveCaloriesKcal(activeCaloriesKcal)
        } else {
            null
        }
        val body = if (caloriesText != null) {
            "$stepsText · Est. $distanceText · ~$caloriesText"
        } else {
            "$stepsText · Est. $distanceText"
        }

        return StepNotificationContent(
            title = StepNotificationManager.DEFAULT_TITLE,
            body = body,
            displaySnapshot = StepNotificationDisplaySnapshot.create(
                stepCount = steps,
                distanceText = distanceText,
                caloriesText = caloriesText,
                measurementUnit = unit,
                dailyGoal = dailyGoal,
            ),
        )
    }

    /**
     * Rounds a non-negative finite [value] using decimal half-up rounding to
     * [decimals] (1 or 2) fractional digits.
     *
     * Formatting through `%.12f` first snaps sub-`0.5e-12` IEEE-754 drift
     * (e.g., `7.244999999999999` from `10000 * (175 * 0.00414) / 1000`) to its
     * exact decimal representation while keeping values genuinely below a
     * rounding boundary unchanged, matching Dart's `_roundHalfUpDecimal`.
     */
    internal fun roundHalfUpDecimal(value: Double, decimals: Int): Pair<Long, String> {
        val fixed = if (value >= 1e15) {
            String.format(Locale.ROOT, "%.${decimals}f", value)
        } else {
            String.format(Locale.ROOT, "%.12f", value)
        }
        val dot = fixed.indexOf('.')
        var whole = fixed.substring(0, dot).toLong()
        val fracDigits = fixed.substring(dot + 1)
        val scale = if (decimals == 1) 10L else 100L
        var frac = fracDigits.substring(0, decimals).toLong()
        if (fracDigits.length > decimals && fracDigits[decimals].code >= '5'.code) {
            frac += 1L
            if (frac >= scale) {
                frac = 0L
                whole += 1L
            }
        }
        return whole to frac.toString().padStart(decimals, '0')
    }

    private fun formatCount(value: Long): String =
        value.toString().replace(THOUSANDS_REGEX, "$1,")
}
