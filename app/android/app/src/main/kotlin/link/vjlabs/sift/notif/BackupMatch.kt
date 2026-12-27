package link.vjlabs.sift.notif

import kotlin.math.abs

/**
 * Which notifications of a backup are here already, and how two histories of one notification become one.
 * Pure Kotlin, no Android. Two copies of the app on one phone save the same notification a moment apart, and one that
 * started later has only the end of a chat; a file restored twice brings nothing new.
 */
object BackupMatch {
  /** One saved version of a notification: what it said ([hash]), first and last seen, Android's own post time. */
  class Rev(val id: Long, val hash: String, val first: Long, val last: Long, val post: Long)

  /** A notification with its versions, oldest first. [live]: a ride or an order, one version kept up to date. */
  class Row(
    val id: Long, val pkg: String, val key: String, val first: Long, val live: Boolean, val revs: List<Rev>,
  )

  /** How a notification stands: last seen, and when and how it left the shade (null: it shows still). */
  class State(val last: Long, val goneAt: Long?, val goneBy: String?)

  /** The next version of the joined history: one from the backup, or one from here (same place or moved behind). */
  class Step(val rev: Rev, val fromBackup: Boolean)

  private const val DAY_MS = 24 * 60 * 60_000L
  private const val MINUTE_MS = 60_000L

  /** How it left when nobody saw it: the app was off, or a restore closed it. */
  const val UNKNOWN = "unknown"

  /**
   * Backup row to the row here that is the same notification. The app's own rule: the same app and content
   * less than a day apart; a live update, whose content changes in place, by its key and when it began, for two orders
   * of one day both end as "Delivered". The pairs closest in time come first, and a row is used once.
   */
  fun pairs(here: List<Row>, there: List<Row>): Map<Long, Long> {
    class Span(val row: Row, val first: Long, val last: Long)

    val byContent = HashMap<String, MutableList<Span>>()
    val byKey = HashMap<String, MutableList<Row>>()
    for (row in here) {
      for ((hash, revs) in row.revs.groupBy { it.hash }) {
        byContent.getOrPut("${row.pkg}\n$hash") { ArrayList(1) }
          .add(Span(row, revs.minOf { it.first }, revs.maxOf { it.last }))
      }
      if (row.live) byKey.getOrPut("${row.pkg}\n${row.key}") { ArrayList(1) }.add(row)
    }

    class Pair(val there: Long, val here: Long, val apart: Long)

    val found = ArrayList<Pair>()
    for (row in there) {
      for ((hash, revs) in row.revs.groupBy { it.hash }) {
        val first = revs.minOf { it.first }
        val last = revs.maxOf { it.last }
        for (s in byContent["${row.pkg}\n$hash"].orEmpty()) {
          val gap = maxOf(first, s.first) - minOf(last, s.last)
          val apart = abs(row.first - s.row.first)
          if ((row.live || s.row.live) && row.key != s.row.key && apart > MINUTE_MS) continue
          if (gap < DAY_MS) found.add(Pair(row.id, s.row.id, apart))
        }
      }
      if (row.live) {
        for (h in byKey["${row.pkg}\n${row.key}"].orEmpty()) {
          val apart = abs(row.first - h.first)
          if (apart <= MINUTE_MS) found.add(Pair(row.id, h.id, apart))
        }
      }
    }
    val out = HashMap<Long, Long>()
    val used = HashSet<Long>()
    for (p in found.sortedBy { it.apart }) {
      if (p.there in out || p.here in used) continue
      out[p.there] = p.here
      used.add(p.here)
    }
    return out
  }

  /**
   * Backup version to the version here that is the same: the same content from the same post, or first seen within a
   * minute. One to one and the closest first: a chat's versions share their [Rev.hash], and two can be seconds apart.
   */
  fun sameRevs(here: List<Rev>, there: List<Rev>): Map<Long, Long> {
    class Pair(val there: Long, val here: Long, val apart: Long)

    // Looked up, not compared one by one: a busy group is one row with thousands of versions.
    val byPost = here.groupBy { it.hash to it.post }
    val byTime = here.groupBy { it.hash }.mapValues { (_, revs) -> revs.sortedBy { it.first } }
    val found = there.flatMap { t ->
      val near = byTime[t.hash].orEmpty()
      val start = -near.binarySearch { if (it.first < t.first - MINUTE_MS) -1 else 1 } - 1
      val close = LinkedHashSet(byPost[t.hash to t.post].orEmpty())
      for (i in start until near.size) if (near[i].first <= t.first + MINUTE_MS) close.add(near[i]) else break
      close.map { Pair(t.id, it.id, abs(it.first - t.first)) }
    }
    val out = HashMap<Long, Long>()
    val used = HashSet<Long>()
    for (p in found.sortedBy { it.apart }) {
      if (p.there in out || p.here in used) continue
      out[p.there] = p.here
      used.add(p.here)
    }
    return out
  }

  /**
   * Whether the backup knows better how a notification ended: it went on there after it had left the shade here (an
   * older backup, restored before this one, closed it), or only the backup saw how it left. One that shows here stays.
   */
  fun newer(here: State, there: State): Boolean {
    val gone = here.goneAt ?: return false
    val later = maxOf(there.last, there.goneAt ?: 0L) - maxOf(here.last, gone)
    if (here.goneBy != UNKNOWN) return later > MINUTE_MS
    return later > 0 || (there.goneAt != null && there.goneBy != UNKNOWN && there.goneAt >= here.last)
  }

  /**
   * Both histories in the order they happened, from the first version the backup adds; empty when it adds none
   * ([same]: what [sameRevs] found). The newest version is the one with the highest id everywhere in the app, so
   * versions here that come after an added one are saved again behind it.
   */
  fun joined(here: List<Rev>, there: List<Rev>, same: Map<Long, Long>): List<Step> {
    val missing = there.filter { it.id !in same }
    if (missing.isEmpty()) return emptyList()
    val out = ArrayList<Step>(here.size + missing.size)
    var h = 0
    for (m in missing) {
      while (h < here.size && here[h].first <= m.first) out.add(Step(here[h++], false))
      out.add(Step(m, true))
    }
    while (h < here.size) out.add(Step(here[h++], false))
    return out.dropWhile { !it.fromBackup }
  }
}
