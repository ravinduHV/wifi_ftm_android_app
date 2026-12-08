package com.research.wifirtt

import android.annotation.SuppressLint
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.wifi.ScanResult
import android.net.wifi.WifiManager
import android.net.wifi.rtt.RangingRequest
import android.net.wifi.rtt.RangingResult
import android.net.wifi.rtt.RangingResultCallback
import android.net.wifi.rtt.WifiRttManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import kotlin.math.min

/**
 * Minimal Kotlin bridge exposing Android's native WifiRttManager (802.11mc)
 * and WifiManager scanning to Dart via MethodChannel + EventChannel.
 *
 * All positioning math, calibration, filtering, and CSV logging live in Dart.
 */
class RttBridge(private val context: Context) :
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {

    companion object {
        private const val METHOD_CHANNEL = "com.research.wifirtt/methods"
        private const val EVENT_CHANNEL = "com.research.wifirtt/events"
        private const val MIN_INTERVAL_MS = 500L
        private const val MAX_BACKOFF_MS = 15000L
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val wifiManager =
        context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
    private val rttManager =
        context.applicationContext.getSystemService(Context.WIFI_RTT_RANGING_SERVICE) as? WifiRttManager
    private val locationManager =
        context.applicationContext.getSystemService(Context.LOCATION_SERVICE) as? LocationManager

    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var eventSink: EventChannel.EventSink? = null

    private var rttStateReceiverRegistered = false
    private var scanReceiverRegistered = false

    private var isRanging = false
    private var rangingInFlight = false
    private var baseIntervalMs = 2000L
    private var currentDelayMs = 2000L
    private var ssidPrefixFilter = ""
    private var cachedResponders: List<ScanResult> = emptyList()

    private val rttStateReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            if (intent?.action == WifiRttManager.ACTION_WIFI_RTT_STATE_CHANGED) {
                emitAvailability()
            }
        }
    }

    private val scanResultsReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            if (intent?.action == WifiManager.SCAN_RESULTS_AVAILABLE_ACTION) {
                val responders = collectResponders(ssidPrefixFilter)
                cachedResponders = responders
                emitEvent(
                    mapOf(
                        "type" to "scan",
                        "responders" to responders.map { scanResultToMap(it) }
                    )
                )
            }
        }
    }

    private val rangingRunnable = Runnable {
        performRangingTick()
    }

    fun attach(messenger: BinaryMessenger) {
        methodChannel = MethodChannel(messenger, METHOD_CHANNEL).also {
            it.setMethodCallHandler(this)
        }
        eventChannel = EventChannel(messenger, EVENT_CHANNEL).also {
            it.setStreamHandler(this)
        }
        registerReceivers()
    }

    fun dispose() {
        stopRangingLoop()
        unregisterReceivers()
        methodChannel?.setMethodCallHandler(null)
        eventChannel?.setStreamHandler(null)
        eventSink = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        emitAvailability()
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getCapabilities" -> {
                result.success(
                    mapOf(
                        "hasRttFeature" to hasRttFeature(),
                        "isAvailable" to isRttAvailable(),
                        "isLocationEnabled" to isLocationEnabled(),
                        "maxPeers" to RangingRequest.getMaxPeers(),
                        "sdkInt" to Build.VERSION.SDK_INT
                    )
                )
            }

            "scanResponders" -> {
                val prefix = call.argument<String>("ssidPrefix") ?: ""
                ssidPrefixFilter = prefix
                @Suppress("DEPRECATION")
                val scanTriggered = try {
                    wifiManager.startScan()
                } catch (_: SecurityException) {
                    false
                }
                val responders = collectResponders(prefix)
                cachedResponders = responders
                result.success(
                    mapOf(
                        "scanTriggered" to scanTriggered,
                        "responders" to responders.map { scanResultToMap(it) }
                    )
                )
            }

            "startRanging" -> {
                val intervalMs = (call.argument<Number>("intervalMs")?.toLong() ?: 2000L)
                    .coerceAtLeast(MIN_INTERVAL_MS)
                val prefix = call.argument<String>("ssidPrefix") ?: ""
                baseIntervalMs = intervalMs
                currentDelayMs = intervalMs
                ssidPrefixFilter = prefix

                if (!hasRttFeature() || rttManager == null) {
                    result.error("UNSUPPORTED", "Device does not support FEATURE_WIFI_RTT.", null)
                    return
                }
                if (!isRttAvailable()) {
                    result.error("UNAVAILABLE", "WifiRttManager is currently unavailable.", null)
                    return
                }
                if (!isLocationEnabled()) {
                    result.error("LOCATION_OFF", "System Location is disabled.", null)
                    return
                }

                // Refresh cached 802.11mc responders before starting the loop.
                cachedResponders = collectResponders(prefix)
                isRanging = true
                mainHandler.removeCallbacks(rangingRunnable)
                mainHandler.post(rangingRunnable)
                result.success(true)
            }

            "stopRanging" -> {
                stopRangingLoop()
                result.success(true)
            }

            "updateConfig" -> {
                val intervalMs = (call.argument<Number>("intervalMs")?.toLong() ?: baseIntervalMs)
                    .coerceAtLeast(MIN_INTERVAL_MS)
                val prefix = call.argument<String>("ssidPrefix") ?: ssidPrefixFilter
                baseIntervalMs = intervalMs
                ssidPrefixFilter = prefix
                cachedResponders = collectResponders(prefix)
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    private fun stopRangingLoop() {
        isRanging = false
        rangingInFlight = false
        mainHandler.removeCallbacks(rangingRunnable)
    }

    @SuppressLint("MissingPermission")
    private fun performRangingTick() {
        if (!isRanging) return
        if (rangingInFlight) {
            scheduleNextTick(currentDelayMs)
            return
        }

        val manager = rttManager
        if (manager == null || !manager.isAvailable || !isLocationEnabled()) {
            emitAvailability()
            applyBackoff(-1, "RTT unavailable or Location disabled")
            return
        }

        val responders = collectResponders(ssidPrefixFilter).also { cachedResponders = it }
        if (responders.isEmpty()) {
            emitEvent(
                mapOf(
                    "type" to "info",
                    "message" to "No 802.11mc responders found matching prefix '$ssidPrefixFilter'."
                )
            )
            scheduleNextTick(baseIntervalMs)
            return
        }

        val maxPeers = RangingRequest.getMaxPeers()
        val targets = responders
            .sortedByDescending { it.level }
            .take(maxPeers)

        val request = RangingRequest.Builder()
            .addAccessPoints(targets)
            .build()

        rangingInFlight = true
        try {
            manager.startRanging(
                request,
                context.mainExecutor,
                object : RangingResultCallback() {
                    override fun onRangingFailure(code: Int) {
                        rangingInFlight = false
                        applyBackoff(code, "onRangingFailure(code=$code)")
                    }

                    override fun onRangingResults(results: MutableList<RangingResult>) {
                        rangingInFlight = false
                        // Reset backoff after a successful ranging callback.
                        currentDelayMs = baseIntervalMs
                        val nowWallMs = System.currentTimeMillis()
                        val mapped = results.map { r -> rangingResultToMap(r, nowWallMs) }
                        emitEvent(
                            mapOf(
                                "type" to "ranging",
                                "wallTimestampMs" to nowWallMs,
                                "results" to mapped
                            )
                        )
                        if (isRanging) {
                            scheduleNextTick(baseIntervalMs)
                        }
                    }
                }
            )
        } catch (se: SecurityException) {
            rangingInFlight = false
            applyBackoff(-2, "Missing Wi-Fi / Location permission: ${se.message}")
        } catch (e: Exception) {
            rangingInFlight = false
            applyBackoff(-3, "Ranging exception: ${e.message}")
        }
    }

    private fun applyBackoff(code: Int, message: String) {
        currentDelayMs = min(MAX_BACKOFF_MS, (currentDelayMs * 2).coerceAtLeast(baseIntervalMs * 2))
        emitEvent(
            mapOf(
                "type" to "error",
                "code" to code,
                "message" to message,
                "backoffMs" to currentDelayMs
            )
        )
        if (isRanging) {
            scheduleNextTick(currentDelayMs)
        }
    }

    private fun scheduleNextTick(delayMs: Long) {
        mainHandler.removeCallbacks(rangingRunnable)
        mainHandler.postDelayed(rangingRunnable, delayMs)
    }

    private fun hasRttFeature(): Boolean =
        context.packageManager.hasSystemFeature(PackageManager.FEATURE_WIFI_RTT)

    private fun isRttAvailable(): Boolean =
        hasRttFeature() && (rttManager?.isAvailable == true)

    private fun isLocationEnabled(): Boolean =
        locationManager?.isLocationEnabled == true

    private fun emitAvailability() {
        emitEvent(
            mapOf(
                "type" to "availability",
                "hasRttFeature" to hasRttFeature(),
                "isAvailable" to isRttAvailable(),
                "isLocationEnabled" to isLocationEnabled(),
                "maxPeers" to RangingRequest.getMaxPeers()
            )
        )
    }

    private fun emitEvent(payload: Map<String, Any?>) {
        mainHandler.post {
            eventSink?.success(payload)
        }
    }

    @SuppressLint("MissingPermission")
    private fun collectResponders(prefix: String): List<ScanResult> {
        val rawResults = try {
            wifiManager.scanResults ?: emptyList()
        } catch (_: SecurityException) {
            emptyList()
        }

        return rawResults.filter { sr ->
            if (!sr.is80211mcResponder) return@filter false
            if (prefix.isEmpty()) return@filter true
            extractSsid(sr).startsWith(prefix)
        }
    }

    private fun extractSsid(sr: ScanResult): String {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            sr.wifiSsid?.toString()?.removeSurrounding("\"") ?: ""
        } else {
            @Suppress("DEPRECATION")
            sr.SSID ?: ""
        }
    }

    private fun scanResultToMap(sr: ScanResult): Map<String, Any?> {
        return mapOf(
            "bssid" to (sr.BSSID ?: "").lowercase(Locale.US),
            "ssid" to extractSsid(sr),
            "rssi" to sr.level,
            "frequency" to sr.frequency,
            "is80211mcResponder" to sr.is80211mcResponder
        )
    }

    private fun rangingResultToMap(r: RangingResult, wallTimestampMs: Long): Map<String, Any?> {
        val bssid = r.macAddress?.toString()?.lowercase(Locale.US) ?: ""
        val status = r.status
        return if (status == RangingResult.STATUS_SUCCESS) {
            mapOf(
                "bssid" to bssid,
                "status" to status,
                "distanceMm" to r.distanceMm,
                "distanceStdDevMm" to r.distanceStdDevMm,
                "rssi" to r.rssi,
                "numAttemptedMeasurements" to r.numAttemptedMeasurements,
                "numSuccessfulMeasurements" to r.numSuccessfulMeasurements,
                "rangingTimestampMillis" to r.rangingTimestampMillis,
                "wallTimestampMs" to wallTimestampMs
            )
        } else {
            // Android throws IllegalStateException if distance/RSSI fields are read when status != STATUS_SUCCESS.
            mapOf(
                "bssid" to bssid,
                "status" to status,
                "distanceMm" to null,
                "distanceStdDevMm" to null,
                "rssi" to null,
                "numAttemptedMeasurements" to 0,
                "numSuccessfulMeasurements" to 0,
                "rangingTimestampMillis" to 0L,
                "wallTimestampMs" to wallTimestampMs
            )
        }
    }

    private fun registerReceivers() {
        val rttFilter = IntentFilter(WifiRttManager.ACTION_WIFI_RTT_STATE_CHANGED)
        val scanFilter = IntentFilter(WifiManager.SCAN_RESULTS_AVAILABLE_ACTION)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(rttStateReceiver, rttFilter, Context.RECEIVER_NOT_EXPORTED)
            context.registerReceiver(scanResultsReceiver, scanFilter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(rttStateReceiver, rttFilter)
            context.registerReceiver(scanResultsReceiver, scanFilter)
        }
        rttStateReceiverRegistered = true
        scanReceiverRegistered = true
    }

    private fun unregisterReceivers() {
        if (rttStateReceiverRegistered) {
            runCatching { context.unregisterReceiver(rttStateReceiver) }
            rttStateReceiverRegistered = false
        }
        if (scanReceiverRegistered) {
            runCatching { context.unregisterReceiver(scanResultsReceiver) }
            scanReceiverRegistered = false
        }
    }
}
