package com.shamiit.payment_bridge.receiver

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.service.notification.NotificationListenerService
import android.util.Log
import com.shamiit.payment_bridge.notification.PaymentNotificationListenerService
import com.shamiit.payment_bridge.sync.PaymentSyncWorker
import com.shamiit.payment_bridge.sync.SyncManager

class BootReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "PaymentBridgeBoot"
    }

    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) return
        val action = intent.action
        Log.i(TAG, "Received broadcast action: $action")

        if (Intent.ACTION_BOOT_COMPLETED == action ||
            "android.intent.action.QUICKBOOT_POWERON" == action ||
            Intent.ACTION_MY_PACKAGE_REPLACED == action
        ) {
            val pendingResult = goAsync()
            try {
                val componentName = ComponentName(context, PaymentNotificationListenerService::class.java)
                val pm = context.packageManager
                pm.setComponentEnabledSetting(
                    componentName,
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                    PackageManager.DONT_KILL_APP
                )
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    NotificationListenerService.requestRebind(componentName)
                }
                PaymentSyncWorker.schedulePeriodic(context)
                PaymentSyncWorker.enqueueOneTime(context)
                SyncManager.getInstance(context).triggerSync { _, _ ->
                    pendingResult.finish()
                }
            } catch (e: Exception) {
                Log.e(TAG, "Error handling boot/update broadcast: ${e.message}", e)
                pendingResult.finish()
            }
        }
    }
}
