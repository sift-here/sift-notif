// Sift Notif's lists, an app's page, Apps, Insights, the self-check and
// Permissions.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sift_notif/features/notif/data/notif_source.dart';
import 'package:sift_notif/features/notif/ui/app_name.dart';
import 'package:sift_notif/features/notif/ui/notif_app_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_apps_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_detail_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_insights_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_list_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_priority_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_self_check.dart';
import 'package:sift_notif/features/notif/ui/notif_setup_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_types.dart';
import 'package:sift_notif/features/notif/ui/notif_widgets.dart';

import 'support/notif_fakes.dart';
import 'support/notif_pump.dart';

final _now = DateTime.now();

List<String> _marks(WidgetTester tester) => [
  for (final m in tester.widgetList<CameMark>(find.byType(CameMark))) m.text,
];

void main() {
  group('a list behind a number', () {
    testNotif('how many, then each with its app, by day', (tester) async {
      final source = FakeNotifSource()
        ..itemsByWhat = {
          'rang': [
            item(1, 'Payment received', '₹120.00', at(_now), label: 'Bank'),
            item(2, 'Parcel', 'on its way', dayStart(1) + 8 * 3600000),
          ],
        };
      await show(
        tester,
        NotifListScreen.of(source: source, what: 'rang', today: false),
      );
      expect(find.text('Rang'), findsOneWidget); // the page's name
      expect(find.textContaining('in the last 7 days'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('Bank'), findsOneWidget);
      expect(find.text('Payment received: ₹120.00'), findsOneWidget);
      expect(source.itemsOfCalls, [('rang', dayStart(6))]);
      // Nothing here was kept quiet: nothing to let go of.
      expect(source.calls.where((c) => c.startsWith('markSeen')), isEmpty);

      source.detailValue = detailOf(item(2, 'Parcel', 'on its way', 1000));
      await tester.tap(find.text('Parcel: on its way'));
      await tester.pumpAndSettle();
      expect(find.byType(NotifDetailScreen), findsOneWidget);
    });

    testNotif('offers: ads sent as a chat stand apart; all count as seen', (
      tester,
    ) async {
      final source = FakeNotifSource()
        ..itemsByWhat = {
          'quiet_offers': [
            item(
              1,
              'Flat 40% off',
              '',
              at(_now),
              pkg: 'shop',
              label: 'Shop',
              decision: 'held',
              seen: false,
            ),
            item(
              2,
              'Sample Gadgets',
              'iPhone at half price',
              at(_now),
              pkg: 'wa',
              label: 'Chatter',
              kind: 'chat',
              decision: 'held',
              seen: false,
            ),
          ],
        };
      await show(
        tester,
        NotifListScreen.of(source: source, what: 'quiet_offers', today: true),
      );
      expect(find.text('Offers · 1'), findsOneWidget);
      expect(find.text('Ads sent as a chat · 1'), findsOneWidget);
      expect(find.text('Sample Gadgets'), findsOneWidget);
      expect(source.calls, containsAll(['markSeen:shop', 'markSeen:wa']));
    });

    testNotif('only offers: one group', (tester) async {
      final source = FakeNotifSource()
        ..itemsByWhat = {
          'quiet_offers': [
            item(1, 'Flat 40% off', '', at(_now), decision: 'held'),
          ],
        };
      await show(
        tester,
        NotifListScreen.of(source: source, what: 'quiet_offers', today: true),
      );
      expect(find.text('Offers · 1'), findsOneWidget);
      expect(find.text('Flat 40% off'), findsOneWidget);
      expect(find.textContaining('Ads sent'), findsNothing);
      expect(find.text('Today'), findsNothing);
    });

    testNotif('none, and more than it shows', (tester) async {
      final source = FakeNotifSource();
      await show(
        tester,
        NotifListScreen.of(source: source, what: 'quiet_posts', today: true),
      );
      expect(find.text('Nothing today.'), findsOneWidget);

      source.itemsByWhat = {
        'quiet': [
          for (var i = 0; i < listLimit; i++)
            item(i, 'Deal $i', '', at(_now), decision: 'held'),
        ],
      };
      await tester.pumpWidget(const SizedBox());
      await show(
        tester,
        NotifListScreen.of(source: source, what: 'quiet', today: true),
      );
      expect(find.textContaining('500+'), findsOneWidget);
    });
  });

  group('an app’s page', () {
    Future<void> page(
      WidgetTester tester,
      FakeNotifSource source, {
      bool quietOnly = false,
    }) => show(
      tester,
      NotifAppScreen(
        repository: repoFor(source),
        pkg: 'com.example.a',
        label: 'Alpha',
        quietOnly: quietOnly,
      ),
    );

    testNotif('by day; each says whether it rang, was kept quiet, or came '
        'silently', (tester) async {
      final source = FakeNotifSource()
        ..itemList = [
          item(1, 'Deal', 'new', at(_now), decision: 'held'),
          item(2, 'Message', 'hi', at(_now)),
          item(3, 'Backup', 'done', at(_now), silent: true),
          item(4, 'Old', 'text', at(DateTime(2020, 3, 5, 8))),
        ];
      await page(tester, source);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Thu 5 Mar 2020'), findsOneWidget);
      final [deal, message, backup, old] = _marks(tester);
      expect(deal, startsWith('Quiet '));
      expect(message, startsWith('Rang '));
      expect(backup, matches(RegExp(r'^\d')));
      expect(old, 'Rang 8:00 AM');
      // Its own page: the app isn't named again on each row.
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Deal'), findsOneWidget);
      // Opened on All: nothing was looked at yet.
      expect(source.calls, isEmpty);
    });

    testNotif('its priority, who chose it, and Change with Undo', (
      tester,
    ) async {
      final source = FakeNotifSource()
        ..priorityRows = [
          prio('com.example.a', 'Alpha', 'later', 'Mostly offers and posts'),
        ];
      await page(tester, source, quietOnly: true);
      expect(source.calls, contains('markSeen:com.example.a'));
      expect(textIn('app-priority', 'Can wait'), findsOneWidget);
      expect(
        find.text(
          'Offers and posts are kept quiet. The rest rings.\n'
          '$siftNotif chose this: mostly offers and posts',
        ),
        findsOneWidget,
      );
      await tester.tap(key('app-priority'));
      await tester.pumpAndSettle();
      await tester.tap(key('pick-now'));
      await tester.pumpAndSettle();
      expect(source.setPriorities.single.$2, 'now');
      expect(textIn('app-priority', 'Right away'), findsOneWidget);
      expect(find.textContaining('You chose this'), findsOneWidget);
      expect(find.text('Moved Alpha to Right away'), findsOneWidget);
      expect(find.widgetWithText(SnackBarAction, 'Undo'), findsOneWidget);
    });

    testNotif('nothing kept quiet; then All', (tester) async {
      await page(tester, FakeNotifSource(), quietOnly: true);
      expect(find.text('Nothing kept quiet'), findsOneWidget);
      await tester.tap(key('chip-all'));
      await tester.pumpAndSettle();
      expect(find.text('No notifications'), findsOneWidget);
    });

    // "Offers are kept quiet" on the page of a shop you let ring.
    testNotif('a shop whose offers you let ring', (tester) async {
      for (final (priority, line) in [
        ('normal', 'Everything rings: you let its offers ring.'),
        ('later', 'Posts are kept quiet. You let its offers ring.'),
      ]) {
        await tester.pumpWidget(const SizedBox());
        final source = FakeNotifSource()
          ..priorityRows = [prio('com.example.a', 'Alpha', priority, '')]
          ..shopsAskedList = [
            ShopOfferAnswer(pkg: 'com.example.a', label: 'Alpha', ring: true),
          ];
        await page(tester, source);
        expect(find.textContaining(line), findsOneWidget);
        // Its page says what the note on home would.
        expect(source.dropped, ['com.example.a']);
        // The sheet that changes it says the same.
        await tester.tap(key('app-priority'));
        await tester.pumpAndSettle();
        expect(textIn('pick-$priority', line), findsOneWidget);
      }
    });

    // Past 500 rows a new notification took "Show older" away.
    testNotif('more than 500 loaded, then one arrives: older ones stay in '
        'reach', (tester) async {
      final start = at(_now);
      final source = FakeNotifSource()
        ..itemList = [
          for (var i = 0; i < 620; i++)
            item(i, 'Row $i', 'x', start - i * 1000),
        ];
      await page(tester, source);
      Future<void> older() async {
        await tester.scrollUntilVisible(
          find.text('Show older'),
          4000,
          maxScrolls: 200,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Show older'));
        await tester.pumpAndSettle();
      }

      for (var i = 0; i < 10; i++) {
        await older();
      }
      source.change();
      await tester.pumpAndSettle();
      await older();
      await tester.scrollUntilVisible(
        find.text('Row 549'),
        4000,
        maxScrolls: 200,
      );
      expect(find.text('Row 549'), findsOneWidget);
    });

    testNotif('Undo there puts the old priority back on the page', (
      tester,
    ) async {
      final source = FakeNotifSource()
        ..priorityRows = [
          prio('com.example.a', 'Alpha', 'later', 'Mostly offers and posts'),
        ];
      await page(tester, source);
      await tester.tap(key('app-priority'));
      await tester.pumpAndSettle();
      await tester.tap(key('pick-now'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SnackBarAction, 'Undo'));
      await tester.pumpAndSettle();
      expect(source.restored.single.single.priorityBy, 'guess');
      expect(textIn('app-priority', 'Can wait'), findsOneWidget);
      expect(find.textContaining('$siftNotif chose this'), findsOneWidget);
    });
  });

  group('Apps', () {
    // No switch, no import, no "All apps" — Sift Notif decides.
    testNotif('the apps that posted, each with its priority and why', (
      tester,
    ) async {
      final source = FakeNotifSource(
        apps_: [
          appRow(
            'com.example.b',
            'beta',
            priority: 'later',
            by: 'guess',
            why: 'Mostly offers and posts',
          ),
          appRow(
            'com.example.a',
            'Alpha',
            priority: 'normal',
            by: 'you',
            why: 'You chose',
          ),
          appRow('s', 'Tunebox', total: 0),
        ],
      );
      await show(tester, NotifAppsScreen(repository: repoFor(source)));
      expect(find.text('Normal'), findsOneWidget);
      expect(find.text('You chose'), findsOneWidget);
      expect(find.text('Can wait'), findsOneWidget);
      expect(find.text('Mostly offers and posts'), findsOneWidget);
      // By name, whatever its capitals.
      expect(
        tester.getTopLeft(find.text('Alpha')).dy,
        lessThan(tester.getTopLeft(find.text('beta')).dy),
      );
      // An app with nothing saved has nothing to show.
      expect(find.text('Tunebox'), findsNothing);
      expect(find.byType(Switch), findsNothing);
    });

    testNotif('says why an app can’t be kept quiet', (tester) async {
      final source = FakeNotifSource(
        apps_: [appRow('p', 'Pushy', cantHold: true, flooding: true)],
      );
      await show(tester, NotifAppsScreen(repository: repoFor(source)));
      expect(
        find.text('Some come back when kept quiet, and those ring'),
        findsOneWidget,
      );
      expect(find.text('Sent 500+ in a day'), findsOneWidget);
    });

    testNotif('search filters the list; clear brings it back', (tester) async {
      final source = FakeNotifSource(
        apps_: [appRow('a', 'Alpha'), appRow('b', 'Beta')],
      );
      await show(tester, NotifAppsScreen(repository: repoFor(source)));
      await tester.enterText(key('apps-search'), 'TA');
      await tester.pumpAndSettle();
      expect(find.text('Beta'), findsOneWidget);
      expect(find.text('Alpha'), findsNothing);
      expect(key('app-priority-row'), findsNothing);

      await tester.enterText(key('apps-search'), 'xyz');
      await tester.pumpAndSettle();
      expect(find.text('Nothing here is called “xyz”.'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);
    });

    testNotif('a row opens the app’s page on All; App priority opens too', (
      tester,
    ) async {
      final source = FakeNotifSource(apps_: [appRow('a', 'Alpha')]);
      await show(tester, NotifAppsScreen(repository: repoFor(source)));
      await tester.tap(find.text('Alpha'));
      await tester.pumpAndSettle();
      expect(find.byType(NotifAppScreen), findsOneWidget);
      expect(tester.widget<PickChip>(key('chip-all')).picked, isTrue);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(key('app-priority-row'));
      await tester.pumpAndSettle();
      expect(find.byType(NotifPriorityScreen), findsOneWidget);
    });

    testNotif('none yet', (tester) async {
      await show(
        tester,
        NotifAppsScreen(repository: repoFor(FakeNotifSource())),
      );
      expect(find.text('No apps yet'), findsOneWidget);
    });
  });

  NotifInsights insights({
    List<TypeCount> week = const [],
    NotifCounts? today,
    NotifCounts? weekCounts,
    bool model = true,
    int stale = 0,
  }) => NotifInsights(
    modelLoaded: model,
    ngrams: 10000,
    today: [],
    week: week,
    todayCounts: today ?? counts(),
    weekCounts: weekCounts ?? counts(),
    stale: stale,
  );

  group('Insights', () {
    testNotif('today and 7 days, counted; a number opens its list', (
      tester,
    ) async {
      final source = FakeNotifSource()
        ..insightsValue = insights(
          today: counts(offers: 14, posts: 9, rang: 31, silent: 10),
          weekCounts: counts(
            offers: 100,
            posts: 40,
            others: 2,
            rang: 1200,
            mattered: 1,
          ),
        )
        ..itemsByWhat = {
          'quiet_offers': [
            item(1, 'Flat 40% off', '', at(_now), decision: 'held'),
          ],
        };
      await show(tester, NotifInsightsScreen(source: source));
      expect(
        find.textContaining('notifications today', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('64', findRichText: true),
        findsOneWidget,
      ); // 14 + 9 + 31 + 10
      expect(textIn('count-quiet_offers-today', '14'), findsOneWidget);
      expect(textIn('count-quiet_posts-today', '9'), findsOneWidget);
      expect(textIn('count-rang-today', '31'), findsOneWidget);
      expect(textIn('count-silent-today', '10'), findsOneWidget);
      // None were: no line for it.
      expect(key('count-quiet_others-today'), findsNothing);
      expect(textIn('count-quiet-week', '142'), findsOneWidget);
      expect(textIn('count-rang-week', '1,200'), findsOneWidget);
      expect(textIn('count-quiet_mattered-week', '1'), findsOneWidget);

      await tester.tap(key('count-quiet_offers-today'));
      await tester.pumpAndSettle();
      expect(find.byType(NotifListScreen), findsOneWidget);
      expect(find.text('Offers kept quiet'), findsOneWidget);
      expect(source.itemsOfCalls, [('quiet_offers', dayStart(0))]);
    });

    testNotif('a number of 0 opens nothing', (tester) async {
      final source = FakeNotifSource()..insightsValue = insights();
      await show(tester, NotifInsightsScreen(source: source));
      await tester.tap(key('count-rang-today'));
      await tester.pumpAndSettle();
      expect(find.byType(NotifListScreen), findsNothing);
    });

    testNotif('by kind: what it means, who sorted it, and its list', (
      tester,
    ) async {
      final source = FakeNotifSource()
        ..insightsValue = insights(
          week: [
            TypeCount(type: 'promo', by: 'rule', count: 3),
            TypeCount(type: 'promo', by: 't1', count: 1),
            TypeCount(type: 'update', by: 'none', count: 4),
          ],
        )
        ..itemList = [
          item(1, 'Deal', 'Flat 40% off', at(_now), type: 'promo'),
          item(2, 'Mum', 'call me', at(_now), type: 'person'),
        ];
      await show(tester, NotifInsightsScreen(source: source));
      expect(
        find.text('${typeMeaning('promo')}\n3 by rules · 1 by the model'),
        findsOneWidget,
      );
      expect(
        find.text('${typeMeaning('update')}\n4 before the model'),
        findsOneWidget,
      );
      expect(textIn('kind-promo', '4'), findsOneWidget);
      expect(key('kind-person'), findsNothing);

      await tester.tap(key('kind-promo'));
      await tester.pumpAndSettle();
      expect(find.byType(NotifListScreen), findsOneWidget);
      expect(find.text('Offer'), findsOneWidget);
      expect(find.text('Deal: Flat 40% off'), findsOneWidget);
      expect(find.textContaining('call me'), findsNothing);
    });

    testNotif('says how Sift Notif sorts, with the model and without', (
      tester,
    ) async {
      final source = FakeNotifSource()..insightsValue = insights();
      await show(tester, NotifInsightsScreen(source: source));
      expect(find.textContaining('10,000 letter patterns'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      source.insightsValue = insights(model: false);
      await show(tester, NotifInsightsScreen(source: source));
      expect(find.textContaining('rules only'), findsOneWidget);
    });
  });

  group('Re-sort all', () {
    FakeNotifSource stale(int n) => FakeNotifSource()
      ..insightsValue = insights(stale: n)
      ..rerunRemaining = n;

    testNotif('all of it, a batch at a time, with how far it is', (
      tester,
    ) async {
      final source = stale(3200)
        ..rerunNotifications = 1000
        ..rerunChanged = 9;
      await show(tester, NotifInsightsScreen(source: source));
      expect(find.text('3,200 sorted by older rules'), findsOneWidget);
      // Hold the first call: Stop is up before anything came back.
      source.reclassifyGate = Completer<void>();
      await tester.tap(key('re-run-all'));
      await tester.pump();
      expect(find.text('Re-sorting'), findsOneWidget);
      expect(find.text('Stop'), findsOneWidget);
      // Hold the second one: 1 500 of 3 200 are done.
      final first = source.reclassifyGate!;
      source.reclassifyGate = Completer<void>();
      first.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text('46%'), findsOneWidget);
      source.reclassifyGate!.complete();
      source.reclassifyGate = null;
      await tester.pumpAndSettle();
      // Each call starts after the last id: 1500 + 1500 + 200.
      expect(source.reclassifyCalls, [0, 1500, 3000]);
      expect(
        find.text('Re-sorted 3,000 notifications: 27 changed'),
        findsOneWidget,
      );
      expect(find.textContaining('sorted by older rules'), findsNothing);
      expect(key('re-run-all'), findsOneWidget);
    });

    testNotif('Stop ends it after the batch in flight', (tester) async {
      final gate = Completer<void>();
      final source = stale(3200)
        ..rerunNotifications = 1400
        ..reclassifyGate = gate;
      await show(tester, NotifInsightsScreen(source: source));
      await tester.tap(key('re-run-all'));
      await tester.pump();
      await tester.tap(key('re-run-stop'));
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      expect(source.reclassifyCalls, [0]);
      expect(
        find.text('Stopped. Re-sorted 1,400 notifications: 0 changed'),
        findsOneWidget,
      );
      expect(key('re-run-all'), findsOneWidget);
    });

    testNotif('leaving the page stops it', (tester) async {
      final gate = Completer<void>();
      final source = stale(3200)..reclassifyGate = gate;
      await show(tester, NotifInsightsScreen(source: source));
      await tester.tap(key('re-run-all'));
      await tester.pump();
      await tester.pumpWidget(app(const SizedBox()));
      gate.complete();
      await tester.pumpAndSettle();
      expect(source.reclassifyCalls, [0]);
    });

    testNotif('a failed run says so and can be tried again', (tester) async {
      final source = stale(10)..reclassifyThrows = true;
      await show(tester, NotifInsightsScreen(source: source));
      await tester.tap(key('re-run-all'));
      await tester.pumpAndSettle();
      expect(find.text('Could not re-sort. Try again'), findsOneWidget);
      expect(key('re-run-all'), findsOneWidget);
    });
  });

  group('Self-check', () {
    NotifSelfCheckCell cell(String would, String outcome, int count) =>
        NotifSelfCheckCell(would: would, outcome: outcome, count: count);

    /// A row's number, by the row's words.
    Finder number(String title, String n) => find.descendant(
      of: find
          .ancestor(of: find.text(title), matching: find.byType(InkWell))
          .first,
      matching: find.text(n),
    );

    FakeNotifSource checks({
      required int days,
      required int answered,
      int mattered = 0,
    }) {
      final source = FakeNotifSource();
      source.checkStatusValue
        ..fortnightDays = days
        ..fortnightAnswered = answered
        ..fortnightMattered = mattered;
      return source;
    }

    testNotif('what Sift Notif would do beside what you did', (tester) async {
      final source = FakeNotifSource()
        ..insightsValue = insights(weekCounts: counts(mattered: 7))
        ..itemsByWhat = {
          'quiet_mattered': [
            for (var i = 0; i < 7; i++)
              item(i, 'Kept $i', '', at(_now), decision: 'held'),
          ],
        }
        ..selfCheckCells = [
          cell('through', 'opened_fast', 12),
          cell('through', 'opened_later', 5),
          cell('through', 'swiped', 6),
          cell('through', 'held', 2),
          cell('later', 'opened_later', 4),
          cell('hold', 'opened_fast', 2),
          cell('hold', 'swiped', 30),
          cell('hold', 'held', 9),
        ];
      source.checkStatusValue
        ..weekAnswered = 21
        ..weekMattered = 3;
      await show(tester, SelfCheckScreen(source: source));
      expect(
        find.textContaining('kept quiet, but mattered', findRichText: true),
        findsOneWidget,
      );
      // Five of them, then all.
      expect(find.text('Kept 4'), findsOneWidget);
      expect(find.text('Kept 5'), findsNothing);
      expect(find.text('See all 7'), findsOneWidget);
      expect(number('You marked Fine', '18'), findsOneWidget);
      expect(textIn('self-check-regrets', '2'), findsOneWidget);
      expect(number('You opened it', '17'), findsOneWidget);
      expect(number('You swiped it away', '6'), findsOneWidget);
    });

    testNotif('opened within 10 minutes: its list, or nothing at 0', (
      tester,
    ) async {
      final source = FakeNotifSource()
        ..selfCheckCells = [cell('hold', 'swiped', 8)]
        ..regretList = [item(7, 'Deal', 'Flat 40% off', at(_now))];
      await show(tester, SelfCheckScreen(source: source));
      await tester.tap(key('self-check-regrets'));
      await tester.pumpAndSettle();
      expect(find.byType(NotifListScreen), findsNothing);
      expect(source.regretCalls, isEmpty);

      await tester.pumpWidget(const SizedBox());
      source.selfCheckCells = [cell('hold', 'opened_fast', 1)];
      await show(tester, SelfCheckScreen(source: source));
      await tester.tap(key('self-check-regrets'));
      await tester.pumpAndSettle();
      expect(find.text('Opened within 10 minutes'), findsOneWidget);
      expect(find.text('Deal: Flat 40% off'), findsOneWidget);
      expect(source.regretCalls, hasLength(1));
    });

    testNotif('not ready says what is missing: swipes never count', (
      tester,
    ) async {
      // The daily checks decide.
      final source = checks(days: 2, answered: 12)
        ..selfCheckCells = [cell('hold', 'swiped', 400)];
      await show(tester, SelfCheckScreen(source: source));
      expect(
        textIn('self-check-readiness', 'Needs 5 days of daily checks, has 2'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.check_circle), findsNothing);
    });

    testNotif('fast opens still block', (tester) async {
      // 4 taps within 10 minutes of 100 seen; ones still in your notifications
      // don't count either way.
      final source = checks(days: 6, answered: 40)
        ..selfCheckCells14 = [
          cell('hold', 'opened_fast', 4),
          cell('hold', 'maybe_opened', 20),
          cell('hold', 'swiped', 76),
          cell('hold', 'open', 50),
        ];
      await show(tester, SelfCheckScreen(source: source));
      expect(find.textContaining('You opened 4 %'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsNothing);
    });

    testNotif('ready shows the tick', (tester) async {
      final source = checks(days: 6, answered: 40, mattered: 1)
        ..selfCheckCells14 = [
          cell('hold', 'opened_fast', 2),
          cell('hold', 'swiped', 98),
        ];
      await show(tester, SelfCheckScreen(source: source));
      expect(find.textContaining('Ready:'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });
  });

  group('Permissions', () {
    testNotif('nothing allowed: why, how, and the button for the first', (
      tester,
    ) async {
      final source = FakeNotifSource(
        status: makeStatus(
          accessGranted: false,
          listenerConnected: false,
          batteryUnrestricted: false,
          restrictedSettingsLikely: true,
        ),
      );
      await show(tester, NotifSetupScreen(source: source));
      expect(find.text('$siftNotif is off'), findsOneWidget);
      // Access and battery; "Check it works" isn't a permission.
      expect(find.text('Needed'), findsNWidgets(2));
      expect(find.text('Switch it on, tap Allow'), findsOneWidget);
      expect(find.text('Test'), findsNothing);
      expect(find.text('Switch notification access on first'), findsOneWidget);
      expect(find.text('Autostart'), findsNothing);
      await tester.tap(key('perm-grey'));
      await tester.tap(find.text('Open phone settings'));
      await tester.pumpAndSettle();
      expect(source.calls, containsAllInOrder(['appInfo', 'access']));
    });

    // It said "off" while Android was still connecting Sift Notif.
    testNotif('access just given: “off” only once it has lasted 5 seconds', (
      tester,
    ) async {
      final source = FakeNotifSource(
        status: makeStatus(listenerConnected: false),
      );
      await show(tester, NotifSetupScreen(source: source));
      expect(find.text('One moment'), findsOneWidget);
      expect(find.text('$siftNotif is off'), findsNothing);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpAndSettle();
      expect(find.text('$siftNotif is off'), findsOneWidget);
      expect(find.textContaining('switch its access off'), findsOneWidget);

      // Connected after all: the page turns right by itself.
      source.statusValue = makeStatus();
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.text('$siftNotif is off'), findsNothing);
      expect(find.text('All set'), findsOneWidget);
    });

    testNotif('access on, battery limited: the button moves on', (
      tester,
    ) async {
      final source = FakeNotifSource(
        status: makeStatus(batteryUnrestricted: false),
      );
      await show(tester, NotifSetupScreen(source: source));
      expect(find.text('$siftNotif is on'), findsOneWidget);
      await tester.tap(find.text('Remove battery limits'));
      await tester.pumpAndSettle();
      expect(source.calls, ['battery']);
    });

    testNotif('all allowed: All set, and no button', (tester) async {
      await show(
        tester,
        NotifSetupScreen(
          source: FakeNotifSource(
            status: makeStatus(lastEventAt: at(DateTime(2020, 3, 5, 8))),
          ),
        ),
      );
      expect(find.text('All set'), findsOneWidget);
      expect(
        find.text('Last notification: Thu 5 Mar 2020, 8:00 AM'),
        findsOneWidget,
      );
      expect(find.text('Needed'), findsNothing);
      expect(find.text('No limits'), findsOneWidget);
      expect(find.text('Test'), findsOneWidget);
      expect(key('perm-fix'), findsNothing);
      expect(key('perm-grey'), findsNothing);
    });

    testNotif('Xiaomi: Autostart, and its own battery page', (tester) async {
      final source = FakeNotifSource(status: makeStatus(isXiaomi: true));
      await show(tester, NotifSetupScreen(source: source));
      await tester.tap(key('perm-autostart'));
      await tester.tap(key('perm-battery'));
      await tester.pumpAndSettle();
      expect(source.calls, ['autostart', 'batterySaver']);
      expect(
        find.textContaining('which cannot see this switch'),
        findsOneWidget,
      );
    });

    testNotif('Test waits for its own notification', (tester) async {
      final source = FakeNotifSource(
        status: makeStatus(
          testSeenAt: at(DateTime.now().add(const Duration(hours: 1))),
        ),
      );
      await show(tester, NotifSetupScreen(source: source));
      await tester.tap(key('perm-test'));
      await tester.pump();
      expect(find.text('Waiting for the test notification…'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(source.calls, contains('postTest'));
      expect(find.textContaining('Received '), findsOneWidget);
    });

    testNotif('Test says so when nothing arrives', (tester) async {
      await show(tester, NotifSetupScreen(source: FakeNotifSource()));
      await tester.tap(key('perm-test'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(
        find.text('Not received. Look at the lines above, then test again'),
        findsOneWidget,
      );
    });

    // Without Sift Notif's own notifications Android drops the test.
    testNotif('own notifications off: said, and Turn on asks', (tester) async {
      final source = FakeNotifSource();
      source.checkStatusValue.notifAllowed = false;
      await show(tester, NotifSetupScreen(source: source));
      expect(textIn('perm-own', 'Turn on'), findsOneWidget);
      await tester.tap(key('perm-own'));
      await tester.pumpAndSettle();
      expect(source.calls, contains('ownNotifs'));
      expect(textIn('perm-own', 'On'), findsOneWidget);
    });

    testNotif('refused: Turn on stays, and Test says why nothing came', (
      tester,
    ) async {
      final source = FakeNotifSource()..ownNotifsGranted = false;
      source.checkStatusValue.notifAllowed = false;
      await show(tester, NotifSetupScreen(source: source));
      await tester.tap(key('perm-own'));
      await tester.pumpAndSettle();
      expect(textIn('perm-own', 'Turn on'), findsOneWidget);
      await tester.tap(key('perm-test'));
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(
        find.text('Not received. $siftNotif’s own notifications are off'),
        findsOneWidget,
      );
    });

    testNotif('own notifications unreadable: nothing said about them', (
      tester,
    ) async {
      await show(
        tester,
        NotifSetupScreen(source: FakeNotifSource()..checkStatusThrows = true),
      );
      expect(key('perm-own'), findsNothing);
      expect(find.text('Test'), findsOneWidget);
    });
  });
}
