package link.vjlabs.sift.notif

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import link.vjlabs.sift.classify.Classification
import link.vjlabs.sift.classify.Classifier
import link.vjlabs.sift.classify.NotifType
import link.vjlabs.sift.policy.Guess
import link.vjlabs.sift.policy.OPENED_FAST_MS
import link.vjlabs.sift.policy.Outcome
import link.vjlabs.sift.policy.Priority
import link.vjlabs.sift.policy.ShopOffers
import link.vjlabs.sift.policy.TypeMix
import link.vjlabs.sift.policy.Would
import link.vjlabs.sift.policy.outcome
import org.json.JSONArray
import java.io.File
import java.util.Calendar

/**
 * `notif.db` — the raw record. Kotlin owns it; Dart reads through
 * NotifHost. Raw rows are append-only except counts, last-seen and how a notification left.
 * Kept until the user clears it. AUTOINCREMENT ids never come back after a clear, so a
 * processor's "done up to id N" stays true.
 *
 * Writes come from the writer thread only (NotifCore); reads from NotifHost's task queue.
 */
class NotifDb(context: Context) : SQLiteOpenHelper(context, NAME, null, VERSION) {
  private val file: File = context.getDatabasePath(NAME)

  init {
    setWriteAheadLoggingEnabled(true)
  }

  override fun onCreate(db: SQLiteDatabase) {
    db.execSQL(
      """CREATE TABLE notifications (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        pkg TEXT NOT NULL, notif_id INTEGER NOT NULL, tag TEXT, user_id INTEGER NOT NULL,
        nkey TEXT NOT NULL, channel_id TEXT, channel_name TEXT, category TEXT, group_key TEXT,
        shortcut_id TEXT, kind TEXT NOT NULL, flags INTEGER NOT NULL,
        first_seen INTEGER NOT NULL, last_seen INTEGER NOT NULL,
        decision TEXT NOT NULL, seen INTEGER NOT NULL DEFAULT 1,
        removed_at INTEGER, removed_reason INTEGER, removed_by TEXT,
        check_answer TEXT, check_tag TEXT, check_at INTEGER)""",
    )
    db.execSQL("CREATE INDEX notifications_key ON notifications(nkey, removed_at)")
    db.execSQL("CREATE INDEX notifications_pkg_time ON notifications(pkg, last_seen)")
    db.execSQL("CREATE INDEX notifications_time ON notifications(last_seen)")

    db.execSQL(
      """CREATE TABLE revisions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        notification_id INTEGER NOT NULL, pkg TEXT NOT NULL, hash TEXT NOT NULL,
        title TEXT NOT NULL, text TEXT NOT NULL, big_text TEXT NOT NULL, sub_text TEXT NOT NULL,
        summary_text TEXT NOT NULL, info_text TEXT NOT NULL, text_lines TEXT NOT NULL,
        conversation_title TEXT NOT NULL, people TEXT NOT NULL, actions TEXT NOT NULL,
        template TEXT NOT NULL, importance INTEGER, when_ms INTEGER NOT NULL,
        post_time INTEGER NOT NULL, first_seen INTEGER NOT NULL, last_seen INTEGER NOT NULL,
        update_count INTEGER NOT NULL DEFAULT 1, raw_extras TEXT NOT NULL,
        type TEXT, decided_by TEXT, confidence REAL,
        would TEXT, would_why TEXT, ctx TEXT, cls_version TEXT)""",
    )
    db.execSQL("CREATE INDEX revisions_notification ON revisions(notification_id)")
    db.execSQL("CREATE INDEX revisions_pkg_hash ON revisions(pkg, hash, last_seen)")
    db.execSQL("CREATE INDEX revisions_first_seen ON revisions(first_seen)")
    db.execSQL(
      """CREATE TABLE messages (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        pkg TEXT NOT NULL, conv_key TEXT NOT NULL, sender TEXT NOT NULL, sender_key TEXT,
        time INTEGER NOT NULL, text TEXT NOT NULL, revision_id INTEGER NOT NULL,
        first_seen INTEGER NOT NULL,
        UNIQUE(pkg, conv_key, time, sender, text))""",
    )
    db.execSQL("CREATE INDEX messages_revision ON messages(revision_id)")
    db.execSQL(
      """CREATE TABLE events (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        at INTEGER NOT NULL, pkg TEXT NOT NULL, notification_id INTEGER, revision_id INTEGER,
        kind TEXT NOT NULL, reason INTEGER, decision TEXT)""",
    )
    db.execSQL("CREATE INDEX events_at ON events(at)")
    db.execSQL(
      """CREATE TABLE apps (
        pkg TEXT PRIMARY KEY, label TEXT NOT NULL,
        first_seen INTEGER NOT NULL, last_seen INTEGER NOT NULL,
        total INTEGER NOT NULL DEFAULT 0, held INTEGER NOT NULL DEFAULT 0,
        cant_hold INTEGER NOT NULL DEFAULT 0,
        flood_day TEXT, flood_count INTEGER NOT NULL DEFAULT 0,
        flooding INTEGER NOT NULL DEFAULT 0,
        priority TEXT, priority_by TEXT, priority_why TEXT, android_category TEXT)""",
    )
    db.execSQL("CREATE TABLE meta (k TEXT PRIMARY KEY, v TEXT)")
    db.execSQL("INSERT INTO meta(k, v) VALUES ('schema', '$VERSION')")
  }

  override fun onOpen(db: SQLiteDatabase) {
    super.onOpen(db)
    // Added after the first builds of this schema: IF NOT EXISTS reaches older files too. Never
    // on a read-only open (full disk) and never fatal — an index is only speed.
    if (db.isReadOnly) return
    runCatching {
      db.execSQL("CREATE INDEX IF NOT EXISTS notifications_first_seen ON notifications(first_seen)")
      db.execSQL("CREATE INDEX IF NOT EXISTS notifications_unseen ON notifications(pkg, last_seen) WHERE seen = 0")
      db.execSQL("CREATE INDEX IF NOT EXISTS notifications_showing ON notifications(nkey) WHERE removed_at IS NULL")
      // A chat's live look-up reads one app's showing rows (from the main thread on a tap).
      db.execSQL(
        "CREATE INDEX IF NOT EXISTS notifications_showing_pkg ON notifications(pkg) WHERE removed_at IS NULL",
      )
      // History reads a notification's events.
      db.execSQL("CREATE INDEX IF NOT EXISTS events_notification ON events(notification_id, id)")
      // The phases card reads every answer; a partial index keeps that off the whole table.
      db.execSQL("CREATE INDEX IF NOT EXISTS notifications_check ON notifications(check_at) WHERE check_at IS NOT NULL")
    }
  }

