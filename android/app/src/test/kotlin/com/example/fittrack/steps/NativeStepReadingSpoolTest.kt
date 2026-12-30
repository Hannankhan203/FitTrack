package com.example.fittrack.steps

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.io.IOException
import java.nio.charset.StandardCharsets
import java.nio.file.AtomicMoveNotSupportedException
import java.nio.file.Files
import java.util.TimeZone

class NativeStepReadingSpoolTest {

    companion object {
        private const val OWNER_A = "123e4567-e89b-42d3-a456-426614174011"
        private const val OWNER_B = "123e4567-e89b-42d3-a456-426614174022"
        private val UTC: TimeZone = TimeZone.getTimeZone("UTC")

        // 2026-12-27T08:00:00.000Z
        private const val DAY_1_08_00_MS = 1_798_358_400_000L
        private const val ONE_HOUR_MS = 3_600_000L
        private const val ONE_DAY_MS = 86_400_000L
    }

    private fun withTempSpoolDir(block: (File) -> Unit) {
        val dir = Files.createTempDirectory("fittrack_spool_test_").toFile()
        try {
            block(dir)
        } finally {
            dir.deleteRecursively()
        }
    }

    private fun spoolFile(dir: File, owner: String): File =
        File(
            dir,
            "${NativeStepReadingSpool.FILE_PREFIX}${owner.lowercase()}${NativeStepReadingSpool.FILE_SUFFIX}",
        )

    private fun counterReading(
        rawValue: Double,
        timestampMs: Long,
        elapsedRealtimeMs: Long,
        receivedAtMs: Long = timestampMs + 50L,
        sensorEventTimestampNs: Long = elapsedRealtimeMs * 1_000_000L,
    ): NativeStepReading = NativeStepReading(
        sensorType = NativeStepReadingSpool.SENSOR_TYPE_COUNTER,
        rawValue = rawValue,
        timestampMs = timestampMs,
        receivedAtMs = receivedAtMs,
        elapsedRealtimeMs = elapsedRealtimeMs,
        sensorEventTimestampNs = sensorEventTimestampNs,
    )

    private fun detectorReading(
        timestampMs: Long,
        elapsedRealtimeMs: Long,
        rawValue: Double = 1.0,
        receivedAtMs: Long = timestampMs + 25L,
        sensorEventTimestampNs: Long = elapsedRealtimeMs * 1_000_000L,
    ): NativeStepReading = NativeStepReading(
        sensorType = NativeStepReadingSpool.SENSOR_TYPE_DETECTOR,
        rawValue = rawValue,
        timestampMs = timestampMs,
        receivedAtMs = receivedAtMs,
        elapsedRealtimeMs = elapsedRealtimeMs,
        sensorEventTimestampNs = sensorEventTimestampNs,
    )

    private class ControllableFileOps(
        private val delegate: SpoolFileOperations = AtomicSpoolFileOperations(),
    ) : SpoolFileOperations {
        var nextWriteException: IOException? = null
        var writeCount: Int = 0

        override fun readBytes(file: File): ByteArray? = delegate.readBytes(file)

        override fun writeAtomic(targetFile: File, content: ByteArray) {
            writeCount += 1
            val failure = nextWriteException
            if (failure != null) {
                nextWriteException = null
                throw failure
            }
            delegate.writeAtomic(targetFile, content)
        }
    }

    @Test
    fun persistsAndReloadsCounterAndDetectorReadingsAcrossReinstantiation() = withTempSpoolDir { dir ->
        val spool1 = NativeStepReadingSpool(dir, timeZoneProvider = { UTC })

        val a1 = spool1.append(
            OWNER_A,
            counterReading(rawValue = 1000.0, timestampMs = DAY_1_08_00_MS, elapsedRealtimeMs = 10_000L),
        )
        val a2 = spool1.append(
            OWNER_A,
            counterReading(
                rawValue = 1250.0,
                timestampMs = DAY_1_08_00_MS + 60_000L,
                elapsedRealtimeMs = 70_000L,
            ),
        )
        val a3 = spool1.append(
            OWNER_A,
            detectorReading(
                timestampMs = DAY_1_08_00_MS + 120_000L,
                elapsedRealtimeMs = 130_000L,
            ),
        )
        val a4 = spool1.append(
            OWNER_A,
            detectorReading(
                timestampMs = DAY_1_08_00_MS + 125_000L,
                elapsedRealtimeMs = 135_000L,
            ),
        )

        assertTrue(a1.succeeded)
        assertTrue(a2.succeeded)
        assertTrue(a3.succeeded)
        assertTrue(a4.succeeded)
        assertEquals(4L, a4.lastSequence)

        // Simulate fresh process creating a new NativeStepReadingSpool pointing at same dir.
        val spool2 = NativeStepReadingSpool(dir, timeZoneProvider = { UTC })
        val meta = spool2.inspect(OWNER_A)
        assertTrue(meta.isHealthy)
        assertEquals(3, meta.entryCount) // counter anchor, counter latest, aggregated detector bucket
        assertEquals(4L, meta.lastSequence)
        assertEquals(0L, meta.lastAcknowledgedSequence)

        val drained = spool2.drain(OWNER_A)
        assertTrue(drained.succeeded)
        assertEquals(3, drained.entries.size)
        assertEquals("step_counter", drained.entries[0].sensorType)
        assertEquals(1000.0, drained.entries[0].rawValue, 0.0)
        assertEquals(1, drained.entries[0].eventCount)
        assertEquals("step_counter", drained.entries[1].sensorType)
        assertEquals(1250.0, drained.entries[1].rawValue, 0.0)
        assertEquals("step_detector", drained.entries[2].sensorType)
        assertEquals(1.0, drained.entries[2].rawValue, 0.0)
        assertEquals(2, drained.entries[2].eventCount)
        assertTrue(drained.entries.all { it.sealed })

        // Subsequent append after process recreation continues monotonic sequence cleanly.
        val a5 = spool2.append(
            OWNER_A,
            counterReading(
                rawValue = 1300.0,
                timestampMs = DAY_1_08_00_MS + 180_000L,
                elapsedRealtimeMs = 190_000L,
            ),
        )
        assertTrue(a5.succeeded)
        assertEquals(5L, a5.lastSequence)
        assertEquals(5L, a5.entry?.sequence)
    }

