import 'dart:async';

import 'package:flutter/services.dart' show PlatformException;
import 'package:sift_notif/features/notif/data/notif_source.dart';

NotifStatus makeStatus({
  bool accessGranted = true,
  bool listenerConnected = true,
  bool batteryUnrestricted = true,
  bool isXiaomi = false,
  bool restrictedSettingsLikely = false,
  bool keeperEnabled = true,
  bool holdOffers = true,
  int heldToday = 3,
  int savedToday = 5,
  int recordBytes = 2048,
  int? lastEventAt,
  int? testSeenAt,
}) => NotifStatus(
  accessGranted: accessGranted,
  listenerConnected: listenerConnected,
  batteryUnrestricted: batteryUnrestricted,
  isXiaomi: isXiaomi,
  restrictedSettingsLikely: restrictedSettingsLikely,
  keeperEnabled: keeperEnabled,
  holdOffers: holdOffers,
  heldToday: heldToday,
  savedToday: savedToday,
  recordBytes: recordBytes,
  lastEventAt: lastEventAt,
  testSeenAt: testSeenAt,
);

NotifAppRow appRow(
  String pkg,
  String label, {
  int total = 4,
  int held = 2,
  bool cantHold = false,
  bool flooding = false,
  String? priority,
  String? by,
  String? why,
}) => NotifAppRow(
  pkg: pkg,
  label: label,
  total: total,
  held: held,
  lastSeen: 0,
  cantHold: cantHold,
  flooding: flooding,
  priority: priority,
  priorityBy: by,
  priorityWhy: why,
);

/// Counts for Insights; what isn't given is 0.
NotifCounts counts({
  int offers = 0,
  int posts = 0,
  int others = 0,
  int rang = 0,
  int silent = 0,
  int mattered = 0,
}) => NotifCounts(
  quietOffers: offers,
  quietPosts: posts,
  quietOthers: others,
  rang: rang,
  silent: silent,
  quietMattered: mattered,
);

/// One row of home; ids are the test's.
NotifHomeRow homeRow(
  int id,
  String label, {
  String? pkg,
  String title = '',
  String text = '',
  required DateTime at,
  int count = 1,
  int offers = 0,
  int posts = 0,
  bool chat = false,
  bool quiet = false,
  bool silent = false,
  List<String> shops = const [],
  List<String> shopPkgs = const [],
}) => NotifHomeRow(
  pkg: pkg ?? 'com.example.${label.toLowerCase()}',
  label: label,
  id: id,
  title: title,
  text: text,
  lastTime: at.millisecondsSinceEpoch,
  count: count,
  offers: offers,
  posts: posts,
  chat: chat,
  quiet: quiet,
  silent: silent,
  shops: shops,
  shopPkgs: shopPkgs,
);

/// Synthetic revision; texts are made up for tests.
RawRevision rev(
  int id, {
  String pkg = 'com.example.shop',
  String title = '',
  String text = '',
  String bigText = '',
  String rawExtras = '{}',
  List<NotifChatLine> lines = const [],
  int firstSeen = 1000,
  List<String>? actions,
}) => RawRevision(
  id: id,
  notificationId: id,
  pkg: pkg,
  label: 'Shop',
  kind: 'normal',
  decision: 'held',
  title: title,
  text: text,
  bigText: bigText,
  subText: '',
  firstSeen: firstSeen + id,
  lastSeen: firstSeen + id,
  updateCount: 1,
  rawExtras: rawExtras,
  lines: lines,
  actions: actions,
);

/// A notifications source the test controls.
class FakeNotifSource implements NotifSource {
  FakeNotifSource({
    NotifStatus? status,
    this.apps_ = const [],
    List<RawRevision> revisions = const [],
    this.exportPath = '',
  }) : statusValue = status ?? _defaultStatus() {
    this.revisions.addAll(revisions);
  }

  static NotifStatus _defaultStatus() => makeStatus();

  NotifStatus statusValue;
  List<NotifAppRow> apps_;
  final revisions = <RawRevision>[];
  List<NotifItem> itemList = [];
  NotifDetail? detailValue;
  String exportPath;
  bool statusThrows = false;
  final holdOffersSet = <bool>[];
  final cleared = <(String?, int?)>[];
  final calls = <String>[];
  int revisionCalls = 0;
  int statusCalls = 0;
  bool keeper = true;

  /// While set, `revisionsAfter` waits for it (to test overlapping runs).
  Completer<void>? gate;
  final _changes = StreamController<void>.broadcast();

  void change() => _changes.add(null);

