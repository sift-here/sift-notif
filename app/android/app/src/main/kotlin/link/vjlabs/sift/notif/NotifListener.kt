package link.vjlabs.sift.notif

import android.app.Notification
import android.app.NotificationManager
import android.app.Person
import android.content.ComponentName
import android.content.pm.ApplicationInfo
import android.os.Build
import android.os.Bundle
import android.os.Parcelable
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import link.vjlabs.sift.classify.JudgeIn
import link.vjlabs.sift.classify.Judged
import link.vjlabs.sift.classify.judge
import link.vjlabs.sift.classify.savedContact
import link.vjlabs.sift.classify.savedContactFromExtras
import link.vjlabs.sift.policy.Priority
import org.json.JSONArray
import org.json.JSONObject

/**
 * Sees every notification ~0.25 s after it is posted, records it, and holds
 * what Sift Notif decides to hold by cancelling at once (silent if gone by ~1.25 s on the phone it was measured on).
 * That is an Offer a rule decided, and what a Can-wait app sends of offers and posts. Live kinds are never touched; a
 * held one that keeps coming back is snoozed, then let through (the storm guard). Kotlin only,
 * so it works with Sift Notif's UI closed.
 */
class NotifListener : NotificationListenerService() {

  override fun onCreate() {
    super.onCreate()
    NotifCore.init(this)
  }

  override fun onListenerConnected() {
    NotifCore.listenerConnected = true
    NotifCore.listener = this
    // The storm guard keeps what it learned across MIUI's frequent rebinds.
    NotifKeeper.startIfEnabled(this)
    // What is showing now — matched to rows already there, not saved again; a held
    // app's leftovers are cleared once. Rows marked showing that aren't left meanwhile.
    val showing: Array<StatusBarNotification>? = runCatching { activeNotifications }.getOrNull()
    val active = showing.orEmpty()
    // Only with a real answer: a failed call (null) must not mark everything gone.
    if (showing != null) {
      val keys = active.map { it.key }.toSet()
      val connectedAt = System.currentTimeMillis()
      NotifCore.write(this) { db, w -> db.markGone(w, keys, connectedAt) }
    }
    for (sbn in active) safely("sweep") { handle(sbn, currentRanking, sweep = true) }
  }

  override fun onListenerDisconnected() {
    NotifCore.listenerConnected = false
    if (NotifCore.listener === this) NotifCore.listener = null
    // MIUI unbinds listeners it doesn't like; ask to be bound again.
    runCatching { requestRebind(ComponentName(this, NotifListener::class.java)) }
  }

  /**
   * What the notification is (≈0.4 ms; rules alone until the model loads). Never fatal: a failure is "no type", which
   * is never held. A rule's Offer is held (see [NotifPolicy.holdsOffer]), and a Can-wait app's offers and posts are
   * ([NotifPolicy.holdsCanWait]). The input is built by [judge], the same function the re-run uses; the category and
   * priority come from memory (caches), so there is no database read on the post path.
   */
  private fun classify(
    s: NotifSnapshot, kind: NotifKind, label: String, channelName: String?, info: ApplicationInfo?, now: Long,
  ): Judged = runCatching {
    judge(
      NotifCore.classifier,
      JudgeIn(
        label = label, title = s.title, text = s.text, bigText = s.bigText, conversation = s.conversationTitle,
        isChat = kind == NotifKind.CHAT, isLiveUpdate = kind == NotifKind.LIVE_UPDATE,
        channelId = s.channelId, channelName = channelName, isGroup = s.isGroupConversation,
        androidCategory = NotifCore.androidCategory(this, s.pkg, info),
        priority = NotifCore.priorities[s.pkg] ?: Priority.NORMAL,
        at = now, quietAt = now, quietFrom = NotifCore.quietFrom, quietTo = NotifCore.quietTo,
        // Only a chat reads it; the extras can be large. Below Android 9 there is no Person (no contact link to see),
        // so "unsaved" would be everyone: unknown instead.
        savedContact = if (kind == NotifKind.CHAT && Build.VERSION.SDK_INT >= 28) {
          savedContact(s.pkg) { savedContactFromExtras(s.rawExtras) }
        } else null,
        priorityChosen = s.pkg in NotifCore.chosenByYou,
        offersRing = kind != NotifKind.CHAT && s.pkg in NotifCore.offersRing,
      ),
    )
  }.getOrDefault(Judged(null, null, null))

