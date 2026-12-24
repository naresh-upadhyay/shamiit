package com.shamiit.payment_bridge.sync

import android.content.Context
import android.util.Log
import com.google.gson.Gson
import com.shamiit.payment_bridge.model.PaymentNotificationEvent
import com.shamiit.payment_bridge.security.SecureCredentialStore
import com.shamiit.payment_bridge.storage.PaymentDatabaseHelper
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL

class SyncManager(private val context: Context) {

    companion object {
        private const val TAG = "PaymentBridgeSync"
        const val PREFS_NAME = "edu_shamiit_payment_bridge_prefs"
        const val KEY_SERVER_URL = "server_url"
        const val KEY_DEVICE_ID = "device_id"
        const val KEY_API_KEY = "api_key"
        const val DEFAULT_SERVER_URL = "https://shamiit.com/api/v1/payment-bridge"
        const val DEFAULT_DEVICE_ID = "PB-AND-001"

        @Volatile
        private var instance: SyncManager? = null

        fun getInstance(context: Context): SyncManager {
            return instance ?: synchronized(this) {
                instance ?: SyncManager(context.applicationContext).also { instance = it }
            }
        }
    }

    private val dbHelper = PaymentDatabaseHelper.getInstance(context)
    private val creds = SecureCredentialStore(context)
    private val gson = Gson()
    private val coroutineScope = CoroutineScope(Dispatchers.IO)

    private fun migrateLegacyUrl(rawUrl: String): String {
        val clean = rawUrl.trim().trimEnd('/')
        val lower = clean.lowercase()
        return if (lower.contains("eduapi.shamiit.com") || lower.contains("erp.edushamiit.in")) {
            DEFAULT_SERVER_URL
        } else {
            clean
        }
    }

