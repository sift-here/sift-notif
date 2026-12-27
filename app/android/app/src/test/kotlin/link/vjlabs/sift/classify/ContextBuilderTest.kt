package link.vjlabs.sift.classify

import java.util.Calendar
import link.vjlabs.sift.policy.Priority
import link.vjlabs.sift.policy.WouldAction
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The one builder the listener and the re-run share. */
class ContextBuilderTest {

  private fun at(hour: Int): Long = Calendar.getInstance().apply {
    set(2026, Calendar.MARCH, 4, hour, 30, 0); set(Calendar.MILLISECOND, 0)
  }.timeInMillis

  private fun input(
    text: String = "see you at six",
    bigText: String = "",
    isChat: Boolean = true,
    isGroup: Boolean = false,
    priority: Priority = Priority.NORMAL,
    category: String? = null,
    hour: Int = 12,
    quietHour: Int = hour,
  ) = JudgeIn(
    label = "Example App", title = "Sam", text = text, bigText = bigText, conversation = "Sam",
    isChat = isChat, isLiveUpdate = false, channelId = "msgs", channelName = "Messages", isGroup = isGroup,
    androidCategory = category, priority = priority, at = at(hour), quietAt = at(quietHour),
    quietFrom = 23 * 60, quietTo = 7 * 60,
  )

  private val classifier = Classifier(null)

  private fun withChannel(i: JudgeIn, id: String, name: String, title: String = i.title, conversation: String = i.conversation) =
    JudgeIn(
      label = i.label, title = title, text = i.text, bigText = i.bigText, conversation = conversation,
      isChat = i.isChat, isLiveUpdate = false, channelId = id, channelName = name, isGroup = i.isGroup,
      androidCategory = i.androidCategory, priority = i.priority, at = i.at, quietAt = i.quietAt,
      quietFrom = i.quietFrom, quietTo = i.quietTo,
    )

  @Test fun aGroupThreadOnAMentionsChannelComesThrough() {
    // Slack files threads you're in under "Messages and mentions"
    val i = withChannel(
      input(text = "Sam: can you take a look?", isGroup = true, category = "productivity"),
      "mentions", "Messages and mentions", conversation = "Thread in #general",
    )
    val j = judge(classifier, i)
    assertEquals(NotifType.PERSON, j.cls?.type)
    assertEquals(WouldAction.THROUGH, j.would?.action)
  }

  @Test fun aGroupOnAPlainChannelStillWaits() {
    val j = judge(classifier, input(text = "lunch?", isGroup = true))
    assertEquals(WouldAction.LATER, j.would?.action)
  }

  @Test fun mailInAnAppThatCallsItselfSocialIsNotAFeed() {
    // Gmail declares Android category "social"
    val i = withChannel(
      input(text = "Your invoice for November is attached", isChat = false, category = "social"),
      "^nc_1_mail_someone@example.com", "Mail", title = "Example Billing",
    )
    val j = judge(classifier, i)
    assertEquals(NotifType.UPDATE, j.cls?.type) // rules-only here: the model reads it on the phone
    assertTrue(j.ctx!!.contains("\"ch\":\"mail\""))
  }

  @Test fun aChatIsAPersonAndWouldComeThrough() {
    val j = judge(classifier, input())
    assertEquals(NotifType.PERSON, j.cls?.type)
    assertEquals(WouldAction.THROUGH, j.would?.action)
    assertEquals("""{"p":"normal","ch":"other","fy":true,"q":false}""", j.ctx)
  }

  @Test fun quietHoursUseTheirOwnMoment() {
    val j = judge(classifier, input(hour = 12, quietHour = 23))
    assertEquals(WouldAction.LATER, j.would?.action)
    assertTrue(j.ctx!!.contains("\"q\":true"))
  }

  @Test fun aGroupThatDoesNotAddressYouWaits() {
    val j = judge(classifier, input(isGroup = true))
    assertEquals(WouldAction.LATER, j.would?.action)
    assertTrue(j.ctx!!.contains("\"fy\":false"))
  }

  @Test fun theCategoryIsInTheContext() {
    val j = judge(classifier, input(category = "social"))
    assertTrue(j.ctx!!.endsWith(",\"cat\":\"social\"}"))
  }

  @Test fun emptyTextFallsBackToTheBigText() {
    val j = judge(classifier, input(text = "", bigText = "123456 is your OTP"))
    assertEquals(NotifType.CODE, j.cls?.type)
    // the expanded text is only "extra" when there is a short text
    val k = judge(classifier, input(text = "From your bank", bigText = "₹10 debited by UPI"))
    assertEquals(NotifType.MONEY, k.cls?.type)
  }

  @Test fun groupFlagFromTheStoredExtras() {
    assertTrue(isGroupFromExtras("""{"android.title":"x","android.isGroupConversation":true}"""))
    assertTrue(isGroupFromExtras("""{"android.isGroupConversation": true}"""))
    assertFalse(isGroupFromExtras("""{"android.isGroupConversation":false}"""))
    assertFalse(isGroupFromExtras("""{"android.text":"android.isGroupConversation true"}"""))
    assertFalse(isGroupFromExtras("{}"))
  }

  // Made-up senders and prices.
  private fun chatFrom(text: String, saved: Boolean?, isGroup: Boolean = false) = JudgeIn(
    label = "Example Chat", title = "Example Store", text = text, bigText = "", conversation = "",
    isChat = true, isLiveUpdate = false, channelId = "msgs", channelName = "Messages", isGroup = isGroup,
    androidCategory = "social", priority = Priority.NORMAL, at = at(12), quietAt = at(12),
    quietFrom = 23 * 60, quietTo = 7 * 60, savedContact = saved,
  )

