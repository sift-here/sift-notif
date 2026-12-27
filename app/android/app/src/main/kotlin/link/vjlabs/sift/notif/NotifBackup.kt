package link.vjlabs.sift.notif

import android.content.Context
import android.database.Cursor
import android.database.DatabaseErrorHandler
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteStatement
import java.io.File
import java.io.FileOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream
import link.vjlabs.sift.BackupFiles
import link.vjlabs.sift.classify.T1Model
import link.vjlabs.sift.policy.Priority
import org.json.JSONObject

/**
 * The whole record, your app choices and settings as one file, and back. The file is a zip: `backup.json`
 * (which app, the format, when), `notif.db`, a copy of the record, and `words.txt`, the word model, when this phone has
 * one: it is learned from private messages, so no build that is given away can have it. Columns one side doesn't know are left out, so a
 * build with an older or a newer record reads it too; a change that breaks that raises [FORMAT].
 *
 * [restore] adds: nothing here goes, and what is here already ([BackupMatch]) doesn't come twice. All or nothing, in
 * one transaction on the writer thread. Everything here runs off the main thread.
 */
object NotifBackup {
  private const val APP = "sift-notif"
  private const val FORMAT = 1
  private const val INFO = "backup.json"
  private const val RECORD = "notif.db"
  private const val WORDS = "words.txt"
  private const val INFO_MAX = 64 * 1024

  /** Many times a real one: nothing longer is read into memory. */
  private const val WORDS_MAX = 16L * 1024 * 1024

  /** Why a file can't be used: `not_backup`, `newer`, `damaged`, `no_room`. */
  class Problem(val code: String) : Exception(code)

  class Made(val file: File, val notifications: Long)

  class Info(val madeAt: Long, val notifications: Long)

  /** [words]: a word model came along. */
  class Restored(val added: Long, val already: Long, val words: Boolean)

  /** What a restore needs to find in the file; anything else it knows is taken when it is there. */
  private val NEEDED = mapOf(
    "notifications" to setOf(
      "id", "pkg", "nkey", "kind", "first_seen", "last_seen", "decision", "seen", "removed_at", "removed_by",
    ),
    "revisions" to
      setOf("id", "notification_id", "pkg", "hash", "title", "text", "post_time", "first_seen", "last_seen"),
    "messages" to setOf("id", "pkg", "conv_key", "sender", "time", "text", "revision_id"),
    "events" to setOf("id", "at", "pkg", "notification_id", "kind", "decision"),
    "apps" to setOf("pkg", "label", "first_seen", "last_seen"),
    "meta" to setOf("k", "v"),
  )

  // ---------------------------------------------------------------- back up

  fun make(context: Context): Made {
    BackupFiles.clean(context)
    val dir = BackupFiles.dir(context)
    val size = NotifCore.db(context).sizeBytes()
    // The copy, the same again while it is packed down, and the zip.
    if (!BackupFiles.hasRoom(dir, size * 3)) throw Problem("no_room")
    val copy = File(dir, RECORD)
    val packed = File(dir, "packed.db")
    try {
      NotifCore.writeNow(context, notify = false) { d, _ -> d.copyFiles(copy) }
      val now = System.currentTimeMillis()
      val n = SQLiteDatabase.openDatabase(copy.path, null, SQLiteDatabase.OPEN_READWRITE, KEEP).use { db ->
        db.rawQuery("PRAGMA journal_mode=DELETE", null).use { it.moveToFirst() }
        // What was cleared is still in the file's free pages: a packed copy leaves it out. Android 10 and older can't
        // write that copy straight to a file; there it is packed in memory.
        runCatching { db.execSQL("VACUUM INTO '${packed.path}'") }.onFailure {
          packed.delete()
          db.execSQL("VACUUM")
        }
        long(db, "SELECT COUNT(*) FROM notifications") ?: 0L
      }
      val zip = File(dir, "backup.zip")
      ZipOutputStream(FileOutputStream(zip).buffered()).use { z ->
        z.putNextEntry(ZipEntry(INFO))
        z.write(JSONObject().put("app", APP).put("format", FORMAT).put("madeAt", now).toString().toByteArray())
        z.closeEntry()
        z.putNextEntry(ZipEntry(RECORD))
        (if (packed.exists()) packed else copy).inputStream().use { it.copyTo(z) }
        z.closeEntry()
        NotifCore.wordModel(context)?.use {
          z.putNextEntry(ZipEntry(WORDS))
          it.copyTo(z)
          z.closeEntry()
        }
      }
      return Made(zip, n)
    } finally {
      deleteRecord(copy)
      deleteRecord(packed)
    }
  }

