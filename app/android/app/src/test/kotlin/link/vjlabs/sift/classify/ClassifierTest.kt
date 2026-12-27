package link.vjlabs.sift.classify

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Every string here is made up. */
class ClassifierTest {

  private val rulesOnly = Classifier(null)

  private fun input(
    title: String = "Hello",
    text: String = "Nothing special",
    conversation: String = "",
    isChat: Boolean = false,
    app: String = "Example App",
  ) = NotifInput(app, title, text, conversation, isChat, hour = 10, weekend = false)

  private fun decide(c: Classifier = rulesOnly, n: NotifInput) = c.classify(n)

  /** The words-only floor; sureOffer = offer words + this (made-up text). */
  @Test fun safeToHoldReadsTheWordsNotTheType() {
    assertEquals(true, Classifier.safeToHold("Your bonus is waiting", "Open the app to claim 500 coins", ""))
    assertEquals(true, Classifier.safeToHold("Big SALE", "Flat 40% off today", ""))
    assertEquals(false, Classifier.safeToHold("Paid", "Rs. 1,250.00 sent to Ravi via UPI", ""))
    assertEquals(false, Classifier.safeToHold("Your receipt", "Thanks for your order", "Amount paid Rs 499 debited from card"))
    assertEquals(false, Classifier.safeToHold("Login", "Your OTP is 482913", ""))
    assertEquals(false, Classifier.safeToHold("Ride", "Your driver is arriving now", ""))
    // sureOffer unchanged: needs offer words too, and the floor.
    assertEquals(false, Classifier.sureOffer("Your bonus is waiting", "Open the app to claim 500 coins", ""))
    assertEquals(true, Classifier.sureOffer("Big SALE", "Flat 40% off today", ""))
    assertEquals(false, Classifier.sureOffer("SALE", "40% off, Rs 500 debited from your account", ""))
  }

  @Test fun promoRule() {
    val r = decide(n = input(title = "Big SALE", text = "Flat 40% off today"))
    assertEquals(NotifType.PROMO, r.type)
    assertEquals("rule:promo", r.decidedBy)
    assertNull(r.confidence)
  }

  @Test fun codeRule() {
    val r = decide(n = input(text = "Your one-time code is 123456"))
    assertEquals(NotifType.CODE, r.type)
    assertEquals("rule:code", r.decidedBy)
    assertEquals(NotifType.CODE, decide(n = input(text = "New login on a device")).type)
  }

  @Test fun moneyRule() {
    val r = decide(n = input(text = "Rs 10 debited from your account via UPI"))
    assertEquals(NotifType.MONEY, r.type)
    assertEquals("rule:money", r.decidedBy)
  }

  @Test fun liveRule() {
    val r = decide(n = input(text = "Your driver is arriving"))
    assertEquals(NotifType.LIVE, r.type)
    assertEquals("rule:live", r.decidedBy)
  }

  @Test fun personRule() {
    val r = decide(n = input(title = "Sam", text = "see you at six", isChat = true, conversation = "Sam"))
    assertEquals(NotifType.PERSON, r.type)
    assertEquals("rule:person", r.decidedBy)
    // a "#channel" broadcast is not a person
    val ch = decide(n = input(text = "see you at six", isChat = true, conversation = "#general"))
    assertEquals("none", ch.decidedBy)
  }

  @Test fun priorityPromoBeatsCode() {
    val r = decide(n = input(text = "Your OTP is 123456. Special offer inside"))
    assertEquals(NotifType.PROMO, r.type)
  }

  @Test fun priorityCodeBeatsMoneyAndLive() {
    assertEquals(NotifType.CODE, decide(n = input(text = "OTP for transaction of Rs 5")).type)
    assertEquals(NotifType.MONEY, decide(n = input(text = "Payment of Rs 5 received, ride booked")).type)
  }

  // A chat runs only the code and amount rules; offer / live words in a chat are a person talking.
  private fun chat(text: String, conversation: String = "Sam", title: String = "Sam") =
    decide(n = input(title = title, text = text, isChat = true, conversation = conversation))

  @Test fun chatWordsAreAPersonNotPromoOrLive() {
    for (t in listOf("great deal tonight", "calling you in 5", "reminder: meeting", "ride is booked, reached home")) {
      val r = chat(t)
      assertEquals(t, NotifType.PERSON, r.type)
      assertEquals("rule:person", r.decidedBy)
    }
  }

