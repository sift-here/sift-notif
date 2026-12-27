// Every page of Sift Notif in the new look, pictured with made-up words. Names: H the
// home page, D one notification, A apps, C the evening check, S settings, P permissions, I insights.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sift_notif/features/notif/data/notif_repository.dart';
import 'package:sift_notif/features/notif/data/notif_source.dart';
import 'package:sift_notif/features/notif/processing/derived_db.dart';
import 'package:sift_notif/features/notif/ui/notif_app_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_apps_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_check_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_detail_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_home_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_insights_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_list_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_priority_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_self_check.dart';
import 'package:sift_notif/features/notif/ui/notif_settings_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_setup_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_shops_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_types.dart';

import '../support/notif_fakes.dart';
import 'shots.dart';

/// Minutes ago, but never before midnight: "today" stays today.
DateTime _ago(int minutes) {
  final now = DateTime.now();
  final midnight = DateTime(now.year, now.month, now.day);
  final t = now.subtract(Duration(minutes: minutes));
  return t.isBefore(midnight) ? midnight : t;
}

DateTime _yesterday(int hour, int minute) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - 1, hour, minute);
}

int _ms(DateTime t) => t.millisecondsSinceEpoch;

NotifItem _item(
  int id,
  String label,
  String title,
  String text,
  DateTime at, {
  String decision = 'held',
  String? type = 'promo',
  String kind = 'normal',
  bool silent = false,
  String? would,
}) => NotifItem(
  id: id,
  pkg: 'com.example.${label.toLowerCase()}',
  label: label,
  title: title,
  text: text,
  time: _ms(at),
  decision: decision,
  kind: kind,
  updateCount: 1,
  seen: true,
  silent: silent,
  type: type,
  decidedBy: type == null ? null : 'rule:$type',
  would: would,
);

NotifHome _quietHome({bool earlier = true}) => NotifHome(
  quietToday: 23,
  today: [
    homeRow(
      1,
      'Dresso',
      shops: ['Dresso', 'Tiffo', 'Bazaro', 'Sample Sweets', 'Lipora', 'Stylio'],
      text: 'Extra 20% off jeans, today only',
      at: _ago(12),
      count: 14,
      offers: 14,
      quiet: true,
    ),
    homeRow(
      2,
      'Photogram',
      title: 'sample.user',
      text: 'sample.user shared a reel',
      at: _ago(40),
      count: 9,
      posts: 9,
      quiet: true,
    ),
  ],
  earlier: earlier
      ? [
          homeRow(
            3,
            'Worklink',
            title: 'Worklink',
            text: '3 people viewed your profile',
            at: _yesterday(21, 5),
            count: 4,
            posts: 4,
            quiet: true,
          ),
          homeRow(
            4,
            'Dinely',
            title: 'Flat 60% off tonight',
            text: 'Only till 11 PM',
            at: _yesterday(19, 40),
            offers: 1,
            quiet: true,
          ),
        ]
      : [],
);

NotifHome _allHome() => NotifHome(
  quietToday: 23,
  today: [
    homeRow(
      1,
      'Chatter',
      title: 'Mum',
      text: 'Did you have lunch?',
      at: _ago(3),
      chat: true,
    ),
    homeRow(
      2,
      'Example Bank',
      title: 'Payment received',
      text: '₹1,200.00 credited to your account',
      at: _ago(9),
    ),
    homeRow(
      3,
      'Weather',
      title: 'Rain by 6 PM',
      text: 'Light rain for an hour',
      at: _ago(25),
      silent: true,
    ),
    homeRow(
      4,
      'Dresso',
      shops: ['Dresso', 'Tiffo', 'Bazaro'],
      text: 'Extra 20% off jeans, today only',
      at: _ago(30),
      count: 14,
      offers: 14,
      quiet: true,
    ),
    homeRow(
      5,
      'Messages',
      title: 'Colony residents welfare association',
      text: 'Water will be off from 2 PM to 5 PM',
      at: _ago(50),
      chat: true,
      count: 3,
    ),
  ],
  earlier: _quietHome().earlier,
);

