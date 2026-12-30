package com.example.fittrack.steps

import android.app.Notification
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.io.IOException
import java.util.GregorianCalendar
import java.util.TimeZone

class StepDisplayProjectionTest {

    private class FakeScheduler : StepNotificationRestoreScheduler {
        data class ScheduledTask(
            val id: Long,
            val fireAtMs: Long,
            val action: () -> Unit,
            var cancelled: Boolean = false,
            var executed: Boolean = false,
        )

        var nowMs: Long = 10_000L
            private set

        private var nextId: Long = 1L
        private val tasks = mutableListOf<ScheduledTask>()

        val activeTaskCount: Int
            get() = tasks.count { !it.cancelled && !it.executed }

        val totalScheduledCount: Int
            get() = tasks.size

        override fun schedule(delayMs: Long, action: () -> Unit): Any {
            val task = ScheduledTask(
                id = nextId++,
                fireAtMs = nowMs + delayMs,
                action = action,
            )
            tasks.add(task)
            return task
        }

        override fun cancel(handle: Any) {
            if (handle is ScheduledTask) {
                handle.cancelled = true
            }
        }

        fun advanceBy(deltaMs: Long) {
            val targetMs = nowMs + deltaMs
            while (true) {
                val next = tasks
                    .filter { !it.cancelled && !it.executed && it.fireAtMs <= targetMs }
                    .minWithOrNull(compareBy<ScheduledTask> { it.fireAtMs }.thenBy { it.id })
                    ?: break
                nowMs = next.fireAtMs
                next.executed = true
                next.action()
            }
            nowMs = targetMs
        }
    }

    private class InMemorySpoolFileOperations : SpoolFileOperations {
        private val files = HashMap<String, ByteArray>()
        var failNextWrite: Boolean = false

        override fun readBytes(file: File): ByteArray? = files[file.path]?.copyOf()

        override fun writeAtomic(targetFile: File, content: ByteArray) {
            if (failNextWrite) {
                failNextWrite = false
                throw IOException("Simulated spool write failure")
            }
            files[targetFile.path] = content.copyOf()
        }
    }

    private class ProjectionHarness(
        val timeZone: TimeZone = UTC,
        val scheduler: FakeScheduler = FakeScheduler(),
    ) {
        val lock = Any()
        val spoolFileOps = InMemorySpoolFileOperations()
        val spool = NativeStepReadingSpool(
            spoolDirectory = File("test_spool_dir"),
            fileOps = spoolFileOps,
            timeZoneProvider = { timeZone },
        )
        val projectionTracker = StepDisplayProjectionTracker(timeZoneProvider = { timeZone })
        val confirmedTracker = StepConfirmedNotificationTracker()

        @Volatile
        var isTrackingEnabled: Boolean = true
        @Volatile
        var isServiceRunning: Boolean = true
        @Volatile
        var servicePhase: BackgroundServiceStartPhase = BackgroundServiceStartPhase.READY
        var sensorOwnership: SensorOwnership = SensorOwnership.BACKGROUND_SERVICE
        @Volatile
        var activeOwnerUserId: String? = OWNER_A
        @Volatile
        var liveReadingSink: ((NativeStepReading) -> Unit)? = null
        var notificationsEnabled: Boolean = true
        var notificationPermissionAllowed: Boolean = true
        var activityPermissionGranted: Boolean = true
        var notificationCurrentlyPosted: Boolean = true

        val liveReadingsReceived = mutableListOf<NativeStepReading>()
        val postedNotifications = mutableListOf<StepNotificationContent>()
        var lockHeldDuringNotifyCheck: Boolean = false
        var onBeforeShowOrUpdate: (() -> Unit)? = null
        var throwOnNextPost: RuntimeException? = null
        var isNotificationChannelAttached: Boolean = true

        lateinit var restoreCoordinator: StepNotificationRestoreCoordinator
            private set

        val updateCoordinator: StepNotificationUpdateCoordinator = StepNotificationUpdateCoordinator(
            coalesceWindowMs = StepNotificationManager.UPDATE_COALESCE_WINDOW_MS,
            elapsedRealtimeMs = { scheduler.nowMs },
            scheduler = scheduler,
            areNotificationsEnabled = { notificationsEnabled },
            isNotificationAllowed = { notificationsEnabled && notificationPermissionAllowed },
            isTrackingEligible = {
                synchronized(lock) { isBackgroundEligibleLocked() || isNotificationChannelAttached }
            },
            isNotificationCurrentlyPosted = { notificationCurrentlyPosted },
            postContent = { content ->
                val toThrow = throwOnNextPost
                if (toThrow != null) {
                    throwOnNextPost = null
                    throw toThrow
                }
                notificationCurrentlyPosted = true
                postedNotifications.add(content)
            },
            cancelOsNotification = {
                notificationCurrentlyPosted = false
                true
            },
        )

        val dispatcher: StepDetachedProjectionDispatcher = StepDetachedProjectionDispatcher(
            runtimeLock = lock,
            projectionTracker = projectionTracker,
            isStillEligibleLocked = { update ->
                liveReadingSink == null &&
                    isBackgroundEligibleLocked() &&
                    activeOwnerUserId == update.ownerUserId &&
                    confirmedTracker.sessionEpoch == update.sessionEpoch &&
                    projectionTracker.isGenerationCurrent(update.projectionGeneration)
            },
            isStillEligibleLockFree = { update ->
                liveReadingSink == null &&
                    isServiceRunning &&
                    isTrackingEnabled &&
                    activeOwnerUserId == update.ownerUserId &&
                    (servicePhase == BackgroundServiceStartPhase.READY ||
                        servicePhase == BackgroundServiceStartPhase.STARTING) &&
                    confirmedTracker.sessionEpoch == update.sessionEpoch &&
                    projectionTracker.isGenerationCurrent(update.projectionGeneration)
            },
            showOrUpdateNotification = { content, shouldProceed ->
                if (Thread.holdsLock(lock)) {
                    lockHeldDuringNotifyCheck = true
                }
                onBeforeShowOrUpdate?.invoke()
                updateCoordinator.showOrUpdate(
                    title = content.title,
                    body = content.body,
                    displaySnapshot = content.displaySnapshot,
                    shouldProceed = shouldProceed,
                )
            },
            recordAcceptedNotificationLocked = { update, result ->
                confirmedTracker.recordBackgroundUpdateOutcome(
                    capturedSessionEpoch = update.sessionEpoch,
                    expectedOwnerUserId = update.ownerUserId,
                    activeOwnerUserId = activeOwnerUserId,
                    isTrackingEnabled = isTrackingEnabled,
                    content = update.content,
                    accepted = result.posted || result.scheduled,
                    deduplicated = result.deduplicated,
                    notificationsEnabled = result.notificationsEnabled,
                )
            },
        )

        init {
            confirmedTracker.bumpSessionEpoch()
            restoreCoordinator = StepNotificationRestoreCoordinator(
                scheduler = scheduler,
                delayMs = StepNotificationRestoreCoordinator.RESTORE_DELAY_MS,
                eligibilityProvider = {
                    val renderState = updateCoordinator.currentRenderState()
                    synchronized(lock) {
                        val bgActive = isBackgroundEligibleLocked()
                        StepNotificationRestoreEligibility(
                            isBackgroundSessionActive = bgActive,
                            isForegroundSessionActive = false,
                            activeOwnerUserId = if (bgActive) activeOwnerUserId else null,
                            sessionEpoch = confirmedTracker.sessionEpoch,
                            cancelEpoch = renderState.cancelEpoch,
                            activityPermissionGranted = activityPermissionGranted,
                            notificationPermissionAllowed =
                                notificationsEnabled && notificationPermissionAllowed,
                        )
                    }
                },
                contentResolver = {
                    synchronized(lock) {
                        if (isBackgroundEligibleLocked()) {
                            confirmedTracker.lastConfirmedContent
                                ?: StepTrackingRuntime.defaultNotificationContent()
                        } else {
                            null
                        }
                    }
                },
                notificationReposter = { content, expectedCancelEpoch ->
                    updateCoordinator.repostAfterDismissal(
                        title = content.title,
                        body = content.body,
                        displaySnapshot = content.displaySnapshot,
                        expectedCancelEpoch = expectedCancelEpoch,
                    )
                },
            )
            updateCoordinator.setLifecycleListeners(
                onPosted = { restoreCoordinator.invalidatePendingRestore() },
                onCancelled = { restoreCoordinator.invalidatePendingRestore() },
            )
        }

        fun seed(seed: StepDisplayProjectionSeed): StepProjectionSeedStatus {
            var hadPrior = false
            val status = synchronized(lock) {
                val normalizedOwner = NativeStepReadingSpool.normalizeOwnerUuid(seed.ownerUserId)
                if (normalizedOwner != null &&
                    activeOwnerUserId == normalizedOwner &&
                    !isBackgroundEligibleLocked()
                ) {
                    return@synchronized StepProjectionSeedStatus.STALE_SESSION
                }
                hadPrior = projectionTracker.hasActiveProjection()
                projectionTracker.seed(
                    seed = seed,
                    activeOwnerUserId = activeOwnerUserId,
                    isTrackingEnabled = isTrackingEnabled,
                    currentSessionEpoch = confirmedTracker.sessionEpoch,
                )
            }
            if (status == StepProjectionSeedStatus.ACCEPTED && hadPrior) {
                updateCoordinator.clearPendingUpdates()
            }
            return status
        }

        fun handleReading(reading: NativeStepReading): StepProjectionResult? {
            val sink: ((NativeStepReading) -> Unit)?
            val projectionResult: StepProjectionResult?
            synchronized(lock) {
                val activeSink = liveReadingSink
                if (activeSink != null) {
                    sink = activeSink
                    projectionResult = null
                } else {
                    sink = null
                    val owner = activeOwnerUserId
                    if (sensorOwnership == SensorOwnership.BACKGROUND_SERVICE &&
                        isTrackingEnabled &&
                        owner != null
                    ) {
                        val appended = spool.append(owner, reading)
                        projectionResult = if (appended.succeeded &&
                            appended.entry != null &&
                            isBackgroundEligibleLocked()
                        ) {
                            projectionTracker.projectReading(
                                activeOwnerUserId = owner,
                                currentSessionEpoch = confirmedTracker.sessionEpoch,
                                reading = reading,
                            )
                        } else {
                            null
                        }
                    } else {
                        projectionResult = null
                    }
                }
            }
            if (sink != null) {
                sink.invoke(reading)
            } else if (projectionResult?.update != null) {
                dispatcher.dispatch(projectionResult.update)
            }
            return projectionResult
        }

        fun handleBufferedFallback(reading: NativeStepReading): Boolean {
            var appendedOk = false
            var projectedUpdate: ProjectedNotificationUpdate? = null
            synchronized(lock) {
                val owner = activeOwnerUserId
                if (sensorOwnership == SensorOwnership.BACKGROUND_SERVICE &&
                    isTrackingEnabled &&
                    owner != null
                ) {
                    val appended = spool.append(owner, reading)
                    appendedOk = appended.succeeded && appended.entry != null
                    if (appendedOk &&
                        liveReadingSink == null &&
                        isBackgroundEligibleLocked()
                    ) {
                        projectedUpdate = projectionTracker.projectReading(
                            activeOwnerUserId = owner,
                            currentSessionEpoch = confirmedTracker.sessionEpoch,
                            reading = reading,
                        ).update
                    }
                }
            }
            val update = projectedUpdate
            if (update != null) {
                dispatcher.dispatch(update)
            }
            return appendedOk
        }

        fun reconnectFlutter() {
            val hadProjection: Boolean
            synchronized(lock) {
                liveReadingSink = { reading -> liveReadingsReceived.add(reading) }
                hadProjection = projectionTracker.invalidate()
            }
            if (hadProjection) {
                updateCoordinator.clearPendingUpdates()
            }
        }

        fun dartPushConfirmedNotification(title: String, body: String): StepNotificationUpdateResult {
            synchronized(lock) {
                projectionTracker.invalidate()
            }
            val result = updateCoordinator.showOrUpdate(title = title, body = body)
            synchronized(lock) {
                confirmedTracker.recordBackgroundUpdateOutcome(
                    capturedSessionEpoch = confirmedTracker.sessionEpoch,
                    expectedOwnerUserId = activeOwnerUserId ?: "",
                    activeOwnerUserId = activeOwnerUserId,
                    isTrackingEnabled = isTrackingEnabled,
                    content = StepNotificationContent(title = title, body = body),
                    accepted = result.posted || result.scheduled,
                    deduplicated = result.deduplicated,
                    notificationsEnabled = result.notificationsEnabled,
                )
            }
            return result
        }

        fun resetOwnerState() {
            synchronized(lock) {
                projectionTracker.invalidate()
                confirmedTracker.resetOnOwnerClear()
                activeOwnerUserId = null
                isTrackingEnabled = false
                isServiceRunning = false
                servicePhase = BackgroundServiceStartPhase.STOPPED
                sensorOwnership = SensorOwnership.STOPPED
            }
            restoreCoordinator.invalidatePendingRestore()
            updateCoordinator.clearPendingUpdates()
        }

        fun switchOwner(newOwner: String) {
            synchronized(lock) {
                projectionTracker.invalidate()
                confirmedTracker.resetOnOwnerClear()
                activeOwnerUserId = newOwner
                isTrackingEnabled = true
                isServiceRunning = true
                servicePhase = BackgroundServiceStartPhase.READY
                sensorOwnership = SensorOwnership.BACKGROUND_SERVICE
            }
            restoreCoordinator.invalidatePendingRestore()
            updateCoordinator.clearPendingUpdates()
        }

        fun simulateManualDismissal(): Boolean {
            notificationCurrentlyPosted = false
            val scheduled = restoreCoordinator.onNotificationDismissed()
            if (scheduled) {
                updateCoordinator.onNotificationDismissed()
            } else {
                updateCoordinator.clearPendingUpdates()
            }
            return scheduled
        }

        private fun isBackgroundEligibleLocked(): Boolean =
            isServiceRunning &&
                isTrackingEnabled &&
                activeOwnerUserId != null &&
                (servicePhase == BackgroundServiceStartPhase.READY ||
                    servicePhase == BackgroundServiceStartPhase.STARTING)
    }

