package com.example.fittrack.motivation

import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MotivationalNotificationCoreTest {
    private val ownerA = "11111111-1111-1111-1111-111111111111"
    private val ownerB = "22222222-2222-2222-2222-222222222222"
    private val utc: TimeZone = TimeZone.getTimeZone("UTC")
    private val newYork: TimeZone = TimeZone.getTimeZone("America/New_York")

    private fun epochMs(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        timeZone: TimeZone = utc,
    ): Long = GregorianCalendar(timeZone, Locale.ROOT).apply {
        clear()
        set(year, month - 1, day, hour, minute, 0)
        set(Calendar.MILLISECOND, 0)
    }.timeInMillis

    private fun localDateKey(epochMs: Long, timeZone: TimeZone): String {
        val cal = GregorianCalendar(timeZone, Locale.ROOT).apply {
            timeInMillis = epochMs
        }
        return MotivationIdentifiers.formatLocalDate(
            cal.get(Calendar.YEAR),
            cal.get(Calendar.MONTH) + 1,
            cal.get(Calendar.DAY_OF_MONTH),
        )
    }

    private class InMemoryMotivationalStorage(
        var failWrites: Boolean = false,
    ) : MotivationalPreferenceStorage {
        private val lock = Any()
        val values = LinkedHashMap<String, Any>()

        override fun getAllKeys(): Set<String> = synchronized(lock) { values.keys.toSet() }

        override fun contains(key: String): Boolean = synchronized(lock) { values.containsKey(key) }

        override fun getInt(key: String): Int? = synchronized(lock) { values[key] as? Int }

        override fun getLong(key: String): Long? = synchronized(lock) {
            when (val raw = values[key]) {
                is Long -> raw
                is Int -> raw.toLong()
                else -> null
            }
        }

        override fun getBoolean(key: String): Boolean? = synchronized(lock) { values[key] as? Boolean }

        override fun getString(key: String): String? = synchronized(lock) { values[key] as? String }

        override fun edit(block: (MotivationalPreferenceEditor) -> Unit): Boolean = synchronized(lock) {
            if (failWrites) return@synchronized false
            val staged = LinkedHashMap(values)
            block(
                object : MotivationalPreferenceEditor {
                    override fun putInt(key: String, value: Int) {
                        staged[key] = value
                    }

                    override fun putLong(key: String, value: Long) {
                        staged[key] = value
                    }

                    override fun putBoolean(key: String, value: Boolean) {
                        staged[key] = value
                    }

                    override fun putString(key: String, value: String) {
                        staged[key] = value
                    }

                    override fun remove(key: String) {
                        staged.remove(key)
                    }

                    override fun clear() {
                        staged.clear()
                    }
                },
            )
            values.clear()
            values.putAll(staged)
            true
        }
    }

    @Test
    fun identifiersAreCompletelyIsolatedFromExistingCategories() {
        assertEquals("fittrack_motivational_notifications", MotivationIdentifiers.CHANNEL_ID)
        assertEquals(45001, MotivationIdentifiers.NOTIFICATION_ID)
        assertEquals("fittrack_motivation", MotivationIdentifiers.NOTIFICATION_GROUP_KEY)
        assertEquals(45002, MotivationIdentifiers.CONTENT_INTENT_REQUEST_CODE)
        assertEquals(45003, MotivationIdentifiers.ALARM_INTENT_REQUEST_CODE)
        assertEquals(45004, MotivationIdentifiers.ALT_ALARM_INTENT_REQUEST_CODE)
        assertEquals(35043, MotivationIdentifiers.REQUEST_CODE_POST_NOTIFICATIONS)
        assertEquals(
            "com.example.fittrack/motivational_notification",
            MotivationIdentifiers.METHOD_CHANNEL_NAME,
        )
        assertEquals("fittrack_motivational_notifications", MotivationIdentifiers.PREFERENCES_NAME)

        val reservedIdsAndCodes = setOf(
            41001, 41002, 41003, 41004, 31043, // Steps
            42001, 42002, 42003, 42004, 42005, 42006, 32043, // Hydration
            43001, 43002, 43003, 43004, 43011, 43012, 43013, 43014, 43021, 43022, 43023, 43024, 33043, // Nutrition
            44001, 44002, 44003, 44004, 34043, // Workouts
        )
        val motivationCodes = setOf(
            MotivationIdentifiers.NOTIFICATION_ID,
            MotivationIdentifiers.CONTENT_INTENT_REQUEST_CODE,
            MotivationIdentifiers.ALARM_INTENT_REQUEST_CODE,
            MotivationIdentifiers.ALT_ALARM_INTENT_REQUEST_CODE,
            MotivationIdentifiers.REQUEST_CODE_POST_NOTIFICATIONS,
        )
        assertTrue(motivationCodes.intersect(reservedIdsAndCodes).isEmpty())
    }

    @Test
    fun defaultSettingsValidationAndDynamicCapacityEnforceBounds() {
        val defaults = MotivationalNotificationSettings()
        assertFalse(defaults.enabled)
        assertEquals(9 * 60, defaults.startMinuteOfDay)
        assertEquals(20 * 60, defaults.endMinuteOfDay)
        assertEquals(3, defaults.notificationsPerDay)
        assertEquals(90, defaults.minSpacingMinutes)
        assertEquals(1L, defaults.scheduleRevision)
        assertTrue(defaults.validate().isValid)

        // Same-day window, spacing, frequency, and revision checks.
        assertEquals(
            listOf(MotivationalSettingsValidationError.INVALID_TIME_WINDOW),
            defaults.copy(startMinuteOfDay = 20 * 60, endMinuteOfDay = 9 * 60).validate().errors,
        )
        assertEquals(
            listOf(MotivationalSettingsValidationError.INVALID_TIME_WINDOW),
            defaults.copy(startMinuteOfDay = 600, endMinuteOfDay = 600).validate().errors,
        )
        assertEquals(
            listOf(MotivationalSettingsValidationError.INVALID_TIME_WINDOW),
            defaults.copy(startMinuteOfDay = -1, endMinuteOfDay = 600).validate().errors,
        )
        assertEquals(
            listOf(MotivationalSettingsValidationError.INVALID_TIME_WINDOW),
            defaults.copy(startMinuteOfDay = 600, endMinuteOfDay = 1440).validate().errors,
        )
        assertEquals(
            listOf(MotivationalSettingsValidationError.INVALID_NOTIFICATIONS_PER_DAY),
            defaults.copy(notificationsPerDay = 0).validate().errors,
        )
        assertEquals(
            listOf(MotivationalSettingsValidationError.INVALID_MIN_SPACING),
            defaults.copy(minSpacingMinutes = 5).validate().errors,
        )
        assertEquals(
            listOf(MotivationalSettingsValidationError.INVALID_MIN_SPACING),
            defaults.copy(minSpacingMinutes = 721).validate().errors,
        )
        assertEquals(
            listOf(MotivationalSettingsValidationError.INVALID_SCHEDULE_REVISION),
            defaults.copy(scheduleRevision = 0L).validate().errors,
        )

        // Dynamic capacity calculations & boundary enforcement.
        assertEquals(0, MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(0, 90))
        assertEquals(0, MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(90, 0))
        assertEquals(1, MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(30, 90))
        assertEquals(2, MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(90, 90))
        assertEquals(6, MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(450, 90))
        assertEquals(8, MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(660, 90))
        assertEquals(12, MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(990, 90))
        assertEquals(16, MotivationalNotificationSettings.maxSlotsForWindow(1439, 90))
        assertEquals(12, MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(1439, 90))

        val boundaryCases = listOf(
            Triple(9 * 60, 9 * 60 + 30, 1), // 30m -> min 1 valid slot
            Triple(9 * 60, 10 * 60 + 30, 2), // 90m -> 2
            Triple(9 * 60, 16 * 60 + 30, 6), // 450m -> 6
            Triple(9 * 60, 20 * 60, 8), // 660m -> 8
            Triple(6 * 60, 22 * 60 + 30, 12), // 990m -> 12
            Triple(0, 1439, 12), // 1439m -> capped at 12
        )
        for ((start, end, expectedMax) in boundaryCases) {
            val minValid = defaults.copy(
                startMinuteOfDay = start,
                endMinuteOfDay = end,
                notificationsPerDay = 1,
            )
            assertTrue(minValid.validate().isValid)

            val exactMax = defaults.copy(
                startMinuteOfDay = start,
                endMinuteOfDay = end,
                notificationsPerDay = expectedMax,
            )
            assertTrue(exactMax.validate().isValid)
            assertEquals(expectedMax, exactMax.effectiveMaxNotificationsPerDay())

            val overMax = defaults.copy(
                startMinuteOfDay = start,
                endMinuteOfDay = end,
                notificationsPerDay = expectedMax + 1,
            )
            assertEquals(
                listOf(MotivationalSettingsValidationError.INVALID_NOTIFICATIONS_PER_DAY),
                overMax.validate().errors,
            )
            assertEquals(expectedMax, overMax.effectiveNotificationsPerDay())
        }

        // Invalid window or spacing must not produce a misleading frequency error for normal counts.
        assertEquals(
            listOf(MotivationalSettingsValidationError.INVALID_TIME_WINDOW),
            defaults.copy(startMinuteOfDay = 1200, endMinuteOfDay = 540, notificationsPerDay = 8)
                .validate().errors,
        )
        assertEquals(
            listOf(MotivationalSettingsValidationError.INVALID_MIN_SPACING),
            defaults.copy(minSpacingMinutes = 5, notificationsPerDay = 8)
                .validate().errors,
        )
    }

    @Test
    fun catalogHasAtLeast45UniqueMessagesBalancedAcrossAllPillars() {
        val catalog = MotivationalMessageCatalog.messages
        assertTrue("Expected >= 45 messages, got ${catalog.size}", catalog.size >= 45)

        val ids = catalog.map { it.id }
        assertEquals(catalog.size, ids.toSet().size)

        val titles = catalog.map { it.title.trim() }
        assertEquals(catalog.size, titles.toSet().size)

        val bodies = catalog.map { it.body.trim() }
        assertEquals(catalog.size, bodies.toSet().size)

        for (msg in catalog) {
            assertTrue(msg.id.isNotBlank())
            assertTrue(msg.title.isNotBlank())
            assertTrue(msg.body.isNotBlank())
            msg.habitTip?.let { assertTrue(it.isNotBlank()) }
            assertEquals(msg, MotivationalMessageCatalog.byId(msg.id))
        }

        for (category in MotivationalCategory.entries) {
            val entries = MotivationalMessageCatalog.byCategory(category)
            assertTrue("Expected messages for $category", entries.size >= 5)
        }
    }

    @Test
    fun messageSelectionExcludesRecentVariesSameDayCategoriesAndIsPure() {
        val all = MotivationalMessageCatalog.messages
        val recentSubset = all.take(40).map { it.id }
        val callerListSnapshot = ArrayList(recentSubset)

        val result = MotivationalMessageCatalog.selectMessage(
            MotivationalSelectionInput(
                recentMessageIds = callerListSnapshot,
                lastDeliveredCategory = MotivationalCategory.CONSISTENCY,
                lastDeliveredDateKey = "2026-01-05",
                currentDateKey = "2026-01-05",
                random = Random(7),
            ),
        )
        assertEquals(recentSubset, callerListSnapshot)
        assertFalse(result.exhaustedRecentHistory)
        assertFalse(result.message.id in recentSubset)
        assertNotEquals(MotivationalCategory.CONSISTENCY, result.message.category)
        assertTrue(result.avoidedSameDayCategoryRepeat)

        // Different day allows repeating the previous day's category.
        val onlyRecoveryLeft = all.filterNot { it.category == MotivationalCategory.RECOVERY }.map { it.id }
        val nextDayResult = MotivationalMessageCatalog.selectMessage(
            MotivationalSelectionInput(
                recentMessageIds = onlyRecoveryLeft,
                lastDeliveredCategory = MotivationalCategory.RECOVERY,
                lastDeliveredDateKey = "2026-01-05",
                currentDateKey = "2026-01-06",
                random = Random(3),
            ),
        )
        assertEquals(MotivationalCategory.RECOVERY, nextDayResult.message.category)
        assertFalse(nextDayResult.avoidedSameDayCategoryRepeat)

        // Same day still picks same category gracefully when no other category remains outside recent.
        val sameDayForcedCategory = MotivationalMessageCatalog.selectMessage(
            MotivationalSelectionInput(
                recentMessageIds = onlyRecoveryLeft,
                lastDeliveredCategory = MotivationalCategory.RECOVERY,
                lastDeliveredDateKey = "2026-01-05",
                currentDateKey = "2026-01-05",
                random = Random(3),
            ),
        )
        assertEquals(MotivationalCategory.RECOVERY, sameDayForcedCategory.message.category)
        assertFalse(sameDayForcedCategory.avoidedSameDayCategoryRepeat)

        // Catalog exhaustion falls back safely without repeating the very last delivered ID.
        val allIds = all.map { it.id }
        val lastDelivered = allIds.last()
        val exhausted = MotivationalMessageCatalog.selectMessage(
            MotivationalSelectionInput(
                recentMessageIds = allIds,
                lastDeliveredCategory = MotivationalCategory.HEALTHY_HABITS,
                lastDeliveredDateKey = "2026-01-05",
                currentDateKey = "2026-01-05",
                random = Random(9),
            ),
        )
        assertTrue(exhausted.exhaustedRecentHistory)
        assertNotEquals(lastDelivered, exhausted.message.id)
        assertNotEquals(MotivationalCategory.HEALTHY_HABITS, exhausted.message.category)

        // Single-item degenerate catalog still returns safely without crashing.
        val singleCatalog = listOf(all.first())
        val singleResult = MotivationalMessageCatalog.selectMessage(
            MotivationalSelectionInput(
                recentMessageIds = listOf(all.first().id),
                lastDeliveredCategory = all.first().category,
                lastDeliveredDateKey = "2026-01-05",
                currentDateKey = "2026-01-05",
                random = Random(1),
            ),
            catalog = singleCatalog,
        )
        assertEquals(all.first(), singleResult.message)
        assertTrue(singleResult.exhaustedRecentHistory)
    }

    @Test
    fun plannerGeneratesDistributedSpacedSlotsWithinBoundsAndHandlesExactFit() {
        val mondayStart = epochMs(2026, 1, 5, 9, 0, utc)
        val mondayEnd = epochMs(2026, 1, 5, 20, 0, utc)
        val settings = MotivationalNotificationSettings(
            enabled = true,
            startMinuteOfDay = 9 * 60,
            endMinuteOfDay = 20 * 60,
            notificationsPerDay = 4,
            minSpacingMinutes = 90,
        )

        val uniqueTimestamps = HashSet<Long>()
        for (seed in 0..50) {
            val plan = MotivationalNotificationPlanner.plan(
                MotivationalNotificationPlanInput(
                    activeOwnerUserId = ownerA,
                    settings = settings,
                    nowEpochMs = epochMs(2026, 1, 5, 7, 0, utc),
                    timeZone = utc,
                    random = Random(seed),
                ),
            )
            assertTrue(plan.shouldScheduleAlarm)
            assertEquals(MotivationalPlanReason.SLOT_TODAY, plan.reason)
            assertEquals(4, plan.todaySlotsEpochMs.size)
            assertEquals(4, plan.todaySlotsEpochMs.toSet().size)
            for (slot in plan.todaySlotsEpochMs) {
                assertTrue(slot in mondayStart..mondayEnd)
                uniqueTimestamps.add(slot)
            }
            for (i in 1 until plan.todaySlotsEpochMs.size) {
                val gapMs = plan.todaySlotsEpochMs[i] - plan.todaySlotsEpochMs[i - 1]
                assertTrue("Expected gap >= 90m, got ${gapMs / 60_000}m", gapMs >= 90 * 60_000L)
            }
        }
        assertTrue("Expected varied randomized slot times across seeds", uniqueTimestamps.size > 12)

        // Exact-fit 180-minute window produces deterministic 09:00, 10:30, 12:00.
        val exactFitSettings = settings.copy(
            startMinuteOfDay = 9 * 60,
            endMinuteOfDay = 12 * 60,
            notificationsPerDay = 3,
            minSpacingMinutes = 90,
        )
        val exactPlan = MotivationalNotificationPlanner.plan(
            MotivationalNotificationPlanInput(
                activeOwnerUserId = ownerA,
                settings = exactFitSettings,
                nowEpochMs = epochMs(2026, 1, 5, 8, 0, utc),
                timeZone = utc,
                random = Random(99),
            ),
        )
        assertEquals(
            listOf(
                epochMs(2026, 1, 5, 9, 0, utc),
                epochMs(2026, 1, 5, 10, 30, utc),
                epochMs(2026, 1, 5, 12, 0, utc),
            ),
            exactPlan.todaySlotsEpochMs,
        )
    }

    @Test
    fun persistedDailySlotsReuseAcrossRestartsAndRegenerateOnConfigDateOrTimezoneChange() {
        val settings = MotivationalNotificationSettings(
            enabled = true,
            scheduleRevision = 2L,
        )
        val first = MotivationalNotificationPlanner.plan(
            MotivationalNotificationPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings,
                nowEpochMs = epochMs(2026, 1, 5, 7, 30, utc),
                timeZone = utc,
                random = Random(1),
            ),
        )
        assertTrue(first.didRegenerateDailySlots)
        val persisted = first.dailySlotsToPersist!!

        val reused = MotivationalNotificationPlanner.plan(
            MotivationalNotificationPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings,
                nowEpochMs = epochMs(2026, 1, 5, 8, 15, utc),
                timeZone = utc,
                persistedDailySlots = persisted,
                random = Random(99999),
            ),
        )
        assertFalse(reused.didRegenerateDailySlots)
        assertEquals(first.todaySlotsEpochMs, reused.todaySlotsEpochMs)

        // Revision change invalidates persisted slots.
        val revised = MotivationalNotificationPlanner.plan(
            MotivationalNotificationPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings.copy(scheduleRevision = 3L),
                nowEpochMs = epochMs(2026, 1, 5, 8, 15, utc),
                timeZone = utc,
                persistedDailySlots = persisted,
                random = Random(2),
            ),
        )
        assertTrue(revised.didRegenerateDailySlots)

        // Settings change (even before revision bump) invalidates signature.
        val frequencyChanged = MotivationalNotificationPlanner.plan(
            MotivationalNotificationPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings.copy(notificationsPerDay = 5),
                nowEpochMs = epochMs(2026, 1, 5, 8, 15, utc),
                timeZone = utc,
                persistedDailySlots = persisted,
                random = Random(3),
            ),
        )
        assertTrue(frequencyChanged.didRegenerateDailySlots)
        assertEquals(5, frequencyChanged.todaySlotsEpochMs.size)

        // Timezone change invalidates persisted slots.
        val tzChanged = MotivationalNotificationPlanner.plan(
            MotivationalNotificationPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings,
                nowEpochMs = epochMs(2026, 1, 5, 13, 0, utc),
                timeZone = newYork,
                persistedDailySlots = persisted,
                random = Random(4),
            ),
        )
        assertTrue(tzChanged.didRegenerateDailySlots)
        assertEquals("America/New_York", tzChanged.timeZoneId)

        // Local date change invalidates persisted slots.
        val nextDay = MotivationalNotificationPlanner.plan(
            MotivationalNotificationPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings,
                nowEpochMs = epochMs(2026, 1, 6, 7, 30, utc),
                timeZone = utc,
                persistedDailySlots = persisted,
                random = Random(5),
            ),
        )
        assertTrue(nextDay.didRegenerateDailySlots)
        assertEquals("2026-01-06", nextDay.currentLocalDateKey)
    }

    @Test
    fun dstSpringForwardFallBackAndTimezoneBoundariesBehaveSafely() {
        // US DST spring-forward: Sunday 2026-03-08 (02:00 -> 03:00 skipped).
        // Nominal 01:00..04:30 (210 min) has only 150 real elapsed minutes -> runtime clamps count from 3 to 2.
        val springShortSettings = MotivationalNotificationSettings(
            enabled = true,
            startMinuteOfDay = 1 * 60,
            endMinuteOfDay = 4 * 60 + 30,
            notificationsPerDay = 3,
            minSpacingMinutes = 90,
        )
        assertTrue(springShortSettings.validate().isValid)
        val springPlan = MotivationalNotificationPlanner.plan(
            MotivationalNotificationPlanInput(
                activeOwnerUserId = ownerA,
                settings = springShortSettings,
                nowEpochMs = epochMs(2026, 3, 8, 0, 30, newYork),
                timeZone = newYork,
                random = Random(11),
            ),
        )
        assertEquals(2, springPlan.todaySlotsEpochMs.size)
        assertTrue(
            springPlan.todaySlotsEpochMs[1] - springPlan.todaySlotsEpochMs[0] >= 90 * 60_000L,
        )

        // Window wholly inside the skipped DST hour produces zero invalid slots today and rolls cleanly to tomorrow.
        val skippedOnly = MotivationalNotificationSettings(
            enabled = true,
            startMinuteOfDay = 2 * 60 + 10,
            endMinuteOfDay = 2 * 60 + 50,
            notificationsPerDay = 1,
            minSpacingMinutes = 30,
        )
        val skippedPlan = MotivationalNotificationPlanner.plan(
            MotivationalNotificationPlanInput(
                activeOwnerUserId = ownerA,
                settings = skippedOnly,
                nowEpochMs = epochMs(2026, 3, 8, 0, 30, newYork),
                timeZone = newYork,
                random = Random(12),
            ),
        )
        assertTrue(skippedPlan.todaySlotsEpochMs.isEmpty())
        assertTrue(skippedPlan.shouldScheduleAlarm)
        assertEquals(MotivationalPlanReason.NEXT_DAY, skippedPlan.reason)
        assertEquals("2026-03-09", skippedPlan.nextTriggerDateKey)

        // US DST fall-back: Sunday 2026-11-01 (01:00..02:00 occurs twice -> 240 elapsed min for 00:30..03:30).
        val fallBackSettings = MotivationalNotificationSettings(
            enabled = true,
            startMinuteOfDay = 30,
            endMinuteOfDay = 3 * 60 + 30,
            notificationsPerDay = 3,
            minSpacingMinutes = 90,
        )
        val fallPlan = MotivationalNotificationPlanner.plan(
            MotivationalNotificationPlanInput(
                activeOwnerUserId = ownerA,
                settings = fallBackSettings,
                nowEpochMs = epochMs(2026, 11, 1, 0, 0, newYork),
                timeZone = newYork,
                random = Random(22),
            ),
        )
        assertEquals(3, fallPlan.todaySlotsEpochMs.size)
        for (i in 1 until fallPlan.todaySlotsEpochMs.size) {
            assertTrue(
                fallPlan.todaySlotsEpochMs[i] - fallPlan.todaySlotsEpochMs[i - 1] >= 90 * 60_000L,
            )
        }

        // Cross-timezone midnight boundary: 2026-01-06 02:00 UTC is 2026-01-05 21:00 EST.
        val instant = epochMs(2026, 1, 6, 2, 0, utc)
        assertEquals("2026-01-06", localDateKey(instant, utc))
        assertEquals("2026-01-05", localDateKey(instant, newYork))
        val nyPlan = MotivationalNotificationPlanner.plan(
            MotivationalNotificationPlanInput(
                activeOwnerUserId = ownerA,
                settings = MotivationalNotificationSettings(enabled = true),
                nowEpochMs = instant,
                timeZone = newYork,
                random = Random(5),
            ),
        )
        assertEquals("2026-01-05", nyPlan.currentLocalDateKey)
        assertTrue(nyPlan.isPastTodayWindow)
        assertEquals(MotivationalPlanReason.NEXT_DAY, nyPlan.reason)
        assertEquals("2026-01-06", nyPlan.nextTriggerDateKey)
    }

    @Test
    fun skipsExpiredSlotsWithoutBurstAndEvaluatesTriggerOutcomes() {
        val settings = MotivationalNotificationSettings(
            enabled = true,
            startMinuteOfDay = 9 * 60,
            endMinuteOfDay = 12 * 60,
            notificationsPerDay = 3,
            minSpacingMinutes = 90,
            scheduleRevision = 4L,
        )
        val slot1 = epochMs(2026, 1, 5, 9, 0, utc)
        val slot2 = epochMs(2026, 1, 5, 10, 30, utc)
        val slot3 = epochMs(2026, 1, 5, 12, 0, utc)

        // At 11:00, expired slots 09:00 and 10:30 are skipped cleanly; next trigger is 12:00.
        val plan = MotivationalNotificationPlanner.plan(
            MotivationalNotificationPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings,
                nowEpochMs = epochMs(2026, 1, 5, 11, 0, utc),
                timeZone = utc,
                random = Random(1),
            ),
        )
        assertEquals(listOf(slot1, slot2, slot3), plan.todaySlotsEpochMs)
        assertEquals(slot3, plan.nextTriggerEpochMs)

        // Stale revision suppressed.
        val stale = MotivationalNotificationPlanner.evaluateTrigger(
            MotivationalTriggerEvaluationInput(
                activeOwnerUserId = ownerA,
                expectedOwnerUserId = ownerA,
                expectedRevision = 3L,
                scheduledSlotEpochMs = slot3,
                scheduledDateKey = "2026-01-05",
                nowEpochMs = slot3,
                settings = settings,
                timeZone = utc,
                random = Random(1),
            ),
        )
        assertFalse(stale.shouldDeliver)
        assertEquals(MotivationalTriggerOutcome.SUPPRESS_STALE_REVISION, stale.outcome)

        // Wrong owner suppressed.
        val wrongOwner = MotivationalNotificationPlanner.evaluateTrigger(
            MotivationalTriggerEvaluationInput(
                activeOwnerUserId = ownerB,
                expectedOwnerUserId = ownerA,
                expectedRevision = 4L,
                scheduledSlotEpochMs = slot3,
                scheduledDateKey = "2026-01-05",
                nowEpochMs = slot3,
                settings = settings,
                timeZone = utc,
                random = Random(1),
            ),
        )
        assertFalse(wrongOwner.shouldDeliver)
        assertEquals(MotivationalTriggerOutcome.SUPPRESS_OWNER_MISMATCH, wrongOwner.outcome)

        // Valid trigger delivers and advances nextPlan to tomorrow without bursting.
        val delivered = MotivationalNotificationPlanner.evaluateTrigger(
            MotivationalTriggerEvaluationInput(
                activeOwnerUserId = ownerA,
                expectedOwnerUserId = ownerA,
                expectedRevision = 4L,
                scheduledSlotEpochMs = slot3,
                scheduledDateKey = "2026-01-05",
                nowEpochMs = slot3,
                settings = settings,
                timeZone = utc,
                random = Random(1),
            ),
        )
        assertTrue(delivered.shouldDeliver)
        assertEquals(MotivationalTriggerOutcome.DELIVER, delivered.outcome)
        assertEquals(MotivationalPlanReason.NEXT_DAY, delivered.nextPlan.reason)
        assertEquals("2026-01-06", delivered.nextPlan.nextTriggerDateKey)

        // Re-firing same slot is suppressed as duplicate.
        val duplicate = MotivationalNotificationPlanner.evaluateTrigger(
            MotivationalTriggerEvaluationInput(
                activeOwnerUserId = ownerA,
                expectedOwnerUserId = ownerA,
                expectedRevision = 4L,
                scheduledSlotEpochMs = slot3,
                scheduledDateKey = "2026-01-05",
                nowEpochMs = slot3,
                settings = settings,
                timeZone = utc,
                lastFiredSlotEpochMs = slot3,
                lastFiredDateKey = "2026-01-05",
                random = Random(1),
            ),
        )
        assertFalse(duplicate.shouldDeliver)
        assertEquals(MotivationalTriggerOutcome.SUPPRESS_DUPLICATE_SLOT, duplicate.outcome)

        // Very late trigger beyond grace window is suppressed as expired.
        val expired = MotivationalNotificationPlanner.evaluateTrigger(
            MotivationalTriggerEvaluationInput(
                activeOwnerUserId = ownerA,
                expectedOwnerUserId = ownerA,
                expectedRevision = 4L,
                scheduledSlotEpochMs = slot1,
                scheduledDateKey = "2026-01-05",
                nowEpochMs = slot1 + 45 * 60_000L,
                settings = settings,
                timeZone = utc,
                random = Random(1),
            ),
        )
        assertFalse(expired.shouldDeliver)
        assertEquals(MotivationalTriggerOutcome.SUPPRESS_EXPIRED_SLOT, expired.outcome)

        // Disabled state or signed-out state produces suppression decision.
        val disabledDecision = MotivationalNotificationPlanner.plan(
            MotivationalNotificationPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings.copy(enabled = false),
                nowEpochMs = slot1,
                timeZone = utc,
            ),
        )
        assertFalse(disabledDecision.shouldScheduleAlarm)
        assertEquals(MotivationalPlanReason.NOTIFICATIONS_DISABLED, disabledDecision.reason)

        val signedOutDecision = MotivationalNotificationPlanner.plan(
            MotivationalNotificationPlanInput(
                activeOwnerUserId = null,
                settings = settings,
                nowEpochMs = slot1,
                timeZone = utc,
            ),
        )
        assertFalse(signedOutDecision.shouldScheduleAlarm)
        assertEquals(MotivationalPlanReason.NO_ACTIVE_OWNER, signedOutDecision.reason)
    }

    @Test
    fun storeIsolatesSettingsDailySlotsAndMessageHistoryAcrossOwnersAndSignOut() {
        val storage = InMemoryMotivationalStorage()
        val store = MotivationalNotificationStore(storage)

        val settingsA = MotivationalNotificationSettings(
            enabled = true,
            startMinuteOfDay = 8 * 60,
            endMinuteOfDay = 18 * 60,
            notificationsPerDay = 3,
            minSpacingMinutes = 120,
            scheduleRevision = 2L,
        )
        val settingsB = MotivationalNotificationSettings(
            enabled = false,
            startMinuteOfDay = 10 * 60,
            endMinuteOfDay = 21 * 60,
            notificationsPerDay = 5,
            minSpacingMinutes = 90,
            scheduleRevision = 4L,
        )

        assertTrue(store.activateOwner(ownerA).succeeded)
        assertTrue(store.saveOwnerSettings(ownerA, settingsA).succeeded)

        val slotA = epochMs(2026, 1, 5, 10, 0, utc)
        val slotsA = MotivationalPersistedDailySlots(
            dateKey = "2026-01-05",
            scheduleRevision = 2L,
            timeZoneId = "UTC",
            slotEpochMsList = listOf(slotA, epochMs(2026, 1, 5, 14, 0, utc)),
            configSignature = settingsA.effectiveConfigSignature("2026-01-05", "UTC"),
        )
        assertTrue(store.saveDailySlots(ownerA, slotsA).succeeded)
        assertTrue(
            store.recordSlotDelivered(
                ownerUserId = ownerA,
                firedDateKey = "2026-01-05",
                firedSlotEpochMs = slotA,
                deliveredMessageId = "workouts_01",
                deliveredCategory = MotivationalCategory.WORKOUTS,
                nextPlannedTriggerEpochMs = epochMs(2026, 1, 5, 14, 0, utc),
                lastScheduledRevision = 2L,
            ).succeeded,
        )

        // Switching to Owner B exposes zero settings, daily slots, or message history from Owner A.
        val activeB = store.activateOwner(ownerB)
        assertTrue(activeB.succeeded)
        assertEquals(ownerB, activeB.value.activeOwnerUserId)
        assertEquals(MotivationalNotificationSettings.defaults(), activeB.value.settings)
        assertNull(activeB.value.runtimeState.dailySlots)
        assertTrue(activeB.value.runtimeState.recentMessageIds.isEmpty())
        assertNull(activeB.value.runtimeState.lastDeliveredCategory)
        assertNull(activeB.value.runtimeState.lastFiredSlotEpochMs)
        assertTrue(store.saveOwnerSettings(ownerB, settingsB).succeeded)

        // Sign out hides active owner data without erasing Owner A or Owner B.
        assertTrue(store.signOut().succeeded)
        val signedOut = store.readActiveState()
        assertTrue(signedOut.isSchemaSupported)
        assertNull(signedOut.activeOwnerUserId)
        assertNull(signedOut.settings)
        assertTrue(signedOut.runtimeState.recentMessageIds.isEmpty())

        // Re-activating Owner A restores Owner A's exact settings, slots, and history.
        val restoredA = store.activateOwner(ownerA)
        assertTrue(restoredA.succeeded)
        assertEquals(settingsA, restoredA.value.settings)
        assertEquals(slotsA, restoredA.value.runtimeState.dailySlots)
        assertEquals(listOf("workouts_01"), restoredA.value.runtimeState.recentMessageIds)
        assertEquals(MotivationalCategory.WORKOUTS, restoredA.value.runtimeState.lastDeliveredCategory)
        assertEquals("2026-01-05", restoredA.value.runtimeState.lastDeliveredDateKey)
        assertEquals(settingsB, store.readOwnerSettings(ownerB).value)
    }

    @Test
    fun storeNormalizesLegacyOversizedCountsSafelyWithoutMutatingPersistedKeys() {
        val storage = InMemoryMotivationalStorage()
        storage.values["schema_version"] = MotivationalNotificationStore.SCHEMA_VERSION
        storage.values["active_owner_user_id"] = ownerA

        // Owner A: 09:00-20:00 (effective max 8) with legacy count=12 must normalize to 8 in memory.
        storage.values["owner_${ownerA}_enabled"] = true
        storage.values["owner_${ownerA}_start_minute_of_day"] = 9 * 60
        storage.values["owner_${ownerA}_end_minute_of_day"] = 20 * 60
        storage.values["owner_${ownerA}_notifications_per_day"] = 12
        storage.values["owner_${ownerA}_min_spacing_minutes"] = 90
        storage.values["owner_${ownerA}_schedule_revision"] = 5L
        storage.values["owner_${ownerA}_recent_message_ids"] = "hydration_01,unknown_id,workouts_02"
        storage.values["owner_${ownerA}_last_delivered_category"] = "workouts"
        storage.values["owner_${ownerA}_last_delivered_date_key"] = "2026-01-05"

        // Owner B: narrow 09:00-10:00 (effective max 1) with legacy count=4 must normalize to 1.
        storage.values["owner_${ownerB}_enabled"] = false
        storage.values["owner_${ownerB}_start_minute_of_day"] = 9 * 60
        storage.values["owner_${ownerB}_end_minute_of_day"] = 10 * 60
        storage.values["owner_${ownerB}_notifications_per_day"] = 4
        storage.values["owner_${ownerB}_min_spacing_minutes"] = 90
        storage.values["owner_${ownerB}_schedule_revision"] = 3L

        val store = MotivationalNotificationStore(storage)
        val snapshotBeforeReads = LinkedHashMap(storage.values)

        val activeA = store.readActiveState()
        assertTrue(activeA.isSchemaSupported)
        assertEquals(8, activeA.settings!!.notificationsPerDay)
        assertTrue(activeA.settings!!.validate().isValid)
        assertEquals(listOf("hydration_01", "workouts_02"), activeA.runtimeState.recentMessageIds)
        assertEquals(MotivationalCategory.WORKOUTS, activeA.runtimeState.lastDeliveredCategory)

        val loadedB = store.readOwnerSettings(ownerB).value!!
        assertEquals(1, loadedB.notificationsPerDay)
        assertTrue(loadedB.validate().isValid)

        // Reads must never mutate persisted storage keys/values.
        assertEquals(snapshotBeforeReads, storage.values)

        // Unsupported schema rejects cleanly without leaking data.
        storage.values["schema_version"] = 99
        val unsupported = store.readActiveState()
        assertFalse(unsupported.isSchemaSupported)
        assertNull(unsupported.settings)
        assertEquals(
            MotivationalStoreStatus.UNSUPPORTED_SCHEMA,
            store.activateOwner(ownerA).status,
        )

        // Write failure returns WRITE_FAILED cleanly.
        val failingStore = MotivationalNotificationStore(InMemoryMotivationalStorage(failWrites = true))
        assertEquals(
            MotivationalStoreStatus.WRITE_FAILED,
            failingStore.activateOwner(ownerA).status,
        )
        assertEquals(
            MotivationalStoreStatus.WRITE_FAILED,
            failingStore.saveOwnerSettings(ownerA, MotivationalNotificationSettings()).status,
        )
    }

    @Test
    fun storeHandlesCorruptDataAndThreadSafeConcurrentMutations() {
        val corruptStorage = InMemoryMotivationalStorage()
        corruptStorage.values["schema_version"] = MotivationalNotificationStore.SCHEMA_VERSION
        corruptStorage.values["active_owner_user_id"] = ownerA
        corruptStorage.values["owner_${ownerA}_start_minute_of_day"] = 1300
        corruptStorage.values["owner_${ownerA}_end_minute_of_day"] = 400
        corruptStorage.values["owner_${ownerA}_notifications_per_day"] = 99
        corruptStorage.values["owner_${ownerA}_min_spacing_minutes"] = 1
        corruptStorage.values["owner_${ownerA}_schedule_revision"] = -4L
        corruptStorage.values["owner_${ownerA}_slots_date_key"] = "2026-02-30"
        corruptStorage.values["owner_${ownerA}_slots_epoch_ms_csv"] = "500,100"
        corruptStorage.values["owner_${ownerA}_last_delivered_category"] = "nonexistent"

        val corruptStore = MotivationalNotificationStore(corruptStorage)
        val recovered = corruptStore.readActiveState()
        assertTrue(recovered.isSchemaSupported)
        assertEquals(MotivationalNotificationSettings.defaults(), recovered.settings)
        assertNull(recovered.runtimeState.dailySlots)
        assertNull(recovered.runtimeState.lastDeliveredCategory)

        // Multi-threaded reads, settings saves, and delivery history appends stay consistent.
        val sharedStorage = InMemoryMotivationalStorage()
        val store = MotivationalNotificationStore(sharedStorage)
        store.activateOwner(ownerA)

        val messageIds = MotivationalMessageCatalog.messages.take(12).map { it.id }
        val pool = Executors.newFixedThreadPool(4)
        val startGate = CountDownLatch(1)
        val doneLatch = CountDownLatch(12)
        val errors = java.util.Collections.synchronizedList(ArrayList<Throwable>())

        for (i in 0 until 12) {
            pool.submit {
                try {
                    assertTrue(startGate.await(5, TimeUnit.SECONDS))
                    val message = MotivationalMessageCatalog.byId(messageIds[i])!!
                    val slotMs = epochMs(2026, 1, 5, 9, 0, utc) + i * 60_000L
                    val recordResult = store.recordSlotDelivered(
                        ownerUserId = ownerA,
                        firedDateKey = "2026-01-05",
                        firedSlotEpochMs = slotMs,
                        deliveredMessageId = message.id,
                        deliveredCategory = message.category,
                        nextPlannedTriggerEpochMs = slotMs + 60_000L,
                        lastScheduledRevision = 1L,
                    )
                    assertTrue(recordResult.succeeded)
                    val active = store.readActiveState()
                    assertTrue(active.isSchemaSupported)
                    assertNotNull(active.settings)
                } catch (t: Throwable) {
                    errors.add(t)
                } finally {
                    doneLatch.countDown()
                }
            }
        }
        startGate.countDown()
        assertTrue(doneLatch.await(10, TimeUnit.SECONDS))
        pool.shutdown()

        assertTrue("Unexpected concurrency errors: $errors", errors.isEmpty())
        val finalHistory = store.readOwnerRuntimeState(ownerA).value!!.recentMessageIds
        assertEquals(12, finalHistory.toSet().size)
    }
}
