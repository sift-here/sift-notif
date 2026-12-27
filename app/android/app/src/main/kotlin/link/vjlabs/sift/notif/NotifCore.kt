package link.vjlabs.sift.notif

import android.content.Context
import android.content.pm.ApplicationInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.provider.Telephony
import android.telecom.TelecomManager
import android.util.Log
import link.vjlabs.sift.classify.Classifier
import link.vjlabs.sift.classify.T1Model
import link.vjlabs.sift.classify.androidCategoryName
import link.vjlabs.sift.policy.Priority
import link.vjlabs.sift.policy.guess
import java.io.File
import java.io.InputStream
import java.util.Calendar
import java.io.FileOutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean

/**
 * The notifications module's process-wide state — the database, the "hold offers" switch
 * the listener checks in memory, the storm guard, and one writer thread. The listener, the keeper
 * and NotifHost all live in Sift Notif's one process and share this.
 *
 * Decisions are made on the main thread from memory (fast); every database write goes to the
 * writer thread, drained in one transaction per batch.
 */
object NotifCore {
  private const val TAG = "SiftNotif"

  @Volatile private var appContext: Context? = null
  private var dbInstance: NotifDb? = null

  /** Sift Notif holds offers (on unless you turned it off) — read on every notification, so in memory. */
  @Volatile var holdOffers = true

  /** Shops whose clear offers ring (you let them through from the Daily check). Immutable; swapped whole. */
  @Volatile var offersRing: Set<String> = emptySet()
    private set

  /** Shops the check has asked about, either answer. Immutable; swapped whole. */
  @Volatile var offersAsked: Set<String> = emptySet()
    private set

  fun packages(v: String?): Set<String> = v.orEmpty().split(',').filter { it.isNotEmpty() }.toSet()

  /**
   * Marks [asked] as asked, adds [ring] to the shops that ring and takes the asked ones not in [ring] out of
   * it. One write on the writer thread; the in-memory sets change only after it succeeded.
   */
  fun setShopOffers(context: Context, asked: Collection<String>, ring: Collection<String>, sheetDay: String? = null) {
    val (newAsked, newRing) = writeNow(context) { d, w ->
      val nowAsked = packages(d.meta(META_OFFERS_ASKED)) + asked
      val nowRing = (packages(d.meta(META_OFFERS_RING)) - (asked.toSet() - ring.toSet())) + ring
      d.setMeta(w, META_OFFERS_ASKED, nowAsked.sorted().joinToString(","))
      d.setMeta(w, META_OFFERS_RING, nowRing.sorted().joinToString(","))
      // The check's sheet (not Settings) marks its day: one sheet a check day.
      if (sheetDay != null) d.setMeta(w, META_OFFERS_SHEET_DAY, sheetDay)
      nowAsked to nowRing
    }
    offersAsked = newAsked
    offersRing = newRing
  }

  /** Main thread only (the listener's callbacks). */
  val guard = StormGuard()

  @Volatile var listenerConnected = false

  /** The bound listener, for "hold what this app shows now". Main thread. */
  @Volatile var listener: NotifListener? = null

  private val writerThread by lazy { HandlerThread("sift-notif-writer").apply { start() } }
  val writer: Handler by lazy { Handler(writerThread.looper) }
  private val main = Handler(Looper.getMainLooper())
  private class Open(val db: NotifDb, val w: android.database.sqlite.SQLiteDatabase)

  private val writes = WriteQueue<Open>(
    transaction = { body ->
      val db = checkNotNull(dbInstance)
      val w = db.writableDatabase
      w.beginTransaction()
      try {
        body(Open(db, w))
        w.setTransactionSuccessful()
      } finally {
        w.endTransaction()
      }
    },
    endsBatch = {
      it is android.database.sqlite.SQLiteFullException || it is android.database.sqlite.SQLiteDiskIOException ||
        it is android.database.sqlite.SQLiteOutOfMemoryException ||
        it is android.database.sqlite.SQLiteDatabaseCorruptException
    },
    warn = { what, t -> Log.w(TAG, "$what: ${t.javaClass.simpleName}") },
  )
  private val drainScheduled = AtomicBoolean(false)
  private val retryScheduled = AtomicBoolean(false)
  private const val RETRY_MS = 30_000L

  /** Set by NotifHost while Sift Notif's UI is alive: "the record changed". */
  @Volatile var onChanged: (() -> Unit)? = null
  private val changedPending = AtomicBoolean(false)