    @Test
    fun survivesSimulatedProcessDeathAndDeviceRebootWithBootEpochShift() = withTempSpoolDir { dir ->
        val beforeRebootSpool = NativeStepReadingSpool(dir, timeZoneProvider = { UTC })
        assertTrue(
            beforeRebootSpool.append(
                OWNER_A,
                counterReading(
                    rawValue = 5000.0,
                    timestampMs = DAY_1_08_00_MS,
                    elapsedRealtimeMs = 600_000L,
                ),
            ).succeeded,
        )
        assertTrue(
            beforeRebootSpool.append(
                OWNER_A,
                counterReading(
                    rawValue = 5350.0,
                    timestampMs = DAY_1_08_00_MS + ONE_HOUR_MS,
                    elapsedRealtimeMs = 600_000L + ONE_HOUR_MS,
                ),
            ).succeeded,
        )

        // Device reboots 2 hours later: elapsedRealtimeMs restarts near 0 and hardware counter restarts at 120.
        val afterRebootSpool = NativeStepReadingSpool(dir, timeZoneProvider = { UTC })
        val postBoot1 = afterRebootSpool.append(
            OWNER_A,
            counterReading(
                rawValue = 120.0,
                timestampMs = DAY_1_08_00_MS + 2 * ONE_HOUR_MS,
                elapsedRealtimeMs = 15_000L,
            ),
        )
        val postBoot2 = afterRebootSpool.append(
            OWNER_A,
            counterReading(
                rawValue = 320.0,
                timestampMs = DAY_1_08_00_MS + 2 * ONE_HOUR_MS + 60_000L,
                elapsedRealtimeMs = 75_000L,
            ),
        )
        assertTrue(postBoot1.succeeded)
        assertTrue(postBoot2.succeeded)

        val drained = afterRebootSpool.drain(OWNER_A)
        assertTrue(drained.succeeded)
        // Both pre-reboot anchor/latest (5000 -> 5350) AND post-reboot anchor/latest (120 -> 320) preserved!
        assertEquals(4, drained.entries.size)
        assertEquals(5000.0, drained.entries[0].rawValue, 0.0)
        assertEquals(5350.0, drained.entries[1].rawValue, 0.0)
        assertEquals(120.0, drained.entries[2].rawValue, 0.0)
        assertTrue(drained.entries[2].isCounterReset)
        assertEquals(1, drained.entries[2].resetSegment)
        assertEquals(320.0, drained.entries[3].rawValue, 0.0)
        assertEquals(1, drained.entries[3].resetSegment)
    }

    @Test
    fun atomicWriteFailurePreservesPreviousValidSpoolFileByteForByte() = withTempSpoolDir { dir ->
        val fileOps = ControllableFileOps()
        val spool = NativeStepReadingSpool(dir, fileOps = fileOps, timeZoneProvider = { UTC })

        val r1 = spool.append(
            OWNER_A,
            counterReading(rawValue = 200.0, timestampMs = DAY_1_08_00_MS, elapsedRealtimeMs = 5_000L),
        )
        assertTrue(r1.succeeded)
        val target = spoolFile(dir, OWNER_A)
        val bytesBeforeFailure = Files.readAllBytes(target.toPath())

        // 1) Fail on append.
        fileOps.nextWriteException = IOException("simulated crash during rename")
        val failedAppend = spool.append(
            OWNER_A,
            counterReading(
                rawValue = 250.0,
                timestampMs = DAY_1_08_00_MS + 10_000L,
                elapsedRealtimeMs = 15_000L,
            ),
        )
        assertEquals(SpoolOperationStatus.STORAGE_UNAVAILABLE, failedAppend.status)
        assertArrayEquals(bytesBeforeFailure, Files.readAllBytes(target.toPath()))

        // 2) Fail on drain sealing write.
        fileOps.nextWriteException = IOException("simulated fsync failure")
        val failedDrain = spool.drain(OWNER_A)
        assertEquals(SpoolOperationStatus.STORAGE_UNAVAILABLE, failedDrain.status)
        assertArrayEquals(bytesBeforeFailure, Files.readAllBytes(target.toPath()))

        // 3) Drain succeeds once I/O recovers, then fail on acknowledge write.
        val drained = spool.drain(OWNER_A)
        assertTrue(drained.succeeded)
        assertEquals(1, drained.entries.size)
        val bytesAfterSeal = Files.readAllBytes(target.toPath())

        fileOps.nextWriteException = IOException("simulated ack write failure")
        val failedAck = spool.acknowledge(OWNER_A, drained.lastSequence)
        assertEquals(SpoolOperationStatus.STORAGE_UNAVAILABLE, failedAck.status)
        assertArrayEquals(bytesAfterSeal, Files.readAllBytes(target.toPath()))

        // Reading is still durably present and recoverable.
        val redrained = spool.drain(OWNER_A)
        assertTrue(redrained.succeeded)
        assertEquals(1, redrained.entries.size)
        assertEquals(200.0, redrained.entries.single().rawValue, 0.0)
    }

