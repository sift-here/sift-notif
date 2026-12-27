package link.vjlabs.sift.notif

import link.vjlabs.sift.classify.Classification
import link.vjlabs.sift.classify.NotifType
import link.vjlabs.sift.policy.Priority
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Synthetic notifications only. */
class NotifPolicyTest {

  private fun snap(
    pkg: String = "com.example.shop",
    key: String = "0|$pkg|1|null|10001",
    flags: Int = 0,
    clearable: Boolean = true,
    category: String? = null,
    template: String = "",
    progressMax: Int = 0,
    indeterminate: Boolean = false,
    chronometer: Boolean = false,
    title: String = "Sale",
    text: String = "50% off today",
    conversationTitle: String = "",
    shortcutId: String? = null,
    messages: List<ChatLine> = emptyList(),
  ) = NotifSnapshot(
    pkg = pkg, id = 1, tag = null, userId = 0, key = key, postTime = 1_000, whenTime = 1_000,
    channelId = "c", category = category, flags = flags, clearable = clearable, groupKey = null,
    shortcutId = shortcutId, template = template, progressMax = progressMax,
    progressIndeterminate = indeterminate, usesChronometer = chronometer, title = title, text = text,
    bigText = "", subText = "", summaryText = "", infoText = "", textLines = emptyList(),
    conversationTitle = conversationTitle, messages = messages, people = emptyList(), actions = emptyList(),
    importance = 3, rawExtras = "{}",
  )

  // ------------------------------------------------------------ classify

  @Test fun normalAndChat() {
    assertEquals(NotifKind.NORMAL, NotifPolicy.classify(snap()))
    assertEquals(NotifKind.CHAT, NotifPolicy.classify(snap(template = "MessagingStyle")))
    assertEquals(NotifKind.CHAT, NotifPolicy.classify(snap(messages = listOf(ChatLine("A", null, 1, "hi")))))
  }

  @Test fun liveKindsAreNeverHoldable() {
    val cases = mapOf(
      snap(flags = FLAG_PROMOTED_ONGOING) to NotifKind.LIVE_UPDATE,
      snap(flags = FLAG_GROUP_SUMMARY) to NotifKind.SUMMARY,
      snap(category = "call") to NotifKind.CALL,
      snap(template = "CallStyle") to NotifKind.CALL,
      snap(template = "MediaStyle") to NotifKind.MEDIA,
      snap(category = "transport") to NotifKind.MEDIA,
      snap(progressMax = 100) to NotifKind.PROGRESS,
      snap(indeterminate = true) to NotifKind.PROGRESS,
      snap(chronometer = true) to NotifKind.TIMER,
      snap(category = "navigation") to NotifKind.TIMER,
      snap(flags = FLAG_ONGOING_EVENT) to NotifKind.ONGOING,
      snap(flags = FLAG_FOREGROUND_SERVICE) to NotifKind.ONGOING,
      snap(flags = FLAG_NO_CLEAR) to NotifKind.ONGOING,
      snap(clearable = false) to NotifKind.ONGOING,
    )
    for ((s, kind) in cases) {
      assertEquals(kind, NotifPolicy.classify(s))
      assertFalse("$kind must not be holdable", NotifPolicy.holdable(kind))
    }
  }

  @Test fun ongoingChatIsStillLive() {
    // A foreground-service chat (e.g. an active call screen) is live, not a chat to hold.
    assertEquals(NotifKind.ONGOING, NotifPolicy.classify(snap(template = "MessagingStyle", flags = FLAG_ONGOING_EVENT)))
  }

  @Test fun whatIsRecorded() {
    assertTrue(NotifPolicy.recordable(NotifKind.NORMAL))
    assertTrue(NotifPolicy.recordable(NotifKind.CHAT))
    assertTrue(NotifPolicy.recordable(NotifKind.LIVE_UPDATE))
    for (k in listOf(NotifKind.SUMMARY, NotifKind.CALL, NotifKind.MEDIA, NotifKind.PROGRESS, NotifKind.TIMER, NotifKind.ONGOING)) {
      assertFalse(NotifPolicy.recordable(k))
    }
  }

  // ------------------------------------------------------------ decide

