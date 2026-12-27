package link.vjlabs.sift.notif

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import link.vjlabs.sift.MainActivity
import link.vjlabs.sift.R
import link.vjlabs.sift.policy.DailyCheck
import java.util.concurrent.atomic.AtomicBoolean

/**
 * The evening check. Posted by the listener on the first notification after your check time, once a check
 * day, when there is something to ask about: no alarm (MIUI drops them; the listener is always running). Tap →
 * Sift Notif's check screen; "All fine" → the rest are marked fine without opening Sift Notif.
 */
object DailyCheckNotifier {
  const val ID = 0x51F8
  private const val CHANNEL = "daily_check"
  const val META_MINUTE = "check_minute"
  private const val META_POSTED = "check_posted_day"

  /** Nothing to ask yet: try again after this long, not on every notification. */
  private const val RETRY_MS = 30 * 60_000L

  @Volatile private var loaded = false
  @Volatile var checkMinute = DailyCheck.DEFAULT_CHECK_MINUTE
  @Volatile private var postedDay: String? = null
  @Volatile private var nextTry = 0L
  private val busy = AtomicBoolean(false)

  private val thread by lazy {
    HandlerThread("sift-daily-check", android.os.Process.THREAD_PRIORITY_BACKGROUND).apply { start() }
  }
  private val handler by lazy { Handler(thread.looper) }

  private const val META_PICK = "check_pick"
  private const val META_DONE = "check_done_day"

  /** Today's live pick and how many it was picked from. Reads only. */
  private fun livePick(db: NotifDb, now: Long): Pair<List<NotifItem>, Int> {
    val candidates = db.checkCandidates(DailyCheck.dayStart(now))
    val ids = DailyCheck.pick(
      candidates.map {
        DailyCheck.Candidate(it.id, it.decidedBy, it.confidence, held = it.decision == "held" || it.decision == "snoozed")
      },
      DailyCheck.dayKey(now),
    ).toHashSet()
    return candidates.filter { it.id in ids } to candidates.size
  }

  /**
   * The check's list, newest first. Once the evening notification went out (or you pressed Done) the list is frozen
   * for its day, so answered rows never drop off and "All fine" matches the screen. Yesterday's frozen list is still
   * served until you finish it, so tapping last night's notification in the morning shows what you were asked
   * about. Before that, a live pick. Reads only; any thread but the writer.
   */
  fun today(db: NotifDb, now: Long): List<NotifItem> {
    if (servedDay(db, now) != null) {
      return db.checkItemsByIds(DailyCheck.decodePick(db.meta(META_PICK))!!.second)
    }
    return livePick(db, now).first
  }

  /**
   * Done on the screen ([looked]: the rest were fine) or "All fine" on the notification (not looked: passed). Any
   * thread but the writer.
   */
  fun finish(context: Context, ids: List<Long>, now: Long, looked: Boolean) {
    // Decided inside the write, so it can't race the evening post.
    NotifCore.writeNow(context) { d, w ->
      d.markCheckFine(w, ids, now, if (looked) DailyCheck.FINE else DailyCheck.PASSED)
      val served = servedDay(d, now)
      val minute = d.meta(META_MINUTE)?.toIntOrNull() ?: DailyCheck.DEFAULT_CHECK_MINUTE
      when {
        // Finishing the list the evening notification asked about (today's, or last night's).
        served != null -> d.setMeta(w, META_DONE, served)
        // Past the check time with no post (Android blocked it, or nothing arrived since): this was the check.
        DailyCheck.due(now, minute, null) -> {
          val day = DailyCheck.dayKey(now)
          d.setMeta(w, META_PICK, DailyCheck.encodePick(day, ids))
          d.setMeta(w, META_DONE, day)
        }
        // Earlier in the day: only the rows you saw pass; tonight's check still comes, with what arrives later
        // (a morning Done used to cancel it).
        else -> {}
      }
    }
    cancel(context)
  }

  /**
   * The start of the day the check screen serves: the frozen day when one is served, else today. Reads only.
   */
  fun servedDayStart(db: NotifDb, now: Long): Long {
    val day = servedDay(db, now) ?: return DailyCheck.dayStart(now)
    return if (day == DailyCheck.dayKey(now)) DailyCheck.dayStart(now) else DailyCheck.dayStart(DailyCheck.dayStart(now) - 1)
  }

  /** The day of the frozen list [today] serves now, or null when it serves a live pick. */
  private fun servedDay(db: NotifDb, now: Long): String? {
    val (day, _) = DailyCheck.decodePick(db.meta(META_PICK)) ?: return null
    val yesterdayKey = DailyCheck.dayKey(DailyCheck.dayStart(now) - 1)
    return day.takeIf { it == DailyCheck.dayKey(now) || (it == yesterdayKey && db.meta(META_DONE) != it) }
  }

  /**
   * The check waits for you, for home's row: [open] of its list aren't answered, and it is the list the
   * evening notification asked about, or its time has passed without one. Not after Done. Reads only.
   */
  fun waiting(db: NotifDb, now: Long, minute: Int, open: Int): Boolean {
    if (open <= 0) return false
    val done = db.meta(META_DONE)
    val served = servedDay(db, now)
    return if (served != null) served != done
    else DailyCheck.due(now, minute, null) && done != DailyCheck.dayKey(now)
  }