    @Test
    fun corruptTruncatedForeignOwnedDuplicateIdAndUnsupportedSchemaFilesFailClosedWithoutModification() =
        withTempSpoolDir { dir ->
            val spool = NativeStepReadingSpool(dir, timeZoneProvider = { UTC })
            val target = spoolFile(dir, OWNER_A)

            val cases = listOf(
                Pair("truncated_json", "{\"schema_version\":1,\"owner_user_id\":\"$OWNER_A\""),
                Pair("empty_file", ""),
                Pair(
                    "foreign_owner_envelope",
                    "{\"schema_version\":1,\"owner_user_id\":\"$OWNER_B\",\"last_sequence\":0,\"last_acknowledged_sequence\":0,\"entries\":[]}",
                ),
                Pair(
                    "duplicate_reading_ids",
                    """{"schema_version":1,"owner_user_id":"$OWNER_A","last_sequence":2,"last_acknowledged_sequence":0,"entries":[""" +
                        """{"reading_id":"dup","sequence":1,"owner_user_id":"$OWNER_A","sensor_type":"step_counter","raw_value":10.0,"event_count":1,"calendar_date":"2026-12-27","boot_epoch_ms":1798358390000,"reset_segment":0,"is_counter_reset":false,"first_timestamp_ms":$DAY_1_08_00_MS,"timestamp_ms":$DAY_1_08_00_MS,"received_at_ms":$DAY_1_08_00_MS,"elapsed_realtime_ms":10000,"sensor_event_timestamp_ns":10000000000,"sealed":false},""" +
                        """{"reading_id":"dup","sequence":2,"owner_user_id":"$OWNER_A","sensor_type":"step_counter","raw_value":20.0,"event_count":1,"calendar_date":"2026-12-27","boot_epoch_ms":1798358390000,"reset_segment":0,"is_counter_reset":false,"first_timestamp_ms":${DAY_1_08_00_MS + 1000},"timestamp_ms":${DAY_1_08_00_MS + 1000},"received_at_ms":${DAY_1_08_00_MS + 1000},"elapsed_realtime_ms":11000,"sensor_event_timestamp_ns":11000000000,"sealed":false}]}""",
                ),
            )

            for ((label, rawJson) in cases) {
                val rawBytes = rawJson.toByteArray(StandardCharsets.UTF_8)
                Files.write(target.toPath(), rawBytes)

                assertEquals(label, SpoolOperationStatus.CORRUPT_STORAGE, spool.inspect(OWNER_A).status)
                assertEquals(label, SpoolOperationStatus.CORRUPT_STORAGE, spool.drain(OWNER_A).status)
                assertEquals(
                    label,
                    SpoolOperationStatus.CORRUPT_STORAGE,
                    spool.append(
                        OWNER_A,
                        counterReading(100.0, DAY_1_08_00_MS, 5_000L),
                    ).status,
                )
                assertEquals(
                    label,
                    SpoolOperationStatus.CORRUPT_STORAGE,
                    spool.acknowledge(OWNER_A, 1L).status,
                )
                assertArrayEquals(
                    "$label should preserve original file bytes untouched",
                    rawBytes,
                    Files.readAllBytes(target.toPath()),
                )
            }

            // Unsupported future schema version fails closed with UNSUPPORTED_SCHEMA and preserves file.
            val futureSchemaBytes =
                """{"schema_version":99,"owner_user_id":"$OWNER_A","last_sequence":1,"last_acknowledged_sequence":0,"entries":[]}"""
                    .toByteArray(StandardCharsets.UTF_8)
            Files.write(target.toPath(), futureSchemaBytes)

            assertEquals(SpoolOperationStatus.UNSUPPORTED_SCHEMA, spool.inspect(OWNER_A).status)
            assertEquals(SpoolOperationStatus.UNSUPPORTED_SCHEMA, spool.drain(OWNER_A).status)
            assertEquals(
                SpoolOperationStatus.UNSUPPORTED_SCHEMA,
                spool.append(OWNER_A, counterReading(100.0, DAY_1_08_00_MS, 5_000L)).status,
            )
            assertArrayEquals(futureSchemaBytes, Files.readAllBytes(target.toPath()))
        }

    @Test
    fun enforcesStrictOwnerIsolationAndCanonicalUuidValidation() = withTempSpoolDir { dir ->
        val spool = NativeStepReadingSpool(dir, timeZoneProvider = { UTC })

        // Reject invalid/blank owners.
        assertEquals(
            SpoolOperationStatus.INVALID_OWNER,
            spool.append("not-a-uuid", counterReading(10.0, DAY_1_08_00_MS, 1000L)).status,
        )
        assertEquals(SpoolOperationStatus.INVALID_OWNER, spool.drain("  ").status)
        assertEquals(SpoolOperationStatus.INVALID_OWNER, spool.acknowledge(null, 1L).status)

        // Append for Owner A (uppercase UUID normalizes canonically to lowercase).
        val a1 = spool.append(
            OWNER_A.uppercase(),
            counterReading(rawValue = 1000.0, timestampMs = DAY_1_08_00_MS, elapsedRealtimeMs = 10_000L),
        )
        assertTrue(a1.succeeded)
        assertEquals(OWNER_A, a1.entry?.ownerUserId)

        // Append for Owner B.
        val b1 = spool.append(
            OWNER_B,
            counterReading(rawValue = 777.0, timestampMs = DAY_1_08_00_MS, elapsedRealtimeMs = 10_000L),
        )
        assertTrue(b1.succeeded)

        // Owner B drains and acknowledges its own spool; Owner A's spool is untouched.
        val drainedB = spool.drain(OWNER_B)
        assertTrue(drainedB.succeeded)
        assertEquals(1, drainedB.entries.size)
        assertEquals(OWNER_B, drainedB.entries.single().ownerUserId)
        assertEquals(777.0, drainedB.entries.single().rawValue, 0.0)

        val ackB = spool.acknowledge(OWNER_B, drainedB.lastSequence)
        assertTrue(ackB.succeeded)
        assertEquals(1, ackB.acknowledgedCount)

        // Owner A still has its full unacknowledged spool intact.
        val drainedA = spool.drain(OWNER_A)
        assertTrue(drainedA.succeeded)
        assertEquals(1, drainedA.entries.size)
        assertEquals(OWNER_A, drainedA.entries.single().ownerUserId)
        assertEquals(1000.0, drainedA.entries.single().rawValue, 0.0)
    }