  @Test fun heldAppIsCancelledAllowedAppPasses() {
    val g = StormGuard()
    assertEquals(Action.CANCEL, NotifPolicy.decide(snap(), NotifKind.NORMAL, held = true, guard = g, now = 0).action)
    assertEquals(Action.ALLOW, NotifPolicy.decide(snap(), NotifKind.NORMAL, held = false, guard = g, now = 0).action)
  }

  @Test fun liveNotificationOfHeldAppIsLetThrough() {
    val d = NotifPolicy.decide(snap(progressMax = 100), NotifKind.PROGRESS, held = true, guard = StormGuard(), now = 0)
    assertEquals(Action.LET_THROUGH, d.action)
    assertEquals("live", d.label)
  }

  @Test fun anOrphanedSummaryGoesOthersStay() {
    val s = snap(flags = FLAG_GROUP_SUMMARY)
    assertEquals(Action.CANCEL, NotifPolicy.decide(s, NotifKind.SUMMARY, held = true, guard = StormGuard(), now = 0).action)
    assertEquals(Action.LET_THROUGH, NotifPolicy.decide(s, NotifKind.SUMMARY, held = false, guard = StormGuard(), now = 0).action)
    assertFalse(NotifPolicy.recordable(NotifKind.SUMMARY))
  }

  // ------------------------------------------------------------ Sift Notif holds offers

  private fun cls(type: NotifType, by: String) = Classification(type, by, if (by == "t1") 1.0 else null)

  @Test fun onlyARulesOfferIsHeld() {
    val s = snap()
    assertTrue(NotifPolicy.holdsOffer(NotifKind.NORMAL, s, cls(NotifType.PROMO, "rule:promo")))
    assertTrue(NotifPolicy.holdsOffer(NotifKind.CHAT, s, cls(NotifType.PROMO, "rule:promo_chat")))
    // The model's Offer stays "would hold".
    assertFalse(NotifPolicy.holdsOffer(NotifKind.NORMAL, s, cls(NotifType.PROMO, "t1")))
    assertFalse(NotifPolicy.holdsOffer(NotifKind.NORMAL, s, cls(NotifType.PROMO, "none")))
    assertFalse(NotifPolicy.holdsOffer(NotifKind.NORMAL, s, null))
    for (t in NotifType.values().filter { it != NotifType.PROMO }) {
      assertFalse(t.name, NotifPolicy.holdsOffer(NotifKind.NORMAL, s, cls(t, "rule:x")))
    }
  }

  // A shop you let through from the Daily check keeps ringing; another shop's offer is still held.
  @Test fun aRingingShopsOfferIsNotHeldButAnotherShopsIs() {
    val offer = cls(NotifType.PROMO, "rule:promo")
    val ring = setOf("com.example.shop")
    assertFalse(NotifPolicy.holdsOffer(NotifKind.NORMAL, snap(), offer, ring))
    // Never a chat: an offer inside a messaging app stays held whatever was answered about the app.
    assertTrue(NotifPolicy.holdsOffer(NotifKind.CHAT, snap(), cls(NotifType.PROMO, "rule:promo_chat"), ring))
    assertTrue(NotifPolicy.holdsOffer(NotifKind.NORMAL, snap(pkg = "com.example.other"), offer, ring))
    assertTrue(NotifPolicy.holdsOffer(NotifKind.NORMAL, snap(), offer, emptySet()))
    assertTrue(NotifPolicy.holdsOffer(NotifKind.NORMAL, snap(), offer))
  }

  @Test fun theRulesNoiseAndMixedTextsAreNeverHeld() {
    // The Promo rule takes noise and wins over code / money / live / alert words.
    val offer = cls(NotifType.PROMO, "rule:promo")
    fun held(title: String, text: String) = NotifPolicy.holdsOffer(NotifKind.NORMAL, snap(title = title, text = text), offer)
    assertFalse(held("Your driver is running late", "Arriving in 5 min"))
    assertFalse(held("Don't miss your 3 pm meeting", "Starts in 10 minutes"))
    assertFalse(held("Rs 500 debited from a/c XX12", "Also: a pre-approved loan offer for you"))
    assertFalse(held("Payment failed", "Retry now for 10% cashback"))
    assertFalse(held("Use OTP 482913", "and get 20% off your order"))
    assertFalse(held("Recommended for you", "A new video from a channel"))
    assertTrue(held("Weekend sale", "Up to 50% off everything"))
    assertTrue(held("Supersale is live", "Shop now and save up to 60%"))
  }

