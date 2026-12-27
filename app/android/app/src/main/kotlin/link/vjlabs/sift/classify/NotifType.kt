package link.vjlabs.sift.classify

/** What a notification is; [db] is the value stored on the revision. */
enum class NotifType(val db: String) {
  PERSON("person"),
  CODE("code"),
  MONEY("money"),
  LIVE("live"),
  NEEDS_YOU("needs_you"),
  UPDATE("update"),
  /** A post in a content app — might interest you, not urgent. */
  FEED("feed"),
  PROMO("promo"),
}
