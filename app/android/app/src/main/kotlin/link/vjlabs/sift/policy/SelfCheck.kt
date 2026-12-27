package link.vjlabs.sift.policy

/** What you did with a notification, read from what Sift Notif already records. */
enum class Outcome(val db: String) {
  /** Held by Sift Notif (an Offer a rule decided; before, your hold list): you never saw it in the shade. */
  HELD("held"),
  OPENED_FAST("opened_fast"),
  /**
   * Gone within 10 minutes without a tap on it: the app cleared it (often: you opened the app) or its
   * bundle went. Counted with "opened fast" when judging holds, to stay on the safe side.
   */
  MAYBE_OPENED("maybe_opened"),
  OPENED_LATER("opened_later"),
  SWIPED("swiped"),
  APP_CLEARED("app_cleared"),
  OPEN_OR_UNKNOWN("open"),
}

/** Opened inside this long after it arrived: holding it would have cost you. */
const val OPENED_FAST_MS = 10 * 60_000L

// NotificationListenerService.REASON_* values.
private const val REASON_CLICK = 1
private const val REASON_CANCEL = 2
private const val REASON_CANCEL_ALL = 3
private const val REASON_APP_CANCEL = 8
private const val REASON_APP_CANCEL_ALL = 9
private const val REASON_GROUP_SUMMARY_CANCELED = 12
private const val REASON_TIMEOUT = 19

/** [decision] is the notification's: allowed · held · snoozed · cant_hold · live. */
fun outcome(decision: String, removedReason: Int?, firstSeen: Long, removedAt: Long?): Outcome = when {
  decision == "held" || decision == "snoozed" -> Outcome.HELD
  removedReason == REASON_CLICK ->
    if (removedAt != null && removedAt - firstSeen <= OPENED_FAST_MS) Outcome.OPENED_FAST else Outcome.OPENED_LATER
  (removedReason == REASON_APP_CANCEL || removedReason == REASON_APP_CANCEL_ALL ||
    removedReason == REASON_GROUP_SUMMARY_CANCELED) && removedAt != null && removedAt - firstSeen <= OPENED_FAST_MS ->
    Outcome.MAYBE_OPENED
  removedReason == REASON_CANCEL || removedReason == REASON_CANCEL_ALL || removedReason == REASON_GROUP_SUMMARY_CANCELED ->
    Outcome.SWIPED
  removedReason == REASON_APP_CANCEL || removedReason == REASON_APP_CANCEL_ALL || removedReason == REASON_TIMEOUT ->
    Outcome.APP_CLEARED
  else -> Outcome.OPEN_OR_UNKNOWN
}