  @Test fun liveKindsAndGroupChatsAreNeverHeld() {
    val offer = cls(NotifType.PROMO, "rule:promo")
    for (k in NotifKind.values().filter { it != NotifKind.NORMAL && it != NotifKind.CHAT }) {
      assertFalse(k.name, NotifPolicy.holdsOffer(k, snap(), offer))
    }
    assertFalse(NotifPolicy.holdsOffer(NotifKind.CHAT, snap().copy(isGroupConversation = true), offer))
    assertFalse(NotifPolicy.holdsOffer(NotifKind.CHAT, snap(conversationTitle = "#general"), offer))
  }

  // ------------------------------------------------------------ Offers and posts from Can-wait apps

  @Test fun aCanWaitAppsOffersAndPostsAreHeldWhoeverTypedThem() {
    val s = snap(title = "New for you", text = "Something you might like")
    for (by in listOf("rule:promo", "t1")) {
      assertTrue(by, NotifPolicy.holdsCanWait(NotifKind.NORMAL, s, cls(NotifType.PROMO, by), Priority.LATER))
      assertTrue(by, NotifPolicy.holdsCanWait(NotifKind.NORMAL, s, cls(NotifType.FEED, by), Priority.LATER))
    }
    // Not a sure offer, so that rule alone would let it ring.
    assertFalse(NotifPolicy.holdsOffer(NotifKind.NORMAL, s, cls(NotifType.PROMO, "rule:promo")))
    // Nothing recognised it (no model): it rings.
    for (t in listOf(NotifType.PROMO, NotifType.FEED)) {
      assertFalse(NotifPolicy.holdsCanWait(NotifKind.NORMAL, s, cls(t, "none"), Priority.LATER))
    }
  }

  // Settings says "Payments and OTP: Always ring", so also with offer words, from an app that can wait.
  @Test fun aCodeOrAPaymentRingsEvenFromACanWaitApp() {
    fun rings(type: NotifType, title: String, text: String, big: String = "") = !NotifPolicy.holdsCanWait(
      NotifKind.NORMAL, snap(title = title, text = text).copy(bigText = big), cls(type, "rule:x"), Priority.LATER,
    )
    assertTrue(rings(NotifType.PROMO, "Use OTP 482913", "and get 20% off your order"))
    assertTrue(rings(NotifType.PROMO, "Rs 500 debited", "Also: a loan offer for you"))
    assertTrue(rings(NotifType.PROMO, "Your order", "10% off next time", "Rs 500 paid by card"))
    assertTrue(rings(NotifType.FEED, "For you", "Your verification code is 482913"))
    assertTrue(rings(NotifType.FEED, "For you", "₹500 credited to your wallet"))
    assertTrue(rings(NotifType.FEED, "For you", "₹500 received from Asha"))
    assertTrue(rings(NotifType.FEED, "For you", "Payment received"))
    assertTrue(rings(NotifType.FEED, "For you", "Your sign-in code is 1234"))
    assertTrue(rings(NotifType.PROMO, "Payment failed", "Get 10% off when you try again"))
    // News that only sounds like an offer.
    assertTrue(rings(NotifType.PROMO, "Your driver is running late", "Tap for more information"))
    assertTrue(rings(NotifType.PROMO, "Backup failed", "Tap for more information"))
    assertFalse(rings(NotifType.PROMO, "Example app is running", "Tap for more information"))
    // A clear offer, with a word that payments and codes use too.
    for (t in listOf("One-time offer: 50% off today", "You have received a coupon: 30% off", "Sign in and get 20% off",
      "Pay with UPI and get cashback")) {
      assertFalse(t, rings(NotifType.PROMO, "Example Shop", t))
    }
    assertFalse(rings(NotifType.FEED, "For you", "He paid ₹200 crore for the flat"))
    // Only words, in a post.
    assertFalse(rings(NotifType.FEED, "For you", "How I paid off a loan"))
    assertFalse(rings(NotifType.FEED, "For you", "Sign in to see more"))
    assertFalse(rings(NotifType.PROMO, "Weekend sale", "Up to 50% off everything"))
  }

