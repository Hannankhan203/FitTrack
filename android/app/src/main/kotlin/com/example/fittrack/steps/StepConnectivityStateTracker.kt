package com.example.fittrack.steps

/**
 * Result of updating network usability in [StepConnectivityStateTracker].
 */
enum class StepConnectivityTransition {
    /** Transitioned from no usable network to at least one usable network. */
    RESTORED,

    /** Transitioned from having a usable network to having none. */
    LOST,

    /** No usability boundary was crossed (deduplicated repeat or handoff). */
    UNCHANGED,
}

/**
 * Pure, thread-safe state machine that tracks usable network availability
 * across Android [android.net.ConnectivityManager.NetworkCallback] events and
 * emits [StepConnectivityTransition.RESTORED] strictly when transitioning from
 * no usable network to a usable network.
 *
 * Keeps network handles keyed by a string identifier so handoffs between two
 * simultaneously usable networks (for example Wi-Fi and cellular) do not emit
 * spurious lost/restored churn, and repeated `onCapabilitiesChanged` callbacks
 * on an already-usable network are deduplicated cleanly.
 */
class StepConnectivityStateTracker {
    private val lock = Any()
    private val networkUsability = LinkedHashMap<String, Boolean>()
    private var initialized: Boolean = false
    private var hadUsableNetwork: Boolean = false

    val isUsableNetworkAvailable: Boolean
        get() = synchronized(lock) { hadUsableNetwork }

    /**
     * Initializes the tracker with the current snapshot observed at callback
     * registration time so an already-online startup does not emit a false
     * restoration edge.
     */
    fun initialize(
        currentlyUsable: Boolean,
        activeNetworkId: String? = null,
    ) {
        synchronized(lock) {
            networkUsability.clear()
            if (activeNetworkId != null && currentlyUsable) {
                networkUsability[activeNetworkId] = true
            }
            initialized = true
            hadUsableNetwork = currentlyUsable
        }
    }

    /**
     * Records the usability of [networkId] (for example from
     * `onCapabilitiesChanged`).
     */
    fun onNetworkCapabilitiesChanged(
        networkId: String,
        isUsable: Boolean,
    ): StepConnectivityTransition = synchronized(lock) {
        if (!initialized) {
            initialized = true
        }
        networkUsability[networkId] = isUsable
        evaluateTransitionLocked()
    }

    /**
     * Records that [networkId] was lost (`onLost`).
     */
    fun onNetworkLost(networkId: String): StepConnectivityTransition = synchronized(lock) {
        if (!initialized) {
            initialized = true
        }
        networkUsability.remove(networkId)
        evaluateTransitionLocked()
    }

    /**
     * Records that Android reported no network available (`onUnavailable`).
     */
    fun onUnavailable(): StepConnectivityTransition = synchronized(lock) {
        if (!initialized) {
            initialized = true
        }
        networkUsability.clear()
        evaluateTransitionLocked()
    }

    /**
     * Clears tracked state when the monitor stops or unregisters.
     */
    fun reset() {
        synchronized(lock) {
            networkUsability.clear()
            initialized = false
            hadUsableNetwork = false
        }
    }

    private fun evaluateTransitionLocked(): StepConnectivityTransition {
        val nowUsable = networkUsability.values.any { it }
        val previous = hadUsableNetwork
        hadUsableNetwork = nowUsable
        return when {
            !previous && nowUsable -> StepConnectivityTransition.RESTORED
            previous && !nowUsable -> StepConnectivityTransition.LOST
            else -> StepConnectivityTransition.UNCHANGED
        }
    }
}
