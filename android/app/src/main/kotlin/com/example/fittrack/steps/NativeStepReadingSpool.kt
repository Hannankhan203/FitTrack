package com.example.fittrack.steps

import android.os.Build
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import java.io.File
import java.io.FileDescriptor
import java.io.FileOutputStream
import java.io.IOException
import java.nio.channels.FileChannel
import java.nio.charset.StandardCharsets
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.nio.file.StandardOpenOption
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.abs
import kotlin.math.roundToLong

/**
 * Outcome status for operations on [NativeStepReadingSpool].
 */
enum class SpoolOperationStatus(val id: String) {
    OK("ok"),
    INVALID_OWNER("invalid_owner"),
    INVALID_READING("invalid_reading"),
    INVALID_SEQUENCE("invalid_sequence"),
    STALE_SEQUENCE("stale_sequence"),
    CORRUPT_STORAGE("corrupt_storage"),
    UNSUPPORTED_SCHEMA("unsupported_schema"),
    STORAGE_UNAVAILABLE("storage_unavailable"),
    STORAGE_EXHAUSTED("storage_exhausted"),
}

/**
 * Durable, versioned sensor-reading record stored inside one owner's native
 * spool file.
 *
 * For `step_counter` readings, [eventCount] is always `1` and [rawValue] holds
 * the cumulative hardware counter reading.
 * For `step_detector` readings, [rawValue] remains `1.0` and [eventCount] holds
 * the aggregated number of detector events accumulated in the same
 * `(calendarDate, bootEpoch)` bucket before delivery.
 */
data class SpoolStepReadingEntry(
    val readingId: String,
    val sequence: Long,
    val ownerUserId: String,
    val sensorType: String,
    val rawValue: Double,
    val eventCount: Int = 1,
    val calendarDate: String,
    val bootEpochMs: Long,
    val resetSegment: Int = 0,
    val isCounterReset: Boolean = false,
    val firstTimestampMs: Long,
    val timestampMs: Long,
    val receivedAtMs: Long,
    val elapsedRealtimeMs: Long,
    val sensorEventTimestampNs: Long,
    val sealed: Boolean = false,
) {
    fun toNativeStepReading(): NativeStepReading = NativeStepReading(
        sensorType = sensorType,
        rawValue = rawValue,
        timestampMs = timestampMs,
        receivedAtMs = receivedAtMs,
        elapsedRealtimeMs = elapsedRealtimeMs,
        sensorEventTimestampNs = sensorEventTimestampNs,
    )
}

/**
 * Read-only summary of an owner's durable spool without sealing or mutating it.
 */
data class SpoolMetadataSnapshot(
    val status: SpoolOperationStatus,
    val ownerUserId: String?,
    val entryCount: Int,
    val lastSequence: Long,
    val lastAcknowledgedSequence: Long,
    val message: String? = null,
) {
    val isHealthy: Boolean
        get() = status == SpoolOperationStatus.OK
}

data class SpoolAppendResult(
    val status: SpoolOperationStatus,
    val entry: SpoolStepReadingEntry? = null,
    val entryCount: Int = 0,
    val lastSequence: Long = 0L,
    val lastAcknowledgedSequence: Long = 0L,
    val message: String? = null,
) {
    val succeeded: Boolean
        get() = status == SpoolOperationStatus.OK
}

data class SpoolDrainResult(
    val status: SpoolOperationStatus,
    val ownerUserId: String?,
    val entries: List<SpoolStepReadingEntry> = emptyList(),
    val lastSequence: Long = 0L,
    val lastAcknowledgedSequence: Long = 0L,
    val message: String? = null,
) {
    val succeeded: Boolean
        get() = status == SpoolOperationStatus.OK
}

data class SpoolAckResult(
    val status: SpoolOperationStatus,
    val acknowledgedCount: Int = 0,
    val lastAcknowledgedSequence: Long = 0L,
    val remainingCount: Int = 0,
    val message: String? = null,
) {
    val succeeded: Boolean
        get() = status == SpoolOperationStatus.OK
}

/**
 * File I/O seam for [NativeStepReadingSpool], enabling deterministic tests of
 * partial writes, fsync failures, rename failures, and storage exhaustion.
 */
interface SpoolFileOperations {
    @Throws(IOException::class)
    fun readBytes(file: File): ByteArray?

    @Throws(IOException::class)
    fun writeAtomic(targetFile: File, content: ByteArray)
}

/**
 * Production atomic file persistence using a same-directory temporary file,
 * explicit `flush()` + `FileDescriptor.sync()`, strictly atomic replacement
 * (with NO non-atomic fallback), and best-effort parent-directory durability
 * sync after a successful rename on supported filesystems.
 *
 * If atomic replacement is unsupported or fails, this operation throws
 * [IOException], cleans up only the temporary file created by the failed
 * operation, and leaves the previous target file untouched byte-for-byte.
 */
class AtomicSpoolFileOperations(
    private val atomicMover: (source: File, target: File) -> Unit = ::defaultAtomicMove,
    private val directorySyncer: (directory: File) -> Unit = ::defaultBestEffortSyncDirectory,
) : SpoolFileOperations {
    private val tempCounter = AtomicLong(0L)

    override fun readBytes(file: File): ByteArray? {
        if (!file.exists()) {
            return null
        }
        if (!file.isFile) {
            throw IOException("Spool path is not a regular file.")
        }
        return file.readBytes()
    }

    override fun writeAtomic(targetFile: File, content: ByteArray) {
        val parent = targetFile.parentFile
            ?: throw IOException("Spool target file has no parent directory.")
        if (!parent.exists() && !parent.mkdirs() && !parent.exists()) {
            throw IOException("Could not create spool storage directory.")
        }
        val tempFile = File(
            parent,
            "${targetFile.name}.tmp.${System.nanoTime()}.${tempCounter.incrementAndGet()}",
        )
        var moved = false
        try {
            FileOutputStream(tempFile).use { out ->
                out.write(content)
                out.flush()
                out.fd.sync()
            }
            atomicMover(tempFile, targetFile)
            moved = true
        } catch (error: IOException) {
            throw error
        } catch (error: RuntimeException) {
            throw IOException("Atomic spool replacement failed: ${error.message}", error)
        } finally {
            if (!moved && tempFile.exists()) {
                try {
                    tempFile.delete()
                } catch (_: RuntimeException) {
                    // Best-effort cleanup of only the failed temporary file.
                }
            }
        }
        // Only after atomic replacement has succeeded, attempt a best-effort
        // durability sync on the parent directory so the renamed directory
        // entry reaches stable storage on supported POSIX/Android filesystems.
        try {
            directorySyncer(parent)
        } catch (_: IOException) {
            // Do not misreport an already-committed atomic rename as failed.
        } catch (_: RuntimeException) {
            // Best-effort only when the filesystem does not support dir fsync.
        }
    }

    companion object {
        internal fun defaultAtomicMove(source: File, target: File) {
            val sdkInt = Build.VERSION.SDK_INT
            if (sdkInt >= Build.VERSION_CODES.O || sdkInt == 0) {
                NioAtomicFileHelper.moveAtomically(source, target)
            } else {
                PosixAtomicFileHelper.moveAtomically(source, target)
            }
        }

        internal fun defaultBestEffortSyncDirectory(directory: File) {
            val sdkInt = Build.VERSION.SDK_INT
            if (sdkInt >= Build.VERSION_CODES.LOLLIPOP) {
                PosixAtomicFileHelper.syncDirectoryBestEffort(directory)
            } else {
                NioAtomicFileHelper.syncDirectoryBestEffort(directory)
            }
        }
    }
}

/**
 * Isolated helper for `java.nio.file` atomic move and directory sync so ART on
 * Android API < 26 (`minSdk = flutter.minSdkVersion`) never loads API-26 NIO
 * classes, while API 26+ and host JVM unit tests use `Files.move(..., ATOMIC_MOVE)`
 * strictly without any non-atomic fallback.
 */
