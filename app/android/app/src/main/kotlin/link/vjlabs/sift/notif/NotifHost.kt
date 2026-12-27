package link.vjlabs.sift.notif

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import link.vjlabs.sift.R
import link.vjlabs.sift.classify.Classifier
import link.vjlabs.sift.classify.JudgeIn
import link.vjlabs.sift.classify.judge
import link.vjlabs.sift.classify.savedContact
import link.vjlabs.sift.policy.DailyCheck
import link.vjlabs.sift.policy.Priority
import link.vjlabs.sift.policy.ShopOffers

/**
 * Dart's window onto the notifications module — reads of notif.db, rules, setup checks
 * and the buttons that open the right Android settings page.
 */
class NotifHost(private val activity: Activity, changeApi: NotifChangeApi) : NotifHostApi {
  private val app: Context = activity.applicationContext
  private val db = NotifCore.init(app)

  private val onChanged: () -> Unit = { changeApi.onNotifChanged {} }

  init {
    NotifCore.onChanged = onChanged
  }

  /** Only clears the hook if it is still ours — a duplicate activity closing must not cut the live one off. */
  fun dispose() {
    if (NotifCore.onChanged === onChanged) NotifCore.onChanged = null
  }

  override fun status(): NotifStatus {
    val granted = accessGranted()
    return NotifStatus(
      accessGranted = granted,
      listenerConnected = NotifCore.listenerConnected,
      batteryUnrestricted = app.getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(app.packageName),
      isXiaomi = isXiaomi(),
      restrictedSettingsLikely = Build.VERSION.SDK_INT >= 33 && !granted,
      keeperEnabled = NotifCore.keeperEnabled(app),
      holdOffers = NotifCore.holdOffers,
      heldToday = db.heldToday(),
      savedToday = db.savedToday(),
      recordBytes = db.sizeBytes(),
      lastEventAt = db.meta(NotifCore.META_LAST_EVENT)?.toLongOrNull(),
      testSeenAt = db.meta(NotifCore.META_TEST_SEEN)?.toLongOrNull(),
    )
  }

  /** Apps without an icon yet (imported, not posted since) get one saved; the screen refreshes. */
  override fun apps(): List<NotifAppRow> = db.apps { NotifCore.iconPath(app, it) }.also { rows ->
    rows.filter { it.iconPath == null }.forEach { NotifCore.saveIconOnce(app, it.pkg, null) }
  }

  /** The one switch. What is held stays held; the storm guard starts fresh either way. */
  override fun setHoldOffers(on: Boolean) {
    NotifCore.writeNow(app) { d, w ->
      d.setMeta(w, NotifCore.META_HOLD_OFFERS, if (on) "1" else "0")
      // A fresh choice clears the storm guard's "can't be held" marks.
      w.execSQL("UPDATE apps SET cant_hold = 0")
    }
    NotifCore.holdOffers = on
    activity.runOnUiThread { NotifCore.guard.reset() }
  }

  /** Insights — type counts (today, 7 days) and whether the model is in this build. */
  override fun insights(): NotifInsights {
    val today = NotifDb.startOfDay()
    val week = NotifDb.weekStart()
    return NotifInsights(
      modelLoaded = NotifCore.modelNgrams > 0, ngrams = NotifCore.modelNgrams.toLong(),
      today = db.typeCounts(today), week = db.typeCounts(week),
      todayCounts = db.counts(today), weekCounts = db.counts(week),
      version = Classifier.VERSION, stale = db.staleCount(Classifier.VERSION, NotifCore.modelNgrams > 0),
    )
  }

  /** Runs the first guess if none was made (or an app has no priority yet), then lists. */
  override fun priorities(): List<NotifPriorityRow> {
    if (NotifCore.guessNeeded(db)) {
      // Worked out here (Pigeon's background queue); the writer only stores it. A failed guess still lists the
      // apps as they are (a new rules version must never leave Apps unable to open).
      runCatching {
        val now = System.currentTimeMillis()
        val guesses = NotifCore.computeGuesses(app, db, now)
        NotifCore.writeNow(app) { d, w -> NotifCore.applyGuesses(d, w, guesses, now) }
      }
    }
    return db.priorityRows { NotifCore.iconPath(app, it) }.also { rows ->
      rows.filter { it.iconPath == null }.forEach { NotifCore.saveIconOnce(app, it.pkg, null) }
    }
  }

