// Bridge between Dart and the notifications module's Kotlin side.
// Kotlin owns notif.db; Dart reads and asks through this API.
// Regenerate after editing:
//   dart run pigeon --input pigeons/notif_api.dart
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/core/notif/notif_api.g.dart',
    dartPackageName: 'sift_notif',
    kotlinOut:
        'android/app/src/main/kotlin/link/vjlabs/sift/notif/NotifApi.g.kt',
    kotlinOptions: KotlinOptions(package: 'link.vjlabs.sift.notif'),
  ),
)
/// Setup and health, for the setup screen, the banner and the home card.
class NotifStatus {
  NotifStatus({
    required this.accessGranted,
    required this.listenerConnected,
    required this.batteryUnrestricted,
    required this.isXiaomi,
    required this.restrictedSettingsLikely,
    required this.keeperEnabled,
    required this.holdOffers,
    required this.heldToday,
    required this.savedToday,
    required this.recordBytes,
    this.lastEventAt,
    this.testSeenAt,
  });

  /// Notification access is on for Sift Notif.
  bool accessGranted;

  /// The listener is bound right now (in this process).
  bool listenerConnected;

  /// Android's battery optimisation is off for Sift Notif.
  bool batteryUnrestricted;

  /// Xiaomi / Redmi / POCO — the Autostart step applies.
  bool isXiaomi;

  /// Android 13+ and access not granted: the switch may be greyed out until
  /// "Allow restricted settings" (sideloaded apps).
  bool restrictedSettingsLikely;

  /// Sift Notif's permanent notification is switched on.
  bool keeperEnabled;

  /// Sift Notif holds the offers a rule is sure of (on unless turned off).
  bool holdOffers;
  int heldToday;
  int savedToday;

  /// Size of notif.db (+ WAL) on the phone.
  int recordBytes;

  /// Millis of the last notification the listener saw, if any.
  int? lastEventAt;

  /// Millis the listener last saw Sift Notif's own test notification.
  int? testSeenAt;
}

/// An app that has posted.
class NotifAppRow {
  NotifAppRow({
    required this.pkg,
    required this.label,
    required this.total,
    required this.held,
    required this.lastSeen,
    required this.cantHold,
    required this.flooding,
    this.iconPath,
    this.priority,
    this.priorityBy,
    this.priorityWhy,
  });

  String pkg;
  String label;

  /// Now · normal · later, set by you · guess, and why; null before
  /// the first guess.
  String? priority;
  String? priorityBy;
  String? priorityWhy;

  /// Notifications recorded (distinct ones, not repeats).
  int total;

  /// Of those, held by Sift Notif.
  int held;
  int lastSeen;

  /// The storm guard gave up on this app ("keeps coming back — can't hold").
  bool cantHold;

  /// Over 500 new rows on one day (flag only — nothing dropped).
  bool flooding;

  /// PNG of the app's icon saved by the listener, if it has one.
  String? iconPath;
}

/// One row of home: an app, one chat, or shops joined into one.
class NotifHomeRow {
  NotifHomeRow({
    required this.pkg,
    required this.label,
    required this.id,
    required this.title,
    required this.text,
    required this.lastTime,
    required this.count,
    required this.offers,
    required this.posts,
    required this.chat,
    required this.quiet,
    required this.silent,
    required this.shops,
    required this.shopPkgs,
    this.iconPath,
  });

  /// The app; of shops joined, the one that sent the newest.
  String pkg;
  String label;
  String? iconPath;

  /// The newest notification in the row: its id, title (a chat: the
  /// conversation's name), text and time.
  int id;
  String title;
  String text;
  int lastTime;

  /// Notifications in the row, and of those the offers and the posts.
  int count;
  int offers;
  int posts;

  /// One conversation, not a whole app.
  bool chat;

  /// Sift Notif kept these quiet; false: they came through.
  bool quiet;

  /// The newest made no sound: its channel is silent, or it is a live update.
  bool silent;

  /// Names of the shops joined in this row, newest first; empty otherwise.
  List<String> shops;

  /// Those shops' apps, for [NotifHostApi.shopItems].
  List<String> shopPkgs;
}

