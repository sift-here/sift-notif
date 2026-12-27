package link.vjlabs.sift.classify

import java.util.regex.Pattern

/** What a notification channel is for, from its id and name (the app names its own channels). */
enum class ChannelRole(val db: String) {
  ACCOUNT("account"),
  /** A mail channel ("Mail", "Emails", "Inbox"): letters to you, never a feed. */
  MAIL("mail"),
  FEED("feed"),
  OTHER("other"),
}

/**
 * Apps that call themselves social / news / video. A hint only: mail, SMS
 * and torrent apps declare one of these too, so the category alone never makes a
 * notification a Feed: only a feed-like channel does.
 */
val CONTENT_CATEGORIES = setOf("social", "news", "video")

private const val FLAGS = Pattern.CASE_INSENSITIVE or Pattern.UNICODE_CASE

private val ACCOUNT_CHANNEL = Pattern.compile(
  "security|account|login|sign.?in|verif|\\botps?\\b|password|passcode|transaction|payment|2fa|two.?factor", FLAGS,
)
private val MAIL_CHANNEL = Pattern.compile("\\bmail\\b|\\be ?mails?\\b|\\binbox\\b", FLAGS)
private val FEED_CHANNEL = Pattern.compile(
  "recommend|trending|for you|suggest|\\bposts?\\b|digest|highlight|\\bnews\\b|stories" +
    // Not "subscriptions": a bill's "Subscriptions" channel isn't a feed. YouTube's still goes through the
    // content-app path, where the model reads it.
    "|following|topic|popular|community|subreddit|livestreams?|top stor",
  FLAGS,
)

/** A channel the app keeps for what's addressed to you (Slack's "Messages and mentions", "Direct messages"). */
private val FOR_YOU_CHANNEL = Pattern.compile("mention|direct messages?|\\bdms?\\b|\\breplies\\b", FLAGS)

private val ADDRESSES_YOU = Pattern.compile(
  "mentioned you|tagged you|replied to (you|your)|commented on your|sent you|messaged you|invited you" +
    // Likes and reactions stay posts: about you, but rarely something that needs you.
    "|quoted your|new message from" +
    "|your account|your password|your login|your order|your payment|your booking",
  FLAGS,
)

private val SEPARATORS = Regex("[_.\\-]+")

/** Account is checked first: a "Security alerts" channel is never a feed. */
fun channelRole(channelId: String?, channelName: String?): ChannelRole {
  // Ids are written "new_posts", "breaking.news": "_" is a word character, so \b wouldn't see the word.
  val s = ((channelId ?: "") + " " + (channelName ?: "")).lowercase().replace(SEPARATORS, " ")
  return when {
    ACCOUNT_CHANNEL.matcher(s).find() -> ChannelRole.ACCOUNT
    MAIL_CHANNEL.matcher(s).find() -> ChannelRole.MAIL
    FEED_CHANNEL.matcher(s).find() -> ChannelRole.FEED
    else -> ChannelRole.OTHER
  }
}

/** A channel for what you chose to follow (YouTube "Subscriptions", "Channels you follow"). */
private val FOLLOWED_CHANNEL = Pattern.compile("subscri|\\bfollow(ing|ed)?\\b|you follow", FLAGS)

/**
 * Posts from something you follow wait for later instead of being held like recommendations. Only read
 * for a post (Feed), so a bill app's "Subscriptions" channel is never affected.
 */
fun channelFollowed(channelId: String?, channelName: String?): Boolean =
  FOLLOWED_CHANNEL.matcher(((channelId ?: "") + " " + (channelName ?: "")).replace(SEPARATORS, " ")).find()

private val CONTACT_URI = Regex("com\\.android\\.contacts")

/**
 * The stored extras link a saved contact. WhatsApp sets a contacts URI on the people you saved, and none on
 * a business. org.json writes "/" as "\/", so only the authority is matched (the same test runs in SQL for Re-run).
 */
fun savedContactFromExtras(rawExtras: String): Boolean = CONTACT_URI.containsMatchIn(rawExtras)

/**
 * Is this chat from someone you saved? Null when the app can't tell: only some are known to link the people you
 * saved ([linked]), so there a chat without a link is from someone you didn't save. For every other app a missing link
 * says nothing (Telegram, Instagram and Slack never set one): a friend must not look like a business.
 */
fun savedContact(pkg: String?, linked: () -> Boolean?): Boolean? = if (pkg in LINKS_CONTACTS) linked() else null

private val LINKS_CONTACTS = setOf("com.whatsapp", "com.whatsapp.w4b", "here.sift.sms")

/** The app files this under a channel kept for your mentions and direct messages. */
fun channelForYou(channelId: String?, channelName: String?): Boolean =
  FOR_YOU_CHANNEL.matcher(((channelId ?: "") + " " + (channelName ?: "")).replace(SEPARATORS, " ")).find()

/**
 * Is this notification addressed to you (a 1:1 chat, text that says so, or a mentions / DMs channel) rather
 * than a post or a group?
 */
fun forYou(title: String, text: String, isChat: Boolean, isGroup: Boolean, channelSaysYou: Boolean = false): Boolean =
  (isChat && !isGroup) || channelSaysYou || ADDRESSES_YOU.matcher(title + "\n" + text).find()

/** `ApplicationInfo.CATEGORY_*` as a name; literal ints keep this a pure-JVM function. */
fun androidCategoryName(cat: Int): String? = when (cat) {
  0 -> "game"
  1 -> "audio"
  2 -> "video"
  3 -> "image"
  4 -> "social"
  5 -> "news"
  6 -> "maps"
  7 -> "productivity"
  8 -> "accessibility"
  else -> null
}

/** [fromMin] → [toMin] in minutes of the day; the window may wrap midnight; from == to means none. */
fun inQuietHours(minuteOfDay: Int, fromMin: Int, toMin: Int): Boolean = when {
  fromMin == toMin -> false
  fromMin < toMin -> minuteOfDay in fromMin until toMin
  else -> minuteOfDay >= fromMin || minuteOfDay < toMin
}
