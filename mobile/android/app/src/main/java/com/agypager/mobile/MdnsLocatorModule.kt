package com.agypager.mobile

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Handler
import android.os.Looper
import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactContextBaseJavaModule
import com.facebook.react.bridge.ReactMethod
import java.nio.charset.StandardCharsets

class MdnsLocatorModule(reactContext: ReactApplicationContext) :
    ReactContextBaseJavaModule(reactContext) {

    override fun getName(): String = "AgyMdnsLocator"

    @ReactMethod
    fun locate(serviceID: String, timeoutMs: Int, promise: Promise) {
        val nsd = reactApplicationContext.getSystemService(Context.NSD_SERVICE) as? NsdManager
        if (nsd == null) {
            promise.resolve(null)
            return
        }

        var finished = false
        val handler = Handler(Looper.getMainLooper())
        lateinit var discoveryListener: NsdManager.DiscoveryListener

        fun finish(host: String?, port: Int?) {
            if (finished) return
            finished = true
            try {
                nsd.stopServiceDiscovery(discoveryListener)
            } catch (_: Throwable) {}
            if (host != null && port != null) {
                val map = Arguments.createMap().apply {
                    putString("host", host)
                    putInt("port", port)
                }
                promise.resolve(map)
            } else {
                promise.resolve(null)
            }
        }

        discoveryListener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(regType: String) {}
            override fun onDiscoveryStopped(serviceType: String) {}
            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) = finish(null, null)
            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {}
            override fun onServiceLost(serviceInfo: NsdServiceInfo) {}

            override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                nsd.resolveService(serviceInfo, object : NsdManager.ResolveListener {
                    override fun onResolveFailed(info: NsdServiceInfo, errorCode: Int) {}
                    override fun onServiceResolved(resolved: NsdServiceInfo) {
                        val txtId = resolved.attributes["id"]?.toString(StandardCharsets.UTF_8)
                        if (txtId == serviceID) {
                            finish(resolved.host?.hostAddress, resolved.port)
                        }
                    }
                })
            }
        }

        nsd.discoverServices("_agypager._tcp.", NsdManager.PROTOCOL_DNS_SD, discoveryListener)
        handler.postDelayed({ finish(null, null) }, timeoutMs.coerceAtLeast(500).toLong())
    }
}