/// Home's list, and how many Sift Notif kept quiet today.
class NotifHome {
  NotifHome({
    required this.quietToday,
    required this.today,
    required this.earlier,
  });

  int quietToday;
  List<NotifHomeRow> today;

  /// The six days before today.
  List<NotifHomeRow> earlier;
}

/// An app Sift Notif moved to Can wait by itself.
class NotifMove {
  NotifMove({
    required this.pkg,
    required this.label,
    required this.movedAt,
    required this.postsRang,
    required this.peopleQuiet,
    this.iconPath,
  });

  String pkg;
  String label;
  String? iconPath;
  int movedAt;

  /// Its last 7 days: posts that rang, and people's messages kept quiet.
  int postsRang;
  int peopleQuiet;
}

/// What came, and what Sift Notif did with it (each notification once).
class NotifCounts {
  NotifCounts({
    required this.quietOffers,
    required this.quietPosts,
    required this.quietOthers,
    required this.rang,
    required this.silent,
    required this.quietMattered,
  });

  int quietOffers;
  int quietPosts;

  /// Kept quiet as an offer or a post, and sorted as something else since.
  int quietOthers;

  /// Came through, and its channel makes a sound.
  int rang;

  /// Came through without one: a silent channel, or a live update.
  int silent;

  /// Kept quiet, and you said in the daily check that it mattered.
  int quietMattered;
}

/// One thing that happened to a notification, oldest first.
class NotifEventRow {
  NotifEventRow({
    required this.time,
    required this.kind,
    required this.decision,
    required this.removedBy,
    required this.text,
    this.silent = false,
  });

  int time;

  /// It made no sound: a silent channel, or a live update.
  bool silent;

  /// posted · updated · repeat · removed
  String kind;

  /// allowed · held · snoozed · cant_hold · live ('' for removed)
  String decision;

  /// For removed: you · app · sift · snoozed · unknown · other; else ''.
  String removedBy;

  /// For posted / updated: the text it showed then ('' otherwise).
  String text;
}

/// One recorded notification (its latest content).
class NotifItem {
  NotifItem({
    required this.id,
    required this.pkg,
    required this.label,
    required this.title,
    required this.text,
    required this.time,
    required this.decision,
    required this.kind,
    required this.updateCount,
    required this.seen,
    this.type,
    this.decidedBy,
    this.confidence,
    this.would,
    this.wouldWhy,
    this.silent = false,
  });

  /// It made no sound: a silent channel, or a live update.
  bool silent;

  /// notifications row id.
  int id;
  String pkg;
  String label;
  String title;
  String text;

  /// Last seen, millis.
  int time;

  /// allowed · held · snoozed · cant_hold · live
  String decision;

  /// normal · chat · live_update
  String kind;

  /// How many times it came (repeats included).
  int updateCount;
  bool seen;

  /// Person · code · money · live · needs_you · update · promo (null:
  /// saved before the classifier).
  String? type;

  /// `rule:NAME`, `t1` or `none`.
  String? decidedBy;

  /// T1's margin (top score minus second); null for rules.
  double? confidence;

  /// What Sift Notif would do (through · hold · later) and why (shadow —
  /// nothing acts on it yet); null for rows saved before it.
  String? would;
  String? wouldWhy;
}

class NotifRevisionRow {
  NotifRevisionRow({
    required this.id,
    required this.title,
    required this.text,
    required this.firstSeen,
    required this.lastSeen,
    required this.updateCount,
  });

  int id;
  String title;
  String text;
  int firstSeen;
  int lastSeen;
  int updateCount;
}

class NotifChatLine {
  NotifChatLine({required this.sender, required this.time, required this.text});

  String sender;
  int time;
  String text;
}

class NotifDetail {
  NotifDetail({
    required this.item,
    required this.bigText,
    required this.subText,
    required this.channelName,
    required this.removedBy,
    required this.revisions,
    required this.lines,
    required this.events,
    this.would,
    this.wouldWhy,
    this.conversationTitle,
  });

  NotifItem item;
  String bigText;
  String subText;
  String channelName;