private object NioAtomicFileHelper {
    @Suppress("NewApi")
    fun moveAtomically(source: File, target: File) {
        Files.move(
            source.toPath(),
            target.toPath(),
            StandardCopyOption.REPLACE_EXISTING,
            StandardCopyOption.ATOMIC_MOVE,
        )
    }

    @Suppress("NewApi")
    fun syncDirectoryBestEffort(directory: File) {
        try {
            FileChannel.open(directory.toPath(), StandardOpenOption.READ).use { channel ->
                channel.force(true)
            }
        } catch (_: IOException) {
            // Unsupported on some filesystems (e.g. Windows NTFS).
        } catch (_: UnsupportedOperationException) {
            // Ignore when the filesystem provider disallows directory channels.
        } catch (_: SecurityException) {
            // Ignore when directory channel access is restricted.
        } catch (_: RuntimeException) {
            // Best-effort only after atomic rename succeeded.
        }
    }
}

/**
 * Isolated POSIX helper (`android.system.Os`, available since Android API 21)
 * for strictly atomic same-directory `rename(2)` on Android API 21-25 and
 * parent-directory `fsync(2)` across all Android API levels >= 21.
 */
private object PosixAtomicFileHelper {
    fun moveAtomically(source: File, target: File) {
        try {
            Os.rename(source.absolutePath, target.absolutePath)
        } catch (error: ErrnoException) {
            val detail = if (error.errno == OsConstants.ENOSPC) {
                "ENOSPC (No space left on device)"
            } else {
                error.message ?: "errno=${error.errno}"
            }
            throw IOException("Atomic spool replacement failed: $detail", error)
        }
    }

    fun syncDirectoryBestEffort(directory: File) {
        var fd: FileDescriptor? = null
        try {
            fd = Os.open(directory.absolutePath, OsConstants.O_RDONLY, 0)
            Os.fsync(fd)
        } catch (_: ErrnoException) {
            // Best-effort only: some virtual/FUSE filesystems reject dir fsync.
        } catch (_: RuntimeException) {
            // Best-effort only after atomic rename succeeded.
        } finally {
            if (fd != null) {
                try {
                    Os.close(fd)
                } catch (_: ErrnoException) {
                    // Best-effort close.
                }
            }
        }
    }
}

/**
 * Owner-scoped, durable Android sensor-reading spool backed by app-private
 * atomic JSON files.
 *
 * Design invariants:
 * - Strictly isolates each canonical lowercase owner UUID into its own file
 *   (`spool_v1_<uuid>.json`).
 * - Never silently discards, truncates, or overwrites corrupt, partially
 *   written, foreign-owned, or unsupported spool files.
 * - Uses safe compaction (counter anchor+latest per calendar date / boot epoch /
 *   reset segment, and unsealed detector aggregation per date / boot epoch)
 *   instead of arbitrary truncation.
 * - Seals delivered entries on [drain] so post-delivery detector events can
 *   never mutate an already-delivered entry before acknowledgement.
 * - Persists durable monotonic sequences across process death and reboot.
 */