  /** Android lets Sift Notif post the check: notifications on, and the "Daily check" channel not blocked. */
  fun allowed(context: Context): Boolean = runCatching {
    val nm = context.getSystemService(NotificationManager::class.java)
    nm.areNotificationsEnabled() &&
      nm.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
  }.getOrDefault(false)

  /** Listener thread: cheap when it's not time (a calendar check); the work runs on its own thread. */
  fun maybePost(context: Context, now: Long) {
    if (loaded && (now < nextTry || !DailyCheck.due(now, checkMinute, postedDay))) return
    if (!busy.compareAndSet(false, true)) return
    val app = context.applicationContext
    handler.post {
      try {
        val db = NotifCore.db(app)
        if (!loaded) {
          checkMinute = db.meta(META_MINUTE)?.toIntOrNull() ?: DailyCheck.DEFAULT_CHECK_MINUTE
          postedDay = db.meta(META_POSTED)
          loaded = true
        }
        if (!DailyCheck.due(now, checkMinute, postedDay)) return@post
        val day = DailyCheck.dayKey(now)
        // Already done today (Done pressed earlier): nothing to ask.
        if (db.meta(META_DONE) == day) {
          NotifCore.writeNow(app) { d, w -> d.setMeta(w, META_POSTED, day) }
          postedDay = day
          return@post
        }
        val (picked, _) = livePick(db, now)
        val answered = db.checkAnswers(picked.map { it.id })
        val open = picked.filter { it.id !in answered }
        if (open.isEmpty()) {
          nextTry = now + RETRY_MS
          return@post
        }
        // Posted (or not allowed to post: the in-app card asks instead) counts as done for the day, and freezes
        // the list the notification talks about.
        NotifCore.writeNow(app) { d, w ->
          d.setMeta(w, META_POSTED, day)
          d.setMeta(w, META_PICK, DailyCheck.encodePick(day, picked.map { it.id }))
        }
        postedDay = day
        post(app, open.map { it.id })
      } catch (t: Throwable) {
        nextTry = now + RETRY_MS
        Log.w("SiftCheck", "post failed: ${t.javaClass.simpleName}")
      } finally {
        busy.set(false)
      }
    }
  }

  /** From Sift Notif's settings: minutes of the day. */
  fun setMinute(context: Context, minute: Int) {
    val m = minute.coerceIn(0, 24 * 60 - 1)
    NotifCore.writeNow(context) { d, w -> d.setMeta(w, META_MINUTE, m.toString()) }
    checkMinute = m
    nextTry = 0
  }

  /** The check's time came from a backup: read again before the next one. */
  fun reload() {
    loaded = false
    nextTry = 0
  }

  fun cancel(context: Context) {
    runCatching { context.getSystemService(NotificationManager::class.java).cancel(ID) }
  }

  /** The evening notification counts what the check shows, not everything it was picked from. */
  fun line(open: Int): String =
    if (open == 1) "1 to look at today. Did it matter?" else "$open to look at today. Any that mattered?"

  private fun post(context: Context, openIds: List<Long>) {
    val nm = context.getSystemService(NotificationManager::class.java)
    // Every time: Android keeps your settings for a channel it knows and only updates its words.
    val ch = NotificationChannel(CHANNEL, "Daily check", NotificationManager.IMPORTANCE_DEFAULT)
    ch.description = "Once an evening: what Sift Notif kept quiet, or would have, so you can say if any mattered."
    nm.createNotificationChannel(ch)
    val open = Intent(context, MainActivity::class.java)
      .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
      .putExtra(MainActivity.EXTRA_TARGET, MainActivity.TARGET_CHECK)
    val tap = PendingIntent.getActivity(
      context, ID, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
    val fine = Intent(context, CheckActionReceiver::class.java)
      .setAction(CheckActionReceiver.ACTION_ALL_FINE)
      .putExtra(CheckActionReceiver.EXTRA_IDS, openIds.toLongArray())
    val finePi = PendingIntent.getBroadcast(
      context, ID, fine, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
    val n = Notification.Builder(context, CHANNEL)
      .setSmallIcon(R.drawable.ic_stat_notif)
      .setContentTitle("Sift Notif’s daily check")
      .setContentText(line(openIds.size))
      .setContentIntent(tap)
      .setAutoCancel(true)
      .setOnlyAlertOnce(true)
      .addAction(Notification.Action.Builder(null, "All fine", finePi).build())
      .build()
    runCatching { nm.notify(ID, n) }
  }
}

/** "All fine" on the evening notification: the ones you weren't asked about separately were fine. */
class CheckActionReceiver : BroadcastReceiver() {
  override fun onReceive(context: Context, intent: Intent) {
    if (intent.action != ACTION_ALL_FINE) return
    val ids = intent.getLongArrayExtra(EXTRA_IDS)?.toList().orEmpty()
    val app = context.applicationContext
    val pending = goAsync()
    Thread {
      try {
        DailyCheckNotifier.finish(app, ids, System.currentTimeMillis(), looked = false)
      } catch (t: Throwable) {
        Log.w("SiftCheck", "all fine failed: ${t.javaClass.simpleName}")
      } finally {
        DailyCheckNotifier.cancel(app)
        pending.finish()
      }
    }.start()
  }

  companion object {
    const val ACTION_ALL_FINE = "link.vjlabs.sift.CHECK_ALL_FINE"
    const val EXTRA_IDS = "ids"
  }
}