  override fun setPriority(pkgs: List<String>, priority: String) {
    val p = Priority.fromDb(priority) ?: return
    val now = System.currentTimeMillis()
    NotifCore.writeNow(app) { d, w -> d.setPriority(w, pkgs, p, { NotifCore.label(app, it, null) }, now) }
    for (pkg in pkgs) NotifCore.priorities[pkg] = p
    NotifCore.chosenByYou.addAll(pkgs)
    // You chose, so the note about Sift Notif's own move has had its answer.
    NotifCore.changeMoves(app) { Moves.done(it, pkgs) }
  }

  /** Undo on a move: the rows as they were, a guess as a guess. */
  override fun restorePriorities(rows: List<NotifPriorityRow>) = NotifCore.writeNow(app) { d, w ->
    for (r in rows) {
      val p = Priority.fromDb(r.priority) ?: continue
      d.restorePriority(w, r.pkg, p, if (r.priorityBy == "you") "you" else "guess", r.priorityWhy)
    }
    NotifCore.refreshPriorities(d)
  }

  // The app Sift Notif moved to Can wait by itself.

  override fun lastMove(): NotifMove? {
    // With Hold offers off nothing is kept quiet: the note would not be true. It waits.
    if (!NotifCore.holdOffers) return null
    val move = Moves.current(Moves.decode(db.meta(NotifCore.META_MOVES)), NotifDb.startOfDay()) ?: return null
    // Read from the row, not the note: you may have chosen for it since.
    if (NotifCore.priorities[move.pkg] != Priority.LATER || move.pkg in NotifCore.chosenByYou) {
      NotifCore.changeMoves(app) { Moves.done(it, listOf(move.pkg)) }
      return null
    }
    if (move.seen == 0L) {
      val now = System.currentTimeMillis()
      NotifCore.changeMoves(app) { Moves.seen(it, move.pkg, now) }
    }
    val (posts, people) = db.moveCounts(move.pkg)
    return NotifMove(
      pkg = move.pkg, label = NotifCore.label(app, move.pkg, null), movedAt = move.at, postsRang = posts,
      peopleQuiet = people, iconPath = NotifCore.iconPath(app, move.pkg),
    )
  }

  override fun dropMove(pkg: String) = NotifCore.changeMoves(app) { Moves.done(it, listOf(pkg)) }

  override fun quietHours(): NotifQuietHours = NotifQuietHours(
    fromMin = db.meta(NotifCore.META_QUIET_FROM)?.toLongOrNull() ?: NotifCore.DEFAULT_QUIET_FROM.toLong(),
    toMin = db.meta(NotifCore.META_QUIET_TO)?.toLongOrNull() ?: NotifCore.DEFAULT_QUIET_TO.toLong(),
  )

  override fun setQuietHours(q: NotifQuietHours) {
    val from = q.fromMin.coerceIn(0L, 1439L)
    val to = q.toMin.coerceIn(0L, 1439L)
    NotifCore.writeNow(app) { d, w ->
      d.setMeta(w, NotifCore.META_QUIET_FROM, from.toString())
      d.setMeta(w, NotifCore.META_QUIET_TO, to.toString())
    }
    NotifCore.quietFrom = from.toInt()
    NotifCore.quietTo = to.toInt()
  }

  override fun itemsOf(what: String, since: Long, limit: Long): List<NotifItem> = db.itemsOf(what, since, limit)

  override fun shopItems(pkgs: List<String>, today: Boolean, limit: Long): List<NotifItem> =
    db.shopItems(pkgs, today, limit)

  override fun itemsOfType(type: String, since: Long, limit: Long): List<NotifItem> =
    db.itemsOfType(type, since, limit)