class NativeStepReadingSpool(
    private val spoolDirectory: File,
    private val fileOps: SpoolFileOperations = AtomicSpoolFileOperations(),
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
    private val maxEntries: Int = DEFAULT_MAX_ENTRIES,
    private val maxBytes: Int = DEFAULT_MAX_BYTES,
    private val bootEpochDriftToleranceMs: Long = DEFAULT_BOOT_EPOCH_DRIFT_TOLERANCE_MS,
    private val maxCompactedCounterStepSpan: Double = DEFAULT_MAX_COMPACTED_COUNTER_STEP_SPAN,
    private val detectorInactivityGapMs: Long = DEFAULT_DETECTOR_INACTIVITY_GAP_MS,
) {
    private val locksGuard = Any()
    private val ownerLocks = HashMap<String, Any>()

    init {
        require(maxEntries >= 2) { "maxEntries must be at least 2." }
        require(maxBytes >= 512) { "maxBytes must be at least 512." }
        require(bootEpochDriftToleranceMs >= 0L) { "bootEpochDriftToleranceMs must be non-negative." }
        require(maxCompactedCounterStepSpan >= 1.0) { "maxCompactedCounterStepSpan must be >= 1.0." }
        require(detectorInactivityGapMs >= 0L) { "detectorInactivityGapMs must be non-negative." }
    }

    /**
     * Reads metadata for [ownerUserId]'s durable spool without sealing or
     * modifying the stored file.
     */
    fun inspect(ownerUserId: String?): SpoolMetadataSnapshot {
        val owner = normalizeOwnerUuid(ownerUserId)
            ?: return SpoolMetadataSnapshot(
                status = SpoolOperationStatus.INVALID_OWNER,
                ownerUserId = null,
                entryCount = 0,
                lastSequence = 0L,
                lastAcknowledgedSequence = 0L,
                message = "Owner user ID must be a valid UUID.",
            )
        return synchronized(lockForOwner(owner)) {
            when (val loaded = loadStateLocked(owner)) {
                is LoadOutcome.Success -> SpoolMetadataSnapshot(
                    status = SpoolOperationStatus.OK,
                    ownerUserId = owner,
                    entryCount = loaded.state.entries.size,
                    lastSequence = loaded.state.lastSequence,
                    lastAcknowledgedSequence = loaded.state.lastAcknowledgedSequence,
                )
                is LoadOutcome.Failure -> SpoolMetadataSnapshot(
                    status = loaded.status,
                    ownerUserId = owner,
                    entryCount = 0,
                    lastSequence = 0L,
                    lastAcknowledgedSequence = 0L,
                    message = loaded.message,
                )
            }
        }
    }

    /**
     * Validates, compacts/aggregates, and atomically persists [reading] into
     * [ownerUserId]'s durable spool.
     */
    fun append(
        ownerUserId: String?,
        reading: NativeStepReading,
    ): SpoolAppendResult {
        val owner = normalizeOwnerUuid(ownerUserId)
            ?: return SpoolAppendResult(
                status = SpoolOperationStatus.INVALID_OWNER,
                message = "Owner user ID must be a valid UUID.",
            )
        val validationError = validateIncomingReading(reading)
        if (validationError != null) {
            return SpoolAppendResult(
                status = SpoolOperationStatus.INVALID_READING,
                message = validationError,
            )
        }

        return synchronized(lockForOwner(owner)) {
            val current = when (val loaded = loadStateLocked(owner)) {
                is LoadOutcome.Success -> loaded.state
                is LoadOutcome.Failure -> return@synchronized SpoolAppendResult(
                    status = loaded.status,
                    message = loaded.message,
                )
            }

            val timeZone = timeZoneProvider()
            val calendarDate = formatCalendarDate(reading.timestampMs, timeZone)
                ?: return@synchronized SpoolAppendResult(
                    status = SpoolOperationStatus.INVALID_READING,
                    message = "Reading timestamp is out of supported calendar range.",
                )
            val bootEpochMs = reading.timestampMs - reading.elapsedRealtimeMs
            val mutableEntries = current.entries.toMutableList()
            var nextLastSequence = current.lastSequence
            val resultEntry: SpoolStepReadingEntry

            if (reading.sensorType == SENSOR_TYPE_COUNTER) {
                val previousCounter = mutableEntries.lastOrNull {
                    it.sensorType == SENSOR_TYPE_COUNTER
                }
                if (previousCounter != null &&
                    previousCounter.calendarDate == calendarDate &&
                    isSameBootEpoch(previousCounter, reading.elapsedRealtimeMs, bootEpochMs) &&
                    previousCounter.rawValue == reading.rawValue &&
                    previousCounter.timestampMs == reading.timestampMs &&
                    previousCounter.elapsedRealtimeMs == reading.elapsedRealtimeMs &&
                    previousCounter.sensorEventTimestampNs == reading.sensorEventTimestampNs
                ) {
                    // Exact duplicate sensor delivery; already durably captured.
                    return@synchronized SpoolAppendResult(
                        status = SpoolOperationStatus.OK,
                        entry = previousCounter,
                        entryCount = current.entries.size,
                        lastSequence = current.lastSequence,
                        lastAcknowledgedSequence = current.lastAcknowledgedSequence,
                    )
                }

                val resetSegment: Int
                val isCounterReset: Boolean
                if (previousCounter == null || previousCounter.calendarDate != calendarDate) {
                    resetSegment = 0
                    isCounterReset = false
                } else {
                    val bootChanged = !isSameBootEpoch(
                        previousCounter,
                        reading.elapsedRealtimeMs,
                        bootEpochMs,
                    )
                    val counterDecreased = reading.rawValue < previousCounter.rawValue
                    if (bootChanged || counterDecreased) {
                        resetSegment = previousCounter.resetSegment + 1
                        isCounterReset = true
                    } else {
                        resetSegment = previousCounter.resetSegment
                        isCounterReset = false
                    }
                }

                nextLastSequence += 1L
                val newEntry = SpoolStepReadingEntry(
                    readingId = buildReadingId(owner, nextLastSequence),
                    sequence = nextLastSequence,
                    ownerUserId = owner,
                    sensorType = SENSOR_TYPE_COUNTER,
                    rawValue = reading.rawValue,
                    eventCount = 1,
                    calendarDate = calendarDate,
                    bootEpochMs = bootEpochMs,
                    resetSegment = resetSegment,
                    isCounterReset = isCounterReset,
                    firstTimestampMs = reading.timestampMs,
                    timestampMs = reading.timestampMs,
                    receivedAtMs = reading.receivedAtMs,
                    elapsedRealtimeMs = reading.elapsedRealtimeMs,
                    sensorEventTimestampNs = reading.sensorEventTimestampNs,
                    sealed = false,
                )
                mutableEntries.add(newEntry)
                compactUnsealedCounterEntries(
                    mutableEntries,
                    timeZone = timeZone,
                    preserveHourBoundaries = true,
                )
                resultEntry = mutableEntries.last()
            } else {
                // TYPE_STEP_DETECTOR: ignore exact duplicate HAL deliveries
                // (identical positive sensorEventTimestampNs + elapsedRealtimeMs
                // + wall-clock timestamp) before aggregating consecutive
                // unsealed events in the same (calendarDate, bootEpoch).
                val previousDetector = mutableEntries.lastOrNull {
                    it.sensorType == SENSOR_TYPE_DETECTOR
                }
                if (previousDetector != null &&
                    previousDetector.calendarDate == calendarDate &&
                    previousDetector.sensorEventTimestampNs > 0L &&
                    previousDetector.sensorEventTimestampNs == reading.sensorEventTimestampNs &&
                    previousDetector.elapsedRealtimeMs == reading.elapsedRealtimeMs &&
                    previousDetector.timestampMs == reading.timestampMs
                ) {
                    return@synchronized SpoolAppendResult(
                        status = SpoolOperationStatus.OK,
                        entry = previousDetector,
                        entryCount = current.entries.size,
                        lastSequence = current.lastSequence,
                        lastAcknowledgedSequence = current.lastAcknowledgedSequence,
                    )
                }
                val last = mutableEntries.lastOrNull()
                val sameLocalHour = last != null &&
                    formatLocalHourKey(last.timestampMs, timeZone) ==
                    formatLocalHourKey(reading.timestampMs, timeZone)
                val withinInactivityGap = last != null &&
                    isWithinDetectorGap(last, reading)
                val canAggregateIntoLast = last != null &&
                    !last.sealed &&
                    last.sensorType == SENSOR_TYPE_DETECTOR &&
                    last.calendarDate == calendarDate &&
                    sameLocalHour &&
                    withinInactivityGap &&
                    isSameBootEpoch(last, reading.elapsedRealtimeMs, bootEpochMs) &&
                    last.eventCount < MAX_STEP_COUNT

                nextLastSequence += 1L
                if (canAggregateIntoLast && last != null) {
                    val aggregated = last.copy(
                        readingId = buildReadingId(owner, nextLastSequence),
                        sequence = nextLastSequence,
                        rawValue = 1.0,
                        eventCount = last.eventCount + 1,
                        firstTimestampMs = minOf(last.firstTimestampMs, reading.timestampMs),
                        timestampMs = maxOf(last.timestampMs, reading.timestampMs),
                        receivedAtMs = maxOf(last.receivedAtMs, reading.receivedAtMs),
                        elapsedRealtimeMs = maxOf(last.elapsedRealtimeMs, reading.elapsedRealtimeMs),
                        sensorEventTimestampNs = maxOf(
                            last.sensorEventTimestampNs,
                            reading.sensorEventTimestampNs,
                        ),
                        sealed = false,
                    )
                    mutableEntries[mutableEntries.lastIndex] = aggregated
                    resultEntry = aggregated
                } else {
                    val newEntry = SpoolStepReadingEntry(
                        readingId = buildReadingId(owner, nextLastSequence),
                        sequence = nextLastSequence,
                        ownerUserId = owner,
                        sensorType = SENSOR_TYPE_DETECTOR,
                        rawValue = 1.0,
                        eventCount = 1,
                        calendarDate = calendarDate,
                        bootEpochMs = bootEpochMs,
                        resetSegment = 0,
                        isCounterReset = false,
                        firstTimestampMs = reading.timestampMs,
                        timestampMs = reading.timestampMs,
                        receivedAtMs = reading.receivedAtMs,
                        elapsedRealtimeMs = reading.elapsedRealtimeMs,
                        sensorEventTimestampNs = reading.sensorEventTimestampNs,
                        sealed = false,
                    )
                    mutableEntries.add(newEntry)
                    resultEntry = newEntry
                }
            }

            var updatedState = SpoolFileState(
                schemaVersion = SCHEMA_VERSION,
                ownerUserId = owner,
                lastSequence = nextLastSequence,
                lastAcknowledgedSequence = current.lastAcknowledgedSequence,
                entries = mutableEntries.toList(),
            )
            var serializedBytes = serializeState(updatedState).toByteArray(StandardCharsets.UTF_8)
            if (mutableEntries.size > maxEntries || serializedBytes.size > maxBytes) {
                // Conservative capacity fallback: relax hourly counter anchor
                // preservation before refusing appends, preserving all
                // authoritative daily step deltas without discarding readings.
                compactUnsealedCounterEntries(
                    mutableEntries,
                    timeZone = timeZone,
                    preserveHourBoundaries = false,
                )
                updatedState = SpoolFileState(
                    schemaVersion = SCHEMA_VERSION,
                    ownerUserId = owner,
                    lastSequence = nextLastSequence,
                    lastAcknowledgedSequence = current.lastAcknowledgedSequence,
                    entries = mutableEntries.toList(),
                )
                serializedBytes = serializeState(updatedState).toByteArray(StandardCharsets.UTF_8)
            }

            if (mutableEntries.size > maxEntries) {
                return@synchronized SpoolAppendResult(
                    status = SpoolOperationStatus.STORAGE_EXHAUSTED,
                    entryCount = current.entries.size,
                    lastSequence = current.lastSequence,
                    lastAcknowledgedSequence = current.lastAcknowledgedSequence,
                    message = "Native step spool reached its safe entry limit without truncating unsynchronized readings.",
                )
            }
            if (serializedBytes.size > maxBytes) {
                return@synchronized SpoolAppendResult(
                    status = SpoolOperationStatus.STORAGE_EXHAUSTED,
                    entryCount = current.entries.size,
                    lastSequence = current.lastSequence,
                    lastAcknowledgedSequence = current.lastAcknowledgedSequence,
                    message = "Native step spool reached its safe byte limit without truncating unsynchronized readings.",
                )
            }

            val writeFailure = persistStateLocked(owner, serializedBytes)
            if (writeFailure != null) {
                return@synchronized SpoolAppendResult(
                    status = writeFailure.status,
                    entryCount = current.entries.size,
                    lastSequence = current.lastSequence,
                    lastAcknowledgedSequence = current.lastAcknowledgedSequence,
                    message = writeFailure.message,
                )
            }

            SpoolAppendResult(
                status = SpoolOperationStatus.OK,
                entry = resultEntry,
                entryCount = updatedState.entries.size,
                lastSequence = updatedState.lastSequence,
                lastAcknowledgedSequence = updatedState.lastAcknowledgedSequence,
            )
        }
    }

    /**
     * Returns all pending durable readings for [ownerUserId] in strictly
     * increasing sequence order without removing them.
     *
     * Marks any unsealed entries as `sealed = true` atomically before returning
     * them so subsequent incoming detector events start a new bucket and can
     * never retroactively mutate an already-delivered entry.
     */
    fun drain(ownerUserId: String?): SpoolDrainResult {
        val owner = normalizeOwnerUuid(ownerUserId)
            ?: return SpoolDrainResult(
                status = SpoolOperationStatus.INVALID_OWNER,
                ownerUserId = null,
                message = "Owner user ID must be a valid UUID.",
            )

        return synchronized(lockForOwner(owner)) {
            val current = when (val loaded = loadStateLocked(owner)) {
                is LoadOutcome.Success -> loaded.state
                is LoadOutcome.Failure -> return@synchronized SpoolDrainResult(
                    status = loaded.status,
                    ownerUserId = owner,
                    message = loaded.message,
                )
            }
            if (current.entries.isEmpty()) {
                return@synchronized SpoolDrainResult(
                    status = SpoolOperationStatus.OK,
                    ownerUserId = owner,
                    entries = emptyList(),
                    lastSequence = current.lastSequence,
                    lastAcknowledgedSequence = current.lastAcknowledgedSequence,
                )
            }

            val needsSealing = current.entries.any { !it.sealed }
            if (!needsSealing) {
                return@synchronized SpoolDrainResult(
                    status = SpoolOperationStatus.OK,
                    ownerUserId = owner,
                    entries = current.entries,
                    lastSequence = current.lastSequence,
                    lastAcknowledgedSequence = current.lastAcknowledgedSequence,
                )
            }

            val sealedEntries = current.entries.map { entry ->
                if (entry.sealed) entry else entry.copy(sealed = true)
            }
            val sealedState = current.copy(entries = sealedEntries)
            val serializedBytes = serializeState(sealedState).toByteArray(StandardCharsets.UTF_8)
            val writeFailure = persistStateLocked(owner, serializedBytes)
            if (writeFailure != null) {
                return@synchronized SpoolDrainResult(
                    status = writeFailure.status,
                    ownerUserId = owner,
                    lastSequence = current.lastSequence,
                    lastAcknowledgedSequence = current.lastAcknowledgedSequence,
                    message = writeFailure.message,
                )
            }

            SpoolDrainResult(
                status = SpoolOperationStatus.OK,
                ownerUserId = owner,
                entries = sealedEntries,
                lastSequence = sealedState.lastSequence,
                lastAcknowledgedSequence = sealedState.lastAcknowledgedSequence,
            )
        }
    }

    /**
     * Atomically removes acknowledged entries (`sequence <= upToSequence`) for
     * [ownerUserId] and advances the durable acknowledgement watermark.
     *
     * Rejects invalid owners, non-positive or future sequences, strictly stale
     * sequences, mismatched [expectedLastReadingId], and corrupt storage
     * without discarding or modifying unacknowledged data.
     */
    fun acknowledge(
        ownerUserId: String?,
        upToSequence: Long,
        expectedLastReadingId: String? = null,
    ): SpoolAckResult {
        val owner = normalizeOwnerUuid(ownerUserId)
            ?: return SpoolAckResult(
                status = SpoolOperationStatus.INVALID_OWNER,
                message = "Owner user ID must be a valid UUID.",
            )
        if (upToSequence <= 0L) {
            return SpoolAckResult(
                status = SpoolOperationStatus.INVALID_SEQUENCE,
                message = "Acknowledgement sequence must be positive.",
            )
        }

        return synchronized(lockForOwner(owner)) {
            val current = when (val loaded = loadStateLocked(owner)) {
                is LoadOutcome.Success -> loaded.state
                is LoadOutcome.Failure -> return@synchronized SpoolAckResult(
                    status = loaded.status,
                    message = loaded.message,
                )
            }

            if (upToSequence > current.lastSequence) {
                return@synchronized SpoolAckResult(
                    status = SpoolOperationStatus.INVALID_SEQUENCE,
                    acknowledgedCount = 0,
                    lastAcknowledgedSequence = current.lastAcknowledgedSequence,
                    remainingCount = current.entries.size,
                    message = "Acknowledgement sequence exceeds last durable spool sequence.",
                )
            }
            if (upToSequence < current.lastAcknowledgedSequence) {
                return@synchronized SpoolAckResult(
                    status = SpoolOperationStatus.STALE_SEQUENCE,
                    acknowledgedCount = 0,
                    lastAcknowledgedSequence = current.lastAcknowledgedSequence,
                    remainingCount = current.entries.size,
                    message = "Acknowledgement sequence is older than the durable watermark.",
                )
            }

            val trimmedExpectedId = expectedLastReadingId?.trim()?.takeIf { it.isNotEmpty() }
            if (trimmedExpectedId != null && upToSequence > current.lastAcknowledgedSequence) {
                val matchingEntry = current.entries.firstOrNull { it.sequence == upToSequence }
                if (matchingEntry == null || matchingEntry.readingId != trimmedExpectedId) {
                    return@synchronized SpoolAckResult(
                        status = SpoolOperationStatus.INVALID_SEQUENCE,
                        acknowledgedCount = 0,
                        lastAcknowledgedSequence = current.lastAcknowledgedSequence,
                        remainingCount = current.entries.size,
                        message = "Acknowledgement reading ID does not match the durable spool entry.",
                    )
                }
            }

            val remaining = current.entries.filter { it.sequence > upToSequence }
            val removedCount = current.entries.size - remaining.size
            val nextAckSequence = maxOf(current.lastAcknowledgedSequence, upToSequence)

            // Idempotent duplicate ack for an already-acknowledged watermark
            // requires no disk write when nothing changes.
            if (removedCount == 0 && nextAckSequence == current.lastAcknowledgedSequence) {
                return@synchronized SpoolAckResult(
                    status = SpoolOperationStatus.OK,
                    acknowledgedCount = 0,
                    lastAcknowledgedSequence = current.lastAcknowledgedSequence,
                    remainingCount = remaining.size,
                )
            }

            val updatedState = current.copy(
                lastAcknowledgedSequence = nextAckSequence,
                entries = remaining,
            )
            val serializedBytes = serializeState(updatedState).toByteArray(StandardCharsets.UTF_8)
            val writeFailure = persistStateLocked(owner, serializedBytes)
            if (writeFailure != null) {
                return@synchronized SpoolAckResult(
                    status = writeFailure.status,
                    acknowledgedCount = 0,
                    lastAcknowledgedSequence = current.lastAcknowledgedSequence,
                    remainingCount = current.entries.size,
                    message = writeFailure.message,
                )
            }

            SpoolAckResult(
                status = SpoolOperationStatus.OK,
                acknowledgedCount = removedCount,
                lastAcknowledgedSequence = nextAckSequence,
                remainingCount = remaining.size,
            )
        }
    }

    /**
     * Returns the canonical spool file path for [ownerUserId], or `null` if
     * [ownerUserId] is not a valid canonical UUID.
     */
    fun spoolFileForOwner(ownerUserId: String?): File? {
        val owner = normalizeOwnerUuid(ownerUserId) ?: return null
        return File(spoolDirectory, "${FILE_PREFIX}$owner$FILE_SUFFIX")
    }

    private fun lockForOwner(owner: String): Any = synchronized(locksGuard) {
        ownerLocks.getOrPut(owner) { Any() }
    }

    private fun isSameBootEpoch(
        previous: SpoolStepReadingEntry,
        incomingElapsedRealtimeMs: Long,
        incomingBootEpochMs: Long,
    ): Boolean {
        if (incomingElapsedRealtimeMs < previous.elapsedRealtimeMs) {
            return false
        }
        return abs(incomingBootEpochMs - previous.bootEpochMs) <= bootEpochDriftToleranceMs
    }

    private fun isWithinDetectorGap(
        previous: SpoolStepReadingEntry,
        incoming: NativeStepReading,
    ): Boolean {
        val elapsedDeltaMs = incoming.elapsedRealtimeMs - previous.elapsedRealtimeMs
        if (elapsedDeltaMs >= 0L) {
            return elapsedDeltaMs <= detectorInactivityGapMs
        }
        val wallDeltaMs = incoming.timestampMs - previous.timestampMs
        return wallDeltaMs in 0L..detectorInactivityGapMs
    }

    /**
     * Compacts contiguous runs of unsealed `step_counter` entries sharing the
     * same `(calendarDate, resetSegment)` and compatible boot epoch.
     *
     * Always preserves:
     * - the earliest anchor in each segment,
     * - intermediate anchors whenever skipping them would create a step delta
     *   exceeding [maxCompactedCounterStepSpan],
     * - when [preserveHourBoundaries] is true, boundary anchors around local
     *   calendar-hour transitions so detached recovery retains hourly splits,
     * - the latest cumulative reading in each segment,
     * - all date boundaries, boot-epoch transitions, counter resets, detector
     *   buckets, and sealed (already delivered) entries.
     */
    private fun compactUnsealedCounterEntries(
        entries: MutableList<SpoolStepReadingEntry>,
        timeZone: TimeZone,
        preserveHourBoundaries: Boolean,
    ) {
        if (entries.size < 3) {
            return
        }
        val compacted = ArrayList<SpoolStepReadingEntry>(entries.size)
        var index = 0
        while (index < entries.size) {
            val start = entries[index]
            if (start.sealed || start.sensorType != SENSOR_TYPE_COUNTER) {
                compacted.add(start)
                index++
                continue
            }

            var runEnd = index
            while (runEnd + 1 < entries.size) {
                val prev = entries[runEnd]
                val next = entries[runEnd + 1]
                val sameRun = !next.sealed &&
                    next.sensorType == SENSOR_TYPE_COUNTER &&
                    next.calendarDate == prev.calendarDate &&
                    next.resetSegment == prev.resetSegment &&
                    !next.isCounterReset &&
                    next.rawValue >= prev.rawValue &&
                    isSameBootEpoch(prev, next.elapsedRealtimeMs, next.bootEpochMs)
                if (!sameRun) {
                    break
                }
                runEnd++
            }

            if (runEnd - index < 2) {
                for (i in index..runEnd) {
                    compacted.add(entries[i])
                }
            } else {
                var lastKept = entries[index]
                var lastKeptHour = formatLocalHourKey(lastKept.timestampMs, timeZone)
                compacted.add(lastKept)
                for (i in (index + 1) until runEnd) {
                    val candidate = entries[i]
                    val next = entries[i + 1]
                    val exceedsSpan = (next.rawValue - lastKept.rawValue) > maxCompactedCounterStepSpan
                    val crossesHourBoundary = if (preserveHourBoundaries) {
                        val candidateHour = formatLocalHourKey(candidate.timestampMs, timeZone)
                        val nextHour = formatLocalHourKey(next.timestampMs, timeZone)
                        candidateHour != lastKeptHour || candidateHour != nextHour
                    } else {
                        false
                    }
                    if (exceedsSpan || crossesHourBoundary) {
                        compacted.add(candidate)
                        lastKept = candidate
                        lastKeptHour = formatLocalHourKey(candidate.timestampMs, timeZone)
                    }
                }
                compacted.add(entries[runEnd])
            }
            index = runEnd + 1
        }
        if (compacted.size != entries.size) {
            entries.clear()
            entries.addAll(compacted)
        }
    }

    private fun loadStateLocked(owner: String): LoadOutcome {
        val file = File(spoolDirectory, "${FILE_PREFIX}$owner$FILE_SUFFIX")
        val bytes = try {
            fileOps.readBytes(file)
        } catch (error: IOException) {
            return LoadOutcome.Failure(
                status = SpoolOperationStatus.STORAGE_UNAVAILABLE,
                message = sanitizeFailureMessage("Could not read native step spool.", error),
            )
        } catch (error: RuntimeException) {
            return LoadOutcome.Failure(
                status = SpoolOperationStatus.STORAGE_UNAVAILABLE,
                message = sanitizeFailureMessage("Could not access native step spool.", error),
            )
        }

        if (bytes == null) {
            return LoadOutcome.Success(
                SpoolFileState(
                    schemaVersion = SCHEMA_VERSION,
                    ownerUserId = owner,
                    lastSequence = 0L,
                    lastAcknowledgedSequence = 0L,
                    entries = emptyList(),
                ),
            )
        }
        if (bytes.isEmpty()) {
            return LoadOutcome.Failure(
                status = SpoolOperationStatus.CORRUPT_STORAGE,
                message = "Native step spool file is empty or truncated.",
            )
        }

        val text = try {
            String(bytes, StandardCharsets.UTF_8)
        } catch (_: RuntimeException) {
            return LoadOutcome.Failure(
                status = SpoolOperationStatus.CORRUPT_STORAGE,
                message = "Native step spool file is not valid UTF-8.",
            )
        }

        val parsed = try {
            SpoolJson.parseObject(text)
        } catch (_: SpoolJsonException) {
            return LoadOutcome.Failure(
                status = SpoolOperationStatus.CORRUPT_STORAGE,
                message = "Native step spool file contains malformed JSON.",
            )
        }

        return validateParsedState(parsed, owner)
    }

    private fun validateParsedState(
        root: Map<String, Any?>,
        expectedOwner: String,
    ): LoadOutcome {
        val versionLong = root["schema_version"] as? Long
            ?: return LoadOutcome.Failure(
                status = SpoolOperationStatus.CORRUPT_STORAGE,
                message = "Native step spool is missing a valid schema_version.",
            )
        if (versionLong != SCHEMA_VERSION.toLong()) {
            return LoadOutcome.Failure(
                status = SpoolOperationStatus.UNSUPPORTED_SCHEMA,
                message = "Native step spool schema version $versionLong is not supported.",
            )
        }

        val storedOwnerRaw = root["owner_user_id"] as? String
        val storedOwner = normalizeOwnerUuid(storedOwnerRaw)
            ?: return LoadOutcome.Failure(
                status = SpoolOperationStatus.CORRUPT_STORAGE,
                message = "Native step spool contains an invalid owner identifier.",
            )
        if (storedOwner != expectedOwner) {
            return LoadOutcome.Failure(
                status = SpoolOperationStatus.CORRUPT_STORAGE,
                message = "Native step spool owner does not match the requested account.",
            )
        }

        val lastSequence = root["last_sequence"] as? Long
            ?: return LoadOutcome.Failure(
                status = SpoolOperationStatus.CORRUPT_STORAGE,
                message = "Native step spool is missing a valid last_sequence.",
            )
        val lastAcknowledgedSequence = root["last_acknowledged_sequence"] as? Long
            ?: return LoadOutcome.Failure(
                status = SpoolOperationStatus.CORRUPT_STORAGE,
                message = "Native step spool is missing a valid last_acknowledged_sequence.",
            )
        if (lastSequence < 0L ||
            lastAcknowledgedSequence < 0L ||
            lastAcknowledgedSequence > lastSequence
        ) {
            return LoadOutcome.Failure(
                status = SpoolOperationStatus.CORRUPT_STORAGE,
                message = "Native step spool sequence watermarks are inconsistent.",
            )
        }

        val rawEntries = root["entries"] as? List<*>
            ?: return LoadOutcome.Failure(
                status = SpoolOperationStatus.CORRUPT_STORAGE,
                message = "Native step spool entries list is missing or malformed.",
            )

        val entries = ArrayList<SpoolStepReadingEntry>(rawEntries.size)
        val seenReadingIds = HashSet<String>(rawEntries.size)
        var previousSequence = 0L

        for (rawItem in rawEntries) {
            @Suppress("UNCHECKED_CAST")
            val item = rawItem as? Map<String, Any?>
                ?: return LoadOutcome.Failure(
                    status = SpoolOperationStatus.CORRUPT_STORAGE,
                    message = "Native step spool contains a non-object entry.",
                )
            val entry = parseAndValidateEntry(item, expectedOwner)
                ?: return LoadOutcome.Failure(
                    status = SpoolOperationStatus.CORRUPT_STORAGE,
                    message = "Native step spool contains a malformed reading entry.",
                )
            if (entry.sequence <= previousSequence ||
                entry.sequence <= lastAcknowledgedSequence ||
                entry.sequence > lastSequence
            ) {
                return LoadOutcome.Failure(
                    status = SpoolOperationStatus.CORRUPT_STORAGE,
                    message = "Native step spool entry sequence numbers are invalid or out of order.",
                )
            }
            if (!seenReadingIds.add(entry.readingId)) {
                return LoadOutcome.Failure(
                    status = SpoolOperationStatus.CORRUPT_STORAGE,
                    message = "Native step spool contains duplicate reading identifiers.",
                )
            }
            previousSequence = entry.sequence
            entries.add(entry)
        }

        return LoadOutcome.Success(
            SpoolFileState(
                schemaVersion = SCHEMA_VERSION,
                ownerUserId = expectedOwner,
                lastSequence = lastSequence,
                lastAcknowledgedSequence = lastAcknowledgedSequence,
                entries = entries,
            ),
        )
    }

    private fun parseAndValidateEntry(
        item: Map<String, Any?>,
        expectedOwner: String,
    ): SpoolStepReadingEntry? {
        val readingId = (item["reading_id"] as? String)?.trim()?.takeIf { it.isNotEmpty() }
            ?: return null
        val sequence = item["sequence"] as? Long ?: return null
        if (sequence <= 0L) return null

        val entryOwner = normalizeOwnerUuid(item["owner_user_id"] as? String) ?: return null
        if (entryOwner != expectedOwner) return null

        val sensorType = item["sensor_type"] as? String ?: return null
        if (sensorType != SENSOR_TYPE_COUNTER && sensorType != SENSOR_TYPE_DETECTOR) return null

        val rawValue = asDouble(item["raw_value"]) ?: return null
        if (!rawValue.isFinite() || rawValue < 0.0 || rawValue > MAX_STEP_COUNT.toDouble()) {
            return null
        }

        val eventCountLong = item["event_count"] as? Long ?: return null
        if (eventCountLong < 1L || eventCountLong > MAX_STEP_COUNT.toLong()) return null
        val eventCount = eventCountLong.toInt()

        if (sensorType == SENSOR_TYPE_COUNTER) {
            if (eventCount != 1) return null
            if (abs(rawValue - rawValue.roundToLong().toDouble()) > 1e-6) return null
        } else {
            if (abs(rawValue - 1.0) > 1e-6) return null
        }

        val calendarDate = normalizeIsoDate(item["calendar_date"] as? String) ?: return null
        val bootEpochMs = item["boot_epoch_ms"] as? Long ?: return null
        val resetSegmentLong = item["reset_segment"] as? Long ?: return null
        if (resetSegmentLong < 0L || resetSegmentLong > Int.MAX_VALUE.toLong()) return null
        val isCounterReset = item["is_counter_reset"] as? Boolean ?: return null

        val firstTimestampMs = item["first_timestamp_ms"] as? Long ?: return null
        val timestampMs = item["timestamp_ms"] as? Long ?: return null
        val receivedAtMs = item["received_at_ms"] as? Long ?: return null
        val elapsedRealtimeMs = item["elapsed_realtime_ms"] as? Long ?: return null
        val sensorEventTimestampNs = item["sensor_event_timestamp_ns"] as? Long ?: return null
        val sealed = item["sealed"] as? Boolean ?: return null

        if (!isValidEpochMs(firstTimestampMs) ||
            !isValidEpochMs(timestampMs) ||
            !isValidEpochMs(receivedAtMs) ||
            firstTimestampMs > timestampMs ||
            elapsedRealtimeMs < 0L ||
            sensorEventTimestampNs < 0L
        ) {
            return null
        }

        return SpoolStepReadingEntry(
            readingId = readingId,
            sequence = sequence,
            ownerUserId = entryOwner,
            sensorType = sensorType,
            rawValue = rawValue,
            eventCount = eventCount,
            calendarDate = calendarDate,
            bootEpochMs = bootEpochMs,
            resetSegment = resetSegmentLong.toInt(),
            isCounterReset = isCounterReset,
            firstTimestampMs = firstTimestampMs,
            timestampMs = timestampMs,
            receivedAtMs = receivedAtMs,
            elapsedRealtimeMs = elapsedRealtimeMs,
            sensorEventTimestampNs = sensorEventTimestampNs,
            sealed = sealed,
        )
    }

    private fun persistStateLocked(
        owner: String,
        serializedBytes: ByteArray,
    ): LoadOutcome.Failure? {
        val targetFile = File(spoolDirectory, "${FILE_PREFIX}$owner$FILE_SUFFIX")
        return try {
            fileOps.writeAtomic(targetFile, serializedBytes)
            null
        } catch (error: IOException) {
            val isSpaceExhausted = isNoSpaceException(error)
            LoadOutcome.Failure(
                status = if (isSpaceExhausted) {
                    SpoolOperationStatus.STORAGE_EXHAUSTED
                } else {
                    SpoolOperationStatus.STORAGE_UNAVAILABLE
                },
                message = sanitizeFailureMessage(
                    if (isSpaceExhausted) {
                        "Device storage is full; previous native step spool was preserved."
                    } else {
                        "Could not atomically persist native step spool."
                    },
                    error,
                ),
            )
        } catch (error: RuntimeException) {
            LoadOutcome.Failure(
                status = SpoolOperationStatus.STORAGE_UNAVAILABLE,
                message = sanitizeFailureMessage("Could not persist native step spool.", error),
            )
        }
    }

    private fun validateIncomingReading(reading: NativeStepReading): String? {
        if (reading.sensorType != SENSOR_TYPE_COUNTER &&
            reading.sensorType != SENSOR_TYPE_DETECTOR
        ) {
            return "Unsupported step sensor type."
        }
        if (!reading.rawValue.isFinite() ||
            reading.rawValue < 0.0 ||
            reading.rawValue > MAX_STEP_COUNT.toDouble()
        ) {
            return "Step reading value is out of range."
        }
        if (reading.sensorType == SENSOR_TYPE_COUNTER) {
            if (abs(reading.rawValue - reading.rawValue.roundToLong().toDouble()) > 1e-6) {
                return "Step counter reading must be an integer."
            }
        } else {
            if (abs(reading.rawValue - 1.0) > 1e-6) {
                return "Step detector reading must have rawValue == 1.0."
            }
        }
        if (reading.elapsedRealtimeMs < 0L || reading.sensorEventTimestampNs < 0L) {
            return "Step reading monotonic timestamps must be non-negative."
        }
        if (!isValidEpochMs(reading.timestampMs) || !isValidEpochMs(reading.receivedAtMs)) {
            return "Step reading wall-clock timestamp is out of valid range."
        }
        return null
    }

    private fun isValidEpochMs(epochMs: Long): Boolean =
        epochMs in MIN_VALID_EPOCH_MS..MAX_VALID_EPOCH_MS

    private fun formatCalendarDate(epochMs: Long, timeZone: TimeZone): String? {
        if (!isValidEpochMs(epochMs)) {
            return null
        }
        val cal = GregorianCalendar(timeZone)
        cal.timeInMillis = epochMs
        val year = cal.get(Calendar.YEAR)
        val month = cal.get(Calendar.MONTH) + 1
        val day = cal.get(Calendar.DAY_OF_MONTH)
        if (year !in 1970..9999) {
            return null
        }
        return String.format(Locale.ROOT, "%04d-%02d-%02d", year, month, day)
    }

    private fun formatLocalHourKey(epochMs: Long, timeZone: TimeZone): String? {
        if (!isValidEpochMs(epochMs)) {
            return null
        }
        val cal = GregorianCalendar(timeZone)
        cal.timeInMillis = epochMs
        val year = cal.get(Calendar.YEAR)
        val month = cal.get(Calendar.MONTH) + 1
        val day = cal.get(Calendar.DAY_OF_MONTH)
        val hour = cal.get(Calendar.HOUR_OF_DAY)
        if (year !in 1970..9999) {
            return null
        }
        return String.format(Locale.ROOT, "%04d-%02d-%02dT%02d", year, month, day, hour)
    }

    private fun serializeState(state: SpoolFileState): String {
        val sb = StringBuilder(256 + state.entries.size * 220)
        sb.append('{')
        sb.append("\"schema_version\":").append(state.schemaVersion)
        sb.append(",\"owner_user_id\":")
        SpoolJson.appendEscapedString(sb, state.ownerUserId)
        sb.append(",\"last_sequence\":").append(state.lastSequence)
        sb.append(",\"last_acknowledged_sequence\":").append(state.lastAcknowledgedSequence)
        sb.append(",\"entries\":[")
        state.entries.forEachIndexed { index, entry ->
            if (index > 0) sb.append(',')
            sb.append('{')
            sb.append("\"reading_id\":")
            SpoolJson.appendEscapedString(sb, entry.readingId)
            sb.append(",\"sequence\":").append(entry.sequence)
            sb.append(",\"owner_user_id\":")
            SpoolJson.appendEscapedString(sb, entry.ownerUserId)
            sb.append(",\"sensor_type\":")
            SpoolJson.appendEscapedString(sb, entry.sensorType)
            sb.append(",\"raw_value\":").append(formatDouble(entry.rawValue))
            sb.append(",\"event_count\":").append(entry.eventCount)
            sb.append(",\"calendar_date\":")
            SpoolJson.appendEscapedString(sb, entry.calendarDate)
            sb.append(",\"boot_epoch_ms\":").append(entry.bootEpochMs)
            sb.append(",\"reset_segment\":").append(entry.resetSegment)
            sb.append(",\"is_counter_reset\":").append(entry.isCounterReset)
            sb.append(",\"first_timestamp_ms\":").append(entry.firstTimestampMs)
            sb.append(",\"timestamp_ms\":").append(entry.timestampMs)
            sb.append(",\"received_at_ms\":").append(entry.receivedAtMs)
            sb.append(",\"elapsed_realtime_ms\":").append(entry.elapsedRealtimeMs)
            sb.append(",\"sensor_event_timestamp_ns\":").append(entry.sensorEventTimestampNs)
            sb.append(",\"sealed\":").append(entry.sealed)
            sb.append('}')
        }
        sb.append("]}")
        return sb.toString()
    }

    private fun formatDouble(value: Double): String {
        val rounded = value.roundToLong()
        return if (abs(value - rounded.toDouble()) <= 1e-9) {
            "$rounded.0"
        } else {
            value.toString()
        }
    }

    private fun asDouble(value: Any?): Double? = when (value) {
        is Double -> value
        is Long -> value.toDouble()
        is Int -> value.toDouble()
        else -> null
    }

    private fun isNoSpaceException(error: Throwable): Boolean {
        var current: Throwable? = error
        while (current != null) {
            val msg = current.message?.lowercase(Locale.ROOT) ?: ""
            if (msg.contains("no space") || msg.contains("enospc") || msg.contains("disk full")) {
                return true
            }
            current = current.cause
        }
        return false
    }

    private fun sanitizeFailureMessage(fallback: String, error: Throwable?): String {
        val raw = error?.message?.trim().orEmpty()
        if (raw.isEmpty()) {
            return fallback
        }
        val redacted = UUID_SUBSTRING_REGEX.replace(raw, "[redacted]")
        val compact = CONTROL_AND_WHITESPACE_REGEX.replace(redacted, " ").trim()
        if (compact.isEmpty()) {
            return fallback
        }
        val combined = "$fallback ($compact)"
        return if (combined.length > MAX_DIAGNOSTIC_MESSAGE_LENGTH) {
            combined.substring(0, MAX_DIAGNOSTIC_MESSAGE_LENGTH).trimEnd()
        } else {
            combined
        }
    }

    private fun buildReadingId(owner: String, sequence: Long): String = "$owner:$sequence"

    private data class SpoolFileState(
        val schemaVersion: Int,
        val ownerUserId: String,
        val lastSequence: Long,
        val lastAcknowledgedSequence: Long,
        val entries: List<SpoolStepReadingEntry>,
    )

    private sealed class LoadOutcome {
        data class Success(val state: SpoolFileState) : LoadOutcome()
        data class Failure(
            val status: SpoolOperationStatus,
            val message: String,
        ) : LoadOutcome()
    }

    companion object {
        const val SCHEMA_VERSION = 1
        const val DEFAULT_SPOOL_DIR_NAME = "fittrack_step_spool"
        const val FILE_PREFIX = "spool_v1_"
        const val FILE_SUFFIX = ".json"

        const val SENSOR_TYPE_COUNTER = "step_counter"
        const val SENSOR_TYPE_DETECTOR = "step_detector"

        const val MAX_STEP_COUNT = 1_000_000
        const val DEFAULT_MAX_ENTRIES = 512
        const val DEFAULT_MAX_BYTES = 512 * 1024
        const val DEFAULT_BOOT_EPOCH_DRIFT_TOLERANCE_MS = 60_000L

        /**
         * Maximum inactivity gap between consecutive unsealed `step_detector`
         * events aggregated into the same bout bucket.
         */
        const val DEFAULT_DETECTOR_INACTIVITY_GAP_MS = 15_000L

        /**
         * Safely below Dart's `DailyStepAccumulator.defaultMaxSingleEventDelta`
         * (`50,000`) so compacted counter deltas never trigger implausible-jump
         * rejection.
         */
        const val DEFAULT_MAX_COMPACTED_COUNTER_STEP_SPAN = 40_000.0

        private const val MIN_VALID_EPOCH_MS = 0L
        // 9999-12-31T23:59:59.999Z
        private const val MAX_VALID_EPOCH_MS = 253_402_300_799_999L
        private const val MAX_DIAGNOSTIC_MESSAGE_LENGTH = 160

        private val UUID_REGEX = Regex(
            "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$",
        )
        private val UUID_SUBSTRING_REGEX = Regex(
            "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}",
        )
        private val ISO_DATE_REGEX = Regex("^(\\d{4})-(\\d{2})-(\\d{2})$")
        private val CONTROL_AND_WHITESPACE_REGEX = Regex("[\\p{Cntrl}\\s]+")

        fun normalizeOwnerUuid(rawOwnerId: String?): String? {
            val candidate = rawOwnerId?.trim()?.lowercase(Locale.ROOT) ?: return null
            if (!UUID_REGEX.matches(candidate)) {
                return null
            }
            return candidate
        }

        fun normalizeIsoDate(rawDate: String?): String? {
            val candidate = rawDate?.trim() ?: return null
            val match = ISO_DATE_REGEX.matchEntire(candidate) ?: return null
            val year = match.groupValues[1].toIntOrNull() ?: return null
            val month = match.groupValues[2].toIntOrNull() ?: return null
            val day = match.groupValues[3].toIntOrNull() ?: return null
            if (year !in 1970..9999 || month !in 1..12) {
                return null
            }
            val maxDay = when (month) {
                1, 3, 5, 7, 8, 10, 12 -> 31
                4, 6, 9, 11 -> 30
                2 -> if ((year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)) 29 else 28
                else -> 0
            }
            return if (day in 1..maxDay) candidate else null
        }
    }
}

