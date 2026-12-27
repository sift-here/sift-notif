package link.vjlabs.sift.policy

import link.vjlabs.sift.classify.NotifType
import link.vjlabs.sift.policy.Priority.LATER
import link.vjlabs.sift.policy.Priority.NORMAL
import link.vjlabs.sift.policy.Priority.NOW
import link.vjlabs.sift.policy.WouldAction.HOLD
import link.vjlabs.sift.policy.WouldAction.THROUGH
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Every cell of the default table. */
class SmartPolicyTest {

  private fun act(t: NotifType, p: Priority, group: Boolean = false, quiet: Boolean = false) =
    would(t, p, group, quiet).action

  private val L = WouldAction.LATER

  @Test fun codeAndLiveAlwaysThrough() {
    for (t in listOf(NotifType.CODE, NotifType.LIVE)) for (p in Priority.values()) {
      assertEquals(THROUGH, act(t, p))
      assertEquals(THROUGH, act(t, p, quiet = true))
    }
  }

  @Test fun moneyAlwaysThrough() {
    for (p in Priority.values()) {
      assertEquals(THROUGH, act(NotifType.MONEY, p))
      assertEquals(THROUGH, act(NotifType.MONEY, p, quiet = true))
    }
  }

  @Test fun personToYou() {
    for (p in Priority.values()) assertEquals(THROUGH, act(NotifType.PERSON, p))
    assertEquals(THROUGH, act(NotifType.PERSON, NOW, quiet = true))
    assertEquals(L, act(NotifType.PERSON, NORMAL, quiet = true))
    assertEquals(L, act(NotifType.PERSON, LATER, quiet = true))
  }

  @Test fun personInGroupNotForYou() {
    assertEquals(THROUGH, act(NotifType.PERSON, NOW, group = true))
    assertEquals(L, act(NotifType.PERSON, NORMAL, group = true))
    assertEquals(L, act(NotifType.PERSON, LATER, group = true))
    for (p in Priority.values()) assertEquals(L, act(NotifType.PERSON, p, group = true, quiet = true))
  }

  @Test fun needsYou() {
    assertEquals(THROUGH, act(NotifType.NEEDS_YOU, NOW))
    assertEquals(THROUGH, act(NotifType.NEEDS_YOU, NORMAL))
    assertEquals(L, act(NotifType.NEEDS_YOU, LATER))
    for (p in Priority.values()) assertEquals(L, act(NotifType.NEEDS_YOU, p, quiet = true))
  }

  @Test fun update() {
    assertEquals(THROUGH, act(NotifType.UPDATE, NOW))
    assertEquals(L, act(NotifType.UPDATE, NORMAL))
    assertEquals(L, act(NotifType.UPDATE, LATER))
    for (p in Priority.values()) assertEquals(L, act(NotifType.UPDATE, p, quiet = true))
  }

  @Test fun feed() {
    assertEquals(THROUGH, act(NotifType.FEED, NOW))
    assertEquals(L, act(NotifType.FEED, NORMAL))
    assertEquals(HOLD, act(NotifType.FEED, LATER))
    for (p in Priority.values()) assertEquals(HOLD, act(NotifType.FEED, p, quiet = true))
  }

  @Test fun promoAlwaysHeld() {
    for (p in Priority.values()) {
      assertEquals(HOLD, act(NotifType.PROMO, p))
      assertEquals(HOLD, act(NotifType.PROMO, p, quiet = true))
    }
    assertEquals("an offer or noise, even from a Right-away app", would(NotifType.PROMO, NOW, false, false).why)
  }

  // You let this shop's offers ring, so the "would" agrees with the listener; nothing else changes.
  @Test fun aRingingShopsPromoIsLetThrough() {
    for (p in Priority.values()) for (q in listOf(false, true)) {
      assertEquals(THROUGH, would(NotifType.PROMO, p, false, q, offersRing = true).action)
      assertEquals(HOLD, would(NotifType.PROMO, p, false, q).action)
      assertEquals(HOLD, would(NotifType.PROMO, p, false, q, offersRing = false).action)
    }
    assertEquals("you let this shop’s offers ring", would(NotifType.PROMO, NORMAL, false, false, offersRing = true).why)
    // Only a Promo reads it.
    assertEquals(HOLD, would(NotifType.FEED, LATER, false, false, offersRing = true).action)
  }

  @Test fun aPostFromSomethingYouFollowWaitsInsteadOfBeingHeld() {
    assertEquals(L, would(NotifType.FEED, LATER, false, false, followed = true).action)
    assertEquals(L, would(NotifType.FEED, NORMAL, false, false, followed = true).action)
    assertEquals(THROUGH, would(NotifType.FEED, NOW, false, false, followed = true).action)
    assertEquals(HOLD, would(NotifType.FEED, LATER, false, true, followed = true).action)
    // Only a post reads it.
    assertEquals(HOLD, would(NotifType.PROMO, NORMAL, false, false, followed = true).action)
  }

  @Test fun everyCellHasAReason() {
    for (t in NotifType.values()) for (p in Priority.values()) for (g in listOf(false, true)) for (q in listOf(false, true)) {
      val w = would(t, p, g, q)
      assertTrue("$t $p $g $q", w.why.isNotBlank() && w.why[0].isLowerCase())
    }
  }
}
