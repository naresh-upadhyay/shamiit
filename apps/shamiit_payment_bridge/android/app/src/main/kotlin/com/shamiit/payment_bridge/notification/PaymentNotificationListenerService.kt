package com.shamiit.payment_bridge.notification

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.shamiit.payment_bridge.R
import com.shamiit.payment_bridge.bridge.PaymentBridgeChannel
import com.shamiit.payment_bridge.parser.NotificationParserFactory
import com.shamiit.payment_bridge.storage.PaymentDatabaseHelper
import com.shamiit.payment_bridge.sync.SyncManager
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit

class PaymentNotificationListenerService : NotificationListenerService() {

    companion object {
        private const val TAG = "PaymentListenerService"
        private const val FOREGROUND_NOTIFICATION_ID = 8801
        private const val CHANNEL_ID = "edushamiit_payment_listener_channel"

        @Volatile
        var isServiceConnected: Boolean = false
            private set

        // Configurable list of monitored package names
        val defaultMonitoredPackages = setOf(
            "com.phonepe.app",
            "com.google.android.apps.nbu.paisa.user",
            "net.one97.paytm",
            "in.org.npci.upiapp",
            "com.dreamplug.androidapp",
            "com.sbi.upi",
            "com.canarabank.mobility",
            "com.google.android.apps.messaging",
            "com.android.mms",
            "com.miui.mms"
        )

        private const val PREFS_APPS = "monitored_apps_prefs"
        private const val KEY_ENABLED_PREFIX = "pkg_enabled_"

        fun isPackageMonitored(context: Context, packageName: String): Boolean {
            val prefs = context.getSharedPreferences(PREFS_APPS, Context.MODE_PRIVATE)
            val key = "$KEY_ENABLED_PREFIX$packageName"
            if (prefs.contains(key)) {
                return prefs.getBoolean(key, false)
            }
            if (prefs.getBoolean("monitor_all_apps", false)) {
                return true
            }
            // Strict allowlist only — never trust arbitrary packages matching loose substrings
            return defaultMonitoredPackages.contains(packageName)
        }

        fun setPackageMonitored(context: Context, packageName: String, enabled: Boolean) {
            val prefs = context.getSharedPreferences(PREFS_APPS, Context.MODE_PRIVATE)
            prefs.edit().putBoolean("$KEY_ENABLED_PREFIX$packageName", enabled).apply()
        }

        /**
         * Cycles component state in PackageManager to force Android OS to reconnect
         * dead or unbound NotificationListenerService after APK install or process freeze.
         */
        fun forceRebind(context: Context) {
            try {
                val componentName = ComponentName(context, PaymentNotificationListenerService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    try {
                        NotificationListenerService.requestRebind(componentName)
                        Log.i(TAG, "requestRebind completed successfully")
                        return
                    } catch (e: Exception) {
                        Log.w(TAG, "requestRebind failed: ${e.message}, falling back to PM toggle")
                    }
                }
                val pm = context.packageManager
                pm.setComponentEnabledSetting(componentName, PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
                pm.setComponentEnabledSetting(componentName, PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP)
                Log.i(TAG, "forceRebind completed successfully")
            } catch (e: Exception) {
                Log.e(TAG, "forceRebind error: ${e.message}")
            }
        }
    }

    private lateinit var parserFactory: NotificationParserFactory
    private lateinit var dbHelper: PaymentDatabaseHelper
    private lateinit var syncManager: SyncManager
    private val backgroundExecutor = Executors.newSingleThreadExecutor()
    private var heartbeatScheduler: ScheduledExecutorService? = null

    override fun onStartCommand(intent: android.content.Intent?, flags: Int, startId: Int): Int {
        return android.app.Service.START_STICKY
    }

    override fun onCreate() {
        super.onCreate()
        dbHelper = PaymentDatabaseHelper.getInstance(this)
        syncManager = SyncManager.getInstance(this)
        parserFactory = NotificationParserFactory(this)
        startForegroundNotification()
        backgroundExecutor.execute {
            try {
                dbHelper.pruneOldSyncedEvents(olderThanDays = 60)
            } catch (_: Exception) {}
        }
        Log.i(TAG, "PaymentNotificationListenerService initialized")
    }

    override fun onDestroy() {
        super.onDestroy()
        stopHeartbeatLoop()
        try {
            backgroundExecutor.shutdown()
        } catch (_: Throwable) {}
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        isServiceConnected = true
        Log.i(TAG, "Notification listener connected successfully")
        startForegroundNotification()
        startHeartbeatLoop()
    }

    override fun onListenerDisconnected() {
        super.onListenerDisconnected()
        isServiceConnected = false
        stopHeartbeatLoop()
        Log.w(TAG, "Notification listener disconnected - attempting auto-rebind")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            try {
                requestRebind(ComponentName(this, PaymentNotificationListenerService::class.java))
            } catch (_: Exception) {}
        }
    }