  @Test fun aBusinessPitchInAChatFromNoSavedContactIsHeld() {
    val pitch = "Insurance at just ₹300/month. Save up to 20% today"
    val j = judge(classifier, chatFrom(pitch, saved = false))
    assertEquals(NotifType.PROMO, j.cls?.type)
    assertEquals("rule:promo_chat", j.cls?.decidedBy)
    assertEquals(WouldAction.HOLD, j.would?.action)
    // A saved contact, an unknown sender (older records) and a group keep the person path.
    assertEquals(NotifType.PERSON, judge(classifier, chatFrom(pitch, saved = true)).cls?.type)
    assertEquals(NotifType.PERSON, judge(classifier, chatFrom(pitch, saved = null)).cls?.type)
    assertEquals(NotifType.PERSON, judge(classifier, chatFrom(pitch, saved = false, isGroup = true)).cls?.type)
    // No price pitch: a coworker's DM on an app that never links contacts stays a message.
    assertEquals(NotifType.PERSON, judge(classifier, chatFrom("the sale offer for the client is approved", false)).cls?.type)
    assertEquals(NotifType.PERSON, judge(classifier, chatFrom("got it for ₹1,299 yesterday", false)).cls?.type)
  }

  // A friend on an app that never links contacts looked like a business there.
  @Test fun onlyAppsThatLinkContactsCanSayUnsaved() {
    fun type(pkg: String, text: String) = judge(classifier, chatFrom(text, saved = savedContact(pkg) { false })).cls?.type
    for (t in listOf("Got the shoes for just ₹1,999!", "only ₹300 each, want one?", "They have 50% off at the mall, come?")) {
      for (p in listOf("org.telegram.messenger", "com.instagram.android", "com.Slack", "com.google.android.apps.messaging")) {
        assertEquals("$p: $t", NotifType.PERSON, type(p, t))
      }
      for (p in listOf("com.whatsapp", "com.whatsapp.w4b", "here.sift.sms")) {
        assertEquals("$p: $t", NotifType.PROMO, type(p, t))
      }
    }
    assertEquals(true, savedContact("com.whatsapp") { true })
    assertEquals(null, savedContact("com.Slack") { true })
    assertEquals(null, savedContact(null) { false })
  }

  // The page and the evening check say what the listener does.
  @Test fun whatRingsIsNotCalledKeptQuiet() {
    fun post(text: String, channel: String = "Recommendations") = judge(classifier, JudgeIn(
      label = "Example Social", title = "For you", text = text, bigText = "", conversation = "", isChat = false,
      isLiveUpdate = false, channelId = channel, channelName = channel, isGroup = false, androidCategory = "social",
      priority = Priority.LATER, at = at(12), quietAt = at(12), quietFrom = 23 * 60, quietTo = 7 * 60,
    ))
    assertEquals(WouldAction.HOLD, post("A new upload about rockets").would?.action)
    assertEquals(WouldAction.THROUGH, post("₹500 received from Asha").would?.action)
    val offer = post("₹500 received from Asha. 10% off your next order")
    assertEquals(NotifType.PROMO, offer.cls?.type)
    assertEquals(WouldAction.THROUGH, offer.would?.action)
    val late = judge(classifier, input(text = "Your driver is running late. Tap for more information", isChat = false))
    assertEquals(NotifType.PROMO, late.cls?.type)
    assertEquals(WouldAction.THROUGH, late.would?.action)
    val unknown = post("A new upload about rockets", "Notifications") // no model: nothing told what it is
    assertEquals("none", unknown.cls?.decidedBy)
    assertEquals(WouldAction.THROUGH, unknown.would?.action)
  }

  @Test fun savedContactFromTheStoredExtras() {
    // org.json writes "/" as "\/".
    assertTrue(savedContactFromExtras("""{"android.people.list":[{"uri":"content:\/\/com.android.contacts\/contacts\/lookup\/1"}]}"""))
    assertFalse(savedContactFromExtras("""{"android.people.list":[{"uri":"tel:+910000000000"}]}"""))
    assertFalse(savedContactFromExtras("""{"android.messagingUser":{"name":"You","uri":null}}"""))
  }

  @Test fun recommendationsAreHeldAndWhatNothingKnewRings() {
    fun post(channel: String, chosen: Boolean = false) = JudgeIn(
      label = "Example Video", title = "Example Creator", text = "A new upload about rockets", bigText = "",
      conversation = "", isChat = false, isLiveUpdate = false, channelId = channel, channelName = channel,
      isGroup = false, androidCategory = "video", priority = Priority.LATER, at = at(12), quietAt = at(12),
      quietFrom = 23 * 60, quietTo = 7 * 60, priorityChosen = chosen,
    )
    assertTrue(channelFollowed("subs", "Subscriptions"))
    assertTrue(channelFollowed("channels_you_follow", null))
    assertFalse(channelFollowed("recs", "Recommendations"))
    // No model: a rule knows a recommendations channel, nothing knows this one, so it rings, whoever chose Can wait.
    for (chosen in listOf(true, false)) {
      assertEquals(WouldAction.THROUGH, judge(classifier, post("Subscriptions", chosen)).would?.action)
    }
    assertEquals(WouldAction.HOLD, judge(classifier, post("Recommendations")).would?.action)
  }
}
