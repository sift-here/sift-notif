package link.vjlabs.sift.policy

import org.junit.Assert.assertEquals
import org.junit.Test

/** What you did with a notification, put in one of a few groups. */
class SelfCheckTest {

  private val t0 = 1_000_000L
  private val min = 60_000L

  private fun out(decision: String = "allowed", reason: Int?, after: Long? = null) =
    outcome(decision, reason, t0, after?.let { t0 + it })

  @Test fun heldBySiftWinsOverEverything() {
    assertEquals(Outcome.HELD, out("held", null))
    assertEquals(Outcome.HELD, out("snoozed", 1, 1 * min))
    assertEquals(Outcome.HELD, out("held", 2, 1 * min))
  }

  @Test fun tapWithinTenMinutesIsOpenedFast() {
    assertEquals(Outcome.OPENED_FAST, out(reason = 1, after = 0))
    assertEquals(Outcome.OPENED_FAST, out(reason = 1, after = 10 * min))
  }

  @Test fun tapAfterTenMinutesIsOpenedLater() {
    assertEquals(Outcome.OPENED_LATER, out(reason = 1, after = 10 * min + 1))
    assertEquals(Outcome.OPENED_LATER, out(reason = 1, after = 3 * 60 * min))
  }

  @Test fun swipesAreSwiped() {
    for (r in listOf(2, 3)) assertEquals(Outcome.SWIPED, out(reason = r, after = min))
    // a bundle going after 10 minutes is a swipe; within 10 it may be you opening it (below)
    assertEquals(Outcome.SWIPED, out(reason = 12, after = 10 * min + 1))
  }

  @Test fun appCancelsAreAppCleared() {
    for (r in listOf(8, 9)) assertEquals(Outcome.APP_CLEARED, out(reason = r, after = 10 * min + 1))
    assertEquals(Outcome.APP_CLEARED, out(reason = 19, after = min))
  }

  @Test fun goneWithinTenMinutesWithoutATapIsMaybeOpened() {
    // The app clears it when you open the app; a bundle's children go when you tap it
    for (r in listOf(8, 9, 12)) assertEquals(Outcome.MAYBE_OPENED, out(reason = r, after = min))
    for (r in listOf(8, 9, 12)) assertEquals(Outcome.MAYBE_OPENED, out(reason = r, after = 10 * min))
  }

  @Test fun everythingElseIsOpenOrUnknown() {
    assertEquals(Outcome.OPEN_OR_UNKNOWN, out(reason = null))
    for (r in listOf(10, 11, 14, 18, 99)) assertEquals(Outcome.OPEN_OR_UNKNOWN, out(reason = r, after = min))
  }
}
