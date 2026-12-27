package link.vjlabs.sift.notif

import android.app.ActivityOptions
import android.app.Notification
import android.app.PendingIntent
import android.app.RemoteInput
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.service.notification.StatusBarNotification
import android.util.Log

/**
 * A recorded notification's own buttons and tap, while it is still in your notifications.
 *
 * A button is a PendingIntent: a handle to a record the system keeps for the posting app. It can't be
 * saved, so it comes from the live notification, looked up again at every call; nothing is
 * kept between calls. Sift Notif only sends from its own visible screen. Never logs a reply's text.
 * From Sift Notif these do what the same tap in the shade does.
 */
object LiveNotif {
  private const val TAG = "SiftNotif"

  /** Android shows at most three of an app's buttons. */
  const val MAX_BUTTONS = 3

  const val SENT = "sent"
  const val GONE = "gone"
  const val FAILED = "failed"

  // ------------------------------------------------------------------ pure parts (unit tested)

  /** What the match reads of a row. [conv]: a chat's conversation key, else "". */
  data class RowRef(
    val id: Long, val key: String, val showing: Boolean, val pkg: String, val chat: Boolean, val conv: String,
  )

  /**
   * The row whose live notification [row] may use, or null (not live). A notification: [row] itself, only
   * while it is the newest showing row for its key (the match `removed()` uses), so a reused key never lends
   * another notification's buttons. A chat: the newest showing row of the same app and conversation, so an
   * older row of a chat that came back still finds its live notification. [showing]: the showing rows with
   * [row]'s key (a notification) or of [row]'s app (a chat).
   */
  fun liveRow(row: RowRef, showing: List<RowRef>): RowRef? {
    if (row.chat && row.conv.isNotEmpty()) {
      val newest = showing.filter { it.showing && it.chat && it.pkg == row.pkg && it.conv == row.conv }
        .maxByOrNull { it.id } ?: return null
      return newest.takeIf { n -> showing.filter { it.showing && it.key == n.key }.maxOf { it.id } == n.id }
    }
    if (!row.showing) return null
    val newest = showing.filter { it.showing && it.key == row.key }.maxByOrNull { it.id } ?: return null
    return row.takeIf { newest.id == it.id }
  }

  /** What Sift Notif reads of one of a notification's buttons. [immutable]: null below Android 12 (can't tell). */
  data class ActionFacts(
    val title: String?, val hasIntent: Boolean, val freeForm: Boolean, val immutable: Boolean?, val contextual: Boolean,
  )

  /** [position]: its place in the notification's own list. [reply]: it takes text. */
  data class Button(val position: Int, val title: String, val reply: Boolean)

  /**
   * The buttons the shade shows, in the app's order: the system's contextual ones left out (the shade shows
   * them apart), then the first [MAX_BUTTONS]; of those, the ones with a handle and a title. A button with a
   * free-form input takes text, unless Android says its handle is immutable (Android 12+): the text would be
   * dropped, so Sift Notif leaves that button out.
   */
  fun buttons(actions: List<ActionFacts>): List<Button> = actions.withIndex()
    .filter { (_, a) -> !a.contextual }
    .take(MAX_BUTTONS)
    .filter { (_, a) -> a.hasIntent && !a.title.isNullOrBlank() && !(a.freeForm && a.immutable == true) }
    .map { (i, a) -> Button(i, a.title!!.trim(), reply = a.freeForm) }

  /** The right to start screens Sift Notif lends when it sends from its visible screen; null below Android 14. */
  @Suppress("DEPRECATION")
  fun startMode(sdk: Int): Int? = when {
    sdk >= 36 -> ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOW_IF_VISIBLE
    sdk >= 34 -> ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
    else -> null
  }

  /**
   * As the shade: a notification that clears itself on a tap (auto-cancel), unless it is a foreground service's or
   * a bubble's (the shade keeps those). Also not one a listener can't clear (ongoing, no-clear): Sift Notif leaves it,
   * so no "opened in Sift Notif" mark waits for a removal that won't come.
   */
  fun clearsOnTap(flags: Int): Boolean =
    flags and Notification.FLAG_AUTO_CANCEL != 0 && flags and KEEPS_ON_TAP == 0

  /** FLAG_BUBBLE is API 29; the bit is unused below it. */
  private const val KEEPS_ON_TAP = Notification.FLAG_FOREGROUND_SERVICE or Notification.FLAG_BUBBLE or
    Notification.FLAG_ONGOING_EVENT or Notification.FLAG_NO_CLEAR

  // ------------------------------------------------------------------ look-up and send

  /** Row [rowId]'s live notification, or null: not showing, the listener unbound or stale (every call guarded). */
  fun find(db: NotifDb, rowId: Long): StatusBarNotification? {
    val (row, showing) = db.liveRefs(rowId) ?: return null
    val match = liveRow(row, showing) ?: return null
    val listener = NotifCore.listener ?: return null
    return runCatching { listener.getActiveNotifications(arrayOf(match.key)) }.getOrNull()
      ?.firstOrNull { it != null && it.key == match.key && it.packageName == row.pkg }
  }

