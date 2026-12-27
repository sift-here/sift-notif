package link.vjlabs.sift.notif

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.BitmapFactory
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import link.vjlabs.sift.MainActivity
import link.vjlabs.sift.R
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Sift Notif's permanent notification — the icons of apps whose notifications Sift Notif held
 * and you haven't looked at, newest first, and "N kept quiet today"; tap → what it kept quiet.
 * A foreground service, so Android / MIUI are also much less likely to stop Sift Notif (and with it the
 * listener). Silent, lowest importance, updated at most every few seconds; Sift Notif's own
 * notifications are skipped by the listener, so updating it never loops.
 */
class NotifKeeper : Service() {

  override fun onBind(intent: Intent?): IBinder? = null

  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    // Started with startForegroundService: startForeground must come first, every time — even
    // when it is about to stop — or Android crashes Sift Notif.
    val n = build(this)
    try {
      if (Build.VERSION.SDK_INT >= 34) {
        startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
      } else {
        startForeground(ID, n)
      }
    } catch (t: Throwable) {
      // Android refused a background start; the next start from Sift Notif's UI will work.
      stopSelf()
      return START_NOT_STICKY
    }
    if (!NotifCore.keeperEnabled(this)) {
      stopForegroundCompat()
      stopSelf()
      return START_NOT_STICKY
    }
    refreshSoon(this)
    return START_STICKY
  }

  private fun stopForegroundCompat() {
    if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE)
  }

  companion object {
    const val ID = 0x51F7
    private const val CHANNEL = "notif_keeper"
    private const val MIN_GAP_MS = 5_000L
    private val ICON_IDS = intArrayOf(R.id.keeper_icon1, R.id.keeper_icon2, R.id.keeper_icon3,
      R.id.keeper_icon4, R.id.keeper_icon5, R.id.keeper_icon6)

    @Volatile private var lastRefresh = 0L
    private val refreshPending = AtomicBoolean(false)

    fun startIfEnabled(context: Context) {
      if (!NotifCore.keeperEnabled(context)) return
      runCatching {
        context.startForegroundService(Intent(context, NotifKeeper::class.java))
      }
    }

    fun stop(context: Context) {
      runCatching { context.stopService(Intent(context, NotifKeeper::class.java)) }
      context.getSystemService(NotificationManager::class.java).cancel(ID)
    }

    /** Rebuilds the notification, at most every [MIN_GAP_MS] (writer thread). */
    fun refreshSoon(context: Context) {
      if (!refreshPending.compareAndSet(false, true)) return
      val wait = (lastRefresh + MIN_GAP_MS - SystemClock.elapsedRealtime()).coerceAtLeast(0)
      NotifCore.writer.postDelayed({
        refreshPending.set(false)
        lastRefresh = SystemClock.elapsedRealtime()
        val nm = context.getSystemService(NotificationManager::class.java)
        // Only update while the service is showing it; never post it on its own.
        val showing = runCatching { nm.activeNotifications.any { it.id == ID } }.getOrDefault(false)
        if (showing && NotifCore.keeperEnabled(context)) runCatching { nm.notify(ID, build(context)) }
      }, wait)
    }

    fun build(context: Context): Notification {
      ensureChannel(context)
      val db = NotifCore.db(context)
      val held = runCatching { db.heldToday() }.getOrDefault(0L)
      val apps = runCatching { db.unseenHeldApps(ICON_IDS.size) }.getOrDefault(emptyList())
      val line = line(held, NotifCore.holdOffers)

      val views = RemoteViews(context.packageName, R.layout.notif_keeper)
      views.setTextViewText(R.id.keeper_text, line)
      ICON_IDS.forEachIndexed { i, id ->
        val pkg = apps.getOrNull(i)
        val bmp = pkg?.let { NotifCore.iconPath(context, it) }?.let { runCatching { BitmapFactory.decodeFile(it) }.getOrNull() }
        if (bmp != null) {
          views.setImageViewBitmap(id, bmp)
          views.setViewVisibility(id, View.VISIBLE)
        } else {
          views.setViewVisibility(id, View.GONE)
        }
      }

      val open = Intent(context, MainActivity::class.java)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        .putExtra(MainActivity.EXTRA_TARGET, MainActivity.TARGET_NOTIF)
      val pi = PendingIntent.getActivity(
        context, ID, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
      )
      return Notification.Builder(context, CHANNEL)
        .setSmallIcon(R.drawable.ic_stat_notif)
        .setContentTitle(line)
        .setStyle(Notification.DecoratedCustomViewStyle())
        .setCustomContentView(views)
        .setOngoing(true)
        .setOnlyAlertOnce(true)
        .setShowWhen(false)
        .setCategory(Notification.CATEGORY_STATUS)
        .setContentIntent(pi)
        .build()
    }

    /** "23 kept quiet today". With Hold offers off nothing is, and what was kept earlier isn't the news. */
    fun line(quiet: Long, holdOffers: Boolean): String = when {
      quiet > 0 -> "$quiet kept quiet today"
      holdOffers -> "Nothing kept quiet today"
      else -> "Everything rings"
    }

    @Volatile private var channelMade = false

    private fun ensureChannel(context: Context) {
      // Once a process, even when Android has it: that updates its words and keeps your settings.
      if (channelMade) return
      val nm = context.getSystemService(NotificationManager::class.java)
      val ch = NotificationChannel(CHANNEL, "Permanent notification", NotificationManager.IMPORTANCE_MIN)
      ch.description = "How many notifications Sift Notif kept quiet today, and from which apps. You can turn it off in the app."
      ch.setShowBadge(false)
      ch.setSound(null, null)
      ch.enableVibration(false)
      nm.createNotificationChannel(ch)
      channelMade = true
    }
  }
}