  @Test fun smsFromASenderIdKeepsTheWordRules() {
    // SMS apps post business SMS as chats; a sender ID or short code is a bank or a shop
    assertEquals(NotifType.PROMO, chat("Flat 50% off on loans", conversation = "", title = "AX-EXMPBK").type)
    assertEquals(NotifType.LIVE, chat("Your parcel is out for delivery", conversation = "", title = "VM-SHOPIN-S").type)
    assertEquals(NotifType.MONEY, chat("A/c XX12 debited for 500.00", conversation = "JD-EXBANK", title = "JD-EXBANK").type)
    assertEquals(NotifType.CODE, chat("Your sign-in code is 1234", conversation = "", title = "56767").type)
    // a saved contact's name is still a person
    assertEquals(NotifType.PERSON, chat("great deal tonight", conversation = "", title = "Sam").type)
  }

  @Test fun chatWithACodeIsACode() {
    val r = chat("123456 is your OTP", conversation = "Some Bank")
    assertEquals(NotifType.CODE, r.type)
    assertEquals("rule:code", r.decidedBy)
  }

  @Test fun chatWithAnAmountIsMoney() {
    for (t in listOf("₹500 debited from your account", "Rs. 20 paid via UPI", "INR 5 credited", "refund of rs 40 sent")) {
      val r = chat(t, conversation = "Some Bank")
      assertEquals(t, NotifType.MONEY, r.type)
      assertEquals("rule:money", r.decidedBy)
    }
  }

  @Test fun chatNeedsBothTheAmountAndAPaymentWord() {
    assertEquals(NotifType.PERSON, chat("I paid him back").type)
    assertEquals(NotifType.PERSON, chat("meet at 5, ₹500 is fine").type)
    assertEquals(NotifType.PERSON, chat("bring rs five for the bus, I paid last time").type)
  }

  @Test fun chatAmountReadsTheExpandedTextToo() {
    val r = decide(
      n = input(text = "From your bank", isChat = true, conversation = "Bank").copy(extra = "₹10 debited by UPI"),
    )
    assertEquals(NotifType.MONEY, r.type)
  }

  @Test fun hashChannelKeepsTheOldPath() {
    // a broadcast channel is not a person; its words still count
    // "deal" alone is no longer an offer word; an offer phrase still is
    assertEquals(NotifType.PROMO, chat("Today's deal: 20% off everything", conversation = "#general").type)
    assertEquals(NotifType.CODE, chat("123456 is your OTP", conversation = "#general").type)
    assertEquals(NotifType.MONEY, chat("₹500 debited", conversation = "#general").type)
  }

  @Test fun versionIsExposed() {
    assertEquals("7", Classifier.VERSION)
  }

  @Test fun liveUpdateKindIsAlwaysLive() {
    val r = decide(n = input(text = "Flat 40% off").copy(isLiveUpdate = true))
    assertEquals(NotifType.LIVE, r.type)
    assertEquals("rule:live_update", r.decidedBy)
  }

  @Test fun rulesReadTheExpandedText() {
    val r = decide(n = input(text = "From your bank").copy(extra = "Rs 10 debited from account"))
    assertEquals(NotifType.MONEY, r.type)
  }

  @Test fun offerWordsInTheExpandedTextDontMakeAPromo() {
    val r = decide(n = input(text = "Rs 10 debited").copy(extra = "Rs 10 debited. Get 5% off with our offer"))
    assertEquals(NotifType.MONEY, r.type)
  }

  @Test fun noModelFallback() {
    val r = decide(n = input(text = "something plain"))
    assertEquals(NotifType.UPDATE, r.type)
    assertEquals("none", r.decidedBy)
    assertNull(r.confidence)
  }


  @Test fun failuresAndMoneyOwedNeedYou() {
    for (t in listOf(
      // ("We have not received payment" stays Money: "received" is a money word, and both come through.)
      "Backup failed", "This phone may be at risk", "Your loan payment is overdue",
      "Your plan has expired", "₹600.00 payment due on 5 Dec", "Severe heat warning for Thursday",
    )) {
      val r = decide(n = input(title = "Example", text = t))
      assertEquals(t, NotifType.NEEDS_YOU, r.type)
      assertEquals(t, "rule:alert", r.decidedBy)
    }
    // News about a heatwave isn't a warning.
    assertEquals("none", decide(n = input(text = "Why people can't sleep during a heatwave")).decidedBy)
  }

