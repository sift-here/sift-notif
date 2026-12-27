package link.vjlabs.sift.classify

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Made-up channel names and texts only. */
class NotifContextTest {

  @Test fun channelRoleAccount() {
    assertEquals(ChannelRole.ACCOUNT, channelRole("sec", "Security alerts"))
    assertEquals(ChannelRole.ACCOUNT, channelRole("login_codes", null))
    assertEquals(ChannelRole.ACCOUNT, channelRole(null, "Two-factor codes"))
    assertEquals(ChannelRole.ACCOUNT, channelRole("c1", "Payments"))
  }

  @Test fun channelRoleFeed() {
    assertEquals(ChannelRole.FEED, channelRole("rec", "Recommended for you"))
    assertEquals(ChannelRole.FEED, channelRole(null, "Trending"))
    assertEquals(ChannelRole.FEED, channelRole("x", "Community updates"))
  }

  @Test fun mailChannels() {
    // The channel shapes of two mail apps
    assertEquals(ChannelRole.MAIL, channelRole("mail_someone@example.com", "Mail"))
    assertEquals(ChannelRole.MAIL, channelRole("email_channel", "Emails"))
    assertEquals(ChannelRole.MAIL, channelRole("x", "Inbox"))
    // a security mail channel is still the account's
    assertEquals(ChannelRole.ACCOUNT, channelRole("x", "Security emails"))
  }

  @Test fun moreFeedChannels() {
    assertEquals(ChannelRole.FEED, channelRole("2", "Livestreams"))
    // a bill's "Subscriptions" channel is not a feed
    assertEquals(ChannelRole.OTHER, channelRole("1", "Subscriptions"))
    assertEquals(ChannelRole.FEED, channelRole("highlights", "Your top story of the day"))
    // a single subscription is a bill, not a feed
    assertEquals(ChannelRole.OTHER, channelRole("x", "Subscription renewal"))
  }

  @Test fun mentionsChannelsAreForYou() {
    assertTrue(channelForYou("x", "Messages and mentions"))
    assertTrue(channelForYou("direct_messages", null))
    assertTrue(channelForYou("x", "DMs"))
    assertFalse(channelForYou("group_chats", "Group notifications"))
    assertTrue(forYou("Group", "lunch?", isChat = true, isGroup = true, channelSaysYou = true))
  }

  @Test fun contentAppOnAPlainChannelWithoutTheModelIsFeed() {
    // rules-only (tests): Reddit's plain "Notifications" channel; on the phone the model reads it
    val r = rules.classify(input("Example", "A post you might find interesting", "social"))
    assertEquals(NotifType.FEED, r.type)
  }

  @Test fun channelIdsWithSeparators() {
    assertEquals(ChannelRole.FEED, channelRole("new_posts", null))
    assertEquals(ChannelRole.FEED, channelRole("breaking.news", null))
    assertEquals(ChannelRole.ACCOUNT, channelRole("sign_in_alerts", null))
    // "otp" inside a word is not a code channel
    assertEquals(ChannelRole.OTHER, channelRole("hotpicks", "Hot picks"))
  }

  @Test fun liveAndVideoChannelsAreNotFeeds() {
    // a delivery app's "Live order" channel carries "arriving" — never a feed
    assertEquals(ChannelRole.OTHER, channelRole("live_order", "Live order tracking"))
    assertEquals(ChannelRole.OTHER, channelRole("calls", "Video calls"))
  }

  @Test fun accountBeatsFeed() {
    assertEquals(ChannelRole.ACCOUNT, channelRole("x", "Account news"))
  }

  @Test fun channelRoleOther() {
    assertEquals(ChannelRole.OTHER, channelRole("misc", "General"))
    assertEquals(ChannelRole.OTHER, channelRole(null, null))
    // word boundary: "postal" is not "post"
    assertEquals(ChannelRole.OTHER, channelRole("x", "Postal tracking"))
  }

  @Test fun forYouChat() {
    assertTrue(forYou("A friend", "hi", isChat = true, isGroup = false))
    assertFalse(forYou("Group", "hi", isChat = true, isGroup = true))
    assertFalse(forYou("A post", "hello world", isChat = false, isGroup = false))
  }

  @Test fun forYouText() {
    assertTrue(forYou("Someone", "Someone mentioned you in a post", isChat = false, isGroup = false))
    assertTrue(forYou("Someone", "replied to your comment", isChat = false, isGroup = false))
    assertTrue(forYou("Shop", "Your order has shipped", isChat = false, isGroup = false))
    assertTrue(forYou("Group", "Sam tagged you", isChat = true, isGroup = true))
  }

