package link.vjlabs.sift.notif

import link.vjlabs.sift.policy.Priority

/**
 * Apps Sift Notif moved to Can wait by itself, so home can say so once, with an Undo. Pure; stored as one line an
 * app in `meta`. An app is told about once: guesses can swing, and a note a week about the same app is noise.
 */
object Moves {

  /** [seen]: when home first showed it (0: not yet). [done]: undone, read, or chosen by you since. */
  data class Move(val pkg: String, val at: Long, val seen: Long = 0, val done: Boolean = false)

  fun decode(s: String?): List<Move> = s.orEmpty().lines().mapNotNull { line ->
    val p = line.split('|')
    if (p.size != 4 || p[0].isEmpty()) return@mapNotNull null
    Move(p[0], p[1].toLongOrNull() ?: return@mapNotNull null, p[2].toLongOrNull() ?: 0, p[3] == "1")
  }

  fun encode(moves: List<Move>): String =
    moves.joinToString("\n") { "${it.pkg}|${it.at}|${it.seen}|${if (it.done) 1 else 0}" }

  /**
   * After a guess round: an app that went from Right away or Normal to Can wait is new here. A first guess isn't a
   * move, and one that came back before you saw it is forgotten. [after] holds only the guessed apps.
   */
  fun afterGuess(moves: List<Move>, before: Map<String, Priority>, after: Map<String, Priority>, now: Long): List<Move> {
    val kept = moves.filter { it.done || (after[it.pkg] ?: Priority.LATER) == Priority.LATER }
    val told = kept.map { it.pkg }.toSet()
    val fresh = after.filter { (pkg, p) ->
      p == Priority.LATER && pkg !in told && before[pkg].let { it == Priority.NOW || it == Priority.NORMAL }
    }
    return kept + fresh.keys.sorted().map { Move(it, now) }
  }

  /** The one to show: the newest not done; it stays for the day it was first seen. */
  fun current(moves: List<Move>, dayStart: Long): Move? =
    moves.filter { !it.done && (it.seen == 0L || it.seen >= dayStart) }.maxByOrNull { it.at }

  fun seen(moves: List<Move>, pkg: String, now: Long): List<Move> =
    moves.map { if (it.pkg == pkg && it.seen == 0L) it.copy(seen = now) else it }

  fun done(moves: List<Move>, pkgs: Collection<String>): List<Move> =
    moves.map { if (it.pkg in pkgs) it.copy(done = true) else it }
}