    fun getServerUrl(): String {
        val flutterPrefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val flutterUrl = flutterPrefs.getString("flutter.pref_server_url", null)
            ?: flutterPrefs.getString("flutter.server_url", null)
        if (!flutterUrl.isNullOrEmpty()) {
            val migrated = migrateLegacyUrl(flutterUrl)
            if (migrated != flutterUrl.trim().trimEnd('/')) {
                flutterPrefs.edit().putString("flutter.pref_server_url", migrated).apply()
            }
            return migrated
        }
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_SERVER_URL, DEFAULT_SERVER_URL) ?: DEFAULT_SERVER_URL
        return migrateLegacyUrl(raw)
    }

    fun getDeviceId(): String {
        creds.getDeviceId()?.takeIf { it.isNotEmpty() && it != DEFAULT_DEVICE_ID }?.let { return it }
        val flutterPrefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val flutterDevice = flutterPrefs.getString("flutter.pref_device_id", null)
        if (!flutterDevice.isNullOrEmpty() && flutterDevice != "PB-AND-001") {
            return flutterDevice
        }
        val devicePrefs = context.getSharedPreferences("payment_bridge_device_prefs", Context.MODE_PRIVATE)
        val generatedDevice = devicePrefs.getString("unique_device_id", null)
        if (!generatedDevice.isNullOrEmpty()) {
            return generatedDevice
        }
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getString(KEY_DEVICE_ID, DEFAULT_DEVICE_ID) ?: DEFAULT_DEVICE_ID
    }

    fun getOrgId(): String {
        creds.getOrgId()?.takeIf { it.isNotEmpty() }?.let { return it }
        val flutterPrefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return flutterPrefs.getString("flutter.pref_org_id", null)
            ?: flutterPrefs.getString("flutter.pref_institute_id", null)
            ?: flutterPrefs.getString("flutter.pref_school_id", null)
            ?: ""
    }

    private fun getCandidateUrls(): List<String> {
        val primaryBase = getServerUrl().trimEnd('/')
        val list = mutableListOf<String>()
        if (primaryBase.isNotEmpty()) {
            list.add(primaryBase)
        }
        // Local emulator development convenience fallback ONLY for loopback addresses
        if (primaryBase.contains("10.0.2.2")) {
            list.add(primaryBase.replace("10.0.2.2", "127.0.0.1"))
        } else if (primaryBase.contains("127.0.0.1")) {
            list.add(primaryBase.replace("127.0.0.1", "10.0.2.2"))
        }
        if (list.isEmpty()) {
            list.add(DEFAULT_SERVER_URL)
        }
        return list.distinct()
    }

    fun getAuthToken(): String? {
        creds.getAuthToken()?.takeIf { it.isNotEmpty() }?.let { return it }
        val flutterPrefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return flutterPrefs.getString("flutter.pref_user_token", null)
    }

    fun getDeviceToken(): String? {
        creds.getDeviceToken()?.takeIf { it.isNotEmpty() }?.let { return it }
        val flutterPrefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return flutterPrefs.getString("flutter.pref_device_token", null)
    }

    private fun applyAuthHeaders(conn: HttpURLConnection, bearerOnly: Boolean = false) {
        conn.setRequestProperty("X-Device-ID", getDeviceId())
        val orgId = getOrgId()
        if (orgId.isNotEmpty()) {
            conn.setRequestProperty("X-Org-ID", orgId)
            conn.setRequestProperty("X-Institute-ID", orgId)
        }
        if (!bearerOnly) {
            getDeviceToken()?.takeIf { it.isNotEmpty() }?.let {
                conn.setRequestProperty("X-Device-Token", it)
            }
        }
        getAuthToken()?.takeIf { it.isNotEmpty() }?.let {
            conn.setRequestProperty("Authorization", "Bearer $it")
        }
    }

    private fun postJson(urlStr: String, jsonPayload: String, bearerOnly: Boolean = false): Int {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection)
        try {
            conn.apply {
                requestMethod = "POST"
                setRequestProperty("Content-Type", "application/json")
                setRequestProperty("Accept", "application/json")
                applyAuthHeaders(this, bearerOnly = bearerOnly)
                connectTimeout = 12000
                readTimeout = 12000
                doOutput = true
            }
            OutputStreamWriter(conn.outputStream).use { it.write(jsonPayload) }
            val code = conn.responseCode
            if (code == 401 && !bearerOnly && !getAuthToken().isNullOrEmpty()) {
                return postJson(urlStr, jsonPayload, bearerOnly = true)
            }
            return code
        } finally {
            conn.disconnect()
        }
    }

    private val isSyncRunning = java.util.concurrent.atomic.AtomicBoolean(false)

    fun triggerSync(onComplete: ((Boolean, Int) -> Unit)? = null) {
        if (!isSyncRunning.compareAndSet(false, true)) {
            Log.d(TAG, "Sync already in flight; skipping duplicate concurrent run.")
            onComplete?.invoke(true, 0)
            return
        }
        coroutineScope.launch {
          try {
            val pending = dbHelper.getPendingEvents(limit = 50)
            if (pending.isEmpty()) {
                Log.d(TAG, "No pending notifications to sync.")
                onComplete?.invoke(true, 0)
                return@launch
            }

            val payloadMap = mapOf(
                "device_id" to getDeviceId(),
                "events" to pending.map { ev ->
                    mapOf(
                        "event_uuid" to ev.eventUuid,
                        "source_package" to ev.sourcePackage,
                        "source_app" to ev.sourceApp,
                        "event_type" to ev.eventType,
                        "amount_paise" to ev.amountPaise,
                        "sender_name" to ev.senderName,
                        "masked_sender_identifier" to ev.maskedSenderIdentifier,
                        "transaction_reference" to ev.transactionReference,
                        "notification_timestamp" to ev.notificationTimestamp,
                        "raw_title" to ev.rawTitle,
                        "raw_text" to ev.rawText,
                        "parser_version" to ev.parserVersion,
                        "confidence_score" to ev.confidenceScore,
                        "parsing_status" to ev.parsingStatus
                    )
                }
            )
            val jsonPayload = gson.toJson(payloadMap)
            val candidateUrls = getCandidateUrls()
            var syncSuccess = false
            var syncedCount = 0

            for (serverBase in candidateUrls) {
                try {
                    val responseCode = postJson("$serverBase/notifications/batch", jsonPayload)
                    if (responseCode in 200..299) {
                        val syncedUuids = pending.map { it.eventUuid }
                        dbHelper.markEventsAsSynced(syncedUuids)
                        Log.i(TAG, "Successfully synchronized ${syncedUuids.size} events to $serverBase")
                        syncSuccess = true
                        syncedCount = syncedUuids.size
                        break
                    } else {
                        Log.w(TAG, "Sync rejected at $serverBase with code: $responseCode")
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "Failed syncing to $serverBase: ${e.message}")
                }
            }

            if (!syncSuccess && pending.isNotEmpty()) {
                PaymentSyncWorker.enqueueOneTime(context)
            }
            onComplete?.invoke(syncSuccess, syncedCount)
          } finally {
            isSyncRunning.set(false)
          }
        }
    }

    fun sendHeartbeat(batteryLevel: Int, isListenerActive: Boolean, isAccessGranted: Boolean) {
        coroutineScope.launch {
            val candidateUrls = getCandidateUrls()
            val payload = mapOf(
                "device_id" to getDeviceId(),
                "listener_active" to isListenerActive,
                "notification_access_granted" to isAccessGranted,
                "battery_level" to batteryLevel,
                "pending_queue_count" to dbHelper.getPendingQueueCount(),
                "status" to "ACTIVE"
            )
            val jsonPayload = gson.toJson(payload)
            for (base in candidateUrls) {
                try {
                    val code = postJson("$base/devices/heartbeat", jsonPayload)
                    Log.d(TAG, "Heartbeat sent to $base, response: $code")
                    if (code in 200..299) break
                } catch (e: Exception) {
                    Log.w(TAG, "Failed to send heartbeat to $base: ${e.message}")
                }
            }
        }
    }
}
