// Sift Notif's home: the two chips and their rows, the one note over them,
// and how Sift Notif opens.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sift_notif/features/notif/data/notif_source.dart';
import 'package:sift_notif/features/notif/ui/app_name.dart';
import 'package:sift_notif/features/notif/ui/notif_app_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_apps_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_check_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_detail_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_home_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_insights_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_list_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_settings_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_setup_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_types.dart';
import 'package:sift_notif/features/notif/ui/notif_widgets.dart';
import 'package:sift_notif/shell/launch_targets.dart';
import 'package:sift_notif/sorter_app.dart';

import 'support/notif_fakes.dart';
import 'support/notif_pump.dart';

class _Launch extends LaunchTargets {
  _Launch([this.initial]);

  String? initial;

  /// Delivers a target while Sift Notif is open (Android's `open`).
  void Function(String target)? onOpen;

  /// Times Sift Notif asked to leave (Back on its bottom screen).
  int leaves = 0;

  @override
  Future<String?> take() async {
    final t = initial;
    initial = null;
    return t;
  }

  @override
  void listen(void Function(String target) onOpen) => this.onOpen = onOpen;

  @override
  void stop(void Function(String target) onOpen) => this.onOpen = null;

  @override
  Future<void> leave() async => leaves++;
}

/// Starts Sift Notif, the notification sorter, on [source].
Future<_Launch> _start(
  WidgetTester tester,
  FakeNotifSource source, [
  String? target,
]) async {
  final launch = _Launch(target);
  final repo = repoFor(source);
  await tester.pumpWidget(
    SorterApp(notifDeps: () => (repository: repo), launch: launch),
  );
  await tester.pumpAndSettle();
  return launch;
}

Future<void> _home(WidgetTester tester, FakeNotifSource source) =>
    show(tester, NotifHomeScreen(repository: repoFor(source)));

bool _quietPicked(WidgetTester tester) =>
    tester.widget<PickChip>(key('chip-quiet')).picked;

final _today = DateTime.now();
final _before = _today.subtract(const Duration(days: 1));

NotifHome _quiet() => NotifHome(
  quietToday: 23,
  today: [
    homeRow(
      1,
      'Dresso',
      shops: ['Dresso', 'Tiffo'],
      shopPkgs: ['p.dresso', 'p.tiffo'],
      text: 'Extra 20% off',
      at: _today,
      count: 14,
      offers: 14,
      quiet: true,
    ),
    homeRow(
      2,
      'Photogram',
      text: 'sample.user shared a reel',
      at: _today,
      count: 9,
      posts: 9,
      quiet: true,
    ),
  ],
  earlier: [
    homeRow(
      3,
      'Dinely',
      title: 'Flat 60% off',
      at: _before,
      offers: 1,
      quiet: true,
    ),
  ],
);

NotifMove _move() => NotifMove(
  pkg: 'com.example.photogram',
  label: 'Photogram',
  movedAt: at(_today),
  postsRang: 46,
  peopleQuiet: 0,
);

