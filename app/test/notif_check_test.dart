// The daily check and the shops it asks about. The words without a screen:
// notif_words_test.dart.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sift_notif/features/notif/data/notif_source.dart';
import 'package:sift_notif/features/notif/ui/app_name.dart';
import 'package:sift_notif/features/notif/ui/notif_check_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_settings_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_shops_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_types.dart';

import 'support/notif_fakes.dart';
import 'support/notif_pump.dart';

NotifCheckItem _check(
  int id,
  String title, {
  String decision = 'allowed',
  String type = 'promo',
  String would = 'hold',
}) => NotifCheckItem(
  item: item(
    id,
    title,
    'Synthetic text $id',
    1000,
    decision: decision,
    type: type,
    would: would,
  ),
);

ShopOfferQuestion _shop(String pkg, String label, int held) =>
    ShopOfferQuestion(pkg: pkg, label: label, held: held, day: '2026-11-28');

FakeNotifSource _fake({List<ShopOfferQuestion> shops = const []}) =>
    FakeNotifSource()
      ..checkList = [_check(1, 'First one')]
      ..shopQuestions = shops;

Future<void> _open(WidgetTester tester, FakeNotifSource fake) =>
    openOver(tester, NotifCheckScreen(source: fake));

Future<void> _done(WidgetTester tester) async {
  await tester.tap(find.text('The rest were fine'));
  await tester.pumpAndSettle();
}

/// The answer [tag] of row [id] shows as chosen, in more than colour.
bool _chosen(int id, String tag) => find
    .descendant(of: key('tag-$id-$tag'), matching: find.byIcon(Icons.check))
    .evaluate()
    .isNotEmpty;

const _thanks = 'Thanks. $siftNotif learns from this';
final _sheet = find.textContaining('offers ring?');