  /**
   * Re-runs today's classifier on up to [RERUN_BATCH] saved revisions after [afterId], oldest
   * first: type, "would" and context, each as it was at the revision's time of day, with today's
   * priorities. Everything is worked out here on Pigeon's background queue (Android category lookups
   * included); the writer only stores the answers, in one short transaction. Dart loops from `lastId`
   * until `remaining` is 0, so other screens' calls fit in between.
   */
  override fun reclassify(afterId: Long): ReclassifyProgress {
    val deadline = System.currentTimeMillis() + 5_000
    while (!NotifCore.modelLoadDone && System.currentTimeMillis() < deadline) Thread.sleep(50)
    // Without the model most rows would be stamped "none" at the new version for good.
    check(NotifCore.modelLoadDone) { "classifier still loading" }
    if (afterId == 0L) {
      // A re-run starts from fresh app priorities, so a changed guess (Gmail out of Can wait) counts at
      // once instead of after the next day's re-guess. Reads here, one small write; never over a choice of yours.
      // A failed guess must not fail the re-run: it goes on with the priorities it has.
      runCatching {
        val now = System.currentTimeMillis()
        val guesses = NotifCore.computeGuesses(app, db, now)
        NotifCore.writeNow(app) { d, w -> NotifCore.applyGuesses(d, w, guesses, now) }
      }
    }
    val rows = db.reclassifyRows(afterId, RERUN_BATCH)
    if (rows.isEmpty()) return ReclassifyProgress(notifications = 0, changed = 0, done = 0, lastId = afterId, remaining = 0)
    val classifier = NotifCore.classifier
    val quietFrom = NotifCore.quietFrom
    val quietTo = NotifCore.quietTo
    val categories = HashMap<String, String?>()
    val answers = rows.mapNotNull { r ->
      // Live kinds aren't recorded, so none should be here; skip anything else the same way.
      if (r.kind != NotifKind.NORMAL.db && r.kind != NotifKind.CHAT.db && r.kind != NotifKind.LIVE_UPDATE.db) {
        return@mapNotNull null
      }
      val category = categories.getOrPut(r.pkg) { NotifCore.androidCategory(app, r.pkg) }
      val j = judge(
        classifier,
        JudgeIn(
          label = r.label, title = r.title, text = r.text, bigText = r.bigText, conversation = r.conversation,
          isChat = r.kind == NotifKind.CHAT.db, isLiveUpdate = r.kind == NotifKind.LIVE_UPDATE.db,
          channelId = r.channelId, channelName = r.channelName, isGroup = r.isGroup,
          androidCategory = category, priority = NotifCore.priorities[r.pkg] ?: Priority.NORMAL,
          at = r.firstSeen, quietAt = r.lastSeen, quietFrom = quietFrom, quietTo = quietTo,
          savedContact = if (r.kind == NotifKind.CHAT.db && Build.VERSION.SDK_INT >= 28) {
            savedContact(r.pkg) { r.savedContact }
          } else null,
          priorityChosen = r.pkg in NotifCore.chosenByYou,
          offersRing = r.kind != NotifKind.CHAT.db && r.pkg in NotifCore.offersRing,
        ),
      )
      NotifDb.Reclassified(r.id, r.lastSeen, j.cls, j.would, j.ctx)
    }
    NotifCore.writeNow(app) { d, w -> d.setReclassified(w, answers) }
    val last = rows.last().id
    // Each notification once, by its newest revision: what Sift Notif would do now against what it would have.
    val newest = rows.filter { it.newest }.associateBy { it.id }
    val changed = answers.count { a -> newest[a.id]?.let { it.would != null && it.would != a.would?.action?.db } == true }
    return ReclassifyProgress(
      done = rows.size.toLong(), lastId = last, remaining = db.revisionsAfterCount(last),
      notifications = newest.size.toLong(), changed = changed.toLong(),
    )
  }

  override fun selfCheck(since: Long): List<NotifSelfCheckCell> =
    db.selfCheck(since).map { NotifSelfCheckCell(it.would, it.outcome, it.count) }

  override fun wouldRegrets(since: Long, limit: Long): List<NotifItem> = db.wouldRegrets(since, limit)