    @Test
    fun compactsCounterReadingsAcrossMultipleDaysResetsAndLargeStepSpans() = withTempSpoolDir { dir ->
        val spool = NativeStepReadingSpool(dir, timeZoneProvider = { UTC })

        // Day 1: 500 -> 600 -> 700 -> 850 (same segment, compacts to anchor 500 + latest 850).
        for ((index, value) in listOf(500.0, 600.0, 700.0, 850.0).withIndex()) {
            val res = spool.append(
                OWNER_A,
                counterReading(
                    rawValue = value,
                    timestampMs = DAY_1_08_00_MS + index * 60_000L,
                    elapsedRealtimeMs = 10_000L + index * 60_000L,
                ),
            )
            assertTrue(res.succeeded)
        }

        // Day 1 same-day counter reset: drops to 10 -> 40 -> 90 (new resetSegment=1, compacts to 10 + 90).
        for ((index, value) in listOf(10.0, 40.0, 90.0).withIndex()) {
            val res = spool.append(
                OWNER_A,
                counterReading(
                    rawValue = value,
                    timestampMs = DAY_1_08_00_MS + (10 + index) * 60_000L,
                    elapsedRealtimeMs = 10_000L + (10 + index) * 60_000L,
                ),
            )
            assertTrue(res.succeeded)
        }

        // Day 2: large walk spanning 65,000 steps (> 40,000 maxCompactedCounterStepSpan)
        // 100 -> 25,000 -> 45,000 -> 65,100 must preserve intermediate anchor so no single delta > 40,000.
        val day2Start = DAY_1_08_00_MS + ONE_DAY_MS
        val day2ElapsedStart = 10_000L + ONE_DAY_MS
        for ((index, value) in listOf(100.0, 25_000.0, 45_000.0, 65_100.0).withIndex()) {
            val res = spool.append(
                OWNER_A,
                counterReading(
                    rawValue = value,
                    timestampMs = day2Start + index * 60_000L,
                    elapsedRealtimeMs = day2ElapsedStart + index * 60_000L,
                ),
            )
            assertTrue(res.succeeded)
        }

        val drained = spool.drain(OWNER_A)
        assertTrue(drained.succeeded)
        val day1Entries = drained.entries.filter { it.calendarDate == "2026-12-27" }
        val day2Entries = drained.entries.filter { it.calendarDate == "2026-12-28" }

        // Day 1: [500, 850] for segment 0 and [10, 90] for segment 1.
        assertEquals(listOf(500.0, 850.0, 10.0, 90.0), day1Entries.map { it.rawValue })
        assertEquals(listOf(0, 0, 1, 1), day1Entries.map { it.resetSegment })
        assertTrue(day1Entries[2].isCounterReset)

        // Day 2: anchor 100.0, intermediate anchor 25_000.0 (since 45_000 - 100 > 40_000),
        // intermediate anchor 45_000.0 (since 65_100 - 25_000 > 40_000), latest 65_100.0.
        assertEquals(100.0, day2Entries.first().rawValue, 0.0)
        assertEquals(65_100.0, day2Entries.last().rawValue, 0.0)
        for (i in 1 until day2Entries.size) {
            val delta = day2Entries[i].rawValue - day2Entries[i - 1].rawValue
            assertTrue(
                "Adjacent compacted counter delta ($delta) must stay <= 40,000",
                delta <= NativeStepReadingSpool.DEFAULT_MAX_COMPACTED_COUNTER_STEP_SPAN,
            )
        }
    }

    @Test
    fun aggregatesUnsealedDetectorEventsAndSealsOnDrainWithoutMutatingDeliveredBuckets() =
        withTempSpoolDir { dir ->
            val spool = NativeStepReadingSpool(dir, timeZoneProvider = { UTC })

            // 3 consecutive detector steps on Day 1 same boot -> 1 bucket with eventCount = 3.
            for (i in 0 until 3) {
                val res = spool.append(
                    OWNER_A,
                    detectorReading(
                        timestampMs = DAY_1_08_00_MS + i * 1_000L,
                        elapsedRealtimeMs = 20_000L + i * 1_000L,
                    ),
                )
                assertTrue(res.succeeded)
            }

            // 2 detector steps on Day 2 -> separate bucket with eventCount = 2.
            for (i in 0 until 2) {
                val res = spool.append(
                    OWNER_A,
                    detectorReading(
                        timestampMs = DAY_1_08_00_MS + ONE_DAY_MS + i * 1_000L,
                        elapsedRealtimeMs = 20_000L + ONE_DAY_MS + i * 1_000L,
                    ),
                )
                assertTrue(res.succeeded)
            }

            // Drain seals both buckets.
            val firstDrain = spool.drain(OWNER_A)
            assertTrue(firstDrain.succeeded)
            assertEquals(2, firstDrain.entries.size)
            assertEquals(3, firstDrain.entries[0].eventCount)
            assertEquals(1.0, firstDrain.entries[0].rawValue, 0.0)
            assertEquals("2026-12-27", firstDrain.entries[0].calendarDate)
            assertEquals(2, firstDrain.entries[1].eventCount)
            assertEquals("2026-12-28", firstDrain.entries[1].calendarDate)
            assertTrue(firstDrain.entries.all { it.sealed })
            val sealedWatermark = firstDrain.lastSequence

            // New detector event arrives on Day 2 BEFORE the previous drain is acknowledged.
            // Must create a NEW bucket instead of mutating the sealed bucket!
            val postSeal = spool.append(
                OWNER_A,
                detectorReading(
                    timestampMs = DAY_1_08_00_MS + ONE_DAY_MS + 10_000L,
                    elapsedRealtimeMs = 20_000L + ONE_DAY_MS + 10_000L,
                ),
            )
            assertTrue(postSeal.succeeded)

            // Acknowledge up to the sealed watermark: only the sealed buckets are removed,
            // and the post-seal event remains durably preserved!
            val ack = spool.acknowledge(OWNER_A, sealedWatermark)
            assertTrue(ack.succeeded)
            assertEquals(2, ack.acknowledgedCount)
            assertEquals(1, ack.remainingCount)

            val secondDrain = spool.drain(OWNER_A)
            assertTrue(secondDrain.succeeded)
            assertEquals(1, secondDrain.entries.size)
            assertEquals(1, secondDrain.entries.single().eventCount)
            assertNotEquals(firstDrain.entries[1].readingId, secondDrain.entries.single().readingId)
        }

    @Test
    fun handlesDuplicateCounterDeliveryRepeatedDrainAndIdempotentAck() = withTempSpoolDir { dir ->
        val spool = NativeStepReadingSpool(dir, timeZoneProvider = { UTC })
        val sample = counterReading(
            rawValue = 400.0,
            timestampMs = DAY_1_08_00_MS,
            elapsedRealtimeMs = 5_000L,
        )

        val first = spool.append(OWNER_A, sample)
        val duplicate = spool.append(OWNER_A, sample)
        assertTrue(first.succeeded)
        assertTrue(duplicate.succeeded)
        assertEquals(1L, first.lastSequence)
        assertEquals(1L, duplicate.lastSequence)
        assertEquals(1, duplicate.entryCount)

        // Repeated drain before ack returns identical sealed entries.
        val drain1 = spool.drain(OWNER_A)
        val drain2 = spool.drain(OWNER_A)
        assertTrue(drain1.succeeded)
        assertTrue(drain2.succeeded)
        assertEquals(drain1.entries, drain2.entries)

        val readingId = drain1.entries.single().readingId
        val ack1 = spool.acknowledge(OWNER_A, drain1.lastSequence, expectedLastReadingId = readingId)
        assertTrue(ack1.succeeded)
        assertEquals(1, ack1.acknowledgedCount)
        assertEquals(1L, ack1.lastAcknowledgedSequence)
        assertEquals(0, ack1.remainingCount)

        // Idempotent duplicate ack for exact same watermark succeeds with acknowledgedCount == 0.
        val ack2 = spool.acknowledge(OWNER_A, drain1.lastSequence, expectedLastReadingId = readingId)
        assertTrue(ack2.succeeded)
        assertEquals(0, ack2.acknowledgedCount)
        assertEquals(1L, ack2.lastAcknowledgedSequence)
    }

