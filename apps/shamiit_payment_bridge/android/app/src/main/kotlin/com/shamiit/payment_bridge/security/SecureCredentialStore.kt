package com.shamiit.payment_bridge.security

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKeys

/**
 * Android Keystore-backed credential store for device tokens and Central Auth JWTs.
 */
class SecureCredentialStore(context: Context) {

    companion object {
        private const val ENCRYPTED_PREFS_NAME = "shamiit_payment_bridge_secure_prefs"
        private const val FALLBACK_PREFS_NAME = "shamiit_payment_bridge_secure_fallback"
        private const val KEY_DEVICE_TOKEN = "device_token"
        private const val KEY_AUTH_TOKEN = "auth_token"
        private const val KEY_DEVICE_ID = "device_id"
        private const val KEY_ORG_ID = "org_id"
        private const val KEY_INSTITUTE_ID = "institute_id"
    }

    private val prefs: SharedPreferences = try {
        val masterKeyAlias = MasterKeys.getOrCreate(MasterKeys.AES256_GCM_SPEC)
        EncryptedSharedPreferences.create(
            ENCRYPTED_PREFS_NAME,
            masterKeyAlias,
            context.applicationContext,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM
        )
    } catch (e: Exception) {
        throw SecurityException("Android Keystore encrypted storage unavailable; refusing plaintext credential fallback", e)
    }

    fun saveDeviceToken(token: String) {
        prefs.edit().putString(KEY_DEVICE_TOKEN, token).apply()
    }

    fun getDeviceToken(): String? = prefs.getString(KEY_DEVICE_TOKEN, null)

    fun saveAuthToken(token: String) {
        prefs.edit().putString(KEY_AUTH_TOKEN, token).apply()
    }

    fun getAuthToken(): String? = prefs.getString(KEY_AUTH_TOKEN, null)

    fun saveDeviceId(deviceId: String) {
        prefs.edit().putString(KEY_DEVICE_ID, deviceId).apply()
    }

    fun getDeviceId(): String? = prefs.getString(KEY_DEVICE_ID, null)

    fun saveOrgId(orgId: String) {
        prefs.edit()
            .putString(KEY_ORG_ID, orgId)
            .putString(KEY_INSTITUTE_ID, orgId)
            .apply()
    }

    fun getOrgId(): String? = prefs.getString(KEY_ORG_ID, null)
        ?: prefs.getString(KEY_INSTITUTE_ID, null)

    fun clearAuth() {
        prefs.edit()
            .remove(KEY_AUTH_TOKEN)
            .remove(KEY_DEVICE_TOKEN)
            .remove(KEY_ORG_ID)
            .remove(KEY_INSTITUTE_ID)
            .apply()
    }

    fun isKeystoreBacked(): Boolean = prefs is EncryptedSharedPreferences
}