    @Test
    fun counterModeProjectsFromConfirmedBaselineAndPreservesRawSpool() {
        val harness = ProjectionHarness()
        val status = harness.seed(
            StepDisplayProjectionSeed(
                ownerUserId = OWNER_A,
                sessionEpoch = harness.confirmedTracker.sessionEpoch,
                activeLocalDate = "2026-12-29",
                baseAccumulatedSteps = 5_400,
                baseCounterValue = 10_000.0,
                baseElapsedRealtimeMs = 100_000L,
                sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                heightCm = null,
                weightKg = 71.75,
                measurementUnit = StepMeasurementUnit.METRIC,
            ),
        )
        assertEquals(StepProjectionSeedStatus.ACCEPTED, status)

        val reading = counterReading(
            value = 10_020.0,
            timestampMs = epochMs(2026, 12, 29, 10, 5),
            elapsedRealtimeMs = 120_000L,
        )
        val result = harness.handleReading(reading)

        assertEquals(StepProjectionOutcomeStatus.PROJECTED, result?.status)
        assertEquals(5_420, result?.projectedSteps)
        assertEquals(1, harness.postedNotifications.size)
        assertEquals("5,420 steps · Est. 3.90 km · ~140 kcal", harness.postedNotifications.single().body)
        assertEquals(
            "5,420 steps · Est. 3.90 km · ~140 kcal",
            harness.confirmedTracker.lastConfirmedContent?.body,
        )

        // Raw reading is durably appended to NativeStepReadingSpool unchanged.
        val drained = harness.spool.drain(OWNER_A)
        assertTrue(drained.succeeded)
        assertEquals(1, drained.entries.size)
        assertEquals(10_020.0, drained.entries.single().rawValue, 0.0)
        assertEquals("2026-12-29", drained.entries.single().calendarDate)
    }

    @Test
    fun firstDetachedCounterReadingAnchorsWithoutCountingAndSubsequentReadingsAdvance() {
        val harness = ProjectionHarness()
        val status = harness.seed(
            StepDisplayProjectionSeed(
                ownerUserId = OWNER_A,
                sessionEpoch = harness.confirmedTracker.sessionEpoch,
                activeLocalDate = "2026-12-29",
                baseAccumulatedSteps = 1_200,
                baseCounterValue = null,
                baseElapsedRealtimeMs = null,
                sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                heightCm = null,
                weightKg = null,
                measurementUnit = StepMeasurementUnit.METRIC,
            ),
        )
        assertEquals(StepProjectionSeedStatus.ACCEPTED, status)

        // First detached counter reading captures anchor only — does NOT add 5,000 steps.
        val anchorResult = harness.handleReading(
            counterReading(
                value = 5_000.0,
                timestampMs = epochMs(2026, 12, 29, 9, 0),
                elapsedRealtimeMs = 50_000L,
            ),
        )
        assertEquals(StepProjectionOutcomeStatus.ANCHOR_CAPTURED, anchorResult?.status)
        assertEquals(1_200, anchorResult?.projectedSteps)
        assertNull(anchorResult?.update)
        assertTrue(harness.postedNotifications.isEmpty())

        // Subsequent reading advances projection from the anchor.
        val secondResult = harness.handleReading(
            counterReading(
                value = 5_025.0,
                timestampMs = epochMs(2026, 12, 29, 9, 1),
                elapsedRealtimeMs = 70_000L,
            ),
        )
        assertEquals(StepProjectionOutcomeStatus.PROJECTED, secondResult?.status)
        assertEquals(1_225, secondResult?.projectedSteps)
        assertEquals("1,225 steps · Est. 0.88 km", harness.postedNotifications.last().body)

        // Advance coalescing window and send a duplicate counter reading -> UNCHANGED.
        harness.scheduler.advanceBy(600L)
        val duplicateResult = harness.handleReading(
            counterReading(
                value = 5_025.0,
                timestampMs = epochMs(2026, 12, 29, 9, 2),
                elapsedRealtimeMs = 80_000L,
            ),
        )
        assertEquals(StepProjectionOutcomeStatus.UNCHANGED, duplicateResult?.status)
        assertEquals(1, harness.postedNotifications.size)

        // Further advance adds to the original anchor delta accurately.
        val thirdResult = harness.handleReading(
            counterReading(
                value = 5_100.0,
                timestampMs = epochMs(2026, 12, 29, 9, 3),
                elapsedRealtimeMs = 90_000L,
            ),
        )
        assertEquals(StepProjectionOutcomeStatus.PROJECTED, thirdResult?.status)
        assertEquals(1_300, thirdResult?.projectedSteps)
        assertEquals("1,300 steps · Est. 0.94 km", harness.postedNotifications.last().body)

        // All raw readings remain intact in the spool.
        val drained = harness.spool.drain(OWNER_A)
        assertTrue(drained.succeeded)
        assertTrue(drained.entries.isNotEmpty())
        assertEquals(5_100.0, drained.entries.last().rawValue, 0.0)
    }