  override fun onDestroy() {
    if (NotifCore.listener === this) NotifCore.listener = null
    NotifCore.listenerConnected = false
    super.onDestroy()
  }

  override fun onNotificationPosted(sbn: StatusBarNotification, rankingMap: RankingMap) {
    safely("posted") { handle(sbn, rankingMap, sweep = false) }
  }

  override fun onNotificationRemoved(sbn: StatusBarNotification, rankingMap: RankingMap, reason: Int) {
    if (NotifPolicy.isSift(sbn.packageName, packageName)) return
    val now = System.currentTimeMillis()
    val key = sbn.key
    val pkg = sbn.packageName
    // Sift Notif's own clear after you opened it from Sift Notif.
    // Any removal uses the mark up: if the app cleared it first, the mark must not wait for the key's next one.
    val opened = LiveNotif.takeOpened(key, now) && reason == REASON_LISTENER_CANCEL
    NotifCore.write(this) { db, w -> db.removed(w, key, pkg, reason, now, openedInSift = opened) }
  }

  private fun handle(sbn: StatusBarNotification, rankingMap: RankingMap?, sweep: Boolean) {
    val now = System.currentTimeMillis()
    if (NotifPolicy.isSift(sbn.packageName, packageName)) {
      // Sift Notif never reacts to itself — except to note its own test arriving.
      if (sbn.tag == NotifHost.TEST_TAG) {
        NotifCore.write(this) { db, w -> db.setMeta(w, NotifCore.META_TEST_SEEN, now.toString()) }
        runCatching { getSystemService(NotificationManager::class.java).cancel(NotifHost.TEST_TAG, sbn.id) }
      }
      return
    }
    val n = sbn.notification
    val info = appInfoOf(n.extras)
    val bare = snapshot(sbn, rankingMap)
    val kind = NotifPolicy.classify(bare)
    val key = bare.key
    // Every app that posts gets its icon, live-only ones (music, calls) too.
    NotifCore.saveIconOnce(this, bare.pkg, info)

    if (!NotifPolicy.recordable(kind)) {
      // Live kinds (and a summary whose only children Sift Notif held) are acted on but not
      // recorded, and don't pay for the raw-extras JSON. A held summary's cancel goes through the
      // writer queue too, so it runs after its children's own cancels (else they leave as "summary
      // removed").
      val held = kind == NotifKind.SUMMARY && summaryOrphaned(bare, now)
      val decision = NotifPolicy.decide(bare, kind, held, NotifCore.guard, now)
      val token = tokenFor(decision, key)
      if (decision.action == Action.CANCEL || decision.action == Action.SNOOZE) {
        // Checked again just before it goes: a child that rang meanwhile keeps its summary.
        actOnce(decision.action, key, token, { _, _ -> }, stillValid = { orphanedNow(bare) })
      } else {
        act(decision.action, key)
      }
      return
    }
    val s = bare.copy(rawExtras = runCatching { toJson(n.extras ?: Bundle(), 0).toString() }.getOrDefault("{}"))
    val label = NotifCore.label(this, s.pkg, info)
    val channelName = runCatching {
      if (Build.VERSION.SDK_INT >= 26 && rankingMap != null) {
        val r = Ranking()
        if (rankingMap.getRanking(s.key, r)) r.channel?.name?.toString() else null
      } else null
    }.getOrNull()
    val postedAt = if (sweep) s.postTime.coerceIn(1L, now) else now
    // A sweep's notification arrived earlier: classify it at its own hour.
    val verdict = classify(s, kind, label, channelName, info, postedAt)
    // Sift Notif's own hold — an Offer a rule is sure of; one switch turns it off.
    // Not on a sweep: what is already showing stays (its row may exist as "allowed", so a cancel
    // would hide it from Held too), and turning the switch on doesn't clear the shade.
    // And an Offer or a Post from a Can-wait app, under the same switch.
    val held = !sweep && NotifCore.holdOffers && (
      NotifPolicy.holdsOffer(kind, s, verdict.cls, NotifCore.offersRing) ||
        NotifPolicy.holdsCanWait(kind, s, verdict.cls, NotifCore.priorities[s.pkg], NotifCore.offersRing)
      )
    val decision = NotifPolicy.decide(s, kind, held, NotifCore.guard, now)
    val token = tokenFor(decision, key)
    val req = NotifDb.RecordReq(
      s = s, kind = kind, hash = NotifPolicy.contentHash(s, kind), decision = decision.label,
      label = label, channelName = channelName,
      // A sweep finds what arrived while Sift Notif wasn't listening (e.g. after a reboot): its time is
      // when it was posted.
      now = postedAt, sweep = sweep,
      cls = verdict.cls, would = verdict.would, ctx = verdict.ctx,
    )
    fun writing(req: NotifDb.RecordReq): (NotifDb, android.database.sqlite.SQLiteDatabase) -> Unit = { db, w ->
      db.record(w, req)
      // Android's category, saved once the app's row exists.
      NotifCore.takeUnsavedCategory(s.pkg)?.let { db.setAndroidCategory(w, s.pkg, it) }
      if (decision.markCantHold) db.markCantHold(w, s.pkg)
    }
    val write = writing(req)
    if (decision.action == Action.CANCEL || decision.action == Action.SNOOZE) {
      // In the record first, then out of the shade (a few ms; the budget is ~0.7 s). Then
      // its group's summary, if nothing else of the group is left showing.
      // Only a grouped one has a summary: an ungrouped one's group key is its own.
      val group = if (n.group != null || sbn.overrideGroupKey != null) s.groupKey else null
      if (group != null) heldGroups[group] = now
      actOnce(
        decision.action, key, token, write, late = writing(req.copy(late = true)),
        after = { clearOrphanSummaries(group, key) },
      )
    } else {
      NotifCore.write(this, write)
    }
    // Once a day (queued behind the record above, on the writer thread).
    if (!sweep) runCatching { NotifCore.guessDailyIfDue(this, now) }
    // The evening check, once a day after your check time.
    if (!sweep) runCatching { DailyCheckNotifier.maybePost(this, now) }
  }

