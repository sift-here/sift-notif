package link.vjlabs.sift.notif

import android.app.ActivityOptions
import android.app.Notification
import link.vjlabs.sift.notif.LiveNotif.ActionFacts
import link.vjlabs.sift.notif.LiveNotif.Button
import link.vjlabs.sift.notif.LiveNotif.RowRef
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The match guard, the button list and the send options. Synthetic rows only. */
class LiveNotifTest {

  private fun row(
    id: Long, key: String = "k1", showing: Boolean = true, pkg: String = "com.example.mail",
    chat: Boolean = false, conv: String = "",
  ) = RowRef(id, key, showing, pkg, chat, conv)

  @Test
  fun `a showing notification is live as itself`() {
    val r = row(5)
    assertEquals(r, LiveNotif.liveRow(r, listOf(r)))
  }

  @Test
  fun `a row that left is not live`() {
    val r = row(5, showing = false)
    assertNull(LiveNotif.liveRow(r, emptyList()))
  }

  @Test
  fun `a reused key never lends another row's buttons`() {
    // Row 5 is marked showing but a newer row 9 holds the same key now.
    val old = row(5)
    val newer = row(9)
    assertNull(LiveNotif.liveRow(old, listOf(old, newer)))
    assertEquals(newer, LiveNotif.liveRow(newer, listOf(old, newer)))
  }

  @Test
  fun `an older row of a chat finds the conversation's live row`() {
    val old = row(3, key = "chat-a", showing = false, pkg = "com.example.chat", chat = true, conv = "Ravi")
    val live = row(8, key = "chat-a2", pkg = "com.example.chat", chat = true, conv = "Ravi")
    val other = row(9, key = "chat-b", pkg = "com.example.chat", chat = true, conv = "Meera")
    assertEquals(live, LiveNotif.liveRow(old, listOf(live, other)))
  }

  @Test
  fun `a chat with no showing row of its conversation is not live`() {
    val old = row(3, key = "chat-a", showing = false, pkg = "com.example.chat", chat = true, conv = "Ravi")
    val other = row(9, key = "chat-b", pkg = "com.example.chat", chat = true, conv = "Meera")
    assertNull(LiveNotif.liveRow(old, listOf(other)))
  }

  @Test
  fun `a chat row whose key a newer row holds is not used`() {
    val old = row(3, key = "chat-a", showing = false, pkg = "com.example.chat", chat = true, conv = "Ravi")
    val ravi = row(8, key = "shared", pkg = "com.example.chat", chat = true, conv = "Ravi")
    val newer = row(9, key = "shared", pkg = "com.example.chat", chat = true, conv = "Meera")
    assertNull(LiveNotif.liveRow(old, listOf(ravi, newer)))
  }

  @Test
  fun `a chat without a conversation key is matched by its key`() {
    val r = row(4, pkg = "com.example.chat", chat = true, conv = "")
    assertEquals(r, LiveNotif.liveRow(r, listOf(r)))
  }

  private fun act(
    title: String? = "Archive", hasIntent: Boolean = true, freeForm: Boolean = false,
    immutable: Boolean? = false, contextual: Boolean = false,
  ) = ActionFacts(title, hasIntent, freeForm, immutable, contextual)

  @Test
  fun `buttons keep the app's order and position`() {
    val got = LiveNotif.buttons(listOf(act("Archive"), act("Reply", freeForm = true, immutable = false)))
    assertEquals(listOf(Button(0, "Archive", false), Button(1, "Reply", true)), got)
  }

  @Test
  fun `a button without a handle or a title is skipped`() {
    val got = LiveNotif.buttons(listOf(act(hasIntent = false), act(title = " "), act("Mark as read")))
    assertEquals(listOf(Button(2, "Mark as read", false)), got)
  }

  @Test
  fun `an immutable reply on Android 12 and later is left out`() {
    val got = LiveNotif.buttons(listOf(act("Reply", freeForm = true, immutable = true), act("Mute")))
    assertEquals(listOf(Button(1, "Mute", false)), got)
  }