    @Test
    fun rejectsStaleFutureNonPositiveMismatchedReadingIdAndForeignOwnerAcksWithoutDataLoss() =
        withTempSpoolDir { dir ->
            val spool = NativeStepReadingSpool(dir, timeZoneProvider = { UTC })

            val r1 = spool.append(
                OWNER_A,
                counterReading(100.0, DAY_1_08_00_MS, 5_000L),
            )
            val r2 = spool.append(
                OWNER_A,
                counterReading(150.0, DAY_1_08_00_MS + 60_000L, 65_000L),
            )
            assertTrue(r1.succeeded && r2.succeeded)

            // Non-positive sequence rejected.
            assertEquals(SpoolOperationStatus.INVALID_SEQUENCE, spool.acknowledge(OWNER_A, 0L).status)
            assertEquals(SpoolOperationStatus.INVALID_SEQUENCE, spool.acknowledge(OWNER_A, -5L).status)

            // Future sequence rejected.
            assertEquals(SpoolOperationStatus.INVALID_SEQUENCE, spool.acknowledge(OWNER_A, 99L).status)

            // Mismatched expectedLastReadingId rejected.
            assertEquals(
                SpoolOperationStatus.INVALID_SEQUENCE,
                spool.acknowledge(OWNER_A, 2L, expectedLastReadingId = "wrong-id").status,
            )

            // Foreign owner ack does not touch Owner A.
            assertEquals(
                SpoolOperationStatus.INVALID_SEQUENCE,
                spool.acknowledge(OWNER_B, 2L).status,
            )
            assertEquals(2, spool.inspect(OWNER_A).entryCount)

            // Ack sequence 2 validly, then verify stale sequence 1 is rejected.
            val drained = spool.drain(OWNER_A)
            val validAck = spool.acknowledge(
                OWNER_A,
                2L,
                expectedLastReadingId = drained.entries.last().readingId,
            )
            assertTrue(validAck.succeeded)
            assertEquals(2, validAck.acknowledgedCount)

            val staleAck = spool.acknowledge(OWNER_A, 1L)
            assertEquals(SpoolOperationStatus.STALE_SEQUENCE, staleAck.status)
            assertEquals(2L, staleAck.lastAcknowledgedSequence)
        }

    @Test
    fun enforcesEntryByteAndNoSpaceStorageExhaustionLimitsWithoutTruncatingPriorData() =
        withTempSpoolDir { dir ->
            // 1) Entry limit enforcement (maxEntries = 2, across 3 distinct days so they don't compact).
            val entryBounded = NativeStepReadingSpool(
                File(dir, "entry_limit"),
                timeZoneProvider = { UTC },
                maxEntries = 2,
            )
            assertTrue(
                entryBounded.append(
                    OWNER_A,
                    counterReading(100.0, DAY_1_08_00_MS, 5_000L),
                ).succeeded,
            )
            assertTrue(
                entryBounded.append(
                    OWNER_A,
                    counterReading(200.0, DAY_1_08_00_MS + ONE_DAY_MS, 5_000L + ONE_DAY_MS),
                ).succeeded,
            )
            val thirdEntry = entryBounded.append(
                OWNER_A,
                counterReading(300.0, DAY_1_08_00_MS + 2 * ONE_DAY_MS, 5_000L + 2 * ONE_DAY_MS),
            )
            assertEquals(SpoolOperationStatus.STORAGE_EXHAUSTED, thirdEntry.status)
            val preservedEntryDrain = entryBounded.drain(OWNER_A)
            assertTrue(preservedEntryDrain.succeeded)
            assertEquals(listOf(100.0, 200.0), preservedEntryDrain.entries.map { it.rawValue })

            // 2) Byte limit enforcement (maxBytes = 700 fits 1 entry, rejects 2nd).
            val byteBounded = NativeStepReadingSpool(
                File(dir, "byte_limit"),
                timeZoneProvider = { UTC },
                maxBytes = 700,
            )
            assertTrue(
                byteBounded.append(
                    OWNER_A,
                    counterReading(100.0, DAY_1_08_00_MS, 5_000L),
                ).succeeded,
            )
            val overBytes = byteBounded.append(
                OWNER_A,
                counterReading(200.0, DAY_1_08_00_MS + ONE_DAY_MS, 5_000L + ONE_DAY_MS),
            )
            assertEquals(SpoolOperationStatus.STORAGE_EXHAUSTED, overBytes.status)
            assertEquals(1, byteBounded.inspect(OWNER_A).entryCount)

            // 3) OS ENOSPC / No space left on device IOException maps to STORAGE_EXHAUSTED and preserves prior file.
            val fileOps = ControllableFileOps()
            val enospcSpool = NativeStepReadingSpool(
                File(dir, "enospc"),
                fileOps = fileOps,
                timeZoneProvider = { UTC },
            )
            assertTrue(
                enospcSpool.append(
                    OWNER_A,
                    counterReading(500.0, DAY_1_08_00_MS, 5_000L),
                ).succeeded,
            )
            fileOps.nextWriteException = IOException("write failed: ENOSPC (No space left on device)")
            val enospcResult = enospcSpool.append(
                OWNER_A,
                counterReading(600.0, DAY_1_08_00_MS + 10_000L, 15_000L),
            )
            assertEquals(SpoolOperationStatus.STORAGE_EXHAUSTED, enospcResult.status)
            assertNotNull(enospcResult.message)
            val preservedEnospc = enospcSpool.drain(OWNER_A)
            assertTrue(preservedEnospc.succeeded)
            assertEquals(listOf(500.0), preservedEnospc.entries.map { it.rawValue })
        }