  // The daily check.

  override fun checkItems(): List<NotifCheckItem> {
    val items = DailyCheckNotifier.today(db, System.currentTimeMillis())
    val answers = db.checkAnswers(items.map { it.id })
    return items.map { NotifCheckItem(it, answers[it.id]?.first, answers[it.id]?.second) }
  }

  override fun answerCheck(id: Long, answer: String?, tag: String?) {
    // An unknown value is a bug on the Dart side: fail loudly instead of clearing a saved answer.
    require(answer == null || answer == DailyCheck.MATTERED || answer == DailyCheck.FINE) { "bad answer" }
    require(tag == null || tag in DailyCheck.TAGS) { "bad tag" }
    val now = System.currentTimeMillis()
    NotifCore.writeNow(app) { d, w -> d.setCheckAnswer(w, id, answer, tag, now) }
  }

  // Done on the check screen: you saw the list, so the rest were fine.
  override fun finishCheck(ids: List<Long>) =
    DailyCheckNotifier.finish(app, ids, System.currentTimeMillis(), looked = true)

  // Asking once about a shop's offers.

  override fun shopOfferQuestions(): List<ShopOfferQuestion> {
    if (!NotifCore.holdOffers) return emptyList()
    val from = DailyCheckNotifier.servedDayStart(db, System.currentTimeMillis())
    val day = DailyCheck.dayKey(from)
    // At most one sheet a check day: a Done before the check time keeps tonight's check.
    if (db.meta(NotifCore.META_OFFERS_SHEET_DAY) == day) return emptyList()
    // The next day start, not +24 h, so a day with a clock change still ends at 04:00.
    val to = DailyCheck.dayStart(from + NotifDb.DAY_MS + 2 * 3_600_000L)
    val held = db.heldOffersByShop(from, to)
    return ShopOffers.questions(held, NotifCore.offersAsked, NotifCore.offersRing).map {
      // A shop whose apps row is gone has only its package as a label: ask Android for its name.
      val label = if (it.label == it.pkg) NotifCore.label(app, it.pkg, null) else it.label
      ShopOfferQuestion(it.pkg, label, it.held.toLong(), day)
    }
  }

  // The day comes from the questions, read before Done: after a morning Done for last night, "the served day" is
  // already today, and saving that would hide tonight's sheet.
  override fun setShopOffers(asked: List<String>, ring: List<String>, sheetDay: String?) =
    NotifCore.setShopOffers(app, asked, ring, sheetDay)

  override fun shopsAsked(): List<ShopOfferAnswer> {
    val ring = NotifCore.offersRing
    return NotifCore.offersAsked.map { pkg -> ShopOfferAnswer(pkg, NotifCore.label(app, pkg, null), pkg in ring) }
      .sortedBy { it.label.lowercase() }
  }

  override fun checkStatus(): NotifCheckStatus {
    val now = System.currentTimeMillis()
    val log = db.checkAnswerLog()
    val (days, mattered) = DailyCheck.answerStats(log)
    val week = log.filter { it.first >= now - 7 * NotifDb.DAY_MS }
    val today = DailyCheckNotifier.today(db, now)
    val answered = db.checkAnswers(today.map { it.id }).size
    val minute = db.meta(DailyCheckNotifier.META_MINUTE)?.toIntOrNull() ?: DailyCheck.DEFAULT_CHECK_MINUTE
    // The same 14 days as the self-check (from midnight 13 days back).
    val since = java.util.Calendar.getInstance().apply {
      timeInMillis = now
      set(java.util.Calendar.HOUR_OF_DAY, 0); set(java.util.Calendar.MINUTE, 0)
      set(java.util.Calendar.SECOND, 0); set(java.util.Calendar.MILLISECOND, 0)
      add(java.util.Calendar.DAY_OF_MONTH, -13)
    }.timeInMillis
    val (fDays, fAnswered, fMattered) = DailyCheck.windowStats(log, since)
    // A version mismatch only: rows typed while the model was loading (after every restart) would show
    // "re-sort" for a handful of rows.
    val stale = db.staleCount(Classifier.VERSION, false)
    return NotifCheckStatus(
      firstRecordedAt = db.firstRecordedAt(), checkDays = days.toLong(), recentMattered = mattered.toLong(),
      checkMinute = minute.toLong(), pickedToday = today.size.toLong(), answeredToday = answered.toLong(),
      weekAnswered = week.size.toLong(), weekMattered = week.count { it.second == DailyCheck.MATTERED }.toLong(),
      notifAllowed = DailyCheckNotifier.allowed(app),
      staleCount = stale, savedTotal = if (stale > 0) db.savedTotal() else 0L,
      due = DailyCheckNotifier.waiting(db, now, minute, open = today.size - answered),
      fortnightDays = fDays.toLong(), fortnightAnswered = fAnswered.toLong(), fortnightMattered = fMattered.toLong(),
    )
  }