    private fun startForegroundNotification() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "SHAMIIT Payment Bridge",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Monitors incoming UPI and banking payment notifications in real-time"
                    setShowBadge(false)
                }
                val manager = getSystemService(NotificationManager::class.java)
                manager?.createNotificationChannel(channel)
            }

            val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
            val pendingIntent = if (launchIntent != null) {
                PendingIntent.getActivity(
                    this, 0, launchIntent,
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
                )
            } else null

            val builder = NotificationCompat.Builder(this, CHANNEL_ID)
                .setContentTitle("SHAMIIT Payment Bridge Active")
                .setContentText("Listening for verified payment notifications in real-time")
                .setSmallIcon(R.mipmap.ic_launcher)
                .setOngoing(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)

            if (pendingIntent != null) {
                builder.setContentIntent(pendingIntent)
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(FOREGROUND_NOTIFICATION_ID, builder.build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(FOREGROUND_NOTIFICATION_ID, builder.build())
            }
            Log.i(TAG, "Foreground notification started successfully")
        } catch (e: Throwable) {
            Log.w(TAG, "Could not start foreground notification: ${e.message}")
        }
    }

    private fun startHeartbeatLoop() {
        stopHeartbeatLoop()
        heartbeatScheduler = Executors.newSingleThreadScheduledExecutor()
        heartbeatScheduler?.scheduleAtFixedRate({
            try {
                if (isServiceConnected) {
                    val currentBattery = PaymentBridgeChannel.getActualBatteryLevel(this)
                    val isAccessGranted = NotificationManagerCompat.getEnabledListenerPackages(this).contains(packageName)
                    syncManager.sendHeartbeat(
                        batteryLevel = currentBattery,
                        isListenerActive = true,
                        isAccessGranted = isAccessGranted
                    )
                }
            } catch (e: Exception) {
                Log.e(TAG, "Heartbeat loop error: ${e.message}")
            }
        }, 0, 30, TimeUnit.SECONDS)
    }

    private fun stopHeartbeatLoop() {
        try {
            heartbeatScheduler?.shutdownNow()
            heartbeatScheduler = null
        } catch (_: Throwable) {}
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        super.onNotificationPosted(sbn)
        if (sbn == null) return

        val paused = getSharedPreferences(SyncManager.PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean("listener_paused", false)
        if (paused) return

        val packageName = sbn.packageName ?: return
        if (!isPackageMonitored(this, packageName)) {
            // Unrelated application notification - ignore to preserve privacy
            return
        }

        val notification = sbn.notification ?: return
        // Skip Android group-summary banners to prevent double-parsing aggregated UPI notifications
        if ((notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return
        val extras = notification.extras ?: return

        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim()
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim()
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim()
        val subText = extras.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString()?.trim()
        val infoText = extras.getCharSequence(Notification.EXTRA_INFO_TEXT)?.toString()?.trim()
        val summaryText = extras.getCharSequence(Notification.EXTRA_SUMMARY_TEXT)?.toString()?.trim()
        val ticker = notification.tickerText?.toString()?.trim()

        val primaryText = when {
            !bigText.isNullOrBlank() -> bigText
            !text.isNullOrBlank() -> text
            !summaryText.isNullOrBlank() -> summaryText
            !ticker.isNullOrBlank() -> ticker
            else -> null
        }
        val additionalDetails = listOfNotNull(subText, infoText).filter { it.isNotBlank() && it != primaryText }
        val effectiveText = if (additionalDetails.isNotEmpty() && !primaryText.isNullOrBlank()) {
            "$primaryText ${additionalDetails.joinToString(" ")}"
        } else {
            primaryText ?: additionalDetails.firstOrNull() ?: ticker ?: ""
        }

        if (title.isNullOrBlank() && effectiveText.isNullOrBlank()) {
            return
        }

        val postTime = if (sbn.postTime > 0) sbn.postTime else System.currentTimeMillis()
        val rawId = UUID.randomUUID().toString()

        val appDisplayName = when {
            packageName.contains("phonepe", ignoreCase = true) -> "PhonePe"
            packageName.contains("paisa", ignoreCase = true) -> "Google Pay"
            packageName.contains("paytm", ignoreCase = true) -> "Paytm"
            packageName.contains("upiapp", ignoreCase = true) -> "BHIM UPI"
            packageName.contains("cred", ignoreCase = true) -> "CRED"
            packageName.contains("sbi", ignoreCase = true) -> "SBI UPI"
            packageName.contains("message", ignoreCase = true) || packageName.contains("mms", ignoreCase = true) -> "SMS Message"
            else -> packageName
        }

        // Immediately offload all database and sync work to backgroundExecutor
        backgroundExecutor.execute {
            try {
                // Privacy check FIRST: reject actual OTP/PIN/password messages before logging or persisting,
                // while preserving legitimate bank credit alerts that carry boilerplate "Never share OTP/PIN" disclaimers.
                val combinedLower = "${title ?: ""} $effectiveText".lowercase()
                val hasOtpDeliveryPhrase = Regex(
                    "(?:your|login|verification|secret|one[\\s-]?time)\\s*(?:otp|passcode|password|code)|" +
                    "\\botp\\s*(?:is|:|for|=|\\d)|\\d{4,8}\\s+is\\s+(?:your\\s+)?(?:otp|code|verification)|" +
                    "\\b(?:reset|change|enter|set)\\s+(?:your\\s+)?(?:upi\\s+)?pin\\b|" +
                    "\\b(?:one[\\s-]?time\\s+password|verification\\s+code|secret\\s+code|passcode)\\b|" +
                    "\\bcvv\\b"
                ).containsMatchIn(combinedLower)
                val hasStandaloneOtpWord = Regex("\\botp\\b").containsMatchIn(combinedLower) &&
                    !Regex("(?:never|do\\s+not|don't)\\s+share\\s+(?:your\\s+)?(?:otp|pin)").containsMatchIn(combinedLower)
                val isExplicitCredit = Regex(
                    "(?:credited\\s+(?:to|with|by)|received\\s+(?:rs\\.?|inr|₹)|paid\\s+you|has\\s+sent\\s+(?:rs\\.?|inr|₹)|deposited\\s+(?:rs\\.?|inr|₹))"
                ).containsMatchIn(combinedLower) &&
                    Regex("(?:rs\\.?|inr|₹)\\s*[0-9,]+(?:\\.[0-9]{1,2})?").containsMatchIn(combinedLower)
                if ((hasOtpDeliveryPhrase || hasStandaloneOtpWord) && !isExplicitCredit) {
                    Log.w(TAG, "Ignoring notification from $packageName containing authentication keywords (redacted).")
                    return@execute
                }
                if (hasOtpDeliveryPhrase && Regex("\\b\\d{4,8}\\s+is\\s+(?:your\\s+)?otp\\b|\\botp\\s*(?:is|:)\\s*\\d{4,8}").containsMatchIn(combinedLower)) {
                    Log.w(TAG, "Ignoring OTP code notification from $packageName (redacted).")
                    return@execute
                }

                Log.d(TAG, "Processing notification on background thread from: $packageName (len=${effectiveText.length})")

                // Step 1: Capture sanitized non-OTP Raw Notification into local SQLite log
                dbHelper.insertRawNotification(
                    id = rawId,
                    packageName = packageName,
                    appName = appDisplayName,
                    title = title,
                    content = effectiveText,
                    postTime = postTime,
                    parsedStatus = "PENDING"
                )

                // Step 2: Parse notification
                val parser = parserFactory.getParser(packageName)
                val event = parser.parse(packageName, title, effectiveText, postTime)

                val parsedStatus = when {
                    event.eventType == "PAYMENT_IGNORED" -> event.parsingStatus
                    event.eventType == "PAYMENT_SENT" -> "PAYMENT_SENT"
                    event.amountPaise > 0 -> "PARSED_CREDIT"
                    else -> "UNPARSED"
                }

                // Update raw record with parsed extraction results
                dbHelper.updateRawNotificationStatus(
                    id = rawId,
                    parsedStatus = parsedStatus,
                    amountPaise = event.amountPaise,
                    senderName = event.senderName,
                    reference = event.transactionReference,
                    bankName = event.maskedSenderIdentifier
                )

                if (parsedStatus == "PARSED_CREDIT") {
                    // Deduplication check: 5-minute window for identical amounts and references
                    val isDup = dbHelper.isDuplicate(event.amountPaise, event.transactionReference, windowMinutes = 5)
                    if (isDup) {
                        Log.w(TAG, "Duplicate notification dropped for ref: ${event.transactionReference}, amount: ${event.amountPaise}")
                        dbHelper.updateRawNotificationStatus(rawId, "DUPLICATE_IGNORED", event.amountPaise, event.senderName, event.transactionReference, event.maskedSenderIdentifier)
                        return@execute
                    }

                    // Store into SQLite persistent queue
                    val inserted = dbHelper.insertEvent(event)
                    if (inserted) {
                        Log.i(TAG, "Queued event ${event.eventUuid} (Amount: Rs ${event.amountPaise / 100.0})")
                        // Trigger background sync immediately
                        syncManager.triggerSync()
                    }
                } else {
                    Log.w(TAG, "Notification parsed as $parsedStatus (Amount: ${event.amountPaise})")
                }
            } catch (t: Throwable) {
                Log.e(TAG, "Error processing notification in background", t)
            }
        }
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        // Android 15 stops dataSync FGS after 6h; drop foreground status without killing a connected NotificationListenerService.
        try {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } catch (_: Throwable) {}
        if (!isServiceConnected) {
            stopSelf(startId)
        }
    }
}
