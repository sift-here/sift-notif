package link.vjlabs.sift.notif

import link.vjlabs.sift.notif.Moves.Move
import link.vjlabs.sift.policy.Priority
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Which app Sift Notif moved to Can wait by itself. */
class MovesTest {
  private val app = "com.example.photos"

  @Test fun aGuessThatMovesAnAppIsNoted() {
    val m = Moves.afterGuess(emptyList(), mapOf(app to Priority.NORMAL), mapOf(app to Priority.LATER), 100)
    assertEquals(listOf(Move(app, 100)), m)
  }

  @Test fun aFirstGuessIsNotAMove() =
    assertEquals(emptyList<Move>(), Moves.afterGuess(emptyList(), emptyMap(), mapOf(app to Priority.LATER), 100))

  @Test fun stayingAtCanWaitIsNotAMove() = assertEquals(
    emptyList<Move>(),
    Moves.afterGuess(emptyList(), mapOf(app to Priority.LATER), mapOf(app to Priority.LATER), 100),
  )

  @Test fun movingBackBeforeYouSawItForgetsIt() = assertEquals(
    emptyList<Move>(),
    Moves.afterGuess(listOf(Move(app, 100)), mapOf(app to Priority.LATER), mapOf(app to Priority.NORMAL), 200),
  )

  @Test fun anAppIsToldAboutOnce() {
    val done = listOf(Move(app, 100, seen = 110, done = true))
    val back = Moves.afterGuess(done, mapOf(app to Priority.LATER), mapOf(app to Priority.NORMAL), 200)
    assertEquals(done, Moves.afterGuess(back, mapOf(app to Priority.NORMAL), mapOf(app to Priority.LATER), 300))
  }

  @Test fun anAppNotGuessedThisTimeKeepsItsNote() =
    assertEquals(listOf(Move(app, 100)), Moves.afterGuess(listOf(Move(app, 100)), emptyMap(), emptyMap(), 200))

  @Test fun itStaysForTheDayItWasSeen() {
    val seen = Moves.seen(listOf(Move(app, 100)), app, 500)
    assertEquals(500L, Moves.current(seen, dayStart = 400)?.seen)
    assertNull(Moves.current(seen, dayStart = 600))
    // Seen again the same day keeps the first time.
    assertEquals(seen, Moves.seen(seen, app, 550))
  }

  @Test fun theNewestNotDoneIsShown() {
    val moves = listOf(Move("a", 100), Move("b", 300), Move("c", 200))
    assertEquals("b", Moves.current(moves, 0)?.pkg)
    assertEquals("c", Moves.current(Moves.done(moves, listOf("b")), 0)?.pkg)
    assertNull(Moves.current(Moves.done(moves, listOf("a", "b", "c")), 0))
  }

  @Test fun itIsReadBackAsWritten() {
    val moves = listOf(Move("a", 100, 0, false), Move("b", 200, 300, true))
    assertEquals(moves, Moves.decode(Moves.encode(moves)))
    assertEquals(emptyList<Move>(), Moves.decode(null))
    assertEquals(emptyList<Move>(), Moves.decode("nonsense\n|1|2|3\na|x|0|0"))
  }
}