    @Test
    fun detectorModeIncrementsTemporaryOffsetAndResetsOnFreshBaseline() {
        val harness = ProjectionHarness()
        assertEquals(
            StepProjectionSeedStatus.ACCEPTED,
            harness.seed(
                StepDisplayProjectionSeed(
                    ownerUserId = OWNER_A,
                    sessionEpoch = harness.confirmedTracker.sessionEpoch,
                    activeLocalDate = "2026-12-29",
                    baseAccumulatedSteps = 100,
                    sensorMode = StepProjectionSensorMode.STEP_DETECTOR,
                    heightCm = null,
                    weightKg = null,
                ),
            ),
        )

        val r1 = harness.handleReading(
            detectorReading(
                timestampMs = epochMs(2026, 12, 29, 10, 0, 1),
                elapsedRealtimeMs = 1_000L,
            ),
        )
        assertEquals(StepProjectionOutcomeStatus.PROJECTED, r1?.status)
        assertEquals(101, r1?.projectedSteps)
        assertEquals("101 steps · Est. 0.07 km", harness.postedNotifications.last().body)

        harness.scheduler.advanceBy(600L)
        val r2 = harness.handleReading(
            detectorReading(
                timestampMs = epochMs(2026, 12, 29, 10, 0, 2),
                elapsedRealtimeMs = 2_000L,
            ),
        )
        assertEquals(StepProjectionOutcomeStatus.PROJECTED, r2?.status)
        assertEquals(102, r2?.projectedSteps)
        assertEquals(2, harness.projectionTracker.snapshot()?.detachedDetectorOffset)

        // Fresh confirmed baseline resets temporary detector offset to 0.
        assertEquals(
            StepProjectionSeedStatus.ACCEPTED,
            harness.seed(
                StepDisplayProjectionSeed(
                    ownerUserId = OWNER_A,
                    sessionEpoch = harness.confirmedTracker.sessionEpoch,
                    activeLocalDate = "2026-12-29",
                    baseAccumulatedSteps = 150,
                    sensorMode = StepProjectionSensorMode.STEP_DETECTOR,
                    heightCm = null,
                    weightKg = null,
                ),
            ),
        )
        assertEquals(0, harness.projectionTracker.snapshot()?.detachedDetectorOffset)

        harness.scheduler.advanceBy(600L)
        val r3 = harness.handleReading(
            detectorReading(
                timestampMs = epochMs(2026, 12, 29, 10, 0, 3),
                elapsedRealtimeMs = 3_000L,
            ),
        )
        assertEquals(151, r3?.projectedSteps)
        assertEquals(1, harness.projectionTracker.snapshot()?.detachedDetectorOffset)
        assertEquals(3, harness.spool.drain(OWNER_A).entries.single().eventCount)
    }

    @Test
    fun noProjectionWhenFlutterIsAttachedOrWithoutValidBaseline() {
        val harness = ProjectionHarness()

        // No baseline seeded -> no projection, raw reading still spooled.
        val noSeedResult = harness.handleReading(
            counterReading(
                value = 500.0,
                timestampMs = epochMs(2026, 12, 29, 10, 0),
                elapsedRealtimeMs = 10_000L,
            ),
        )
        assertEquals(StepProjectionOutcomeStatus.NO_PROJECTION, noSeedResult?.status)
        assertTrue(harness.postedNotifications.isEmpty())
        assertEquals(1, harness.spool.drain(OWNER_A).entries.size)

        // Seed valid baseline, then attach Flutter live sink -> routes live, no projection, no spool append.
        assertEquals(
            StepProjectionSeedStatus.ACCEPTED,
            harness.seed(
                StepDisplayProjectionSeed(
                    ownerUserId = OWNER_A,
                    sessionEpoch = harness.confirmedTracker.sessionEpoch,
                    activeLocalDate = "2026-12-29",
                    baseAccumulatedSteps = 500,
                    baseCounterValue = 1_000.0,
                    baseElapsedRealtimeMs = 10_000L,
                    sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                ),
            ),
        )
        harness.reconnectFlutter()
        val liveReading = counterReading(
            value = 1_050.0,
            timestampMs = epochMs(2026, 12, 29, 10, 1),
            elapsedRealtimeMs = 20_000L,
        )
        harness.handleReading(liveReading)
        assertEquals(1, harness.liveReadingsReceived.size)
        assertEquals(liveReading, harness.liveReadingsReceived.single())
        assertTrue(harness.postedNotifications.isEmpty())
        assertNull(harness.projectionTracker.snapshot())
    }

    @Test
    fun seedValidationRejectsInvalidOwnerMismatchStaleSessionDateStepsMeasurementsAndBaselines() {
        val harness = ProjectionHarness()
        val validEpoch = harness.confirmedTracker.sessionEpoch
        fun validSeed() = StepDisplayProjectionSeed(
            ownerUserId = OWNER_A,
            sessionEpoch = validEpoch,
            activeLocalDate = "2026-12-29",
            baseAccumulatedSteps = 100,
            baseCounterValue = 500.0,
            baseElapsedRealtimeMs = 10_000L,
            sensorMode = StepProjectionSensorMode.STEP_COUNTER,
            heightCm = 175.0,
            weightKg = 70.0,
        )

        assertEquals(StepProjectionSeedStatus.INVALID_OWNER, harness.seed(validSeed().copy(ownerUserId = null)))
        assertEquals(StepProjectionSeedStatus.INVALID_OWNER, harness.seed(validSeed().copy(ownerUserId = "   ")))
        assertEquals(StepProjectionSeedStatus.INVALID_OWNER, harness.seed(validSeed().copy(ownerUserId = "not-a-uuid")))
        assertEquals(StepProjectionSeedStatus.OWNER_MISMATCH, harness.seed(validSeed().copy(ownerUserId = OWNER_B)))
        assertEquals(StepProjectionSeedStatus.STALE_SESSION, harness.seed(validSeed().copy(sessionEpoch = 0L)))
        assertEquals(StepProjectionSeedStatus.STALE_SESSION, harness.seed(validSeed().copy(sessionEpoch = validEpoch + 1L)))
        assertEquals(StepProjectionSeedStatus.INVALID_DATE, harness.seed(validSeed().copy(activeLocalDate = null)))
        assertEquals(StepProjectionSeedStatus.INVALID_DATE, harness.seed(validSeed().copy(activeLocalDate = "2026-02-30")))
        assertEquals(StepProjectionSeedStatus.INVALID_STEP_BASELINE, harness.seed(validSeed().copy(baseAccumulatedSteps = -1)))
        assertEquals(
            StepProjectionSeedStatus.INVALID_STEP_BASELINE,
            harness.seed(validSeed().copy(baseAccumulatedSteps = StepDisplayProjectionTracker.MAX_PROJECTED_STEP_COUNT + 1)),
        )
        assertEquals(StepProjectionSeedStatus.INVALID_MEASUREMENT, harness.seed(validSeed().copy(heightCm = 29.9)))
        assertEquals(StepProjectionSeedStatus.INVALID_MEASUREMENT, harness.seed(validSeed().copy(heightCm = 300.1)))
        assertEquals(StepProjectionSeedStatus.INVALID_MEASUREMENT, harness.seed(validSeed().copy(heightCm = Double.NaN)))
        assertEquals(StepProjectionSeedStatus.INVALID_MEASUREMENT, harness.seed(validSeed().copy(weightKg = 0.0)))
        assertEquals(StepProjectionSeedStatus.INVALID_MEASUREMENT, harness.seed(validSeed().copy(weightKg = 1000.01)))
        assertEquals(StepProjectionSeedStatus.INVALID_MEASUREMENT, harness.seed(validSeed().copy(weightKg = 70.123)))
        assertEquals(StepProjectionSeedStatus.INVALID_MEASUREMENT, harness.seed(validSeed().copy(weightKg = Double.POSITIVE_INFINITY)))
        assertEquals(
            StepProjectionSeedStatus.INVALID_COUNTER_BASELINE,
            harness.seed(validSeed().copy(baseCounterValue = 500.0, baseElapsedRealtimeMs = null)),
        )
        assertEquals(
            StepProjectionSeedStatus.INVALID_COUNTER_BASELINE,
            harness.seed(validSeed().copy(baseCounterValue = null, baseElapsedRealtimeMs = 10_000L)),
        )
        assertEquals(
            StepProjectionSeedStatus.INVALID_COUNTER_BASELINE,
            harness.seed(validSeed().copy(baseCounterValue = -1.0, baseElapsedRealtimeMs = 10_000L)),
        )
        assertEquals(
            StepProjectionSeedStatus.INVALID_COUNTER_BASELINE,
            harness.seed(validSeed().copy(baseCounterValue = 500.5, baseElapsedRealtimeMs = 10_000L)),
        )
        assertEquals(
            StepProjectionSeedStatus.INVALID_COUNTER_BASELINE,
            harness.seed(validSeed().copy(baseCounterValue = 500.0, baseElapsedRealtimeMs = -5L)),
        )
        assertNull(harness.projectionTracker.snapshot())

        // Direct reading-time owner mismatch and stale session checks.
        assertEquals(StepProjectionSeedStatus.ACCEPTED, harness.seed(validSeed()))
        val reading = counterReading(520.0, epochMs(2026, 12, 29, 10, 0), 12_000L)
        assertEquals(
            StepProjectionOutcomeStatus.OWNER_MISMATCH,
            harness.projectionTracker.projectReading(OWNER_B, validEpoch, reading).status,
        )
        assertEquals(
            StepProjectionOutcomeStatus.STALE_SESSION,
            harness.projectionTracker.projectReading(OWNER_A, validEpoch + 1L, reading).status,
        )
    }

