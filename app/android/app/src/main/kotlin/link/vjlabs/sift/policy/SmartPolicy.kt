package link.vjlabs.sift.policy

import link.vjlabs.sift.classify.NotifType

/** What kind, priority and hour together say: shown to you, not acted on. [NotifPolicy] decides what is held. */
enum class WouldAction(val db: String) {
  THROUGH("through"),
  HOLD("hold"),
  LATER("later"),
}

/** [why] is a short lowercase phrase shown after "Sift Notif would: <action> —". */
data class Would(val action: WouldAction, val why: String)

private fun through(why: String) = Would(WouldAction.THROUGH, why)
private fun later(why: String) = Would(WouldAction.LATER, why)
private fun hold(why: String) = Would(WouldAction.HOLD, why)

/**
 * type × app priority × quiet hours. The type says what it is, the priority says how much its sender matters, time says
 * whether now is the moment. [isGroupNotForYou]: a group chat that doesn't address you. [followed]: the post came on a
 * channel for what you follow. [offersRing]: you let this shop's offers ring, so its Promo is let through, as the
 * listener lets it. [ringsAnyway]: why an offer or a post is let through whatever the app's priority, null when it
 * isn't.
 */
fun would(
  type: NotifType, priority: Priority, isGroupNotForYou: Boolean, quiet: Boolean, followed: Boolean = false,
  offersRing: Boolean = false, ringsAnyway: String? = null,
): Would {
  val app = priority.label
  if (ringsAnyway != null && (type == NotifType.FEED || type == NotifType.PROMO)) return through(ringsAnyway)
  return when (type) {
    NotifType.CODE -> through("a code always comes through")
    NotifType.LIVE -> through("a live update always comes through")
    NotifType.MONEY -> through("your money always comes through")
    NotifType.PERSON -> when {
      isGroupNotForYou && priority == Priority.NOW && !quiet -> through("a group chat from a Right-away app")
      isGroupNotForYou -> later("a group chat that doesn't mention you")
      quiet && priority == Priority.NOW -> through("a message to you from a Right-away app")
      quiet -> later("quiet hours")
      else -> through("a message to you comes through")
    }
    NotifType.NEEDS_YOU -> when {
      quiet -> later("quiet hours")
      priority == Priority.LATER -> later("it needs you, from a Can-wait app")
      else -> through("it needs you")
    }
    NotifType.UPDATE -> when {
      quiet -> later("quiet hours")
      priority == Priority.NOW -> through("an update from a Right-away app")
      else -> later("an update from a $app app can wait")
    }
    NotifType.FEED -> when {
      quiet -> hold("quiet hours")
      priority == Priority.NOW -> through("a post from a Right-away app")
      // You chose to follow it, so it waits for you rather than being held like a recommendation.
      followed -> later("a post from something you follow")
      priority == Priority.NORMAL -> later("a post from a Normal app can wait")
      else -> hold("a post from a Can-wait app")
    }
    NotifType.PROMO -> if (offersRing) through("you let this shop’s offers ring") else hold(
      // Promo is also noise ("App is running"), so the reason doesn't claim every one is an offer.
      if (priority == Priority.NOW) "an offer or noise, even from a Right-away app" else "an offer or noise",
    )
  }
}