private class SpoolJsonException(message: String) : RuntimeException(message)

/**
 * Zero-dependency strict RFC-8259 JSON parser and string escaper used by
 * [NativeStepReadingSpool] so serialization works identically on Android and
 * pure JVM unit tests without third-party libraries or Android stub issues.
 */
private object SpoolJson {
    private const val MAX_DEPTH = 16

    fun parseObject(input: String): Map<String, Any?> {
        val parser = Parser(input)
        parser.skipWhitespace()
        val value = parser.parseObject(depth = 0)
        parser.skipWhitespace()
        if (!parser.isAtEnd()) {
            throw SpoolJsonException("Unexpected trailing characters in JSON.")
        }
        return value
    }

    fun appendEscapedString(sb: StringBuilder, value: String) {
        sb.append('"')
        for (ch in value) {
            when (ch) {
                '"' -> sb.append("\\\"")
                '\\' -> sb.append("\\\\")
                '\b' -> sb.append("\\b")
                '\u000C' -> sb.append("\\f")
                '\n' -> sb.append("\\n")
                '\r' -> sb.append("\\r")
                '\t' -> sb.append("\\t")
                else -> {
                    if (ch.code < 0x20) {
                        sb.append(String.format(Locale.ROOT, "\\u%04x", ch.code))
                    } else {
                        sb.append(ch)
                    }
                }
            }
        }
        sb.append('"')
    }

