package com.example.fittrack.steps

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build

/**
 * Lightweight Android [ConnectivityManager.NetworkCallback] monitor that
 * observes transitions from no usable network to an available usable network
 * (`NET_CAPABILITY_INTERNET` and, on API 23+, `NET_CAPABILITY_VALIDATED`).
 *
 * Strictly reports local OS network availability transitions as a sync
 * re-evaluation signal — it never claims remote backend (Supabase)
 * reachability, never performs network requests, and never starts background
 * or headless Flutter engines.
 */
class StepConnectivityMonitor(
    context: Context,
    private val stateTracker: StepConnectivityStateTracker = StepConnectivityStateTracker(),
) {
    private val appContext = context.applicationContext
    private val connectivityManager: ConnectivityManager? =
        appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
    private val lock = Any()

    private var activeCallback: ConnectivityManager.NetworkCallback? = null
    private var onRestoredListener: ((Long) -> Unit)? = null

    val isRegistered: Boolean
        get() = synchronized(lock) { activeCallback != null }

    /**
     * Queries Android's current active network snapshot without claiming
     * remote backend reachability.
     */
    fun isUsableNetworkAvailable(): Boolean {
        val cm = connectivityManager ?: return false
        return try {
            queryActiveNetworkUsability(cm).first
        } catch (_: SecurityException) {
            false
        } catch (_: RuntimeException) {
            false
        }
    }

    /**
     * Registers a single [ConnectivityManager.NetworkCallback] and invokes
     * [onNetworkRestored] whenever connectivity transitions from unavailable
     * to a usable network. Idempotent: duplicate calls replace the listener
     * without registering a second Android callback.
     */
    fun start(onNetworkRestored: (timestampEpochMs: Long) -> Unit): Boolean {
        synchronized(lock) {
            onRestoredListener = onNetworkRestored
            if (activeCallback != null) {
                return true
            }
            val cm = connectivityManager ?: return false

            val (initialUsable, activeNetworkId) = try {
                queryActiveNetworkUsability(cm)
            } catch (_: SecurityException) {
                Pair(false, null)
            } catch (_: RuntimeException) {
                Pair(false, null)
            }
            stateTracker.initialize(
                currentlyUsable = initialUsable,
                activeNetworkId = activeNetworkId,
            )

            val callback = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    val capabilities = safeGetCapabilities(cm, network)
                    if (capabilities != null) {
                        handleCapabilities(network, capabilities)
                    } else if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
                        handleUsabilityUpdate(network, true)
                    }
                }

                override fun onCapabilitiesChanged(
                    network: Network,
                    networkCapabilities: NetworkCapabilities,
                ) {
                    handleCapabilities(network, networkCapabilities)
                }

                override fun onLost(network: Network) {
                    val transition = stateTracker.onNetworkLost(networkKey(network))
                    if (transition == StepConnectivityTransition.RESTORED) {
                        dispatchRestored()
                    }
                }

                override fun onUnavailable() {
                    stateTracker.onUnavailable()
                }
            }

            return try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    cm.registerDefaultNetworkCallback(callback)
                } else {
                    val request = NetworkRequest.Builder()
                        .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                        .build()
                    cm.registerNetworkCallback(request, callback)
                }
                activeCallback = callback
                true
            } catch (_: SecurityException) {
                stateTracker.reset()
                activeCallback = null
                onRestoredListener = null
                false
            } catch (_: RuntimeException) {
                stateTracker.reset()
                activeCallback = null
                onRestoredListener = null
                false
            }
        }
    }

    /**
     * Unregisters the active [ConnectivityManager.NetworkCallback] and clears
     * all listener references. Safe to call repeatedly.
     */
    fun stop() {
        val cm: ConnectivityManager?
        val callbackToUnregister: ConnectivityManager.NetworkCallback?
        synchronized(lock) {
            cm = connectivityManager
            callbackToUnregister = activeCallback
            activeCallback = null
            onRestoredListener = null
            stateTracker.reset()
        }
        if (cm != null && callbackToUnregister != null) {
            try {
                cm.unregisterNetworkCallback(callbackToUnregister)
            } catch (_: IllegalArgumentException) {
                // Already unregistered by Android.
            } catch (_: RuntimeException) {
                // Best-effort cleanup during teardown.
            }
        }
    }

    private fun handleCapabilities(
        network: Network,
        capabilities: NetworkCapabilities,
    ) {
        val usable = isCapabilitiesUsable(capabilities)
        handleUsabilityUpdate(network, usable)
    }

    private fun handleUsabilityUpdate(network: Network, usable: Boolean) {
        val transition = stateTracker.onNetworkCapabilitiesChanged(
            networkId = networkKey(network),
            isUsable = usable,
        )
        if (transition == StepConnectivityTransition.RESTORED) {
            dispatchRestored()
        }
    }

    private fun dispatchRestored() {
        val listener = synchronized(lock) {
            if (activeCallback == null) null else onRestoredListener
        }
        listener?.invoke(System.currentTimeMillis())
    }

    private fun safeGetCapabilities(
        cm: ConnectivityManager,
        network: Network,
    ): NetworkCapabilities? = try {
        cm.getNetworkCapabilities(network)
    } catch (_: SecurityException) {
        null
    } catch (_: RuntimeException) {
        null
    }

    @Suppress("DEPRECATION")
    private fun queryActiveNetworkUsability(
        cm: ConnectivityManager,
    ): Pair<Boolean, String?> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val active = cm.activeNetwork ?: return Pair(false, null)
            val capabilities = cm.getNetworkCapabilities(active) ?: return Pair(false, null)
            return Pair(isCapabilitiesUsable(capabilities), networkKey(active))
        }
        val info = cm.activeNetworkInfo
        return Pair(info != null && info.isConnected, null)
    }

    private fun isCapabilitiesUsable(capabilities: NetworkCapabilities): Boolean {
        val hasInternet = capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        if (!hasInternet) return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
        } else {
            true
        }
    }

    private fun networkKey(network: Network): String = network.toString()
}
