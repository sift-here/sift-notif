// A notification's page: its own buttons, tap and reply,
// while it is still in your notifications. Synthetic notifications only.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sift_notif/features/notif/data/notif_source.dart';
import 'package:sift_notif/features/notif/ui/app_name.dart';
import 'package:sift_notif/features/notif/ui/notif_detail_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_widgets.dart';

import 'support/notif_fakes.dart';
import 'support/notif_pump.dart';

final _now = DateTime.now().millisecondsSinceEpoch;

NotifItem _item({
  String kind = 'normal',
  String decision = 'allowed',
  String? type,
}) => NotifItem(
  id: 1,
  pkg: 'com.example.mail',
  label: 'Mail',
  title: 'Invoice ready',
  text: 'Your monthly statement',
  time: _now,
  decision: decision,
  kind: kind,
  updateCount: 1,
  seen: true,
  type: type,
  decidedBy: type == null ? null : 'rule:feed',
  would: type == null ? null : 'hold',
);

NotifDetail _detail({
  String kind = 'normal',
  String decision = 'allowed',
  String? type,
  List<NotifChatLine> lines = const [],
  List<NotifEventRow> events = const [],
}) => NotifDetail(
  item: _item(kind: kind, decision: decision, type: type),
  bigText: '',
  subText: '',
  channelName: '',
  removedBy: '',
  revisions: [],
  lines: lines,
  events: events,
);

NotifLive _live({bool hasTap = true}) => NotifLive(
  buttons: [
    NotifLiveButton(position: 0, title: 'Archive', reply: false),
    NotifLiveButton(position: 1, title: 'Reply', reply: true),
    NotifLiveButton(position: 2, title: 'Mark as read', reply: false),
  ],
  hasTap: hasTap,
);

Future<FakeNotifSource> _show(
  WidgetTester tester, {
  NotifDetail? detail,
  NotifLive? live,
}) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final source = FakeNotifSource()
    ..detailValue = detail ?? _detail()
    ..liveValue = live;
  await show(tester, NotifDetailScreen(source: source, id: 1));
  return source;
}