    private class Parser(private val src: String) {
        private var pos: Int = 0

        fun isAtEnd(): Boolean = pos >= src.length

        fun skipWhitespace() {
            while (pos < src.length) {
                when (src[pos]) {
                    ' ', '\t', '\r', '\n' -> pos++
                    else -> return
                }
            }
        }

        fun parseObject(depth: Int): Map<String, Any?> {
            if (depth > MAX_DEPTH) throw SpoolJsonException("JSON nesting too deep.")
            expect('{')
            skipWhitespace()
            val map = LinkedHashMap<String, Any?>()
            if (peek() == '}') {
                pos++
                return map
            }
            while (true) {
                skipWhitespace()
                val key = parseString()
                if (map.containsKey(key)) {
                    throw SpoolJsonException("Duplicate JSON key: $key")
                }
                skipWhitespace()
                expect(':')
                skipWhitespace()
                map[key] = parseValue(depth + 1)
                skipWhitespace()
                when (peek()) {
                    ',' -> {
                        pos++
                    }
                    '}' -> {
                        pos++
                        return map
                    }
                    else -> throw SpoolJsonException("Expected ',' or '}' in JSON object.")
                }
            }
        }

        private fun parseArray(depth: Int): List<Any?> {
            if (depth > MAX_DEPTH) throw SpoolJsonException("JSON nesting too deep.")
            expect('[')
            skipWhitespace()
            val list = ArrayList<Any?>()
            if (peek() == ']') {
                pos++
                return list
            }
            while (true) {
                skipWhitespace()
                list.add(parseValue(depth + 1))
                skipWhitespace()
                when (peek()) {
                    ',' -> {
                        pos++
                    }
                    ']' -> {
                        pos++
                        return list
                    }
                    else -> throw SpoolJsonException("Expected ',' or ']' in JSON array.")
                }
            }
        }