NotifMove _move() => NotifMove(
  pkg: 'com.example.photogram',
  label: 'Photogram',
  movedAt: _ms(_ago(5)),
  postsRang: 46,
  peopleQuiet: 0,
);

FakeNotifSource _home({
  NotifStatus? status,
  NotifHome? quiet,
  NotifMove? move,
  int due = 0,
  int stale = 0,
}) {
  final s =
      FakeNotifSource(status: status ?? makeStatus(lastEventAt: _ms(_ago(3))))
        ..homeQuiet = quiet ?? _quietHome()
        ..homeAll = _allHome()
        ..moveValue = move;
  s.checkStatusValue
    ..due = due > 0
    ..pickedToday = due
    ..staleCount = stale
    ..savedTotal = stale == 0 ? 0 : 1500;
  if (stale > 0) {
    s
      ..rerunRemaining = stale
      ..rerunNotifications = 1500
      ..rerunChanged = 38;
  }
  return s;
}

NotifDetail _detail(
  NotifItem item, {
  String big = '',
  String sub = '',
  String channel = '',
  List<NotifChatLine> lines = const [],
  List<NotifEventRow>? events,
  String? conversation,
}) => NotifDetail(
  item: item,
  bigText: big,
  subText: sub,
  channelName: channel,
  removedBy: '',
  revisions: [],
  lines: lines,
  events:
      events ??
      [
        NotifEventRow(
          time: item.time,
          kind: 'posted',
          decision: item.decision,
          removedBy: '',
          text: '',
        ),
      ],
  conversationTitle: conversation,
);

NotifChatLine _line(String who, String text, DateTime at) =>
    NotifChatLine(sender: who, time: _ms(at), text: text);

NotifLive _live(List<NotifLiveButton> buttons, {bool tap = true}) =>
    NotifLive(hasTap: tap, buttons: buttons);

NotifLiveButton _button(int position, String title, {bool reply = false}) =>
    NotifLiveButton(position: position, title: title, reply: reply);

NotifDetail _chat({bool long = false}) {
  final at = _ago(4);
  return _detail(
    _item(
      5,
      'Chatter',
      'Mum',
      'Did you have lunch?',
      at,
      decision: 'allowed',
      type: 'person',
      kind: 'chat',
    ),
    lines: [
      if (long)
        for (var i = 0; i < 14; i++)
          _line(
            i % 5 == 4 ? '' : 'Mum',
            i % 5 == 4 ? 'Ho, nakki' : 'Udya sakali lavkar ye, $i',
            _yesterday(9 + i ~/ 2, i),
          ),
      _line('Mum', 'Did you have lunch?', at),
    ],
  );
}

NotifPriorityRow _prio(
  String label,
  String priority, {
  String by = 'sift',
  String why = 'Mostly offers and posts',
}) => NotifPriorityRow(
  pkg: 'com.example.${label.toLowerCase()}',
  label: label,
  priority: priority,
  priorityBy: by,
  priorityWhy: why,
  total: 10,
);

List<NotifPriorityRow> _priorities() => [
  _prio('Phone', 'now', why: 'Calls and messages'),
  _prio('Chatter', 'now', why: 'Calls and messages'),
  _prio('Example Bank', 'normal', why: 'A mix of kinds'),
  _prio('Callername', 'normal', why: 'A mix of kinds'),
  _prio('Videotube', 'normal', by: 'you'),
  _prio('Photogram', 'later'),
  _prio('Worklink', 'later'),
];

NotifCheckItem _check(
  int id,
  String label,
  String title,
  String text, {
  String decision = 'held',
  String type = 'promo',
  String would = 'hold',
  String? answer,
  String? tag,
}) => NotifCheckItem(
  item: _item(
    id,
    label,
    title,
    text,
    _ago(id * 9),
    decision: decision,
    type: type,
    would: would,
  ),
  answer: answer,
  tag: tag,
);

