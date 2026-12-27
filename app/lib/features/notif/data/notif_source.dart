import 'dart:async';

import '../../../core/notif/notif_api.g.dart';
import '../../../shell/own_notifications.dart' as own;

export '../../../core/notif/notif_api.g.dart'
    show
        NotifAppRow,
        NotifBackupInfo,
        NotifBackupMade,
        NotifChatLine,
        NotifCheckItem,
        NotifCheckStatus,
        NotifCounts,
        NotifDetail,
        NotifEventRow,
        NotifHome,
        NotifHomeRow,
        NotifInsights,
        NotifItem,
        NotifLive,
        NotifLiveButton,
        NotifMove,
        NotifPriorityRow,
        NotifQuietHours,
        NotifSelfCheckCell,
        NotifRestored,
        NotifRevisionRow,
        NotifStatus,
        RawRevision,
        ReclassifyProgress,
        ShopOfferAnswer,
        ShopOfferQuestion,
        TypeCount;

/// Where the notifications module reads from and asks. The real one talks to
/// Kotlin (which owns `notif.db`); tests use a fake.
abstract class NotifSource {
  Future<NotifStatus> status();
  Future<List<NotifAppRow>> apps();

  /// Sift Notif holds offers (on) or lets everything ring (off).
  Future<void> setHoldOffers(bool on);

  /// App priorities, Right away first; runs the first guess if due.
  Future<List<NotifPriorityRow>> priorities();

  /// Your choice ([priority]: now · normal · later) for these apps.
  Future<void> setPriority(List<String> pkgs, String priority);
  Future<NotifQuietHours> quietHours();
  Future<void> setQuietHours(NotifQuietHours q);

  /// Undo on a move: these apps' priority, who set it and why, as
  /// they were.
  Future<void> restorePriorities(List<NotifPriorityRow> rows);

  /// The app Sift Notif moved to Can wait by itself; null when there is
  /// nothing to say. [dropMove]: you read it.
  Future<NotifMove?> lastMove();
  Future<void> dropMove(String pkg);

  /// Counts for the Insights screen.
  Future<NotifInsights> insights();

  /// One step of "Re-run on all": today's classifier on up to 1 500
  /// saved revisions after [afterId]; call again from `lastId` until
  /// `remaining` is 0.
  Future<ReclassifyProgress> reclassify(int afterId);

  /// Sift Notif's "would" against what you did, since [since] (millis).
  Future<List<NotifSelfCheckCell>> selfCheck(int since);

  /// Notifications Sift Notif would have held that you opened within 10
  /// minutes, newest first.
  Future<List<NotifItem>> wouldRegrets(int since, int limit);

  /// Today's evening-check list: what Sift Notif would have held or put
  /// off, with your answers so far. Frozen once the evening notification goes
  /// out (or you finish it after the check time).
  Future<List<NotifCheckItem>> checkItems();

  /// Saves your answer ([answer]: mattered · fine · null) and tag for [id].
  Future<void> answerCheck(int id, String? answer, String? tag);

  /// Done on the screen: every one of [ids] you haven't answered was fine (you
  /// saw the list). "All fine" on the notification stores "passed" instead.
  Future<void> finishCheck(List<int> ids);

  /// The shops to ask about after Done (at most 3). Empty when Hold
  /// offers is off or nothing is left to ask.
  Future<List<ShopOfferQuestion>> shopOfferQuestions();

  /// [asked] are marked asked; the ones in [ring] let their offers
  /// ring, the other asked ones stop ringing. [sheetDay]: the Daily check's
  /// sheet, which shows once a check day.
  Future<void> setShopOffers(
    List<String> asked,
    List<String> ring, {
    String? sheetDay,
  });

  /// Every shop asked about, and whether its offers ring.
  Future<List<ShopOfferAnswer>> shopsAsked();

  /// The phase numbers and the report card.
  Future<NotifCheckStatus> checkStatus();

  /// When the evening check runs, minutes of the day.
  Future<void> setCheckMinute(int minute);

  /// Notifications Sift Notif typed [type], newest first, since [since].
  Future<List<NotifItem>> itemsOfType(String type, int since, int limit);

