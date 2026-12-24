package com.shamiit.payment_bridge.sync

import android.content.Context
import android.util.Log
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import kotlinx.coroutines.suspendCancellableCoroutine
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume

/**
 * Guaranteed offline retry worker for SHAMIIT Payment Bridge.
 * Runs with NetworkType.CONNECTED + exponential backoff whenever an immediate
 * sync attempt fails or the device reboots / updates.
 */
class PaymentSyncWorker(
    appContext: Context,
    workerParams: WorkerParameters
) : CoroutineWorker(appContext, workerParams) {

    companion object {
        private const val TAG = "PaymentSyncWorker"
        private const val ONE_TIME_WORK_NAME = "payment_bridge_sync_retry"
        private const val PERIODIC_WORK_NAME = "payment_bridge_sync_periodic"

        fun enqueueOneTime(context: Context) {
            try {
                val constraints = Constraints.Builder()
                    .setRequiredNetworkType(NetworkType.CONNECTED)
                    .build()
                val req = OneTimeWorkRequestBuilder<PaymentSyncWorker>()
                    .setConstraints(constraints)
                    .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 30, TimeUnit.SECONDS)
                    .build()
                WorkManager.getInstance(context.applicationContext)
                    .enqueueUniqueWork(ONE_TIME_WORK_NAME, ExistingWorkPolicy.KEEP, req)
            } catch (e: Exception) {
                Log.w(TAG, "Failed to enqueue one-time sync worker: ${e.message}")
            }
        }

        fun schedulePeriodic(context: Context) {
            try {
                val constraints = Constraints.Builder()
                    .setRequiredNetworkType(NetworkType.CONNECTED)
                    .build()
                val req = PeriodicWorkRequestBuilder<PaymentSyncWorker>(15, TimeUnit.MINUTES)
                    .setConstraints(constraints)
                    .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 1, TimeUnit.MINUTES)
                    .build()
                WorkManager.getInstance(context.applicationContext)
                    .enqueueUniquePeriodicWork(PERIODIC_WORK_NAME, ExistingPeriodicWorkPolicy.KEEP, req)
            } catch (e: Exception) {
                Log.w(TAG, "Failed to schedule periodic sync worker: ${e.message}")
            }
        }
    }

    override suspend fun doWork(): Result {
        val (ok, _) = suspendCancellableCoroutine { cont ->
            SyncManager.getInstance(applicationContext).triggerSync { success, count ->
                if (cont.isActive) cont.resume(Pair(success, count))
            }
        }
        return if (ok) Result.success() else Result.retry()
    }
}