        private fun parseValue(depth: Int): Any? {
            if (isAtEnd()) throw SpoolJsonException("Unexpected end of JSON.")
            return when (src[pos]) {
                '{' -> parseObject(depth)
                '[' -> parseArray(depth)
                '"' -> parseString()
                't' -> {
                    expectLiteral("true")
                    true
                }
                'f' -> {
                    expectLiteral("false")
                    false
                }
                'n' -> {
                    expectLiteral("null")
                    null
                }
                '-', in '0'..'9' -> parseNumber()
                else -> throw SpoolJsonException("Unexpected character in JSON.")
            }
        }

        private fun parseString(): String {
            expect('"')
            val sb = StringBuilder()
            while (pos < src.length) {
                val ch = src[pos++]
                when {
                    ch == '"' -> return sb.toString()
                    ch == '\\' -> {
                        if (pos >= src.length) {
                            throw SpoolJsonException("Unterminated escape sequence.")
                        }
                        when (val esc = src[pos++]) {
                            '"' -> sb.append('"')
                            '\\' -> sb.append('\\')
                            '/' -> sb.append('/')
                            'b' -> sb.append('\b')
                            'f' -> sb.append('\u000C')
                            'n' -> sb.append('\n')
                            'r' -> sb.append('\r')
                            't' -> sb.append('\t')
                            'u' -> {
                                if (pos + 4 > src.length) {
                                    throw SpoolJsonException("Incomplete unicode escape.")
                                }
                                val hex = src.substring(pos, pos + 4)
                                val codePoint = hex.toIntOrNull(16)
                                    ?: throw SpoolJsonException("Invalid unicode escape.")
                                sb.append(codePoint.toChar())
                                pos += 4
                            }
                            else -> throw SpoolJsonException("Invalid escape character: $esc")
                        }
                    }
                    ch.code < 0x20 -> throw SpoolJsonException("Unescaped control character in string.")
                    else -> sb.append(ch)
                }
            }
            throw SpoolJsonException("Unterminated JSON string.")
        }