    @Test
    fun counterResetElapsedRegressionMaxDeltaAndMaxStepsFreezeProjectionSafely() {
        // 1. Counter reset below baseline freezes projection.
        run {
            val h = ProjectionHarness()
            assertEquals(
                StepProjectionSeedStatus.ACCEPTED,
                h.seed(
                    StepDisplayProjectionSeed(
                        ownerUserId = OWNER_A,
                        sessionEpoch = h.confirmedTracker.sessionEpoch,
                        activeLocalDate = "2026-12-29",
                        baseAccumulatedSteps = 500,
                        baseCounterValue = 1_000.0,
                        baseElapsedRealtimeMs = 10_000L,
                        sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                    ),
                ),
            )
            val reset = h.handleReading(counterReading(10.0, epochMs(2026, 12, 29, 10, 0), 20_000L))
            assertEquals(StepProjectionOutcomeStatus.FROZEN_COUNTER_RESET, reset?.status)
            assertTrue(h.projectionTracker.snapshot()!!.isFrozen)
            assertTrue(h.postedNotifications.isEmpty())

            val afterReset = h.handleReading(counterReading(1_200.0, epochMs(2026, 12, 29, 10, 1), 30_000L))
            assertEquals(StepProjectionOutcomeStatus.FROZEN, afterReset?.status)
            assertTrue(h.postedNotifications.isEmpty())
            assertEquals(2, h.spool.drain(OWNER_A).entries.size)
        }

        // 2. Elapsed-realtime regression freezes projection.
        run {
            val h = ProjectionHarness()
            assertEquals(
                StepProjectionSeedStatus.ACCEPTED,
                h.seed(
                    StepDisplayProjectionSeed(
                        ownerUserId = OWNER_A,
                        sessionEpoch = h.confirmedTracker.sessionEpoch,
                        activeLocalDate = "2026-12-29",
                        baseAccumulatedSteps = 500,
                        baseCounterValue = 1_000.0,
                        baseElapsedRealtimeMs = 50_000L,
                        sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                    ),
                ),
            )
            val regressed = h.handleReading(counterReading(1_010.0, epochMs(2026, 12, 29, 10, 0), 40_000L))
            assertEquals(StepProjectionOutcomeStatus.FROZEN_ELAPSED_REGRESSION, regressed?.status)
            assertTrue(h.projectionTracker.snapshot()!!.isFrozen)
            assertTrue(h.postedNotifications.isEmpty())
        }

        // 3. Safe counter delta boundary: 50,000 accepted, 50,001 freezes.
        run {
            val h = ProjectionHarness()
            assertEquals(
                StepProjectionSeedStatus.ACCEPTED,
                h.seed(
                    StepDisplayProjectionSeed(
                        ownerUserId = OWNER_A,
                        sessionEpoch = h.confirmedTracker.sessionEpoch,
                        activeLocalDate = "2026-12-29",
                        baseAccumulatedSteps = 100,
                        baseCounterValue = 1_000.0,
                        baseElapsedRealtimeMs = 10_000L,
                        sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                    ),
                ),
            )
            val exactBound = h.handleReading(counterReading(51_000.0, epochMs(2026, 12, 29, 10, 0), 20_000L))
            assertEquals(StepProjectionOutcomeStatus.PROJECTED, exactBound?.status)
            assertEquals(50_100, exactBound?.projectedSteps)

            val overBound = h.handleReading(counterReading(51_001.0, epochMs(2026, 12, 29, 10, 1), 30_000L))
            assertEquals(StepProjectionOutcomeStatus.FROZEN_DELTA_OUT_OF_RANGE, overBound?.status)
            assertTrue(h.projectionTracker.snapshot()!!.isFrozen)
        }

        // 4. Projected total exceeding MAX_PROJECTED_STEP_COUNT freezes projection.
        run {
            val h = ProjectionHarness()
            assertEquals(
                StepProjectionSeedStatus.ACCEPTED,
                h.seed(
                    StepDisplayProjectionSeed(
                        ownerUserId = OWNER_A,
                        sessionEpoch = h.confirmedTracker.sessionEpoch,
                        activeLocalDate = "2026-12-29",
                        baseAccumulatedSteps = StepDisplayProjectionTracker.MAX_PROJECTED_STEP_COUNT - 5,
                        baseCounterValue = 1_000.0,
                        baseElapsedRealtimeMs = 10_000L,
                        sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                    ),
                ),
            )
            val maxHit = h.handleReading(counterReading(1_005.0, epochMs(2026, 12, 29, 10, 0), 20_000L))
            assertEquals(StepProjectionOutcomeStatus.PROJECTED, maxHit?.status)
            assertEquals(StepDisplayProjectionTracker.MAX_PROJECTED_STEP_COUNT, maxHit?.projectedSteps)

            val overflow = h.handleReading(counterReading(1_006.0, epochMs(2026, 12, 29, 10, 1), 30_000L))
            assertEquals(StepProjectionOutcomeStatus.FROZEN_MAX_STEPS_EXCEEDED, overflow?.status)
            assertTrue(h.projectionTracker.snapshot()!!.isFrozen)
        }
    }

    @Test
    fun midnightDateBoundaryFreezesProjectionPostsNeutralFallbackOnceAndContinuesSpooling() {
        val harness = ProjectionHarness(timeZone = UTC)
        assertEquals(
            StepProjectionSeedStatus.ACCEPTED,
            harness.seed(
                StepDisplayProjectionSeed(
                    ownerUserId = OWNER_A,
                    sessionEpoch = harness.confirmedTracker.sessionEpoch,
                    activeLocalDate = "2026-12-29",
                    baseAccumulatedSteps = 1_000,
                    baseCounterValue = 2_000.0,
                    baseElapsedRealtimeMs = 10_000L,
                    sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                ),
            ),
        )

        // Past-date reading is ignored without freezing today's valid projection.
        val pastResult = harness.handleReading(
            counterReading(2_005.0, epochMs(2026, 12, 28, 23, 59), 11_000L),
        )
        assertEquals(StepProjectionOutcomeStatus.IGNORED_PAST_DATE, pastResult?.status)
        assertFalse(harness.projectionTracker.snapshot()!!.isFrozen)

        // Same-day reading projects normally.
        val sameDayResult = harness.handleReading(
            counterReading(2_010.0, epochMs(2026, 12, 29, 23, 59), 20_000L),
        )
        assertEquals(StepProjectionOutcomeStatus.PROJECTED, sameDayResult?.status)
        assertEquals(1_010, sameDayResult?.projectedSteps)
        assertEquals(1, harness.postedNotifications.size)

        // Crossing midnight freezes projection and posts neutral fallback instead of carrying yesterday forward.
        harness.scheduler.advanceBy(600L)
        val nextDayResult = harness.handleReading(
            counterReading(2_025.0, epochMs(2026, 12, 30, 0, 1), 80_000L),
        )
        assertEquals(StepProjectionOutcomeStatus.FROZEN_DATE_MISMATCH, nextDayResult?.status)
        assertTrue(harness.projectionTracker.snapshot()!!.isFrozen)
        assertEquals(StepNotificationManager.FALLBACK_BODY, harness.postedNotifications.last().body)
        assertEquals(
            StepNotificationManager.FALLBACK_BODY,
            harness.confirmedTracker.lastConfirmedContent?.body,
        )

        // Subsequent new-day readings stay frozen with no further notification posts, while still spooling.
        harness.scheduler.advanceBy(600L)
        val postFreezeResult = harness.handleReading(
            counterReading(2_040.0, epochMs(2026, 12, 30, 0, 2), 90_000L),
        )
        assertEquals(StepProjectionOutcomeStatus.FROZEN, postFreezeResult?.status)
        assertEquals(2, harness.postedNotifications.size)
        val drained = harness.spool.drain(OWNER_A)
        assertTrue(drained.succeeded)
        assertEquals("2026-12-30", drained.entries.last().calendarDate)
        assertEquals(2_040.0, drained.entries.last().rawValue, 0.0)
    }

    @Test
    fun formatterMatchesDartMetricsUnitsFallbacksAndRoundingBoundaries() {
        // Prompt examples & Dart parity cases.
        assertEquals(
            "5,420 steps · Est. 3.90 km · ~140 kcal",
            StepNotificationDisplayFormatter.formatNotificationBody(
                steps = 5_420,
                heightCm = null,
                weightKg = 71.75,
                unit = StepMeasurementUnit.METRIC,
            ),
        )
        assertEquals(
            "5,420 steps · Est. 3.90 km",
            StepNotificationDisplayFormatter.formatNotificationBody(
                steps = 5_420,
                heightCm = null,
                weightKg = null,
                unit = StepMeasurementUnit.METRIC,
            ),
        )
        assertEquals(
            "10,000 steps · Est. 7.25 km · ~254 kcal",
            StepNotificationDisplayFormatter.formatNotificationBody(
                steps = 10_000,
                heightCm = 175.0,
                weightKg = 70.0,
                unit = StepMeasurementUnit.METRIC,
            ),
        )
        assertEquals(
            "10,000 steps · Est. 4.50 mi · ~254 kcal",
            StepNotificationDisplayFormatter.formatNotificationBody(
                steps = 10_000,
                heightCm = 175.0,
                weightKg = 70.0,
                unit = StepMeasurementUnit.IMPERIAL,
            ),
        )
        assertEquals(
            "15,000 steps · Est. 11.2 km · ~447 kcal",
            StepNotificationDisplayFormatter.formatNotificationBody(
                steps = 15_000,
                heightCm = 180.0,
                weightKg = 80.0,
                unit = StepMeasurementUnit.METRIC,
            ),
        )
        assertEquals(
            "15,000 steps · Est. 10.8 km · ~432 kcal",
            StepNotificationDisplayFormatter.formatNotificationBody(
                steps = 15_000,
                heightCm = null,
                weightKg = 80.0,
                unit = StepMeasurementUnit.METRIC,
            ),
        )
        assertEquals(
            "5,000 steps · Est. 3.42 km · ~102 kcal",
            StepNotificationDisplayFormatter.formatNotificationBody(
                steps = 5_000,
                heightCm = 165.0,
                weightKg = 60.0,
                unit = StepMeasurementUnit.METRIC,
            ),
        )
        // Invalid height falls back to 0.72 m; invalid weight omits calories.
        assertEquals(
            "5,420 steps · Est. 3.90 km",
            StepNotificationDisplayFormatter.formatNotificationBody(
                steps = 5_420,
                heightCm = 5.0,
                weightKg = 70.123,
                unit = StepMeasurementUnit.METRIC,
            ),
        )
        // Zero-step & null/negative parity.
        assertEquals(
            "0 steps · Est. 0 km · ~0 kcal",
            StepNotificationDisplayFormatter.formatNotificationBody(
                steps = 0,
                heightCm = 170.0,
                weightKg = null,
                unit = StepMeasurementUnit.METRIC,
            ),
        )
        assertEquals(
            StepNotificationManager.FALLBACK_BODY,
            StepNotificationDisplayFormatter.formatNotificationBody(null, 170.0, 70.0),
        )
        assertEquals(
            StepNotificationManager.FALLBACK_BODY,
            StepNotificationDisplayFormatter.formatNotificationBody(-5, 170.0, 70.0),
        )

        // Exact half-up rounding boundaries matching step_metrics_estimator_test.dart.
        assertEquals("0 km", StepNotificationDisplayFormatter.formatWalkingDistanceKm(0.0))
        assertEquals("0 mi", StepNotificationDisplayFormatter.formatWalkingDistanceMiles(0.0))
        assertEquals("7.25 km", StepNotificationDisplayFormatter.formatWalkingDistanceKm(7.245))
        assertEquals(
            "7.25 km",
            StepNotificationDisplayFormatter.formatWalkingDistanceKm((10_000 * (175.0 * 0.00414)) / 1000.0),
        )
        assertEquals("1.01 km", StepNotificationDisplayFormatter.formatWalkingDistanceKm(1.005))
        assertEquals("0.01 km", StepNotificationDisplayFormatter.formatWalkingDistanceKm(0.005))
        assertEquals("7.24 km", StepNotificationDisplayFormatter.formatWalkingDistanceKm(7.244999))
        assertEquals("7.24 km", StepNotificationDisplayFormatter.formatWalkingDistanceKm(7.244999999999))
        assertEquals("0.00 km", StepNotificationDisplayFormatter.formatWalkingDistanceKm(0.004999))
        assertEquals("9.99 km", StepNotificationDisplayFormatter.formatWalkingDistanceKm(9.994999))
        assertEquals("10.0 km", StepNotificationDisplayFormatter.formatWalkingDistanceKm(9.995))
        assertEquals("10.0 km", StepNotificationDisplayFormatter.formatWalkingDistanceKm(9.996))
        assertEquals("10.0 km", StepNotificationDisplayFormatter.formatWalkingDistanceKm(10.049999))
        assertEquals("10.1 km", StepNotificationDisplayFormatter.formatWalkingDistanceKm(10.05))
        assertEquals("12.3 km", StepNotificationDisplayFormatter.formatWalkingDistanceKm(12.349999))
        assertEquals("12.4 km", StepNotificationDisplayFormatter.formatWalkingDistanceKm(12.35))
        assertEquals("1,234.6 mi", StepNotificationDisplayFormatter.formatWalkingDistanceMiles(1234.55))
        assertEquals(
            StepNotificationDisplayFormatter.UNAVAILABLE_LABEL,
            StepNotificationDisplayFormatter.formatWalkingDistanceKm(Double.NaN),
        )
        assertEquals("0 kcal", StepNotificationDisplayFormatter.formatActiveCaloriesKcal(0.0))
        assertEquals("252 kcal", StepNotificationDisplayFormatter.formatActiveCaloriesKcal(251.6))
        assertEquals("1,240 kcal", StepNotificationDisplayFormatter.formatActiveCaloriesKcal(1240.2))
    }

