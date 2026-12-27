package link.vjlabs.sift.policy

import java.util.Calendar
import kotlin.random.Random

/**
 * The evening check. Pure: no database, no Android. Which of today's would-holds Sift Notif asks you about, and
 * which phase Sift Notif is in.
 */
object DailyCheck {

  const val MAX_ITEMS = 10
  const val UNSURE_ITEMS = 7

  /** A day's check covers from 04:00 to 04:00, so a check after midnight still means "today". */
  const val DAY_STARTS_AT_HOUR = 4

  const val DEFAULT_CHECK_MINUTE = 21 * 60

  /** Of the random places, up to this many go to what Sift Notif really held. */
  const val HELD_ITEMS = 2

  /**
   * [confidence]: T1's margin; null for a rule (sure) or "none" (unsure: no model). [held]: Sift Notif held it —
   * a rule's Offer, so "sure", which alone would almost never get it asked about.
   */
  class Candidate(val id: Long, val decidedBy: String?, val confidence: Double?, val held: Boolean = false)

  /** How unsure Sift Notif was: lower is less sure. A rule is sure; no decision at all is the least sure. */
  private fun sureness(c: Candidate): Double = when {
    c.decidedBy?.startsWith("rule:") == true -> Double.MAX_VALUE
    c.confidence == null -> -1.0
    else -> c.confidence
  }

  /**
   * At most [MAX_ITEMS]: the [UNSURE_ITEMS] Sift Notif was least sure about, then up to [HELD_ITEMS] of what it really
   * held, then the rest at random — seeded by [dayKey] so the list stays the same all day. Returned in the candidates'
   * own order.
   */
  fun pick(candidates: List<Candidate>, dayKey: String): List<Long> {
    if (candidates.size <= MAX_ITEMS) return candidates.map { it.id }
    val unsure = candidates.sortedWith(compareBy<Candidate>({ sureness(it) }, { it.id })).take(UNSURE_ITEMS)
    val taken = unsure.map { it.id }.toHashSet()
    val rest = candidates.filter { it.id !in taken }.sortedBy { it.id }.shuffled(Random(dayKey.hashCode()))
    val held = rest.filter { it.held }.take(HELD_ITEMS)
    val others = (held + rest.filter { it !in held }).take(MAX_ITEMS - UNSURE_ITEMS)
    val chosen = taken + others.map { it.id }
    return candidates.map { it.id }.filter { it in chosen }
  }

  /** The start of the check day [now] falls in (04:00 local). */
  fun dayStart(now: Long): Long {
    val c = Calendar.getInstance().apply { timeInMillis = now }
    if (c.get(Calendar.HOUR_OF_DAY) < DAY_STARTS_AT_HOUR) c.add(Calendar.DAY_OF_MONTH, -1)
    c.set(Calendar.HOUR_OF_DAY, DAY_STARTS_AT_HOUR)
    c.set(Calendar.MINUTE, 0); c.set(Calendar.SECOND, 0); c.set(Calendar.MILLISECOND, 0)
    return c.timeInMillis
  }

  fun dayKey(now: Long): String = Calendar.getInstance().apply { timeInMillis = dayStart(now) }
    .let { "%04d-%02d-%02d".format(it.get(Calendar.YEAR), it.get(Calendar.MONTH) + 1, it.get(Calendar.DAY_OF_MONTH)) }

  private const val DAY_START_MIN = DAY_STARTS_AT_HOUR * 60

  /** Minutes since the check day began (04:00 → 0, 03:59 → 1439). */
  private fun dayMinute(minuteOfClock: Int): Int = (minuteOfClock - DAY_START_MIN + 24 * 60) % (24 * 60)

  /**
   * Time for the evening notification: past the check time (counted from the 04:00 day start, so a 01:00 check
   * time means "late tonight", not "every morning") and not yet posted this check day. Not between
   * midnight and 04:00 unless you chose a time there yourself: a 2 AM promo mustn't ring the check.
   */
  fun due(now: Long, checkMinute: Int, postedDay: String?): Boolean {
    if (postedDay == dayKey(now)) return false
    val c = Calendar.getInstance().apply { timeInMillis = now }
    val clock = c.get(Calendar.HOUR_OF_DAY) * 60 + c.get(Calendar.MINUTE)
    if (clock < DAY_START_MIN && checkMinute >= DAY_START_MIN) return false
    return dayMinute(clock) >= dayMinute(checkMinute)
  }

  /**
   * Days you answered a check and "mattered" answers in your last [recent] of them, from (answeredAt, answer)
   * pairs. The phase itself is worked out in Dart, next to the readiness line it also needs.
   */
  fun answerStats(answers: List<Pair<Long, String>>, recent: Int = 3): Pair<Int, Int> {
    val byDay = answers.groupBy { dayKey(it.first) }
    val lastDays = byDay.keys.sortedDescending().take(recent)
    val mattered = lastDays.sumOf { d -> byDay.getValue(d).count { it.second == MATTERED } }
    return byDay.size to mattered
  }

  /**
   * Over answers given since [since]: check days, answers ("mattered" / "fine" only) and "mattered" ones
   * — what the readiness line counts.
   */
  fun windowStats(answers: List<Pair<Long, String>>, since: Long): Triple<Int, Int, Int> {
    val inWindow = answers.filter { it.first >= since && (it.second == MATTERED || it.second == FINE) }
    return Triple(inWindow.map { dayKey(it.first) }.toSet().size, inWindow.size, inWindow.count { it.second == MATTERED })
  }

  const val MATTERED = "mattered"
  const val FINE = "fine"

  /** "All fine" on the notification without opening the list: kept apart from a fine you gave. */
  const val PASSED = "passed"

  /** The frozen pick, stored as "<dayKey>:id,id,…". */
  fun encodePick(day: String, ids: List<Long>): String = day + ":" + ids.joinToString(",")

  fun decodePick(s: String?): Pair<String, List<Long>>? {
    val cut = s?.indexOf(':') ?: return null
    if (cut <= 0) return null
    val ids = s.substring(cut + 1).split(',').mapNotNull { it.toLongOrNull() }
    return s.substring(0, cut) to ids
  }
  val TAGS = setOf("work", "personal", "money", "interest", "noise")
}
