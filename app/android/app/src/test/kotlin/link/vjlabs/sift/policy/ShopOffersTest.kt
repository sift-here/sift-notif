package link.vjlabs.sift.policy

import link.vjlabs.sift.policy.ShopOffers.Shop
import org.junit.Assert.assertEquals
import org.junit.Test

/** Which shops the Daily check asks about. */
class ShopOffersTest {
  private fun shop(pkg: String, held: Int, label: String = pkg) = Shop(pkg, label, held)

  private fun pkgs(l: List<Shop>) = l.map { it.pkg }

  @Test fun theMostHeldComeFirst() {
    val held = listOf(shop("a", 1), shop("b", 5), shop("c", 3))
    assertEquals(listOf("b", "c", "a"), pkgs(ShopOffers.questions(held, emptySet(), emptySet())))
  }

  @Test fun tiesGoByLabel() {
    val held = listOf(shop("p1", 2, "Zed"), shop("p2", 2, "Alpha"), shop("p3", 2, "Mid"))
    assertEquals(listOf("p2", "p3", "p1"), pkgs(ShopOffers.questions(held, emptySet(), emptySet())))
  }

  @Test fun atMostThreeByDefault() {
    val held = (1..6).map { shop("p$it", it) }
    assertEquals(listOf("p6", "p5", "p4"), pkgs(ShopOffers.questions(held, emptySet(), emptySet())))
    assertEquals(listOf("p6"), pkgs(ShopOffers.questions(held, emptySet(), emptySet(), cap = 1)))
  }

  @Test fun askedAndRingingShopsAreLeftOutAndTakeNoPlace() {
    val held = listOf(shop("a", 9), shop("b", 8), shop("c", 7), shop("d", 6), shop("e", 5), shop("f", 4))
    val q = ShopOffers.questions(held, asked = setOf("a"), ring = setOf("b"))
    assertEquals(listOf("c", "d", "e"), pkgs(q))
  }

  @Test fun nothingHeldAsksNothing() {
    assertEquals(emptyList<Shop>(), ShopOffers.questions(emptyList(), emptySet(), emptySet()))
    assertEquals(emptyList<Shop>(), ShopOffers.questions(listOf(shop("a", 2)), setOf("a"), emptySet()))
    assertEquals(emptyList<Shop>(), ShopOffers.questions(listOf(shop("a", 2)), emptySet(), setOf("a")))
  }
}