  @Test fun onlyCanWaitOnlyOffersAndPostsNeverAChat() {
    val s = snap()
    val promo = cls(NotifType.PROMO, "t1")
    for (p in listOf(Priority.NOW, Priority.NORMAL, null)) {
      assertFalse(p.toString(), NotifPolicy.holdsCanWait(NotifKind.NORMAL, s, promo, p))
    }
    for (t in NotifType.values().filter { it != NotifType.PROMO && it != NotifType.FEED }) {
      assertFalse(t.name, NotifPolicy.holdsCanWait(NotifKind.NORMAL, s, cls(t, "rule:x"), Priority.LATER))
    }
    for (k in NotifKind.values().filter { it != NotifKind.NORMAL }) {
      assertFalse(k.name, NotifPolicy.holdsCanWait(k, s, promo, Priority.LATER))
      assertFalse(k.name, NotifPolicy.holdsCanWait(k, s, cls(NotifType.FEED, "t1"), Priority.LATER))
    }
    assertFalse(NotifPolicy.holdsCanWait(NotifKind.NORMAL, s, null, Priority.LATER))
  }

  // A shop you let ring keeps ringing its offers; its posts still wait, another shop's offers too.
  @Test fun aRingingShopsOffersRingItsPostsWait() {
    val ring = setOf("com.example.shop")
    assertFalse(NotifPolicy.holdsCanWait(NotifKind.NORMAL, snap(), cls(NotifType.PROMO, "t1"), Priority.LATER, ring))
    assertTrue(NotifPolicy.holdsCanWait(NotifKind.NORMAL, snap(), cls(NotifType.FEED, "t1"), Priority.LATER, ring))
    assertTrue(
      NotifPolicy.holdsCanWait(
        NotifKind.NORMAL, snap(pkg = "com.example.other"), cls(NotifType.PROMO, "t1"), Priority.LATER, ring,
      ),
    )
  }

  @Test fun aSummaryGoesOnlyWhenNoChildOfItsGroupIsLeft() {
    val sum = NotifPolicy.Shown("s", "g", isSummary = true)
    val held = NotifPolicy.Shown("a", "g", isSummary = false)
    val other = NotifPolicy.Shown("b", "g", isSummary = false)
    val elsewhere = NotifPolicy.Shown("c", "h", isSummary = false)
    assertEquals(listOf("s"), NotifPolicy.orphanSummaries("g", listOf(sum, held, elsewhere), gone = "a"))
    assertEquals(emptyList<String>(), NotifPolicy.orphanSummaries("g", listOf(sum, held, other), gone = "a"))
    assertEquals(emptyList<String>(), NotifPolicy.orphanSummaries(null, listOf(sum), gone = "a"))
    assertEquals(listOf("s"), NotifPolicy.orphanSummaries("g", listOf(sum)))
  }

  @Test fun chatAppMissedCallIsRecorded() {
    assertEquals(NotifKind.NORMAL, NotifPolicy.classify(snap(category = "missed_call")))
  }

  // ------------------------------------------------------------ storm guard

  @Test fun threeCancelsThenSnoozeThenGiveUp() {
    val g = StormGuard(snoozeMs = 3_600_000)
    val s = snap()
    val actions = (0 until 4).map { NotifPolicy.decide(s, NotifKind.NORMAL, true, g, it * 1_000L).action }
    assertEquals(listOf(Action.CANCEL, Action.CANCEL, Action.CANCEL, Action.SNOOZE), actions)
    // Back while still snoozed → let through for good and flag the app.
    val back = NotifPolicy.decide(s, NotifKind.NORMAL, true, g, 10_000)
    assertEquals(Action.LET_THROUGH, back.action)
    assertEquals("cant_hold", back.label)
    assertTrue(back.markCantHold)
    assertEquals(Action.LET_THROUGH, NotifPolicy.decide(s, NotifKind.NORMAL, true, g, 20_000).action)
  }

  @Test fun cancelsSpreadOverMoreThanAMinuteNeverSnooze() {
    val g = StormGuard()
    val s = snap()
    for (i in 0 until 10) {
      assertEquals(Action.CANCEL, NotifPolicy.decide(s, NotifKind.NORMAL, true, g, i * 61_000L).action)
    }
  }