  override fun setCheckMinute(minute: Long) = DailyCheckNotifier.setMinute(app, minute.toInt())

  /** Home's list: cells from the database, rows from [homeRows]. */
  override fun home(quietOnly: Boolean): NotifHome {
    val (today, earlier) = db.homeCells(quietOnly).partition { it.today }
    fun rows(cells: List<HomeCell>) = homeRows(cells).map { (c, shops, pkgs) ->
      NotifHomeRow(
        pkg = c.pkg, label = c.label, id = c.id, title = c.title, text = c.text, lastTime = c.lastTime,
        count = c.count, offers = c.offers, posts = c.posts, chat = c.chat.isNotEmpty(), quiet = c.quiet,
        silent = c.silent, shops = shops, shopPkgs = pkgs, iconPath = NotifCore.iconPath(app, c.pkg),
      )
    }
    return NotifHome(quietToday = db.heldToday(), today = rows(today), earlier = rows(earlier))
  }

  override fun items(pkg: String, heldOnly: Boolean, beforeTime: Long?, limit: Long): List<NotifItem> =
    db.items(pkg, heldOnly, beforeTime, limit)

  override fun detail(id: Long): NotifDetail? = db.detail(id)

  override fun markSeen(pkg: String?) {
    NotifCore.writeNow(app) { d, w -> d.markSeen(w, pkg) }
    NotifKeeper.refreshSoon(app)
  }

  // A notification's own buttons and tap, while it is live (looked up again at every call).

  override fun live(id: Long): NotifLive? = LiveNotif.live(db, id)

  override fun fireAction(id: Long, position: Long, title: String, reply: String?): String =
    LiveNotif.fireAction(activity, db, id, position.toInt(), title, reply)

  override fun openNotification(id: Long): String = LiveNotif.openNotification(activity, db, id)

