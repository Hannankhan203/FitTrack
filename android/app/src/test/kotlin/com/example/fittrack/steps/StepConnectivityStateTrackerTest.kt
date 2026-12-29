package com.example.fittrack.steps

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class StepConnectivityStateTrackerTest {

    @Test
    fun initialOnlineStateDoesNotEmitSpuriousRestoredTransition() {
        val tracker = StepConnectivityStateTracker()
        tracker.initialize(currentlyUsable = true, activeNetworkId = "net-1")

        assertTrue(tracker.isUsableNetworkAvailable)
        assertEquals(
            StepConnectivityTransition.UNCHANGED,
            tracker.onNetworkCapabilitiesChanged("net-1", true),
        )
        assertTrue(tracker.isUsableNetworkAvailable)
    }

    @Test
    fun offlineToOnlineTransitionEmitsSingleRestoredEvent() {
        val tracker = StepConnectivityStateTracker()
        tracker.initialize(currentlyUsable = false)

        assertFalse(tracker.isUsableNetworkAvailable)
        assertEquals(
            StepConnectivityTransition.RESTORED,
            tracker.onNetworkCapabilitiesChanged("net-1", true),
        )
        assertTrue(tracker.isUsableNetworkAvailable)

        // Repeated capability updates while already online must be deduplicated.
        assertEquals(
            StepConnectivityTransition.UNCHANGED,
            tracker.onNetworkCapabilitiesChanged("net-1", true),
        )
        assertEquals(
            StepConnectivityTransition.UNCHANGED,
            tracker.onNetworkCapabilitiesChanged("net-1", true),
        )
    }

    @Test
    fun unvalidatedNetworkDoesNotEmitRestoredUntilValidated() {
        val tracker = StepConnectivityStateTracker()
        tracker.initialize(currentlyUsable = false)

        assertEquals(
            StepConnectivityTransition.UNCHANGED,
            tracker.onNetworkCapabilitiesChanged("wifi-1", false),
        )
        assertFalse(tracker.isUsableNetworkAvailable)

        assertEquals(
            StepConnectivityTransition.RESTORED,
            tracker.onNetworkCapabilitiesChanged("wifi-1", true),
        )
        assertTrue(tracker.isUsableNetworkAvailable)
    }

    @Test
    fun networkLostFollowedByNewUsableNetworkEmitsLostThenRestored() {
        val tracker = StepConnectivityStateTracker()
        tracker.initialize(currentlyUsable = false)
        assertEquals(
            StepConnectivityTransition.RESTORED,
            tracker.onNetworkCapabilitiesChanged("wifi-1", true),
        )

        assertEquals(
            StepConnectivityTransition.LOST,
            tracker.onNetworkLost("wifi-1"),
        )
        assertFalse(tracker.isUsableNetworkAvailable)

        // Duplicate lost callbacks stay quiet.
        assertEquals(
            StepConnectivityTransition.UNCHANGED,
            tracker.onNetworkLost("wifi-1"),
        )

        assertEquals(
            StepConnectivityTransition.RESTORED,
            tracker.onNetworkCapabilitiesChanged("cell-2", true),
        )
        assertTrue(tracker.isUsableNetworkAvailable)
    }

    @Test
    fun multiNetworkHandoffDoesNotEmitSpuriousLostOrRestored() {
        val tracker = StepConnectivityStateTracker()
        tracker.initialize(currentlyUsable = false)

        assertEquals(
            StepConnectivityTransition.RESTORED,
            tracker.onNetworkCapabilitiesChanged("wifi-1", true),
        )
        // Cellular comes up alongside Wi-Fi.
        assertEquals(
            StepConnectivityTransition.UNCHANGED,
            tracker.onNetworkCapabilitiesChanged("cell-2", true),
        )
        // Wi-Fi drops while cellular stays usable.
        assertEquals(
            StepConnectivityTransition.UNCHANGED,
            tracker.onNetworkLost("wifi-1"),
        )
        assertTrue(tracker.isUsableNetworkAvailable)

        // Only when cellular also drops does the device become offline.
        assertEquals(
            StepConnectivityTransition.LOST,
            tracker.onNetworkLost("cell-2"),
        )
        assertFalse(tracker.isUsableNetworkAvailable)
    }

    @Test
    fun onUnavailableTransitionsToOfflineAndAllowsSubsequentRestore() {
        val tracker = StepConnectivityStateTracker()
        tracker.initialize(currentlyUsable = true, activeNetworkId = "net-1")

        assertEquals(
            StepConnectivityTransition.LOST,
            tracker.onUnavailable(),
        )
        assertFalse(tracker.isUsableNetworkAvailable)

        assertEquals(
            StepConnectivityTransition.RESTORED,
            tracker.onNetworkCapabilitiesChanged("net-3", true),
        )
        assertTrue(tracker.isUsableNetworkAvailable)
    }

    @Test
    fun resetClearsTrackedStateAcrossUnregisterAndReregisterLifecycle() {
        val tracker = StepConnectivityStateTracker()
        tracker.initialize(currentlyUsable = false)
        assertEquals(
            StepConnectivityTransition.RESTORED,
            tracker.onNetworkCapabilitiesChanged("net-1", true),
        )

        tracker.reset()
        assertFalse(tracker.isUsableNetworkAvailable)

        // Re-seeding offline and regaining connectivity works cleanly.
        tracker.initialize(currentlyUsable = false)
        assertEquals(
            StepConnectivityTransition.RESTORED,
            tracker.onNetworkCapabilitiesChanged("net-2", true),
        )
    }
}