  @override
  Future<NotifStatus> status() async {
    statusCalls++;
    if (statusThrows) throw StateError('no phone');
    return statusValue;
  }

  @override
  Future<List<NotifAppRow>> apps() async => apps_;

  /// Home: what [home] answers for "kept quiet" and for "All".
  NotifHome homeQuiet = NotifHome(quietToday: 0, today: [], earlier: []);
  NotifHome? homeAll;
  bool homeThrows = false;

  @override
  Future<NotifHome> home(bool quietOnly) async {
    if (homeThrows) throw StateError('no phone');
    return quietOnly ? homeQuiet : homeAll ?? homeQuiet;
  }

  /// The app Sift Notif moved to Can wait by itself.
  NotifMove? moveValue;
  final dropped = <String>[];

  @override
  Future<NotifMove?> lastMove() async => moveValue;

  @override
  Future<void> dropMove(String pkg) async {
    dropped.add(pkg);
    if (moveValue?.pkg == pkg) moveValue = null;
  }

  /// What Undo put back.
  final restored = <List<NotifPriorityRow>>[];

  @override
  Future<void> restorePriorities(List<NotifPriorityRow> rows) async {
    restored.add(rows);
    final old = {for (final r in rows) r.pkg: r};
    priorityRows = [for (final r in priorityRows) old[r.pkg] ?? r];
  }

  /// Lists behind the counts: [itemsOf] answers the one asked for.
  Map<String, List<NotifItem>> itemsByWhat = {};
  final itemsOfCalls = <(String, int)>[];

  @override
  Future<List<NotifItem>> itemsOf(String what, int since, int limit) async {
    itemsOfCalls.add((what, since));
    return [
      for (final i in itemsByWhat[what] ?? itemList)
        if (i.time >= since) i,
    ].take(limit).toList();
  }

  final shopItemsCalls = <(List<String>, bool)>[];

  /// As the phone does it: kept quiet, no chats, these apps, that day part.
  @override
  Future<List<NotifItem>> shopItems(
    List<String> pkgs,
    bool today,
    int limit,
  ) async {
    shopItemsCalls.add((pkgs, today));
    final n = DateTime.now();
    int start(int ago) =>
        DateTime(n.year, n.month, n.day - ago).millisecondsSinceEpoch;
    return [
      for (final i in itemList)
        if (i.decision == 'held' && i.kind != 'chat' && pkgs.contains(i.pkg))
          if (today
              ? i.time >= start(0)
              : i.time >= start(6) && i.time < start(0))
            i,
    ].take(limit).toList();
  }

  /// How many [clear] would remove; 1 like [clear]'s own answer.
  int toClear = 1;

  @override
  Future<int> countToClear(String? pkg, int? beforeTime) async => toClear;

  /// App priorities and quiet hours.
  List<NotifPriorityRow> priorityRows = [];
  NotifQuietHours quiet = NotifQuietHours(fromMin: 1380, toMin: 420);
  final setPriorities = <(List<String>, String)>[];

  @override
  Future<List<NotifPriorityRow>> priorities() async => priorityRows;

  @override
  Future<void> setPriority(List<String> pkgs, String priority) async {
    setPriorities.add((pkgs, priority));
    if (pkgs.contains(moveValue?.pkg)) moveValue = null;
    priorityRows = [
      for (final r in priorityRows)
        if (pkgs.contains(r.pkg))
          NotifPriorityRow(
            pkg: r.pkg,
            label: r.label,
            iconPath: r.iconPath,
            priority: priority,
            priorityBy: 'you',
            priorityWhy: 'You chose',
            total: r.total,
          )
        else
          r,
    ];
  }

  @override
  Future<NotifQuietHours> quietHours() async => quiet;

  @override
  Future<void> setQuietHours(NotifQuietHours q) async => quiet = q;

  /// Classifier counts.
  NotifInsights insightsValue = NotifInsights(
    modelLoaded: false,
    ngrams: 0,
    today: [],
    week: [],
    todayCounts: counts(),
    weekCounts: counts(),
  );

  @override
  Future<NotifInsights> insights() async => insightsValue;

  @override
  Future<List<NotifItem>> itemsOfType(
    String type,
    int since,
    int limit,
  ) async => [
    for (final i in itemList)
      if (i.type == type && i.time >= since) i,
  ];

  /// Re-run on all: [rerunRemaining] revisions left, [rerunBatch] a
  /// call (the real one does 1 500). At the end the stale count drops to 0.
  int rerunRemaining = 0;
  int rerunBatch = 1500;

  /// What each call says it did, besides the revisions.
  int rerunNotifications = 0;
  int rerunChanged = 0;
  final reclassifyCalls = <int>[];
  bool reclassifyThrows = false;