  /// Notifications since [since], newest first, of one kind:
  /// quiet_offers · quiet_posts · quiet_others · quiet · rang · silent ·
  /// quiet_mattered.
  Future<List<NotifItem>> itemsOf(String what, int since, int limit);

  /// What a row of joined shops counted, newest first: [pkgs]' ones
  /// kept quiet, [today]'s or those of the six days before.
  Future<List<NotifItem>> shopItems(List<String> pkgs, bool today, int limit);

  /// Home's list. [quietOnly]: only what Sift Notif kept quiet.
  Future<NotifHome> home(bool quietOnly);
  Future<List<NotifItem>> items(
    String pkg,
    bool heldOnly,
    int? beforeTime,
    int limit,
  );
  Future<NotifDetail?> detail(int id);

  /// Notification [id]'s own buttons and tap while it is still in
  /// your notifications (looked up again at every call); null when it isn't.
  Future<NotifLive?> live(int id);

  /// Sends button [position] of notification [id] (it must still be
  /// titled [title]), with [reply] as its text when it takes text. Returns
  /// sent · gone · failed.
  Future<String> fireAction(
    int id,
    int position,
    String title, {
    String? reply,
  });

  /// The notification's own tap, as in the shade. Returns sent ·
  /// gone · failed.
  Future<String> openNotification(int id);
  Future<void> markSeen(String? pkg);
  Future<bool> openApp(String pkg);
  Future<int> clear(String? pkg, int? beforeTime);

  /// How many [clear] would remove.
  Future<int> countToClear(String? pkg, int? beforeTime);
  Future<List<RawRevision>> revisionsAfter(int afterId, int limit);
  Future<String> exportDir();
  Future<void> setKeeperEnabled(bool enabled);
  Future<void> openNotificationAccess();
  Future<void> openAppInfo();
  Future<void> openAutostart();
  Future<void> requestBatteryUnrestricted();
  Future<void> openBatterySaver();
  Future<void> postTest();

  /// Android 13+'s permission for Sift Notif's own notifications (the
  /// evening check, the permanent notification, Test). Asks once; if it was
  /// already given or is refused, opens Sift Notif's app settings instead.
  Future<void> allowOwnNotifications();

  /// Fires when the record changes (while Sift Notif is open).
  Stream<void> get changes;

  /// The record, app choices and settings as one file in the app's
  /// own storage.
  Future<NotifBackupMade> makeBackup();

  /// Opens and checks a backup; nothing changes yet.
  Future<NotifBackupInfo> readBackup(String path);

  /// Adds the backup [readBackup] opened to what is here.
  Future<NotifRestored> restoreBackup();

  /// Lets go of a backup made or opened.
  Future<void> dropBackup();
}

class PigeonNotifSource implements NotifSource {
  PigeonNotifSource([NotifHostApi? api]) : _api = api ?? NotifHostApi();

  final NotifHostApi _api;

  static final _changes = StreamController<void>.broadcast();
  static bool _listening = false;