void main() {
  group('a notification still in your notifications', () {
    testWidgets('shows the app’s buttons, in its order', (tester) async {
      await _show(tester, live: _live());
      expect(key('live-card'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Archive'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Reply'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Mark as read'), findsOneWidget);
      final archive = tester.getTopLeft(find.text('Archive'));
      final reply = tester.getTopLeft(find.text('Reply'));
      final read = tester.getTopLeft(find.text('Mark as read'));
      expect(archive.dx, lessThan(reply.dx));
      expect(reply.dx, lessThan(read.dx));
      // A button that takes text opens no field until tapped.
      expect(key('reply-field'), findsNothing);
      // Opening the app and Copy stay as they are.
      expect(find.text('Open Mail'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
    });

    testWidgets('a button sends that button, by position and title', (
      tester,
    ) async {
      final source = await _show(tester, live: _live());
      await tester.tap(find.text('Mark as read'));
      await tester.pumpAndSettle();
      expect(source.calls, contains('fire:1:2:Mark as read'));
      expect(find.text('Mark as read: sent to Mail'), findsOneWidget);
    });

    testWidgets('a button that didn’t go says so and offers the app', (
      tester,
    ) async {
      final source = await _show(tester, live: _live())
        ..fireResult = 'gone';
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();
      expect(find.text('Could not send to Mail'), findsOneWidget);
      expect(find.widgetWithText(SnackBarAction, 'Open Mail'), findsOneWidget);
      expect(source.calls, contains('fire:1:0:Archive'));
    });

    testWidgets('tapping it opens what the shade’s tap opens', (tester) async {
      final source = await _show(tester, live: _live());
      await tester.tap(find.text('Invoice ready'));
      await tester.pumpAndSettle();
      expect(source.calls, contains('openNotification:1'));
      // While it opens on a tap the words are plain, as in the shade; no open
      // icon on the card.
      expect(
        find.widgetWithText(SelectableText, 'Invoice ready'),
        findsNothing,
      );
      expect(
        find.descendant(
          of: key('live-card'),
          matching: find.byIcon(Icons.open_in_new),
        ),
        findsNothing,
      );
    });

    testWidgets('a tap that didn’t go says so and offers the app', (
      tester,
    ) async {
      (await _show(tester, live: _live())).fireResult = 'failed';
      await tester.tap(find.text('Invoice ready'));
      await tester.pumpAndSettle();
      expect(find.text('Could not open this in Mail'), findsOneWidget);
      expect(find.widgetWithText(SnackBarAction, 'Open Mail'), findsOneWidget);
    });

    testWidgets('the note goes away by itself', (tester) async {
      (await _show(tester, live: _live())).fireResult = 'gone';
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();
      expect(find.text('Could not send to Mail'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Could not send to Mail'), findsNothing);
    });

    testWidgets('a sent button rests a moment; tapping it then does nothing', (
      tester,
    ) async {
      final source = await _show(tester, live: _live());
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();
      TextButton button(String t) =>
          tester.widget<TextButton>(find.widgetWithText(TextButton, t));
      expect(button('Archive').onPressed, isNull);
      expect(button('Mark as read').onPressed, isNotNull);
      // A tap on the greyed button neither sends it again nor falls through
      // to the card's own tap.
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();
      expect(source.calls.where((c) => c.startsWith('fire:')), hasLength(1));
      expect(
        source.calls.where((c) => c.startsWith('openNotification')),
        isEmpty,
      );
      // Then it is on again, for buttons meant to be pressed again.
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(button('Archive').onPressed, isNotNull);
    });

    testWidgets('a card that opens nothing keeps its words selectable', (
      tester,
    ) async {
      await _show(tester, live: _live(hasTap: false));
      expect(key('live-card'), findsOneWidget);
      expect(find.widgetWithText(SelectableText, 'Invoice ready'), findsOne);
    });

    testWidgets('one send at a time', (tester) async {
      final source = await _show(tester, live: _live());
      final gate = Completer<void>();
      source.fireGate = gate;
      await tester.tap(find.text('Archive'));
      await tester.pump();
      await tester.tap(find.text('Mark as read'));
      await tester.pump();
      expect(source.calls.where((c) => c.startsWith('fire:')), hasLength(1));
      gate.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('a reload that fails keeps the screen and the card', (
      tester,
    ) async {
      final source = await _show(tester, live: _live());
      source.detailThrows = true;
      source.change();
      await tester.pumpAndSettle();
      expect(key('live-card'), findsOneWidget);
      source
        ..detailThrows = false
        ..liveThrows = true;
      source.change();
      await tester.pumpAndSettle();
      expect(key('live-card'), findsOneWidget);
      expect(find.text('Archive'), findsOneWidget);
    });

    testWidgets('no empty card: nothing to tap, no buttons', (tester) async {
      await _show(tester, live: NotifLive(buttons: [], hasTap: false));
      expect(key('live-card'), findsNothing);
      expect(find.text('Invoice ready'), findsOneWidget);
    });

    testWidgets('a button that takes text opens a field; Send sends it', (
      tester,
    ) async {
      final source = await _show(tester, live: _live());
      await tester.tap(find.widgetWithText(TextButton, 'Reply'));
      await tester.pumpAndSettle();
      expect(key('reply-field'), findsOneWidget);
      // Send stays off until there is text.
      expect(_canSend(tester), isFalse);
      await tester.enterText(key('reply-field'), 'Paid, thanks');
      await tester.pump();
      await tester.tap(key('reply-send'));
      await tester.pumpAndSettle();
      expect(source.calls, contains('fire:1:1:Reply:Paid, thanks'));
      expect(find.text('Reply: sent to Mail'), findsOneWidget);
      // Sent: the field closes and the draft clears.
      expect(key('reply-field'), findsNothing);
    });

    testWidgets('a reply that didn’t go keeps its words and offers Copy', (
      tester,
    ) async {
      final source = await _show(tester, live: _live())
        ..fireResult = 'gone';
      await tester.tap(find.widgetWithText(TextButton, 'Reply'));
      await tester.pumpAndSettle();
      await tester.enterText(key('reply-field'), 'On my way');
      await tester.pump();
      await tester.tap(key('reply-send'));
      await tester.pumpAndSettle();
      expect(source.calls, contains('fire:1:1:Reply:On my way'));
      expect(textIn('not-sent', 'Not sent to Mail'), findsOneWidget);
      expect(textIn('not-sent', 'Copy'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'On my way'), findsOneWidget);
      // Changing the words takes the line away: that wasn't sent yet.
      await tester.enterText(key('reply-field'), 'On my way now');
      await tester.pump();
      expect(key('not-sent'), findsNothing);
    });

    testWidgets('a draft stays when the notification leaves', (tester) async {
      final source = await _show(tester, live: _live());
      await tester.tap(find.widgetWithText(TextButton, 'Reply'));
      await tester.pumpAndSettle();
      await tester.enterText(key('reply-field'), 'Half a thought');
      await tester.pump();
      source.liveValue = null;
      source.change();
      await tester.pumpAndSettle();
      expect(key('live-card'), findsNothing);
      expect(find.widgetWithText(TextField, 'Half a thought'), findsOneWidget);
      // Send then says it couldn't and offers Copy; the words stay.
      source.fireResult = 'gone';
      await tester.tap(key('reply-send'));
      await tester.pumpAndSettle();
      expect(textIn('not-sent', 'Not sent to Mail'), findsOneWidget);
      expect(textIn('not-sent', 'Copy'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Half a thought'), findsOneWidget);
    });

    testWidgets('spaces alone can’t be sent', (tester) async {
      await _show(tester, live: _live());
      await tester.tap(find.widgetWithText(TextButton, 'Reply'));
      await tester.pumpAndSettle();
      await tester.enterText(key('reply-field'), '   ');
      await tester.pump();
      expect(_canSend(tester), isFalse);
    });

    testWidgets('a Reply the app moved is followed by its name', (
      tester,
    ) async {
      final source = await _show(tester, live: _live());
      await tester.tap(find.widgetWithText(TextButton, 'Reply'));
      await tester.pumpAndSettle();
      await tester.enterText(key('reply-field'), 'Moved');
      await tester.pump();
      source.liveValue = NotifLive(
        buttons: [
          NotifLiveButton(position: 0, title: 'Reply', reply: true),
          NotifLiveButton(position: 1, title: 'Archive', reply: false),
        ],
        hasTap: true,
      );
      source.change();
      await tester.pumpAndSettle();
      await tester.tap(key('reply-send'));
      await tester.pumpAndSettle();
      expect(source.calls, contains('fire:1:0:Reply:Moved'));
    });

    testWidgets('a notification that opens nothing has no tap', (tester) async {
      final source = await _show(tester, live: _live(hasTap: false));
      await tester.tap(find.text('Invoice ready'));
      await tester.pumpAndSettle();
      expect(
        source.calls.where((c) => c.startsWith('openNotification')),
        isEmpty,
      );
      expect(key('live-card'), findsOneWidget);
      expect(find.text('Archive'), findsOneWidget);
    });

    testWidgets('the screen follows the app: buttons go when it leaves', (
      tester,
    ) async {
      final source = await _show(tester, live: _live());
      expect(key('live-card'), findsOneWidget);
      source.liveValue = null;
      source.change();
      await tester.pumpAndSettle();
      expect(key('live-card'), findsNothing);
      expect(find.text('Archive'), findsNothing);
      expect(find.text('Invoice ready'), findsOneWidget);
    });

    testWidgets('kept quiet while open: no buttons, a draft stays', (
      tester,
    ) async {
      final source = await _show(tester, live: _live());
      await tester.tap(find.widgetWithText(TextButton, 'Reply'));
      await tester.pumpAndSettle();
      await tester.enterText(key('reply-field'), 'Half a thought');
      await tester.pump();
      // The app updates it and Sift Notif keeps the update quiet (a post).
      source
        ..detailValue = _detail(decision: 'held', type: 'feed')
        ..liveValue = null
        ..change();
      await tester.pumpAndSettle();
      expect(key('live-card'), findsNothing);
      expect(find.text('Archive'), findsNothing);
      expect(came('Kept quiet: a post'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Half a thought'), findsOneWidget);
    });
  });

  group('not in your notifications any more', () {
    testWidgets('looks as before: no card, no buttons, text selectable', (
      tester,
    ) async {
      final source = await _show(tester);
      expect(key('live-card'), findsNothing);
      expect(find.widgetWithText(SelectableText, 'Invoice ready'), findsOne);
      await tester.tap(find.text('Invoice ready'));
      await tester.pumpAndSettle();
      expect(
        source.calls.where((c) => c.startsWith('openNotification')),
        isEmpty,
      );
    });
  });

  group('a chat', () {
    final lines = [
      NotifChatLine(sender: 'Ravi', time: _now, text: 'See you at six'),
    ];

    testWidgets('while live, tapping a message opens that chat', (
      tester,
    ) async {
      final source = await _show(
        tester,
        detail: _detail(kind: 'chat', lines: lines),
        live: _live(),
      );
      // No app buttons in a chat: only the reply box.
      expect(find.text('Archive'), findsNothing);
      expect(key('reply-field'), findsOneWidget);
      expect(find.text('Reply from $siftNotif'), findsOneWidget);
      expect(find.text('Type your reply'), findsOneWidget);
      await tester.tap(find.text('See you at six'));
      await tester.pumpAndSettle();
      expect(source.calls, contains('openNotification:1'));
    });

    testWidgets('the reply box sends through the chat’s Reply', (tester) async {
      final source = await _show(
        tester,
        detail: _detail(kind: 'chat', lines: lines),
        live: _live(),
      );
      await tester.enterText(key('reply-field'), 'Yes, six works');
      await tester.pump();
      await tester.tap(key('reply-send'));
      await tester.pumpAndSettle();
      expect(source.calls, contains('fire:1:1:Reply:Yes, six works'));
      expect(find.widgetWithText(TextField, 'Yes, six works'), findsNothing);
      // Your words show as sent, until the chat has its own copy.
      expect(textIn('sent 0', 'Yes, six works'), findsOneWidget);
      expect(
        find.descendant(
          of: key('sent 0'),
          matching: find.textContaining('Sent '),
        ),
        findsOneWidget,
      );
      source
        ..detailValue = _detail(
          kind: 'chat',
          lines: [
            ...lines,
            NotifChatLine(
              sender: '',
              time: DateTime.now().millisecondsSinceEpoch,
              text: 'Yes, six works',
            ),
          ],
        )
        ..change();
      await tester.pumpAndSettle();
      expect(key('sent 0'), findsNothing);
      expect(find.text('Yes, six works'), findsOneWidget);
    });

    // "ok" to an "ok" looked as if nothing had gone.
    testWidgets('a reply in the words they just used shows as sent', (
      tester,
    ) async {
      final theirs = [
        for (var i = 2; i > 0; i--)
          NotifChatLine(
            sender: 'Asha',
            time: DateTime.now().millisecondsSinceEpoch - i * 1000,
            text: i == 2 ? 'See you at six' : 'ok',
          ),
      ];
      final source = await _show(
        tester,
        detail: _detail(kind: 'chat', lines: theirs),
        live: _live(),
      );
      await tester.enterText(key('reply-field'), 'ok');
      await tester.pump();
      await tester.tap(key('reply-send'));
      await tester.pumpAndSettle();
      expect(textIn('sent 0', 'ok'), findsOneWidget);
      // They write it once more, before the chat has your copy.
      final again = NotifChatLine(
        sender: 'Asha',
        time: DateTime.now().millisecondsSinceEpoch,
        text: 'ok',
      );
      source
        ..detailValue = _detail(kind: 'chat', lines: [...theirs, again])
        ..change();
      await tester.pumpAndSettle();
      expect(textIn('sent 0', 'ok'), findsOneWidget);
      // The chat's own copy takes its place.
      source
        ..detailValue = _detail(
          kind: 'chat',
          lines: [
            ...theirs,
            again,
            NotifChatLine(
              sender: '',
              time: DateTime.now().millisecondsSinceEpoch,
              text: 'ok',
            ),
          ],
        )
        ..change();
      await tester.pumpAndSettle();
      expect(key('sent 0'), findsNothing);
      expect(find.text('ok'), findsNWidgets(3));
    });

    testWidgets('a reply that didn’t go is not shown as sent', (tester) async {
      (await _show(
        tester,
        detail: _detail(kind: 'chat', lines: lines),
        live: _live(),
      )).fireResult = 'gone';
      await tester.enterText(key('reply-field'), 'Yes, six works');
      await tester.pump();
      await tester.tap(key('reply-send'));
      await tester.pumpAndSettle();
      expect(key('sent 0'), findsNothing);
      expect(textIn('not-sent', 'Not sent to Mail'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Yes, six works'), findsOneWidget);
    });

    testWidgets('a chat that left keeps a draft; with none, no box', (
      tester,
    ) async {
      final source = await _show(
        tester,
        detail: _detail(kind: 'chat', lines: lines),
        live: _live(),
      );
      await tester.enterText(key('reply-field'), 'Typing…');
      await tester.pump();
      source.liveValue = null;
      source.change();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Typing…'), findsOneWidget);
      // Cleared by hand: the box goes, as the chat has left.
      await tester.enterText(key('reply-field'), '');
      await tester.pump();
      expect(key('reply-field'), findsNothing);
    });

    testWidgets('not live, a message is selectable text as before', (
      tester,
    ) async {
      final source = await _show(
        tester,
        detail: _detail(kind: 'chat', lines: lines),
      );
      expect(find.widgetWithText(SelectableText, 'See you at six'), findsOne);
      expect(key('reply-field'), findsNothing);
      expect(
        find.text(
          '$siftNotif can reply only while the notification is showing.',
        ),
        findsOneWidget,
      );
      expect(find.text('Reply in Mail'), findsOneWidget);
      // One way to the app, not two.
      expect(key('open-app'), findsNothing);
      await tester.tap(find.text('See you at six'));
      await tester.pumpAndSettle();
      expect(
        source.calls.where((c) => c.startsWith('openNotification')),
        isEmpty,
      );
    });
  });

  group('what a page says', () {
    testWidgets('kept quiet: why; its app, never “held”', (tester) async {
      await _show(
        tester,
        detail: detailOf(
          item(
            1,
            'Flat 40% off',
            'Today only',
            _now,
            decision: 'held',
            type: 'promo',
            decidedBy: 'rule:promo',
            would: 'hold',
          ),
          channel: 'Offers',
          events: [
            ev(_now, 'posted', decision: 'held'),
            ev(_now, 'removed', removedBy: 'sift'),
          ],
        ),
      );
      expect(find.text('Offer'), findsOneWidget); // the page's name
      expect(find.text('Alpha'), findsOneWidget);
      expect(came('Kept quiet: an offer'), findsOneWidget);
      expect(find.text('via Offers'), findsOneWidget);
      expect(
        textIn('sift-thinks', 'Offer, because of a rule (offer words)'),
        findsOneWidget,
      );
      expect(find.text('Arrived, kept quiet'), findsOneWidget);
      expect(find.textContaining(RegExp('[Hh]eld')), findsNothing);
      expect(find.textContaining('$siftNotif would'), findsNothing);
    });

    // Sorted as something else since; it says what it was taken for.
    testWidgets('kept quiet, sorted otherwise since', (tester) async {
      await _show(
        tester,
        detail: _detail(decision: 'held', type: 'needs_you'),
      );
      expect(
        came('Kept quiet: as an offer or a post, when it came'),
        findsOneWidget,
      );
    });

    testWidgets('it rang; Sift Notif would have kept it quiet', (tester) async {
      await _show(
        tester,
        detail: detailOf(
          item(
            1,
            'Sale',
            'x',
            _now,
            type: 'promo',
            decidedBy: 't1',
            confidence: 0.5,
          ),
          would: 'hold',
          wouldWhy: 'an offer from a Right-away app',
        ),
      );
      expect(came('Rang'), findsOneWidget);
      expect(
        textIn(
          'sift-thinks',
          'Offer, because of the letter-pattern model (fairly sure)\n'
              '$siftNotif would keep it quiet: an offer from a Right-away app',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a silent one never says it rang', (tester) async {
      await _show(
        tester,
        detail: detailOf(
          item(1, 'Backup', 'done', _now, silent: true),
          events: [ev(_now, 'posted', decision: 'allowed', silent: true)],
        ),
      );
      expect(came('Came silently'), findsOneWidget);
      expect(find.text('Arrived silently'), findsOneWidget);
      expect(find.textContaining('ang'), findsNothing);
      // Saved before Sift Notif sorted by kind: nothing is said about that.
      expect(key('sift-thinks'), findsNothing);
      expect(find.text('Notification'), findsOneWidget);
    });

    testWidgets('its channel only when it adds something; the longer words', (
      tester,
    ) async {
      await _show(
        tester,
        detail: detailOf(
          item(1, 'Parcel', 'on its way', _now),
          bigText: 'on its way, here by 6 PM',
          channel: 'Parcel',
        ),
      );
      expect(find.textContaining('via'), findsNothing);
      expect(find.text('on its way, here by 6 PM'), findsOneWidget);
    });

    testWidgets('a long History opens on its last lines', (tester) async {
      await _show(
        tester,
        detail: detailOf(
          item(1, 'Download', '', _now),
          events: [
            ev(_now, 'posted', decision: 'allowed'),
            for (var i = 1; i < 12; i++) ev(_now, 'updated', text: '$i of 12'),
          ],
        ),
      );
      expect(find.text('Changed to'), findsNWidgets(6));
      expect(find.text('11 of 12'), findsOneWidget);
      await tester.tap(find.text('Show all 12'));
      await tester.pumpAndSettle();
      expect(find.text('Changed to'), findsNWidgets(11));
      expect(find.textContaining('Show all'), findsNothing);
    });

    testWidgets('cleared meanwhile', (tester) async {
      await show(tester, NotifDetailScreen(source: FakeNotifSource(), id: 1));
      expect(find.text('This notification was cleared.'), findsOneWidget);
    });
  });

  group('a chat’s messages', () {
    NotifChatLine line(String s, String t, int minsAgo) =>
        NotifChatLine(sender: s, time: _now - minsAgo * 60000, text: t);
    NotifDetail chat(
      String title,
      List<NotifChatLine> lines, {
      String? conversation,
    }) => detailOf(
      item(1, title, 'last', _now, kind: 'chat'),
      conversationTitle: conversation,
      channel: conversation ?? '',
      lines: lines,
    );

    testWidgets('in order; a name only when the sender changes', (
      tester,
    ) async {
      await _show(
        tester,
        // The title names the sender; the head shows the group.
        detail: chat('Test group: Ann', [
          line('Ann', 'one', 30),
          line('Ann', 'two', 20),
          line('Ben', 'three', 10),
          line('Ann', 'four', 5),
        ], conversation: 'Test group'),
      );
      expect(find.text('Test group'), findsOneWidget);
      expect(find.text('Alpha ·'), findsOneWidget);
      expect(find.text('Ann'), findsNWidgets(2));
      expect(find.text('Ben'), findsOneWidget);
      expect(find.textContaining('via'), findsNothing);
      final y = [
        for (final t in ['one', 'two', 'three', 'four'])
          tester.getTopLeft(find.text(t)).dy,
      ];
      expect(y, orderedEquals([...y]..sort()));
    });

    testWidgets('one person: no names on the bubbles', (tester) async {
      await _show(
        tester,
        detail: chat('Nila', [
          line('Nila', 'hello', 2),
          line('Nila', 'again', 1),
        ]),
      );
      expect(find.text('Nila'), findsOneWidget); // only the head
    });

    testWidgets('titled with the contact: no names either', (tester) async {
      await _show(
        tester,
        detail: chat('Nila', [line('Nila', 'hello', 1)], conversation: 'Nila'),
      );
      expect(find.text('Nila'), findsOneWidget);
    });

    testWidgets('a group where one person wrote still names them', (
      tester,
    ) async {
      await _show(
        tester,
        detail: chat('Test family: Ravi', [
          line('Ravi', 'hello', 2),
          line('Ravi', 'again', 1),
        ], conversation: 'Test family'),
      );
      expect(find.text('Test family'), findsOneWidget);
      expect(find.text('Ravi'), findsOneWidget); // once, on the first bubble
    });

    testWidgets('yours stand on the right', (tester) async {
      await _show(
        tester,
        detail: chat('Nila', [
          line('Nila', 'hello', 2),
          line('', 'hi there', 1),
        ]),
      );
      ChatBubble bubble(String t) => tester.widget<ChatBubble>(
        find.ancestor(of: find.text(t), matching: find.byType(ChatBubble)),
      );
      expect(bubble('hello').mine, isFalse);
      expect(bubble('hi there').mine, isTrue);
    });

    testWidgets('at 200% it opens on the newest message', (tester) async {
      // Taller than the phone it is for: this font draws each letter as a wide
      // box, so the head and the foot take more of it.
      tester.view.physicalSize = const Size(360, 860);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final source = FakeNotifSource()
        ..detailValue = chat('Nila', [
          for (var i = 0; i < 12; i++) line('Nila', 'message $i', 30 - i),
        ])
        ..liveValue = _live();
      await show(tester, NotifDetailScreen(source: source, id: 1));
      expect(tester.takeException(), isNull);
      expect(find.text('message 11').hitTestable(), findsOneWidget);

      // A new one comes while you look: it is the one on screen.
      source
        ..detailValue = chat('Nila', [
          for (var i = 0; i < 13; i++) line('Nila', 'message $i', 30 - i),
        ])
        ..change();
      await tester.pumpAndSettle();
      expect(find.text('message 12').hitTestable(), findsOneWidget);
    });
  });
}

/// Send can be tapped.
bool _canSend(WidgetTester tester) =>
    tester.widget<ButtonStyleButton>(key('reply-send')).onPressed != null;
