package link.vjlabs.sift.notif

import link.vjlabs.sift.classify.Classification
import link.vjlabs.sift.classify.Classifier
import link.vjlabs.sift.classify.NotifType
import link.vjlabs.sift.policy.Priority
import java.security.MessageDigest

/**
 * The parts of the listener that decide — no Android types, so they run in JVM unit
 * tests. `NotifListener` turns a StatusBarNotification into a [NotifSnapshot] and asks here.
 */

/** A chat line from `MessagingStyle` (EXTRA_MESSAGES). */
data class ChatLine(val sender: String, val senderKey: String?, val time: Long, val text: String)

/** What the listener read from one posted notification. Text fields are "" when absent. */
data class NotifSnapshot(
  val pkg: String,
  val id: Int,
  val tag: String?,
  val userId: Int,
  val key: String,
  val postTime: Long,
  val whenTime: Long,
  val channelId: String?,
  val category: String?,
  val flags: Int,
  val clearable: Boolean,
  val groupKey: String?,
  val shortcutId: String?,
  /** Short class name of the style, e.g. "MessagingStyle", "" when none. */
  val template: String,
  val progressMax: Int,
  val progressIndeterminate: Boolean,
  val usesChronometer: Boolean,
  val title: String,
  val text: String,
  val bigText: String,
  val subText: String,
  val summaryText: String,
  val infoText: String,
  val textLines: List<String>,
  val conversationTitle: String,
  val messages: List<ChatLine>,
  val people: List<String>,
  val actions: List<String>,
  val importance: Int?,
  /** Every extra as JSON, unchanged. */
  val rawExtras: String,
  /** MessagingStyle's EXTRA_IS_GROUP_CONVERSATION. */
  val isGroupConversation: Boolean = false,
) {
  val isGroupSummary: Boolean get() = flags and FLAG_GROUP_SUMMARY != 0
}

/** Only [NORMAL] and [CHAT] can be held. */
enum class NotifKind(val db: String) {
  NORMAL("normal"),
  CHAT("chat"),
  SUMMARY("summary"),
  LIVE_UPDATE("live_update"),
  CALL("call"),
  MEDIA("media"),
  PROGRESS("progress"),
  TIMER("timer"),
  ONGOING("ongoing"),
}

/** What the listener does with a notification right now. */
enum class Action { ALLOW, CANCEL, SNOOZE, LET_THROUGH }

data class Decision(
  val action: Action,
  /** Stored on the notification row: allowed · held · snoozed · cant_hold · live. */
  val label: String,
  /** The storm guard just gave up on this app — flag it in Apps. */
  val markCantHold: Boolean = false,
)

// android.app.Notification flag values (stable public constants), repeated so this file stays
// free of Android classes.
const val FLAG_ONGOING_EVENT = 0x00000002
const val FLAG_NO_CLEAR = 0x00000020
const val FLAG_FOREGROUND_SERVICE = 0x00000040
const val FLAG_GROUP_SUMMARY = 0x00000200

/** Android 16 `Notification.FLAG_PROMOTED_ONGOING` — Live Updates. */
const val FLAG_PROMOTED_ONGOING = 0x00040000

object NotifPolicy {
  /**
   * Sift Notif never reacts to itself ([own] is its package). Every other app is an app like any, its sister app
   * Sift SMS too.
   */
  fun isSift(pkg: String, own: String): Boolean = pkg == own

  // Not "missed_call": a chat app's missed call isn't in the phone's call log, so it is recorded.
  private val CALL_CATEGORIES = setOf("call")
  private val MEDIA_CATEGORIES = setOf("transport")
  private val TIMER_CATEGORIES = setOf("navigation", "stopwatch", "alarm", "progress")
  private val MEDIA_TEMPLATES = setOf("MediaStyle", "DecoratedMediaCustomViewStyle")

  fun classify(s: NotifSnapshot): NotifKind = when {
    s.flags and FLAG_PROMOTED_ONGOING != 0 -> NotifKind.LIVE_UPDATE
    s.isGroupSummary -> NotifKind.SUMMARY
    s.category in CALL_CATEGORIES || s.template == "CallStyle" -> NotifKind.CALL
    s.category in MEDIA_CATEGORIES || s.template in MEDIA_TEMPLATES -> NotifKind.MEDIA
    s.progressMax > 0 || s.progressIndeterminate -> NotifKind.PROGRESS
    s.usesChronometer || s.category in TIMER_CATEGORIES -> NotifKind.TIMER
    s.flags and (FLAG_ONGOING_EVENT or FLAG_NO_CLEAR or FLAG_FOREGROUND_SERVICE) != 0 ||
      !s.clearable -> NotifKind.ONGOING
    s.template == "MessagingStyle" || s.messages.isNotEmpty() -> NotifKind.CHAT
    else -> NotifKind.NORMAL
  }

