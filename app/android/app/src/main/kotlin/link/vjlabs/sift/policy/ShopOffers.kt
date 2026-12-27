package link.vjlabs.sift.policy

/**
 * Which shops the Daily check asks about once ("let this shop's offers ring from now on?"). Pure: the counts
 * come from the record, the two sets from the meta store.
 */
object ShopOffers {
  /** A shop (an app) with [held] offers Sift Notif held on the day the check serves. */
  data class Shop(val pkg: String, val label: String, val held: Int)

  /** At most this many questions an evening. */
  const val CAP = 3

  /**
   * The shops to ask about: not asked before, not already ringing (neither takes a place), the most held first, ties
   * by label, at most [cap].
   */
  fun questions(held: List<Shop>, asked: Set<String>, ring: Set<String>, cap: Int = CAP): List<Shop> =
    held.filter { it.pkg !in asked && it.pkg !in ring }
      .sortedWith(compareByDescending<Shop> { it.held }.thenBy { it.label }.thenBy { it.pkg })
      .take(cap)
}
