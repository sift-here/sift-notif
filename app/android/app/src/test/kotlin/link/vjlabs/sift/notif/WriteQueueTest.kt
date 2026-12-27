package link.vjlabs.sift.notif

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** A notification leaves the shade only when its record is on disk, whatever goes wrong while saving. */
class WriteQueueTest {
  private class Full : RuntimeException()

  /** The record: a batch lands in [disk] only when it commits. */
  private class Store {
    val disk = ArrayList<String>()
    var opens = true
    var commits = true
    val queue = WriteQueue<MutableList<String>>(
      transaction = { body ->
        check(opens) { "can't open" }
        val batch = ArrayList<String>()
        body(batch)
        check(commits) { "can't commit" }
        disk.addAll(batch)
      },
      endsBatch = { it is Full }, warn = { _, _ -> },
    )
  }

  private val said = ArrayList<String>()

  /** As the listener asks for it: [inShade] false when the half-second fallback already took it away. */
  private fun Store.hold(name: String, inShade: Boolean = true, op: (MutableList<String>) -> Unit = { it.add(name) }) =
    queue.add(op, saved = { said.add("$name gone from the shade") }, failed = { said.add("$name failed"); inShade })

  @Test fun savedFirstThenGone() {
    val s = Store()
    s.queue.add({ it.add("before") })
    s.hold("a") // an earlier drain may take it: it is told just the same
    assertTrue(s.queue.drain())
    assertEquals(listOf("before", "a"), s.disk)
    assertEquals(listOf("a gone from the shade"), said)
    assertTrue(s.queue.isEmpty)
    assertTrue(s.queue.drain())
    assertEquals(1, said.size)
  }

  @Test fun notSavedStaysInTheShadeAndIsNeverSavedLater() {
    for (broken in listOf<(Store) -> Unit>({ it.opens = false }, { it.commits = false })) {
      said.clear()
      val s = Store()
      broken(s)
      s.hold("a")
      assertFalse(s.queue.drain())
      assertEquals(listOf("a failed"), said)
      s.opens = true
      s.commits = true
      s.queue.drain()
      assertEquals(emptyList<String>(), s.disk)
      assertEquals(listOf("a failed"), said)
    }
  }

  @Test fun alreadyGoneFromTheShadeIsSavedAsSoonAsItCan() {
    for (broken in listOf<(Store) -> Unit>({ it.opens = false }, { it.commits = false })) {
      val s = Store()
      broken(s)
      s.hold("a", inShade = false)
      assertFalse(s.queue.drain())
      assertFalse(s.queue.isEmpty)
      s.opens = true
      s.commits = true
      assertTrue(s.queue.drain())
      assertEquals(listOf("a"), s.disk)
      assertTrue(s.queue.isEmpty)
    }
  }

  @Test fun aFullPhoneSavesNothingOfTheBatchAndTellsWhoeverStillWaits() {
    val s = Store()
    s.hold("a")
    s.queue.add({ throw Full() })
    s.hold("b")
    s.hold("c", inShade = false)
    s.queue.add({ it.add("d") })
    assertFalse(s.queue.drain())
    assertEquals(emptyList<String>(), s.disk)
    assertEquals(setOf("a failed", "b failed", "c failed"), said.toSet())
    assertTrue(s.queue.drain())
    // b was given up; c had left the shade already and kept its place; d never had its turn.
    assertEquals(listOf("c", "d"), s.disk)
  }

  @Test fun oneBadWriteLosesOnlyItself() {
    val s = Store()
    s.queue.add({ throw IllegalStateException() })
    s.hold("a", op = { throw IllegalStateException() })
    s.hold("b")
    assertTrue(s.queue.drain())
    assertEquals(listOf("b"), s.disk)
    assertEquals(setOf("a failed", "b gone from the shade"), said.toSet())
  }

  @Test fun aWriteThatAlwaysFailsIsLetGo() {
    val s = Store()
    var tries = 0
    s.hold("a", inShade = false, op = { tries++; throw IllegalStateException() })
    repeat(100) { s.queue.drain() }
    assertEquals(1 + WriteQueue.MAX_TRIES, tries) // once in its batch, then on its own
    assertTrue(s.queue.isEmpty)
  }

