package link.vjlabs.sift.classify

import link.vjlabs.sift.policy.Priority
import link.vjlabs.sift.policy.Would
import link.vjlabs.sift.policy.would
import java.util.Calendar

/**
 * Everything the classifier, the "would" and the saved context need for one notification,
 * whether it just arrived (the listener) or is being re-run from the record. One builder for both,
 * so they never drift. Pure: no database, no Android (the caller supplies the category and priority).
 */
class JudgeIn(
  val label: String,
  val title: String,
  val text: String,
  val bigText: String,
  val conversation: String,
  val isChat: Boolean,
  val isLiveUpdate: Boolean,
  val channelId: String?,
  val channelName: String?,
  val isGroup: Boolean,
  /** Android's app category name, null when the app sets none. */
  val androidCategory: String?,
  val priority: Priority,
  /** The hour the classifier sees (when it arrived). */
  val at: Long,
  /** The moment quiet hours are checked at. */
  val quietAt: Long,
  val quietFrom: Int,
  val quietTo: Int,
  /** The extras link a saved contact; null when unknown. */
  val savedContact: Boolean? = null,
  /** You set this app's priority yourself (a Can wait of yours isn't lifted by "you follow it"). */
  val priorityChosen: Boolean = false,
  /** You let this shop's offers ring (from the Daily check): its Promo is let through. */
  val offersRing: Boolean = false,
)

/** The classifier's answer (null if it failed), what Sift Notif would do, and the context it saw (compact JSON). */
class Judged(val cls: Classification?, val would: Would?, val ctx: String?)

/** Never throws: a failure leaves that part null, like the listener always did. */
fun judge(classifier: Classifier, i: JudgeIn): Judged = runCatching {
  val cal = Calendar.getInstance().apply { timeInMillis = i.at }
  val dow = cal.get(Calendar.DAY_OF_WEEK)
  val text = i.text.ifEmpty { i.bigText }
  val role = channelRole(i.channelId, i.channelName)
  val fy = forYou(i.title, text, i.isChat, i.isGroup, channelForYou(i.channelId, i.channelName))
  val cls = runCatching {
    classifier.classify(
      NotifInput(
        app = i.label, title = i.title, text = text,
        conversation = i.conversation, isChat = i.isChat,
        hour = cal.get(Calendar.HOUR_OF_DAY), weekend = dow == Calendar.SATURDAY || dow == Calendar.SUNDAY,
        extra = if (i.text.isEmpty()) "" else i.bigText,
        isLiveUpdate = i.isLiveUpdate,
        appCategory = i.androidCategory, channelRole = role, isGroup = i.isGroup, forYou = fy,
        savedContact = i.savedContact,
      ),
    )
  }.getOrNull()
  var verdictWould: Would? = null
  var ctx: String? = null
  runCatching {
    val q = Calendar.getInstance().apply { timeInMillis = i.quietAt }
    val quiet = inQuietHours(q.get(Calendar.HOUR_OF_DAY) * 60 + q.get(Calendar.MINUTE), i.quietFrom, i.quietTo)
    if (cls != null) {
      val followed = !i.priorityChosen && channelFollowed(i.channelId, i.channelName)
      // As the listener does it: none of these is kept quiet for its app's priority.
      val anyway = when {
        i.isChat -> null
        cls.decidedBy == "none" -> "nothing told what it is, so it rings"
        Classifier.codeOrPayment(i.title, i.text, i.bigText, post = cls.type == NotifType.FEED) ->
          "a code or a payment always rings"
        cls.type == NotifType.PROMO && Classifier.newsNotOffer(i.title, i.text) -> "it is about something of yours now"
        else -> null
      }
      verdictWould = would(cls.type, i.priority, i.isGroup && !fy, quiet, followed, i.offersRing, anyway)
    }
    ctx = context(i.priority, role, fy, quiet, i.androidCategory)
  }
  Judged(cls, verdictWould, ctx)
}.getOrDefault(Judged(null, null, null))

/** Compact JSON; every value is a fixed word or a boolean, so nothing needs escaping. */
internal fun context(priority: Priority, role: ChannelRole, forYou: Boolean, quiet: Boolean, category: String?): String =
  buildString {
    append("{\"p\":\"").append(priority.db).append("\",\"ch\":\"").append(role.db).append('"')
    append(",\"fy\":").append(forYou).append(",\"q\":").append(quiet)
    if (category != null) append(",\"cat\":\"").append(category).append('"')
    append('}')
  }

private val GROUP_FLAG = Regex("\"android\\.isGroupConversation\"\\s*:\\s*true")

/** The stored extras keep Android's group flag as a JSON boolean (a Bundle's `put(key, Boolean)`). */
fun isGroupFromExtras(rawExtras: String): Boolean = GROUP_FLAG.containsMatchIn(rawExtras)
