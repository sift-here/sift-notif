package link.vjlabs.sift.notif

import java.util.concurrent.ConcurrentLinkedQueue

/**
 * The writes waiting for the record, saved in one transaction a batch. It knows no Android type, so
 * what happens when saving fails can be tested. [add] from any thread, [drain] on the writer thread only.
 *
 * [transaction] opens one, runs what it is given and commits; it throws when any of that fails. [endsBatch]: an error
 * after which SQLite may have rolled the whole batch back by itself, so nothing in it counts as saved.
 */
class WriteQueue<W>(
  private val transaction: ((W) -> Unit) -> Unit,
  private val endsBatch: (Throwable) -> Boolean,
  private val warn: (String, Throwable) -> Unit,
) {
  private class Job<W>(val op: (W) -> Unit, val saved: (() -> Unit)?, val failed: (() -> Boolean)?, val late: (W) -> Unit) {
    var tries = 0
  }

  private val queue = ConcurrentLinkedQueue<Job<W>>()

  /**
   * Out of the shade and not saved yet. Each is tried in a transaction of its own after a good batch, so one that
   * doesn't fit can't take the new ones down with it. Writer thread only.
   */
  private val waiting = ArrayDeque<Job<W>>()
  val isEmpty: Boolean get() = queue.isEmpty() && waiting.isEmpty()

  /**
   * [saved] runs once [op] is on disk. [failed] runs when it could not be saved: true, the caller gives it up and it is
   * never saved later (the row would say something that didn't happen); false, it has to be saved, so [late] is tried
   * from then on. By then its removal and newer ones may be in the record already, so [late] must not touch their rows.
   */
  fun add(op: (W) -> Unit, saved: (() -> Unit)? = null, failed: (() -> Boolean)? = null, late: (W) -> Unit = op) {
    queue.add(Job(op, saved, failed, late))
  }

  /** Saves what waits. False when the batch could not be saved; what may still wait then: [isEmpty]. */
  fun drain(): Boolean {
    val ran = ArrayList<Job<W>>()
    val bad = ArrayList<Job<W>>()
    val ok = try {
      transaction { w ->
        while (true) {
          val job = queue.poll() ?: break
          try {
            job.op(w)
            ran.add(job)
          } catch (t: Throwable) {
            bad.add(job)
            if (endsBatch(t)) throw t
            // One bad notification must never lose the rest of the batch.
            warn("write failed", t)
          }
        }
      }
      true
    } catch (t: Throwable) {
      warn("batch failed", t)
      false
    }
    if (ok) {
      for (j in ran) safely { j.saved?.invoke() }
    } else {
      // What never got its turn is told now too: its caller must not act as if it were saved.
      for (j in queue.toList()) if (j.failed != null && givesUp(j)) queue.remove(j)
      bad.addAll(ran)
    }
    for (j in bad) if (j.failed != null && !givesUp(j)) {
      if (waiting.size >= MAX_WAITING) waiting.removeFirst()
      waiting.addLast(j)
    }
    if (ok) saveWaiting()
    return ok
  }

  private fun saveWaiting() {
    repeat(waiting.size) {
      val j = waiting.removeFirst()
      var itsOwn = false
      try {
        transaction { w -> try { j.late(w) } catch (t: Throwable) { itsOwn = !endsBatch(t); throw t } }
      } catch (t: Throwable) {
        warn("late write failed", t)
        // Only its own fault counts as a try. A full phone isn't: the rest wait too, and another one goes first next
        // time.
        if (!itsOwn || ++j.tries < MAX_TRIES) waiting.addLast(j)
        if (!itsOwn) return
      }
    }
  }

  private fun givesUp(j: Job<W>): Boolean {
    var gone = true
    safely { gone = j.failed!!.invoke() }
    return gone
  }

  private fun safely(f: () -> Unit) {
    try { f() } catch (t: Throwable) { warn("after failed", t) }
  }

  companion object {
    /** A write that keeps failing by itself is let go after this many. */
    const val MAX_TRIES = 20

    /** A phone can stay full for long: the oldest goes first. */
    const val MAX_WAITING = 500
  }
}
