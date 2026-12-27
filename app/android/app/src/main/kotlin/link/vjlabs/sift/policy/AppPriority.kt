package link.vjlabs.sift.policy

import link.vjlabs.sift.classify.NotifType

/** How much an app's sender matters to you; [db] is stored on the apps row. */
enum class Priority(val db: String, val label: String) {
  NOW("now", "Right away"),
  NORMAL("normal", "Normal"),
  LATER("later", "Can wait");

  companion object {
    fun fromDb(s: String?): Priority? = values().firstOrNull { it.db == s }
  }
}

/**
 * What an app sends — its notifications' types over the window, counted per revision (a chat's new
 * lines each count). Not what you did with them: taps and swipes differ from
 * person to person, so they aren't used.
 */
data class TypeMix(val counts: Map<NotifType, Int>) {
  val total: Int get() = counts.values.sum()
  private fun share(types: Set<NotifType>): Double =
    if (total <= 0) 0.0 else types.sumOf { counts[it] ?: 0 }.toDouble() / total
  /** Messages to you, codes, money, live updates: what a person acts on now. */
  val core: Double get() = share(CORE)
  /** Offers and posts. */
  val low: Double get() = share(LOW)

  companion object {
    private val CORE = setOf(NotifType.PERSON, NotifType.CODE, NotifType.MONEY, NotifType.LIVE)
    private val LOW = setOf(NotifType.PROMO, NotifType.FEED)
  }
}

data class Guess(val priority: Priority, val why: String)

const val MIN_TYPED = 10
private const val CORE_NOW = 0.50
private const val LOW_LATER = 0.60
// Can wait holds only an app's offers and posts (NotifPolicy.holdsCanWait); what asks for you rings whatever the
// priority, so an app that mostly posts can start there.
// Not "social" / "news": mail and SMS apps declare those too, and a mail app must not start at Can wait. The type mix decides those apps once there are enough.
private val LATER_CATEGORIES = setOf("game", "audio", "video", "image")

/**
 * Strongest signal first: phone / SMS, then what the app sends, then Android's category.
 * A priority you chose yourself is never passed here (callers skip rows set by you). So a
 * chat app starts at Right away, mail at Normal, a video app at Can wait.
 */
fun guess(mix: TypeMix?, isPhoneOrSms: Boolean, androidCategory: String?): Guess {
  if (isPhoneOrSms) return Guess(Priority.NOW, "Calls and messages")
  if (mix != null && mix.total >= MIN_TYPED) {
    return when {
      mix.core >= CORE_NOW -> Guess(Priority.NOW, "Mostly messages, codes and payments")
      mix.low >= LOW_LATER -> Guess(Priority.LATER, "Mostly offers and posts")
      else -> Guess(Priority.NORMAL, "A mix of kinds")
    }
  }
  if (androidCategory in LATER_CATEGORIES) return Guess(Priority.LATER, "Android: $androidCategory")
  return Guess(Priority.NORMAL, "No signal yet")
}