  /// you · app · sift · snoozed · '' (still showing)
  String removedBy;

  /// Newest first.
  List<NotifRevisionRow> revisions;

  /// Chat lines of this conversation, oldest first (max 500).
  List<NotifChatLine> lines;

  /// History, oldest first (max 500).
  List<NotifEventRow> events;

  /// What Sift Notif would do (through · hold · later) and why; null before it.
  String? would;
  String? wouldWhy;

  /// Android's conversation title (a group chat's name); '' or null when the
  /// app sets none.
  String? conversationTitle;
}

/// A raw revision for post-processing and export.
class RawRevision {
  RawRevision({
    required this.id,
    required this.notificationId,
    required this.pkg,
    required this.label,
    required this.kind,
    required this.decision,
    required this.title,
    required this.text,
    required this.bigText,
    required this.subText,
    required this.firstSeen,
    required this.lastSeen,
    required this.updateCount,
    required this.rawExtras,
    required this.lines,
    this.type,
    this.decidedBy,
    this.confidence,
    this.would,
    this.wouldWhy,
    this.ctx,
    this.channelId,
    this.channelName,
    this.category,
    this.conversation,
    this.isGroup,
    this.removedReason,
    this.removedAt,
    this.notifFirstSeen,
    this.notifLastSeen,
    this.priority,
    this.androidCategory,
    this.checkAnswer,
    this.checkTag,
    this.actions,
    this.checkAt,
  });

  int id;
  int notificationId;
  String pkg;
  String label;
  String kind;
  String decision;
  String title;
  String text;
  String bigText;
  String subText;
  int firstSeen;
  int lastSeen;
  int updateCount;

  /// Every extra Android gave, as JSON, unchanged.
  String rawExtras;

  /// Chat lines first seen with this revision.
  List<NotifChatLine> lines;

  /// The classifier's answer for this revision (null before it).
  String? type;
  String? decidedBy;
  double? confidence;

  /// What Sift Notif would do (through · hold · later), why, and the
  /// context it saw (compact JSON); null before it.
  String? would;
  String? wouldWhy;
  String? ctx;

  /// The notification's channel and category,
  /// the chat's title, Android's group flag, and what happened to it (the
  /// removal reason and times).
  String? channelId;
  String? channelName;
  String? category;
  String? conversation;
  bool? isGroup;
  int? removedReason;
  int? removedAt;
  int? notifFirstSeen;
  int? notifLastSeen;

  /// The app's current priority (now · normal · later) and Android's category.
  String? priority;
  String? androidCategory;

  /// Your daily-check answer for the notification (mattered · fine)
  /// and tag (work · personal · money · interest · noise).
  String? checkAnswer;
  String? checkTag;

  /// The titles of the notification's action buttons ("Reply",
  /// "Shop now"), as the app wrote them; empty when it has none.
  List<String>? actions;

  /// When you gave the daily-check answer (ms).
  int? checkAt;
}

/// One row of the daily check: the notification and your answer so
/// far.
class NotifCheckItem {
  NotifCheckItem({required this.item, this.answer, this.tag});

  NotifItem item;

  /// mattered · fine · passed (Done / "All fine" without a look); null: not
  /// answered yet.
  String? answer;

  /// work · personal · money · interest · noise; null: none.
  String? tag;
}

/// The counts the phases are worked out from.
class NotifCheckStatus {
  NotifCheckStatus({
    required this.checkDays,
    required this.recentMattered,
    required this.checkMinute,
    required this.pickedToday,
    required this.answeredToday,
    required this.weekAnswered,
    required this.weekMattered,
    required this.notifAllowed,
    required this.staleCount,
    required this.fortnightDays,
    required this.fortnightAnswered,
    required this.fortnightMattered,
    this.firstRecordedAt,
    this.due = false,
    this.savedTotal = 0,
  });

  /// The check waits for you: past its time, or last night's isn't
  /// finished, and something in it isn't answered.
  bool due;

  /// Saved notifications in all, for the note about Re-sort; 0 while
  /// [staleCount] is 0.
  int savedTotal;