  /** Only ordinary notifications can be held; everything live passes untouched. */
  fun holdable(kind: NotifKind): Boolean = kind == NotifKind.NORMAL || kind == NotifKind.CHAT

  /** What goes into the record. */
  fun recordable(kind: NotifKind): Boolean =
    kind == NotifKind.NORMAL || kind == NotifKind.CHAT || kind == NotifKind.LIVE_UPDATE

  /**
   * Sift Notif holds a notification on its own only when a rule said it is an Offer — the same for everyone and
   * readable; the model's Offers stay "would hold" until the evening checks agree. Not a group or
   * `#channel` chat: that is people talking, and one "sale" in a work channel mustn't vanish. And only a sure offer
   * ([Classifier.sureOffer]): the Promo rule also takes noise, and wins over code / money / live words ("Your driver is
   * running late" was Promo).
   */
  fun holdsOffer(
    kind: NotifKind, s: NotifSnapshot, cls: Classification?, ringing: Set<String> = emptySet(),
  ): Boolean {
    if (!holdable(kind) || cls == null) return false
    // A shop you let through from the Daily check keeps ringing. Never a chat: offers inside a messaging app
    // stay held whatever was answered about the app.
    if (kind != NotifKind.CHAT && s.pkg in ringing) return false
    if (cls.type != NotifType.PROMO || !cls.decidedBy.startsWith("rule:")) return false
    if (kind == NotifKind.CHAT && (s.isGroupConversation || s.conversationTitle.startsWith("#"))) return false
    return Classifier.sureOffer(s.title, s.text, s.bigText, pitchedInChat = cls.decidedBy == "rule:promo_chat")
  }

  /**
   * An Offer or a Post from an app set to Can wait (your choice or the guess from what it sends) is
   * held too, once a rule or the model says it is one: what nothing recognised rings. Never a code or a payment, never
   * news that only sounds like an offer ("Your driver is running late"), never a chat (people talking don't wait on an
   * app's priority), and never an offer from a shop you let ring.
   */
  fun holdsCanWait(
    kind: NotifKind, s: NotifSnapshot, cls: Classification?, priority: Priority?, ringing: Set<String> = emptySet(),
  ): Boolean {
    if (kind != NotifKind.NORMAL || cls == null || priority != Priority.LATER) return false
    if (cls.decidedBy == "none") return false
    return when (cls.type) {
      NotifType.FEED -> !Classifier.codeOrPayment(s.title, s.text, s.bigText, post = true)
      NotifType.PROMO -> s.pkg !in ringing && !Classifier.newsNotOffer(s.title, s.text) &&
        !Classifier.codeOrPayment(s.title, s.text, s.bigText, post = false)
      else -> false
    }
  }

  /** What is showing, enough to find a group's summary. */
  data class Shown(val key: String, val groupKey: String?, val isSummary: Boolean)

  /**
   * The summaries of [groupKey] to take away once Sift Notif has held a child of it — only when no other child
   * of the group is left showing ([gone] is the one just held), so nothing that rang goes with it. For apps that
   * alert on the summary, it is what would ring.
   */
  fun orphanSummaries(groupKey: String?, showing: List<Shown>, gone: String? = null): List<String> {
    if (groupKey == null) return emptyList()
    val group = showing.filter { it.groupKey == groupKey && it.key != gone }
    if (group.any { !it.isSummary }) return emptyList()
    return group.filter { it.isSummary }.map { it.key }
  }

  fun decide(s: NotifSnapshot, kind: NotifKind, held: Boolean, guard: StormGuard, now: Long): Decision {
    // [held] on a summary means its group's only children were held by Sift Notif (orphanSummaries): it goes
    // too, through the storm guard like any hold.
    val holdSummary = kind == NotifKind.SUMMARY && held
    if (!holdable(kind) && !holdSummary) return Decision(Action.LET_THROUGH, "live")
    if (!held) return Decision(Action.ALLOW, "allowed")
    return when (guard.onHold(s.key, s.pkg, now)) {
      StormGuard.Verdict.CANCEL -> Decision(Action.CANCEL, "held")
      StormGuard.Verdict.SNOOZE -> Decision(Action.SNOOZE, "snoozed")
      StormGuard.Verdict.GIVE_UP -> Decision(Action.LET_THROUGH, "cant_hold", markCantHold = true)
      StormGuard.Verdict.RATE_LIMITED -> Decision(Action.LET_THROUGH, "cant_hold")
    }
  }