    @Test
    fun unsupportedAtomicMoveFailsClosedOnAppendDrainSealingAndAckWithoutLosingEntries() =
        withTempSpoolDir { dir ->
            var failAtomicMove = false
            val observedTempFiles = mutableListOf<File>()
            var dirSyncCount = 0

            val fileOps = AtomicSpoolFileOperations(
                atomicMover = { source, target ->
                    assertEquals(
                        "Temporary file must be created in the target spool's parent directory",
                        target.parentFile,
                        source.parentFile,
                    )
                    assertTrue("Temporary file must exist before atomic move", source.exists())
                    observedTempFiles.add(source)
                    if (failAtomicMove) {
                        throw AtomicMoveNotSupportedException(
                            source.absolutePath,
                            target.absolutePath,
                            "Atomic move unsupported by test filesystem",
                        )
                    }
                    AtomicSpoolFileOperations.defaultAtomicMove(source, target)
                },
                directorySyncer = { directory ->
                    assertEquals(dir, directory)
                    dirSyncCount += 1
                    AtomicSpoolFileOperations.defaultBestEffortSyncDirectory(directory)
                },
            )
            val spool = NativeStepReadingSpool(dir, fileOps = fileOps, timeZoneProvider = { UTC })

            // Seed Owner A and Owner B with valid spools first.
            assertTrue(
                spool.append(
                    OWNER_A,
                    counterReading(1000.0, DAY_1_08_00_MS, 10_000L),
                ).succeeded,
            )
            assertTrue(
                spool.append(
                    OWNER_B,
                    counterReading(7000.0, DAY_1_08_00_MS, 10_000L),
                ).succeeded,
            )
            val ownerAFile = spoolFile(dir, OWNER_A)
            val ownerBFile = spoolFile(dir, OWNER_B)
            val ownerABytesBefore = Files.readAllBytes(ownerAFile.toPath())
            val ownerBBytesBefore = Files.readAllBytes(ownerBFile.toPath())
            val dirSyncCountBeforeFailures = dirSyncCount

            // 1) Unsupported atomic move during append must fail safely, never fall back,
            // preserve Owner A and Owner B byte-for-byte, and delete only its temp file.
            failAtomicMove = true
            val failedAppend = spool.append(
                OWNER_A,
                counterReading(1250.0, DAY_1_08_00_MS + 60_000L, 70_000L),
            )
            assertFalse(failedAppend.succeeded)
            assertEquals(SpoolOperationStatus.STORAGE_UNAVAILABLE, failedAppend.status)
            assertEquals(1, failedAppend.entryCount)
            assertEquals(1L, failedAppend.lastSequence)
            assertArrayEquals(ownerABytesBefore, Files.readAllBytes(ownerAFile.toPath()))
            assertArrayEquals(ownerBBytesBefore, Files.readAllBytes(ownerBFile.toPath()))
            assertFalse(
                "Failed append temp file must be cleaned up",
                observedTempFiles.last().exists(),
            )
            assertEquals(
                "Parent directory sync must not run after failed atomic move",
                dirSyncCountBeforeFailures,
                dirSyncCount,
            )

            // 2) Unsupported atomic move during drain-sealing must fail safely and preserve entries.
            val failedDrain = spool.drain(OWNER_A)
            assertFalse(failedDrain.succeeded)
            assertEquals(SpoolOperationStatus.STORAGE_UNAVAILABLE, failedDrain.status)
            assertTrue(failedDrain.entries.isEmpty())
            assertArrayEquals(ownerABytesBefore, Files.readAllBytes(ownerAFile.toPath()))
            assertArrayEquals(ownerBBytesBefore, Files.readAllBytes(ownerBFile.toPath()))
            assertFalse(
                "Failed drain-sealing temp file must be cleaned up",
                observedTempFiles.last().exists(),
            )
            assertEquals(dirSyncCountBeforeFailures, dirSyncCount)

            // 3) Re-enable atomic move to seal via drain, then fail atomic move during acknowledge.
            failAtomicMove = false
            val sealedDrain = spool.drain(OWNER_A)
            assertTrue(sealedDrain.succeeded)
            assertEquals(1, sealedDrain.entries.size)
            assertEquals(1000.0, sealedDrain.entries.single().rawValue, 0.0)
            assertTrue(sealedDrain.entries.single().sealed)
            val ownerABytesAfterSeal = Files.readAllBytes(ownerAFile.toPath())
            val dirSyncCountAfterSeal = dirSyncCount
            assertEquals(dirSyncCountBeforeFailures + 1, dirSyncCountAfterSeal)

            failAtomicMove = true
            val failedAck = spool.acknowledge(OWNER_A, sealedDrain.lastSequence)
            assertFalse(failedAck.succeeded)
            assertEquals(SpoolOperationStatus.STORAGE_UNAVAILABLE, failedAck.status)
            assertEquals(0, failedAck.acknowledgedCount)
            assertEquals(0L, failedAck.lastAcknowledgedSequence)
            assertEquals(1, failedAck.remainingCount)
            assertArrayEquals(ownerABytesAfterSeal, Files.readAllBytes(ownerAFile.toPath()))
            assertArrayEquals(ownerBBytesBefore, Files.readAllBytes(ownerBFile.toPath()))
            assertFalse(
                "Failed ack temp file must be cleaned up",
                observedTempFiles.last().exists(),
            )
            assertEquals(dirSyncCountAfterSeal, dirSyncCount)

            // Verify zero stray temporary files remain and both owners' entries are intact.
            val leftoverTemps = dir.listFiles()?.filter { it.name.contains(".tmp.") }.orEmpty()
            assertTrue("Expected no lingering temporary files, found: $leftoverTemps", leftoverTemps.isEmpty())

            failAtomicMove = false
            val recoveredA = spool.drain(OWNER_A)
            assertTrue(recoveredA.succeeded)
            assertEquals(listOf(1000.0), recoveredA.entries.map { it.rawValue })
            val recoveredB = spool.drain(OWNER_B)
            assertTrue(recoveredB.succeeded)
            assertEquals(listOf(7000.0), recoveredB.entries.map { it.rawValue })
        }