  /** Latest decision per key; an older one never acts over a newer one (e.g. a storm-guard give-up). */
  private val latest = java.util.concurrent.ConcurrentHashMap<String, Long>()
  private var tokens = 0L

  private fun newToken(key: String): Long {
    val t = ++tokens
    latest[key] = t
    return t
  }

  /** Only pending cancels / snoozes are kept; any other decision supersedes them for this key. */
  private fun tokenFor(decision: Decision, key: String): Long =
    if (decision.action == Action.CANCEL || decision.action == Action.SNOOZE) newToken(key) else {
      latest.remove(key)
      0L
    }

  /** Groups Sift Notif held a child of, and when — so a summary posted just after goes too. */
  private val heldGroups = java.util.concurrent.ConcurrentHashMap<String, Long>()

  /** What is showing; null when Android gives no answer (not bound, a bad parcel) — then nothing is cancelled. */
  private fun showingNow(): List<NotifPolicy.Shown>? =
    runCatching { activeNotifications }.getOrNull()?.map {
      NotifPolicy.Shown(it.key, it.groupKey, it.notification.flags and FLAG_GROUP_SUMMARY != 0)
    }

  /**
   * A summary of a group Sift Notif held a child of in the last [HELD_GROUP_MS], with no other child left showing: it
   * would ring or sit empty in the shade. Reads what is showing only for such a group (rare).
   */
  private fun summaryOrphaned(s: NotifSnapshot, now: Long): Boolean {
    val group = s.groupKey ?: return false
    if (heldGroups.size > 64) heldGroups.entries.removeAll { now - it.value > HELD_GROUP_MS }
    val at = heldGroups[group] ?: return false
    if (now - at > HELD_GROUP_MS) return false
    return orphanedNow(s)
  }

  /** [s], a summary, has no child of its group showing now. False when Android gives no answer. */
  private fun orphanedNow(s: NotifSnapshot): Boolean {
    val showing = showingNow() ?: return false
    val withIt = showing.filter { it.key != s.key } + NotifPolicy.Shown(s.key, s.groupKey, true)
    return s.key in NotifPolicy.orphanSummaries(s.groupKey, withIt)
  }