  /// While set, `reclassify` waits for it (to test Stop and leaving the
  /// screen).
  Completer<void>? reclassifyGate;

  @override
  Future<ReclassifyProgress> reclassify(int afterId) async {
    reclassifyCalls.add(afterId);
    final g = reclassifyGate;
    if (g != null) await g.future;
    if (reclassifyThrows) throw StateError('no phone');
    final done = rerunRemaining < rerunBatch ? rerunRemaining : rerunBatch;
    rerunRemaining -= done;
    if (rerunRemaining == 0) {
      insightsValue.stale = 0;
      checkStatusValue.staleCount = 0;
    }
    return ReclassifyProgress(
      notifications: rerunNotifications,
      changed: rerunChanged,
      done: done,
      lastId: afterId + done,
      remaining: rerunRemaining,
    );
  }

  /// Self-check cells: the 7-day table, and the 14-day ones for the
  /// readiness line (the same when null).
  List<NotifSelfCheckCell> selfCheckCells = [];
  List<NotifSelfCheckCell>? selfCheckCells14;
  List<NotifItem> regretList = [];
  final regretCalls = <int>[];

  @override
  Future<List<NotifSelfCheckCell>> selfCheck(int since) async {
    final days = DateTime.now().millisecondsSinceEpoch - since;
    final isFortnight = days > const Duration(days: 10).inMilliseconds;
    return isFortnight ? (selfCheckCells14 ?? selfCheckCells) : selfCheckCells;
  }

  /// The evening check.
  List<NotifCheckItem> checkList = [];
  NotifCheckStatus checkStatusValue = NotifCheckStatus(
    checkDays: 0,
    recentMattered: 0,
    checkMinute: 1260,
    pickedToday: 0,
    answeredToday: 0,
    weekAnswered: 0,
    weekMattered: 0,
    notifAllowed: true,
    staleCount: 0,
    fortnightDays: 0,
    fortnightAnswered: 0,
    fortnightMattered: 0,
  );
  final answers = <(int, String?, String?)>[];
  final finished = <List<int>>[];
  int? checkMinuteSet;

  @override
  Future<List<NotifCheckItem>> checkItems() async => checkList;

  /// The shops the check asks about, what was saved, the shops asked.
  List<ShopOfferQuestion> shopQuestions = [];
  List<ShopOfferAnswer> shopsAskedList = [];
  final List<({List<String> asked, List<String> ring})> shopOffersSaved = [];
  bool shopOffersThrows = false;
  final List<String?> shopOffersSheetDay = [];
  bool shopQuestionsThrows = false;

  @override
  Future<List<ShopOfferQuestion>> shopOfferQuestions() async {
    if (shopQuestionsThrows) throw StateError('no phone');
    return shopQuestions;
  }

  @override
  Future<void> setShopOffers(
    List<String> asked,
    List<String> ring, {
    String? sheetDay,
  }) async {
    if (shopOffersThrows) throw StateError('no phone');
    shopOffersSaved.add((asked: asked, ring: ring));
    shopOffersSheetDay.add(sheetDay);
    final known = {for (final s in shopsAskedList) s.pkg: s};
    for (final pkg in asked) {
      final old = known[pkg];
      known[pkg] = ShopOfferAnswer(
        pkg: pkg,
        label: old?.label ?? pkg,
        ring: ring.contains(pkg),
      );
    }
    shopsAskedList = known.values.toList();
  }

  @override
  Future<List<ShopOfferAnswer>> shopsAsked() async => shopsAskedList;

  /// While set, saving an answer / finishing throws (the bridge failed).
  bool answerThrows = false;
  bool finishThrows = false;

  @override
  Future<void> answerCheck(int id, String? answer, String? tag) async {
    if (answerThrows) throw StateError('no phone');
    answers.add((id, answer, tag));
    for (final c in checkList) {
      if (c.item.id == id) {
        c.answer = answer;
        c.tag = tag;
      }
    }
  }

  @override
  Future<void> finishCheck(List<int> ids) async {
    if (finishThrows) throw StateError('no phone');
    finished.add(ids);
  }

  @override
  Future<NotifCheckStatus> checkStatus() async {
    if (checkStatusThrows) throw StateError('no phone');
    return checkStatusValue;
  }

  bool checkStatusThrows = false;

  /// What "Allow" on Sift Notif's own notifications ends in (false: refused).
  bool ownNotifsGranted = true;

  @override
  Future<void> setCheckMinute(int minute) async => checkMinuteSet = minute;