  /**
   * Content identity for repeats. Time, progress and icons are not part of it.
   * A chat's content is its conversation, not its newest line — lines go to `messages`, so a
   * chat stays one row as it grows.
   */
  fun contentHash(s: NotifSnapshot, kind: NotifKind): String {
    val parts = if (kind == NotifKind.CHAT) {
      listOf("chat", s.shortcutId ?: "", s.conversationTitle, if (s.conversationTitle.isEmpty()) s.title else "")
    } else {
      listOf(s.title, s.text, s.bigText, s.subText, s.summaryText, s.infoText, s.textLines.joinToString("\n"))
    }
    return sha1(s.pkg + "\u0001" + parts.joinToString("\u0001"))
  }

  /** Which conversation a chat line belongs to, stable across updates and re-posts. */
  fun conversationKey(s: NotifSnapshot): String =
    s.shortcutId?.takeIf { it.isNotEmpty() } ?: s.conversationTitle.ifEmpty { s.title }

  fun sha1(text: String): String =
    MessageDigest.getInstance("SHA-1").digest(text.toByteArray(Charsets.UTF_8))
      .joinToString("") { "%02x".format(it) }
}

/**
 * Stops cancel → re-post → ring loops. Counts Sift Notif's own cancels per key; after
 * [cancelsBeforeSnooze] within [windowMs] the next one snoozes instead; a snoozed one that comes back before its snooze ends
 * is let through for good. At most [perAppPerMinute] cancels a minute per app. Called on the
 * listener's thread only.
 */
class StormGuard(
  private val windowMs: Long = 60_000,
  private val cancelsBeforeSnooze: Int = 3,
  val snoozeMs: Long = 60 * 60_000,
  private val perAppPerMinute: Int = 20,
) {
  enum class Verdict { CANCEL, SNOOZE, GIVE_UP, RATE_LIMITED }

  private val cancels = HashMap<String, ArrayDeque<Long>>()
  private val appCancels = HashMap<String, ArrayDeque<Long>>()
  private val snoozedAt = HashMap<String, Long>()
  private val gaveUp = HashSet<String>()

  fun onHold(key: String, pkg: String, now: Long): Verdict {
    if (key in gaveUp) return Verdict.GIVE_UP
    val snoozed = snoozedAt.remove(key)
    if (snoozed != null) {
      // Back while still snoozed: snoozing didn't hold it either.
      if (now - snoozed < snoozeMs - SNOOZE_SLACK_MS) {
        gaveUp.add(key)
        cancels.remove(key)
        return Verdict.GIVE_UP
      }
      // Its snooze ran out: a fresh start.
      cancels.remove(key)
    }
    val perKey = cancels.getOrPut(key) { ArrayDeque() }.also { prune(it, now) }
    if (perKey.size >= cancelsBeforeSnooze) {
      // Already cancelled [cancelsBeforeSnooze] times within the window and it's back again.
      cancels.remove(key)
      snoozedAt[key] = now
      return Verdict.SNOOZE
    }
    val perApp = appCancels.getOrPut(pkg) { ArrayDeque() }.also { prune(it, now) }
    if (perApp.size >= perAppPerMinute) return Verdict.RATE_LIMITED
    perKey.addLast(now)
    perApp.addLast(now)
    trim(now)
    return Verdict.CANCEL
  }

  /** Forget everything (tests). */
  fun reset() {
    cancels.clear(); appCancels.clear(); snoozedAt.clear(); gaveUp.clear()
  }

  /** The user changed [pkg]'s rule: a fresh start for that app only. */
  fun reset(pkg: String) {
    cancels.keys.removeAll { pkgOf(it) == pkg }
    snoozedAt.keys.removeAll { pkgOf(it) == pkg }
    gaveUp.removeAll { pkgOf(it) == pkg }
    appCancels.remove(pkg)
  }

  /** StatusBarNotification keys are "user|pkg|id|tag|uid". */
  private fun pkgOf(key: String): String? = key.split('|').getOrNull(1)

  private fun prune(q: ArrayDeque<Long>, now: Long) {
    while (q.isNotEmpty() && now - q.first() >= windowMs) q.removeFirst()
  }

  /** Keeps memory bounded: drop keys with nothing in the window. */
  private fun trim(now: Long) {
    if (cancels.size < 512 && appCancels.size < 512) return
    cancels.values.forEach { prune(it, now) }
    cancels.entries.removeAll { it.value.isEmpty() }
    appCancels.values.forEach { prune(it, now) }
    appCancels.entries.removeAll { it.value.isEmpty() }
    snoozedAt.entries.removeAll { now - it.value > snoozeMs * 2 }
  }

  private companion object {
    const val SNOOZE_SLACK_MS = 5_000L
  }
}