void main() {
  tearDown(() => holdOffersNow.value = true);

  group('the check', () {
    testNotif('says which step Sift Notif is on, in one line', (tester) async {
      final fake = _fake();
      fake.checkStatusValue
        ..firstRecordedAt = DateTime.now().millisecondsSinceEpoch
        ..weekAnswered = 250;
      await _open(tester, fake);
      expect(
        find.text('Step 1 of 3, watching: day 1 of 7, 0 of 3 checks'),
        findsOneWidget,
      );
      expect(find.text('Did any of these matter?'), findsOneWidget);
      expect(key('phase-notif-off'), findsNothing);
    });

    testNotif('its reminder can’t come: said, and Turn on asks', (
      tester,
    ) async {
      final fake = _fake();
      fake.checkStatusValue.notifAllowed = false;
      await _open(tester, fake);
      await tester.tap(key('tag-1-work'));
      await tester.pumpAndSettle();
      await tester.tap(key('phase-notif-off'));
      await tester.pumpAndSettle();
      expect(fake.calls, contains('ownNotifs'));
      expect(key('phase-notif-off'), findsNothing);
      // The answers stay.
      expect(_chosen(1, 'work'), isTrue);
    });

    // What rang says only that Sift Notif would have kept it quiet.
    testNotif('kept quiet, or only would have been', (tester) async {
      final fake = FakeNotifSource()
        ..checkList = [
          _check(1, 'Kept back', decision: 'held'),
          _check(2, 'Rang'),
          _check(3, 'A post', type: 'feed', would: 'later'),
        ];
      await _open(tester, fake);
      expect(find.text('$siftNotif would keep it quiet'), findsOneWidget);
      expect(find.text('$siftNotif would keep it for later'), findsOneWidget);
      expect(find.textContaining(RegExp('[Hh]eld')), findsNothing);
    });

    testNotif('one tap answers, another changes it, again clears', (
      tester,
    ) async {
      final fake = FakeNotifSource()
        ..checkList = [_check(1, 'First one'), _check(2, 'Second one')];
      await _open(tester, fake);
      expect(find.text('Work'), findsNWidgets(2));

      await tester.tap(key('tag-1-work'));
      await tester.pumpAndSettle();
      expect(fake.answers, [(1, 'mattered', 'work')]);
      expect(_chosen(1, 'work'), isTrue);
      expect(_chosen(2, 'work'), isFalse);

      await tester.tap(key('tag-1-noise'));
      await tester.pumpAndSettle();
      expect(fake.answers.last, (1, 'fine', 'noise'));
      expect(_chosen(1, 'work'), isFalse);

      await tester.tap(key('tag-1-noise'));
      await tester.pumpAndSettle();
      expect(fake.answers.last, (1, null, null));
      expect(_chosen(1, 'noise'), isFalse);

      await _done(tester);
      expect(fake.finished, [
        [1, 2],
      ]);
      expect(find.text(_thanks), findsOneWidget);
      expect(find.byType(NotifCheckScreen), findsNothing);
    });

    testNotif('a failed save is undone on screen, not kept', (tester) async {
      final fake = _fake()..answerThrows = true;
      await _open(tester, fake);
      await tester.tap(key('tag-1-work'));
      await tester.pumpAndSettle();
      expect(find.text('Could not save. Try again'), findsOneWidget);
      expect(_chosen(1, 'work'), isFalse);
    });

    testNotif('a failed finish stays on the screen', (tester) async {
      final fake = _fake(shops: [_shop('p.a', 'Alpha shop', 2)])
        ..finishThrows = true;
      await _open(tester, fake);
      await _done(tester);
      expect(find.byType(NotifCheckScreen), findsOneWidget);
      expect(find.text('Could not save. Try again'), findsOneWidget);
      expect(find.text(_thanks), findsNothing);
      expect(_sheet, findsNothing);
    });

    testNotif('a row passed without a look shows as not answered', (
      tester,
    ) async {
      final c = _check(1, 'First one')
        ..answer = 'passed'
        ..tag = 'noise';
      await _open(tester, FakeNotifSource()..checkList = [c]);
      expect(_chosen(1, 'noise'), isFalse);
    });

    testNotif('nothing to check: no button, no shops sheet', (tester) async {
      final fake = FakeNotifSource()
        ..shopQuestions = [_shop('p.a', 'Alpha shop', 2)];
      await _open(tester, fake);
      expect(find.text('Nothing to check today'), findsOneWidget);
      expect(find.text('The rest were fine'), findsNothing);
      expect(_sheet, findsNothing);
    });

    testNotif('the clock sets when it comes', (tester) async {
      final fake = _fake();
      await _open(tester, fake);
      await tester.tap(find.byTooltip('Check time'));
      await tester.pumpAndSettle();
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(fake.checkMinuteSet, 1260);
      expect(find.text('Daily check at 9:00 PM'), findsOneWidget);
    });
  });

  group('the shops sheet after it', () {
    testNotif('opens once the answers are saved; its Done saves', (
      tester,
    ) async {
      final fake = _fake(
        shops: [_shop('p.testly', 'Testly', 3), _shop('p.zed', 'Zed', 1)],
      );
      await _open(tester, fake);
      await _done(tester);
      // The answers saved first; the screen waits behind the sheet.
      expect(fake.finished, [
        [1],
      ]);
      expect(find.text('Should any shop’s offers ring?'), findsOneWidget);
      expect(
        find.text('Off: they stay quiet. You can change this in Settings.'),
        findsOneWidget,
      );
      expect(came('3 offers'), findsOneWidget);
      expect(came('1 offer'), findsOneWidget);

      await tester.tap(key('shop-offers-p.testly'));
      await tester.pumpAndSettle();
      expect(switchIn(tester, 'shop-offers-p.testly'), isTrue);
      expect(switchIn(tester, 'shop-offers-p.zed'), isFalse);
      await tester.tap(key('shop-offers-done'));
      await tester.pumpAndSettle();

      expect(fake.shopOffersSaved, hasLength(1));
      expect(fake.shopOffersSaved.single.asked, ['p.testly', 'p.zed']);
      expect(fake.shopOffersSaved.single.ring, ['p.testly']);
      expect(
        fake.shopOffersSheetDay.single,
        '2026-11-28',
      ); // the questions' day
      expect(find.byType(NotifCheckScreen), findsNothing);
      expect(
        find.text('$_thanks\nOffers from Testly ring from now on'),
        findsOneWidget,
      );
    });

    testNotif('one shop: it speaks of this shop', (tester) async {
      await _open(tester, _fake(shops: [_shop('p.a', 'Alpha shop', 2)]));
      await _done(tester);
      expect(find.text('Should this shop’s offers ring?'), findsOneWidget);
    });

    testNotif('no questions, or none that load: no sheet', (tester) async {
      await _open(tester, _fake());
      await _done(tester);
      expect(_sheet, findsNothing);
      expect(find.text(_thanks), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      final fake = _fake(shops: [_shop('p.a', 'Alpha shop', 2)])
        ..shopQuestionsThrows = true;
      await _open(tester, fake);
      await _done(tester);
      expect(_sheet, findsNothing);
      expect(find.text(_thanks), findsOneWidget);
      expect(fake.shopOffersSaved, isEmpty);
    });

    testNotif('swiped down: saved once, every shop asked, none ringing', (
      tester,
    ) async {
      final fake = _fake(shops: [_shop('p.a', 'Alpha shop', 2)]);
      await _open(tester, fake);
      await _done(tester);
      await tester.drag(_sheet, const Offset(0, 1500));
      await tester.pumpAndSettle();
      expect(_sheet, findsNothing);
      expect(fake.shopOffersSaved, hasLength(1));
      expect(fake.shopOffersSaved.single.asked, ['p.a']);
      expect(fake.shopOffersSaved.single.ring, isEmpty);
      expect(find.byType(NotifCheckScreen), findsNothing);
      expect(find.text(_thanks), findsOneWidget);
    });

    testNotif('Back on it saves once', (tester) async {
      final fake = _fake(shops: [_shop('p.a', 'Alpha shop', 2)]);
      await _open(tester, fake);
      await _done(tester);
      await tester.tap(key('shop-offers-p.a'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_sheet, findsNothing);
      expect(fake.shopOffersSaved, hasLength(1));
      expect(fake.shopOffersSaved.single.ring, ['p.a']);
    });

    testNotif('a failed save says only thanks: they come up again', (
      tester,
    ) async {
      final fake = _fake(shops: [_shop('p.a', 'Alpha shop', 2)])
        ..shopOffersThrows = true;
      await _open(tester, fake);
      await _done(tester);
      await tester.tap(key('shop-offers-p.a'));
      await tester.tap(key('shop-offers-done'));
      await tester.pumpAndSettle();
      expect(find.text(_thanks), findsOneWidget);
      expect(fake.shopOffersSaved, isEmpty);
    });

    testNotif('Back on the check itself shows no sheet', (tester) async {
      final fake = _fake(shops: [_shop('p.a', 'Alpha shop', 2)]);
      await _open(tester, fake);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(NotifCheckScreen), findsNothing);
      expect(_sheet, findsNothing);
      expect(fake.finished, isEmpty);
    });
  });

  group('Settings, Offers, shop by shop', () {
    Future<FakeNotifSource> shops(
      WidgetTester tester, {
      List<ShopOfferAnswer> asked = const [],
      bool holdOffers = true,
    }) async {
      final source = FakeNotifSource(status: makeStatus(holdOffers: holdOffers))
        ..shopsAskedList = asked;
      await show(tester, NotifSettingsScreen(repository: repoFor(source)));
      await tester.tap(key('shops-row'));
      await tester.pumpAndSettle();
      expect(find.byType(NotifShopsScreen), findsOneWidget);
      return source;
    }

    testNotif('no shop asked about yet', (tester) async {
      await shops(tester);
      expect(find.text('No shops yet'), findsOneWidget);
    });

    testNotif('a switch saves that shop at once', (tester) async {
      final source = await shops(
        tester,
        asked: [
          ShopOfferAnswer(pkg: 'p.a', label: 'Alpha', ring: false),
          ShopOfferAnswer(pkg: 'p.b', label: 'Beta', ring: true),
        ],
      );
      expect(came('Offers kept quiet'), findsOneWidget);
      expect(came('Offers ring'), findsOneWidget);
      expect(
        find.text('Offers from other shops are kept quiet.'),
        findsOneWidget,
      );

      await tester.tap(key('shop-asked-p.a'));
      await tester.pumpAndSettle();
      expect(source.shopOffersSaved.last.asked, ['p.a']);
      expect(source.shopOffersSaved.last.ring, ['p.a']);
      expect(source.shopOffersSheetDay.last, isNull); // Settings: no day
      expect(switchIn(tester, 'shop-asked-p.a'), isTrue);

      await tester.tap(key('shop-asked-p.b'));
      await tester.pumpAndSettle();
      expect(source.shopOffersSaved.last.asked, ['p.b']);
      expect(source.shopOffersSaved.last.ring, isEmpty);
      expect(switchIn(tester, 'shop-asked-p.b'), isFalse);
    });

    testNotif('a failed save goes back and says so', (tester) async {
      final source = await shops(
        tester,
        asked: [ShopOfferAnswer(pkg: 'p.a', label: 'Alpha', ring: false)],
      );
      source.shopOffersThrows = true;
      await tester.tap(key('shop-asked-p.a'));
      await tester.pumpAndSettle();
      expect(switchIn(tester, 'shop-asked-p.a'), isFalse);
      expect(find.text('Could not save. Try again'), findsOneWidget);
    });

    testNotif('Hold offers off: no shop is said to be kept quiet', (
      tester,
    ) async {
      await shops(
        tester,
        holdOffers: false,
        asked: [ShopOfferAnswer(pkg: 'p.a', label: 'Alpha', ring: false)],
      );
      expect(came('Offers ring'), findsOneWidget);
      expect(find.textContaining('kept quiet'), findsNothing);
    });
  });
}