  @override
  Future<List<NotifItem>> wouldRegrets(int since, int limit) async {
    regretCalls.add(since);
    return regretList;
  }

  @override
  Future<void> setHoldOffers(bool on) async {
    holdOffersSet.add(on);
    statusValue.holdOffers = on;
  }

  @override
  Future<List<NotifItem>> items(
    String pkg,
    bool heldOnly,
    int? beforeTime,
    int limit,
  ) async => [
    // As the phone does it: at most 500 at a time, whatever is asked.
    for (final i in itemList)
      if (!heldOnly || i.decision == 'held')
        if (beforeTime == null || i.time < beforeTime) i,
  ].take(limit.clamp(1, 500)).toList();

  /// [detail] / [live] fail while set (a reload that fails).
  bool detailThrows = false;
  bool liveThrows = false;

  @override
  Future<NotifDetail?> detail(int id) async {
    if (detailThrows) throw StateError('no phone');
    return detailValue;
  }

  /// What [live] answers; not live (null) by default.
  NotifLive? liveValue;

  /// What the next [fireAction] / [openNotification] answers.
  String fireResult = 'sent';
  int liveCalls = 0;

  /// While set, [fireAction] waits for it (a send still on its way).
  Completer<void>? fireGate;

  @override
  Future<NotifLive?> live(int id) async {
    liveCalls++;
    if (liveThrows) throw StateError('no phone');
    return liveValue;
  }

  @override
  Future<String> fireAction(
    int id,
    int position,
    String title, {
    String? reply,
  }) async {
    calls.add('fire:$id:$position:$title${reply == null ? '' : ':$reply'}');
    final g = fireGate;
    if (g != null) await g.future;
    return fireResult;
  }

  @override
  Future<String> openNotification(int id) async {
    calls.add('openNotification:$id');
    return fireResult;
  }

  @override
  Future<void> markSeen(String? pkg) async => calls.add('markSeen:$pkg');

  @override
  Future<bool> openApp(String pkg) async => true;

  @override
  Future<int> clear(String? pkg, int? beforeTime) async {
    cleared.add((pkg, beforeTime));
    return toClear;
  }

  @override
  Future<List<RawRevision>> revisionsAfter(int afterId, int limit) async {
    revisionCalls++;
    final g = gate;
    if (g != null) await g.future;
    return [
      for (final r in revisions)
        if (r.id > afterId) r,
    ].take(limit).toList();
  }

  @override
  Future<String> exportDir() async => exportPath;

  /// What the phone's side of a backup answers; [backupFails] is the
  /// code it fails with instead.
  int backupCount = 1234;
  NotifRestored restoreResult = NotifRestored(
    added: 1200,
    already: 34,
    words: true,
  );
  DateTime backupMadeAt = DateTime(2026, 12, 27, 21, 40);
  String? backupFails;
  String? restoreFails;

  /// Holds a restore until it completes.
  Future<void>? restoreWaits;

  @override
  Future<NotifBackupMade> makeBackup() async {
    calls.add('makeBackup');
    if (backupFails case final code?) throw PlatformException(code: code);
    return NotifBackupMade(path: '/own/b.zip', notifications: backupCount);
  }

  @override
  Future<NotifBackupInfo> readBackup(String path) async {
    calls.add('readBackup $path');
    if (backupFails case final code?) throw PlatformException(code: code);
    return NotifBackupInfo(
      madeAt: backupMadeAt.millisecondsSinceEpoch,
      notifications: backupCount,
    );
  }

  @override
  Future<NotifRestored> restoreBackup() async {
    calls.add('restoreBackup');
    await restoreWaits;
    if (restoreFails case final code?) throw PlatformException(code: code);
    return restoreResult;
  }

  @override
  Future<void> dropBackup() async => calls.add('dropBackup');

  @override
  Future<void> setKeeperEnabled(bool enabled) async {
    keeper = enabled;
    statusValue = makeStatus(keeperEnabled: enabled);
  }

  @override
  Future<void> openNotificationAccess() async => calls.add('access');
  @override
  Future<void> openAppInfo() async => calls.add('appInfo');
  @override
  Future<void> openAutostart() async => calls.add('autostart');
  @override
  Future<void> requestBatteryUnrestricted() async => calls.add('battery');
  @override
  Future<void> openBatterySaver() async => calls.add('batterySaver');
  @override
  Future<void> postTest() async => calls.add('postTest');
  @override
  Future<void> allowOwnNotifications() async {
    calls.add('ownNotifs');
    if (ownNotifsGranted) checkStatusValue.notifAllowed = true;
  }

  @override
  Stream<void> get changes => _changes.stream;
}
