package com.rustyferry.mob

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.text.format.Formatter
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import java.util.concurrent.Executors
import org.json.JSONObject

class TransferService : Service() {
  companion object {
    private const val CHANNEL = "transfers"
    private const val NOTIFICATION = 1
    private const val CANCEL = "com.rustyferry.mob.CANCEL"
    private const val LOCK_MS = 10 * 60_000L
    @Volatile private var retryAfter = 0L
    @Volatile internal var running = false
      private set

    internal fun start(context: Context) {
      if (SystemClock.elapsedRealtime() < retryAfter) return
      try {
        ContextCompat.startForegroundService(context, Intent(context, TransferService::class.java))
      } catch (error: RuntimeException) {
        restricted(error)
      }
    }

    private fun restricted(error: Throwable) {
      retryAfter = SystemClock.elapsedRealtime() + 15_000L
      Log.w(FerryModule.NAME, "Background transfer protection unavailable", error)
    }
  }

  private val main = Handler(Looper.getMainLooper())
  private val worker = Executors.newSingleThreadExecutor()
  private val notifications by lazy { getSystemService(NotificationManager::class.java)!! }
  private val lockDelegate = lazy {
    checkNotNull(getSystemService(PowerManager::class.java))
      .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "RustyFerry:Transfer")
      .apply { setReferenceCounted(false) }
  }
  private val wakeLock by lockDelegate
  private var renewAt = 0L
  private var currentStart = 0
  private var previous = emptyMap<String, Long>()
  private var sampledAt = 0L

  override fun onBind(intent: Intent?) = null

  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    currentStart = startId
    if (!running) {
      try {
        if (Build.VERSION.SDK_INT >= 26) {
          notifications.createNotificationChannel(NotificationChannel(
            CHANNEL, getString(R.string.transfer_channel), NotificationManager.IMPORTANCE_LOW
          ))
        }
        val initial = notification().setContentTitle(getString(R.string.transfer_starting))
          .setProgress(0, 0, true).build()
        if (Build.VERSION.SDK_INT >= 29) {
          startForeground(NOTIFICATION, initial, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
          startForeground(NOTIFICATION, initial)
        }
        running = true
      } catch (error: RuntimeException) {
        restricted(error)
        stopSelf()
        return START_NOT_STICKY
      }
    }
    main.removeCallbacksAndMessages(null)
    val cancel = if (intent?.action == CANCEL) intent.getStringArrayExtra("ids") else null
    poll(startId, cancel)
    return START_NOT_STICKY
  }

  private fun poll(startId: Int, cancel: Array<String>? = null) {
    worker.execute {
      val transfers = try {
        cancel?.forEach { id ->
          // Keep the full unsigned Rust ID rather than round-tripping it through a Double.
          id.toULongOrNull()?.let { FerryModule.callRust("""{"op":"cancel","id":$it}""") }
        }
        JSONObject(FerryModule.callRust("""{"op":"progress"}""")).getJSONObject("transfers")
      } catch (error: Exception) {
        restricted(error)
        null
      } catch (error: LinkageError) {
        restricted(error)
        null
      }
      main.post {
        if (startId != currentStart) return@post
        if (transfers == null || transfers.length() == 0) {
          // A newer start may already be queued while the Rust snapshot is in flight.
          if (stopSelfResult(startId)) releaseResources()
          return@post
        }
        val now = SystemClock.elapsedRealtime()
        if (now >= renewAt) {
          try {
            wakeLock.acquire(LOCK_MS)
            renewAt = now + LOCK_MS / 2
          } catch (error: RuntimeException) {
            Log.w(FerryModule.NAME, "Cannot acquire transfer wake lock", error)
            renewAt = now + 60_000L
          }
        }
        try {
          if (notifications.areNotificationsEnabled()) {
            notifications.notify(NOTIFICATION, progressNotification(transfers, now))
          }
        } catch (error: RuntimeException) {
          Log.w(FerryModule.NAME, "Cannot update transfer notification", error)
        }
        main.postDelayed({ poll(startId) }, 1000L)
      }
    }
  }

  private fun notification(): NotificationCompat.Builder {
    val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
    return NotificationCompat.Builder(this, CHANNEL)
      .setSmallIcon(android.R.drawable.stat_sys_upload)
      .setContentIntent(open)
      .setCategory(Notification.CATEGORY_PROGRESS)
      .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
      .setOngoing(true).setOnlyAlertOnce(true).setShowWhen(false).setSilent(true)
  }

  private fun progressNotification(transfers: JSONObject, now: Long): Notification {
    val active = transfers.keys().asSequence().associateWith { transfers.getJSONObject(it) }
    val current = active.mapValues { it.value.optLong("done") }
    val done = current.values.sum()
    val total = active.values.sumOf { it.optLong("total") }
    val unknown = active.values.any { it.optLong("total") <= 0 }
    val delta = current.entries.sumOf { (id, bytes) -> (bytes - (previous[id] ?: bytes)).coerceAtLeast(0L) }
    val speed = (delta * 1000.0 / (now - sampledAt).coerceAtLeast(1L)).toLong()
    previous = current
    sampledAt = now
    val single = active.values.singleOrNull()
    val title = if (single == null) getString(R.string.transfer_count, active.size) else {
      val direction = if (single.optBoolean("incoming")) R.string.transfer_receiving else R.string.transfer_sending
      listOf(getString(direction), single.optString("label")).filter { it.isNotBlank() }.joinToString(" · ")
    }
    fun size(bytes: Long) = Formatter.formatShortFileSize(this, bytes)
    val details = if (unknown) getString(R.string.transfer_unknown_total, size(done), size(speed))
      else getString(R.string.transfer_details, size(done), size(total), size(speed))
    val cancel = Intent(this, TransferService::class.java).setAction(CANCEL).putExtra("ids", active.keys.toTypedArray())
    val action = PendingIntent.getService(this, 0, cancel, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    val percent = if (unknown) 0 else (100.0 * done / total).toInt().coerceIn(0, 100)
    return notification().setContentTitle(title).setContentText(details)
      .setProgress(100, percent, unknown)
      .addAction(android.R.drawable.ic_menu_close_clear_cancel,
        getString(if (single == null) R.string.transfer_cancel_all else android.R.string.cancel), action)
      .build()
  }

  override fun onTimeout(startId: Int, fgsType: Int) {
    retryAfter = SystemClock.elapsedRealtime() + 60_000L
    releaseResources()
    stopSelf()
  }

  private fun releaseResources() {
    currentStart = 0
    main.removeCallbacksAndMessages(null)
    if (running) stopForeground(STOP_FOREGROUND_REMOVE)
    running = false
    if (lockDelegate.isInitialized() && wakeLock.isHeld) wakeLock.release()
    renewAt = 0L
  }

  override fun onDestroy() {
    releaseResources()
    worker.shutdown()
    super.onDestroy()
  }
}