  @Test
  fun `a reply below Android 12 is kept (can't tell)`() {
    val got = LiveNotif.buttons(listOf(act("Reply", freeForm = true, immutable = null)))
    assertEquals(listOf(Button(0, "Reply", true)), got)
  }

  @Test
  fun `only the shade's three, contextual ones apart`() {
    val got = LiveNotif.buttons(
      listOf(act("Smart", contextual = true), act("A"), act("B"), act("C"), act("D")),
    )
    assertEquals(listOf("A", "B", "C"), got.map { it.title })
    assertEquals(listOf(1, 2, 3), got.map { it.position })
  }

  @Test
  fun `a dropped button among the three does not pull in a fourth`() {
    val got = LiveNotif.buttons(listOf(act("A"), act(hasIntent = false), act("C"), act("D")))
    assertEquals(listOf("A", "C"), got.map { it.title })
  }

  @Test
  fun `start mode per Android version`() {
    assertNull(LiveNotif.startMode(33))
    @Suppress("DEPRECATION")
    assertEquals(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED, LiveNotif.startMode(34))
    @Suppress("DEPRECATION")
    assertEquals(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED, LiveNotif.startMode(35))
    assertEquals(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOW_IF_VISIBLE, LiveNotif.startMode(36))
  }

  @Test
  fun `clears on a tap like the shade`() {
    assertTrue(LiveNotif.clearsOnTap(Notification.FLAG_AUTO_CANCEL))
    assertFalse(LiveNotif.clearsOnTap(0))
    assertFalse(LiveNotif.clearsOnTap(Notification.FLAG_AUTO_CANCEL or Notification.FLAG_FOREGROUND_SERVICE))
    // The shade keeps a bubble; a listener can't clear an ongoing or no-clear one.
    assertFalse(LiveNotif.clearsOnTap(Notification.FLAG_AUTO_CANCEL or Notification.FLAG_BUBBLE))
    assertFalse(LiveNotif.clearsOnTap(Notification.FLAG_AUTO_CANCEL or Notification.FLAG_ONGOING_EVENT))
    assertFalse(LiveNotif.clearsOnTap(Notification.FLAG_AUTO_CANCEL or Notification.FLAG_NO_CLEAR))
  }

  @Test
  fun `an opened key is taken once, within a minute`() {
    assertFalse(LiveNotif.takeOpened("never", 1_000))
    LiveNotif.markOpened("k", 1_000)
    assertTrue(LiveNotif.takeOpened("k", 2_000))
    assertFalse(LiveNotif.takeOpened("k", 2_001))
    LiveNotif.markOpened("late", 0)
    assertFalse(LiveNotif.takeOpened("late", 61_000))
  }

  @Test
  fun `only one you opened, and Sift didn't hold, left because you tapped it`() {
    val cancel = android.service.notification.NotificationListenerService.REASON_LISTENER_CANCEL
    assertEquals(NotifDb.OPENED_IN_SIFT, NotifDb.leftBy(cancel, held = false, openedInSift = true))
    // The app posts again under the same key right after, and Sift Notif holds that one.
    assertEquals("sift", NotifDb.leftBy(cancel, held = true, openedInSift = true))
    assertEquals("sift", NotifDb.leftBy(cancel, held = true, openedInSift = false))
    // A held child that goes with its summary is Sift Notif's doing; any other one is yours.
    val withSummary = android.service.notification.NotificationListenerService.REASON_GROUP_SUMMARY_CANCELED
    assertEquals("sift", NotifDb.leftBy(withSummary, held = true, openedInSift = false))
    assertEquals("you", NotifDb.leftBy(withSummary, held = false, openedInSift = false))
    // The app cleared it itself: the app's doing, opened or not.
    val byApp = android.service.notification.NotificationListenerService.REASON_APP_CANCEL
    assertEquals("app", NotifDb.leftBy(byApp, held = false, openedInSift = true))
  }
}