  /** A toy record, rows by key, for what a late write must not do. [room]: a batch with more new text doesn't fit. */
  private class Rec {
    data class Row(val key: String, var text: String, var decision: String, var gone: Boolean)

    var rows = ArrayList<Row>()
    var commits = true
    var room = Int.MAX_VALUE
    val q = WriteQueue<ArrayList<Row>>(
      transaction = { body ->
        val batch = ArrayList(rows.map { it.copy() })
        val before = batch.sumOf { it.text.length }
        body(batch)
        if (!commits || batch.sumOf { it.text.length } - before > room) throw Full()
        rows = batch
      },
      endsBatch = { it is Full }, warn = { _, _ -> },
    )

    fun record(key: String, text: String, decision: String): (ArrayList<Row>) -> Unit = { b ->
      val active = b.lastOrNull { it.key == key && !it.gone }
      if (active != null) { active.text = text; active.decision = decision } else b.add(Row(key, text, decision, false))
    }

    fun removed(key: String): (ArrayList<Row>) -> Unit = { b -> b.lastOrNull { it.key == key && !it.gone }?.gone = true }

    /** The fallback took it already. */
    fun held(key: String, text: String) =
      q.add(record(key, text, "held"), failed = { false }, late = { it.add(Row(key, text, "held", true)) })
  }

  private val late = Rec.Row("k", "offer A", "held", true)

  @Test fun aLateRowSaysItIsGoneWhereverItsRemovalWent() {
    val inTheBatch = Rec().apply { commits = false; held("k", "offer A"); q.add(removed("k")); q.drain(); commits = true }
    val behindIt = Rec().apply { held("k", "offer A"); q.add({ throw Full() }); q.add(removed("k")); q.drain() }
    val after = Rec().apply { commits = false; held("k", "offer A"); q.drain(); q.add(removed("k")); commits = true }
    for (r in listOf(inTheBatch, behindIt, after)) {
      r.q.drain()
      assertEquals(listOf(late), r.rows)
      assertTrue(r.q.isEmpty)
    }
  }

  @Test fun aLateRowLeavesANewerOneWithItsKeyAlone() {
    val r = Rec()
    r.held("k", "offer A")
    r.q.add({ throw Full() })
    r.q.add(r.removed("k"))
    r.q.add(r.record("k", "Rs 500 debited", "allowed"))
    r.q.drain()
    r.q.drain()
    assertEquals(setOf(Rec.Row("k", "Rs 500 debited", "allowed", false), late), r.rows.toSet())
  }

  @Test fun aPhoneThatStaysFullLosesNothingThatLeftTheShade() {
    val r = Rec()
    r.commits = false
    r.held("k", "offer A")
    repeat(10 * WriteQueue.MAX_TRIES) { r.q.add(r.record("n$it", "x", "allowed")); r.q.drain() }
    r.commits = true
    r.q.drain()
    assertEquals(listOf(late), r.rows)
  }

  @Test fun oneTooBigToFitDoesNotTakeTheOthersWithIt() {
    val r = Rec()
    r.room = 50
    r.held("big", "B".repeat(60))
    r.q.drain()
    r.held("small", "s")
    r.q.add({ throw Full() })
    r.q.drain()
    for (i in 1..30) { r.q.add(r.record("n$i", "x", "allowed")); assertTrue(r.q.drain()) }
    assertEquals(31, r.rows.size)
    assertFalse(r.q.isEmpty)
    r.room = Int.MAX_VALUE
    r.q.drain()
    assertEquals(32, r.rows.size)
    assertTrue(r.q.isEmpty)
  }

  @Test fun whatWaitsIsCapped() {
    val r = Rec()
    r.commits = false
    repeat(WriteQueue.MAX_WAITING + 5) { r.held("k$it", "x"); r.q.drain() }
    r.commits = true
    r.q.drain()
    assertEquals(WriteQueue.MAX_WAITING, r.rows.size)
    assertEquals("k5", r.rows.first().key)
  }

  @Test fun aCallerThatThrowsDoesNotStopTheOthers() {
    val s = Store()
    s.queue.add({ it.add("a") }, saved = { throw IllegalStateException() })
    s.hold("b")
    assertTrue(s.queue.drain())
    assertEquals(listOf("b gone from the shade"), said)
  }
}