FakeNotifSource _checkSource() => FakeNotifSource()
  ..checkList = [
    _check(1, 'Megakart', 'Price dropped', 'The shoes you saved are ₹1,799'),
    _check(
      2,
      'MyMobile',
      'Your plan ends tomorrow',
      'Recharge to keep calling',
      answer: 'mattered',
      tag: 'money',
    ),
    _check(
      3,
      'Videotube',
      'New video',
      'A channel you follow posted',
      decision: 'allowed',
      type: 'feed',
      would: 'later',
    ),
  ]
  ..checkStatusValue.firstRecordedAt = _ms(
    DateTime.now().subtract(const Duration(days: 4)),
  )
  ..checkStatusValue.checkDays = 2;

FakeNotifSource _insights() => FakeNotifSource()
  ..insightsValue = NotifInsights(
    modelLoaded: true,
    ngrams: 10000,
    today: [],
    week: [
      TypeCount(type: 'person', by: 'rule', count: 140),
      TypeCount(type: 'code', by: 'rule', count: 11),
      TypeCount(type: 'money', by: 'rule', count: 17),
      TypeCount(type: 'feed', by: 't1', count: 130),
      TypeCount(type: 'promo', by: 'rule', count: 161),
      TypeCount(type: 'promo', by: 't1', count: 9),
      TypeCount(type: 'update', by: 't1', count: 34),
    ],
    todayCounts: counts(offers: 14, posts: 9, rang: 41),
    weekCounts: counts(
      offers: 130,
      posts: 84,
      rang: 331,
      silent: 1200,
      mattered: 2,
    ),
  )
  ..selfCheckCells = [
    NotifSelfCheckCell(would: 'hold', outcome: 'opened_fast', count: 3),
    NotifSelfCheckCell(would: 'hold', outcome: 'swiped', count: 80),
    NotifSelfCheckCell(would: 'through', outcome: 'opened_fast', count: 60),
    NotifSelfCheckCell(would: 'through', outcome: 'opened_later', count: 3),
    NotifSelfCheckCell(would: 'through', outcome: 'swiped', count: 12),
  ]
  ..checkStatusValue.weekAnswered = 43
  ..checkStatusValue.weekMattered = 2
  ..checkStatusValue.fortnightDays = 2
  ..itemsByWhat = {
    'quiet_mattered': [
      _item(
        1,
        'Megakart',
        'Price dropped',
        'on the shoes you saved',
        _yesterday(18, 2),
      ),
      _item(
        2,
        'MyMobile',
        'Your plan ends tomorrow',
        'Recharge to keep calling',
        _yesterday(11, 20),
      ),
    ],
    'quiet_offers': [
      _item(3, 'Bazaro', 'Winter sale', 'Jackets from ₹199', _ago(5)),
      _item(4, 'Stylio', 'Your wishlist is 50% off till midnight', '', _ago(9)),
      _item(5, 'Lipora', 'Lipsticks', 'Buy 2, get 1 free', _ago(12)),
      _item(
        6,
        'Chatter',
        'Sample Sweets',
        'Tilgul box ₹349. Order today for Sankranti',
        _ago(30),
        kind: 'chat',
      ),
    ],
  };

FakeNotifSource _settings({bool hold = true}) =>
    FakeNotifSource(
        status: makeStatus(holdOffers: hold, recordBytes: 6 * 1024 * 1024),
      )
      ..shopsAskedList = [
        ShopOfferAnswer(pkg: 'com.example.lipora', label: 'Lipora', ring: true),
        ShopOfferAnswer(
          pkg: 'com.example.dresso',
          label: 'Dresso',
          ring: false,
        ),
      ]
      ..toClear = 2500;

/// Exports without touching the disk (a phone-like path and count).
class _ExportRepo extends NotifRepository {
  _ExportRepo(super.source, super.db);

  @override
  Future<({String path, int lines})> export() async => (
    path:
        '/storage/emulated/0/Android/data/here.sift.notif/files/'
        'sift-notifications-20261207-101500.jsonl',
    lines: 20000,
  );
}

typedef _Do = Future<void> Function(WidgetTester tester);