void main() {
  tearDown(() => holdOffersNow.value = true);

  group('the list', () {
    testNotif('kept quiet: the count, today, then Earlier', (tester) async {
      await _home(tester, FakeNotifSource()..homeQuiet = _quiet());
      expect(find.text('23 kept quiet'), findsOneWidget);
      expect(_quietPicked(tester), isTrue);
      expect(find.text('Dresso, Tiffo'), findsOneWidget);
      expect(find.text('Extra 20% off'), findsOneWidget);
      final marks = [
        for (final m in tester.widgetList<CameMark>(find.byType(CameMark)))
          (m.text, m.quiet),
      ];
      expect(marks, [
        ('14 offers', true),
        ('9 posts', true),
        ('1 offer', true),
      ]);
      final earlier = tester.getTopLeft(find.text('Earlier')).dy;
      expect(tester.getTopLeft(find.text('Photogram')).dy, lessThan(earlier));
      expect(tester.getTopLeft(find.text('Dinely')).dy, greaterThan(earlier));
      expect(find.text('Older ones are under Apps.'), findsOneWidget);
    });

    testNotif('All: rang has the bell, a silent one only its time', (
      tester,
    ) async {
      final source = FakeNotifSource()
        ..homeQuiet = _quiet()
        ..homeAll = NotifHome(
          quietToday: 23,
          today: [
            homeRow(
              1,
              'Chatter',
              title: 'Mum',
              text: 'Kuthe ahes?',
              at: _today,
              chat: true,
            ),
            homeRow(2, 'Weather', text: 'Rain', at: _today, silent: true),
          ],
          earlier: [],
        );
      await _home(tester, source);
      await tester.tap(key('chip-all'));
      await tester.pumpAndSettle();
      expect(_quietPicked(tester), isFalse);
      // The count stays: it is today's, whichever list shows.
      expect(find.text('23 kept quiet'), findsOneWidget);
      // A person's chat goes by their name.
      expect(find.text('Mum'), findsOneWidget);
      final [aai, weather] = tester
          .widgetList<CameMark>(find.byType(CameMark))
          .toList();
      expect((aai.quiet, aai.silent), (false, false));
      expect((weather.quiet, weather.silent), (false, true));
      expect(
        find.descendant(
          of: find.byWidget(weather),
          matching: find.byType(Icon),
        ),
        findsNothing,
      );
      expect(find.bySemanticsLabel(RegExp('Came silently, ')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Rang, ')), findsOneWidget);
    });

    testNotif('nothing yet, and nothing today', (tester) async {
      final source = FakeNotifSource();
      await _home(tester, source);
      expect(find.text('0 kept quiet'), findsOneWidget);
      expect(find.text('Nothing kept quiet yet'), findsOneWidget);
      expect(find.text('Offers will be kept quiet here.'), findsOneWidget);
      expect(find.text('Older ones are under Apps.'), findsNothing);
      await tester.tap(key('chip-all'));
      await tester.pumpAndSettle();
      expect(find.text('No notifications yet'), findsOneWidget);

      source.homeQuiet = NotifHome(
        quietToday: 0,
        today: [],
        earlier: _quiet().earlier,
      );
      await tester.tap(key('chip-quiet'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing kept quiet today'), findsOneWidget);
      expect(find.text('Dinely'), findsOneWidget);
    });

    testNotif('Hold offers off: everything rings, with the way back', (
      tester,
    ) async {
      await _home(
        tester,
        FakeNotifSource(status: makeStatus(holdOffers: false)),
      );
      expect(find.text('Everything rings'), findsOneWidget);
      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(NotifSettingsScreen), findsOneWidget);
    });

    testNotif('cannot load, and Try again', (tester) async {
      final source = FakeNotifSource()..homeThrows = true;
      await _home(tester, source);
      expect(find.text('Cannot load notifications'), findsOneWidget);
      // No number it hasn't read.
      expect(find.textContaining('kept quiet'), findsNothing);
      source
        ..homeThrows = false
        ..homeQuiet = _quiet();
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Photogram'), findsOneWidget);
    });

    testNotif('a reload that fails keeps the list', (tester) async {
      final source = FakeNotifSource()..homeQuiet = _quiet();
      await _home(tester, source);
      source
        ..homeThrows = true
        ..change();
      await tester.pumpAndSettle();
      expect(find.text('Photogram'), findsOneWidget);
    });
  });

  group('a row opens', () {
    testNotif('shops together: the offers kept quiet that day', (tester) async {
      final source = FakeNotifSource()..homeQuiet = _quiet();
      await _home(tester, source);
      await tester.tap(find.text('Dresso, Tiffo'));
      await tester.pumpAndSettle();
      expect(find.byType(NotifListScreen), findsOneWidget);
      expect(find.text('Offers kept quiet'), findsOneWidget);
      expect(source.shopItemsCalls.single.$1, ['p.dresso', 'p.tiffo']);
      expect(source.shopItemsCalls.single.$2, isTrue);
    });

    testNotif('shops together, earlier: as many as the row says', (
      tester,
    ) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 0, 1);
      NotifItem offer(int id, String pkg, DateTime at, {String kind = ''}) =>
          item(
            id,
            'Offer $id',
            'x',
            at.millisecondsSinceEpoch,
            pkg: pkg,
            label: pkg,
            decision: 'held',
            kind: kind.isEmpty ? 'normal' : kind,
          );
      final before = today.subtract(const Duration(days: 2));
      final source = FakeNotifSource()
        ..homeQuiet = NotifHome(
          quietToday: 1,
          today: [],
          earlier: [
            homeRow(
              2,
              'Dresso',
              shops: ['Dresso', 'Lipora'],
              shopPkgs: ['p.dresso', 'p.lipora'],
              at: before,
              count: 2,
              offers: 2,
              quiet: true,
            ),
          ],
        )
        ..itemList = [
          offer(1, 'p.dresso', today),
          offer(2, 'p.dresso', before),
          offer(3, 'p.lipora', before),
          offer(4, 'p.other', before), // it had posts too: its own row
          offer(5, 'p.dresso', before, kind: 'chat'),
          offer(6, 'p.dresso', today.subtract(const Duration(days: 9))),
        ];
      await _home(tester, source);
      expect(came('2 offers'), findsOneWidget);
      await tester.tap(find.text('Dresso, Lipora'));
      await tester.pumpAndSettle();
      expect(find.byType(NotifItemRow), findsNWidgets(2));
      expect(find.textContaining('before today'), findsOneWidget);
    });

    testNotif('an app with several: its page, on the kept-quiet ones', (
      tester,
    ) async {
      final source = FakeNotifSource()..homeQuiet = _quiet();
      await _home(tester, source);
      await tester.tap(find.text('Photogram'));
      await tester.pumpAndSettle();
      expect(find.byType(NotifAppScreen), findsOneWidget);
      expect(_quietPicked(tester), isTrue);
      expect(source.calls, contains('markSeen:com.example.photogram'));
    });

    testNotif('one alone: that one, and it counts as looked at', (
      tester,
    ) async {
      final source = FakeNotifSource()
        ..homeQuiet = _quiet()
        ..detailValue = detailOf(item(3, 'Flat 60% off', '', at(_before)));
      await _home(tester, source);
      await tester.tap(find.text('Dinely'));
      await tester.pumpAndSettle();
      expect(find.byType(NotifDetailScreen), findsOneWidget);
      expect(source.calls, contains('markSeen:com.example.dinely'));
    });
  });

  testNotif('the menu opens its four pages', (tester) async {
    await _home(tester, FakeNotifSource());
    for (final (label, page) in [
      ('Permissions', NotifSetupScreen),
      ('Settings', NotifSettingsScreen),
      ('Insights', NotifInsightsScreen),
      ('Apps', NotifAppsScreen),
    ]) {
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.byType(page), findsOneWidget, reason: label);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
  });

  group('the daily check’s row', () {
    testNotif('only while it is due, with what is left', (tester) async {
      final source = FakeNotifSource();
      source.checkStatusValue
        ..pickedToday = 8
        ..answeredToday = 2;
      await _home(tester, source);
      expect(key('check-due'), findsNothing);

      source.checkStatusValue.due = true;
      source.change();
      await tester.pumpAndSettle();
      expect(find.text('6 to look at'), findsOneWidget);
      await tester.tap(key('check-due'));
      await tester.pumpAndSettle();
      expect(find.byType(NotifCheckScreen), findsOneWidget);
    });

    testNotif('all answered: gone', (tester) async {
      final source = FakeNotifSource();
      source.checkStatusValue
        ..due = true
        ..pickedToday = 8
        ..answeredToday = 8;
      await _home(tester, source);
      expect(key('check-due'), findsNothing);
    });
  });

  group('Sift Notif stopped', () {
    testNotif('access off: at once, red, and its button opens access', (
      tester,
    ) async {
      final source = FakeNotifSource(
        status: makeStatus(
          accessGranted: false,
          listenerConnected: false,
          lastEventAt: 1000,
        ),
      );
      await _home(tester, source);
      expect(find.text('$siftNotif stopped'), findsOneWidget);
      expect(find.text('Everything rings'), findsOneWidget);
      expect(find.text('Notification access is off.'), findsOneWidget);
      await tester.tap(key('stopped-fix'));
      await tester.pumpAndSettle();
      expect(source.calls, contains('access'));
    });

    testNotif('its title stops growing at 1.5, so that the name stays whole', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 1600);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _home(
        tester,
        FakeNotifSource(
          status: makeStatus(
            accessGranted: false,
            listenerConnected: false,
            lastEventAt: 1000,
          ),
        ),
      );
      final title = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.text('$siftNotif stopped'),
          matching: find.byType(RichText),
        ),
      );
      expect(title.textScaler.scale(28), 42);
    });

    testNotif('not connected: only when it lasts 5 seconds', (tester) async {
      final source = FakeNotifSource(
        status: makeStatus(
          listenerConnected: false,
          batteryUnrestricted: false,
          isXiaomi: true,
          lastEventAt: 1000,
        ),
      );
      await _home(tester, source);
      expect(key('stopped-note'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      expect(key('stopped-note'), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(key('stopped-note'), findsOneWidget);
      expect(find.text('Your phone may have put it to sleep.'), findsOneWidget);
      await tester.tap(key('stopped-fix'));
      await tester.pumpAndSettle();
      expect(source.calls, contains('batterySaver'));
      // Back, and nothing changed (a phone's own battery page isn't always one
      // Android tells Sift Notif about): the next thing to try, not the same
      // again.
      expect(find.text('Your phone may have put it to sleep.'), findsNothing);
      expect(find.text('Switch it off, then on, tap Allow'), findsOneWidget);

      // Connected again: the note goes without a touch.
      source.statusValue = makeStatus(lastEventAt: 1000);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(key('stopped-note'), findsNothing);
    });

    testNotif('connected within the 5 seconds: never said', (tester) async {
      final source = FakeNotifSource(
        status: makeStatus(listenerConnected: false, lastEventAt: 1000),
      );
      await _home(tester, source);
      source.statusValue = makeStatus(lastEventAt: 1000);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(key('stopped-note'), findsNothing);
    });

    testNotif('other phones: Android’s own battery question', (tester) async {
      final source = FakeNotifSource(
        status: makeStatus(
          listenerConnected: false,
          batteryUnrestricted: false,
          lastEventAt: 1000,
        ),
      );
      await _home(tester, source);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove battery limits'));
      await tester.pumpAndSettle();
      expect(source.calls, contains('battery'));
      // You said no there: Android knows the limit is still on, so it's asked
      // again.
      expect(find.text('Remove battery limits'), findsOneWidget);
    });

    testNotif('no limits and still nothing: access off, then on', (
      tester,
    ) async {
      final source = FakeNotifSource(
        status: makeStatus(listenerConnected: false, lastEventAt: 1000),
      );
      await _home(tester, source);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.text('Switch it off, then on, tap Allow'), findsOneWidget);
      await tester.tap(key('stopped-fix'));
      await tester.pumpAndSettle();
      expect(source.calls, contains('access'));
    });

    testNotif('a new phone is not “stopped”: it is not on yet', (tester) async {
      await _home(
        tester,
        FakeNotifSource(
          status: makeStatus(accessGranted: false, listenerConnected: false),
        ),
      );
      expect(key('stopped-note'), findsNothing);
      expect(find.text('$siftNotif is not on yet'), findsOneWidget);
      await tester.tap(find.text('Set up $siftNotif'));
      await tester.pumpAndSettle();
      expect(find.byType(NotifSetupScreen), findsOneWidget);
    });
  });

  group('Sift Notif moved an app by itself', () {
    testNotif('said once, with what it rests on; Undo takes it back', (
      tester,
    ) async {
      final source = FakeNotifSource()
        ..homeQuiet = _quiet()
        ..moveValue = _move();
      await _home(tester, source);
      expect(
        find.text('$siftNotif now keeps Photogram posts quiet'),
        findsOneWidget,
      );
      expect(
        find.text(
          '46 posts rang this week · no message from a person kept quiet',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Undo for Photogram'));
      await tester.pumpAndSettle();
      expect(source.setPriorities.single.$1, ['com.example.photogram']);
      expect(source.setPriorities.single.$2, 'normal');
      expect(find.text('Photogram’s posts ring again'), findsOneWidget);
      expect(find.text('You chose Normal.'), findsOneWidget);
      expect(key('moved-note'), findsNothing);
    });

    testNotif('on a small phone what Undo did is in sight', (tester) async {
      tester.view.physicalSize = const Size(360, 560);
      final source = FakeNotifSource()
        ..homeQuiet = _quiet()
        ..moveValue = _move();
      await _home(tester, source);
      await tester.scrollUntilVisible(
        find.text('Undo for Photogram'),
        80,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Notifications').hitTestable(), findsOneWidget);
      expect(find.textContaining('now keeps').hitTestable(), findsNothing);
      await tester.tap(find.text('Undo for Photogram'));
      await tester.pumpAndSettle();
      expect(
        find.text('Photogram’s posts ring again').hitTestable(),
        findsOneWidget,
      );
    });

    // It went on saying "You chose Normal" after you chose again.
    testNotif('what Undo did goes once you have been on another page', (
      tester,
    ) async {
      final source = FakeNotifSource()
        ..homeQuiet = _quiet()
        ..moveValue = _move();
      await _home(tester, source);
      await tester.tap(find.text('Undo for Photogram'));
      await tester.pumpAndSettle();
      expect(find.text('Photogram’s posts ring again'), findsOneWidget);
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apps'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Photogram’s posts ring again'), findsNothing);
    });

    testNotif('OK drops it and changes nothing', (tester) async {
      final source = FakeNotifSource()..moveValue = _move();
      await _home(tester, source);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(source.dropped, ['com.example.photogram']);
      expect(source.setPriorities, isEmpty);
      expect(key('moved-note'), findsNothing);
    });

    testNotif('opening that app drops it too', (tester) async {
      final source = FakeNotifSource()
        ..homeQuiet = _quiet()
        ..moveValue = _move();
      await _home(tester, source);
      await tester.tap(find.text('Photogram'));
      await tester.pumpAndSettle();
      expect(source.dropped, ['com.example.photogram']);
    });
  });

  group('Sift Notif’s sorting got better', () {
    testNotif('Re-sort all says what changed, then the note goes', (
      tester,
    ) async {
      final source = FakeNotifSource()
        ..rerunRemaining = 120
        ..rerunNotifications = 110
        ..rerunChanged = 38;
      source.checkStatusValue
        ..staleCount = 120
        ..savedTotal = 1500;
      await _home(tester, source);
      expect(find.text('$siftNotif’s sorting got better'), findsOneWidget);
      expect(
        find.text('Give 1,500 saved notifications the new rules.'),
        findsOneWidget,
      );
      await tester.tap(key('re-run-all'));
      await tester.pumpAndSettle();
      expect(source.reclassifyCalls, [0]);
      expect(
        find.text('Re-sorted 110 notifications: 38 changed'),
        findsOneWidget,
      );
      expect(key('resort-note'), findsNothing);
    });

    testNotif('a run survives home reloading', (tester) async {
      final gate = Completer<void>();
      final source = FakeNotifSource()
        ..rerunRemaining = 3000
        ..rerunNotifications = 1500
        ..reclassifyGate = gate;
      source.checkStatusValue.staleCount = 3000;
      await _home(tester, source);
      await tester.tap(key('re-run-all'));
      await tester.pump();
      expect(key('re-run-stop'), findsOneWidget);
      // The record changes mid-run: home reloads around the note.
      source.change();
      await tester.pump(const Duration(seconds: 1));
      expect(key('re-run-stop'), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(
        find.text('Re-sorted 3,000 notifications: 0 changed'),
        findsOneWidget,
      );
    });

    testNotif('a run survives home failing to load', (tester) async {
      final gate = Completer<void>();
      final source = FakeNotifSource()
        ..rerunRemaining = 3000
        ..rerunNotifications = 1500
        ..reclassifyGate = gate;
      source.checkStatusValue.staleCount = 3000;
      await _home(tester, source);
      await tester.tap(key('re-run-all'));
      await tester.pump();
      source
        ..homeThrows = true
        ..change();
      await tester.pump(const Duration(seconds: 1));
      expect(key('re-run-stop'), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(source.reclassifyCalls, [0, 1500]);
    });

    testNotif('nothing stale: no note', (tester) async {
      await _home(tester, FakeNotifSource());
      expect(key('resort-note'), findsNothing);
    });
  });

  testNotif('one note at a time: stopped, then moved, then sorting', (
    tester,
  ) async {
    final source = FakeNotifSource(
      status: makeStatus(
        accessGranted: false,
        listenerConnected: false,
        lastEventAt: 1000,
      ),
    )..moveValue = _move();
    source.checkStatusValue.staleCount = 10;
    await _home(tester, source);
    expect(key('stopped-note'), findsOneWidget);
    expect(key('moved-note'), findsNothing);
    expect(key('resort-note'), findsNothing);

    source
      ..statusValue = makeStatus(lastEventAt: 1000)
      ..change();
    await tester.pumpAndSettle();
    expect(key('stopped-note'), findsNothing);
    expect(key('moved-note'), findsOneWidget);
    expect(key('resort-note'), findsNothing);

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(key('resort-note'), findsOneWidget);
  });

  group('opening Sift Notif', () {
    testNotif('on what it kept quiet, with nothing under it', (tester) async {
      await _start(tester, FakeNotifSource());
      expect(find.byType(NotifHomeScreen), findsOneWidget);
      expect(_quietPicked(tester), isTrue);
      expect(find.byType(BackButton), findsNothing);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).title,
        'Sift Notif',
      );
    });

    testNotif('Back on home leaves Sift Notif; home is still there', (
      tester,
    ) async {
      final launch = await _start(tester, FakeNotifSource());
      final first = tester.state(find.byType(NotifHomeScreen));
      await tester.binding.handlePopRoute(); // Android Back
      await tester.pumpAndSettle();
      expect(launch.leaves, 1);
      expect(tester.state(find.byType(NotifHomeScreen)), same(first));
    });

    testNotif('the permanent notification brings the kept-quiet list back, '
        'from All and from a screen on top, without a second home', (
      tester,
    ) async {
      final launch = await _start(tester, FakeNotifSource());
      final first = tester.state(find.byType(NotifHomeScreen));
      await tester.tap(key('chip-all'));
      await tester.pumpAndSettle();
      expect(_quietPicked(tester), isFalse);
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      unawaited(
        nav.push(MaterialPageRoute<void>(builder: (_) => const Text('on top'))),
      );
      await tester.pumpAndSettle();

      launch.onOpen!(LaunchTargets.notif);
      await tester.pumpAndSettle();
      expect(find.text('on top'), findsNothing);
      expect(find.byType(NotifHomeScreen), findsOneWidget);
      expect(tester.state(find.byType(NotifHomeScreen)), same(first));
      expect(_quietPicked(tester), isTrue);
    });

    testNotif('the daily check opens on top of home; Back returns to it', (
      tester,
    ) async {
      final launch = await _start(
        tester,
        FakeNotifSource(),
        LaunchTargets.check,
      );
      expect(find.byType(NotifCheckScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(NotifCheckScreen), findsNothing);
      expect(find.byType(NotifHomeScreen), findsOneWidget);
      expect(launch.leaves, 0);
    });

    testNotif('an unknown target does nothing', (tester) async {
      for (final t in ['sms', 'compose:123:hi', 'notes']) {
        await _start(tester, FakeNotifSource(), t);
        expect(find.byType(NotifHomeScreen), findsOneWidget);
        expect(find.byType(BackButton), findsNothing);
        await tester.pumpWidget(const SizedBox()); // a fresh app next round
      }
    });

    testNotif('the daily check over another screen: that screen goes', (
      tester,
    ) async {
      final launch = await _start(tester, FakeNotifSource());
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      unawaited(
        nav.push(MaterialPageRoute<void>(builder: (_) => const Text('on top'))),
      );
      await tester.pumpAndSettle();
      launch.onOpen!(LaunchTargets.check);
      await tester.pumpAndSettle();
      expect(find.text('on top'), findsNothing);
      expect(find.byType(NotifCheckScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(NotifHomeScreen), findsOneWidget);
    });

    testNotif('a tap on Sift Notif’s notification while the shops sheet is up '
        'leaves home on screen, never a blank one', (tester) async {
      final source = FakeNotifSource()
        ..checkList = [
          NotifCheckItem(
            item: item(1, 'First one', 'Text 1', 1000, decision: 'held'),
          ),
        ]
        ..shopQuestions = [
          ShopOfferQuestion(
            pkg: 'p.a',
            label: 'Alpha shop',
            held: 2,
            day: '2026-11-28',
          ),
        ];
      final launch = await _start(tester, source, LaunchTargets.check);
      await tester.tap(find.text('The rest were fine'));
      await tester.pumpAndSettle();
      expect(find.text('Should this shop’s offers ring?'), findsOneWidget);

      launch.onOpen!(LaunchTargets.notif);
      await tester.pumpAndSettle();
      expect(find.byType(NotifCheckScreen), findsNothing);
      expect(find.byType(NotifHomeScreen), findsOneWidget);
      expect(_quietPicked(tester), isTrue);
    });

    testNotif('home reloads when Sift Notif comes back, and on a tap of its '
        'notification while it is showing', (tester) async {
      final source = FakeNotifSource();
      final launch = await _start(tester, source);
      final atStart = source.statusCalls;
      launch.onOpen!(LaunchTargets.notif);
      await tester.pumpAndSettle();
      expect(source.statusCalls, greaterThan(atStart));

      final afterTap = source.statusCalls;
      for (final s in const [
        AppLifecycleState.resumed,
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
      expect(source.statusCalls, greaterThan(afterTap));
    });

    testNotif('out of sight, a stopped Sift Notif is not asked about every few '
        'seconds', (tester) async {
      final source = FakeNotifSource(
        status: makeStatus(listenerConnected: false, lastEventAt: 1000),
      );
      await _start(tester, source);
      for (final s in const [
        AppLifecycleState.resumed,
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      final asked = source.statusCalls;
      await tester.pump(const Duration(minutes: 1));
      expect(source.statusCalls, asked);
      for (final s in const [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(key('stopped-note'), findsOneWidget);
    });
  });
}