  /// When Sift Notif recorded its first notification (millis); null if none
  /// yet.
  int? firstRecordedAt;

  /// Days you answered a check, and "mattered" answers in the last 3 of them.
  int checkDays;
  int recentMattered;

  /// The evening check's time, minutes of the day.
  int checkMinute;

  /// Today's list and how many of it you answered.
  int pickedToday;
  int answeredToday;

  /// The report card: answers in the last 7 days, and how many of them
  /// "mattered" (each one a notification Sift Notif would have wrongly held).
  int weekAnswered;
  int weekMattered;

  /// Android lets Sift Notif post the evening check (notifications on, channel
  /// not blocked); false: the card asks to turn them on.
  bool notifAllowed;

  /// Saved notifications judged by an older classifier version: Notifications
  /// offers Re-run on all when it isn't 0.
  int staleCount;

  /// The last 14 days of checks, for the readiness line: days
  /// answered, answers ("mattered" / "fine") and "mattered" ones.
  int fortnightDays;
  int fortnightAnswered;
  int fortnightMattered;
}

/// How many notifications (revisions) got a [type], and who decided.
class TypeCount {
  TypeCount({required this.type, required this.by, required this.count});

  String type;

  /// rule · t1 · none (saved before the model loaded, or no model in the
  /// build).
  String by;

  /// Revisions (a chat's new lines and a changed text each count once).
  int count;
}

/// The Insights screen.
class NotifInsights {
  NotifInsights({
    required this.modelLoaded,
    required this.ngrams,
    required this.today,
    required this.week,
    required this.todayCounts,
    required this.weekCounts,
    this.version = '',
    this.stale = 0,
  });

  /// Today, and the last 7 days with today.
  NotifCounts todayCounts;
  NotifCounts weekCounts;

  /// The letter-pattern model file is in this build and loaded.
  bool modelLoaded;
  int ngrams;
  List<TypeCount> today;
  List<TypeCount> week;

  /// The classifier version running now.
  String version;

  /// Saved revisions with no type, or typed by an older classifier version.
  int stale;
}

/// One step of "Re-run on all".
class ReclassifyProgress {
  ReclassifyProgress({
    required this.done,
    required this.lastId,
    required this.remaining,
    this.notifications = 0,
    this.changed = 0,
  });

  /// Notifications whose newest version was in this call, and of
  /// those the ones Sift Notif would now treat differently.
  int notifications;
  int changed;

  /// Revisions handled by this call.
  int done;

  /// The last revision id handled; the next call starts after it.
  int lastId;

  /// Revisions still to go after [lastId].
  int remaining;
}

/// How many notifications Sift Notif would have treated one way
/// ([would]: through · later · hold) and what you did with them ([outcome]).
class NotifSelfCheckCell {
  NotifSelfCheckCell({
    required this.would,
    required this.outcome,
    required this.count,
  });

  /// through · later · hold
  String would;

  /// held (by Sift Notif: never in the shade) · opened_fast (within 10 min) ·
  /// opened_later · swiped · app_cleared · open (still there, or unknown)
  String outcome;
  int count;
}

/// An app with its priority (now · normal · later) for the Priority screen.
class NotifPriorityRow {
  NotifPriorityRow({
    required this.pkg,
    required this.label,
    required this.priority,
    required this.priorityBy,
    required this.total,
    this.iconPath,
    this.priorityWhy,
  });

  String pkg;
  String label;
  String? iconPath;

  /// now · normal · later
  String priority;

  /// you · guess
  String priorityBy;

  /// "You chose", "Mostly messages, codes and payments", "Android: social"...
  String? priorityWhy;

  /// Notifications recorded.
  int total;
}

/// Quiet hours, minutes of the day; from == to means off.
class NotifQuietHours {
  NotifQuietHours({required this.fromMin, required this.toMin});

  int fromMin;
  int toMin;
}

/// A shop the Daily check asks about: it had [held] offers held on the
/// day the check serves.
class ShopOfferQuestion {
  ShopOfferQuestion({
    required this.pkg,
    required this.label,
    required this.held,
    required this.day,
  });

  String pkg;
  String label;
  int held;