  /** After a held child left the shade: its group's summaries go if nothing else of the group is showing. */
  private fun clearOrphanSummaries(group: String?, gone: String) {
    if (group == null) return
    mainHandler.post {
      safely("orphan-summary") {
        val showing = showingNow() ?: return@safely
        for (k in NotifPolicy.orphanSummaries(group, showing, gone)) runCatching { cancelNotification(k) }
      }
    }
  }

  /**
   * Write the record, then cancel / snooze from the writer once it is committed. If the
   * writer is busy (a big Clear), the main thread does it after [FALLBACK_MS] so a held
   * notification doesn't ring. Whichever comes first acts, once, and only while this is still the
   * newest decision for the key (the fallback must not undo a later give-up). What could not be saved stays in the
   * shade: better that it rings than that it is lost. If the fallback came first, it is saved later.
   */
  private fun actOnce(
    action: Action, key: String, token: Long,
    write: (NotifDb, android.database.sqlite.SQLiteDatabase) -> Unit,
    late: (NotifDb, android.database.sqlite.SQLiteDatabase) -> Unit = write,
    after: () -> Unit = {},
    stillValid: () -> Boolean = { true },
  ) {
    val done = java.util.concurrent.atomic.AtomicBoolean(false)
    val run = {
      if (latest[key] == token && done.compareAndSet(false, true)) {
        if (stillValid()) act(action, key)
        latest.remove(key, token) // the map holds only what is still pending
        after()
      }
    }
    NotifCore.writeThen(
      this, write, after = { run() },
      failed = {
        val stays = done.compareAndSet(false, true)
        if (stays) latest.remove(key, token)
        stays
      },
      late = late,
    )
    mainHandler.postDelayed({ run() }, FALLBACK_MS)
  }