    @Test
    fun coalescingLockSafetyAndPoint1DismissalRestorationWorkWithProjectedContent() {
        val harness = ProjectionHarness()
        assertEquals(
            StepProjectionSeedStatus.ACCEPTED,
            harness.seed(
                StepDisplayProjectionSeed(
                    ownerUserId = OWNER_A,
                    sessionEpoch = harness.confirmedTracker.sessionEpoch,
                    activeLocalDate = "2026-12-29",
                    baseAccumulatedSteps = 1_000,
                    baseCounterValue = 500.0,
                    baseElapsedRealtimeMs = 10_000L,
                    sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                    heightCm = null,
                    weightKg = null,
                ),
            ),
        )

        // Leading update posts immediately outside runtime lock.
        harness.handleReading(counterReading(510.0, epochMs(2026, 12, 29, 10, 0, 1), 11_000L))
        assertFalse(harness.lockHeldDuringNotifyCheck)
        assertEquals(1, harness.postedNotifications.size)
        assertEquals("1,010 steps · Est. 0.73 km", harness.postedNotifications.last().body)

        // Rapid updates within 500 ms coalesce into one trailing post.
        harness.scheduler.advanceBy(100L)
        harness.handleReading(counterReading(515.0, epochMs(2026, 12, 29, 10, 0, 2), 12_000L))
        harness.scheduler.advanceBy(150L)
        harness.handleReading(counterReading(525.0, epochMs(2026, 12, 29, 10, 0, 3), 13_000L))
        assertEquals(1, harness.postedNotifications.size)
        assertEquals(1, harness.scheduler.activeTaskCount)

        // Confirm Point 1 restoration restores the latest accepted projected content after 5s.
        assertTrue(harness.simulateManualDismissal())
        harness.scheduler.advanceBy(4_999L)
        assertEquals(1, harness.postedNotifications.size)
        harness.scheduler.advanceBy(1L)
        assertEquals(2, harness.postedNotifications.size)
        assertEquals("1,025 steps · Est. 0.74 km", harness.postedNotifications.last().body)

        // Trailing-edge coalescing still works normally after restoration.
        harness.scheduler.advanceBy(100L)
        harness.handleReading(counterReading(530.0, epochMs(2026, 12, 29, 10, 0, 9), 19_000L))
        harness.scheduler.advanceBy(400L)
        assertEquals(3, harness.postedNotifications.size)
        assertEquals("1,030 steps · Est. 0.74 km", harness.postedNotifications.last().body)
        assertFalse(harness.lockHeldDuringNotifyCheck)
    }

    @Test
    fun invalidationClearsProjectionOnStopSignOutOwnerSwitchAndFlutterReconnect() {
        // 1. Sign-out / tracking stop / owner reset clears projection and cancels pending trailing updates.
        run {
            val h = ProjectionHarness()
            assertEquals(
                StepProjectionSeedStatus.ACCEPTED,
                h.seed(
                    StepDisplayProjectionSeed(
                        ownerUserId = OWNER_A,
                        sessionEpoch = h.confirmedTracker.sessionEpoch,
                        activeLocalDate = "2026-12-29",
                        baseAccumulatedSteps = 100,
                        baseCounterValue = 1_000.0,
                        baseElapsedRealtimeMs = 10_000L,
                        sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                    ),
                ),
            )
            h.handleReading(counterReading(1_010.0, epochMs(2026, 12, 29, 10, 0), 11_000L))
            h.scheduler.advanceBy(100L)
            h.handleReading(counterReading(1_020.0, epochMs(2026, 12, 29, 10, 1), 12_000L))
            assertEquals(1, h.scheduler.activeTaskCount)

            h.resetOwnerState()
            assertNull(h.projectionTracker.snapshot())
            assertEquals(0, h.scheduler.activeTaskCount)
            h.scheduler.advanceBy(1_000L)
            assertEquals(1, h.postedNotifications.size)
        }

        // 2. Owner switch isolates projection completely and prevents cross-account leakage.
        run {
            val h = ProjectionHarness()
            assertEquals(
                StepProjectionSeedStatus.ACCEPTED,
                h.seed(
                    StepDisplayProjectionSeed(
                        ownerUserId = OWNER_A,
                        sessionEpoch = h.confirmedTracker.sessionEpoch,
                        activeLocalDate = "2026-12-29",
                        baseAccumulatedSteps = 8_000,
                        baseCounterValue = 1_000.0,
                        baseElapsedRealtimeMs = 10_000L,
                        sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                    ),
                ),
            )
            h.switchOwner(OWNER_B)
            assertNull(h.projectionTracker.snapshot())
            val result = h.handleReading(counterReading(1_050.0, epochMs(2026, 12, 29, 10, 0), 20_000L))
            assertEquals(StepProjectionOutcomeStatus.NO_PROJECTION, result?.status)
            assertTrue(h.postedNotifications.isEmpty())
        }

        // 3. Flutter reconnect invalidates stale detached projection AND drops in-flight projected updates.
        run {
            val h = ProjectionHarness()
            val dartAuthoritative = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "1,099 steps · Est. 0.79 km",
            )
            assertEquals(
                StepProjectionSeedStatus.ACCEPTED,
                h.seed(
                    StepDisplayProjectionSeed(
                        ownerUserId = OWNER_A,
                        sessionEpoch = h.confirmedTracker.sessionEpoch,
                        activeLocalDate = "2026-12-29",
                        baseAccumulatedSteps = 1_000,
                        baseCounterValue = 500.0,
                        baseElapsedRealtimeMs = 10_000L,
                        sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                    ),
                ),
            )

            // First detached update posts immediately.
            h.handleReading(counterReading(510.0, epochMs(2026, 12, 29, 10, 0, 1), 11_000L))
            assertEquals(1, h.postedNotifications.size)

            // Second detached update is queued inside the 500 ms window.
            h.scheduler.advanceBy(100L)
            h.handleReading(counterReading(520.0, epochMs(2026, 12, 29, 10, 0, 2), 12_000L))
            assertEquals(1, h.scheduler.activeTaskCount)

            // Flutter reconnects and clears pending detached updates.
            h.reconnectFlutter()
            assertNull(h.projectionTracker.snapshot())
            assertEquals(0, h.scheduler.activeTaskCount)

            // Advance past original trailing window -> queued detached update MUST NOT post.
            h.scheduler.advanceBy(600L)
            assertEquals(1, h.postedNotifications.size)

            // Dart authoritative notification takes precedence.
            h.dartPushConfirmedNotification(dartAuthoritative.title, dartAuthoritative.body)
            assertEquals(dartAuthoritative.body, h.postedNotifications.last().body)
            assertEquals(dartAuthoritative.body, h.confirmedTracker.lastConfirmedContent?.body)
        }