Future<void> _tapText(WidgetTester tester, String text) async {
  if (find.text(text).evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      find.text(text),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(find.text(text).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(text).first);
  await tester.pumpAndSettle();
}

/// The scenes: a name, what the phone says, the page, and what to do first.
/// [bottom]: also a picture of the page's end.
typedef _Scene = ({
  String name,
  FakeNotifSource Function() source,
  Widget Function(NotifRepository repo) page,
  _Do? before,
});

_Scene _scene(
  String name,
  FakeNotifSource Function() source,
  Widget Function(NotifRepository repo) page, [
  _Do? before,
]) => (name: name, source: source, page: page, before: before);

final _scenes = <_Scene>[
  _scene(
    'H1',
    () => _home(
      quiet: NotifHome(quietToday: 0, today: [], earlier: []),
    ),
    (r) => NotifHomeScreen(repository: r),
  ),
  _scene('H2', () => _home(due: 6), (r) => NotifHomeScreen(repository: r)),
  _scene('H3', _home, (r) => NotifHomeScreen(repository: r, quietOnly: false)),
  _scene(
    'H4',
    () => _home(move: _move()),
    (r) => NotifHomeScreen(repository: r),
  ),
  _scene(
    'H4u',
    () => _home(move: _move()),
    (r) => NotifHomeScreen(repository: r),
    (t) => _tapText(t, 'Undo for Photogram'),
  ),
  _scene(
    'H6',
    () => _home(
      status: makeStatus(
        listenerConnected: false,
        batteryUnrestricted: false,
        isXiaomi: true,
        lastEventAt: _ms(_ago(3)),
      ),
    ),
    (r) => NotifHomeScreen(repository: r),
    (t) async {
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
    },
  ),
  _scene(
    'H6b',
    () => _home(
      status: makeStatus(
        listenerConnected: false,
        batteryUnrestricted: false,
        lastEventAt: _ms(_ago(3)),
      ),
    ),
    (r) => NotifHomeScreen(repository: r),
    (t) async {
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
    },
  ),
  _scene(
    'H6a',
    () => _home(
      status: makeStatus(accessGranted: false, lastEventAt: _ms(_ago(3))),
    ),
    (r) => NotifHomeScreen(repository: r),
  ),
  _scene(
    'H0',
    () => _home(
      status: makeStatus(accessGranted: false, listenerConnected: false),
      quiet: NotifHome(quietToday: 0, today: [], earlier: []),
    ),
    (r) => NotifHomeScreen(repository: r),
  ),
  _scene('H9', () => _home(stale: 2600), (r) => NotifHomeScreen(repository: r)),
  _scene(
    'H9r',
    () => _home(stale: 1200),
    (r) => NotifHomeScreen(repository: r),
    (t) => _tapText(t, 'Re-sort all'),
  ),
  _scene('H9m', _home, (r) => NotifHomeScreen(repository: r), (t) async {
    await t.tap(find.byTooltip('More options'));
    await t.pumpAndSettle();
  }),
  _scene(
    'H10',
    () => _home(
      status: makeStatus(holdOffers: false, lastEventAt: _ms(_ago(3))),
      quiet: NotifHome(quietToday: 0, today: [], earlier: []),
    ),
    (r) => NotifHomeScreen(repository: r),
  ),
  _scene(
    'H11',
    () => _home()..statusThrows = true,
    (r) => NotifHomeScreen(repository: r),
  ),
  _scene(
    'D1',
    () => FakeNotifSource()
      ..detailValue = _detail(
        _item(
          1,
          'Lipora',
          'Your wishlist kajal is 40% off today',
          '',
          _ago(20),
          would: 'hold',
        ),
        channel: 'Offers',
      ),
    (r) => NotifDetailScreen(source: r.source, id: 1),
  ),
  _scene(
    'D1live',
    () => FakeNotifSource()
      ..liveValue = _live([
        _button(0, 'Archive'),
        _button(1, 'Reply', reply: true),
        _button(2, 'Mark as read'),
      ])
      ..detailValue = _detail(
        _item(
          1,
          'Mailbox',
          'Invoice for December',
          'Hello, please find the invoice for December attached.',
          _ago(20),
          decision: 'allowed',
          type: 'update',
        ),
        sub: 'accounts@example.com',
        channel: 'Mail',
      ),
    (r) => NotifDetailScreen(source: r.source, id: 1),
    (t) => _tapText(t, 'Reply'),
  ),
  _scene(
    'D2',
    () => FakeNotifSource()
      ..liveValue = _live([_button(0, 'Reply', reply: true)])
      ..detailValue = _chat(),
    (r) => NotifDetailScreen(source: r.source, id: 5),
  ),
  _scene(
    'D2long',
    () => FakeNotifSource()
      ..liveValue = _live([_button(0, 'Reply', reply: true)])
      ..detailValue = _chat(long: true),
    (r) => NotifDetailScreen(source: r.source, id: 5),
  ),
  _scene(
    'D3',
    () => FakeNotifSource()
      ..liveValue = _live([_button(0, 'Reply', reply: true)])
      ..detailValue = _chat(),
    (r) => NotifDetailScreen(source: r.source, id: 5),
    (t) async {
      await t.enterText(
        find.byKey(const ValueKey('reply-field')),
        'Yes Mum, eating now',
      );
      await t.pump();
      await t.tap(find.byKey(const ValueKey('reply-send')));
      await t.pumpAndSettle();
    },
  ),
  _scene(
    'D3f',
    () => FakeNotifSource()
      ..fireResult = 'gone'
      ..liveValue = _live([_button(0, 'Reply', reply: true)])
      ..detailValue = _chat(),
    (r) => NotifDetailScreen(source: r.source, id: 5),
    (t) async {
      await t.enterText(
        find.byKey(const ValueKey('reply-field')),
        'Haan, office se aate hue le aaunga',
      );
      await t.pump();
      await t.tap(find.byKey(const ValueKey('reply-send')));
      await t.pumpAndSettle();
    },
  ),
  _scene(
    'D4',
    () => FakeNotifSource()..detailValue = _chat(),
    (r) => NotifDetailScreen(source: r.source, id: 5),
  ),
  _scene(
    'D7',
    FakeNotifSource.new,
    (r) => NotifDetailScreen(source: r.source, id: 5),
  ),
  _scene(
    'D6',
    () => FakeNotifSource()
      ..priorityRows = _priorities()
      ..itemList = [
        _item(
          1,
          'Photogram',
          'sample.user',
          'sample.user shared a reel',
          _ago(5),
          type: 'feed',
        ),
        _item(
          2,
          'Photogram',
          'sample.artist',
          'Hi Meera, are you taking commissions in January?',
          _ago(12),
          decision: 'allowed',
          type: 'person',
          kind: 'chat',
        ),
        _item(
          3,
          'Photogram',
          'sample.maker',
          'sample.maker posted a reel',
          _yesterday(21, 12),
          decision: 'allowed',
          type: 'feed',
        ),
      ],
    (r) => NotifAppScreen(
      repository: r,
      pkg: 'com.example.photogram',
      label: 'Photogram',
      quietOnly: false,
    ),
  ),
  _scene(
    'A1',
    () => FakeNotifSource(
      apps_: [
        appRow(
          'a',
          'Dresso',
          priority: 'normal',
          by: 'sift',
          why: 'A mix of kinds',
        ),
        appRow(
          'i',
          'Photogram',
          priority: 'later',
          by: 'sift',
          why: 'Mostly offers and posts',
        ),
        appRow(
          'p',
          'App store',
          priority: 'normal',
          by: 'you',
          cantHold: true,
          flooding: true,
        ),
        appRow(
          'w',
          'Chatter',
          priority: 'now',
          by: 'sift',
          why: 'Calls and messages',
        ),
      ],
    ),
    (r) => NotifAppsScreen(repository: r),
  ),
  _scene(
    'A2',
    () => FakeNotifSource()..priorityRows = _priorities(),
    (r) => NotifPriorityScreen(repository: r),
  ),
  _scene(
    'A2s',
    () => FakeNotifSource()..priorityRows = _priorities(),
    (r) => NotifPriorityScreen(repository: r),
    (t) async {
      await t.longPress(find.text('Example Bank'));
      await t.pumpAndSettle();
      await _tapText(t, 'Callername');
    },
  ),
  _scene(
    'A3',
    () => FakeNotifSource()..priorityRows = _priorities(),
    (r) => NotifPriorityScreen(repository: r),
    (t) => _tapText(t, 'Callername'),
  ),
  _scene(
    'A4',
    () => FakeNotifSource()..priorityRows = _priorities(),
    (r) => NotifPriorityScreen(repository: r),
    (t) async {
      await t.longPress(find.text('Example Bank'));
      await t.pumpAndSettle();
      await _tapText(t, 'Callername');
      await _tapText(t, 'Move to…');
      await t.tap(find.byKey(const ValueKey('pick-later')));
      await t.pumpAndSettle();
    },
  ),
  _scene('C1', _checkSource, (r) => NotifCheckScreen(source: r.source)),
  _scene(
    'C1off',
    () => _checkSource()..checkStatusValue.notifAllowed = false,
    (r) => NotifCheckScreen(source: r.source),
  ),
  _scene(
    'C2',
    () => _checkSource()
      ..shopQuestions = [
        for (final (i, n) in ['Lipora', 'Dresso', 'Sample Sweets'].indexed)
          ShopOfferQuestion(pkg: 'p$i', label: n, held: 5 - 2 * i, day: 'd'),
      ],
    (r) => NotifCheckScreen(source: r.source),
    (t) => _tapText(t, 'The rest were fine'),
  ),
  _scene('C4', FakeNotifSource.new, (r) => NotifCheckScreen(source: r.source)),
  _scene('S1', _settings, (r) => NotifSettingsScreen(repository: r)),
  _scene(
    'S1o',
    () => _settings(hold: false),
    (r) => NotifSettingsScreen(repository: r),
  ),
  _scene('S3', _settings, (r) => NotifShopsScreen(source: r.source)),
  _scene('S5', _settings, (r) => QuietHoursScreen(source: r.source)),
  _scene('S6', _settings, (r) => NotifSettingsScreen(repository: r), (t) async {
    await _tapText(t, 'Older than…');
    await _tapText(t, '90 days');
  }),
  _scene('S6d', _settings, (r) => NotifSettingsScreen(repository: r), (
    t,
  ) async {
    await _tapText(t, 'Older than…');
    await _tapText(t, '90 days');
    await _tapText(t, 'Clear 2,500');
  }),
  _scene(
    'S7',
    _settings,
    (r) => NotifSettingsScreen(repository: _ExportRepo(r.source, r.db)),
    (t) => _tapText(t, 'Export record'),
  ),
  _scene(
    'P1',
    () => FakeNotifSource(
      status: makeStatus(isXiaomi: true, lastEventAt: _ms(_ago(2))),
    ),
    (r) => NotifSetupScreen(source: r.source),
  ),
  _scene(
    'P0',
    () => FakeNotifSource(
      status: makeStatus(
        accessGranted: false,
        listenerConnected: false,
        batteryUnrestricted: false,
        isXiaomi: true,
        restrictedSettingsLikely: true,
      ),
    )..checkStatusValue.notifAllowed = false,
    (r) => NotifSetupScreen(source: r.source),
  ),
  _scene('I1', _insights, (r) => NotifInsightsScreen(source: r.source)),
  _scene(
    'I2',
    _insights,
    (r) =>
        NotifListScreen.of(source: r.source, what: 'quiet_offers', today: true),
  ),
  _scene('I3', _insights, (r) => SelfCheckScreen(source: r.source)),
];

void main() {
  tearDown(() => holdOffersNow.value = true);
  for (final s in [...shotSizes, largestText]) {
    for (final scene in _scenes) {
      testWidgets('${scene.name} — ${s.name}', skip: shotsSkip != null, (
        tester,
      ) async {
        await loadShotFonts();
        setShotView(tester, s);
        final db = DerivedDb(NativeDatabase.memory());
        await tester.pumpWidget(
          shotApp(scene.page(NotifRepository(scene.source(), db)), s),
        );
        await tester.pumpAndSettle();
        await scene.before?.call(tester);
        await takeShot(tester, scene.name, s);
        await tester.pumpWidget(const SizedBox());
        final closing = db.close();
        await tester.pump(const Duration(seconds: 11));
        await closing;
      });
    }
  }
}
