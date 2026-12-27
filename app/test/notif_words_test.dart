// Sift Notif's words and counts, without a screen.
import 'package:flutter_test/flutter_test.dart';
import 'package:sift_notif/features/notif/data/notif_source.dart';
import 'package:sift_notif/features/notif/ui/app_name.dart';
import 'package:sift_notif/features/notif/ui/notif_check_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_detail_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_list_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_notes.dart';
import 'package:sift_notif/features/notif/ui/notif_self_check.dart';
import 'package:sift_notif/features/notif/ui/notif_settings_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_shops_screen.dart';
import 'package:sift_notif/features/notif/ui/notif_types.dart';
import 'package:sift_notif/features/notif/ui/notif_widgets.dart';

import 'support/notif_fakes.dart';
import 'support/notif_pump.dart';

void main() {
  group('historyLines', () {
    test('empty list gives no lines', () {
      expect(historyLines([]), isEmpty);
    });

    test('consecutive repeats merge with a count and time range', () {
      final lines = historyLines([
        ev(1000, 'posted', decision: 'allowed'),
        ev(2000, 'repeat'),
        ev(3000, 'repeat'),
        ev(4000, 'repeat'),
        ev(5000, 'updated', text: 'new words'),
        ev(6000, 'repeat'),
        ev(7000, 'removed', removedBy: 'you'),
      ]);
      expect(lines.map((l) => l.label), [
        'Arrived, rang',
        'Came again ×3',
        'Changed to',
        'Came again',
        'You cleared it',
      ]);
      expect(lines[1].time, 2000);
      expect(lines[1].endTime, 4000);
      expect(lines[3].endTime, isNull);
      expect(lines[2].detail, 'new words');
    });

    test('how it came: rang only where its channel makes a sound', () {
      String label(String d, {bool silent = false}) => historyLines([
        ev(1, 'posted', decision: d, silent: silent),
      ]).single.label;
      expect(label('held'), 'Arrived, kept quiet');
      expect(label('snoozed'), 'Arrived, kept quiet for an hour');
      expect(label('allowed'), 'Arrived, rang');
      expect(label('allowed', silent: true), 'Arrived silently');
      expect(
        label('cant_hold'),
        'Arrived, rang: it comes back when kept quiet',
      );
      expect(label('cant_hold', silent: true), 'Arrived silently');
      expect(label('live'), 'Arrived silently');
    });

    test('kept quiet is said once, not again as leaving', () {
      expect(
        historyLines([
          ev(1, 'posted', decision: 'held'),
          ev(2, 'removed', removedBy: 'sift'),
        ]).map((l) => l.label),
        ['Arrived, kept quiet'],
      );
      // It rang first, then an update was kept quiet: that is news.
      expect(
        historyLines([
          ev(1, 'posted', decision: 'allowed'),
          ev(2, 'removed', removedBy: 'sift'),
        ]).map((l) => l.label),
        ['Arrived, rang', 'Kept quiet'],
      );
    });

    test('a chat lists only how it came and went: its messages are above', () {
      expect(
        historyLines([
          ev(1, 'posted', decision: 'allowed'),
          ev(2, 'updated', text: 'second message'),
          ev(3, 'repeat'),
          ev(4, 'reply', decision: 'Reply'),
          ev(5, 'removed', removedBy: 'app'),
        ], chat: true).map((l) => l.label),
        ['Arrived, rang', 'You replied from $siftNotif', 'The app removed it'],
      );
    });

    test('a button tapped in Sift Notif and an open from Sift Notif', () {
      expect(
        historyLines([
          ev(1, 'action', decision: 'Archive'),
          ev(2, 'removed', removedBy: 'opened_in_sift'),
        ]).map((l) => l.label),
        ['You tapped Archive in $siftNotif', 'You tapped it in $siftNotif'],
      );
    });

    test('no line anywhere says held or let through', () {
      for (final d in ['held', 'snoozed', 'allowed', 'cant_hold', 'live']) {
        for (final silent in [true, false]) {
          expect(
            arrivedText(d, silent: silent),
            isNot(matches(RegExp('held|let through', caseSensitive: false))),
          );
        }
      }
    });
  });

  group('times', () {
    final now = DateTime(2026, 11, 24, 18);
    test('one time when there is no end', () {
      expect(
        stampRange(at(DateTime(2026, 11, 24, 10, 24)), null, now: now),
        '10:24 AM',
      );
    });
    test('a range inside one minute shows one time', () {
      expect(
        stampRange(
          at(DateTime(2026, 11, 24, 10, 24, 5)),
          at(DateTime(2026, 11, 24, 10, 24, 50)),
          now: now,
        ),
        '10:24 AM',
      );
    });
    test('a range across minutes on one day', () {
      expect(
        stampRange(
          at(DateTime(2026, 11, 24, 10, 24)),
          at(DateTime(2026, 11, 24, 14, 31)),
          now: now,
        ),
        '10:24 AM to 2:31 PM',
      );
    });
    test('a range across days names each day', () {
      expect(
        stampRange(
          at(DateTime(2026, 11, 23, 23, 50)),
          at(DateTime(2026, 11, 24, 0, 10)),
          now: now,
        ),
        'Yesterday, 11:50 PM to 12:10 AM',
      );
    });
    test('quiet hours, and off', () {
      expect(
        quietHoursText(NotifQuietHours(fromMin: 1380, toMin: 420)),
        '11:00 PM to 7:00 AM',
      );
      expect(quietHoursText(NotifQuietHours(fromMin: 0, toMin: 0)), 'Off');
    });
    test('a list under its days, newest first', () {
      final days = byDay([
        item(1, 'a', '', at(DateTime(2026, 11, 24, 14))),
        item(2, 'b', '', at(DateTime(2026, 11, 24, 9))),
        item(3, 'c', '', at(DateTime(2026, 11, 23, 20))),
        item(4, 'd', '', at(DateTime(2026, 11, 21, 8))),
        item(5, 'e', '', at(DateTime(2025, 3, 5, 8))),
      ], now: now);
      expect(
        [for (final (label, items) in days) (label, items.length)],
        [
          ('Today', 2),
          ('Yesterday', 1),
          ('Sat 21 Nov', 1),
          ('Wed 5 Mar 2025', 1),
        ],
      );
    });
  });

  group('chatTitle', () {
    test('a group chat uses the conversation title', () {
      final d = detailOf(
        item(1, 'Test family: Ravi', 'hi', 0),
        conversationTitle: 'Test family',
      );
      expect(chatTitle(d), 'Test family');
    });
    test('a 1:1 chat without one keeps the notification title', () {
      expect(chatTitle(detailOf(item(1, 'Ravi', 'hi', 0))), 'Ravi');
      expect(
        chatTitle(detailOf(item(1, 'Ravi', 'hi', 0), conversationTitle: '  ')),
        'Ravi',
      );
    });
    test('no titles at all: the app', () {
      final d = detailOf(item(1, '', 'hi', 0));
      expect(chatTitle(d), d.item.label);
    });
    test('a message count after the group name is dropped', () {
      final d = detailOf(
        item(1, 'Ravi', 'hi', 0),
        conversationTitle: 'Test family (3 messages)',
      );
      expect(chatTitle(d), 'Test family');
    });
  });

  group('a row', () {
    test('its words: the title only where it adds something', () {
      expect(rowText('Alpha', 'Parcel', 'on its way'), 'Parcel: on its way');
      expect(rowText('Alpha', 'Alpha', 'on its way'), 'on its way');
      expect(rowText('Alpha', '', 'on its way'), 'on its way');
      expect(rowText('Alpha', 'Parcel', ''), 'Parcel');
      expect(rowText('Alpha', 'Parcel', 'Parcel is near'), 'Parcel is near');
      // A list's line breaks would leave one word on each of its two lines.
      expect(rowText('Alpha', 'Order', 'Milk\n  Bread'), 'Order: Milk Bread');
    });
    test('what was kept quiet, counted', () {
      expect(quietCount(count: 22, offers: 22, posts: 0), '22 offers');
      expect(quietCount(count: 1, offers: 0, posts: 1), '1 post');
      expect(quietCount(count: 11, offers: 2, posts: 9), '2 offers, 9 posts');
      // Some are neither (sorted again since): the plain word is true.
      expect(quietCount(count: 3, offers: 1, posts: 1), '3 notifications');
      expect(quietCount(count: 1200, offers: 1200, posts: 0), '1,200 offers');
    });
    test('shops by name, up to four', () {
      expect(shopNames(['A', 'B']), 'A, B');
      expect(shopNames(['A', 'B', 'C', 'D']), 'A, B, C, D');
      expect(shopNames(['A', 'B', 'C', 'D', 'E']), 'A, B, C and 2 more');
    });
  });

  group('priority', () {
    tearDown(() => holdOffersNow.value = true);

    test('what each one does, true to what Sift Notif keeps quiet', () {
      expect(priorityMeaning('now'), 'All but offers ring.');
      expect(
        priorityMeaning('normal'),
        'Offers are kept quiet. The rest rings.',
      );
      expect(
        priorityMeaning('later'),
        'Offers and posts are kept quiet. The rest rings.',
      );
      expect(priorityMeaning('x'), isEmpty);
    });
    test('with Hold offers off nothing is said to be kept quiet', () {
      holdOffersNow.value = false;
      for (final p in ['now', 'normal', 'later']) {
        expect(priorityMeaning(p), 'Everything rings: Hold offers is off.');
      }
    });
    test('who chose it', () {
      expect(priorityChosen('you', 'You chose'), 'You chose this');
      expect(
        priorityChosen('guess', 'Mostly offers and posts'),
        '$siftNotif chose this: mostly offers and posts',
      );
      expect(
        priorityChosen('guess', 'Android: social'),
        '$siftNotif chose this: Android: social',
      );
      expect(priorityChosen(null, null), '$siftNotif chose this');
    });
  });

  group('kinds', () {
    test('typeMeaning: a line for each of the 8 kinds, none for unknown', () {
      expect(notifTypes, hasLength(8));
      for (final t in notifTypes) {
        expect(typeMeaning(t), isNotEmpty, reason: t);
      }
      expect(typeMeaning('zzz'), '');
      expect(typeLabel('person'), 'Message');
      expect(typeLabel('promo'), 'Offer');
      expect(typeLabel('feed'), 'Post');
      // An unknown type must not crash.
      expect(typeLabel('zzz'), 'zzz');
    });
    test('why it was kept quiet; sorted otherwise since, it says so', () {
      expect(quietReason('promo'), 'an offer');
      expect(quietReason('feed'), 'a post');
      expect(quietReason('needs_you'), 'as an offer or a post, when it came');
    });
    test(
      'how Sift Notif sorted it, and what it would do, only if different',
      () {
        expect(
          sortedLine(
            type: 'promo',
            decidedBy: 'rule:promo',
            would: 'hold',
            wouldWhy: 'looks like an offer',
            quiet: false,
          ),
          'Offer, because of a rule (offer words)\n'
          '$siftNotif would keep it quiet: looks like an offer',
        );
        expect(
          sortedLine(
            type: 'promo',
            decidedBy: 'rule:promo',
            would: 'hold',
            quiet: true,
          ),
          'Offer, because of a rule (offer words)',
        );
        expect(
          sortedLine(
            type: 'needs_you',
            decidedBy: 't1',
            confidence: 1.3,
            would: 'through',
            quiet: false,
          ),
          'Needs you, because of the letter-pattern model (sure)',
        );
      },
    );
  });

  group('notes', () {
    NotifMove move({int rang = 46, int people = 0}) => NotifMove(
      pkg: 'p',
      label: 'Photogram',
      movedAt: 0,
      postsRang: rang,
      peopleQuiet: people,
    );
    test('what the move rests on: only what was counted', () {
      expect(
        MovedNote.because(move()),
        '46 posts rang this week · no message from a person kept quiet',
      );
      expect(MovedNote.because(move(people: 2)), '46 posts rang this week');
      expect(
        MovedNote.because(move(rang: 0)),
        'No message from a person kept quiet',
      );
      expect(MovedNote.because(move(rang: 0, people: 1)), isNull);
    });
    test('why Sift Notif stopped, as far as Android says', () {
      expect(
        StopCause.of(makeStatus(accessGranted: false)),
        StopCause.accessOff,
      );
      expect(
        StopCause.of(
          makeStatus(listenerConnected: false, batteryUnrestricted: false),
        ),
        StopCause.asleep,
      );
      expect(
        StopCause.of(makeStatus(listenerConnected: false)),
        StopCause.stuck,
      );
    });
  });

  test('ringedLine: one shop by name, more as a count', () {
    expect(ringedLine([]), isNull);
    expect(ringedLine(['Testly']), 'Offers from Testly ring from now on');
    expect(ringedLine(['A', 'B']), 'Offers from 2 shops ring from now on');
  });

  group('checkPhase', () {
    CheckPhase phase({
      int? first = 0,
      required int days,
      int checkDays = 3,
      bool ready = false,
      int mattered = 0,
    }) => checkPhase(
      firstRecordedAt: first,
      now: days * 86400000,
      checkDays: checkDays,
      ready: ready,
      recentMattered: mattered,
    );
    test('watching until 7 days and 3 checks', () {
      expect(phase(days: 2), CheckPhase.watching);
      expect(phase(days: 8, checkDays: 2), CheckPhase.watching);
      expect(phase(first: null, days: 30), CheckPhase.watching);
    });
    test('then learning, until ready and nothing mattered', () {
      expect(phase(days: 8), CheckPhase.learning);
      expect(phase(days: 8, ready: true, mattered: 1), CheckPhase.learning);
      expect(phase(days: 8, ready: true), CheckPhase.ready);
    });

    test('its one line', () {
      String line(CheckPhase p, {int? first = 0, int days = 0, int n = 0}) {
        final s = FakeNotifSource().checkStatusValue
          ..firstRecordedAt = first
          ..checkDays = n;
        return phaseLine((phase: p, status: s, now: days * 86400000 + 1000));
      }

      expect(
        line(CheckPhase.watching),
        'Step 1 of 3, watching: day 1 of 7, 0 of 3 checks',
      );
      expect(
        line(CheckPhase.watching, first: null, days: 40),
        'Step 1 of 3, watching: day 1 of 7, 0 of 3 checks',
      );
      // Days over, checks not: it never says day 12 of 7.
      expect(
        line(CheckPhase.watching, days: 11, n: 2),
        'Step 1 of 3, watching: day 7 of 7, 2 of 3 checks',
      );
      expect(line(CheckPhase.learning), startsWith('Step 2 of 3'));
      expect(line(CheckPhase.ready), startsWith('Step 3 of 3'));
    });

    // The chip is the answer, one tap a row.
    test('work, personal, money mattered; interest and noise are fine', () {
      expect(checkAnswerFor('work'), 'mattered');
      expect(checkAnswerFor('personal'), 'mattered');
      expect(checkAnswerFor('money'), 'mattered');
      expect(checkAnswerFor('interest'), 'fine');
      expect(checkAnswerFor('noise'), 'fine');
    });
  });

  group('selfCheckReadiness', () {
    ({bool ready, String message}) of({
      int days = 5,
      int answered = 30,
      int mattered = 0,
      int shown = 0,
      int tapped = 0,
    }) => selfCheckReadiness(
      checkDays: days,
      answered: answered,
      mattered: mattered,
      shown: shown,
      tappedFast: tapped,
    );

    test('needs days, then answers', () {
      expect(of(days: 4).message, 'Needs 5 days of daily checks, has 4');
      expect(
        of(answered: 29).message,
        'Needs 30 answers in the daily checks, has 29',
      );
    });
    test('mattered under 5 % is ready, 5 % is not', () {
      expect(of(answered: 40, mattered: 1).ready, isTrue);
      expect(
        of(answered: 40, mattered: 2).message,
        '5 % of what you checked mattered; aim under 5 %',
      );
    });
    test('taps: none seen can’t block, 2 of 100 fine, 3 of 100 blocks', () {
      expect(of().ready, isTrue);
      expect(of(shown: 100, tapped: 2).ready, isTrue);
      expect(
        of(shown: 100, tapped: 3).message,
        'You opened 3 % of what $siftNotif would keep quiet within 10 minutes; '
        'aim under 3 %',
      );
    });
  });
}
