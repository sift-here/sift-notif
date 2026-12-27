package link.vjlabs.sift.notif

import org.junit.Assert.assertEquals
import org.junit.Test

/** What Sift Notif's own two notifications say. */
class WordsTest {
  @Test fun theDailyCheckCountsWhatItShows() {
    assertEquals("6 to look at today. Any that mattered?", DailyCheckNotifier.line(6))
    assertEquals("1 to look at today. Did it matter?", DailyCheckNotifier.line(1))
  }

  @Test fun thePermanentNotificationSaysWhatIsTrue() {
    assertEquals("23 kept quiet today", NotifKeeper.line(23, holdOffers = true))
    assertEquals("Nothing kept quiet today", NotifKeeper.line(0, holdOffers = true))
    assertEquals("Everything rings", NotifKeeper.line(0, holdOffers = false))
    // Turned off this afternoon: this morning's are still kept.
    assertEquals("4 kept quiet today", NotifKeeper.line(4, holdOffers = false))
  }
}
