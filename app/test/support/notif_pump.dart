// What Sift Notif's screen tests share: its look, a repository on a fake phone,
// and made-up notifications.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sift_notif/features/notif/data/notif_repository.dart';
import 'package:sift_notif/features/notif/data/notif_source.dart';
import 'package:sift_notif/features/notif/processing/derived_db.dart';
import 'package:sift_notif/features/notif/ui/notif_widgets.dart';
import 'package:sift_notif/shell/look/look.dart';

import 'notif_fakes.dart';

final _open = <DerivedDb>[];

NotifRepository repoFor(FakeNotifSource source) {
  final db = DerivedDb(NativeDatabase.memory());
  _open.add(db);
  return NotifRepository(source, db);
}

/// `testWidgets` on a tall screen that closes the derived databases it opened
/// with time pumped, as the SMS tests do.
void testNotif(String name, Future<void> Function(WidgetTester tester) body) {
  testWidgets(name, (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    try {
      await body(tester);
    } finally {
      await tester.pumpWidget(const SizedBox());
      for (final db in _open) {
        final closing = db.close();
        await tester.pump(const Duration(seconds: 1));
        await closing;
      }
      _open.clear();
    }
  });
}

Widget app(Widget home) => MaterialApp(theme: LookTheme.light(), home: home);

/// Puts [screen] up and waits until it is still.
Future<void> show(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(app(screen));
  await tester.pumpAndSettle();
}

/// Opens [screen] from a button, so Back and closing have somewhere to go.
Future<void> openOver(WidgetTester tester, Widget screen) async {
  await show(
    tester,
    Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => screen)),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Finder key(String value) => find.byKey(ValueKey(value));

/// [text] inside the widget keyed [inside].
Finder textIn(String inside, String text) =>
    find.descendant(of: key(inside), matching: find.text(text));

/// How something came ("Rang", "9 posts"): a sign and words in one text.
Finder came(String text) => find.byWidgetPredicate(
  (w) => w is CameMark && w.text == text,
  description: 'mark "$text"',
);

/// The switch in the row keyed [row].
bool switchIn(WidgetTester tester, String row) => tester
    .widget<Switch>(
      find.descendant(of: key(row), matching: find.byType(Switch)),
    )
    .value;

int at(DateTime t) => t.millisecondsSinceEpoch;

NotifItem item(
  int id,
  String title,
  String text,
  int time, {
  String pkg = 'com.example.a',
  String label = 'Alpha',
  String decision = 'allowed',
  String kind = 'normal',
  bool silent = false,
  bool seen = true,
  String? type,
  String? decidedBy,
  double? confidence,
  String? would,
  String? wouldWhy,
}) => NotifItem(
  id: id,
  pkg: pkg,
  label: label,
  title: title,
  text: text,
  time: time,
  decision: decision,
  kind: kind,
  updateCount: 3,
  seen: seen,
  silent: silent,
  type: type,
  decidedBy: decidedBy,
  confidence: confidence,
  would: would,
  wouldWhy: wouldWhy,
);

NotifEventRow ev(
  int time,
  String kind, {
  String decision = '',
  String removedBy = '',
  String text = '',
  bool silent = false,
}) => NotifEventRow(
  time: time,
  kind: kind,
  decision: decision,
  removedBy: removedBy,
  text: text,
  silent: silent,
);

NotifDetail detailOf(
  NotifItem it, {
  String bigText = '',
  String channel = '',
  List<NotifChatLine> lines = const [],
  List<NotifEventRow> events = const [],
  String? conversationTitle,
  String? would,
  String? wouldWhy,
}) => NotifDetail(
  item: it,
  bigText: bigText,
  subText: '',
  channelName: channel,
  removedBy: '',
  revisions: [],
  lines: lines,
  events: events,
  conversationTitle: conversationTitle,
  would: would,
  wouldWhy: wouldWhy,
);

NotifPriorityRow prio(
  String pkg,
  String label,
  String priority,
  String why, {
  String by = 'guess',
}) => NotifPriorityRow(
  pkg: pkg,
  label: label,
  priority: priority,
  priorityBy: by,
  priorityWhy: why,
  total: 5,
);
