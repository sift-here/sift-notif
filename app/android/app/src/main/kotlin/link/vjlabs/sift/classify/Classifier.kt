package link.vjlabs.sift.classify

import java.util.regex.Pattern

/** One notification as the classifier sees it; [isChat] is set by the caller (MessagingStyle / chat app). */
data class NotifInput(
  val app: String,
  val title: String,
  val text: String,
  val conversation: String,
  val isChat: Boolean,
  val hour: Int,
  val weekend: Boolean,
  /** Expanded text etc. — read by the rules only, not by the model (T1). */
  val extra: String = "",
  /** Android 16 Live Update (ride, delivery): always [NotifType.LIVE]. */
  val isLiveUpdate: Boolean = false,
  /** Android's app category name ("social", "news", ...), null when the app sets none. */
  val appCategory: String? = null,
  val channelRole: ChannelRole = ChannelRole.OTHER,
  /** A group conversation (not 1:1). */
  val isGroup: Boolean = false,
  /** Addressed to you: a 1:1 chat or text that says so ([forYou]). */
  val forYou: Boolean = false,
  /**
   * The chat links a saved contact (WhatsApp puts a contacts URI on people you saved). Null when unknown, as for
   * every app that isn't known to link them ([linksContacts]): most chat apps never do.
   */
  val savedContact: Boolean? = null,
)

/** [decidedBy] is a rule name ("rule:money"), "t1" or "none"; [confidence] is T1's margin, else null. */
data class Classification(val type: NotifType, val decidedBy: String, val confidence: Double?)

/** Rules first, then the letter-pattern model (T1). Pure Kotlin. */
class Classifier(private val t1: T1Model?) {

  fun classify(n: NotifInput): Classification {
    if (n.isLiveUpdate) return Classification(NotifType.LIVE, "rule:live_update", null)
    val short = n.title + "\n" + n.text
    val all = short + "\n" + n.extra
    // A chat is a person talking: only a business code or an amount in it counts. A friend's
    // "great deal tonight" or "calling you in 5" must never make it Promo or Live. "#channel" broadcasts
    // keep the old path, and so do SMS from a sender ID ("AX-HDFCBK") or a short code: SMS apps post those
    // as chats too, and they are banks and shops, not people.
    if (n.isChat && !n.conversation.startsWith("#") && !fromSenderId(n)) {
      if (CODE_STRONG.matcher(all).find()) return Classification(NotifType.CODE, "rule:code", null)
      if (AMOUNT.matcher(all).find() && AMOUNT_WORDS.matcher(all).find()) {
        return Classification(NotifType.MONEY, "rule:money", null)
      }
      // A business on WhatsApp ("Insurance at just ₹300/month") isn't a person talking. Only a 1:1
      // chat with no saved contact, in an app that links them, and only with an offer *and* a price: "the sale offer is
      // approved" must stay a message.
      if (n.savedContact == false && !n.isGroup && PRICE_PITCH.matcher(all).find()) {
        return Classification(NotifType.PROMO, "rule:promo_chat", null)
      }
      return Classification(NotifType.PERSON, "rule:person", null)
    }
    // A post is a post: its money / code / live words are about the post, not about you, unless the
    // text is addressed to you. Chats are never posts: WhatsApp and Instagram call themselves "social".
    val notYours = !n.forYou && !n.isChat
    // Only a feed-like channel ("Recommendations", "Subscriptions", "Highlights") makes it a Feed
    // outright. Android's category alone misled: Gmail calls itself "social", so every mail became Feed.
    if (notYours && n.channelRole == ChannelRole.FEED) {
      // A real login code from a social app often comes on a plain "Notifications" channel.
      if (CODE_STRONG.matcher(all).find()) return Classification(NotifType.CODE, "rule:code", null)
      return if (COMMERCIAL.matcher(short).find()) Classification(NotifType.PROMO, "rule:promo", null)
      else Classification(NotifType.FEED, "rule:feed", null)
    }
    // An app that calls itself social / news / video, on a plain channel (Reddit's "Notifications"):
    // its money / live words still don't count, but the model reads the content, so a reply or an alert that
    // needs you isn't flattened into Feed. Mail and account channels take the normal path.
    if (notYours && n.appCategory in CONTENT_CATEGORIES && n.channelRole == ChannelRole.OTHER) {
      if (CODE_STRONG.matcher(all).find()) return Classification(NotifType.CODE, "rule:code", null)
      if (COMMERCIAL.matcher(short).find()) return Classification(NotifType.PROMO, "rule:promo", null)
      // "none" while the model loads, so a later Re-run reads it: rows-only Feed would stick.
      val m = t1 ?: return Classification(NotifType.FEED, "none", null)
      val r = m.predict(n.app, n.title, n.text, n.hour, n.weekend)
      return Classification(if (r.cls == "important") NotifType.NEEDS_YOU else NotifType.FEED, "t1", r.margin)
    }
    for ((type, name, p) in RULES) {
      // Only a code is looked for in the expanded text. Promo reads the short text (long texts end in offer
      // words), and so do the others: a bank statement mail was "live" from a
      // "calling" in its footer.
      if (p.matcher(if (name == "rule:code") all else short).find()) return Classification(type, name, null)
      // A bank app may keep the amount for the expanded text ("From your bank" / "Rs 10 debited …"): there, money
      // needs an amount and a payment word together, as in a chat, so a lone "paid" in a newsletter doesn't count.
      // A receipt or statement mail always has an amount in its body: it stays a record (Status, below).
      // Strict words here: a mail footer's "this email was sent to you" isn't a payment.
      if (type == NotifType.MONEY && AMOUNT.matcher(all).find() && EXPANDED_MONEY_WORDS.matcher(all).find() &&
        !STATUS.matcher(short).find()
      ) {
        return Classification(type, name, null)
      }
    }
    val m = t1 ?: return Classification(NotifType.UPDATE, "none", null)
    val r = m.predict(n.app, n.title, n.text, n.hour, n.weekend)
    val type = when (r.cls) {
      "important" -> NotifType.NEEDS_YOU
      "later" -> NotifType.UPDATE
      else -> NotifType.PROMO
    }
    return Classification(type, "t1", r.margin)
  }

