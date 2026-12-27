package link.vjlabs.sift.notif

import link.vjlabs.sift.notif.BackupMatch.Rev
import link.vjlabs.sift.notif.BackupMatch.Row
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** A backup's notifications against the ones here. Synthetic rows only. */
class BackupMatchTest {
  private val t = 1_790_000_000_000L
  private val minute = 60_000L
  private val hour = 60 * minute

  private fun rev(id: Long, hash: String, first: Long, last: Long = first, post: Long = first) =
    Rev(id, hash, first, last, post)

  private fun row(
    id: Long, vararg revs: Rev, pkg: String = "com.chat", key: String = "k$id", live: Boolean = false,
    first: Long = revs.minOf { it.first },
  ) = Row(id, pkg, key, first, live, revs.toList())

  private fun steps(here: List<Rev>, there: List<Rev>) =
    BackupMatch.joined(here, there, BackupMatch.sameRevs(here, there)).map { (if (it.fromBackup) "b" else "h") + it.rev.id }

  @Test fun theSameBackupTwiceAddsNothing() {
    val rows = listOf(row(1, rev(10, "a", t)), row(2, rev(11, "b", t + hour), rev(12, "c", t + 2 * hour)))
    assertEquals(mapOf(1L to 1L, 2L to 2L), BackupMatch.pairs(rows, rows))
    for (r in rows) assertTrue(steps(r.revs, r.revs).isEmpty())
  }

  @Test fun twoCopiesOfTheAppSavedItAMomentApart() {
    val here = listOf(row(7, rev(70, "a", t + 40)))
    val there = listOf(row(1, rev(10, "a", t)))
    assertEquals(mapOf(1L to 7L), BackupMatch.pairs(here, there))
  }

  @Test fun sameWordsADayLaterIsAnother() {
    val here = listOf(row(7, rev(70, "a", t + 24 * hour)))
    assertTrue(BackupMatch.pairs(here, listOf(row(1, rev(10, "a", t)))).isEmpty())
    // Less than a day after it was last seen: the same one.
    assertEquals(1, BackupMatch.pairs(here, listOf(row(1, rev(10, "a", t, last = t + hour)))).size)
  }

  @Test fun anotherAppWithTheSameWordsIsAnother() {
    val here = listOf(row(7, rev(70, "a", t), pkg = "com.other"))
    assertTrue(BackupMatch.pairs(here, listOf(row(1, rev(10, "a", t)))).isEmpty())
  }

  @Test fun repeatedWordsPairByTimeAndOnceEach() {
    val here = listOf(row(7, rev(70, "a", t + 5 * hour)))
    val there = listOf(row(1, rev(10, "a", t)), row(2, rev(11, "a", t + 5 * hour + 30)), row(3, rev(12, "a", t + 9 * hour)))
    assertEquals(mapOf(2L to 7L), BackupMatch.pairs(here, there))
  }

  @Test fun aLiveUpdateIsItsKeyAndItsBeginning() {
    val here = listOf(row(7, rev(70, "12 min", t + 50), key = "ride", live = true))
    val there = listOf(
      row(1, rev(10, "3 min", t, last = t + hour), key = "ride", live = true),
      row(2, rev(11, "9 min", t - 5 * hour), key = "ride", live = true),
    )
    assertEquals(mapOf(1L to 7L), BackupMatch.pairs(here, there))
  }

  @Test fun twoOrdersThatEndAlikeAreTwo() {
    val here = listOf(row(7, rev(70, "delivered", t + 5 * hour), key = "order2", live = true))
    val there = listOf(row(1, rev(10, "delivered", t), key = "order1", live = true))
    assertTrue(BackupMatch.pairs(here, there).isEmpty())
    // This phone started in the middle of the ride: the same key, another beginning.
    val ride = listOf(row(7, rev(70, "arrived", t + hour), key = "ride", live = true))
    assertEquals(
      mapOf(1L to 7L),
      BackupMatch.pairs(ride, listOf(row(1, rev(10, "arrived", t, last = t + hour), key = "ride", live = true))),
    )
    // Its key changed here since the first restore; it began at the same moment.
    assertEquals(
      mapOf(1L to 7L),
      BackupMatch.pairs(ride, listOf(row(1, rev(10, "arrived", t + hour), key = "old", live = true))),
    )
  }

