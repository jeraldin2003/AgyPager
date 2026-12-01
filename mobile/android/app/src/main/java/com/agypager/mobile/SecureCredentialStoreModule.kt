package com.agypager.mobile

import android.content.Context
import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactContextBaseJavaModule
import com.facebook.react.bridge.ReactMethod
import com.facebook.react.bridge.ReadableMap
import org.json.JSONObject
import java.util.UUID

class SecureCredentialStoreModule(reactContext: ReactApplicationContext) :
    ReactContextBaseJavaModule(reactContext) {

    private val prefs by lazy {
        reactApplicationContext.getSharedPreferences("agypager_credentials", Context.MODE_PRIVATE)
    }

    override fun getName(): String = "AgySecureCredentialStore"

    @ReactMethod
    fun loadPairing(promise: Promise) {
        val raw = prefs.getString("pairing", null)
        if (raw == null) {
            promise.resolve(null)
            return
        }
        try {
            val json = JSONObject(raw)
            val map = Arguments.createMap().apply {
                putInt("version", json.getInt("version"))
                putString("serviceID", json.getString("serviceID"))
                putString("host", json.getString("host"))
                putInt("port", json.getInt("port"))
                if (json.has("relayURL") && !json.isNull("relayURL")) {
                    putString("relayURL", json.getString("relayURL"))
                }
                putString("secret", json.getString("secret"))
            }
            promise.resolve(map)
        } catch (_: Throwable) {
            promise.resolve(null)
        }
    }

    @ReactMethod
    fun savePairing(pairing: ReadableMap, promise: Promise) {
        val json = JSONObject().apply {
            put("version", pairing.getInt("version"))
            put("serviceID", pairing.getString("serviceID"))
            put("host", pairing.getString("host"))
            put("port", pairing.getInt("port"))
            if (pairing.hasKey("relayURL") && !pairing.isNull("relayURL")) {
                put("relayURL", pairing.getString("relayURL"))
            }
            put("secret", pairing.getString("secret"))
        }
        prefs.edit().putString("pairing", json.toString()).apply()
        promise.resolve(null)
    }

    @ReactMethod
    fun clearPairing(promise: Promise) {
        prefs.edit().remove("pairing").apply()
        promise.resolve(null)
    }

    @ReactMethod
    fun reserveNextSequence(promise: Promise) {
        val next = prefs.getLong("sequence", 0L) + 1L
        prefs.edit().putLong("sequence", next).apply()
        promise.resolve(next.toDouble())
    }

    @ReactMethod
    fun getOrCreateDeviceId(promise: Promise) {
        val existing = prefs.getString("deviceId", null)
        if (existing != null) {
            promise.resolve(existing)
            return
        }
        val created = UUID.randomUUID().toString().lowercase()
        prefs.edit().putString("deviceId", created).apply()
        promise.resolve(created)
    }
}
