package link.vjlabs.sift.policy

import java.util.Calendar
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The evening check's pick, its day and when it's due. */
class DailyCheckTest {

  private fun at(day: Int, hour: Int, minute: Int = 0): Long = Calendar.getInstance().apply {
    clear(); set(2026, Calendar.NOVEMBER, day, hour, minute)
  }.timeInMillis

  private fun t1(id: Long, margin: Double) = DailyCheck.Candidate(id, "t1", margin)

  @Test fun aShortDayIsAskedInFull() {
    val c = (1L..6L).map { t1(it, 1.0) }
    assertEquals(c.map { it.id }, DailyCheck.pick(c, "2026-11-24"))
  }

  @Test fun theLeastSureComeFirstThenAFewAtRandom() {
    // 1..5 are rules (sure), 6..20 the model with growing margins, 21 had no model at all.
    val c = (1L..5L).map { DailyCheck.Candidate(it, "rule:promo", null) } +
      (6L..20L).map { t1(it, it.toDouble()) } + DailyCheck.Candidate(21, "none", null)
    val p = DailyCheck.pick(c, "2026-11-24")
    assertEquals(DailyCheck.MAX_ITEMS, p.size)
    // The 7 least sure: "none", then the smallest margins.
    assertTrue(p.containsAll(listOf(21L, 6L, 7L, 8L, 9L, 10L, 11L)))
    // The same list all day, and in the candidates' own order.
    assertEquals(p, DailyCheck.pick(c, "2026-11-24"))
    assertEquals(p, p.sortedBy { id -> c.indexOfFirst { it.id == id } })
  }

  @Test fun whatSiftHeldGetsTwoOfTheRandomPlaces() {
    // 1..4 held (rule offers, "sure"), 5..30 the model with growing margins.
    val c = (1L..4L).map { DailyCheck.Candidate(it, "rule:promo", null, held = true) } +
      (5L..30L).map { t1(it, it.toDouble()) }
    for (day in listOf("2026-11-24", "2026-11-25", "2026-11-26")) {
      val p = DailyCheck.pick(c, day)
      assertEquals(DailyCheck.MAX_ITEMS, p.size)
      assertTrue(p.containsAll(listOf(5L, 6L, 7L, 8L, 9L, 10L, 11L)))
      assertEquals(DailyCheck.HELD_ITEMS, p.count { it <= 4L })
      assertEquals(p, DailyCheck.pick(c, day))
    }
    // One held: it is always asked about.
    val one = listOf(DailyCheck.Candidate(1, "rule:promo", null, held = true)) + (5L..30L).map { t1(it, it.toDouble()) }
    assertTrue(1L in DailyCheck.pick(one, "2026-11-24"))
  }

  @Test fun theDayRunsFromFourToFour() {
    assertEquals("2026-11-24", DailyCheck.dayKey(at(24, 21)))
    assertEquals("2026-11-24", DailyCheck.dayKey(at(25, 1)))
    assertEquals("2026-11-25", DailyCheck.dayKey(at(25, 4)))
    assertEquals(at(24, 4), DailyCheck.dayStart(at(25, 2)))
  }

  @Test fun dueAfterTheCheckTimeOncePerDay() {
    val nine = 21 * 60
    assertFalse(DailyCheck.due(at(24, 20, 59), nine, null))
    assertTrue(DailyCheck.due(at(24, 21), nine, null))
    assertFalse(DailyCheck.due(at(24, 22), nine, "2026-11-24"))
    // Past midnight still belongs to the 24th: already posted.
    assertFalse(DailyCheck.due(at(25, 1), nine, "2026-11-24"))
    // Nothing came after 21:00: a 1 AM notification doesn't ring the check.
    assertFalse(DailyCheck.due(at(25, 1), nine, "2026-11-23"))
    assertFalse(DailyCheck.due(at(25, 9), nine, "2026-11-24"))
  }

  @Test fun aCheckTimeAfterMidnightMeansLateTonightNotEveryMorning() {
    val oneAm = 60
    // This used to be due all day.
    assertFalse(DailyCheck.due(at(24, 9), oneAm, null))
    assertFalse(DailyCheck.due(at(24, 23, 59), oneAm, null))
    assertTrue(DailyCheck.due(at(25, 1, 30), oneAm, null))
    assertFalse(DailyCheck.due(at(25, 1, 30), oneAm, "2026-11-24"))
  }

  @Test fun theFrozenPickRoundTrips() {
    assertEquals("2026-11-24" to listOf(3L, 1L, 2L), DailyCheck.decodePick(DailyCheck.encodePick("2026-11-24", listOf(3, 1, 2))))
    assertEquals("2026-11-24" to emptyList<Long>(), DailyCheck.decodePick("2026-11-24:"))
    assertEquals(null, DailyCheck.decodePick(null))
    assertEquals(null, DailyCheck.decodePick("garbage"))
  }

  @Test fun answerStatsCountDaysAndRecentMattered() {
    val a = listOf(
      at(20, 21) to "fine", at(21, 21) to "mattered", at(22, 21) to "fine",
      at(23, 21) to "fine", at(24, 21) to "mattered", at(24, 21, 5) to "fine",
    )
    val (days, mattered) = DailyCheck.answerStats(a)
    assertEquals(5, days)
    // The last 3 check days: 22nd, 23rd, 24th → one "mattered".
    assertEquals(1, mattered)
  }

  @Test fun windowStatsCountOnlyAnswersSinceTheStart() {
    val a = listOf(
      at(20, 21) to "mattered", at(22, 21) to "fine", at(22, 21, 5) to "mattered",
      at(23, 21) to "passed", at(24, 21) to "fine",
    )
    // From the 22nd: two days (22nd, 24th), three answers, one mattered; an unopened "All fine" doesn't count.
    assertEquals(Triple(2, 3, 1), DailyCheck.windowStats(a, at(22, 0)))
    assertEquals(Triple(0, 0, 0), DailyCheck.windowStats(emptyList(), 0L))
  }
}