  fun facts(actions: Array<Notification.Action>?): List<ActionFacts> = actions.orEmpty().map { a ->
    ActionFacts(
      title = a?.title?.toString(),
      hasIntent = a?.actionIntent != null,
      freeForm = a?.remoteInputs?.any { it.allowFreeFormInput } == true,
      immutable = if (Build.VERSION.SDK_INT >= 31) a?.actionIntent?.isImmutable else null,
      contextual = Build.VERSION.SDK_INT >= 29 && a?.isContextual == true,
    )
  }

  /** What row [rowId] offers now; null when it isn't in your notifications. */
  fun live(db: NotifDb, rowId: Long): NotifLive? {
    val n = find(db, rowId)?.notification ?: return null
    return NotifLive(
      buttons = buttons(facts(n.actions)).map { NotifLiveButton(it.position.toLong(), it.title, it.reply) },
      hasTap = n.contentIntent != null,
    )
  }

  /**
   * Sends button [position] of row [rowId]'s live notification; it must still be titled [title], so a notification
   * that changed meanwhile never fires another button. [reply]: the text for a button that takes it. History gets
   * "Tapped [title] (in Sift Notif)" or, for a reply, "Replied (in Sift Notif)": the name only, never the reply's text.
   */
  fun fireAction(context: Context, db: NotifDb, rowId: Long, position: Int, title: String, reply: String?): String {
    val a = find(db, rowId)?.notification?.actions?.getOrNull(position)
    val pi = a?.actionIntent
    val takesText = a?.remoteInputs?.any { it.allowFreeFormInput } == true
    val result = when {
      a == null || pi == null || a.title?.toString()?.trim() != title -> GONE
      // The same button now takes text (the app updated it): never send it empty.
      reply == null && takesText -> GONE
      reply == null -> send(context, pi, null)
      // A reply needs a button that takes text and lets Sift Notif fill it in; else it would go out empty.
      !takesText || (Build.VERSION.SDK_INT >= 31 && pi.isImmutable) -> GONE
      else -> replyIntent(a, reply)?.let { send(context, pi, it) } ?: FAILED
    }
    if (result == SENT) {
      val now = System.currentTimeMillis()
      val kind = if (reply == null) NotifDb.EVENT_ACTION else NotifDb.EVENT_REPLY
      NotifCore.write(context) { d, w -> d.actionEvent(w, rowId, title, now, kind) }
    }
    return result
  }

  /**
   * The notification's own tap (what tapping it in the shade opens). Like a shade tap, a notification that
   * clears itself on a tap goes; History says you opened it in Sift Notif (the reason stays Sift Notif's cancel).
   */
  fun openNotification(context: Context, db: NotifDb, rowId: Long): String {
    val sbn = find(db, rowId) ?: return GONE
    val n = sbn.notification
    val pi = n.contentIntent ?: return GONE
    val result = send(context, pi, null)
    // A listener MIUI just unbound swallows the cancel without throwing: check it is still connected too.
    val listener = NotifCore.listener?.takeIf { NotifCore.listenerConnected }
    if (result == SENT && clearsOnTap(n.flags) && listener != null) {
      // Marked only when the cancel went, so a later removal of this key is never called "opened in Sift Notif". The
      // removal callback runs on the main thread, as this does, so it always comes after the mark.
      if (runCatching { listener.cancelNotification(sbn.key) }.isSuccess) {
        markOpened(sbn.key, System.currentTimeMillis())
      }
    }
    return result
  }

  /** Keys Sift Notif opened and is clearing, and when: the listener's removal then says "opened in Sift Notif". */
  private val opened = java.util.concurrent.ConcurrentHashMap<String, Long>()

  internal fun markOpened(key: String, at: Long) {
    opened[key] = at
  }

  /** True once if Sift Notif opened [key] in the last minute. */
  fun takeOpened(key: String, now: Long): Boolean {
    if (opened.size > 32) opened.entries.removeAll { now - it.value > 60_000 }
    val at = opened.remove(key) ?: return false
    return now - at < 60_000
  }

  private fun send(context: Context, pi: PendingIntent, fillIn: Intent?): String = try {
    pi.send(context, 0, fillIn, null, null, null, options())
    SENT
  } catch (_: PendingIntent.CanceledException) {
    GONE
  } catch (t: Throwable) {
    Log.w(TAG, "send failed: ${t.javaClass.simpleName}")
    FAILED
  }

  private fun options(): Bundle? {
    if (Build.VERSION.SDK_INT < 34) return null
    val mode = startMode(Build.VERSION.SDK_INT) ?: return null
    return ActivityOptions.makeBasic().setPendingIntentBackgroundActivityStartMode(mode).toBundle()
  }

  /** The text goes into a fill-in intent, as the shade does for a free-form reply. */
  private fun replyIntent(a: Notification.Action, text: String): Intent? {
    val inputs = a.remoteInputs?.filter { it.allowFreeFormInput }?.takeIf { it.isNotEmpty() } ?: return null
    val results = Bundle().apply { for (r in inputs) putCharSequence(r.resultKey, text) }
    return Intent().also {
      RemoteInput.addResultsToIntent(inputs.toTypedArray(), it, results)
      if (Build.VERSION.SDK_INT >= 28) RemoteInput.setResultsSource(it, RemoteInput.SOURCE_FREE_FORM_INPUT)
    }
  }
}
