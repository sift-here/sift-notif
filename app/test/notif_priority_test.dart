// App priority with its sheet, moving several and Undo; and
// Settings: Hold offers, quiet hours, Clear.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sift_notif/features/notif/data/notif_source.dart';
import 'package:sift_notif/features/notif/ui/app_name.dart';
import 'package:sift_notif/features/notif/ui/notif_priority_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_settings_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_types.dart';

import 'support/notif_fakes.dart';
import 'support/notif_pump.dart';

FakeNotifSource _apps() => FakeNotifSource()
  ..priorityRows = [
    prio(
      'com.example.a',
      'Alpha',
      'now',
      'Mostly messages, codes and payments',
    ),
    prio('com.example.b', 'Bravo', 'normal', 'Android: social'),
    prio('com.example.c', 'Charlie', 'later', 'Mostly offers and posts'),
    prio('com.example.d', 'Delta', 'later', 'You chose', by: 'you'),
  ];

Future<FakeNotifSource> _priority(
  WidgetTester tester, [
  FakeNotifSource? source,
]) async {
  final s = source ?? _apps();
  await show(tester, NotifPriorityScreen(repository: repoFor(s)));
  return s;
}

Future<FakeNotifSource> _settings(
  WidgetTester tester, [
  FakeNotifSource? source,
]) async {
  final s = source ?? FakeNotifSource();
  await show(tester, NotifSettingsScreen(repository: repoFor(s)));
  return s;
}

/// The apps under [level]'s name, top to bottom.
List<String> _under(WidgetTester tester, String level) {
  double y(String t) => tester.getTopLeft(find.text(t)).dy;
  const levels = ['Right away', 'Normal', 'Can wait'];
  final from = y(level);
  final next = levels.indexOf(level) + 1;
  final to = next < levels.length ? y(levels[next]) : double.infinity;
  return [
    for (final a in ['Alpha', 'Bravo', 'Charlie', 'Delta'])
      if (y(a) > from && y(a) < to) a,
  ];
}