  /// The check day the question belongs to (its key), saved with the answer
  /// so the sheet shows once that day; read before Done moves the served day.
  String day;
}

/// A shop the check asked about, and whether its offers ring now.
class ShopOfferAnswer {
  ShopOfferAnswer({required this.pkg, required this.label, required this.ring});

  String pkg;
  String label;
  bool ring;
}

/// One of a notification's own buttons, in the app's order.
class NotifLiveButton {
  NotifLiveButton({
    required this.position,
    required this.title,
    required this.reply,
  });

  /// Its place among the notification's buttons (0-based), sent back with the
  /// title so a notification that changed meanwhile never fires another one.
  int position;
  String title;

  /// It takes text: a free-form input on a button Android lets Sift Notif fill
  /// in.
  bool reply;
}

/// What a recorded notification offers while it is still in your
/// notifications (looked up again at every call; nothing is saved).
class NotifLive {
  NotifLive({required this.buttons, required this.hasTap});

  /// The app's buttons the shade shows (at most 3), in its order.
  List<NotifLiveButton> buttons;

  /// The notification opens something when tapped (its content intent).
  bool hasTap;
}

/// A backup, made and waiting in the app's own storage.
class NotifBackupMade {
  NotifBackupMade({required this.path, required this.notifications});

  String path;
  int notifications;
}

/// What a backup you chose holds.
class NotifBackupInfo {
  NotifBackupInfo({required this.madeAt, required this.notifications});

  int madeAt;
  int notifications;
}

/// What a restore did: notifications it added, and those that were
/// here already.
class NotifRestored {
  NotifRestored({
    required this.added,
    required this.already,
    required this.words,
  });

  int added;
  int already;

  /// A word model came along.
  bool words;
}

@HostApi()
abstract class NotifHostApi {
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  NotifStatus status();

  /// Notification [id]'s own buttons and tap while it is still in
  /// your notifications; null when it isn't.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  NotifLive? live(int id);

  /// Sends button [position] (it must still be titled [title]) of
  /// notification [id], with [reply] as its text when it takes text. No task
  /// queue, so it never waits behind a re-sort. Returns sent · gone · failed.
  String fireAction(int id, int position, String title, String? reply);

  /// The notification's own tap (what tapping it in the shade
  /// opens); clears it when it clears itself on a tap. Returns sent · gone ·
  /// failed.
  String openNotification(int id);

  /// Every app that has posted, newest first.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  List<NotifAppRow> apps();

  /// Sift Notif holds offers (true) or lets everything ring (false) —
  /// reaches the listener at once; what is held stays held.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  void setHoldOffers(bool on);

  /// Type counts today and over 7 days, and whether the model is in.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  NotifInsights insights();

  /// Notifications Sift Notif typed [type] (newest revision), newest first.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  List<NotifItem> itemsOfType(String type, int since, int limit);

  /// Re-runs today's classifier on up to 1 500 saved revisions after
  /// [afterId], oldest first (call again from `lastId` until `remaining` is 0).
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  ReclassifyProgress reclassify(int afterId);

  /// Sift Notif's "would" against what you did, since [since] (millis).
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  List<NotifSelfCheckCell> selfCheck(int since);

  /// Notifications Sift Notif would have held that you opened within 10
  /// minutes, newest first.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  List<NotifItem> wouldRegrets(int since, int limit);

  /// Today's daily check (at most 10; frozen once the evening
  /// notification goes out), newest first.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  List<NotifCheckItem> checkItems();

  /// Your answer for notification [id] ([answer]: mattered · fine, or
  /// null to clear; [tag] optional).
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  void answerCheck(int id, String? answer, String? tag);

  /// Done on the screen: the ones in [ids] you didn't answer were
  /// fine (you saw them). Clears the evening notification. ("All fine" on the
  /// notification stores "passed" instead.)
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  void finishCheck(List<int> ids);

  /// The shops to ask about after Done (at most 3, the most held
  /// first): offers held on the day the check serves, not asked or ringing
  /// already, not chats. Empty when Hold offers is off.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  List<ShopOfferQuestion> shopOfferQuestions();