  @Test fun recordsAreUpdates() {
    for (t in listOf("Backup completed", "Your Example Store order receipt", "Monthly e-statement for your account", "Daily SMS balance left: 50")) {
      assertEquals(t, NotifType.UPDATE, decide(n = input(title = "Example", text = t)).type)
    }
    // Left to the model on purpose (people differ): downloads you started, the weather.
    assertEquals("none", decide(n = input(title = "file.pdf", text = "Download complete")).decidedBy)
    assertEquals("none", decide(n = input(title = "22° in Example Town", text = "Clear · See full forecast")).decidedBy)
  }

  @Test fun spentCountsOnlyNextToAnAmount() {
    assertEquals(NotifType.MONEY, decide(n = input(text = "Card ending 1234 spent Rs 450 at Example Shop")).type)
    assertEquals(NotifType.MONEY, decide(n = input(text = "₹450 spent on your card ending 1234")).type)
    assertEquals("none", decide(n = input(title = "Spent all weekend gaming?", text = "Treat yourself today")).decidedBy)
  }

  @Test fun liveAndMoneyWordsDeepInAMailDontCount() {
    val mail = NotifInput(
      "Example Mail", "Example Bank", "Monthly e-statement for your account", "", false, hour = 10, weekend = false,
      extra = "Dear customer, your statement is attached. Our staff is never calling you for your PIN.",
    )
    assertEquals(NotifType.UPDATE, decide(n = mail).type)
    // A receipt keeps its amount in the body, and stays a record.
    assertEquals(
      NotifType.UPDATE,
      decide(n = mail.copy(text = "Your order receipt", extra = "Thank you. You paid ₹100.00 for a subscription.")).type,
    )
    // A code is still found in the expanded text.
    assertEquals(NotifType.CODE, decide(n = mail.copy(extra = "Your OTP is 123456")).type)
  }

  @Test fun baitAndPricePitchesArePromos() {
    for (t in listOf(
      "Catch up on what you may have missed", "It's been a while", "It’s been a while", "Meal at just ₹199",
      // A no-break space: Android's \s matches it, the tests' Java doesn't, so the pattern names it.
      "Shoes @ ₹100 off", "Shoes @ ₹100 off", "Meal at just Rs. 199", "Shoes at just ₹999. Hurry, few left",
    )) {
      assertEquals(t, NotifType.PROMO, decide(n = input(title = "Example", text = t)).type)
    }
    // A shop's "Login Attempt" title with a price pitch is a promo, not a code.
    assertEquals(NotifType.PROMO, decide(n = input(title = "Login Attempt", text = "New in: Shoes @ ₹100 off")).type)
    // Crores and lakhs are news, not prices.
    assertEquals("none", decide(n = input(text = "A firm grew using just ₹25 crore")).decidedBy)
    assertEquals("none", decide(n = input(text = "We had only ₹9 cr in the bank")).decidedBy)
    // Backtracking into "Rs." used to dodge the crore check.
    assertEquals("none", decide(n = input(text = "A firm grew using just Rs. 25 crore")).decidedBy)
    // A balance, not a pitch: it's left to the model.
    assertEquals("none", decide(n = input(text = "Your wallet has only ₹45 left")).decidedBy)
  }

  @Test fun aMailFooterIsNotAPayment() {
    val promoMail = NotifInput(
      "Example Mail", "Example Shop", "New arrivals this week", "", false, hour = 10, weekend = false,
      extra = "Prices from ₹499. This email was sent to you because you signed up.",
    )
    assertEquals("none", decide(n = promoMail).decidedBy)
    // A real debit in the body still counts.
    assertEquals(NotifType.MONEY, decide(n = promoMail.copy(text = "From your bank", extra = "Rs 10 debited")).type)
  }

  @Test fun dueDateAloneAndDeclinedAreNotAlerts() {
    assertEquals("none", decide(n = input(text = "Add due date to your task")).decidedBy)
    assertEquals("none", decide(n = input(text = "Invitation declined: weekly sync")).decidedBy)
  }
}