  @Test fun snoozeThatRunsOutStartsFresh() {
    val g = StormGuard(snoozeMs = 3_600_000)
    val s = snap()
    repeat(3) { NotifPolicy.decide(s, NotifKind.NORMAL, true, g, it.toLong()) }
    assertEquals(Action.SNOOZE, NotifPolicy.decide(s, NotifKind.NORMAL, true, g, 10).action)
    // Comes back when its hour is up: held again, not given up.
    assertEquals(Action.CANCEL, NotifPolicy.decide(s, NotifKind.NORMAL, true, g, 3_600_010).action)
  }

  @Test fun perAppCapLetsThroughWithoutGivingUp() {
    val g = StormGuard(perAppPerMinute = 20)
    for (i in 0 until 20) {
      val d = NotifPolicy.decide(snap(key = "k$i"), NotifKind.NORMAL, true, g, i.toLong())
      assertEquals(Action.CANCEL, d.action)
    }
    val over = NotifPolicy.decide(snap(key = "k20"), NotifKind.NORMAL, true, g, 100)
    assertEquals(Action.LET_THROUGH, over.action)
    assertFalse(over.markCantHold)
    // A minute later the app can be held again.
    assertEquals(Action.CANCEL, NotifPolicy.decide(snap(key = "k21"), NotifKind.NORMAL, true, g, 61_000).action)
  }

  @Test fun resetOfOneAppKeepsOthers() {
    val g = StormGuard(snoozeMs = 3_600_000)
    val a = snap(pkg = "a.app", key = "0|a.app|1|null|1")
    val b = snap(pkg = "b.app", key = "0|b.app|1|null|2")
    for (s in listOf(a, b)) {
      repeat(3) { NotifPolicy.decide(s, NotifKind.NORMAL, true, g, it.toLong()) }
      NotifPolicy.decide(s, NotifKind.NORMAL, true, g, 10) // snoozed
      NotifPolicy.decide(s, NotifKind.NORMAL, true, g, 20) // gave up
    }
    g.reset("a.app")
    assertEquals(Action.CANCEL, NotifPolicy.decide(a, NotifKind.NORMAL, true, g, 30).action)
    assertEquals(Action.LET_THROUGH, NotifPolicy.decide(b, NotifKind.NORMAL, true, g, 30).action)
  }

  @Test fun resetForgetsHistory() {
    val g = StormGuard()
    val s = snap()
    repeat(3) { NotifPolicy.decide(s, NotifKind.NORMAL, true, g, it.toLong()) }
    g.reset()
    assertEquals(Action.CANCEL, NotifPolicy.decide(s, NotifKind.NORMAL, true, g, 5).action)
  }

  // ------------------------------------------------------------ content hash

  @Test fun hashIgnoresTimeButNotText() {
    val a = snap()
    val b = a.copy(postTime = 99_999, whenTime = 99_999, key = "other")
    assertEquals(NotifPolicy.contentHash(a, NotifKind.NORMAL), NotifPolicy.contentHash(b, NotifKind.NORMAL))
    assertNotEquals(
      NotifPolicy.contentHash(a, NotifKind.NORMAL),
      NotifPolicy.contentHash(a.copy(text = "60% off today"), NotifKind.NORMAL),
    )
  }

  @Test fun hashDependsOnApp() {
    assertNotEquals(
      NotifPolicy.contentHash(snap(pkg = "a.b"), NotifKind.NORMAL),
      NotifPolicy.contentHash(snap(pkg = "c.d"), NotifKind.NORMAL),
    )
  }

  @Test fun growingChatKeepsOneIdentity() {
    val one = snap(template = "MessagingStyle", conversationTitle = "Family", text = "first",
      messages = listOf(ChatLine("A", null, 1, "first")))
    val two = one.copy(text = "second", messages = one.messages + ChatLine("B", null, 2, "second"))
    assertEquals(NotifPolicy.contentHash(one, NotifKind.CHAT), NotifPolicy.contentHash(two, NotifKind.CHAT))
    assertEquals("Family", NotifPolicy.conversationKey(two))
    assertEquals("sc1", NotifPolicy.conversationKey(two.copy(shortcutId = "sc1")))
  }