  /// Every shop in [asked] is marked asked; the ones in [ring] let
  /// their offers ring, the other asked ones stop ringing. One write.
  /// [sheetDay]: the Daily check's sheet passes its questions' day, so the
  /// sheet shows once that day; null from Settings.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  void setShopOffers(List<String> asked, List<String> ring, String? sheetDay);

  /// Every shop asked about, with whether its offers ring.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  List<ShopOfferAnswer> shopsAsked();

  /// The counts for the phases card.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  NotifCheckStatus checkStatus();

  /// The evening check's time, minutes of the day.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  void setCheckMinute(int minute);

  /// Every app with a priority, Right away first then Normal then Can
  /// wait, by label. Runs the first guess if it was never done.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  List<NotifPriorityRow> priorities();

  /// Your choice for these apps ([priority]: now · normal · later);
  /// the daily guess never changes it.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  void setPriority(List<String> pkgs, String priority);

  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  NotifQuietHours quietHours();
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  void setQuietHours(NotifQuietHours q);

  /// Undo on a move: each app's priority, who set it and why, as in
  /// [rows].
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  void restorePriorities(List<NotifPriorityRow> rows);

  /// Home's list. [quietOnly]: only what Sift Notif kept quiet.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  NotifHome home(bool quietOnly);

  /// Notifications since [since], newest first, of one kind:
  /// quiet_offers · quiet_posts · quiet_others · quiet · rang · silent ·
  /// quiet_mattered.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  List<NotifItem> itemsOf(String what, int since, int limit);

  /// The notifications a row of joined shops counted: kept quiet, no
  /// chats, from [pkgs], today's or those of the six days before.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  List<NotifItem> shopItems(List<String> pkgs, bool today, int limit);

  /// The app Sift Notif moved to Can wait by itself, to say so once: it
  /// counts as seen from this call and is gone the day after. Null when there
  /// is none, or when Hold offers is off (then nothing is kept quiet).
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  NotifMove? lastMove();

  /// You read the note about [pkg]; it doesn't come back.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  void dropMove(String pkg);

  /// Items of one app, newest first, before [beforeTime] (null: from the top).
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  List<NotifItem> items(String pkg, bool heldOnly, int? beforeTime, int limit);
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  NotifDetail? detail(int id);

  /// Held notifications of [pkg] (null: all apps) count as looked at.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  void markSeen(String? pkg);

  /// Opens the app's main screen; false if it has none.
  bool openApp(String pkg);

  /// Clears the record: [pkg] only, older than [beforeTime], or all
  /// (both null). Returns notifications removed.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  int clear(String? pkg, int? beforeTime);

  /// How many [clear] would remove, asked first.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  int countToClear(String? pkg, int? beforeTime);

  /// Revisions with id > [afterId], oldest first.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  List<RawRevision> revisionsAfter(int afterId, int limit);

  /// The record, app choices and settings as one file. Fails with
  /// `no_room` on a phone too full for it.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  NotifBackupMade makeBackup();

  /// Opens and checks the backup at [path] (which it takes away).
  /// Fails with `not_backup` · `newer` · `damaged` · `no_room`.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  NotifBackupInfo readBackup(String path);

  /// Adds the backup [readBackup] opened to what is here; app choices
  /// and settings become the backup's. All or nothing; fails as [readBackup].
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  NotifRestored restoreBackup();

  /// Lets go of the backup [readBackup] opened, or [makeBackup] made.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  void dropBackup();

  /// Sift Notif's folder adb can read (Android/data/here.sift.notif/files).
  String exportDir();

  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  void setKeeperEnabled(bool enabled);

  /// Setup screen buttons.
  void openNotificationAccess();
  void openAppInfo();
  void openAutostart();
  void requestBatteryUnrestricted();
  void openBatterySaver();

  /// Posts Sift Notif's own test notification; the listener notes when it sees
  /// it.
  void postTest();
}

/// Android → Dart: the record changed (debounced). Only while Sift Notif is
/// open.
@FlutterApi()
abstract class NotifChangeApi {
  void onNotifChanged();
}