  private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())

  /** cancel / snooze are binder calls — fine from the writer thread too. */
  private fun act(action: Action, key: String) {
    when (action) {
      Action.CANCEL -> runCatching { cancelNotification(key) }
      Action.SNOOZE -> runCatching { snoozeNotification(key, NotifCore.guard.snoozeMs) }
      Action.ALLOW, Action.LET_THROUGH -> Unit
    }
  }

  private fun snapshot(sbn: StatusBarNotification, rankingMap: RankingMap?): NotifSnapshot {
    val n = sbn.notification
    val e = n.extras ?: Bundle()
    val importance = runCatching {
      if (rankingMap == null) null else Ranking().let { r -> if (rankingMap.getRanking(sbn.key, r)) r.importance else null }
    }.getOrNull()
    return NotifSnapshot(
      pkg = sbn.packageName,
      id = sbn.id,
      tag = sbn.tag,
      userId = runCatching { sbn.user.hashCode() }.getOrDefault(0),
      key = sbn.key,
      postTime = sbn.postTime,
      whenTime = n.`when`,
      channelId = if (Build.VERSION.SDK_INT >= 26) n.channelId else null,
      category = n.category,
      flags = n.flags,
      clearable = sbn.isClearable,
      groupKey = sbn.groupKey,
      shortcutId = if (Build.VERSION.SDK_INT >= 26) n.shortcutId else null,
      template = e.getString(Notification.EXTRA_TEMPLATE)?.substringAfterLast('$')?.substringAfterLast('.') ?: "",
      progressMax = e.getInt(Notification.EXTRA_PROGRESS_MAX, 0),
      progressIndeterminate = e.getBoolean(Notification.EXTRA_PROGRESS_INDETERMINATE, false),
      usesChronometer = e.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER, false),
      title = cs(e.getCharSequence(Notification.EXTRA_TITLE) ?: e.getCharSequence(Notification.EXTRA_TITLE_BIG)),
      text = cs(e.getCharSequence(Notification.EXTRA_TEXT)),
      bigText = cs(e.getCharSequence(Notification.EXTRA_BIG_TEXT)),
      subText = cs(e.getCharSequence(Notification.EXTRA_SUB_TEXT)),
      summaryText = cs(e.getCharSequence(Notification.EXTRA_SUMMARY_TEXT)),
      infoText = cs(e.getCharSequence(Notification.EXTRA_INFO_TEXT)),
      textLines = e.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)?.map { it?.toString() ?: "" }.orEmpty(),
      conversationTitle = cs(e.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)),
      messages = messages(e),
      people = people(e),
      actions = n.actions?.mapNotNull { it?.title?.toString() }.orEmpty(),
      importance = importance,
      rawExtras = "", // filled only for notifications that are recorded
      isGroupConversation = e.getBoolean(Notification.EXTRA_IS_GROUP_CONVERSATION, false),
    )
  }

  private fun cs(c: CharSequence?): String = c?.toString() ?: ""

  @Suppress("DEPRECATION")
  private fun appInfoOf(e: Bundle?): ApplicationInfo? =
    runCatching { e?.getParcelable<ApplicationInfo>(EXTRA_APP_INFO) }.getOrNull()

  @Suppress("DEPRECATION")
  private fun messages(e: Bundle): List<ChatLine> = runCatching {
    val raw: Array<Parcelable> = e.getParcelableArray(Notification.EXTRA_MESSAGES) ?: return emptyList()
    raw.mapNotNull { b ->
      if (b !is Bundle) return@mapNotNull null
      val text = b.getCharSequence("text")?.toString() ?: return@mapNotNull null
      val person = if (Build.VERSION.SDK_INT >= 28) b.getParcelable<Person>("sender_person") else null
      val sender = b.getCharSequence("sender")?.toString() ?: person?.name?.toString() ?: ""
      val key = if (Build.VERSION.SDK_INT >= 28) person?.key ?: person?.uri else null
      ChatLine(sender = sender, senderKey = key, time = b.getLong("time"), text = text)
    }
  }.getOrDefault(emptyList())

  @Suppress("DEPRECATION")
  private fun people(e: Bundle): List<String> = runCatching {
    if (Build.VERSION.SDK_INT >= 28) {
      e.getParcelableArrayList<Person>(Notification.EXTRA_PEOPLE_LIST)?.mapNotNull { it.name?.toString() }.orEmpty()
    } else emptyList()
  }.getOrDefault(emptyList())

  /** Every extra as JSON. Text in full; pictures and binder objects as a type marker. */
  private fun toJson(b: Bundle, depth: Int): JSONObject {
    val o = JSONObject()
    for (k in b.keySet()) {
      @Suppress("DEPRECATION")
      val v = runCatching { b.get(k) }.getOrNull()
      o.put(k, jsonValue(v, depth))
    }
    return o
  }

  private fun jsonValue(v: Any?, depth: Int): Any = when {
    v == null -> JSONObject.NULL
    v is CharSequence -> v.toString()
    v is Boolean || v is Int || v is Long || v is Double || v is Float || v is Short || v is Byte -> v
    v is Bundle -> if (depth < 4) toJson(v, depth + 1) else "<bundle>"
    v is Array<*> -> JSONArray().also { a -> v.forEach { a.put(jsonValue(it, depth + 1)) } }
    v is List<*> -> JSONArray().also { a -> v.forEach { a.put(jsonValue(it, depth + 1)) } }
    v is IntArray -> JSONArray(v.toList())
    v is LongArray -> JSONArray(v.toList())
    v is BooleanArray -> JSONArray(v.toList())
    Build.VERSION.SDK_INT >= 28 && v is Person -> JSONObject().put("name", v.name?.toString() ?: JSONObject.NULL)
      .put("key", v.key ?: JSONObject.NULL).put("uri", v.uri ?: JSONObject.NULL)
    v is ApplicationInfo -> JSONObject().put("packageName", v.packageName)
    v is android.graphics.Bitmap || v is android.graphics.drawable.Icon -> "<${v.javaClass.simpleName}>"
    else -> "<${v.javaClass.name}>"
  }

  private inline fun safely(where: String, block: () -> Unit) {
    try {
      block()
    } catch (t: Throwable) {
      // Never let one odd notification crash the listener (and unbind it).
      Log.w("SiftNotif", "$where: ${t.javaClass.simpleName}")
    }
  }

  private companion object {
    /** Notification.EXTRA_BUILDER_APPLICATION_INFO (hidden): the posting app's info. */
    const val EXTRA_APP_INFO = "android.appInfo"

    /** Inside the ~1.25 s quiet window measured on a phone. */
    const val FALLBACK_MS = 500L

    /** How long after a held child its group's late summary still goes with it. */
    const val HELD_GROUP_MS = 10 * 60_000L
  }
}