    @Test
    fun simulatedAtomicMoveFailureCleansOnlyOwnTempFileWithoutTouchingOtherOwnersOrUnrelatedFiles() =
        withTempSpoolDir { dir ->
            val targetA = spoolFile(dir, OWNER_A)
            val targetB = spoolFile(dir, OWNER_B)
            val otherOwnerTemp = File(dir, "${targetB.name}.tmp.unrelated")
            val originalA = "owner-a-original-bytes".toByteArray(StandardCharsets.UTF_8)
            val originalB = "owner-b-original-bytes".toByteArray(StandardCharsets.UTF_8)
            val otherTempBytes = "owner-b-in-flight-temp".toByteArray(StandardCharsets.UTF_8)

            val defaultOps = AtomicSpoolFileOperations()
            defaultOps.writeAtomic(targetA, originalA)
            defaultOps.writeAtomic(targetB, originalB)
            Files.write(otherOwnerTemp.toPath(), otherTempBytes)

            var createdTempForA: File? = null
            val failingMoveOps = AtomicSpoolFileOperations(
                atomicMover = { source, target ->
                    assertEquals(dir, source.parentFile)
                    assertEquals(targetA, target)
                    createdTempForA = source
                    throw IOException("Simulated atomic move I/O error")
                },
            )

            var threw = false
            try {
                failingMoveOps.writeAtomic(
                    targetA,
                    "owner-a-replacement-bytes".toByteArray(StandardCharsets.UTF_8),
                )
            } catch (_: IOException) {
                threw = true
            }

            assertTrue("Expected writeAtomic to propagate IOException on move failure", threw)
            assertNotNull(createdTempForA)
            assertFalse(
                "Only the failed operation's temp file must be removed",
                createdTempForA!!.exists(),
            )
            assertArrayEquals(originalA, Files.readAllBytes(targetA.toPath()))
            assertArrayEquals(originalB, Files.readAllBytes(targetB.toPath()))
            assertTrue("Other owner's temp file must not be touched", otherOwnerTemp.exists())
            assertArrayEquals(otherTempBytes, Files.readAllBytes(otherOwnerTemp.toPath()))

            // Subsequent successful atomic replacement updates targetA cleanly and leaves no temp file.
            val replacementA = "owner-a-committed-bytes".toByteArray(StandardCharsets.UTF_8)
            defaultOps.writeAtomic(targetA, replacementA)
            assertArrayEquals(replacementA, Files.readAllBytes(targetA.toPath()))
            assertArrayEquals(originalB, Files.readAllBytes(targetB.toPath()))
            assertTrue(
                dir.listFiles()?.none { it.name.startsWith("${targetA.name}.tmp.") } == true,
            )
        }

    @Test
    fun duplicateStepDetectorCallbacksDoNotDoubleCountBeforeOrAfterSealing() =
        withTempSpoolDir { dir ->
            val fileOps = ControllableFileOps()
            val spool = NativeStepReadingSpool(dir, fileOps = fileOps, timeZoneProvider = { UTC })

            val firstStep = detectorReading(
                timestampMs = DAY_1_08_00_MS,
                elapsedRealtimeMs = 10_000L,
                sensorEventTimestampNs = 10_000_123_456L,
            )
            val firstAppend = spool.append(OWNER_A, firstStep)
            assertTrue(firstAppend.succeeded)
            assertEquals(1, firstAppend.entryCount)
            assertEquals(1L, firstAppend.lastSequence)
            val writesAfterFirst = fileOps.writeCount

            // Exact duplicate hardware callback must not increment eventCount or rewrite disk.
            val duplicateAppend = spool.append(OWNER_A, firstStep)
            assertTrue(duplicateAppend.succeeded)
            assertEquals(1, duplicateAppend.entryCount)
            assertEquals(1L, duplicateAppend.lastSequence)
            assertEquals(writesAfterFirst, fileOps.writeCount)

            // Distinct subsequent detector step aggregates cleanly to eventCount == 2.
            val secondStep = detectorReading(
                timestampMs = DAY_1_08_00_MS + 1_000L,
                elapsedRealtimeMs = 11_000L,
                sensorEventTimestampNs = 11_000_654_321L,
            )
            val secondAppend = spool.append(OWNER_A, secondStep)
            assertTrue(secondAppend.succeeded)
            assertEquals(1, secondAppend.entryCount)
            assertEquals(2L, secondAppend.lastSequence)

            val sealedDrain = spool.drain(OWNER_A)
            assertTrue(sealedDrain.succeeded)
            assertEquals(1, sealedDrain.entries.size)
            assertEquals(2, sealedDrain.entries.single().eventCount)
            assertTrue(sealedDrain.entries.single().sealed)
            val writesAfterSeal = fileOps.writeCount

            // Exact duplicate of the sealed tail callback must also be deduplicated.
            val duplicateAfterSeal = spool.append(OWNER_A, secondStep)
            assertTrue(duplicateAfterSeal.succeeded)
            assertEquals(1, duplicateAfterSeal.entryCount)
            assertEquals(2L, duplicateAfterSeal.lastSequence)
            assertEquals(writesAfterSeal, fileOps.writeCount)

            // A brand-new detector step after sealing allocates a new entry with eventCount == 1.
            val thirdStep = detectorReading(
                timestampMs = DAY_1_08_00_MS + 2_000L,
                elapsedRealtimeMs = 12_000L,
                sensorEventTimestampNs = 12_000_999_000L,
            )
            val thirdAppend = spool.append(OWNER_A, thirdStep)
            assertTrue(thirdAppend.succeeded)
            assertEquals(2, thirdAppend.entryCount)
            assertEquals(3L, thirdAppend.lastSequence)

            val finalDrain = spool.drain(OWNER_A)
            assertTrue(finalDrain.succeeded)
            assertEquals(listOf(2, 1), finalDrain.entries.map { it.eventCount })
        }

    @Test
    fun detectorAggregationStopsAcrossLocalHourBoundary() = withTempSpoolDir { dir ->
        val spool = NativeStepReadingSpool(dir, timeZoneProvider = { UTC })
        val endOfHour = DAY_1_08_00_MS + ONE_HOUR_MS - 5_000L // 08:59:55Z
        val startOfNextHour = DAY_1_08_00_MS + ONE_HOUR_MS + 5_000L // 09:00:05Z

        assertTrue(
            spool.append(
                OWNER_A,
                detectorReading(timestampMs = endOfHour, elapsedRealtimeMs = 100_000L),
            ).succeeded,
        )
        // Only 10s elapsed (< 15s gap), yet crosses 08:59 -> 09:00 local boundary.
        assertTrue(
            spool.append(
                OWNER_A,
                detectorReading(timestampMs = startOfNextHour, elapsedRealtimeMs = 110_000L),
            ).succeeded,
        )

        val drained = spool.drain(OWNER_A)
        assertTrue(drained.succeeded)
        assertEquals(2, drained.entries.size)
        assertEquals(1, drained.entries[0].eventCount)
        assertEquals(endOfHour, drained.entries[0].firstTimestampMs)
        assertEquals(endOfHour, drained.entries[0].timestampMs)
        assertEquals(1, drained.entries[1].eventCount)
        assertEquals(startOfNextHour, drained.entries[1].firstTimestampMs)
        assertEquals(startOfNextHour, drained.entries[1].timestampMs)
    }