  override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
    // A step here only ever adds; it never drops the record.
    db.execSQL("INSERT OR REPLACE INTO meta(k, v) VALUES ('schema', '$newVersion')")
  }

  /**
   * An older Sift Notif installed over a newer one: keep the file as it is (extra columns are ignored)
   * instead of Android's "can't downgrade", which would stop recording.
   */
  override fun onDowngrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {}

  // ---------------------------------------------------------------- writes (writer thread)

  /** One notification the listener chose to record. */
  data class RecordReq(
    val s: NotifSnapshot,
    val kind: NotifKind,
    val hash: String,
    val decision: String,
    val label: String,
    val channelName: String?,
    val now: Long,
    /** From the connect sweep: only new ones are saved — no count, no time change. */
    val sweep: Boolean = false,
    /** The classifier's answer (the decision above is already made). */
    val cls: Classification? = null,
    /** What Sift Notif would do (shadow), and the context it saw (compact JSON). */
    val would: Would? = null,
    val ctx: String? = null,
    /**
     * It left the shade before it could be saved. It gets a row of its own that says so: its removal has been
     * and gone, and another one with its key may be showing by now.
     */
    val late: Boolean = false,
  )

  fun record(w: SQLiteDatabase, r: RecordReq) {
    val s = r.s
    if (r.sweep || r.late) {
      // A sweep only adds what is missing — it never moves an app's last-seen back. Nor does a late one.
      w.execSQL(
        "INSERT OR IGNORE INTO apps(pkg, label, first_seen, last_seen) VALUES (?, ?, ?, ?)",
        arrayOf<Any>(s.pkg, r.label, r.now, r.now),
      )
    } else {
      upsertApp(w, s.pkg, r.label, r.now)
    }
    val heldNow = r.decision == "held" || r.decision == "snoozed"
    val conv = if (s.messages.isNotEmpty()) NotifPolicy.conversationKey(s) else null
    // A chat's hash is its conversation, so new lines are what make it "updated" (without this a chat row kept showing
    // its first message).
    val hasNewLines = conv != null && s.messages.any { !lineExists(w, s.pkg, conv, it) }
    val active = if (r.late) null else longOrNull(
      w, "SELECT id FROM notifications WHERE nkey = ? AND removed_at IS NULL ORDER BY id DESC LIMIT 1",
      s.key,
    )
    // Same app, same content within 24 h — a re-post under a new key, after a reboot,
    // or after Sift Notif held it — belongs to the row already there.
    val match = if (active != null || r.late) null else w.rawQuery(
      "SELECT id, notification_id FROM revisions WHERE pkg = ? AND hash = ? AND last_seen >= ? " +
        "ORDER BY id DESC LIMIT 1",
      arrayOf(s.pkg, r.hash, (r.now - DAY_MS).toString()),
    ).use { c -> if (c.moveToFirst()) c.getLong(0) to c.getLong(1) else null }
    val activeLatest: Pair<Long, String>? = if (active == null) null else latestRevision(w, active)
    // A sweep skips only what is already recorded as it is now (matched by key + text).
    if (r.sweep && !hasNewLines && active == null) {
      // The very same post, however old: a restored one that has been showing for days.
      val known = match?.second ?: longOrNull(
        w, "SELECT notification_id FROM revisions WHERE pkg = ? AND hash = ? AND post_time = ? ORDER BY id DESC LIMIT 1",
        s.pkg, r.hash, s.postTime.toString(),
      )
      if (known != null && (showsStill(w, known, s) || match != null)) return
    }
    if (r.sweep && !hasNewLines && activeLatest != null && activeLatest.second == r.hash) return

    val revisionId: Long
    val notificationId: Long
    val eventKind: String
    val existing = active ?: match?.second
    if (existing != null) {
      notificationId = existing
      var ownsRow = true
      if (match != null) {
        // Take the row over for this key unless it is still showing under another one.
        w.execSQL(
          "UPDATE notifications SET nkey = ?, notif_id = ?, tag = ?, removed_at = NULL, removed_reason = NULL, " +
            "removed_by = NULL WHERE id = ? AND (removed_at IS NOT NULL OR nkey = ?)",
          arrayOf<Any?>(s.key, s.id, s.tag, notificationId, s.key),
        )
        ownsRow = changes(w) > 0
      }
      // The row's newest content: the list shows it, so a repeat of an older text is a new
      // revision, not a count on the old one.
      val latest = activeLatest ?: latestRevision(w, notificationId)
      val target: Pair<Long, String>? = when {
        match == null -> latest
        !ownsRow -> match.first to r.hash // same text showing twice: count it, leave the row alone
        latest != null && latest.first == match.first -> latest
        else -> latest?.let { it.first to "" } // forces a new revision below
      }
      when {
        target != null && target.second == r.hash && !hasNewLines -> {
          revisionId = target.first
          bumpRevision(w, revisionId, r.now)
          eventKind = "repeat"
        }
        target != null && r.kind == NotifKind.LIVE_UPDATE -> {
          // A Live Update (ride, order) is one row updated in place — latest status and a
          // count, not a revision per status change.
          revisionId = target.first
          updateInPlace(w, revisionId, r)
          eventKind = "updated"
        }
        else -> {
          revisionId = insertRevision(w, notificationId, r)
          eventKind = "updated"
          countFlood(w, s.pkg, r.now)
        }
      }
      val unseen = heldNow && (eventKind == "updated" || match != null)
      if (ownsRow) w.execSQL(
        "UPDATE notifications SET last_seen = MAX(last_seen, ?), decision = ?, kind = ?, flags = ?" +
          (if (unseen) ", seen = 0" else "") + " WHERE id = ?",
        arrayOf<Any>(r.now, r.decision, r.kind.db, s.flags, notificationId),
      )
    } else {
      notificationId = w.insertOrThrow(
        "notifications", null,
        ContentValues().apply {
          put("pkg", s.pkg); put("notif_id", s.id); put("tag", s.tag); put("user_id", s.userId)
          put("nkey", s.key); put("channel_id", s.channelId); put("channel_name", r.channelName)
          put("category", s.category); put("group_key", s.groupKey); put("shortcut_id", s.shortcutId)
          put("kind", r.kind.db); put("flags", s.flags)
          put("first_seen", r.now); put("last_seen", r.now)
          put("decision", r.decision); put("seen", if (heldNow) 0 else 1)
        },
      )
      revisionId = insertRevision(w, notificationId, r)
      eventKind = "posted"
      w.execSQL(
        "UPDATE apps SET total = total + 1, held = held + ? WHERE pkg = ?",
        arrayOf<Any>(if (heldNow) 1 else 0, s.pkg),
      )
      countFlood(w, s.pkg, r.now)
    }
    if (conv != null && hasNewLines) {
      val stmt = w.compileStatement(
        "INSERT OR IGNORE INTO messages(pkg, conv_key, sender, sender_key, time, text, revision_id, first_seen) " +
          "VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
      )
      stmt.use {
        for (m in s.messages) {
          it.clearBindings()
          it.bindString(1, s.pkg); it.bindString(2, conv); it.bindString(3, m.sender)
          if (m.senderKey != null) it.bindString(4, m.senderKey) else it.bindNull(4)
          it.bindLong(5, m.time); it.bindString(6, m.text); it.bindLong(7, revisionId)
          it.bindLong(8, r.now)
          it.executeInsert()
        }
      }
    }
    insertEvent(w, r.now, s.pkg, notificationId, revisionId, eventKind, null, r.decision)
    if (r.late) left(w, notificationId, s.pkg, if (r.decision == "snoozed") REASON_SNOOZED else REASON_LISTENER_CANCEL, r.now, false)
    if (!r.sweep && !r.late) setMeta(w, "last_event_at", r.now.toString())
  }

  /**
   * Row [id] was closed without anyone seeing it leave (a restore does that), and here it is, showing: open
   * again under the key it has now, and History doesn't say it left. False for a row that isn't closed like that.
   */
  private fun showsStill(w: SQLiteDatabase, id: Long, s: NotifSnapshot): Boolean {
    w.execSQL(
      "UPDATE notifications SET nkey = ?, notif_id = ?, tag = ?, removed_at = NULL, removed_reason = NULL, " +
        "removed_by = NULL WHERE id = ? AND removed_at IS NOT NULL AND removed_by = 'unknown'",
      arrayOf<Any?>(s.key, s.id, s.tag, id),
    )
    if (changes(w) == 0L) return false
    w.execSQL(
      "DELETE FROM events WHERE id = (SELECT MAX(id) FROM events WHERE notification_id = ?) " +
        "AND kind = 'removed' AND decision = 'unknown'",
      arrayOf<Any>(id),
    )
    return true
  }

  /**
   * On connect: rows still marked showing whose key isn't showing any more left
   * while Sift Notif wasn't listening — say so instead of "still showing".
   */
  fun markGone(w: SQLiteDatabase, showingKeys: Set<String>, now: Long) {
    val gone = w.rawQuery("SELECT id, nkey, pkg FROM notifications WHERE removed_at IS NULL", null).use { c ->
      buildList { while (c.moveToNext()) if (c.getString(1) !in showingKeys) add(c.getLong(0) to c.getString(2)) }
    }
    for ((id, pkg) in gone) {
      w.execSQL(
        "UPDATE notifications SET removed_at = ?, removed_by = 'unknown' WHERE id = ?",
        arrayOf<Any>(now, id),
      )
      // History ends with how it left.
      insertEvent(w, now, pkg, id, null, "removed", null, "unknown")
    }
  }

  /**
   * How a recorded notification left the shade. Unknown keys (never recorded) are ignored. [openedInSift]: Sift Notif
   * cleared it after you opened it from Sift Notif: History says so; the reason stays Sift Notif's cancel (10), so no
   * measure that reads a shade tap (reason 1) changes.
   */
  fun removed(w: SQLiteDatabase, key: String, pkg: String, reason: Int, now: Long, openedInSift: Boolean = false) {
    val id = longOrNull(
      w, "SELECT id FROM notifications WHERE nkey = ? AND removed_at IS NULL ORDER BY id DESC LIMIT 1", key,
    ) ?: return
    left(w, id, pkg, reason, now, openedInSift)
  }

  private fun left(w: SQLiteDatabase, id: Long, pkg: String, reason: Int, now: Long, openedInSift: Boolean) {
    val held = longOrNull(
      w, "SELECT COUNT(*) FROM notifications WHERE id = ? AND decision IN ('held','snoozed')", id.toString(),
    ) == 1L
    val by = leftBy(reason, held, openedInSift)
    w.execSQL(
      "UPDATE notifications SET removed_at = ?, removed_reason = ?, removed_by = ? WHERE id = ?",
      arrayOf<Any>(now, reason, by, id),
    )
    // Who removed it rides in `decision`, so History says the same as "how it left".
    insertEvent(w, now, pkg, id, null, "removed", reason, by)
  }

  /**
   * Row [id] and the showing rows it may take a live notification from: the same key, or for a chat
   * the same app (see [LiveNotif.liveRow]). A chat's conversation is read as [detail] reads it.
   */
  fun liveRefs(id: Long): Pair<LiveNotif.RowRef, List<LiveNotif.RowRef>>? {
    val db = readableDatabase
    val row = rowRefs(db, "n.id = ?", id.toString()).firstOrNull() ?: return null
    val showing = if (row.chat) {
      rowRefs(db, "n.pkg = ? AND n.removed_at IS NULL", row.pkg)
    } else {
      rowRefs(db, "n.nkey = ? AND n.removed_at IS NULL", row.key)
    }
    return row to showing
  }

  private fun rowRefs(db: SQLiteDatabase, where: String, vararg args: String): List<LiveNotif.RowRef> = db.rawQuery(
    "SELECT n.id, n.nkey, n.removed_at IS NULL, n.pkg, n.kind, IFNULL(n.shortcut_id, ''), " +
      "IFNULL(r.conversation_title, ''), IFNULL(r.title, '') FROM notifications n " +
      "LEFT JOIN revisions r ON r.id = (SELECT MAX(id) FROM revisions WHERE notification_id = n.id) WHERE $where",
    args,
  ).use { c ->
    buildList {
      while (c.moveToNext()) {
        val chat = c.getString(4) == NotifKind.CHAT.db
        val conv = if (chat) c.getString(5).ifEmpty { c.getString(6).ifEmpty { c.getString(7) } } else ""
        add(LiveNotif.RowRef(c.getLong(0), c.getString(1), c.getInt(2) != 0, c.getString(3), chat, conv))
      }
    }
  }

  /**
   * History's "Tapped Archive (in Sift Notif)" ([EVENT_ACTION]) or "Replied (in Sift Notif)" ([EVENT_REPLY]): the
   * button's name only, never a reply's text. Read by History alone: taps are not signals,
   * so no measure reads these events.
   */
  fun actionEvent(w: SQLiteDatabase, id: Long, title: String, now: Long, kind: String = EVENT_ACTION) {
    val pkg = w.rawQuery("SELECT pkg FROM notifications WHERE id = ?", arrayOf(id.toString())).use { c ->
      if (c.moveToFirst()) c.getString(0) else null
    } ?: return
    insertEvent(w, now, pkg, id, null, kind, null, title)
  }

  fun upsertApp(w: SQLiteDatabase, pkg: String, label: String, now: Long) {
    w.execSQL(
      "INSERT OR IGNORE INTO apps(pkg, label, first_seen, last_seen) VALUES (?, ?, ?, ?)",
      arrayOf<Any>(pkg, label, now, now),
    )
    w.execSQL("UPDATE apps SET label = ?, last_seen = ? WHERE pkg = ?", arrayOf<Any>(label, now, pkg))
  }

  fun markCantHold(w: SQLiteDatabase, pkg: String) {
    w.execSQL("UPDATE apps SET cant_hold = 1 WHERE pkg = ?", arrayOf<Any>(pkg))
  }

  fun markSeen(w: SQLiteDatabase, pkg: String?) {
    if (pkg == null) w.execSQL("UPDATE notifications SET seen = 1 WHERE seen = 0")
    else w.execSQL("UPDATE notifications SET seen = 1 WHERE seen = 0 AND pkg = ?", arrayOf<Any>(pkg))
  }

  fun setMeta(w: SQLiteDatabase, k: String, v: String) {
    w.execSQL("INSERT OR REPLACE INTO meta(k, v) VALUES (?, ?)", arrayOf<Any>(k, v))
  }

  /** By app, older than a time, or everything. Returns notifications removed. */
  fun clear(w: SQLiteDatabase, pkg: String?, before: Long?): Long {
    val removed: Long
    when {
      pkg != null -> {
        removed = count(w, "SELECT COUNT(*) FROM notifications WHERE pkg = ?", pkg)
        for (t in listOf("messages", "events", "revisions", "notifications")) {
          w.execSQL("DELETE FROM $t WHERE pkg = ?", arrayOf<Any>(pkg))
        }
      }
      before != null -> {
        val b = before.toString()
        // First-seen time, the same basis the derived results use (Dart deletes those by it).
        w.execSQL("DELETE FROM revisions WHERE first_seen < ?", arrayOf<Any>(before))
        removed = count(
          w, "SELECT COUNT(*) FROM notifications WHERE id NOT IN (SELECT notification_id FROM revisions)",
        )
        w.execSQL("DELETE FROM notifications WHERE id NOT IN (SELECT notification_id FROM revisions)")
        w.execSQL("DELETE FROM messages WHERE first_seen < ?", arrayOf<Any>(b))
        w.execSQL("DELETE FROM events WHERE at < ?", arrayOf<Any>(b))
      }
      else -> {
        removed = count(w, "SELECT COUNT(*) FROM notifications")
        for (t in listOf("messages", "events", "revisions", "notifications")) w.execSQL("DELETE FROM $t")
      }
    }
    recount(w)
    return removed
  }

  // ---------------------------------------------------------------- reads

  fun meta(k: String): String? = readableDatabase.rawQuery(
    "SELECT v FROM meta WHERE k = ?", arrayOf(k),
  ).use { c -> if (c.moveToFirst()) c.getString(0) else null }

  fun heldToday(): Long = count(
    readableDatabase,
    // By last arrival, as the lists sort, so the chip, home and the permanent notification agree.
    "SELECT COUNT(*) FROM notifications WHERE decision IN ('held','snoozed') AND last_seen >= ?",
    startOfDay().toString(),
  )

  fun savedToday(): Long = count(
    readableDatabase, "SELECT COUNT(*) FROM revisions WHERE first_seen >= ?", startOfDay().toString(),
  )

  fun sizeBytes(): Long = listOf(file, File(file.path + "-wal"), File(file.path + "-shm"))
    .sumOf { if (it.exists()) it.length() else 0L }

  /**
   * The record's files as they are now, to [to] and its -wal. In a write on the writer thread only: nothing
   * else changes them then, and what the last writes put in the -wal comes along. (Reading a database's file closes
   * the process's own locks on it: only another process would mind, and Sift Notif has one.)
   */
  fun copyFiles(to: File) {
    file.copyTo(to, overwrite = true)
    File(file.path + "-wal").takeIf { it.exists() }?.copyTo(File(to.path + "-wal"), overwrite = true)
  }

  fun apps(iconPath: (String) -> String?): List<NotifAppRow> = readableDatabase.rawQuery(
    // "held" is counted from the notifications themselves, so it always matches the
    // Held tab (however a row became held, and after a clear).
    "SELECT pkg, label, total, " +
      "(SELECT COUNT(*) FROM notifications n WHERE n.pkg = apps.pkg AND n.decision IN ('held','snoozed')), " +
      "last_seen, cant_hold, flooding, priority, priority_by, priority_why FROM apps " +
      "ORDER BY last_seen DESC",
    null,
  ).use { c ->
    buildList {
      while (c.moveToNext()) add(
        NotifAppRow(
          pkg = c.getString(0), label = c.getString(1),
          total = c.getLong(2), held = c.getLong(3), lastSeen = c.getLong(4),
          cantHold = c.getInt(5) != 0, flooding = c.getInt(6) != 0, iconPath = iconPath(c.getString(0)),
          priority = c.getString(7), priorityBy = c.getString(8), priorityWhy = c.getString(9),
        ),
      )
    }
  }

  /**
   * Home's cells since [weekStart]: one per app or chat, per day part (today or before), kept quiet or not,
   * each with its newest notification (SQLite gives the other columns of the row MAX() picked). A type saved before
   * the classifier counts as an offer when kept quiet, as [heldOffersByShop] does.
   */
  fun homeCells(quietOnly: Boolean): List<HomeCell> = readableDatabase.rawQuery(
    "SELECT n.pkg, IFNULL(a.label, n.pkg), " +
      "$CHAT, n.last_seen >= ?, $QUIET, COUNT(*), SUM(IFNULL(r.type, 'promo') = 'promo'), " +
      "SUM(IFNULL(r.type, '') = 'feed'), MAX(n.last_seen), n.id, " +
      "CASE WHEN n.kind = 'chat' THEN COALESCE(NULLIF(r.conversation_title, ''), r.title) ELSE r.title END, r.text, " +
      "$SILENT FROM notifications n " +
      "JOIN revisions r ON r.id = (SELECT MAX(id) FROM revisions WHERE notification_id = n.id) " +
      "LEFT JOIN apps a ON a.pkg = n.pkg WHERE n.last_seen >= ? " + (if (quietOnly) "AND $QUIET " else "") +
      "GROUP BY 1, 3, 4, 5",
    arrayOf(startOfDay().toString(), weekStart().toString()),
  ).use { c ->
    buildList {
      while (c.moveToNext()) add(
        HomeCell(
          pkg = c.getString(0), label = c.getString(1), chat = c.getString(2), today = c.getInt(3) != 0,
          quiet = c.getInt(4) != 0, count = c.getLong(5), offers = c.getLong(6), posts = c.getLong(7),
          lastTime = c.getLong(8), id = c.getLong(9), title = c.getString(10), text = c.getString(11),
          silent = c.getInt(12) != 0,
        ),
      )
    }
  }

  /** What came since [since] and what Sift Notif did with it, each notification once, by its newest type. */
  fun counts(since: Long): NotifCounts = readableDatabase.rawQuery(
    "SELECT TOTAL($IS_OFFER), TOTAL($IS_POST), TOTAL($QUIET), TOTAL(NOT $QUIET AND NOT $SILENT), " +
      "TOTAL(NOT $QUIET AND $SILENT), TOTAL($MATTERED) FROM notifications n " +
      "JOIN revisions r ON r.id = (SELECT MAX(id) FROM revisions WHERE notification_id = n.id) WHERE n.last_seen >= ?",
    arrayOf(since.toString()),
  ).use { c ->
    c.moveToFirst()
    NotifCounts(
      quietOffers = c.getLong(0), quietPosts = c.getLong(1), quietOthers = c.getLong(2) - c.getLong(0) - c.getLong(1),
      rang = c.getLong(3), silent = c.getLong(4), quietMattered = c.getLong(5),
    )
  }

  /** The notifications behind one of [counts]' numbers, newest first. */
  fun itemsOf(what: String, since: Long, limit: Long): List<NotifItem> {
    val where = when (what) {
      "quiet_offers" -> IS_OFFER
      "quiet_posts" -> IS_POST
      "quiet_others" -> "($QUIET AND NOT $IS_OFFER AND NOT $IS_POST)"
      "quiet" -> QUIET
      "rang" -> "(NOT $QUIET AND NOT $SILENT)"
      "silent" -> "(NOT $QUIET AND $SILENT)"
      "quiet_mattered" -> MATTERED
      else -> throw IllegalArgumentException("unknown list")
    }
    return readableDatabase.rawQuery(
      "$ITEM_SELECT WHERE $where AND n.last_seen >= ? ORDER BY n.last_seen DESC, n.id DESC " +
        "LIMIT ${limit.coerceIn(1, 500)}",
      arrayOf(since.toString()),
    ).use { c -> buildList { while (c.moveToNext()) add(item(c)) } }
  }

  /**
   * What the row of joined shops counted: [pkgs]' notifications kept quiet, no chats, of today or of the days
   * before, newest first.
   */
  fun shopItems(pkgs: List<String>, today: Boolean, limit: Long): List<NotifItem> {
    if (pkgs.isEmpty()) return emptyList()
    val part = if (today) "n.last_seen >= ?" else "n.last_seen >= ? AND n.last_seen < ?"
    val times = if (today) listOf(startOfDay()) else listOf(weekStart(), startOfDay())
    return readableDatabase.rawQuery(
      "$ITEM_SELECT WHERE $QUIET AND $CHAT = '' AND $part AND n.pkg IN (${pkgs.joinToString(",") { "?" }}) " +
        "ORDER BY n.last_seen DESC, n.id DESC LIMIT ${limit.coerceIn(1, 500)}",
      (times.map { it.toString() } + pkgs).toTypedArray(),
    ).use { c -> buildList { while (c.moveToNext()) add(item(c)) } }
  }

  /** [pkg]'s last 7 days: posts that rang, and people's messages kept quiet. */
  fun moveCounts(pkg: String): Pair<Long, Long> = readableDatabase.rawQuery(
    "SELECT TOTAL(r.type = 'feed' AND NOT $QUIET AND NOT $SILENT), TOTAL(r.type = 'person' AND $QUIET) " +
      "FROM notifications n JOIN revisions r ON r.id = (SELECT MAX(id) FROM revisions WHERE notification_id = n.id) " +
      "WHERE n.pkg = ? AND n.last_seen >= ?",
    arrayOf(pkg, weekStart().toString()),
  ).use { c -> c.moveToFirst(); c.getLong(0) to c.getLong(1) }

  /** How many [clear] would remove. */
  fun countToClear(pkg: String?, before: Long?): Long = when {
    pkg != null -> count(readableDatabase, "SELECT COUNT(*) FROM notifications WHERE pkg = ?", pkg)
    before != null -> count(
      readableDatabase,
      "SELECT COUNT(*) FROM notifications WHERE id NOT IN (SELECT notification_id FROM revisions WHERE first_seen >= ?)",
      before.toString(),
    )
    else -> savedTotal()
  }

  fun savedTotal(): Long = count(readableDatabase, "SELECT COUNT(*) FROM notifications")

  /** Apps with held notifications not yet looked at, newest first — for the keeper. */
  fun unseenHeldApps(limit: Int): List<String> = readableDatabase.rawQuery(
    "SELECT pkg FROM notifications WHERE seen = 0 AND decision IN ('held','snoozed') " +
      "GROUP BY pkg ORDER BY MAX(last_seen) DESC LIMIT $limit",
    null,
  ).use { c -> buildList { while (c.moveToNext()) add(c.getString(0)) } }

  fun items(pkg: String, heldOnly: Boolean, beforeTime: Long?, limit: Long): List<NotifItem> {
    val args = mutableListOf(pkg)
    val where = StringBuilder("n.pkg = ?")
    if (heldOnly) where.append(" AND n.decision IN ('held','snoozed')")
    if (beforeTime != null) { where.append(" AND n.last_seen < ?"); args.add(beforeTime.toString()) }
    return readableDatabase.rawQuery(
      "$ITEM_SELECT WHERE $where ORDER BY n.last_seen DESC LIMIT ${limit.coerceIn(1, 500)}",
      args.toTypedArray(),
    ).use { c -> buildList { while (c.moveToNext()) add(item(c)) } }
  }

  fun detail(id: Long): NotifDetail? {
    val db = readableDatabase
    val head = db.rawQuery("$ITEM_SELECT WHERE n.id = ?", arrayOf(id.toString())).use { c ->
      if (c.moveToFirst()) item(c) else null
    } ?: return null
    val extra = db.rawQuery(
      "SELECT r.big_text, r.sub_text, IFNULL(n.channel_name, IFNULL(n.channel_id, '')), IFNULL(n.removed_by, ''), " +
        "n.kind, n.pkg, IFNULL(n.shortcut_id, ''), r.conversation_title, r.title " +
        "FROM notifications n JOIN revisions r ON r.id = (SELECT MAX(id) FROM revisions WHERE notification_id = n.id) " +
        "WHERE n.id = ?",
      arrayOf(id.toString()),
    ).use { c ->
      c.moveToFirst()
      listOf(c.getString(0), c.getString(1), c.getString(2), c.getString(3), c.getString(4), c.getString(5),
        c.getString(6), c.getString(7), c.getString(8))
    }
    val revisions = db.rawQuery(
      "SELECT id, title, text, first_seen, last_seen, update_count FROM revisions WHERE notification_id = ? " +
        "ORDER BY id DESC LIMIT 200",
      arrayOf(id.toString()),
    ).use { c ->
      buildList {
        while (c.moveToNext()) add(
          NotifRevisionRow(c.getLong(0), c.getString(1), c.getString(2), c.getLong(3), c.getLong(4), c.getLong(5)),
        )
      }
    }
    val lines = if (extra[4] == NotifKind.CHAT.db) {
      val conv = extra[6].ifEmpty { extra[7].ifEmpty { extra[8] } }
      db.rawQuery(
        "SELECT sender, time, text FROM (SELECT sender, time, text FROM messages WHERE pkg = ? AND conv_key = ? " +
          "ORDER BY time DESC LIMIT 500) ORDER BY time ASC",
        arrayOf(extra[5], conv),
      ).use { c -> buildList { while (c.moveToNext()) add(NotifChatLine(c.getString(0), c.getLong(1), c.getString(2))) } }
    } else emptyList()
    // What happened to it, oldest first (the newest 500).
    val events = db.rawQuery(
      "SELECT at, kind, IFNULL(decision, ''), IFNULL(reason, -1), IFNULL(text, ''), silent FROM (" +
        "SELECT e.id, e.at, e.kind, e.decision, e.reason, " +
        // A Live Update's revision is rewritten in place, so its old texts aren't kept: no text.
        "CASE WHEN e.kind IN ('posted','updated') AND n.kind != 'live_update' THEN r.text END AS text, " +
        "$SILENT AS silent " +
        "FROM events e LEFT JOIN revisions r ON r.id = e.revision_id " +
        "JOIN notifications n ON n.id = e.notification_id WHERE e.notification_id = ? " +
        "ORDER BY e.id DESC LIMIT 500) ORDER BY id ASC",
      arrayOf(id.toString()),
    ).use { c ->
      buildList {
        while (c.moveToNext()) {
          val kind = c.getString(1)
          val removed = kind == "removed"
          add(
            NotifEventRow(
              time = c.getLong(0), kind = kind,
              decision = if (removed) "" else c.getString(2),
              // Newer rows store who removed it in `decision`; older ones only the reason.
              removedBy = if (!removed) "" else c.getString(2).ifEmpty { removedBy(c.getInt(3)) },
              text = c.getString(4), silent = !removed && c.getInt(5) != 0,
            ),
          )
        }
      }
    }
    return NotifDetail(
      item = head, bigText = extra[0], subText = extra[1], channelName = extra[2], removedBy = extra[3],
      revisions = revisions, lines = lines, events = events, would = head.would, wouldWhy = head.wouldWhy,
      conversationTitle = extra[7],
    )
  }

  fun revisionsAfter(afterId: Long, limit: Long): List<RawRevision> {
    val db = readableDatabase
    val rows = db.rawQuery(
      "SELECT r.id, r.notification_id, r.pkg, IFNULL(a.label, r.pkg), n.kind, n.decision, r.title, r.text, " +
        "r.big_text, r.sub_text, r.first_seen, r.last_seen, r.update_count, r.raw_extras, " +
        "r.type, r.decided_by, r.confidence, r.would, r.would_why, r.ctx, " +
        // The channel, the chat, and what happened to it. Same group match as reclassifyRows.
        "n.channel_id, n.channel_name, n.category, r.conversation_title, " +
        "instr(r.raw_extras, '\"android.isGroupConversation\":true') > 0, " +
        "n.removed_reason, n.removed_at, n.first_seen, n.last_seen, a.priority, a.android_category, " +
        // Your daily-check answer.
        "n.check_answer, n.check_tag, " +
        // The action buttons' titles (a JSON array).
        "r.actions, " +
        // When you answered.
        "n.check_at " +
        "FROM revisions r JOIN notifications n ON n.id = r.notification_id LEFT JOIN apps a ON a.pkg = r.pkg " +
        "WHERE r.id > ? ORDER BY r.id ASC LIMIT ${limit.coerceIn(1, 1000)}",
      arrayOf(afterId.toString()),
    ).use { c ->
      buildList {
        while (c.moveToNext()) add(
          RawRevision(
            id = c.getLong(0), notificationId = c.getLong(1), pkg = c.getString(2), label = c.getString(3),
            kind = c.getString(4), decision = c.getString(5), title = c.getString(6), text = c.getString(7),
            bigText = c.getString(8), subText = c.getString(9), firstSeen = c.getLong(10), lastSeen = c.getLong(11),
            updateCount = c.getLong(12), rawExtras = c.getString(13), lines = emptyList(),
            type = c.getString(14), decidedBy = c.getString(15),
            confidence = if (c.isNull(16)) null else c.getDouble(16),
            would = c.getString(17), wouldWhy = c.getString(18), ctx = c.getString(19),
            channelId = c.getString(20), channelName = c.getString(21), category = c.getString(22),
            conversation = c.getString(23), isGroup = c.getInt(24) != 0,
            removedReason = if (c.isNull(25)) null else c.getLong(25), removedAt = if (c.isNull(26)) null else c.getLong(26),
            notifFirstSeen = c.getLong(27), notifLastSeen = c.getLong(28),
            priority = c.getString(29), androidCategory = c.getString(30),
            checkAnswer = c.getString(31), checkTag = c.getString(32),
            actions = jsonStrings(c.getString(33)),
            checkAt = if (c.isNull(34)) null else c.getLong(34),
          ),
        )
      }
    }
    if (rows.isEmpty()) return rows
    val lines = HashMap<Long, MutableList<NotifChatLine>>()
    db.rawQuery(
      "SELECT revision_id, sender, time, text FROM messages WHERE revision_id BETWEEN ? AND ? ORDER BY time",
      arrayOf(rows.first().id.toString(), rows.last().id.toString()),
    ).use { c ->
      while (c.moveToNext()) {
        lines.getOrPut(c.getLong(0)) { mutableListOf() }.add(NotifChatLine(c.getString(1), c.getLong(2), c.getString(3)))
      }
    }
    return rows.map { it.copy(lines = lines[it.id].orEmpty()) }
  }

  /** Notifications whose newest revision has [type], newest first, since [since]. */
  fun itemsOfType(type: String, since: Long, limit: Long): List<NotifItem> = readableDatabase.rawQuery(
    "$ITEM_SELECT WHERE r.type = ? AND n.last_seen >= ? ORDER BY n.last_seen DESC LIMIT ${limit.coerceIn(1, 500)}",
    arrayOf(type, since.toString()),
  ).use { c -> buildList { while (c.moveToNext()) add(item(c)) } }

  /** One saved revision with what the re-run needs to rebuild the classifier's input. */
  class ReclassifyRow(
    val id: Long, val pkg: String, val label: String, val kind: String,
    val title: String, val text: String, val bigText: String, val conversation: String,
    val channelId: String?, val channelName: String?, val isGroup: Boolean,
    val firstSeen: Long, val lastSeen: Long,
    /** The extras link a saved contact (same match as savedContactFromExtras). */
    val savedContact: Boolean,
    /** Its notification's newest revision, and what Sift Notif would have done before this re-run. */
    val newest: Boolean, val would: String?,
  )

  /** Revisions after [afterId], oldest first, with their notification's channel; any thread but the writer. */
  fun reclassifyRows(afterId: Long, limit: Int): List<ReclassifyRow> = readableDatabase.rawQuery(
    "SELECT r.id, r.pkg, IFNULL(a.label, r.pkg), n.kind, r.title, r.text, r.big_text, r.conversation_title, " +
      // The group flag is found in SQL: the extras themselves can be large. Same match as
      // isGroupFromExtras — toJson writes a JSON boolean with no spaces.
      "n.channel_id, n.channel_name, instr(r.raw_extras, '\"android.isGroupConversation\":true') > 0, " +
      "r.first_seen, r.last_seen, instr(r.raw_extras, 'com.android.contacts') > 0, " +
      "r.id = (SELECT MAX(id) FROM revisions WHERE notification_id = r.notification_id), r.would " +
      "FROM revisions r JOIN notifications n ON n.id = r.notification_id LEFT JOIN apps a ON a.pkg = r.pkg " +
      "WHERE r.id > ? ORDER BY r.id LIMIT $limit",
    arrayOf(afterId.toString()),
  ).use { c ->
    buildList {
      while (c.moveToNext()) add(
        ReclassifyRow(
          id = c.getLong(0), pkg = c.getString(1), label = c.getString(2), kind = c.getString(3),
          title = c.getString(4), text = c.getString(5), bigText = c.getString(6), conversation = c.getString(7),
          channelId = c.getString(8), channelName = c.getString(9), isGroup = c.getInt(10) != 0,
          firstSeen = c.getLong(11), lastSeen = c.getLong(12), savedContact = c.getInt(13) != 0,
          newest = c.getInt(14) != 0, would = c.getString(15),
        ),
      )
    }
  }

  /** A re-run answer for one revision. [cls] null: the classifier couldn't type it at this version — stamped anyway, so it isn't re-run forever. */
  class Reclassified(val id: Long, val lastSeen: Long, val cls: Classification?, val would: Would?, val ctx: String?)

  /**
   * Writer thread. Replaces every answer column; `last_seen` must still be what the re-run read, so a
   * chat that grew meanwhile keeps the listener's newer answer. One compiled statement for the batch
   * (1 500 compiles held the writer).
   */
  fun setReclassified(w: SQLiteDatabase, answers: List<Reclassified>) {
    val st = w.compileStatement(
      "UPDATE revisions SET type = ?, decided_by = ?, confidence = ?, would = ?, would_why = ?, ctx = ?, " +
        "cls_version = ? WHERE id = ? AND last_seen = ?",
    )
    st.use {
      for (a in answers) {
        it.clearBindings()
        a.cls?.let { c -> it.bindString(1, c.type.db); it.bindString(2, c.decidedBy) }
        a.cls?.confidence?.let { c -> it.bindDouble(3, c) }
        a.would?.let { wd -> it.bindString(4, wd.action.db); it.bindString(5, wd.why) }
        a.ctx?.let { c -> it.bindString(6, c) }
        it.bindString(7, Classifier.VERSION)
        it.bindLong(8, a.id)
        it.bindLong(9, a.lastSeen)
        it.executeUpdateDelete()
      }
    }
  }

  fun revisionsAfterCount(afterId: Long): Long = count(
    readableDatabase, "SELECT COUNT(*) FROM revisions WHERE id > ?", afterId.toString(),
  )

  /**
   * Revisions typed by another classifier version (no stamp: version "1"), never typed, or — once the model
   * is loaded — typed by rules alone in the first moments after a restart ("none"). A row the classifier
   * couldn't type at this version carries the stamp with no type and isn't counted again.
   */
  fun staleCount(version: String, modelLoaded: Boolean): Long = count(
    readableDatabase,
    "SELECT COUNT(*) FROM revisions WHERE IFNULL(cls_version, '1') != ? " +
      "OR (type IS NULL AND cls_version IS NULL)" + (if (modelLoaded) " OR decided_by = 'none'" else ""),
    version,
  )

  /** Revisions since [since] by type and by who decided: rule · t1 · none (no model yet). */
  fun typeCounts(since: Long): List<TypeCount> = readableDatabase.rawQuery(
    "SELECT type, CASE WHEN decided_by LIKE 'rule:%' THEN 'rule' WHEN decided_by = 't1' THEN 't1' ELSE 'none' END, " +
      "COUNT(*) FROM revisions WHERE first_seen >= ? AND type IS NOT NULL GROUP BY 1, 2 ORDER BY 3 DESC",
    arrayOf(since.toString()),
  ).use { c -> buildList { while (c.moveToNext()) add(TypeCount(c.getString(0), c.getString(1), c.getLong(2))) } }

  fun knownLabels(): Map<String, String> = readableDatabase.rawQuery("SELECT pkg, label FROM apps", null)
    .use { c -> buildMap { while (c.moveToNext()) put(c.getString(0), c.getString(1)) } }

  // ---------------------------------------------------------------- Priority, behaviour, counts

  /**
   * Per app, the types of its revisions first seen since [since] — what it sends, held or not. What nothing
   * recognised isn't counted: it says nothing about the app.
   */
  fun typeMix(since: Long): Map<String, TypeMix> {
    val acc = HashMap<String, HashMap<NotifType, Int>>()
    readableDatabase.rawQuery(
      "SELECT pkg, type, COUNT(*) FROM revisions WHERE first_seen >= ? AND type IS NOT NULL " +
        "AND decided_by IS NOT 'none' GROUP BY pkg, type",
      arrayOf(since.toString()),
    ).use { c ->
      while (c.moveToNext()) {
        val t = NotifType.values().firstOrNull { it.db == c.getString(1) } ?: continue
        acc.getOrPut(c.getString(0)) { HashMap() }[t] = c.getInt(2)
      }
    }
    return acc.mapValues { (_, m) -> TypeMix(m) }
  }

  /** Apps whose priority isn't set by you: package and the Android category stored so far. */
  fun guessable(): List<Pair<String, String?>> = readableDatabase.rawQuery(
    "SELECT pkg, android_category FROM apps WHERE priority_by IS NOT 'you'", null,
  ).use { c -> buildList { while (c.moveToNext()) add(c.getString(0) to c.getString(1)) } }

  /** True when some app has no priority yet (never guessed, or a new app). */
  fun unguessedExists(): Boolean = count(readableDatabase, "SELECT COUNT(*) FROM apps WHERE priority IS NULL") > 0

  /** Your choice: kept until you change it; an app that never posted gets its row. */
  fun setPriority(w: SQLiteDatabase, pkgs: List<String>, priority: Priority, label: (String) -> String, now: Long) {
    for (pkg in pkgs) {
      w.execSQL(
        "INSERT OR IGNORE INTO apps(pkg, label, first_seen, last_seen) VALUES (?, ?, ?, ?)",
        arrayOf<Any>(pkg, label(pkg), now, now),
      )
      w.execSQL(
        "UPDATE apps SET priority = ?, priority_by = 'you', priority_why = 'You chose' WHERE pkg = ?",
        arrayOf<Any>(priority.db, pkg),
      )
    }
  }

  /** The guess; never over a choice of yours. */
  fun setGuess(w: SQLiteDatabase, pkg: String, g: Guess) {
    w.execSQL(
      "UPDATE apps SET priority = ?, priority_by = 'guess', priority_why = ? WHERE pkg = ? AND priority_by IS NOT 'you'",
      arrayOf<Any>(g.priority.db, g.why, pkg),
    )
  }

  /** Undo: the row as it was, its guess too. */
  fun restorePriority(w: SQLiteDatabase, pkg: String, priority: Priority, by: String, why: String?) {
    w.execSQL(
      "UPDATE apps SET priority = ?, priority_by = ?, priority_why = ? WHERE pkg = ?",
      arrayOf<Any?>(priority.db, by, why, pkg),
    )
  }

  fun setAndroidCategory(w: SQLiteDatabase, pkg: String, category: String) {
    w.execSQL("UPDATE apps SET android_category = ? WHERE pkg = ?", arrayOf<Any>(category, pkg))
  }

  fun priorities(): Map<String, Priority> = readableDatabase.rawQuery(
    "SELECT pkg, priority FROM apps WHERE priority IS NOT NULL", null,
  ).use { c ->
    buildMap { while (c.moveToNext()) Priority.fromDb(c.getString(1))?.let { put(c.getString(0), it) } }
  }

  /** Packages whose priority you set yourself. */
  fun chosenByYou(): Set<String> = readableDatabase.rawQuery(
    "SELECT pkg FROM apps WHERE priority_by = 'you'", null,
  ).use { c -> buildSet { while (c.moveToNext()) add(c.getString(0)) } }

  fun priorityRows(iconPath: (String) -> String?): List<NotifPriorityRow> = readableDatabase.rawQuery(
    "SELECT pkg, label, priority, IFNULL(priority_by, 'guess'), priority_why, total FROM apps " +
      "WHERE priority IS NOT NULL " +
      "ORDER BY CASE priority WHEN 'now' THEN 0 WHEN 'normal' THEN 1 ELSE 2 END, label COLLATE NOCASE",
    null,
  ).use { c ->
    buildList {
      while (c.moveToNext()) add(
        NotifPriorityRow(
          pkg = c.getString(0), label = c.getString(1), iconPath = iconPath(c.getString(0)),
          priority = c.getString(2), priorityBy = c.getString(3), priorityWhy = c.getString(4),
          total = c.getLong(5),
        ),
      )
    }
  }

  /** How many notifications had this [would] and ended with this [outcome]. */
  class SelfCheckCell(val would: String, val outcome: String, val count: Long)

  /**
   * What Sift Notif would have done against what you did, for notifications first seen since [since]: each
   * notification once, by its newest revision that has a would.
   */
  fun selfCheck(since: Long): List<SelfCheckCell> {
    val acc = LinkedHashMap<Pair<String, Outcome>, Long>()
    readableDatabase.rawQuery(
      // Timed from the newest update (last_seen): a chat that started yesterday and got a line you opened
      // at once was "opened fast".
      "SELECT r.would, n.decision, n.removed_reason, n.last_seen, n.removed_at FROM notifications n " +
        "JOIN revisions r ON r.id = " +
        "(SELECT MAX(id) FROM revisions WHERE notification_id = n.id AND would IS NOT NULL) " +
        "WHERE n.last_seen >= ?",
      arrayOf(since.toString()),
    ).use { c ->
      while (c.moveToNext()) {
        val o = outcome(
          c.getString(1), if (c.isNull(2)) null else c.getInt(2), c.getLong(3), if (c.isNull(4)) null else c.getLong(4),
        )
        acc.merge(c.getString(0) to o, 1L, Long::plus)
      }
    }
    return acc.map { (k, n) -> SelfCheckCell(k.first, k.second.db, n) }
  }

  /** Sift Notif would have held it, you saw it and opened it within 10 minutes; newest first. */
  fun wouldRegrets(since: Long, limit: Long): List<NotifItem> = readableDatabase.rawQuery(
    "$ITEM_HEAD AND would IS NOT NULL) WHERE r.would = 'hold' AND n.last_seen >= ? " +
      "AND n.decision NOT IN ('held','snoozed') AND n.removed_reason = 1 " +
      "AND n.removed_at - n.last_seen <= $OPENED_FAST_MS " +
      "ORDER BY n.last_seen DESC LIMIT ${limit.coerceIn(1, 500)}",
    arrayOf(since.toString()),
  ).use { c -> buildList { while (c.moveToNext()) add(item(c)) } }

  // ---------------------------------------------------------------- The daily check

  /**
   * The check's candidates since [since]: Sift Notif would hold or leave them for later (newest revision with a would),
   * and you didn't open them (a tap). What Sift Notif really held is in too — those are the holds the check
   * must test. Newest first.
   */
  fun checkCandidates(since: Long): List<NotifItem> = readableDatabase.rawQuery(
    "$ITEM_HEAD AND would IS NOT NULL) WHERE r.would IN ('hold','later') AND n.first_seen >= ? " +
      "AND IFNULL(n.removed_reason, 0) != 1 " +
      "ORDER BY n.last_seen DESC, n.id DESC LIMIT 500",
    arrayOf(since.toString()),
  ).use { c -> buildList { while (c.moveToNext()) add(item(c)) } }

  /**
   * Offers Sift Notif held per shop in [from, to): `decision IN ('held','snoozed')`, plain notifications only (not
   * chats, not group summaries), not an offer inside a messaging app (`rule:promo_chat`, newest revision), and never
   * an app that posts chats at all: a yes is per app, so it would let that app's chat offers ring too.
   * Typed Offer (newest revision), since a Can-wait app's posts are held too. Most held first.
   */
  fun heldOffersByShop(from: Long, to: Long): List<ShopOffers.Shop> = readableDatabase.rawQuery(
    "SELECT n.pkg, IFNULL(a.label, n.pkg), COUNT(*) FROM notifications n LEFT JOIN apps a ON a.pkg = n.pkg " +
      "JOIN revisions r ON r.id = (SELECT MAX(id) FROM revisions WHERE notification_id = n.id) " +
      "WHERE n.decision IN ('held','snoozed') AND n.first_seen >= ? AND n.first_seen < ? " +
      "AND n.kind = 'normal' AND IFNULL(r.decided_by, '') != 'rule:promo_chat' " +
      // Offers only; a Can-wait app's held posts don't make it a shop to ask about.
      "AND IFNULL(r.type, 'promo') = 'promo' " +
      // A list SQLite builds once, not a lookup per row.
      "AND n.pkg NOT IN (SELECT pkg FROM notifications WHERE kind = 'chat') " +
      "GROUP BY n.pkg ORDER BY COUNT(*) DESC, IFNULL(a.label, n.pkg)",
    arrayOf(from.toString(), to.toString()),
  ).use { c -> buildList { while (c.moveToNext()) add(ShopOffers.Shop(c.getString(0), c.getString(1), c.getInt(2))) } }

  /** These notifications as items (newest revision with a would), newest first: the frozen pick. */
  fun checkItemsByIds(ids: Collection<Long>): List<NotifItem> {
    if (ids.isEmpty()) return emptyList()
    return readableDatabase.rawQuery(
      "$ITEM_HEAD AND would IS NOT NULL) WHERE n.id IN (" + ids.joinToString(",") + ") " +
        "ORDER BY n.last_seen DESC, n.id DESC",
      null,
    ).use { c -> buildList { while (c.moveToNext()) add(item(c)) } }
  }

  /** Answers so far, by notification id: (answer, tag). */
  fun checkAnswers(ids: Collection<Long>): Map<Long, Pair<String, String?>> {
    if (ids.isEmpty()) return emptyMap()
    return readableDatabase.rawQuery(
      "SELECT id, check_answer, check_tag FROM notifications WHERE check_answer IS NOT NULL AND id IN (" +
        ids.joinToString(",") + ")",
      null,
    ).use { c -> buildMap { while (c.moveToNext()) put(c.getLong(0), c.getString(1) to c.getString(2)) } }
  }

  /** Writer thread. [answer] null clears it (and the tag). */
  fun setCheckAnswer(w: SQLiteDatabase, id: Long, answer: String?, tag: String?, now: Long) {
    w.execSQL(
      "UPDATE notifications SET check_answer = ?, check_tag = ?, check_at = ? WHERE id = ?",
      arrayOf<Any?>(answer, if (answer == null) null else tag, if (answer == null) null else now, id),
    )
  }

  /**
   * Writer thread: the ones you didn't answer one by one get [answer]: "fine" after you looked at the list (Done on
   * the screen), "passed" for "All fine" on the notification without a look. Returns how many it marked.
   */
  fun markCheckFine(w: SQLiteDatabase, ids: Collection<Long>, now: Long, answer: String): Int {
    if (ids.isEmpty()) return 0
    val st = w.compileStatement(
      "UPDATE notifications SET check_answer = ?, check_at = ? WHERE id = ? AND check_answer IS NULL",
    )
    var n = 0
    st.use {
      for (id in ids) {
        it.bindString(1, answer); it.bindLong(2, now); it.bindLong(3, id)
        n += it.executeUpdateDelete()
      }
    }
    return n
  }

  /**
   * Every answer you gave after looking: (when, mattered · fine). Not "passed" ("All fine" on the notification without
   * opening it): three blind evenings must not count as checks. Ten a day at most, so small.
   */
  fun checkAnswerLog(): List<Pair<Long, String>> = readableDatabase.rawQuery(
    "SELECT check_at, check_answer FROM notifications WHERE check_at IS NOT NULL " +
      "AND check_answer IN ('mattered', 'fine')",
    null,
  ).use { c -> buildList { while (c.moveToNext()) add(c.getLong(0) to c.getString(1)) } }

  /** When Sift Notif recorded its first notification; null on an empty record. */
  fun firstRecordedAt(): Long? = readableDatabase.rawQuery("SELECT MIN(first_seen) FROM notifications", null)
    .use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else null }

  // ---------------------------------------------------------------- helpers

  private fun insertRevision(w: SQLiteDatabase, notificationId: Long, r: RecordReq): Long {
    val s = r.s
    return w.insertOrThrow(
      "revisions", null,
      ContentValues().apply {
        put("notification_id", notificationId); put("pkg", s.pkg); put("hash", r.hash)
        put("title", s.title); put("text", s.text); put("big_text", s.bigText); put("sub_text", s.subText)
        put("summary_text", s.summaryText); put("info_text", s.infoText)
        put("text_lines", JSONArray(s.textLines).toString())
        put("conversation_title", s.conversationTitle)
        put("people", JSONArray(s.people).toString()); put("actions", JSONArray(s.actions).toString())
        put("template", s.template); put("importance", s.importance)
        put("when_ms", s.whenTime); put("post_time", s.postTime)
        put("first_seen", r.now); put("last_seen", r.now); put("update_count", 1)
        put("raw_extras", s.rawExtras)
        putClassification(this, r.cls)
        putWould(this, r)
      },
    )
  }

  private fun putClassification(v: ContentValues, c: Classification?) {
    if (c == null) return
    v.put("type", c.type.db); v.put("decided_by", c.decidedBy); v.put("confidence", c.confidence)
    v.put("cls_version", Classifier.VERSION)
  }

  private fun putWould(v: ContentValues, r: RecordReq) {
    if (r.would == null && r.ctx == null) return
    v.put("would", r.would?.action?.db); v.put("would_why", r.would?.why); v.put("ctx", r.ctx)
  }

  private fun latestRevision(w: SQLiteDatabase, notificationId: Long): Pair<Long, String>? = w.rawQuery(
    "SELECT id, hash FROM revisions WHERE notification_id = ? ORDER BY id DESC LIMIT 1",
    arrayOf(notificationId.toString()),
  ).use { c -> if (c.moveToFirst()) c.getLong(0) to c.getString(1) else null }

  private fun changes(w: SQLiteDatabase): Long =
    w.rawQuery("SELECT changes()", null).use { c -> if (c.moveToFirst()) c.getLong(0) else 0L }

  private fun lineExists(w: SQLiteDatabase, pkg: String, conv: String, m: ChatLine): Boolean =
    w.rawQuery(
      "SELECT 1 FROM messages WHERE pkg = ? AND conv_key = ? AND time = ? AND sender = ? AND text = ? LIMIT 1",
      arrayOf(pkg, conv, m.time.toString(), m.sender, m.text),
    ).use { it.moveToFirst() }

  private fun updateInPlace(w: SQLiteDatabase, id: Long, r: RecordReq) {
    val s = r.s
    w.update(
      "revisions",
      ContentValues().apply {
        put("hash", r.hash); put("title", s.title); put("text", s.text); put("big_text", s.bigText)
        put("sub_text", s.subText); put("summary_text", s.summaryText); put("info_text", s.infoText)
        put("text_lines", JSONArray(s.textLines).toString()); put("raw_extras", s.rawExtras)
        put("when_ms", s.whenTime); put("post_time", s.postTime); put("last_seen", r.now)
        putClassification(this, r.cls)
        putWould(this, r)
      },
      "id = ?", arrayOf(id.toString()),
    )
    w.execSQL("UPDATE revisions SET update_count = update_count + 1 WHERE id = ?", arrayOf<Any>(id))
  }

  private fun bumpRevision(w: SQLiteDatabase, id: Long, now: Long) {
    w.execSQL(
      "UPDATE revisions SET update_count = update_count + 1, last_seen = ? WHERE id = ?",
      arrayOf<Any>(now, id),
    )
  }

  /** Over 500 new rows on one day flags the app — nothing is dropped. */
  private fun countFlood(w: SQLiteDatabase, pkg: String, now: Long) {
    val day = dayKey(now)
    w.execSQL(
      // A new day starts the count again and clears the flag.
      "UPDATE apps SET flood_count = CASE WHEN flood_day = ? THEN flood_count + 1 ELSE 1 END, " +
        "flooding = CASE WHEN flood_day = ? THEN flooding ELSE 0 END, flood_day = ? WHERE pkg = ?",
      arrayOf<Any>(day, day, day, pkg),
    )
    w.execSQL("UPDATE apps SET flooding = 1 WHERE pkg = ? AND flood_count > $FLOOD_PER_DAY", arrayOf<Any>(pkg))
  }

  private fun insertEvent(
    w: SQLiteDatabase, at: Long, pkg: String, notificationId: Long?, revisionId: Long?,
    kind: String, reason: Int?, decision: String?,
  ) {
    w.insertOrThrow(
      "events", null,
      ContentValues().apply {
        put("at", at); put("pkg", pkg); put("notification_id", notificationId); put("revision_id", revisionId)
        put("kind", kind); put("reason", reason); put("decision", decision)
      },
    )
  }

  private fun item(c: Cursor) = NotifItem(
    id = c.getLong(0), pkg = c.getString(1), label = c.getString(2), title = c.getString(3),
    text = c.getString(4), time = c.getLong(5), decision = c.getString(6), kind = c.getString(7),
    updateCount = c.getLong(8), seen = c.getInt(9) != 0,
    type = c.getString(10), decidedBy = c.getString(11), confidence = if (c.isNull(12)) null else c.getDouble(12),
    would = c.getString(13), wouldWhy = c.getString(14), silent = c.getInt(15) != 0,
  )

  private fun longOrNull(db: SQLiteDatabase, sql: String, vararg args: String): Long? =
    db.rawQuery(sql, args).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else null }

  private fun count(db: SQLiteDatabase, sql: String, vararg args: String): Long =
    db.rawQuery(sql, args).use { c -> if (c.moveToFirst()) c.getLong(0) else 0L }

  companion object {
    const val NAME = "notif.db"

    fun columns(db: SQLiteDatabase, table: String): Set<String> =
      db.rawQuery("PRAGMA table_info($table)", null).use { c ->
        buildSet { while (c.moveToNext()) add(c.getString(c.getColumnIndexOrThrow("name"))) }
      }

    /** Each app's counts from the rows there are. */
    fun recount(w: SQLiteDatabase) = w.execSQL(
      "UPDATE apps SET total = (SELECT COUNT(*) FROM notifications n WHERE n.pkg = apps.pkg), " +
        "held = (SELECT COUNT(*) FROM notifications n WHERE n.pkg = apps.pkg AND n.decision IN ('held','snoozed'))",
    )
    /** The file's layout: bump it with a step in [onUpgrade]. */
    const val VERSION = 1

    /** A stored JSON array of strings; empty for null or anything unreadable (never fails an export). */
    fun jsonStrings(s: String?): List<String> = runCatching {
      val a = JSONArray(s ?: return emptyList())
      List(a.length()) { a.optString(it) }
    }.getOrDefault(emptyList())

    /**
     * The stale count runs on every Notifications load: a covering index instead of a scan of the rows.
     * Built by NotifCore on the writer thread (the first build reads the whole table), never in onOpen.
     */
    const val REVISIONS_CLS_INDEX =
      "CREATE INDEX IF NOT EXISTS revisions_cls ON revisions(cls_version, decided_by, type)"
    const val DAY_MS = 24 * 60 * 60_000L
    const val FLOOD_PER_DAY = 500

    /** Who removed it when Sift Notif cleared it after you opened it from Sift Notif. */
    const val OPENED_IN_SIFT = "opened_in_sift"

    /** History events for a button tapped / a reply sent in Sift Notif. */
    const val EVENT_ACTION = "action"
    const val EVENT_REPLY = "reply"

    // NotificationListenerService.REASON_* values.
    private const val REASON_CLICK = 1
    private const val REASON_CANCEL = 2
    private const val REASON_CANCEL_ALL = 3
    private const val REASON_APP_CANCEL = 8
    private const val REASON_APP_CANCEL_ALL = 9
    private const val REASON_LISTENER_CANCEL = 10
    private const val REASON_LISTENER_CANCEL_ALL = 11
    private const val REASON_GROUP_SUMMARY_CANCELED = 12
    private const val REASON_USER_STOPPED = 14
    private const val REASON_SNOOZED = 18
    private const val REASON_TIMEOUT = 19

    /** Sift Notif's own cancels are "held by Sift Notif", never "you dismissed it". */
    fun removedBy(reason: Int): String = when (reason) {
      REASON_CLICK, REASON_CANCEL, REASON_CANCEL_ALL, REASON_GROUP_SUMMARY_CANCELED, REASON_USER_STOPPED -> "you"
      REASON_APP_CANCEL, REASON_APP_CANCEL_ALL, REASON_TIMEOUT -> "app"
      REASON_LISTENER_CANCEL, REASON_LISTENER_CANCEL_ALL -> "sift"
      REASON_SNOOZED -> "snoozed"
      else -> "other"
    }

    /**
     * Who [removed] says took a row out. [held]: Sift Notif holds it, so its leaving is Sift Notif's doing, also when
     * it goes with its summary (reason 12) and also when you had just opened the key from Sift Notif ([openedInSift]).
     */
    fun leftBy(reason: Int, held: Boolean, openedInSift: Boolean): String = when {
      openedInSift && !held && reason == REASON_LISTENER_CANCEL -> OPENED_IN_SIFT
      held && reason == REASON_GROUP_SUMMARY_CANCELED -> "sift"
      else -> removedBy(reason)
    }

    /** Sift Notif kept it quiet; over `notifications n`. */
    private const val QUIET = "(n.decision IN ('held','snoozed'))"

    /** The conversation of n, whose newest revision is r; '' when it isn't a chat. */
    private const val CHAT =
      "(CASE WHEN n.kind = 'chat' THEN COALESCE(NULLIF(n.shortcut_id, ''), NULLIF(r.conversation_title, ''), r.title) " +
        "ELSE '' END)"

    /** Kept quiet as an offer, or as a post; over n and its newest revision r. */
    private const val IS_OFFER = "($QUIET AND IFNULL(r.type, 'promo') = 'promo')"
    private const val IS_POST = "($QUIET AND IFNULL(r.type, '') = 'feed')"
    private const val MATTERED = "($QUIET AND IFNULL(n.check_answer, '') = 'mattered')"

    /**
     * It made no sound of its own: its channel is below Android's "makes noise" (importance 3), or it is a
     * live update. An importance Android didn't give counts as a sound: "rang" is what the user would expect.
     */
    private const val SILENT = "(n.kind = 'live_update' OR IFNULL(r.importance, 3) < 3)"

    /** The join's subquery is left open so a caller can narrow which revision counts as the newest. */
    private const val ITEM_HEAD =
      "SELECT n.id, n.pkg, IFNULL(a.label, n.pkg), r.title, r.text, n.last_seen, n.decision, n.kind, " +
        "(SELECT SUM(update_count) FROM revisions WHERE notification_id = n.id), n.seen, " +
        "r.type, r.decided_by, r.confidence, r.would, r.would_why, $SILENT " +
        "FROM notifications n LEFT JOIN apps a ON a.pkg = n.pkg " +
        "JOIN revisions r ON r.id = (SELECT MAX(id) FROM revisions WHERE notification_id = n.id"

    private const val ITEM_SELECT = "$ITEM_HEAD)"

    /** Midnight six days ago: "the last 7 days" with today. */
    fun weekStart(): Long = Calendar.getInstance().apply {
      timeInMillis = startOfDay()
      add(Calendar.DAY_OF_MONTH, -6)
    }.timeInMillis

    fun startOfDay(): Long = Calendar.getInstance().apply {
      set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
    }.timeInMillis

    private fun dayKey(now: Long): String = Calendar.getInstance().apply { timeInMillis = now }
      .let { "%04d-%02d-%02d".format(it.get(Calendar.YEAR), it.get(Calendar.MONTH) + 1, it.get(Calendar.DAY_OF_MONTH)) }
  }
}