  private val labels = ConcurrentHashMap<String, String>()
  private val iconsChecked: MutableSet<String> = ConcurrentHashMap.newKeySet()
  private val iconFailed: MutableSet<String> = ConcurrentHashMap.newKeySet()

  @Synchronized
  fun init(context: Context): NotifDb {
    dbInstance?.let { return it }
    val app = context.applicationContext
    appContext = app
    val db = NotifDb(app)
    dbInstance = db
    reloadPolicy(db)
    labels.putAll(db.knownLabels())
    loadClassifier(app)
    // The first build reads every revision: off the main thread, once.
    writer.post { runCatching { db.writableDatabase.execSQL(NotifDb.REVISIONS_CLS_INDEX) } }
    return db
  }

  // ---------------------------------------------------------------- Priority, context, quiet hours

  /** App priority per package, read on every notification (a guess or your choice). Missing: Normal. */
  val priorities = ConcurrentHashMap<String, Priority>()

  /** Packages whose priority you chose yourself (a Can wait of yours stays a hold for followed posts). */
  val chosenByYou: MutableSet<String> = ConcurrentHashMap.newKeySet()

  fun refreshPriorities(db: NotifDb) {
    val fresh = db.priorities()
    priorities.keys.retainAll(fresh.keys)
    priorities.putAll(fresh)
    val chosen = db.chosenByYou()
    chosenByYou.retainAll(chosen)
    chosenByYou.addAll(chosen)
  }

  /** Android's category per package; "" = checked, the app sets none (a map can't hold null). */
  val androidCategories = ConcurrentHashMap<String, String>()

  /** Quiet hours, minutes of the day (from == to: off). */
  @Volatile var quietFrom = DEFAULT_QUIET_FROM
  @Volatile var quietTo = DEFAULT_QUIET_TO

  @Volatile private var guessedDay: String? = null

  /** Priorities, quiet hours and the "hold offers" switch from the database. */
  fun reloadPolicy(db: NotifDb) {
    refreshPriorities(db)
    holdOffers = db.meta(META_HOLD_OFFERS) != "0"
    offersRing = packages(db.meta(META_OFFERS_RING))
    offersAsked = packages(db.meta(META_OFFERS_ASKED))
    quietFrom = db.meta(META_QUIET_FROM)?.toIntOrNull() ?: DEFAULT_QUIET_FROM
    quietTo = db.meta(META_QUIET_TO)?.toIntOrNull() ?: DEFAULT_QUIET_TO
    guessedDay = db.meta(META_GUESSED_DAY)
  }

  /** A backup came in: what is kept in memory is read again, and its apps get their icons. */
  fun restored(context: Context) {
    val db = db(context)
    reloadPolicy(db)
    DailyCheckNotifier.reload()
    for ((pkg, label) in db.knownLabels()) {
      // An app that isn't on this phone goes by its package here, and by its name in the backup.
      if (labels[pkg].let { it == null || it == pkg }) labels[pkg] = label
      saveIconOnce(context, pkg, null)
    }
  }

  /**
   * Android's category of [pkg], looked up once per process. A newly found one waits in
   * [unsavedCategories] so the record's write saves it once the app's row exists.
   */
  fun androidCategory(context: Context, pkg: String, info: ApplicationInfo? = null): String? {
    androidCategories[pkg]?.let { return it.ifEmpty { null } }
    if (Build.VERSION.SDK_INT < 26) return null
    // The notification carries its app's ApplicationInfo: no binder call on the post path.
    val name = runCatching {
      androidCategoryName((info?.takeIf { it.packageName == pkg } ?: context.packageManager.getApplicationInfo(pkg, 0)).category)
    }.getOrNull()
    androidCategories[pkg] = name ?: ""
    if (name != null) unsavedCategories[pkg] = name
    return name
  }

  /** Found since the last write; taken once by the write that saves it. */
  private val unsavedCategories = ConcurrentHashMap<String, String>()

  fun takeUnsavedCategory(pkg: String): String? = unsavedCategories.remove(pkg)

  /** Today's guess, at most once a day, from the post path. */
  fun guessDailyIfDue(context: Context, now: Long) {
    val today = guessKey(now)
    if (guessedDay == today) return
    guessedDay = today
    guessInBackground(context, now)
  }

