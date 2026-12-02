package com.agypager.mobile

import android.util.Base64
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactContextBaseJavaModule
import com.facebook.react.bridge.ReactMethod
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

class CryptoModule(reactContext: ReactApplicationContext) :
    ReactContextBaseJavaModule(reactContext) {

    override fun getName(): String = "AgyCrypto"

    @ReactMethod
    fun hmacSha256(keyBase64: String, message: String, promise: Promise) {
        try {
            val keyBytes = Base64.decode(keyBase64, Base64.DEFAULT)
            val mac = Mac.getInstance("HmacSHA256")
            mac.init(SecretKeySpec(keyBytes, "HmacSHA256"))
            val digest = mac.doFinal(message.toByteArray(Charsets.UTF_8))
            promise.resolve(Base64.encodeToString(digest, Base64.NO_WRAP))
        } catch (t: Throwable) {
            promise.reject("CRYPTO_ERROR", t.message, t)
        }
    }
}