  // Sift SMS posts each SMS as a 1:1 chat (MessagingStyle, the sender as the title). Sift Notif sorts it like
  // any SMS app's: a saved person's offer words never get it held; a shop's sender ID keeps the offer rule; an
  // unsaved number pitching a price is held, as from WhatsApp (the price-pitch chat rule).
  @Test fun aSiftSmsChatIsSortedLikeAnySmsAppsChat() {
    val classifier = link.vjlabs.sift.classify.Classifier(null)
    fun held(title: String, text: String, saved: Boolean = true): Boolean {
      val s = snap(
        pkg = "here.sift.sms", template = "MessagingStyle", title = title, text = text,
        messages = listOf(ChatLine(title, "+910000000001", 1, text)),
      )
      val kind = NotifPolicy.classify(s)
      assertEquals(NotifKind.CHAT, kind)
      val c = classifier.classify(
        link.vjlabs.sift.classify.NotifInput(
          app = "Sift SMS", title = title, text = text, conversation = "", isChat = true, hour = 12,
          weekend = false, forYou = true, savedContact = saved,
        ),
      )
      return NotifPolicy.holdsOffer(kind, s, c)
    }
    assertFalse(held("Nila", "Is the sale still on?"))
    assertFalse(held("Ravi", "Flat 50% off at my shop this weekend"))
    assertFalse(held("+910000000002", "Is the sale still on?", saved = false))
    assertTrue(held("+910000000002", "Flat 50% off at my shop, just ₹499 this weekend", saved = false))
    assertTrue(held("AX-SHOPCO-P", "Weekend sale: up to 50% off everything"))
    assertFalse(held("AX-EXBANK-T", "Rs 500 debited from a/c XX12"))
  }

  // From every app, whatever its priority: these have offer words too.
  @Test fun aPaymentOrACodeWithAnOfferInItIsNotASureOffer() {
    for (t in listOf("₹500 sent to Asha. Cashback inside", "Refund of ₹500 processed. Check today's offers",
      "482913 is your confirmation code. Special offer inside", "Your login code is 482913. 20% off inside")) {
      assertFalse(t, link.vjlabs.sift.classify.Classifier.sureOffer("Example", t, ""))
    }
    assertTrue(link.vjlabs.sift.classify.Classifier.sureOffer("Example", "Flat 50% off this weekend", ""))
  }

  // All made up. Each has an offer in it, so the offer rule takes it.
  private val paymentsAndCodes = listOf(
    "Payment of ₹500 to Example Food was successful. You won ₹20 cashback",
    "Your payment of ₹2,500 is successful! Unlock offers", "Payment of ₹1,299 failed. Retry now and get 10% off",
    "Your payment to Asha was successful. Cashback inside", "Your payment could not be processed. Try again, 10% off",
    "₹450 spent on your card XX12. Convert to EMI, special offer", "Recharge of ₹299 is successful. You've won cashback",
    "₹500 added to your Example Pay balance. 10% cashback on your next order",
    "₹2,000 transferred to Asha successfully. Check your cashback", "₹899 refunded to your card. Get 20% off",
    "Rs 5,000 withdrawn from ATM. Loan offer inside", "Rs 1,200 deducted from your account. See today's offers",
    "AutoPay of ₹199 for Example Music was successful. Offers for you", "Rs.500 dr from A/c XX12 to Asha. Loan offer",
    "Money debited but order failed? Refund in 3 days. 10% off next order", "Asha requested ₹500 from you. Cashback inside",
    "₹199 will be debited on 5 Jan for Example Music. Offers inside",
    "482913 is your code. 20% off inside", "Use code 482913 to log in. 20% off inside",
    "Your authentication code is 482913. Flat 50% off", "482913 is your verification PIN. Flat 50% off",
    "Share PIN 4829 with your delivery partner. 20% off next order", "482-913 is your login code. Sale on",
    "OTPs sent to your phone: 482913. 20% off", "आपका कोड 482913 है. फ्लैट छूट",
    "Your payment has failed. Retry and get 10% off", "Your payment was not successful. 10% off if you try again",
    "You received money from Asha. Cashback inside", "Money sent to Asha. Cashback inside", "Asha sent you money. Offers inside",
    "₹899 charged to your card. Offers for you", "₹5,000 deposited. Loan offer inside", "Cash withdrawal of ₹5,000. Loan offer",
    "₹500 added to Example wallet. 10% cashback", "₹500 प्राप्त हुए. ऑफर", "₹500 काटे गए. ऑफर", "भुगतान विफल. ऑफर", "₹500 मिळाले. ऑफर",
    "पेमेंट यशस्वी. ऑफर", "₹500 mil gaye. Cashback inside", "Payment ho gaya. Cashback inside", "रु. 500 जमा हुए. ऑफर",
    "500 rupees received. Offers for you", "You've paid Asha. Cashback inside",
    "Your code to log in is 482913. 20% off", "Use 482913 to log in. 20% off", "Enter 482913 to verify. 20% off",
    "482913 आपका कोड है. ऑफर", "New sign-in from Chrome. Offers for you",
  )