    @Test
    fun detectorAggregationStopsAcrossInactivityGapWithinSameHour() = withTempSpoolDir { dir ->
        val spool = NativeStepReadingSpool(
            dir,
            timeZoneProvider = { UTC },
            detectorInactivityGapMs = NativeStepReadingSpool.DEFAULT_DETECTOR_INACTIVITY_GAP_MS,
        )

        val t0 = DAY_1_08_00_MS + 10_000L
        val t1 = t0 + 10_000L // within 15s gap -> aggregates into first bucket
        val t2 = t1 + 16_000L // > 15s gap -> starts a new walking bout bucket

        assertTrue(spool.append(OWNER_A, detectorReading(t0, elapsedRealtimeMs = 10_000L)).succeeded)
        assertTrue(spool.append(OWNER_A, detectorReading(t1, elapsedRealtimeMs = 20_000L)).succeeded)
        assertTrue(spool.append(OWNER_A, detectorReading(t2, elapsedRealtimeMs = 36_000L)).succeeded)

        val drained = spool.drain(OWNER_A)
        assertTrue(drained.succeeded)
        assertEquals(2, drained.entries.size)
        assertEquals(2, drained.entries[0].eventCount)
        assertEquals(t0, drained.entries[0].firstTimestampMs)
        assertEquals(t1, drained.entries[0].timestampMs)
        assertEquals(1, drained.entries[1].eventCount)
        assertEquals(t2, drained.entries[1].firstTimestampMs)
        assertEquals(t2, drained.entries[1].timestampMs)
    }

    @Test
    fun counterCompactionPreservesLocalHourBoundaryAnchors() = withTempSpoolDir { dir ->
        val spool = NativeStepReadingSpool(
            dir,
            timeZoneProvider = { UTC },
            maxCompactedCounterStepSpan = 10_000.0,
        )

        val readings = listOf(
            counterReading(100.0, DAY_1_08_00_MS, 10_000L),
            counterReading(140.0, DAY_1_08_00_MS + 15 * 60_000L, 10_000L + 15 * 60_000L),
            counterReading(180.0, DAY_1_08_00_MS + 45 * 60_000L, 10_000L + 45 * 60_000L),
            counterReading(220.0, DAY_1_08_00_MS + ONE_HOUR_MS + 10 * 60_000L, 10_000L + ONE_HOUR_MS + 10 * 60_000L),
            counterReading(260.0, DAY_1_08_00_MS + ONE_HOUR_MS + 35 * 60_000L, 10_000L + ONE_HOUR_MS + 35 * 60_000L),
            counterReading(300.0, DAY_1_08_00_MS + 2 * ONE_HOUR_MS + 5 * 60_000L, 10_000L + 2 * ONE_HOUR_MS + 5 * 60_000L),
        )
        for (reading in readings) {
            assertTrue(spool.append(OWNER_A, reading).succeeded)
        }

        val drained = spool.drain(OWNER_A)
        assertTrue(drained.succeeded)
        // Expected kept entries: 08:00 (100), 08:45 (180), 09:10 (220), 09:35 (260), 10:05 (300).
        // The interior same-hour sample 08:15 (140) is compacted away.
        assertEquals(listOf(100.0, 180.0, 220.0, 260.0, 300.0), drained.entries.map { it.rawValue })
    }

    @Test
    fun firstTimestampMsRoundTripsThroughPersistenceAndChannelMap() = withTempSpoolDir { dir ->
        val t0 = DAY_1_08_00_MS + 5_000L
        val t1 = DAY_1_08_00_MS + 12_000L
        val t2 = DAY_1_08_00_MS + 19_000L

        val writerSpool = NativeStepReadingSpool(dir, timeZoneProvider = { UTC })
        assertTrue(writerSpool.append(OWNER_A, detectorReading(t0, elapsedRealtimeMs = 10_000L)).succeeded)
        assertTrue(writerSpool.append(OWNER_A, detectorReading(t1, elapsedRealtimeMs = 17_000L)).succeeded)
        assertTrue(writerSpool.append(OWNER_A, detectorReading(t2, elapsedRealtimeMs = 24_000L)).succeeded)

        // Reload from disk using a fresh spool instance.
        val readerSpool = NativeStepReadingSpool(dir, timeZoneProvider = { UTC })
        val drained = readerSpool.drain(OWNER_A)
        assertTrue(drained.succeeded)
        assertEquals(1, drained.entries.size)

        val entry = drained.entries.single()
        assertEquals(3, entry.eventCount)
        assertEquals(t0, entry.firstTimestampMs)
        assertEquals(t2, entry.timestampMs)

        val channelMap = BufferedStepReading.fromSpoolEntry(entry).toChannelMap()
        assertEquals(t0, channelMap["firstTimestampMs"])
        assertEquals(t2, channelMap["timestampMs"])
        assertEquals(3, channelMap["eventCount"])
    }

    @Test
    fun capacityFallbackRelaxesHourlyAnchorsBeforeExhaustion() = withTempSpoolDir { dir ->
        val spool = NativeStepReadingSpool(
            dir,
            timeZoneProvider = { UTC },
            maxEntries = 3,
            maxCompactedCounterStepSpan = 10_000.0,
        )

        assertTrue(spool.append(OWNER_A, counterReading(100.0, DAY_1_08_00_MS, 10_000L)).succeeded)
        assertTrue(
            spool.append(
                OWNER_A,
                counterReading(150.0, DAY_1_08_00_MS + 30 * 60_000L, 10_000L + 30 * 60_000L),
            ).succeeded,
        )
        assertTrue(
            spool.append(
                OWNER_A,
                counterReading(200.0, DAY_1_08_00_MS + ONE_HOUR_MS, 10_000L + ONE_HOUR_MS),
            ).succeeded,
        )
        // Fourth reading spans into hour 10; with hourly anchors preserved this needs 4 entries
        // (> maxEntries = 3). Capacity fallback relaxes hourly anchors to preserve the full delta.
        val fourth = spool.append(
            OWNER_A,
            counterReading(250.0, DAY_1_08_00_MS + 2 * ONE_HOUR_MS, 10_000L + 2 * ONE_HOUR_MS),
        )
        assertTrue(fourth.succeeded)
        assertTrue(fourth.entryCount <= 3)

        val drained = spool.drain(OWNER_A)
        assertTrue(drained.succeeded)
        assertEquals(100.0, drained.entries.first().rawValue, 0.0)
        assertEquals(250.0, drained.entries.last().rawValue, 0.0)
    }
}