        private fun parseNumber(): Any {
            val start = pos
            if (peek() == '-') pos++
            if (isAtEnd()) throw SpoolJsonException("Invalid JSON number.")
            if (src[pos] == '0') {
                pos++
                if (!isAtEnd() && src[pos] in '0'..'9') {
                    throw SpoolJsonException("Leading zero in JSON number.")
                }
            } else if (src[pos] in '1'..'9') {
                while (!isAtEnd() && src[pos] in '0'..'9') pos++
            } else {
                throw SpoolJsonException("Invalid JSON number.")
            }

            var isFloat = false
            if (!isAtEnd() && src[pos] == '.') {
                isFloat = true
                pos++
                if (isAtEnd() || src[pos] !in '0'..'9') {
                    throw SpoolJsonException("Invalid fractional JSON number.")
                }
                while (!isAtEnd() && src[pos] in '0'..'9') pos++
            }
            if (!isAtEnd() && (src[pos] == 'e' || src[pos] == 'E')) {
                isFloat = true
                pos++
                if (!isAtEnd() && (src[pos] == '+' || src[pos] == '-')) pos++
                if (isAtEnd() || src[pos] !in '0'..'9') {
                    throw SpoolJsonException("Invalid exponent in JSON number.")
                }
                while (!isAtEnd() && src[pos] in '0'..'9') pos++
            }

            val token = src.substring(start, pos)
            return if (isFloat) {
                val parsed = token.toDoubleOrNull()
                    ?: throw SpoolJsonException("Invalid floating-point number.")
                if (!parsed.isFinite()) throw SpoolJsonException("Non-finite number.")
                parsed
            } else {
                token.toLongOrNull() ?: throw SpoolJsonException("Integer overflow in JSON number.")
            }
        }

        private fun expect(expected: Char) {
            if (isAtEnd() || src[pos] != expected) {
                throw SpoolJsonException("Expected '$expected'.")
            }
            pos++
        }

        private fun expectLiteral(literal: String) {
            if (!src.startsWith(literal, pos)) {
                throw SpoolJsonException("Expected '$literal'.")
            }
            pos += literal.length
        }

        private fun peek(): Char? = if (pos < src.length) src[pos] else null
    }
}