  // ---------------------------------------------------------------- restore

  /** The file at [path] read and checked, ready for [restore]; the zip itself is deleted. */
  fun read(context: Context, path: String): Info {
    val zip = File(path)
    val to = File(BackupFiles.dir(context), RECORD)
    val words = File(to.parentFile, WORDS)
    deleteRecord(to)
    words.delete()
    try {
      val madeAt = unpack(zip, to, words)
      return open(to).use { db ->
        verify(db)
        Info(madeAt, long(db, "SELECT COUNT(*) FROM notifications") ?: 0L)
      }
    } catch (e: Exception) {
      deleteRecord(to)
      words.delete()
      throw when (e) {
        is Problem -> e
        is BackupFiles.NoRoom -> Problem("no_room")
        else -> Problem("damaged")
      }
    } finally {
      zip.delete()
    }
  }

  /** -> when it was made. */
  private fun unpack(zip: File, to: File, words: File): Long = ZipInputStream(zip.inputStream().buffered()).use { z ->
    val info = runCatching {
      check(z.nextEntry?.name == INFO)
      val head = java.io.ByteArrayOutputStream()
      val buffer = ByteArray(4096)
      while (head.size() <= INFO_MAX) {
        val n = z.read(buffer)
        if (n < 0) break
        head.write(buffer, 0, n)
      }
      JSONObject(String(head.toByteArray(), Charsets.UTF_8)).also { check(it.getString("app") == APP) }
    }.getOrElse { throw Problem("not_backup") }
    if (info.optInt("format") > FORMAT) throw Problem("newer")
    if (z.nextEntry?.name != RECORD) throw Problem("damaged")
    to.outputStream().use { BackupFiles.copy(z, it, to) }
    if (z.nextEntry?.name == WORDS) {
      words.outputStream().use { BackupFiles.copy(z, it, words) }
      val fine = words.length() <= WORDS_MAX &&
        runCatching { words.bufferedReader(Charsets.UTF_8).use { T1Model.load(it) } }.isSuccess
      if (!fine) throw Problem("damaged")
    }
    info.optLong("madeAt").takeIf { it > 0 } ?: throw Problem("damaged")
  }

  /** Read only, and a damaged file stays as it is: Android's own handler would delete it and say nothing. */
  private fun open(file: File): SQLiteDatabase = SQLiteDatabase.openDatabase(
    file.path, null, SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS, KEEP,
  )

  private val KEEP = DatabaseErrorHandler { }

  private fun verify(db: SQLiteDatabase) {
    val ok = db.rawQuery("PRAGMA quick_check(1)", null).use { it.moveToFirst() && it.getString(0) == "ok" }
    if (!ok) throw Problem("damaged")
    for ((table, columns) in NEEDED) {
      val real = long(
        db, "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = '$table' AND sql LIKE 'CREATE TABLE %'",
      )
      if (real != 1L || !NotifDb.columns(db, table).containsAll(columns)) throw Problem("damaged")
    }
  }

  /** Adds the file [read] left. */
  fun restore(context: Context): Restored {
    val file = File(BackupFiles.dir(context), RECORD)
    if (!file.exists()) throw Problem("damaged")
    val words = File(file.parentFile, WORDS)
    try {
      if (!BackupFiles.hasRoom(file.parentFile!!, file.length() * 2)) throw Problem("no_room")
      val now = System.currentTimeMillis()
      // Its last change is no later than now: a phone whose clock ran ahead can't close a row in the future.
      val closedAt = open(file).use { db -> long(db, "SELECT MAX(at) FROM events") }?.coerceAtMost(now) ?: now
      val (added, already) = open(file).use { from ->
        NotifCore.writeNow(context) { _, w -> Merge(from, w, closedAt).run() }
      }
      return Restored(added, already, words.exists() && NotifCore.takeWordModel(context, words))
    } catch (e: Exception) {
      throw e as? Problem ?: Problem(if (e is android.database.sqlite.SQLiteFullException) "no_room" else "damaged")
    } finally {
      deleteRecord(file)
      words.delete()
    }
  }