  /** Low-priority thread for the guess's reads and PackageManager calls — never the writer. */
  private val guessThread by lazy {
    HandlerThread("sift-notif-guess", android.os.Process.THREAD_PRIORITY_BACKGROUND).apply { start() }
  }

  /** Work out the guesses off the writer, then queue only the small updates. */
  fun guessInBackground(context: Context, now: Long) {
    val db = db(context)
    Handler(guessThread.looper).post {
      try {
        val guesses = computeGuesses(context, db, now)
        write(context) { d, w -> applyGuesses(d, w, guesses, now) }
      } catch (t: Throwable) {
        // Let the next notification try again today.
        guessedDay = null
        Log.w(TAG, "guess failed: ${t.javaClass.simpleName}")
      }
    }
  }

  /** One app's guess with the category to store (null: unchanged). */
  class AppGuess(val pkg: String, val guess: link.vjlabs.sift.policy.Guess, val newCategory: String?)

  /** Every app not set by you — reads and PackageManager only; any thread but the writer. */
  fun computeGuesses(context: Context, db: NotifDb, now: Long): List<AppGuess> {
    val mix = db.typeMix(now - 14 * NotifDb.DAY_MS)
    val phone = phoneApps(context)
    return db.guessable().map { (pkg, stored) ->
      val cat = androidCategory(context, pkg) ?: stored
      AppGuess(pkg, guess(mix[pkg], pkg in phone, cat), cat?.takeIf { it != stored })
    }
  }

  /** Writer thread: store the guesses (never over a choice of yours — the SQL checks), refresh the cache. */
  fun applyGuesses(db: NotifDb, w: android.database.sqlite.SQLiteDatabase, guesses: List<AppGuess>, now: Long) {
    // An app this moves to Can wait is noted, so home can say it. The guesses were worked out a moment ago:
    // one you chose for since then keeps your choice, so it isn't a move.
    val before = db.priorities()
    val yours = db.chosenByYou()
    val after = guesses.filter { it.pkg !in yours }.associate { it.pkg to it.guess.priority }
    val moves = Moves.decode(db.meta(META_MOVES))
    val moved = Moves.afterGuess(moves, before, after, now)
    if (moved != moves) db.setMeta(w, META_MOVES, Moves.encode(moved))
    for (g in guesses) {
      g.newCategory?.let { db.setAndroidCategory(w, g.pkg, it) }
      unsavedCategories.remove(g.pkg)
      db.setGuess(w, g.pkg, g.guess)
    }
    val day = guessKey(now)
    db.setMeta(w, META_GUESSED_DAY, day)
    guessedDay = day
    refreshPriorities(db)
  }

  /** The notes about apps Sift Notif moved, changed in one write. */
  fun changeMoves(context: Context, change: (List<Moves.Move>) -> List<Moves.Move>) {
    val moves = Moves.decode(db(context).meta(META_MOVES))
    if (change(moves) == moves) return
    writeNow(context, notify = false) { d, w -> d.setMeta(w, META_MOVES, Moves.encode(change(Moves.decode(d.meta(META_MOVES))))) }
  }

  private fun phoneApps(context: Context): Set<String> = buildSet {
    add(context.packageName)
    addAll(listOf("com.android.phone", "com.android.server.telecom", "com.google.android.dialer"))
    runCatching { context.getSystemService(TelecomManager::class.java)?.defaultDialerPackage }.getOrNull()?.let(::add)
    runCatching { Telephony.Sms.getDefaultSmsPackage(context) }.getOrNull()?.let(::add)
  }

  private fun dayOf(now: Long): String =
    Calendar.getInstance().apply { timeInMillis = now }.let {
      "%04d-%02d-%02d".format(it.get(Calendar.YEAR), it.get(Calendar.MONTH) + 1, it.get(Calendar.DAY_OF_MONTH))
    }

  /**
   * The day plus the guess rules' version, so a new way of guessing re-guesses on the first notification
   * after the update instead of waiting for tomorrow. Bump [GUESS_RULES] when `guess()` changes.
   */
  private fun guessKey(now: Long): String = dayOf(now) + "/" + GUESS_RULES

  /**
   * Never guessed, guessed under older rules (so Apps shows the new guesses even before the
   * first notification after the update), or some app has no priority yet (new, or imported).
   */
  fun guessNeeded(db: NotifDb): Boolean {
    val day = db.meta(META_GUESSED_DAY) ?: return true
    return !day.endsWith("/$GUESS_RULES") || db.unguessedExists()
  }