  private fun quiet(text: String, title: String = "Example Shop", priority: Priority = Priority.LATER, big: String = "") =
    snap(title = title, text = text).copy(bigText = big).let { s ->
      val c = link.vjlabs.sift.classify.Classifier(null).classify(
        link.vjlabs.sift.classify.NotifInput(
          app = "Example", title = title, text = text, conversation = "", isChat = false, hour = 12, weekend = false, extra = big,
        ),
      )
      NotifPolicy.holdsOffer(NotifKind.NORMAL, s, c) || NotifPolicy.holdsCanWait(NotifKind.NORMAL, s, c, priority)
    }

  @Test fun everyWayToSayAPaymentOrACodeRings() {
    for (t in paymentsAndCodes) for (p in Priority.values()) assertFalse("$p: $t", quiet(t, priority = p))
  }

  @Test fun whatYourOrderRideOrBillDoesRingsWithAnOfferBehindIt() {
    for (t in listOf("Your order is out for delivery. 20% off your next order", "Your driver is arriving. Get 10% off your next ride",
      "Your order has been cancelled. Offers for you", "Your rider has arrived. 10% off next time", "Your account is suspended. Update KYC. Offers for you",
      "Credit card bill payment due tomorrow. Get cashback")) {
      for (p in Priority.values()) assertFalse("$p: $t", quiet(t, priority = p))
    }
  }

  @Test fun plainOffersStillWait() {
    for (t in listOf("Flat ₹75 off when you pay with UPI", "Get ₹100 cashback on your first UPI payment",
      "Get cashback of ₹100. Cashback will be credited in 7 days", "Use coupon code 5050 for 50% off", "Use code 2026 for 20% off",
      "Now delivering to pin code 110001! 50% off", "Flights from ₹1,999, easy refund. 20% off",
      "Payment pending: finish your booking and get 10% off", "New arrivals from ₹299. Flat 20% off",
      "Your ride is 50% off today", "Your cab is waiting at 20% off", "Sale arriving in 2 days! Up to 50% off",
      "Apply code 5050 at checkout. 50% off", "Post-paid from ₹399. Flat 10% off", "2027 is your year to learn to code. 50% off",
      "₹299 dress added to your cart. 10% off")) {
      assertTrue(t, quiet(t))
    }
    assertTrue(quiet("Sale ends today", big = "Cashback of ₹100 will be credited within 7 days. T&C apply"))
    // News in a post, not your money.
    for (t in listOf("He paid ₹200-crore for the flat", "कंपनी ने ₹200 करोड़ का भुगतान किया", "UPI payments above ₹2,000 to carry a fee?",
      "Transfer pending for 200 teachers")) {
      assertTrue(t, NotifPolicy.holdsCanWait(NotifKind.NORMAL, snap(title = "News", text = t), cls(NotifType.FEED, "t1"), Priority.LATER))
    }
  }

  // Sift Notif ignores only itself; Sift SMS is sorted like any SMS app.
  @Test fun siftIgnoresOnlyItself() {
    val own = "here.sift.notif"
    assertTrue(NotifPolicy.isSift(own, own))
    assertFalse(NotifPolicy.isSift("here.sift.sms", own))
    assertFalse(NotifPolicy.isSift("com.google.android.apps.messaging", own))
    assertFalse(NotifPolicy.isSift("here.sift.other", own))
  }
}
