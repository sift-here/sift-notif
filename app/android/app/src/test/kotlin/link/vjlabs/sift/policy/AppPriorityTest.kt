package link.vjlabs.sift.policy

import link.vjlabs.sift.classify.NotifType
import link.vjlabs.sift.classify.NotifType.CODE
import link.vjlabs.sift.classify.NotifType.FEED
import link.vjlabs.sift.classify.NotifType.LIVE
import link.vjlabs.sift.classify.NotifType.MONEY
import link.vjlabs.sift.classify.NotifType.NEEDS_YOU
import link.vjlabs.sift.classify.NotifType.PERSON
import link.vjlabs.sift.classify.NotifType.PROMO
import link.vjlabs.sift.classify.NotifType.UPDATE
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The guess, strongest signal first; what the app sends, never what you did. */
class AppPriorityTest {

  private fun mix(vararg pairs: Pair<NotifType, Int>) = TypeMix(mapOf(*pairs))

  private val now = Guess(Priority.NOW, "Mostly messages, codes and payments")
  private val later = Guess(Priority.LATER, "Mostly offers and posts")
  private val normal = Guess(Priority.NORMAL, "A mix of kinds")

  @Test fun phoneAndSmsBeatTheMix() {
    // an SMS app gets plenty of promos; it's still calls and messages
    assertEquals(Guess(Priority.NOW, "Calls and messages"), guess(mix(PROMO to 90), true, "social"))
  }

  @Test fun chatAppsAreRightAway() {
    assertEquals(now, guess(mix(PERSON to 80, NEEDS_YOU to 10, CODE to 10), false, null))
    assertEquals(now, guess(mix(PERSON to 50, NEEDS_YOU to 5), false, "social"))
  }

  @Test fun mailWithNeedsYouIsNormalNotRightAway() {
    // "needs you" doesn't make an app Right away; with few offers and posts it stays Normal
    assertEquals(normal, guess(mix(NEEDS_YOU to 12, UPDATE to 6, PROMO to 2), false, "social"))
  }

  @Test fun anAppThatMostlySendsPostsIsCanWaitEvenIfItSometimesNeedsYou() {
    // 7 posts, 2 replies to you, 1 promo: 80 % low → Can wait; the replies still ring
    // (Can wait holds only offers and posts: NotifPolicy.holdsCanWait)
    assertEquals(later, guess(mix(FEED to 7, NEEDS_YOU to 2, PROMO to 1), false, null))
    assertEquals(later, guess(mix(FEED to 90, NEEDS_YOU to 10), false, "video"))
  }

  @Test fun postsAndOffersAreCanWait() {
    assertEquals(later, guess(mix(FEED to 30), false, "video"))
    assertEquals(later, guess(mix(PROMO to 10, NEEDS_YOU to 1), false, null))
  }

  @Test fun underSixtyPercentOffersAndPostsIsNeverCanWait() {
    // 50 % posts, 40 % asks: Normal (the video category doesn't decide once the mix has enough)
    assertEquals(normal, guess(mix(FEED to 5, NEEDS_YOU to 4, UPDATE to 1), false, "video"))
    // messages first: core ≥ 50 % is Right away before the posts are counted
    assertEquals(now, guess(mix(PERSON to 5, FEED to 5), false, null))
  }

  @Test fun theNewEdges() {
    // core just under 50 %, posts 60 %: the biggest move step 2 allows; its messages still ring (Can wait holds
    // only Offers and Posts)
    assertEquals(later, guess(mix(PERSON to 4, FEED to 6), false, null))
    // offers exactly 60 %, the rest asks for you
    assertEquals(later, guess(mix(PROMO to 6, NEEDS_YOU to 4), false, null))
  }

  @Test fun bandEdges() {
    assertEquals(now, guess(mix(MONEY to 3, LIVE to 2, UPDATE to 5), false, null)) // core exactly 50 %
    assertEquals(normal, guess(mix(CODE to 4, UPDATE to 6), false, null))
    assertEquals(later, guess(mix(PROMO to 6, UPDATE to 4), false, null)) // low exactly 60 %
    assertEquals(normal, guess(mix(PROMO to 5, UPDATE to 5), false, null))
    assertEquals(later, guess(mix(PROMO to 9, PERSON to 1), false, null)) // 10 % asks: no guard since step 2
  }

  @Test fun tooFewTypedFallsThrough() {
    assertEquals(Guess(Priority.LATER, "Android: game"), guess(mix(PERSON to 9), false, "game"))
    assertEquals(Guess(Priority.NORMAL, "No signal yet"), guess(mix(PROMO to 9), false, null))
    assertEquals(now, guess(mix(PERSON to 10), false, "game"))
  }

  @Test fun theMixBeatsTheCategory() {
    assertEquals(now, guess(mix(PERSON to 20), false, "video"))
  }

  @Test fun androidCategory() {
    for (c in listOf("game", "audio", "video", "image")) {
      assertEquals(Guess(Priority.LATER, "Android: $c"), guess(null, false, c))
    }
    // Mail and SMS apps call themselves social / news: no Can wait from that alone
    for (c in listOf("social", "news")) assertEquals(Priority.NORMAL, guess(null, false, c).priority)
    assertEquals(Priority.NORMAL, guess(null, false, "maps").priority)
  }

  @Test fun noSignal() {
    assertEquals(Guess(Priority.NORMAL, "No signal yet"), guess(null, false, null))
  }

  @Test fun shares() {
    val m = mix(PERSON to 2, NEEDS_YOU to 1, PROMO to 1)
    assertEquals(4, m.total)
    assertEquals(0.5, m.core, 0.0)
    assertEquals(0.25, m.low, 0.0)
    assertEquals(0.0, TypeMix(emptyMap()).core, 0.0)
  }

  @Test fun fromDb() {
    assertEquals(Priority.NOW, Priority.fromDb("now"))
    assertEquals(Priority.LATER, Priority.fromDb("later"))
    assertNull(Priority.fromDb("x"))
    assertNull(Priority.fromDb(null))
  }
}