  fun drop(context: Context) = BackupFiles.clean(context)

  private fun deleteRecord(file: File) {
    for (end in listOf("", "-wal", "-shm", "-journal")) File(file.path + end).delete()
  }

  private fun long(db: SQLiteDatabase, sql: String, vararg args: String): Long? =
    db.rawQuery(sql, args).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else null }

  // ---------------------------------------------------------------- the merge (writer thread, in one transaction)

  private class Merge(private val from: SQLiteDatabase, private val w: SQLiteDatabase, private val closedAt: Long) {
    /** The columns of [table] both sides have, without [without]. */
    private fun shared(table: String, vararg without: String): List<String> {
      val theirs = NotifDb.columns(from, table)
      return NotifDb.columns(w, table).filter { it in theirs && it !in without }
    }

    private val rowColumns = shared("notifications", "id")
    private val revColumns = shared("revisions", "id", "notification_id")
    private val lineColumns = shared("messages", "id", "revision_id")
    private val eventColumns = shared("events", "id", "notification_id", "revision_id")

    private val addRow = insert("notifications", rowColumns)
    private val addRev = insert("revisions", revColumns + "notification_id")
    private val addLine = insert("messages", lineColumns + "revision_id", orIgnore = true)
    private val addEvent = insert("events", eventColumns + "notification_id" + "revision_id")

    /** Backup id to id here, of the notifications it adds and of every version it brings or that is here already. */
    private val added = HashMap<Long, Long>()
    private val revs = HashMap<Long, Long>()

    /** Of [revs], the backup ids of versions that are here already. */
    private val known = HashSet<Long>()

    /** Rows here whose end the backup knows better ([BackupMatch.newer]). */
    private val overtaken = HashSet<Long>()

    /** -> how many it added, and how many were here already. */
    fun run(): Pair<Long, Long> {
      val here = rows(w).associateBy { it.id }
      val there = rows(from).associateBy { it.id }
      val pairs = BackupMatch.pairs(here.values.toList(), there.values.toList())
      val lastHere = here.keys.maxOrNull() ?: 0L
      each(from, "notifications", rowColumns) { c, id ->
        if (id in there && id !in pairs) added[id] = addRow.from(c, columns = rowColumns.size).executeInsert()
      }
      each(from, "revisions", revColumns, "notification_id") { c, id ->
        added[c.getLong(revColumns.size + 1)]?.let { row ->
          revs[id] = addRev.from(c, row, columns = revColumns.size).executeInsert()
        }
      }
      val ends = states(w, pairs.values.toSet())
      val theirEnds = states(from, pairs.keys)
      for ((theirs, mine) in pairs) {
        if (BackupMatch.newer(ends.getValue(mine), theirEnds.getValue(theirs))) overtaken.add(mine)
      }
      for ((theirs, mine) in pairs) versions(here.getValue(mine), there.getValue(theirs))
      seenAgain()
      // One already here stays the only one.
      each(from, "messages", lineColumns, "revision_id") { c, _ ->
        revs[c.getLong(lineColumns.size + 1)]?.let { rev ->
          addLine.from(c, rev, columns = lineColumns.size).executeInsert()
        }
      }
      histories(pairs)
      overtake(pairs)
      closeOpen("id > $lastHere")
      for (id in overtaken) closeOpen("id = $id")
      times(pairs)
      apps()
      NotifDb.recount(w)
      settings()
      return added.size.toLong() to pairs.size.toLong()
    }

    private fun rows(db: SQLiteDatabase): List<BackupMatch.Row> {
      val own = HashMap<Long, MutableList<BackupMatch.Rev>>()
      each(db, "revisions", listOf("notification_id", "hash", "first_seen", "last_seen", "post_time")) { c, id ->
        own.getOrPut(c.getLong(0)) { ArrayList(1) }
          .add(BackupMatch.Rev(id, c.getString(1), c.getLong(2), c.getLong(3), c.getLong(4)))
      }
      return buildList {
        each(db, "notifications", listOf("pkg", "nkey", "first_seen", "kind")) { c, id ->
          // Without a version there is nothing to show: no list has it either.
          own[id]?.let {
            val live = c.getString(3) == NotifKind.LIVE_UPDATE.db
            add(BackupMatch.Row(id, c.getString(0), c.getString(1), c.getLong(2), live, it))
          }
        }
      }
    }

    private fun states(db: SQLiteDatabase, ids: Set<Long>): Map<Long, BackupMatch.State> {
      val out = HashMap<Long, BackupMatch.State>()
      if (ids.isNotEmpty()) each(db, "notifications", listOf("last_seen", "removed_at", "removed_by")) { c, id ->
        if (id in ids) {
          out[id] = BackupMatch.State(c.getLong(0), if (c.isNull(1)) null else c.getLong(1), c.getString(2))
        }
      }
      return out
    }

    /** One that is here too: the versions only the backup has go in their place. */
    private fun versions(here: BackupMatch.Row, there: BackupMatch.Row) {
      val same = BackupMatch.sameRevs(here.revs, there.revs)
      revs.putAll(same)
      known.addAll(same.keys)
      if (here.live) {
        // A live update is one version kept up to date: this phone's, unless the backup's went on after it.
        val mine = here.revs.last().id
        for (rev in there.revs) if (revs.putIfAbsent(rev.id, mine) == null) known.add(rev.id)
        if (here.id in overtaken && there.live) {
          val columns = revColumns - KEPT
          from.rawQuery(
            "SELECT ${columns.joinToString()} FROM revisions WHERE id = ${there.revs.last().id}", null,
          ).use { c ->
            check(c.moveToFirst())
            w.compileStatement("UPDATE revisions SET ${columns.joinToString { "$it = ?" }} WHERE id = ?")
              .use { it.from(c, mine).executeUpdateDelete() }
          }
        }
        return
      }
      val theirs = same.entries.associate { (t, h) -> h to t }
      val moves = HashMap<Long, Long>()
      for (step in BackupMatch.joined(here.revs, there.revs, same)) {
        if (step.fromBackup) {
          from.rawQuery("SELECT ${revColumns.joinToString()} FROM revisions WHERE id = ${step.rev.id}", null).use { c ->
            check(c.moveToFirst())
            revs[step.rev.id] = addRev.from(c, here.id).executeInsert()
          }
        } else {
          val moved = again("revisions", step.rev.id)
          moves[step.rev.id] = moved
          w.execSQL("UPDATE messages SET revision_id = ? WHERE revision_id = ?", arrayOf<Any>(moved, step.rev.id))
          theirs[step.rev.id]?.let { revs[it] = moved }
        }
      }
      if (moves.isEmpty()) return
      val events = w.rawQuery("SELECT id, revision_id FROM events WHERE notification_id = ${here.id}", null).use { c ->
        buildList { while (c.moveToNext()) moves[c.getLong(1)]?.let { add(c.getLong(0) to it) } }
      }
      for ((id, rev) in events) {
        w.execSQL("UPDATE events SET revision_id = ? WHERE id = ?", arrayOf<Any>(rev, id))
      }
    }

    /** A version that is here too may have come again there: last seen in either, and the higher count. */
    private fun seenAgain() {
      if (known.isEmpty() || "update_count" !in revColumns) return
      val set = w.compileStatement(
        "UPDATE revisions SET last_seen = MAX(last_seen, ?), update_count = MAX(update_count, ?) WHERE id = ?",
      )
      each(from, "revisions", listOf("last_seen", "update_count")) { c, id ->
        if (id in known) set.from(c, revs.getValue(id), columns = 2).executeUpdateDelete()
      }
    }

    /** [by]: of a "removed", how it left. */
    private class Event(val kind: String, val by: String?, val rev: BackupMatch.Rev) {
      val guessed get() = kind == "removed" && by == BackupMatch.UNKNOWN
    }

    /** What happened to added rows comes along; of the others, what this phone didn't see. */
    private fun histories(pairs: Map<Long, Long>) {
      val here = happened(w, pairs.values.toSet())
      val there = happened(from, pairs.keys)
      each(from, "events", eventColumns, "notification_id, revision_id") { c, _ ->
        added[c.getLong(eventColumns.size + 1)]?.let { addEvent(c, it) }
      }
      for ((theirs, mine) in pairs) history(mine, here[mine].orEmpty(), there[theirs].orEmpty())
    }

    /** What happened to [rows], as [BackupMatch] reads it: the same kind of thing at about the same time. */
    private fun happened(db: SQLiteDatabase, rows: Set<Long>): Map<Long, List<Event>> {
      val out = HashMap<Long, MutableList<Event>>()
      if (rows.isNotEmpty()) each(db, "events", listOf("notification_id", "kind", "at", "decision")) { c, id ->
        val row = c.getLong(0)
        if (row in rows) {
          val kind = c.getString(1)
          val at = c.getLong(2)
          // One app's "updated" is the other's "posted" when that one started later.
          val what = if (kind in ARRIVED) "arrived" else kind
          out.getOrPut(row) { ArrayList(2) }.add(Event(kind, c.getString(3), BackupMatch.Rev(id, what, at, at, at)))
        }
      }
      return out
    }

    /** The backup's history of a notification goes in between what this phone saw of it, row [mine]. */
    private fun history(mine: Long, all: List<Event>, there: List<Event>) {
      // The backup says how it went on: that nobody knew is no longer true, unless it says the same.
      val guess = all.lastOrNull()?.takeIf { last ->
        mine in overtaken && last.guessed && there.none { it.guessed && it.rev.first == last.rev.first }
      }
      if (guess != null) w.execSQL("DELETE FROM events WHERE id = ?", arrayOf<Any>(guess.rev.id))
      val here = if (guess == null) all else all - guess
      // Shown here still: that it went away later is no news.
      val last = here.maxOfOrNull { it.rev.first } ?: 0L
      val late = there.any { it.kind == "removed" && it.rev.first > last } &&
        long(w, "SELECT removed_at FROM notifications WHERE id = $mine") == null
      val news = (if (late) there.filter { it.kind != "removed" || it.rev.first <= last } else there).map { it.rev }
      val own = here.map { it.rev }
      val same = BackupMatch.sameRevs(own, news)
      val kinds = here.associate { it.rev.id to it.kind }
      for (e in there) {
        val id = same[e.rev.id] ?: continue
        if (kinds[id] == "posted" && e.kind in ARRIVED && e.kind != "posted") {
          w.execSQL("UPDATE events SET kind = ? WHERE id = ?", arrayOf<Any>(e.kind, id))
        }
      }
      for (step in BackupMatch.joined(own, news, same)) {
        if (!step.fromBackup) {
          again("events", step.rev.id)
          continue
        }
        from.rawQuery(
          "SELECT ${eventColumns.joinToString()}, id, notification_id, revision_id FROM events " +
            "WHERE id = ${step.rev.id}",
          null,
        ).use { c -> if (c.moveToFirst()) addEvent(c, mine) }
      }
    }

    /** The event the cursor is on (its columns, then id, notification_id, revision_id), onto row [row]. */
    private fun addEvent(c: Cursor, row: Long) {
      val rev = eventColumns.size + 2
      addEvent.from(c, row, if (c.isNull(rev)) null else revs[c.getLong(rev)], columns = eventColumns.size)
        .executeInsert()
    }

    /** The rows here that the backup saw longer: how they stand is the backup's, the rest is as [times] says. */
    private fun overtake(pairs: Map<Long, Long>) {
      if (overtaken.isEmpty()) return
      val columns = rowColumns.filter { it !in KEPT && it !in ANSWER }
      val set = w.compileStatement("UPDATE notifications SET ${columns.joinToString { "$it = ?" }} WHERE id = ?")
      each(from, "notifications", columns) { c, id ->
        pairs[id]?.takeIf { it in overtaken }?.let { set.from(c, it, columns = columns.size).executeUpdateDelete() }
      }
    }

    /**
     * Of the rows [which], those that showed still when the backup was made: closed, nobody knows how. The listener
     * opens them again if they show here ([NotifDb.record]).
     */
    private fun closeOpen(which: String) {
      w.execSQL(
        "INSERT INTO events(at, pkg, notification_id, kind, decision) " +
          "SELECT MAX(last_seen, $closedAt), pkg, id, 'removed', '${BackupMatch.UNKNOWN}' " +
          "FROM notifications WHERE $which AND removed_at IS NULL",
      )
      w.execSQL(
        "UPDATE notifications SET removed_at = MAX(last_seen, $closedAt), removed_by = '${BackupMatch.UNKNOWN}' " +
          "WHERE $which AND removed_at IS NULL",
      )
    }

    /** One that is here too: first and last seen in either, seen by you in either, your answer if there is none. */
    private fun times(pairs: Map<Long, Long>) {
      if (pairs.isEmpty()) return
      val set = w.compileStatement(
        "UPDATE notifications SET first_seen = MIN(first_seen, ?), last_seen = MAX(last_seen, ?), " +
          "seen = MAX(seen, ?) WHERE id = ?",
      )
      each(from, "notifications", listOf("first_seen", "last_seen", "seen")) { c, id ->
        pairs[id]?.let { set.from(c, it, columns = 3).executeUpdateDelete() }
      }
      if (!rowColumns.containsAll(ANSWER)) return
      val answer = w.compileStatement(
        "UPDATE notifications SET ${ANSWER.joinToString { "$it = ?" }} WHERE id = ? AND check_answer IS NULL",
      )
      each(from, "notifications", ANSWER) { c, id ->
        if (!c.isNull(0)) pairs[id]?.let { answer.from(c, it, columns = ANSWER.size).executeUpdateDelete() }
      }
    }

    private val ownColumns = HashMap<String, String>()

    /** Row [id] of [table] here, saved again at the end. -> its new id. */
    private fun again(table: String, id: Long): Long {
      val columns = ownColumns.getOrPut(table) { NotifDb.columns(w, table).filter { it != "id" }.joinToString() }
      w.execSQL("INSERT INTO $table($columns) SELECT $columns FROM $table WHERE id = ?", arrayOf<Any>(id))
      val new = long(w, "SELECT last_insert_rowid()")!!
      w.execSQL("DELETE FROM $table WHERE id = ?", arrayOf<Any>(id))
      return new
    }

    /** Apps the backup knows: their names and times, and your priorities, which win over anything here. */
    private fun apps() {
      val columns = shared("apps", "pkg", "total", "held", "cant_hold", "flood_day", "flood_count", "flooding")
      val add = insert("apps", listOf("pkg") + columns, orIgnore = true)
      val priorities = columns.containsAll(PRIORITY)
      from.rawQuery("SELECT ${(listOf("pkg") + columns).joinToString()} FROM apps", null).use { c ->
        while (c.moveToNext()) {
          val pkg = c.getString(0)
          if (add.from(c).executeInsert() != -1L) continue
          w.execSQL(
            "UPDATE apps SET first_seen = MIN(first_seen, ?), last_seen = MAX(last_seen, ?) WHERE pkg = ?",
            arrayOf<Any>(
              c.getLong(c.getColumnIndexOrThrow("first_seen")), c.getLong(c.getColumnIndexOrThrow("last_seen")), pkg,
            ),
          )
          if (!priorities) continue
          val (priority, by, why) = PRIORITY.map { c.getString(c.getColumnIndexOrThrow(it)) }
          if (priority == null || Priority.fromDb(priority) == null) continue
          w.execSQL(
            "UPDATE apps SET priority = ?, priority_by = ?, priority_why = ? WHERE pkg = ?" +
              (if (by == "you") "" else " AND IFNULL(priority_by, '') != 'you'"),
            arrayOf(priority, by, why, pkg),
          )
        }
      }
    }

    /** Settings as the backup has them; one it doesn't have is at its default there, so it is here too. */
    private fun settings() {
      val theirs = from.rawQuery("SELECT k, v FROM meta", null).use { c ->
        buildMap<String, String> { while (c.moveToNext()) c.getString(1)?.let { put(c.getString(0), it) } }
      }
      fun set(k: String, v: String?) =
        if (v == null) w.execSQL("DELETE FROM meta WHERE k = ?", arrayOf<Any>(k))
        else w.execSQL("INSERT OR REPLACE INTO meta(k, v) VALUES (?, ?)", arrayOf<Any>(k, v))
      for (k in SWITCHES) set(k, theirs[k]?.takeIf { it == "0" || it == "1" })
      for (k in MINUTES) set(k, theirs[k]?.takeIf { it.toIntOrNull() in 0 until 24 * 60 })
      // Shops: the backup's answers over the ones here; a shop only this phone asked about keeps its own.
      fun here(k: String) = w.rawQuery("SELECT v FROM meta WHERE k = ?", arrayOf(k))
        .use { c -> NotifCore.packages(if (c.moveToFirst()) c.getString(0) else null) }
      val asked = NotifCore.packages(theirs[NotifCore.META_OFFERS_ASKED])
      val ring = NotifCore.packages(theirs[NotifCore.META_OFFERS_RING])
      if (asked.isNotEmpty() || ring.isNotEmpty()) {
        val nowAsked = here(NotifCore.META_OFFERS_ASKED) + asked + ring
        val nowRing = here(NotifCore.META_OFFERS_RING) - asked + ring
        set(NotifCore.META_OFFERS_ASKED, nowAsked.sorted().joinToString(","))
        set(NotifCore.META_OFFERS_RING, nowRing.sorted().joinToString(","))
      }
    }

    // ---------------------------------------------------------------- copying

    private fun insert(table: String, columns: List<String>, orIgnore: Boolean = false): SQLiteStatement =
      w.compileStatement(
        "INSERT ${if (orIgnore) "OR IGNORE " else ""}INTO $table(${columns.joinToString()}) " +
          "VALUES (${columns.joinToString { "?" }})",
      )

    /**
     * [use] with each row of [table], oldest first: its [columns], then its id, then [more]. In pages: one long cursor
     * starts its query again for every 2 MB it hands out.
     */
    private inline fun each(
      db: SQLiteDatabase, table: String, columns: List<String>, more: String = "NULL", use: (Cursor, Long) -> Unit,
    ) {
      var after = Long.MIN_VALUE
      do {
        var n = 0
        db.rawQuery(
          "SELECT ${columns.joinToString()}, id, $more FROM $table WHERE id > $after ORDER BY id LIMIT $PAGE", null,
        ).use { c ->
          while (c.moveToNext()) {
            val id = c.getLong(columns.size)
            // Ids that aren't numbers (a made-up file) would give the same page for ever.
            if (id <= after) throw Problem("damaged")
            after = id
            n++
            use(c, after)
          }
        }
      } while (n == PAGE)
    }

    /** Binds the first [columns] values of the cursor's row, then [more]. */
    private fun SQLiteStatement.from(c: Cursor, vararg more: Long?, columns: Int = c.columnCount): SQLiteStatement {
      clearBindings()
      for (i in 0 until columns) {
        when (c.getType(i)) {
          Cursor.FIELD_TYPE_NULL -> bindNull(i + 1)
          Cursor.FIELD_TYPE_INTEGER -> bindLong(i + 1, c.getLong(i))
          Cursor.FIELD_TYPE_FLOAT -> bindDouble(i + 1, c.getDouble(i))
          Cursor.FIELD_TYPE_BLOB -> bindBlob(i + 1, c.getBlob(i))
          else -> bindString(i + 1, c.getString(i))
        }
      }
      for ((i, v) in more.withIndex()) if (v == null) bindNull(columns + i + 1) else bindLong(columns + i + 1, v)
      return this
    }

    private companion object {
      const val PAGE = 500
      val ARRIVED = setOf("posted", "updated", "repeat")
      val ANSWER = listOf("check_answer", "check_tag", "check_at")

      /** Never simply the backup's, where both have the row or the version: joined by a rule of their own. */
      val KEPT = setOf("first_seen", "last_seen", "seen", "update_count")
      val PRIORITY = listOf("priority", "priority_by", "priority_why")
      val SWITCHES = listOf(NotifCore.META_KEEPER, NotifCore.META_HOLD_OFFERS)
      val MINUTES = listOf(NotifCore.META_QUIET_FROM, NotifCore.META_QUIET_TO, DailyCheckNotifier.META_MINUTE)
    }
  }
}