  @override
  Future<NotifStatus> status() => _api.status();
  @override
  Future<List<NotifAppRow>> apps() => _api.apps();
  @override
  Future<void> setHoldOffers(bool on) => _api.setHoldOffers(on);
  @override
  Future<List<NotifPriorityRow>> priorities() => _api.priorities();
  @override
  Future<void> setPriority(List<String> pkgs, String priority) =>
      _api.setPriority(pkgs, priority);
  @override
  Future<NotifQuietHours> quietHours() => _api.quietHours();
  @override
  Future<void> setQuietHours(NotifQuietHours q) => _api.setQuietHours(q);
  @override
  Future<void> restorePriorities(List<NotifPriorityRow> rows) =>
      _api.restorePriorities(rows);
  @override
  Future<NotifMove?> lastMove() => _api.lastMove();
  @override
  Future<void> dropMove(String pkg) => _api.dropMove(pkg);
  @override
  Future<NotifInsights> insights() => _api.insights();
  @override
  Future<ReclassifyProgress> reclassify(int afterId) =>
      _api.reclassify(afterId);
  @override
  Future<List<NotifSelfCheckCell>> selfCheck(int since) =>
      _api.selfCheck(since);
  @override
  Future<List<NotifItem>> wouldRegrets(int since, int limit) =>
      _api.wouldRegrets(since, limit);
  @override
  Future<List<NotifCheckItem>> checkItems() => _api.checkItems();
  @override
  Future<void> answerCheck(int id, String? answer, String? tag) =>
      _api.answerCheck(id, answer, tag);
  @override
  Future<void> finishCheck(List<int> ids) => _api.finishCheck(ids);
  @override
  Future<List<ShopOfferQuestion>> shopOfferQuestions() =>
      _api.shopOfferQuestions();
  @override
  Future<void> setShopOffers(
    List<String> asked,
    List<String> ring, {
    String? sheetDay,
  }) => _api.setShopOffers(asked, ring, sheetDay);
  @override
  Future<List<ShopOfferAnswer>> shopsAsked() => _api.shopsAsked();
  @override
  Future<NotifCheckStatus> checkStatus() => _api.checkStatus();
  @override
  Future<void> setCheckMinute(int minute) => _api.setCheckMinute(minute);
  @override
  Future<List<NotifItem>> itemsOfType(String type, int since, int limit) =>
      _api.itemsOfType(type, since, limit);
  @override
  Future<List<NotifItem>> itemsOf(String what, int since, int limit) =>
      _api.itemsOf(what, since, limit);
  @override
  Future<List<NotifItem>> shopItems(List<String> pkgs, bool today, int limit) =>
      _api.shopItems(pkgs, today, limit);
  @override
  Future<NotifHome> home(bool quietOnly) => _api.home(quietOnly);
  @override
  Future<List<NotifItem>> items(
    String pkg,
    bool heldOnly,
    int? beforeTime,
    int limit,
  ) => _api.items(pkg, heldOnly, beforeTime, limit);
  @override
  Future<NotifDetail?> detail(int id) => _api.detail(id);
  @override
  Future<NotifLive?> live(int id) => _api.live(id);
  @override
  Future<String> fireAction(
    int id,
    int position,
    String title, {
    String? reply,
  }) => _api.fireAction(id, position, title, reply);
  @override
  Future<String> openNotification(int id) => _api.openNotification(id);
  @override
  Future<void> markSeen(String? pkg) => _api.markSeen(pkg);
  @override
  Future<bool> openApp(String pkg) => _api.openApp(pkg);
  @override
  Future<int> clear(String? pkg, int? beforeTime) =>
      _api.clear(pkg, beforeTime);
  @override
  Future<int> countToClear(String? pkg, int? beforeTime) =>
      _api.countToClear(pkg, beforeTime);
  @override
  Future<List<RawRevision>> revisionsAfter(int afterId, int limit) =>
      _api.revisionsAfter(afterId, limit);
  @override
  Future<String> exportDir() => _api.exportDir();

  @override
  Future<void> setKeeperEnabled(bool enabled) => _api.setKeeperEnabled(enabled);
  @override
  Future<void> openNotificationAccess() => _api.openNotificationAccess();
  @override
  Future<void> openAppInfo() => _api.openAppInfo();
  @override
  Future<void> openAutostart() => _api.openAutostart();
  @override
  Future<void> requestBatteryUnrestricted() =>
      _api.requestBatteryUnrestricted();
  @override
  Future<void> openBatterySaver() => _api.openBatterySaver();
  @override
  Future<void> postTest() => _api.postTest();

  /// The shared ask-once rule: one flag for both screens.
  @override
  Future<void> allowOwnNotifications() => own.allowOwnNotifications();

  @override
  Stream<void> get changes {
    if (!_listening) {
      _listening = true;
      NotifChangeApi.setUp(_ChangeHandler());
    }
    return _changes.stream;
  }

  @override
  Future<NotifBackupMade> makeBackup() => _api.makeBackup();
  @override
  Future<NotifBackupInfo> readBackup(String path) => _api.readBackup(path);
  @override
  Future<NotifRestored> restoreBackup() => _api.restoreBackup();
  @override
  Future<void> dropBackup() => _api.dropBackup();
}

class _ChangeHandler implements NotifChangeApi {
  @override
  void onNotifChanged() => PigeonNotifSource._changes.add(null);
}