  companion object {
    /**
     * Stored on every result. Bump it whenever the rules or the model change, so Insights
     * can offer to re-run the older ones (a row without a stamp counts as "1").
     */
    const val VERSION = "6"

    // Android's regex rejects UNICODE_CHARACTER_CLASS; it is Unicode-aware already.
    private const val FLAGS = Pattern.CASE_INSENSITIVE or Pattern.UNICODE_CASE

    /**
     * An Offer Sift Notif may hold on its own — stricter than the Promo rule, which also takes noise ("is
     * running", "don't miss", bait) and comes first, so "Your driver is running late" or "₹500 debited … loan offer"
     * are Promo too. Here: offer words in the short text ([pitchedInChat]: the chat rule already found a price
     * pitch), and no code, money, live or alert words anywhere they are looked for.
     */
    fun sureOffer(title: String, text: String, extra: String, pitchedInChat: Boolean = false): Boolean {
      if (!pitchedInChat && !COMMERCIAL.matcher(title + "\n" + text).find()) return false
      return safeToHold(title, text, extra)
    }

    /**
     * Nothing in the words says it matters: no code, money, live or alert words where [sureOffer] looks for
     * them. Read from the text, whatever type the notification got, so a payment the model typed as an update or an
     * offer still isn't held. [sureOffer] = offer words + this.
     */
    fun safeToHold(title: String, text: String, extra: String): Boolean {
      if (codeOrMoney(title, text, extra)) return false
      val short = title + "\n" + text
      return !LIVE.matcher(short).find() && !ALERT.matcher(short).find()
    }

    /** A one-time code or money moving: this rings from every app, whatever the notification was taken for. */
    fun codeOrMoney(title: String, text: String, extra: String): Boolean {
      val short = title + "\n" + text
      val all = short + "\n" + extra
      return CODE.matcher(all).find() || MONEY.matcher(short).find() || PAYMENT.matcher(short).find() ||
        amountMoved(short, all, AMOUNT)
    }

    /**
     * The same for an app that can wait, where "one-time offer", "pay with UPI" and "how I paid off a loan" are only
     * words: a code by its unmistakable names, money by a payment that happened, or an amount and a payment word
     * together. In a [post], crores and lakhs are news ("he paid ₹200 crore").
     */
    fun codeOrPayment(title: String, text: String, extra: String, post: Boolean): Boolean {
      val short = title + "\n" + text
      val all = short + "\n" + extra
      return CODE_STRONG.matcher(all).find() || PAYMENT.matcher(short).find() ||
        amountMoved(short, all, if (post) AMOUNT_NOT_NEWS else AMOUNT)
    }

    /** "sent" and "received" count next to an amount, but not in the expanded text: mail footers use them. */
    private fun amountMoved(short: String, all: String, amount: Pattern): Boolean =
      (amount.matcher(short).find() && AMOUNT_WORDS.matcher(short).find()) ||
        (amount.matcher(all).find() && EXPANDED_MONEY_WORDS.matcher(all).find())

    /**
     * An Offer by the rule or the model that is really noise ("App is running") or news ("Your driver is running late",
     * "Backup failed"): true for the news, so that rings. With offer words in it, it is an offer.
     */
    fun newsNotOffer(title: String, text: String): Boolean {
      val short = title + "\n" + text
      return !COMMERCIAL.matcher(short).find() && (LIVE.matcher(short).find() || ALERT.matcher(short).find())
    }

    /** A payment or refund that happened, or didn't, with no amount beside it. */
    private val PAYMENT = Pattern.compile(
      "\\b(payment|refund|transaction|transfer) (is |was |has been )?" +
        "(received|successful|completed?|processed|initiated|failed|declined|unsuccessful|pending)\\b" +
        "|\\b(debited|credited) (to|from|in|into) (your|a/c|acct|account|wallet)\\b",
      FLAGS,
    )

    /** The unmistakable part of [CODE] (no "sign in": posts say "sign in to see more"): a code even in a post-heavy app. */
    private val CODE_STRONG = Pattern.compile(
      "\\b(otp|one[- ]time (password|code)|(verification|security|confirmation|log[- ]?in|sign[- ]?in) code|passcode" +
        "|login attempt|new login)\\b" +
        "|ओटीपी|सत्यापन कोड|पडताळणी कोड|वन टाइम पासवर्ड",
      FLAGS,
    )

    /** Indian SMS sender IDs ("AX-HDFCBK", "VM-AIRTEL-S") and short codes ("56767"): businesses, not people. */
    private val SENDER_ID = Regex("^([A-Z]{2}-[A-Z0-9]{3,}(-[A-Z])?|\\+?\\d{3,6})$")

    private fun fromSenderId(n: NotifInput): Boolean =
      SENDER_ID.matches(n.title.trim()) || SENDER_ID.matches(n.conversation.trim())

    // Shared phrase lists, declared before the patterns that use them.

    /** "deal" alone was a misfire ("big deal closed", "peace deal", "best deal on a phone?"): offer phrases only. */
    private const val DEAL_PHRASES = "\\bdeals\\b|today'?s deal|deal of the day|deal alert"

    /** "छूट" alone also means "released" ("हिरासत से छूटने"): offer phrases only. */
    private const val HINDI_OFFER = "भारी छूट|% ?छूट|छूट पाएं|तक की छूट|फ्लैट छूट|ऑफर|सवलत|सूट मिळवा"

    /**
     * Debit / credit with a verb ("₹500 डेबिट हुए", "डेबिट झाले"): a bare "क्रेडिट" is also a credit card or a credit
     * score; "जमा" only when it was credited, not "fees to deposit".
     */
    private const val HINDI_MONEY =
      "(डेबिट|क्रेडिट) (हुए|हुआ|हुई|किए|किया|की गई|झाले|झाला|झाली)|जमा (हुए|हुआ|हुई|हो गए|किए|झाले|झाली)|भुगतान (किया|हुआ|सफल)"

    /**
     * A price pitched as a bargain ("at just ₹499/month", "@ ₹99", "starting at Rs 99", "save up to 25%").
     * "for ₹1,299" alone is an order or a bill, so a bare price never counts. Crores and lakhs are news ("built
     * using just ₹25 crore"), not prices, and "only ₹45 left" is a balance: the digit is required right after the
     * currency, and the possessive `*+` stops the digits backing off to dodge those checks ("just Rs.
     * 25 crore" slipped through by backtracking into "rs."). [S] adds the no-break space: Android's `\s` matches it,
     * the Java the tests run on doesn't, so they would differ from the phone.
     */
    private const val S = "[\\s\\u00A0]"
    private const val PRICE_PHRASES =
      "\\b(just|only)$S?(₹|rs\\.?|inr)$S?\\d[\\d,.]*+" +
        // "only ₹45 left" / "₹45 balance" is a balance; "just ₹199. Hurry, few left" is still a pitch.
        "(?!$S?(cr|crores?|lakhs?|lacs?|bn|billion|million)\\b)(?!$S?(left|remaining)\\b)(?!.{0,20}\\bbalance\\b)" +
        "|@$S?(₹|rs\\.?)$S?\\d|\\bstarting (at|from) (₹|rs)" +
        "|\\bsave (up ?to )?\\d+$S?%|\\d+$S?% (off|cashback)"

    /** Apps fishing for a visit ("You may have missed updates", "It's been a while"): not news for you. */
    private const val BAIT_PHRASES =
      "missed notifications?|you may have missed|see what you missed|it['’]?s been a while|we miss you" +
        "|haven['’]?t (seen|heard from) you"

    private val PRICE_PITCH = Pattern.compile(PRICE_PHRASES, FLAGS)

    /** An amount ("₹500", "Rs. 20", "INR 5") and a payment word, both needed in a chat. */
    private val AMOUNT = Pattern.compile("(₹|\\brs\\.?|\\binr)\\s?\\d", FLAGS)
    private val AMOUNT_NOT_NEWS = Pattern.compile(
      "(₹|\\brs\\.?|\\binr)\\s?\\d[\\d,.]*+(?!$S?(cr|crores?|lakhs?|lacs?|bn|billion|million)\\b)", FLAGS,
    )
    private val AMOUNT_WORDS = Pattern.compile(
      "\\b(debited|credited|paid|received|sent|refund|txn|transaction|upi)\\b" +
        "|\\b(debit|credit)\\s+(hue|hua|hui|ho gaye|ho gaya|zale|zala|jhale|jhala)\\b" +
        "|$HINDI_MONEY",
      FLAGS,
    )

    /** Money words in a long expanded text: no "sent" / "received" / "refund", which mail footers use. */
    private val EXPANDED_MONEY_WORDS = Pattern.compile(
      "\\b(debited|credited|paid|txn|transaction|upi)\\b" +
        "|\\b(debit|credit)\\s+(hue|hua|hui|ho gaye|ho gaya|zale|zala|jhale|jhala)\\b" +
        "|$HINDI_MONEY",
      FLAGS,
    )

    /**
     * The commercial part of [PROMO]: what still counts as an offer inside a content app. Same offer phrases as
     * [PROMO] (a bare "deal" here kept "best deal on a phone?" and "peace deal" Promo).
     */
    private val COMMERCIAL = Pattern.compile(
      "(\\d+\\s?% off|flat\\s*(rs|₹)|cashback|\\bsale\\b|\\boffer|$DEAL_PHRASES|\\bcoupon|\\bdiscount|limited time" +
        "|$PRICE_PHRASES|$HINDI_OFFER)",
      FLAGS,
    )
    // Devanagari words (Hindi, Marathi) sit outside the \b groups, so they match the same way on
    // Android and in the tests, whatever each runtime counts as a word character.
    private val PROMO = Pattern.compile(
      "(\\d+\\s?% off|flat\\s*(rs|₹)|cashback|\\bsale\\b|\\boffer|$DEAL_PHRASES|\\bcoupon|\\bdiscount|limited time" +
        // A shop's "cart reminder" is a nudge to buy, not a reminder of yours.
        "|cart reminder|items? (waiting )?in your cart|left in your cart|your cart is waiting" +
        "|recommended|you might like|trending|new video|is live|just posted|watch now|don't miss" +
        "|running in the background|is running|tap for more information|caller id is active" +
        "|$PRICE_PHRASES|$BAIT_PHRASES|$HINDI_OFFER)",
      FLAGS,
    )
    private val CODE = Pattern.compile(
      "\\b(otp|one[- ]time|(verification|security|confirmation|log[- ]?in|sign[- ]?in) code|passcode|login attempt" +
        "|sign[- ]in|new login)\\b" +
        "|ओटीपी|सत्यापन कोड|पडताळणी कोड|वन टाइम पासवर्ड",
      FLAGS,
    )
    private val MONEY = Pattern.compile(
      "\\b(debited|credited|received|paid|payment of|txn|transaction|upi)\\b" +
        // "spent" only next to an amount ("spent Rs 450", "₹450 spent"): "spent all weekend gaming" isn't money.
        "|\\bspent\\s+(₹|rs\\.?|inr)|(₹|\\brs\\.?|\\binr)\\s?[\\d,.]+\\s+(was |has been )?spent\\b" +
        // Hinglish / Marathi in Latin letters: "debit hue hain", "debit zale aahet".
        "|\\b(debit|credit)\\s+(hue|hua|hui|ho gaye|ho gaya|zale|zala|jhale|jhala)\\b" +
        "|$HINDI_MONEY|निकासी",
      FLAGS,
    )
    private val LIVE = Pattern.compile(
      // "reached" only for an arrival: not "reached your data limit", "reached level 12", "has reached the limit".
      "\\b(arriving|out for delivery|delivered|your driver|captain|ride|pickup" +
        "|missed call|calling|incoming call|voicemail" +
        "|reminder|alarm|meeting|starts in|due today|due tomorrow" +
        "|order aaj aayega|delivery ke liye nikal\\w*)\\b" +
        "|\\bhas reached the\\b(?!\\s+(limit|max|maximum|end|\\d))" +
        "|reached (the |your )?(pickup|location|doorstep|destination|city|address|gate|home|building|stop)" +
        "|\\b(cab|auto|bus|driver|rider|partner|captain)\\s+(has\\s+)?reached\\b" +
        "|\\b(order|parcel|shipment)\\b.{0,40}\\breached\\b(?!.{0,20}\\blimit)" +
        "|डिलीवरी के लिए निकल|आज डिलीवर|डिलिव्हरीसाठी निघ",
      FLAGS,
    )

    /**
     * Something went wrong or is owed, which the model held as an offer ("Backup failed") or let wait.
     * After money and live, so a failed payment stays Money and a failed delivery stays Live.
     */
    private val ALERT = Pattern.compile(
      // Not "declined" (job replies, invites) or "due date" alone ("Add due date" in task mails).
      "\\b(failed|failure|unsuccessful|overdue|suspended|deactivated)\\b|\\bat risk\\b" +
        "|\\b(not|never) received (your |the )?payment|reported as (a )?default|\\baction required\\b" +
        "|\\b(has|have) expired\\b|\\bexpir(es|ing) (today|tomorrow)\\b|\\blow balance\\b" +
        "|\\b(payment|amount|total|minimum|min\\.?) due\\b|\\bdue (on|by)\\b" +
        // A warning itself, not news about one ("people can't sleep during the heatwave").
        "|\\bsevere (heat|weather|cold|rain|storm|thunderstorm)|weather (alert|warning)|cyclone (alert|warning)" +
        "|flood (alert|warning)|heat ?wave (alert|warning)",
      FLAGS,
    )

    /**
     * A record, not a request: an automatic job finished, a receipt or statement, a balance. The model read
     * these as offers or as "needs you". Last, so every rule above wins. Not here, because people differ:
     * downloads, the weather, what the phone itself is doing.
     */
    private val STATUS = Pattern.compile(
      "\\b(backup|sync|upload)( has| was)? (completed?|finished|successful|done)\\b" +
        "|\\breceipt\\b|\\bstatement\\b|\\binvoice\\b|\\bbalance left\\b",
      FLAGS,
    )

    private val RULES = listOf(
      Triple(NotifType.PROMO, "rule:promo", PROMO),
      Triple(NotifType.CODE, "rule:code", CODE),
      Triple(NotifType.MONEY, "rule:money", MONEY),
      Triple(NotifType.LIVE, "rule:live", LIVE),
      Triple(NotifType.NEEDS_YOU, "rule:alert", ALERT),
      Triple(NotifType.UPDATE, "rule:status", STATUS),
    )
  }
}