        // 4. Concurrent reconnect right during showOrUpdate prevents stale outcome from overwriting Dart content.
        run {
            val h = ProjectionHarness()
            assertEquals(
                StepProjectionSeedStatus.ACCEPTED,
                h.seed(
                    StepDisplayProjectionSeed(
                        ownerUserId = OWNER_A,
                        sessionEpoch = h.confirmedTracker.sessionEpoch,
                        activeLocalDate = "2026-12-29",
                        baseAccumulatedSteps = 1_000,
                        baseCounterValue = 500.0,
                        baseElapsedRealtimeMs = 10_000L,
                        sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                    ),
                ),
            )
            val dartContent = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "1,250 steps · Est. 0.90 km",
            )
            h.onBeforeShowOrUpdate = {
                h.onBeforeShowOrUpdate = null
                h.reconnectFlutter()
                h.dartPushConfirmedNotification(dartContent.title, dartContent.body)
            }
            h.handleReading(counterReading(510.0, epochMs(2026, 12, 29, 10, 0, 1), 11_000L))
            assertEquals(1, h.postedNotifications.size)
            assertEquals(dartContent.body, h.postedNotifications.single().body)
            assertEquals(dartContent.body, h.confirmedTracker.lastConfirmedContent?.body)
        }
    }

    @Test
    fun channelParserAcceptsValidCounterDetectorOptionalNullsAndDefaultUnit() {
        val counterParsed = StepDisplayProjectionChannelParser.parse(
            mapOf(
                StepDisplayProjectionChannelParser.ARG_OWNER_USER_ID to OWNER_A,
                StepDisplayProjectionChannelParser.ARG_SESSION_EPOCH to 7L,
                StepDisplayProjectionChannelParser.ARG_ACTIVE_LOCAL_DATE to "2026-12-29",
                StepDisplayProjectionChannelParser.ARG_BASE_ACCUMULATED_STEPS to 5_420,
                StepDisplayProjectionChannelParser.ARG_SENSOR_MODE to HardwareStepSensorEngine.SENSOR_TYPE_COUNTER,
                StepDisplayProjectionChannelParser.ARG_BASE_COUNTER_VALUE to 10_000.0,
                StepDisplayProjectionChannelParser.ARG_BASE_ELAPSED_REALTIME_MS to 120_000L,
                StepDisplayProjectionChannelParser.ARG_HEIGHT_CM to 175.0,
                StepDisplayProjectionChannelParser.ARG_WEIGHT_KG to 70.25,
                StepDisplayProjectionChannelParser.ARG_MEASUREMENT_UNIT to "imperial",
            ),
        )
        assertTrue(counterParsed is StepDisplayProjectionSeedParseResult.Valid)
        val counterSeed = (counterParsed as StepDisplayProjectionSeedParseResult.Valid).seed
        assertEquals(OWNER_A, counterSeed.ownerUserId)
        assertEquals(7L, counterSeed.sessionEpoch)
        assertEquals("2026-12-29", counterSeed.activeLocalDate)
        assertEquals(5_420, counterSeed.baseAccumulatedSteps)
        assertEquals(StepProjectionSensorMode.STEP_COUNTER, counterSeed.sensorMode)
        assertEquals(10_000.0, counterSeed.baseCounterValue!!, 0.0)
        assertEquals(120_000L, counterSeed.baseElapsedRealtimeMs)
        assertEquals(175.0, counterSeed.heightCm!!, 0.0)
        assertEquals(70.25, counterSeed.weightKg!!, 0.0)
        assertEquals(StepMeasurementUnit.IMPERIAL, counterSeed.measurementUnit)

        val detectorParsed = StepDisplayProjectionChannelParser.parse(
            mapOf(
                StepDisplayProjectionChannelParser.ARG_OWNER_USER_ID to OWNER_A,
                StepDisplayProjectionChannelParser.ARG_SESSION_EPOCH to 3,
                StepDisplayProjectionChannelParser.ARG_ACTIVE_LOCAL_DATE to "2026-12-29",
                StepDisplayProjectionChannelParser.ARG_BASE_ACCUMULATED_STEPS to 250,
                StepDisplayProjectionChannelParser.ARG_SENSOR_MODE to HardwareStepSensorEngine.SENSOR_TYPE_DETECTOR,
                StepDisplayProjectionChannelParser.ARG_BASE_COUNTER_VALUE to null,
                StepDisplayProjectionChannelParser.ARG_BASE_ELAPSED_REALTIME_MS to null,
                StepDisplayProjectionChannelParser.ARG_HEIGHT_CM to null,
                StepDisplayProjectionChannelParser.ARG_WEIGHT_KG to null,
                StepDisplayProjectionChannelParser.ARG_MEASUREMENT_UNIT to null,
            ),
        )
        assertTrue(detectorParsed is StepDisplayProjectionSeedParseResult.Valid)
        val detectorSeed = (detectorParsed as StepDisplayProjectionSeedParseResult.Valid).seed
        assertEquals(3L, detectorSeed.sessionEpoch)
        assertEquals(StepProjectionSensorMode.STEP_DETECTOR, detectorSeed.sensorMode)
        assertNull(detectorSeed.baseCounterValue)
        assertNull(detectorSeed.baseElapsedRealtimeMs)
        assertNull(detectorSeed.heightCm)
        assertNull(detectorSeed.weightKg)
        assertEquals(StepMeasurementUnit.METRIC, detectorSeed.measurementUnit)
    }

    @Test
    fun channelParserRejectsMalformedArgsAndTypes() {
        fun baseArgs(): MutableMap<String, Any?> = mutableMapOf(
            StepDisplayProjectionChannelParser.ARG_OWNER_USER_ID to OWNER_A,
            StepDisplayProjectionChannelParser.ARG_SESSION_EPOCH to 1L,
            StepDisplayProjectionChannelParser.ARG_ACTIVE_LOCAL_DATE to "2026-12-29",
            StepDisplayProjectionChannelParser.ARG_BASE_ACCUMULATED_STEPS to 100,
            StepDisplayProjectionChannelParser.ARG_SENSOR_MODE to HardwareStepSensorEngine.SENSOR_TYPE_COUNTER,
            StepDisplayProjectionChannelParser.ARG_BASE_COUNTER_VALUE to 500.0,
            StepDisplayProjectionChannelParser.ARG_BASE_ELAPSED_REALTIME_MS to 10_000L,
            StepDisplayProjectionChannelParser.ARG_HEIGHT_CM to 175.0,
            StepDisplayProjectionChannelParser.ARG_WEIGHT_KG to 70.0,
            StepDisplayProjectionChannelParser.ARG_MEASUREMENT_UNIT to "metric",
        )

        val nullResult = StepDisplayProjectionChannelParser.parse(null)
        assertEquals(
            "invalid_arguments",
            (nullResult as StepDisplayProjectionSeedParseResult.Invalid).statusId,
        )

        val badOwner = StepDisplayProjectionChannelParser.parse(
            baseArgs().apply { put(StepDisplayProjectionChannelParser.ARG_OWNER_USER_ID, 42) },
        )
        assertEquals(
            StepProjectionSeedStatus.INVALID_OWNER.id,
            (badOwner as StepDisplayProjectionSeedParseResult.Invalid).statusId,
        )

        val zeroEpoch = StepDisplayProjectionChannelParser.parse(
            baseArgs().apply { put(StepDisplayProjectionChannelParser.ARG_SESSION_EPOCH, 0L) },
        )
        assertEquals(
            StepProjectionSeedStatus.STALE_SESSION.id,
            (zeroEpoch as StepDisplayProjectionSeedParseResult.Invalid).statusId,
        )

        val badDate = StepDisplayProjectionChannelParser.parse(
            baseArgs().apply { put(StepDisplayProjectionChannelParser.ARG_ACTIVE_LOCAL_DATE, 20261229) },
        )
        assertEquals(
            StepProjectionSeedStatus.INVALID_DATE.id,
            (badDate as StepDisplayProjectionSeedParseResult.Invalid).statusId,
        )

        val floatSteps = StepDisplayProjectionChannelParser.parse(
            baseArgs().apply { put(StepDisplayProjectionChannelParser.ARG_BASE_ACCUMULATED_STEPS, 100.5) },
        )
        assertEquals(
            StepProjectionSeedStatus.INVALID_STEP_BASELINE.id,
            (floatSteps as StepDisplayProjectionSeedParseResult.Invalid).statusId,
        )

        val badSensor = StepDisplayProjectionChannelParser.parse(
            baseArgs().apply { put(StepDisplayProjectionChannelParser.ARG_SENSOR_MODE, "accelerometer") },
        )
        assertEquals(
            StepProjectionSeedStatus.INVALID_COUNTER_BASELINE.id,
            (badSensor as StepDisplayProjectionSeedParseResult.Invalid).statusId,
        )

        val nanCounter = StepDisplayProjectionChannelParser.parse(
            baseArgs().apply { put(StepDisplayProjectionChannelParser.ARG_BASE_COUNTER_VALUE, Double.NaN) },
        )
        assertEquals(
            StepProjectionSeedStatus.INVALID_COUNTER_BASELINE.id,
            (nanCounter as StepDisplayProjectionSeedParseResult.Invalid).statusId,
        )

        val stringElapsed = StepDisplayProjectionChannelParser.parse(
            baseArgs().apply { put(StepDisplayProjectionChannelParser.ARG_BASE_ELAPSED_REALTIME_MS, "10000") },
        )
        assertEquals(
            StepProjectionSeedStatus.INVALID_COUNTER_BASELINE.id,
            (stringElapsed as StepDisplayProjectionSeedParseResult.Invalid).statusId,
        )

        val infHeight = StepDisplayProjectionChannelParser.parse(
            baseArgs().apply { put(StepDisplayProjectionChannelParser.ARG_HEIGHT_CM, Double.POSITIVE_INFINITY) },
        )
        assertEquals(
            StepProjectionSeedStatus.INVALID_MEASUREMENT.id,
            (infHeight as StepDisplayProjectionSeedParseResult.Invalid).statusId,
        )

        val badWeightType = StepDisplayProjectionChannelParser.parse(
            baseArgs().apply { put(StepDisplayProjectionChannelParser.ARG_WEIGHT_KG, "70") },
        )
        assertEquals(
            StepProjectionSeedStatus.INVALID_MEASUREMENT.id,
            (badWeightType as StepDisplayProjectionSeedParseResult.Invalid).statusId,
        )

        val badUnit = StepDisplayProjectionChannelParser.parse(
            baseArgs().apply { put(StepDisplayProjectionChannelParser.ARG_MEASUREMENT_UNIT, "stones") },
        )
        assertEquals(
            StepProjectionSeedStatus.INVALID_MEASUREMENT.id,
            (badUnit as StepDisplayProjectionSeedParseResult.Invalid).statusId,
        )

        val badUnitType = StepDisplayProjectionChannelParser.parse(
            baseArgs().apply { put(StepDisplayProjectionChannelParser.ARG_MEASUREMENT_UNIT, true) },
        )
        assertEquals(
            StepProjectionSeedStatus.INVALID_MEASUREMENT.id,
            (badUnitType as StepDisplayProjectionSeedParseResult.Invalid).statusId,
        )
    }

    @Test
    fun seedStatusWireIdsMatchDartChannelContract() {
        assertEquals("accepted", StepProjectionSeedStatus.ACCEPTED.id)
        assertEquals("invalid_owner", StepProjectionSeedStatus.INVALID_OWNER.id)
        assertEquals("owner_mismatch", StepProjectionSeedStatus.OWNER_MISMATCH.id)
        assertEquals("stale_session", StepProjectionSeedStatus.STALE_SESSION.id)
        assertEquals("invalid_step_baseline", StepProjectionSeedStatus.INVALID_STEP_BASELINE.id)
        assertEquals("invalid_date", StepProjectionSeedStatus.INVALID_DATE.id)
        assertEquals("invalid_measurement", StepProjectionSeedStatus.INVALID_MEASUREMENT.id)
        assertEquals("invalid_counter_baseline", StepProjectionSeedStatus.INVALID_COUNTER_BASELINE.id)
    }

    @Test
    fun spoolAppendFailureSkipsProjectionWithoutUpdatingNotification() {
        val harness = ProjectionHarness()
        assertEquals(
            StepProjectionSeedStatus.ACCEPTED,
            harness.seed(
                StepDisplayProjectionSeed(
                    ownerUserId = OWNER_A,
                    sessionEpoch = harness.confirmedTracker.sessionEpoch,
                    activeLocalDate = "2026-12-29",
                    baseAccumulatedSteps = 500,
                    baseCounterValue = 1_000.0,
                    baseElapsedRealtimeMs = 10_000L,
                    sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                ),
            ),
        )

        harness.spoolFileOps.failNextWrite = true
        val failedResult = harness.handleReading(
            counterReading(1_015.0, epochMs(2026, 12, 29, 10, 0), 15_000L),
        )

        assertNull(failedResult)
        assertEquals(500, harness.projectionTracker.snapshot()?.lastProjectedSteps)
        assertTrue(harness.postedNotifications.isEmpty())
        assertTrue(harness.spool.drain(OWNER_A).entries.isEmpty())

        // Subsequent reading whose spool append succeeds projects normally.
        val recoveredResult = harness.handleReading(
            counterReading(1_020.0, epochMs(2026, 12, 29, 10, 1), 20_000L),
        )
        assertEquals(StepProjectionOutcomeStatus.PROJECTED, recoveredResult?.status)
        assertEquals(520, recoveredResult?.projectedSteps)
        assertEquals(1, harness.postedNotifications.size)
        assertEquals(1, harness.spool.drain(OWNER_A).entries.size)
    }

    @Test
    fun inFlightDispatchAbortedByShouldProceedPreventsStalePostAndPreservesDartUpdate() {
        // Subcase A: Dart posts a leading update and queues a trailing update while a
        // detached projection is in flight -> stale detached dispatch must not post
        // or cancel the newer queued Dart trailing update.
        run {
            val h = ProjectionHarness()
            assertEquals(
                StepProjectionSeedStatus.ACCEPTED,
                h.seed(
                    StepDisplayProjectionSeed(
                        ownerUserId = OWNER_A,
                        sessionEpoch = h.confirmedTracker.sessionEpoch,
                        activeLocalDate = "2026-12-29",
                        baseAccumulatedSteps = 1_000,
                        baseCounterValue = 500.0,
                        baseElapsedRealtimeMs = 10_000L,
                        sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                    ),
                ),
            )
            val dartFirst = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "1,200 steps · Est. 0.86 km",
            )
            val dartSecond = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "1,205 steps · Est. 0.87 km",
            )
            h.onBeforeShowOrUpdate = {
                h.onBeforeShowOrUpdate = null
                h.reconnectFlutter()
                h.dartPushConfirmedNotification(dartFirst.title, dartFirst.body)
                h.scheduler.advanceBy(100L)
                h.dartPushConfirmedNotification(dartSecond.title, dartSecond.body)
            }

            h.handleReading(counterReading(510.0, epochMs(2026, 12, 29, 10, 0, 1), 11_000L))
            assertEquals(1, h.postedNotifications.size)
            assertEquals(dartFirst.body, h.postedNotifications.single().body)
            assertEquals(1, h.scheduler.activeTaskCount)

            h.scheduler.advanceBy(400L)
            assertEquals(2, h.postedNotifications.size)
            assertEquals(dartSecond.body, h.postedNotifications.last().body)
            assertEquals(dartSecond.body, h.confirmedTracker.lastConfirmedContent?.body)
        }

        // Subcase B: Service stops / session epoch bumps between eligibleBefore and
        // showOrUpdate -> shouldProceed aborts without posting even while channel is attached.
        run {
            val h = ProjectionHarness()
            assertEquals(
                StepProjectionSeedStatus.ACCEPTED,
                h.seed(
                    StepDisplayProjectionSeed(
                        ownerUserId = OWNER_A,
                        sessionEpoch = h.confirmedTracker.sessionEpoch,
                        activeLocalDate = "2026-12-29",
                        baseAccumulatedSteps = 1_000,
                        baseCounterValue = 500.0,
                        baseElapsedRealtimeMs = 10_000L,
                        sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                    ),
                ),
            )
            h.onBeforeShowOrUpdate = {
                h.onBeforeShowOrUpdate = null
                h.isServiceRunning = false
                h.servicePhase = BackgroundServiceStartPhase.STOPPED
                h.confirmedTracker.bumpSessionEpoch()
            }

            h.handleReading(counterReading(510.0, epochMs(2026, 12, 29, 10, 0, 1), 11_000L))
            assertTrue(h.postedNotifications.isEmpty())
            assertNull(h.confirmedTracker.lastConfirmedContent)
        }
    }

    @Test
    fun queuedTrailingProjectedUpdateAbortedInFlushWhenShouldProceedTurnsFalse() {
        val harness = ProjectionHarness()
        assertEquals(
            StepProjectionSeedStatus.ACCEPTED,
            harness.seed(
                StepDisplayProjectionSeed(
                    ownerUserId = OWNER_A,
                    sessionEpoch = harness.confirmedTracker.sessionEpoch,
                    activeLocalDate = "2026-12-29",
                    baseAccumulatedSteps = 1_000,
                    baseCounterValue = 500.0,
                    baseElapsedRealtimeMs = 10_000L,
                    sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                ),
            ),
        )

        // Leading update posts immediately.
        harness.handleReading(counterReading(510.0, epochMs(2026, 12, 29, 10, 0, 1), 11_000L))
        assertEquals(1, harness.postedNotifications.size)

        // Second update within 500 ms window is queued with shouldProceed guard.
        harness.scheduler.advanceBy(100L)
        harness.handleReading(counterReading(520.0, epochMs(2026, 12, 29, 10, 0, 2), 12_000L))
        assertEquals(1, harness.scheduler.activeTaskCount)

        // Simulate concurrent invalidation (without calling clearPendingUpdates).
        synchronized(harness.lock) {
            harness.projectionTracker.invalidate()
        }

        // Trailing flush fires, sees shouldProceed == false, and aborts without posting.
        harness.scheduler.advanceBy(500L)
        assertEquals(1, harness.postedNotifications.size)
        assertEquals(0, harness.scheduler.activeTaskCount)
    }

    @Test
    fun notificationContentNormalizeAndPresentationSpecHandleBlankAndTrimmedInputs() {
        val bothBlank = StepNotificationContent.normalize(title = "   ", body = null)
        assertEquals(StepNotificationManager.DEFAULT_TITLE, bothBlank.title)
        assertEquals(StepNotificationManager.FALLBACK_BODY, bothBlank.body)

        val blankTitleOnly = StepNotificationContent.normalize(title = "", body = "  500 steps today  ")
        assertEquals(StepNotificationManager.DEFAULT_TITLE, blankTitleOnly.title)
        assertEquals("500 steps today", blankTitleOnly.body)

        val blankBodyOnly = StepNotificationContent.normalize(title = "  FitTrack  ", body = "   ")
        assertEquals("FitTrack", blankBodyOnly.title)
        assertEquals(StepNotificationManager.FALLBACK_BODY, blankBodyOnly.body)

        val spec = StepNotificationManager.buildPresentationSpec(
            title = "  FitTrack step tracking active  ",
            body = "  5,420 steps · Est. 3.90 km · ~140 kcal  ",
        )
        assertEquals("FitTrack step tracking active", spec.title)
        assertEquals("5,420 steps · Est. 3.90 km · ~140 kcal", spec.contentText)
        assertEquals("5,420 steps · Est. 3.90 km · ~140 kcal", spec.bigText)
        assertTrue(spec.ongoing)
        assertTrue(spec.onlyAlertOnce)
        assertFalse(spec.autoCancel)
        assertEquals(Notification.CATEGORY_STATUS, spec.category)
        assertEquals(Notification.VISIBILITY_PRIVATE, spec.visibility)
        assertEquals(StepNotificationManager.DEFAULT_TITLE, spec.publicTitle)
        assertEquals(StepNotificationManager.PUBLIC_BODY, spec.publicBody)
        assertEquals(Notification.VISIBILITY_PUBLIC, spec.publicVisibility)
    }

    @Test
    fun spoolRemainsIntactWhenShowOrUpdateThrowsSecurityOrRuntimeException() {
        val harness = ProjectionHarness()
        assertEquals(
            StepProjectionSeedStatus.ACCEPTED,
            harness.seed(
                StepDisplayProjectionSeed(
                    ownerUserId = OWNER_A,
                    sessionEpoch = harness.confirmedTracker.sessionEpoch,
                    activeLocalDate = "2026-12-29",
                    baseAccumulatedSteps = 300,
                    baseCounterValue = 1_000.0,
                    baseElapsedRealtimeMs = 10_000L,
                    sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                ),
            ),
        )

        harness.throwOnNextPost = SecurityException("POST_NOTIFICATIONS denied")
        val secResult = harness.handleReading(
            counterReading(1_010.0, epochMs(2026, 12, 29, 10, 0, 1), 11_000L),
        )
        assertEquals(StepProjectionOutcomeStatus.PROJECTED, secResult?.status)
        assertTrue(harness.postedNotifications.isEmpty())

        harness.throwOnNextPost = RuntimeException("NotificationManager failure")
        val rtResult = harness.handleReading(
            counterReading(1_020.0, epochMs(2026, 12, 29, 10, 0, 2), 12_000L),
        )
        assertEquals(StepProjectionOutcomeStatus.PROJECTED, rtResult?.status)
        assertTrue(harness.postedNotifications.isEmpty())

        val drained = harness.spool.drain(OWNER_A)
        assertTrue(drained.succeeded)
        assertEquals(2, drained.entries.size)
        assertEquals(1_010.0, drained.entries[0].rawValue, 0.0)
        assertEquals(1_020.0, drained.entries[1].rawValue, 0.0)
    }

    @Test
    fun inFlightBufferedFallbackProjectsWhenDetachedAndSkipsWhenSpoolFailsOrAttached() {
        val harness = ProjectionHarness()
        assertEquals(
            StepProjectionSeedStatus.ACCEPTED,
            harness.seed(
                StepDisplayProjectionSeed(
                    ownerUserId = OWNER_A,
                    sessionEpoch = harness.confirmedTracker.sessionEpoch,
                    activeLocalDate = "2026-12-29",
                    baseAccumulatedSteps = 700,
                    baseCounterValue = 2_000.0,
                    baseElapsedRealtimeMs = 10_000L,
                    sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                ),
            ),
        )

        // Spool write fails -> no projection, no notification.
        harness.spoolFileOps.failNextWrite = true
        assertFalse(
            harness.handleBufferedFallback(
                counterReading(2_005.0, epochMs(2026, 12, 29, 10, 0, 1), 11_000L),
            ),
        )
        assertTrue(harness.postedNotifications.isEmpty())

        // Detached + spool succeeds -> projects and posts notification.
        assertTrue(
            harness.handleBufferedFallback(
                counterReading(2_015.0, epochMs(2026, 12, 29, 10, 0, 2), 12_000L),
            ),
        )
        assertEquals(1, harness.postedNotifications.size)
        assertEquals("715 steps · Est. 0.51 km", harness.postedNotifications.single().body)

        // Attached liveReadingSink -> spools without projecting.
        harness.liveReadingSink = { _ -> }
        assertTrue(
            harness.handleBufferedFallback(
                counterReading(2_030.0, epochMs(2026, 12, 29, 10, 0, 3), 13_000L),
            ),
        )
        assertEquals(1, harness.postedNotifications.size)
        assertEquals(2, harness.spool.drain(OWNER_A).entries.size)
    }

    @Test
    fun seedDisplayProjectionGuardRejectsStoppedOrFailedServicePhase() {
        val harness = ProjectionHarness()
        val seed = StepDisplayProjectionSeed(
            ownerUserId = OWNER_A,
            sessionEpoch = harness.confirmedTracker.sessionEpoch,
            activeLocalDate = "2026-12-29",
            baseAccumulatedSteps = 400,
            baseCounterValue = 1_000.0,
            baseElapsedRealtimeMs = 10_000L,
            sensorMode = StepProjectionSensorMode.STEP_COUNTER,
        )

        harness.servicePhase = BackgroundServiceStartPhase.STOPPED
        harness.isServiceRunning = false
        assertEquals(StepProjectionSeedStatus.STALE_SESSION, harness.seed(seed))
        assertNull(harness.projectionTracker.snapshot())

        harness.servicePhase = BackgroundServiceStartPhase.FAILED
        harness.isServiceRunning = false
        assertEquals(StepProjectionSeedStatus.STALE_SESSION, harness.seed(seed))
        assertNull(harness.projectionTracker.snapshot())

        harness.servicePhase = BackgroundServiceStartPhase.READY
        harness.isServiceRunning = true
        assertEquals(StepProjectionSeedStatus.ACCEPTED, harness.seed(seed))
        assertNotNull(harness.projectionTracker.snapshot())
    }

    @Test
    fun channelSyncPreservesProjectionForSameConfirmedContentAndInvalidatesOnChange() {
        val harness = ProjectionHarness()
        val confirmed = StepNotificationContent(
            title = StepNotificationManager.DEFAULT_TITLE,
            body = "5,420 steps · Est. 3.90 km",
        )
        harness.confirmedTracker.updateDirect(
            activeOwnerUserId = OWNER_A,
            requestedOwnerUserId = OWNER_A,
            title = confirmed.title,
            body = confirmed.body,
        )
        assertEquals(
            StepProjectionSeedStatus.ACCEPTED,
            harness.seed(
                StepDisplayProjectionSeed(
                    ownerUserId = OWNER_A,
                    sessionEpoch = harness.confirmedTracker.sessionEpoch,
                    activeLocalDate = "2026-12-29",
                    baseAccumulatedSteps = 5_420,
                    baseCounterValue = 10_000.0,
                    baseElapsedRealtimeMs = 120_000L,
                    sensorMode = StepProjectionSensorMode.STEP_COUNTER,
                ),
            ),
        )

        // Mirrors StepTrackingRuntime.syncConfirmedNotificationFromChannel guard.
        fun simulateChannelSync(title: String, body: String, invalidateProjection: Boolean) {
            synchronized(harness.lock) {
                val previous = harness.confirmedTracker.lastConfirmedContent
                val synced = harness.confirmedTracker.syncFromChannel(
                    activeOwnerUserId = OWNER_A,
                    isTrackingEnabled = harness.isTrackingEnabled,
                    servicePhase = harness.servicePhase,
                    serviceOwnerUserId = OWNER_A,
                    restoredFromBoot = false,
                    title = title,
                    body = body,
                )
                if (synced != null && invalidateProjection && synced != previous) {
                    harness.projectionTracker.invalidate()
                }
            }
        }

        // Same confirmed content (e.g. channel repost after dismissal) keeps projection active.
        simulateChannelSync(confirmed.title, confirmed.body, invalidateProjection = true)
        assertNotNull(harness.projectionTracker.snapshot())

        // Changed confirmed content still invalidates the stale projection.
        simulateChannelSync(
            StepNotificationManager.DEFAULT_TITLE,
            "5,500 steps · Est. 3.96 km",
            invalidateProjection = true,
        )
        assertNull(harness.projectionTracker.snapshot())
    }

    @Test
    fun dailyGoalSeedPropagatesToDetachedProjectionSnapshotAndRejectsInvalidGoals() {
        val parsed = StepDisplayProjectionChannelParser.parse(
            mapOf(
                "ownerUserId" to OWNER_A,
                "sessionEpoch" to 1L,
                "activeLocalDate" to "2026-12-29",
                "baseAccumulatedSteps" to 5_000,
                "sensorMode" to HardwareStepSensorEngine.SENSOR_TYPE_COUNTER,
                "baseCounterValue" to 100.0,
                "baseElapsedRealtimeMs" to 1_000L,
                "heightCm" to 175.0,
                "weightKg" to 70.0,
                "measurementUnit" to "metric",
                "dailyGoal" to 10_000,
            ),
        )
        assertTrue(parsed is StepDisplayProjectionSeedParseResult.Valid)
        val validSeed = (parsed as StepDisplayProjectionSeedParseResult.Valid).seed
        assertEquals(10_000, validSeed.dailyGoal)

        // Invalid goal (<= 0 or > 100,000) is rejected cleanly.
        val invalidLow = StepDisplayProjectionChannelParser.parse(
            mapOf(
                "ownerUserId" to OWNER_A,
                "sessionEpoch" to 1L,
                "activeLocalDate" to "2026-12-29",
                "baseAccumulatedSteps" to 5_000,
                "sensorMode" to HardwareStepSensorEngine.SENSOR_TYPE_DETECTOR,
                "dailyGoal" to 0,
            ),
        )
        assertTrue(invalidLow is StepDisplayProjectionSeedParseResult.Invalid)

        val harness = ProjectionHarness(timeZone = UTC)
        assertEquals(
            StepProjectionSeedStatus.ACCEPTED,
            harness.seed(
                validSeed.copy(
                    sessionEpoch = harness.confirmedTracker.sessionEpoch,
                    weightKg = null,
                ),
            ),
        )
        assertEquals(10_000, harness.projectionTracker.snapshot()?.dailyGoal)

        val projected = harness.handleReading(
            counterReading(2_500.0, epochMs(2026, 12, 29, 12, 0), 10_000L),
        )
        assertEquals(StepProjectionOutcomeStatus.PROJECTED, projected?.status)
        val snapshot = projected?.update?.content?.displaySnapshot
        assertNotNull(snapshot)
        assertEquals(7_400, snapshot?.stepCount)
        assertEquals(10_000, snapshot?.dailyGoal)
        assertEquals(74, snapshot?.progressPercent)
        assertEquals(2_600, snapshot?.remainingSteps)
        assertFalse(snapshot?.goalReached == true)
        assertFalse(snapshot?.noGoalState == true)
        // Weight missing -> structured snapshot omits calories completely.
        assertNull(snapshot?.caloriesText)
        assertEquals(snapshot, harness.postedNotifications.last().displaySnapshot)

        // Zero steps with missing weight also omits calories in structured snapshot.
        val zeroMissingWeight = StepNotificationDisplayFormatter.formatNotificationContent(
            steps = 0,
            heightCm = 170.0,
            weightKg = null,
            unit = StepMeasurementUnit.IMPERIAL,
            dailyGoal = null,
        )
        assertNull(zeroMissingWeight.displaySnapshot?.caloriesText)
        assertEquals("0 mi", zeroMissingWeight.displaySnapshot?.distanceText)
        assertTrue(zeroMissingWeight.displaySnapshot?.noGoalState == true)
        assertNull(zeroMissingWeight.displaySnapshot?.progressPercent)
        assertNull(zeroMissingWeight.displaySnapshot?.remainingSteps)
    }

    private fun counterReading(
        value: Double,
        timestampMs: Long,
        elapsedRealtimeMs: Long,
    ): NativeStepReading = NativeStepReading(
        sensorType = HardwareStepSensorEngine.SENSOR_TYPE_COUNTER,
        rawValue = value,
        timestampMs = timestampMs,
        receivedAtMs = timestampMs,
        elapsedRealtimeMs = elapsedRealtimeMs,
        sensorEventTimestampNs = elapsedRealtimeMs * 1_000_000L,
    )

    private fun detectorReading(
        timestampMs: Long,
        elapsedRealtimeMs: Long,
    ): NativeStepReading = NativeStepReading(
        sensorType = HardwareStepSensorEngine.SENSOR_TYPE_DETECTOR,
        rawValue = 1.0,
        timestampMs = timestampMs,
        receivedAtMs = timestampMs,
        elapsedRealtimeMs = elapsedRealtimeMs,
        sensorEventTimestampNs = elapsedRealtimeMs * 1_000_000L,
    )

    private fun epochMs(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        second: Int = 0,
    ): Long {
        val cal = GregorianCalendar(UTC)
        cal.set(year, month - 1, day, hour, minute, second)
        cal.set(GregorianCalendar.MILLISECOND, 0)
        return cal.timeInMillis
    }

    companion object {
        private val UTC: TimeZone = TimeZone.getTimeZone("UTC")
        private const val OWNER_A = "11111111-1111-4111-8111-111111111111"
        private const val OWNER_B = "22222222-2222-4222-8222-222222222222"
    }
}