  @Test fun aLaterBackupKnowsHowItEnded() {
    fun state(last: Long, goneAt: Long? = null, by: String? = null) = BackupMatch.State(last, goneAt, by)
    // Monday's restore closed it at Monday's time; Friday's says you opened it.
    val closed = state(t, t + hour, "unknown")
    assertTrue(BackupMatch.newer(closed, state(t, t + 5 * hour, "you")))
    // Or that it went on and shows still.
    assertTrue(BackupMatch.newer(closed, state(t + 2 * hour)))
    // Or that it left before anyone here looked.
    assertTrue(BackupMatch.newer(closed, state(t, t + minute, "you")))
    // The same file again brings nothing.
    assertEquals(false, BackupMatch.newer(closed, state(t)))
    assertEquals(false, BackupMatch.newer(closed, closed))
    assertEquals(false, BackupMatch.newer(state(t, t + 5 * hour, "you"), state(t, t + 5 * hour, "you")))
    // It shows here still, or this phone saw it leave a moment apart: what happened here counts.
    assertEquals(false, BackupMatch.newer(state(t), state(t, t + hour, "you")))
    assertEquals(false, BackupMatch.newer(state(t, t + 20, "you"), state(t, t + 60, "sift")))
    // An older backup never takes anything back.
    assertEquals(false, BackupMatch.newer(state(t, t + 5 * hour, "you"), closed))
  }

  @Test(timeout = 5_000) fun aBusyGroupIsQuick() {
    val here = List(20_000) { rev(1_000_000L + it, "chat", t + it * 2_000L) }
    val there = List(20_000) { rev(it.toLong(), "chat", t + it * 2_000L + 15) }
    val same = BackupMatch.sameRevs(here, there)
    assertEquals(20_000, same.size)
    assertTrue(same.all { (a, b) -> b == a + 1_000_000L })
  }

  @Test fun aChatThisPhoneSawTheEndOfGetsItsBeginning() {
    val here = listOf(rev(70, "c", t + 3 * hour), rev(71, "d", t + 4 * hour))
    val there = listOf(rev(10, "a", t), rev(11, "b", t + hour), rev(12, "c", t + 3 * hour - 20))
    assertEquals(listOf("b10", "b11", "h70", "h71"), steps(here, there))
  }

  @Test fun versionsAfterTheLastOneHereAreJustAdded() {
    val here = listOf(rev(70, "a", t))
    val there = listOf(rev(10, "a", t), rev(11, "b", t + hour), rev(12, "c", t + 2 * hour))
    assertEquals(listOf("b11", "b12"), steps(here, there))
  }

  @Test fun aVersionInTheMiddleMovesOnlyWhatFollows() {
    val here = listOf(rev(70, "a", t), rev(71, "c", t + 2 * hour))
    val there = listOf(rev(10, "a", t), rev(11, "b", t + hour), rev(12, "c", t + 2 * hour))
    assertEquals(listOf("b11", "h71"), steps(here, there))
  }

  @Test fun theSameWordsAgainLaterAreTheirOwnVersion() {
    val here = listOf(rev(70, "a", t + 2 * hour))
    assertTrue(BackupMatch.sameRevs(here, listOf(rev(10, "a", t))).isEmpty())
    assertEquals(mapOf(11L to 70L), BackupMatch.sameRevs(here, listOf(rev(11, "a", t + 2 * hour - 500))))
    // Seen late here (the app was off), but the same post.
    assertEquals(mapOf(10L to 70L), BackupMatch.sameRevs(listOf(rev(70, "a", t + hour, post = t)), listOf(rev(10, "a", t))))
  }

  @Test fun chatVersionsSecondsApartPairOneToOne() {
    // A chat's versions share their hash; this phone started between the first and the second.
    val here = listOf(rev(70, "chat", t + 1_970), rev(71, "chat", t + 58_670))
    val there = listOf(rev(10, "chat", t), rev(11, "chat", t + 2_250), rev(12, "chat", t + 58_680))
    assertEquals(mapOf(11L to 70L, 12L to 71L), BackupMatch.sameRevs(here, there))
    assertEquals(listOf("b10", "h70", "h71"), steps(here, there))
  }
}