  /**
   * Rules work at once; the letter-pattern model (~0.8 MB text, ~80 ms) loads on its own
   * low-priority thread and is swapped in when ready — never on the main or writer thread. A build
   * without `assets/classifier/t1.txt` stays rules-only: this project has none (see the README).
   */
  @Volatile var classifier: Classifier = Classifier(null)
    private set
  @Volatile var modelNgrams = 0
    private set
  private val classifierLoading = AtomicBoolean(false)

  private fun loadClassifier(app: Context) {
    if (!classifierLoading.compareAndSet(false, true)) return
    Thread({
      android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_BACKGROUND)
      val model = runCatching { broughtModel(app).bufferedReader(Charsets.UTF_8).use { T1Model.load(it) } }.getOrNull()
        ?: runCatching {
          app.assets.open("classifier/t1.txt").bufferedReader(Charsets.UTF_8).use { T1Model.load(it) }
        }.getOrNull()
      if (model != null) {
        modelNgrams = model.size
        classifier = Classifier(model)
      }
      modelLoadDone = true
    }, "sift-classifier").apply { isDaemon = true }.start()
  }

  /** The load attempt finished (model in, or no model in this build). */
  @Volatile var modelLoadDone = false
    private set

  /** The model a restore brought; it goes before the build's own. */
  private fun broughtModel(app: Context) = File(app.filesDir, "word_model.txt")

  /** The model in use, for a backup; null when there is none. */
  fun wordModel(context: Context): InputStream? = runCatching { broughtModel(context).inputStream() }.getOrNull()
    ?: runCatching { context.assets.open("classifier/t1.txt") }.getOrNull()

  /** [from], checked already, is the model from now on. False: it couldn't be put in place. */
  fun takeWordModel(context: Context, from: File): Boolean {
    val app = context.applicationContext
    if (!from.renameTo(broughtModel(app))) return false
    modelLoadDone = false
    classifierLoading.set(false)
    loadClassifier(app)
    return true
  }

  fun db(context: Context): NotifDb = dbInstance ?: init(context)

  /** Queue a write; batches run ~300 ms apart on the writer thread. */
  fun write(context: Context, op: (NotifDb, android.database.sqlite.SQLiteDatabase) -> Unit) {
    db(context)
    writes.add({ o -> op(o.db, o.w) })
    if (drainScheduled.compareAndSet(false, true)) writer.postDelayed({ drain() }, 300)
  }

  /**
   * Runs [op] on the writer thread after queued writes and waits — for Pigeon calls that must see their own write.
   * [notify] false: nothing you see changed, so Sift Notif's screens aren't told to reload.
   */
  fun <T> writeNow(
    context: Context, notify: Boolean = true, op: (NotifDb, android.database.sqlite.SQLiteDatabase) -> T,
  ): T {
    val db = db(context)
    if (Looper.myLooper() == writer.looper) return db.writableDatabase.let { w -> op(db, w) }
    val lock = Object()
    var result: Result<T>? = null
    writer.post {
      runCatching { drain() }
      val r = runCatching {
        val w = db.writableDatabase
        w.beginTransaction()
        try { op(db, w).also { w.setTransactionSuccessful() } } finally { w.endTransaction() }
      }
      synchronized(lock) { result = r; lock.notifyAll() }
    }
    synchronized(lock) { while (result == null) lock.wait() }
    if (notify) changed()
    return result!!.getOrThrow()
  }

  /**
   * Anything thrown while saving (full disk, corrupt file) would kill the writer thread and the whole app on every
   * notification after it: [WriteQueue] logs the class only and keeps going.
   */
  private fun drain() {
    drainScheduled.set(false)
    if (dbInstance == null || writes.isEmpty) return
    val saved = writes.drain()
    // Something still has to be saved, and there may be no other notification for a while.
    if (!writes.isEmpty && retryScheduled.compareAndSet(false, true)) {
      writer.postDelayed({ retryScheduled.set(false); drain() }, RETRY_MS)
    }
    if (!saved) return
    changed()
    val app = appContext ?: return
    NotifKeeper.refreshSoon(app)
  }

  /**
   * Writes [op] now (with anything queued) and then runs [after] on the writer thread — a held
   * notification is in the record before it leaves the shade. [failed] instead when it could not be saved (a full
   * phone, say): true gives it up, false has it saved later, by [late] ([WriteQueue.add]).
   */
  fun writeThen(
    context: Context, op: (NotifDb, android.database.sqlite.SQLiteDatabase) -> Unit, after: () -> Unit,
    failed: () -> Boolean, late: (NotifDb, android.database.sqlite.SQLiteDatabase) -> Unit,
  ) {
    db(context)
    writes.add({ o -> op(o.db, o.w) }, after, failed, { o -> late(o.db, o.w) })
    writer.post { drain() }
  }

  /** Debounced "record changed" to Dart, on the main thread. */
  private fun changed() {
    if (onChanged == null) return
    if (changedPending.compareAndSet(false, true)) {
      main.postDelayed({
        changedPending.set(false)
        onChanged?.invoke()
      }, 500)
    }
  }

  fun label(context: Context, pkg: String, info: ApplicationInfo?): String {
    labels[pkg]?.let { return it }
    val pm = context.packageManager
    val name = runCatching { (info ?: pm.getApplicationInfo(pkg, 0)).loadLabel(pm).toString() }
      .getOrNull()?.takeIf { it.isNotBlank() } ?: pkg
    labels[pkg] = name
    return name
  }

  fun iconFile(context: Context, pkg: String): File = File(File(context.filesDir, "notif-icons"), "$pkg.png")

  fun iconPath(context: Context, pkg: String): String? = iconFile(context, pkg).takeIf { it.exists() }?.path

  /**
   * Saves a small PNG of the app's icon once (writer thread), for Sift Notif's lists and the keeper.
   * Called when an app posts (with its own ApplicationInfo) and for apps added by Import / the
   * Hold switch that haven't posted yet (looked up by package — launcher apps are visible).
   */
  fun saveIconOnce(context: Context, pkg: String, info: ApplicationInfo?) {
    // A package that failed by name is retried only when it posts (with its own info), never on
    // every Apps refresh.
    if (!iconsChecked.add(pkg) && (info == null || !iconFailed.remove(pkg))) return
    writer.post {
      if (iconFile(context, pkg).exists()) return@post
      val saved = drawIcon(context, pkg, info)
      // Not visible by package name: try again when the app posts (its notification carries it).
      if (!saved && info == null) iconFailed.add(pkg)
      if (saved) changed()
    }
  }

  /** Draws a 96 px PNG; written to a temp file and renamed, so two threads never leave half a file. */
  private fun drawIcon(context: Context, pkg: String, info: ApplicationInfo?): Boolean {
    val f = iconFile(context, pkg)
    val tmp = File(f.parentFile, "$pkg.${Thread.currentThread().id}.tmp")
    return try {
      runCatching {
        val pm = context.packageManager
        val d = (info ?: pm.getApplicationInfo(pkg, 0)).loadIcon(pm)
        val size = 96
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        d.setBounds(0, 0, size, size)
        d.draw(Canvas(bmp))
        f.parentFile?.mkdirs()
        FileOutputStream(tmp).use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
        check(tmp.renameTo(f) || f.exists()) { "rename" }
      }.isSuccess
    } finally {
      tmp.delete()
    }
  }

  fun keeperEnabled(context: Context): Boolean = db(context).meta(META_KEEPER) != "0"

  const val META_KEEPER = "keeper_enabled"
  const val META_TEST_SEEN = "test_seen_at"
  const val META_LAST_EVENT = "last_event_at"
  const val META_QUIET_FROM = "quiet_from"
  const val META_QUIET_TO = "quiet_to"
  const val META_GUESSED_DAY = "priority_guessed_day"
  /** Apps Sift Notif moved to Can wait by itself ([Moves]). */
  const val META_MOVES = "guess_moves"
  /** "0" = you turned holding offers off; missing or anything else = on. */
  const val META_HOLD_OFFERS = "hold_offers"
  /** Comma-separated packages: shops whose clear offers ring / shops the check asked about. */
  const val META_OFFERS_RING = "offers_ring"
  const val META_OFFERS_ASKED = "offers_asked"
  /** The check day whose sheet was saved (one sheet a check day). */
  const val META_OFFERS_SHEET_DAY = "offers_sheet_day"
  /** Bump it when `guess()` changes: every app is guessed again. */
  const val GUESS_RULES = 4
  const val DEFAULT_QUIET_FROM = 23 * 60
  const val DEFAULT_QUIET_TO = 7 * 60
}