  @Test fun androidCategories() {
    assertEquals("game", androidCategoryName(0))
    assertEquals("audio", androidCategoryName(1))
    assertEquals("video", androidCategoryName(2))
    assertEquals("image", androidCategoryName(3))
    assertEquals("social", androidCategoryName(4))
    assertEquals("news", androidCategoryName(5))
    assertEquals("maps", androidCategoryName(6))
    assertEquals("productivity", androidCategoryName(7))
    assertEquals("accessibility", androidCategoryName(8))
    assertNull(androidCategoryName(-1))
    assertNull(androidCategoryName(9))
  }

  @Test fun quietHoursWrap() {
    val from = 23 * 60
    val to = 7 * 60
    assertTrue(inQuietHours(23 * 60, from, to))
    assertTrue(inQuietHours(0, from, to))
    assertTrue(inQuietHours(6 * 60 + 59, from, to))
    assertFalse(inQuietHours(7 * 60, from, to))
    assertFalse(inQuietHours(12 * 60, from, to))
    assertFalse(inQuietHours(22 * 60 + 59, from, to))
  }

  @Test fun quietHoursSameDayAndOff() {
    assertTrue(inQuietHours(13 * 60, 12 * 60, 14 * 60))
    assertFalse(inQuietHours(14 * 60, 12 * 60, 14 * 60))
    assertFalse(inQuietHours(0, 480, 480))
    assertFalse(inQuietHours(480, 480, 480))
  }

  // ---- Feed gating in the classifier

  private val rules = Classifier(null)

  private fun input(
    title: String, text: String, category: String? = null, role: ChannelRole = ChannelRole.OTHER,
    isChat: Boolean = false, isGroup: Boolean = false,
  ) = NotifInput(
    app = "Example", title = title, text = text, conversation = "", isChat = isChat, hour = 10, weekend = false,
    appCategory = category, channelRole = role, isGroup = isGroup,
    forYou = forYou(title, text, isChat, isGroup),
  )

  @Test fun postAboutMoneyInContentAppIsFeed() {
    val r = rules.classify(input("Trending in r/example", "UPI outage today", category = "social"))
    assertEquals(NotifType.FEED, r.type)
    // Without the model it's "none", so a Re-run reads it once the model has loaded
    assertEquals("none", r.decidedBy)
    // on a feed-like channel it is a Feed outright
    assertEquals("rule:feed", rules.classify(input("Example", "UPI outage today", role = ChannelRole.FEED)).decidedBy)
  }

  @Test fun feedChannelInUncategorisedAppIsFeed() {
    val r = rules.classify(input("Example", "Payment of 5 coins debited", role = ChannelRole.FEED))
    assertEquals(NotifType.FEED, r.type)
  }

  @Test fun accountChannelCodeStaysCode() {
    val r = rules.classify(input("Example", "123456 is your verification code", "social", ChannelRole.ACCOUNT))
    assertEquals(NotifType.CODE, r.type)
  }

  @Test fun codeOnAPlainChannelInContentAppStaysCode() {
    // A social app's login code on its generic "Notifications" channel
    assertEquals(NotifType.CODE, rules.classify(input("Example", "123456 is your verification code", "social")).type)
    assertEquals(NotifType.CODE, rules.classify(input("Example", "New login attempt from a new device", "social")).type)
    // "sign in" alone in a post stays a post
    assertEquals(NotifType.FEED, rules.classify(input("Example", "Sign in to see what's trending", "social")).type)
  }

  @Test fun oneToOneChatInContentAppIsPerson() {
    val r = rules.classify(input("A friend", "see you at 5", "social", isChat = true))
    assertEquals(NotifType.PERSON, r.type)
  }

  @Test fun offerInContentAppIsPromo() {
    val r = rules.classify(input("Example", "50% off on Premium", "social"))
    assertEquals(NotifType.PROMO, r.type)
    assertEquals("rule:promo", r.decidedBy)
  }

  @Test fun groupChatInContentAppIsStillPerson() {
    // WhatsApp / Instagram call themselves "social": a group chat is never a post
    assertEquals(NotifType.PERSON, rules.classify(input("Group", "lunch?", "social", isChat = true, isGroup = true)).type)
    assertEquals(
      NotifType.PERSON,
      rules.classify(input("Group", "Sam mentioned you", "social", isChat = true, isGroup = true)).type,
    )
  }

  @Test fun nonContentAppUnchanged() {
    assertEquals(NotifType.MONEY, rules.classify(input("Bank", "Rs 10 debited via UPI", "productivity")).type)
    assertEquals(NotifType.MONEY, rules.classify(input("Bank", "Rs 10 debited via UPI")).type)
  }

  @Test fun liveUpdateBeatsContext() {
    val n = input("Ride", "arriving", "social").copy(isLiveUpdate = true)
    assertEquals(NotifType.LIVE, rules.classify(n).type)
  }
}