void main() {
  tearDown(() => holdOffersNow.value = true);

  group('App priority', () {
    testNotif('three groups, each with what it does', (tester) async {
      await _priority(tester);
      expect(_under(tester, 'Right away'), ['Alpha']);
      expect(_under(tester, 'Normal'), ['Bravo']);
      expect(_under(tester, 'Can wait'), ['Charlie', 'Delta']);
      for (final level in ['now', 'normal', 'later']) {
        expect(find.text(priorityMeaning(level)), findsOneWidget);
      }
      expect(
        find.text('Press and hold an app to move several.'),
        findsOneWidget,
      );
    });

    testNotif('an empty group still says what it is for', (tester) async {
      await _priority(
        tester,
        FakeNotifSource()..priorityRows = [prio('a', 'Alpha', 'normal', '')],
      );
      expect(find.text('No apps'), findsNWidgets(2));
    });

    testNotif('with Hold offers off they say that everything rings', (
      tester,
    ) async {
      holdOffersNow.value = false;
      await _priority(tester);
      expect(
        find.text('Everything rings: Hold offers is off.'),
        findsNWidgets(3),
      );
      expect(find.textContaining('kept quiet'), findsNothing);
    });

    testNotif('a tap asks for one app: who chose, and what it is now', (
      tester,
    ) async {
      final source = await _priority(tester);
      await tester.tap(find.text('Bravo'));
      await tester.pumpAndSettle();
      expect(
        find.text('$siftNotif chose this: Android: social'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: key('pick-normal'),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.check), findsOneWidget);
      await tester.tap(key('pick-later'));
      await tester.pumpAndSettle();
      expect(source.setPriorities.single.$1, ['com.example.b']);
      expect(source.setPriorities.single.$2, 'later');
      expect(_under(tester, 'Can wait'), ['Bravo', 'Charlie', 'Delta']);
      expect(find.text('Moved Bravo to Can wait'), findsOneWidget);
    });

    testNotif('Undo puts back who had chosen it, not only what', (
      tester,
    ) async {
      final source = await _priority(tester);
      await tester.tap(find.text('Bravo'));
      await tester.pumpAndSettle();
      await tester.tap(key('pick-later'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SnackBarAction, 'Undo'));
      await tester.pumpAndSettle();
      final back = source.restored.single.single;
      expect(
        (back.pkg, back.priority, back.priorityBy, back.priorityWhy),
        ('com.example.b', 'normal', 'guess', 'Android: social'),
      );
      expect(_under(tester, 'Normal'), ['Bravo']);
    });

    testNotif('press and hold picks several; Move to… moves them all, and '
        'Undo each to its own', (tester) async {
      final source = await _priority(tester);
      await tester.longPress(find.text('Alpha'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      expect(find.byType(Checkbox), findsNWidgets(4));
      await tester.tap(find.text('Delta'));
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
      await tester.tap(key('move-to'));
      await tester.pumpAndSettle();
      expect(find.text('Move 2 apps to'), findsOneWidget);
      await tester.tap(key('pick-normal'));
      await tester.pumpAndSettle();
      expect(source.setPriorities.single.$1, [
        'com.example.a',
        'com.example.d',
      ]);
      expect(source.setPriorities.single.$2, 'normal');
      expect(find.text('Moved 2 apps to Normal'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      expect(_under(tester, 'Normal'), ['Alpha', 'Bravo', 'Delta']);

      await tester.tap(find.widgetWithText(SnackBarAction, 'Undo'));
      await tester.pumpAndSettle();
      expect(
        [for (final r in source.restored.single) (r.priority, r.priorityBy)],
        [('now', 'guess'), ('later', 'you')],
      );
      expect(_under(tester, 'Right away'), ['Alpha']);
      expect(_under(tester, 'Can wait'), ['Charlie', 'Delta']);
    });

    testNotif('Close and Back leave selecting, not the page', (tester) async {
      final source = await _priority(tester);
      await tester.longPress(find.text('Alpha'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(Checkbox), findsNothing);
      await tester.longPress(find.text('Alpha'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(Checkbox), findsNothing);
      expect(find.byType(NotifPriorityScreen), findsOneWidget);
      expect(source.setPriorities, isEmpty);
    });

    testNotif('search filters by name, without empty groups', (tester) async {
      await _priority(tester);
      await tester.enterText(key('priority-search'), 'brav');
      await tester.pumpAndSettle();
      expect(find.text('Bravo'), findsOneWidget);
      expect(find.text('Alpha'), findsNothing);
      expect(find.text('Normal'), findsOneWidget);
      expect(find.text('Right away'), findsNothing);
      await tester.enterText(key('priority-search'), 'zz');
      await tester.pumpAndSettle();
      expect(find.text('No app matches'), findsOneWidget);
    });

    testNotif('none yet', (tester) async {
      await _priority(tester, FakeNotifSource());
      expect(find.text('No apps yet'), findsOneWidget);
    });

    testNotif('the sheet fits a small phone with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final source = await _priority(tester);
      expect(tester.takeException(), isNull); // the screen fits
      await tester.scrollUntilVisible(
        find.text('Bravo'),
        50,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(find.text('Bravo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bravo'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull); // the sheet fits
      await tester.ensureVisible(key('pick-later'));
      await tester.pumpAndSettle();
      await tester.tap(key('pick-later'));
      await tester.pumpAndSettle();
      expect(source.setPriorities.single.$2, 'later');
    });
  });

  group('Settings', () {
    // The one switch that lets everything ring.
    testNotif('Hold offers: on by default; off saves and says so', (
      tester,
    ) async {
      final source = await _settings(tester);
      expect(switchIn(tester, 'hold-offers-switch'), isTrue);
      await tester.tap(key('hold-offers-switch'));
      await tester.pumpAndSettle();
      expect(source.holdOffersSet, [false]);
      expect(switchIn(tester, 'hold-offers-switch'), isFalse);
      expect(find.text('Off: everything rings'), findsOneWidget);
      // Every other page's words follow it.
      expect(holdOffersNow.value, isFalse);
    });

    testNotif('the permanent notification switches', (tester) async {
      final source = await _settings(tester);
      await tester.tap(key('keeper-switch'));
      await tester.pumpAndSettle();
      expect(source.keeper, isFalse);
      expect(switchIn(tester, 'keeper-switch'), isFalse);
    });

    testNotif('Quiet hours: the times, true that nothing rings differently, '
        'off and on', (tester) async {
      final source = await _settings(tester);
      expect(
        find.text('11:00 PM to 7:00 AM\nNothing rings differently yet'),
        findsOneWidget,
      );
      await tester.tap(key('quiet-row'));
      await tester.pumpAndSettle();
      expect(textIn('quiet-from', '11:00 PM'), findsOneWidget);
      expect(textIn('quiet-to', '7:00 AM'), findsOneWidget);
      await tester.tap(key('quiet-switch'));
      await tester.pumpAndSettle();
      expect(source.quiet.fromMin, source.quiet.toMin);
      expect(key('quiet-from'), findsNothing);
      await tester.tap(key('quiet-switch'));
      await tester.pumpAndSettle();
      expect((source.quiet.fromMin, source.quiet.toMin), (1380, 420));

      await tester.tap(key('quiet-from'));
      await tester.pumpAndSettle();
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect((source.quiet.fromMin, source.quiet.toMin), (1380, 420));
    });

    testNotif('Quiet hours can’t start and end at the same time', (
      tester,
    ) async {
      final source = FakeNotifSource()
        ..quiet = NotifQuietHours(fromMin: 1380, toMin: 1381);
      await show(tester, QuietHoursScreen(source: source));
      source.quiet = NotifQuietHours(fromMin: 1380, toMin: 1381);
      await tester.tap(key('quiet-to'));
      await tester.pumpAndSettle();
      // Typed in place of the dial.
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '00');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('From and To cannot be the same time'), findsOneWidget);
      expect(source.quiet.toMin, 1381);
    });
  });

  group('Clear', () {
    testNotif('everything: asks with the count, then clears that many', (
      tester,
    ) async {
      final source = await _settings(tester, FakeNotifSource()..toClear = 2500);
      await tester.tap(find.text('Everything'));
      await tester.pumpAndSettle();
      expect(find.text('Clear everything?'), findsOneWidget);
      expect(
        find.text(
          '2,500 notifications in $siftNotif will be removed. This cannot be undone.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(source.cleared, isEmpty);

      await tester.tap(find.text('Everything'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear 2,500'));
      await tester.pumpAndSettle();
      expect(source.cleared, [(null, null)]);
      expect(find.text('Cleared 2,500 notifications'), findsOneWidget);
    });

    testNotif('older than: only those before that day', (tester) async {
      final source = await _settings(tester);
      await tester.tap(find.text('Older than…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('90 days'));
      await tester.pumpAndSettle();
      expect(find.text('Clear older than 90 days?'), findsOneWidget);
      expect(
        find.text(
          '1 notification older than 90 days will be removed. '
          'This cannot be undone.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Clear 1'));
      await tester.pumpAndSettle();
      final (pkg, before) = source.cleared.single;
      expect(pkg, isNull);
      expect(
        DateTime.now()
            .difference(DateTime.fromMillisecondsSinceEpoch(before!))
            .inDays,
        90,
      );
    });

    testNotif('one app; only apps with something saved are offered', (
      tester,
    ) async {
      final source = await _settings(
        tester,
        FakeNotifSource(
          apps_: [appRow('p.a', 'Alpha'), appRow('p.b', 'Beta', total: 0)],
        ),
      );
      await tester.tap(find.text('One app'));
      await tester.pumpAndSettle();
      expect(find.text('Beta'), findsNothing);
      await tester.tap(find.text('Alpha'));
      await tester.pumpAndSettle();
      expect(find.text('Clear Alpha?'), findsOneWidget);
      await tester.tap(find.text('Clear 1'));
      await tester.pumpAndSettle();
      expect(source.cleared, [('p.a', null)]);
    });

    testNotif('nothing to clear: said, no question asked', (tester) async {
      final source = await _settings(tester, FakeNotifSource()..toClear = 0);
      await tester.tap(find.text('Everything'));
      await tester.pumpAndSettle();
      expect(find.text('No notifications in $siftNotif'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(source.cleared, isEmpty);
      // And it can be tapped again.
      await tester.tap(find.text('One app'));
      await tester.pumpAndSettle();
      expect(find.text('No notifications are saved'), findsOneWidget);
    });
  });
}
