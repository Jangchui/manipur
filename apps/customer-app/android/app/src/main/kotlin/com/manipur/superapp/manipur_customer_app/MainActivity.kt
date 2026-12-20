package com.manipur.superapp.manipur_customer_app

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val LOCATION_CHANNEL = "com.manipur.superapp/location"
        private const val REQ_LOCATION_PERMISSION = 4107
        private const val LOCATION_TIMEOUT_MS = 10_000L
    }

    private var pendingResult: MethodChannel.Result? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LOCATION_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getCurrentLocation" -> handleGetCurrentLocation(result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun handleGetCurrentLocation(result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("BUSY", "Location request already in progress", null)
            return
        }
        if (hasLocationPermission()) {
            fetchLocation(result)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            pendingResult = result
            requestPermissions(
                arrayOf(
                    Manifest.permission.ACCESS_FINE_LOCATION,
                    Manifest.permission.ACCESS_COARSE_LOCATION,
                ),
                REQ_LOCATION_PERMISSION,
            )
        } else {
            result.error("PERMISSION_DENIED", "Location permission is required", null)
        }
    }

    private fun hasLocationPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val fine = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val coarse = checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        return fine || coarse
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQ_LOCATION_PERMISSION) return
        val result = pendingResult ?: return
        pendingResult = null
        val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
        if (granted) {
            fetchLocation(result)
        } else {
            result.error("PERMISSION_DENIED", "Location permission was denied", null)
        }
    }

    @SuppressLint("MissingPermission")
    private fun fetchLocation(result: MethodChannel.Result) {
        val manager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (manager == null) {
            result.error("UNAVAILABLE", "Location service is unavailable on this device", null)
            return
        }

        val gpsEnabled = try {
            manager.isProviderEnabled(LocationManager.GPS_PROVIDER)
        } catch (_: Exception) {
            false
        }
        val netEnabled = try {
            manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        } catch (_: Exception) {
            false
        }
        if (!gpsEnabled && !netEnabled) {
            result.error("SERVICES_DISABLED", "Location services are turned off. Enable GPS and try again.", null)
            return
        }

        val provider = when {
            gpsEnabled -> LocationManager.GPS_PROVIDER
            else -> LocationManager.NETWORK_PROVIDER
        }

        val lastKnown = bestLastKnownLocation(manager)
        var replied = false
        var listener: LocationListener? = null
        var timeoutRunnable: Runnable? = null

        fun finishSuccess(loc: Location) {
            if (replied) return
            replied = true
            timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
            listener?.let {
                try {
                    manager.removeUpdates(it)
                } catch (_: Exception) {
                }
            }
            result.success(
                mapOf(
                    "lat" to loc.latitude,
                    "lng" to loc.longitude,
                    "accuracyM" to loc.accuracy.toDouble(),
                ),
            )
        }

        fun finishErrorOrFallback() {
            if (replied) return
            if (lastKnown != null) {
                finishSuccess(lastKnown)
                return
            }
            replied = true
            listener?.let {
                try {
                    manager.removeUpdates(it)
                } catch (_: Exception) {
                }
            }
            result.error("UNAVAILABLE", "Could not determine current location", null)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                manager.getCurrentLocation(
                    provider,
                    null,
                    mainExecutor,
                ) { location ->
                    if (location != null) {
                        finishSuccess(location)
                    } else {
                        finishErrorOrFallback()
                    }
                }
                val timeout = Runnable { finishErrorOrFallback() }
                timeoutRunnable = timeout
                mainHandler.postDelayed(timeout, LOCATION_TIMEOUT_MS)
                return
            } catch (_: Exception) {
                // Fall through to legacy single-update listener below.
            }
        }

        val singleListener = object : LocationListener {
            override fun onLocationChanged(location: Location) {
                finishSuccess(location)
            }

            @Deprecated("Deprecated in Android API")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
            override fun onProviderEnabled(provider: String) {}
            override fun onProviderDisabled(provider: String) {}
        }
        listener = singleListener

        val timeout = Runnable { finishErrorOrFallback() }
        timeoutRunnable = timeout
        mainHandler.postDelayed(timeout, LOCATION_TIMEOUT_MS)
        try {
            @Suppress("DEPRECATION")
            manager.requestSingleUpdate(provider, singleListener, Looper.getMainLooper())
        } catch (_: Exception) {
            mainHandler.removeCallbacks(timeout)
            finishErrorOrFallback()
        }
    }

    @SuppressLint("MissingPermission")
    private fun bestLastKnownLocation(manager: LocationManager): Location? {
        val candidates = listOf(
            LocationManager.GPS_PROVIDER,
            LocationManager.NETWORK_PROVIDER,
            LocationManager.PASSIVE_PROVIDER,
        )
        var best: Location? = null
        for (p in candidates) {
            val loc = try {
                manager.getLastKnownLocation(p)
            } catch (_: Exception) {
                null
            } ?: continue
            if (best == null || loc.time > best.time) {
                best = loc
            }
        }
        return best
    }
}