  override fun openApp(pkg: String): Boolean {
    val intent = app.packageManager.getLaunchIntentForPackage(pkg) ?: return false
    return runCatching { activity.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); true }.getOrDefault(false)
  }

  override fun clear(pkg: String?, beforeTime: Long?): Long {
    val n = NotifCore.writeNow(app) { d, w -> d.clear(w, pkg, beforeTime) }
    NotifKeeper.refreshSoon(app)
    return n
  }

  override fun countToClear(pkg: String?, beforeTime: Long?): Long = db.countToClear(pkg, beforeTime)

  override fun revisionsAfter(afterId: Long, limit: Long): List<RawRevision> = db.revisionsAfter(afterId, limit)

  // Back up and restore. The file screens are BackupFiles', asked from Dart.

  override fun makeBackup(): NotifBackupMade = problems {
    NotifBackup.make(app).let { NotifBackupMade(it.file.path, it.notifications) }
  }

  override fun readBackup(path: String): NotifBackupInfo = problems {
    NotifBackup.read(app, path).let { NotifBackupInfo(it.madeAt, it.notifications) }
  }

  override fun restoreBackup(): NotifRestored = problems {
    val r = NotifBackup.restore(app)
    NotifCore.restored(app)
    activity.runOnUiThread { NotifCore.guard.reset() }
    if (NotifCore.keeperEnabled(app)) NotifKeeper.startIfEnabled(activity) else NotifKeeper.stop(app)
    NotifKeeper.refreshSoon(app)
    NotifRestored(r.added, r.already, r.words)
  }

  override fun dropBackup() = NotifBackup.drop(app)

  private fun <T> problems(work: () -> T): T = try {
    work()
  } catch (e: NotifBackup.Problem) {
    throw FlutterError(e.code)
  }

  override fun exportDir(): String = (app.getExternalFilesDir(null) ?: app.filesDir).path

  override fun setKeeperEnabled(enabled: Boolean) {
    NotifCore.writeNow(app) { d, w -> d.setMeta(w, NotifCore.META_KEEPER, if (enabled) "1" else "0") }
    if (enabled) NotifKeeper.startIfEnabled(activity) else NotifKeeper.stop(app)
  }

  override fun openNotificationAccess() {
    val component = ComponentName(app, NotifListener::class.java)
    val detail = if (Build.VERSION.SDK_INT >= 30) {
      Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS)
        .putExtra(Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME, component.flattenToString())
    } else null
    open(detail, Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
  }

  override fun openAppInfo() = open(appInfoIntent(), null)

  override fun openAutostart() {
    // The page has moved between MIUI versions; try the known ones, then App info.
    val candidates = listOf(
      ComponentName("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity"),
      ComponentName("com.miui.securitycenter", "com.miui.powercenter.autostart.AutoStartManagementActivity"),
    )
    for (c in candidates) {
      if (runCatching { activity.startActivity(Intent().setComponent(c)); true }.getOrDefault(false)) return
    }
    open(appInfoIntent(), null)
  }

  override fun requestBatteryUnrestricted() {
    @Suppress("BatteryLife")
    val ask = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:${app.packageName}"))
    open(ask, Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
  }

  override fun openBatterySaver() {
    val miui = Intent("miui.intent.action.HIDDEN_APPS_CONFIG_ACTIVITY")
      .putExtra("package_name", app.packageName)
      .putExtra("package_label", "Sift Notif")
    open(miui, appInfoIntent())
  }

  override fun postTest() {
    val nm = app.getSystemService(NotificationManager::class.java)
    // Created every time; Android keeps
    // your settings for the channel and only updates its name.
    nm.createNotificationChannel(
      NotificationChannel(TEST_CHANNEL, "Sift Notif test", NotificationManager.IMPORTANCE_LOW).apply {
        description = "Sift Notif posts one to check that notifications reach it."
      },
    )
    val n = Notification.Builder(app, TEST_CHANNEL)
      .setSmallIcon(R.drawable.ic_stat_notif)
      .setContentTitle("Sift Notif test")
      .setContentText("Checking that notifications reach Sift Notif")
      .setAutoCancel(true)
      .setTimeoutAfter(10_000)
      .build()
    nm.notify(TEST_TAG, 1, n)
  }

  private fun accessGranted(): Boolean {
    val component = ComponentName(app, NotifListener::class.java)
    return if (Build.VERSION.SDK_INT >= 27) {
      app.getSystemService(NotificationManager::class.java).isNotificationListenerAccessGranted(component)
    } else {
      Settings.Secure.getString(app.contentResolver, "enabled_notification_listeners")
        ?.split(':')?.any { ComponentName.unflattenFromString(it) == component } == true
    }
  }

  private fun appInfoIntent() =
    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${app.packageName}"))

  private fun open(first: Intent?, fallback: Intent?) {
    for (i in listOfNotNull(first, fallback, appInfoIntent())) {
      if (runCatching { activity.startActivity(i); true }.getOrDefault(false)) return
    }
  }

  companion object {
    const val TEST_TAG = "sift-test"

    /** At most this many revisions a re-run call: Pigeon's queue is shared by every screen's calls. */
    private const val RERUN_BATCH = 1_500
    private const val TEST_CHANNEL = "notif_test"

    fun isXiaomi(): Boolean = Build.MANUFACTURER.lowercase() in setOf("xiaomi", "redmi", "poco") ||
      Build.BRAND.lowercase() in setOf("xiaomi", "redmi", "poco")
  }
}
