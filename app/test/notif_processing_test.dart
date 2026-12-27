import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sift_notif/features/notif/data/notif_export.dart';
import 'package:sift_notif/features/notif/data/notif_repository.dart';
import 'package:sift_notif/features/notif/data/notif_source.dart';
import 'package:sift_notif/features/notif/processing/basic_extract_processor.dart';
import 'package:sift_notif/features/notif/processing/derived_db.dart';
import 'package:sift_notif/features/notif/processing/processor.dart';

import 'support/notif_fakes.dart';

/// Records which revisions it was given.
class CountingProcessor implements NotifProcessor {
  CountingProcessor(this.version);

  @override
  final int version;
  final seen = <int>[];

  @override
  String get name => 'counting';

  @override
  List<DerivedValue> process(RawRevision r) {
    seen.add(r.id);
    return [DerivedValue('seen', '${r.id}', 0.5)];
  }
}

Future<List<String>> rows(DerivedDb db) async {
  final all = await db.select(db.results).get();
  all.sort((a, b) => a.revisionId.compareTo(b.revisionId));
  return [for (final r in all) '${r.revisionId}|${r.key}|${r.value}'];
}

void main() {
  late DerivedDb db;

  setUp(() => db = DerivedDb(NativeDatabase.memory()));
  tearDown(() => db.close());

  group('ProcessorRunner', () {
    test('resumes from its cursor and skips done rows', () async {
      final source = FakeNotifSource(
        revisions: [for (var i = 1; i <= 5; i++) rev(i)],
      );
      final p = CountingProcessor(1);
      final runner = ProcessorRunner(source, db, [p], batch: 2);
      await runner.run();
      expect(p.seen, [1, 2, 3, 4, 5]);
      p.seen.clear();
      source.revisions.addAll([rev(6), rev(7)]);
      await runner.run();
      expect(p.seen, [6, 7]);
      await runner.run();
      expect(p.seen, [6, 7]);
      final cursor = await db.select(db.cursors).getSingle();
      expect(cursor.lastRevisionId, 7);
    });

    test('a higher version processes everything again', () async {
      final source = FakeNotifSource(
        revisions: [for (var i = 1; i <= 3; i++) rev(i)],
      );
      await ProcessorRunner(source, db, [CountingProcessor(1)]).run();
      final v2 = CountingProcessor(2);
      await ProcessorRunner(source, db, [v2]).run();
      expect(v2.seen, [1, 2, 3]);
      final all = await db.select(db.results).get();
      expect(all.length, 3); // old results replaced, not added to
      expect(all.every((r) => r.processorVersion == 2), isTrue);
    });

    test('a rebuilt derived database gives the same rows', () async {
      final source = FakeNotifSource(
        revisions: [
          rev(1, text: 'Paid Rs 499 at https://example.com/pay'),
          rev(2, title: 'Mail', text: 'From help@example.com'),
          rev(3, text: '482913 is your OTP for sign in'),
        ],
      );
      const processors = [BasicExtractProcessor()];
      await ProcessorRunner(source, db, processors).run();
      final first = await rows(db);
      expect(first, isNotEmpty);

      final fresh = DerivedDb(NativeDatabase.memory());
      addTearDown(fresh.close);
      await ProcessorRunner(source, fresh, processors).run();
      expect(await rows(fresh), first);
    });
  });

  group('NotifRepository', () {
    test(
      'never runs twice at once; a change during a run runs once more',
      () async {
        final source = FakeNotifSource();
        final repo = NotifRepository(source, db);
        source.gate = Completer<void>();
        final first = repo.runProcessors();
        await Future<void>.delayed(Duration.zero);
        final second = repo.runProcessors();
        final third = repo.runProcessors();
        expect(source.revisionCalls, 1);
        final gate = source.gate!;
        source.gate = null;
        gate.complete();
        await Future.wait([first, second, third]);
        // the run that was going, plus exactly one more for the later requests
        expect(source.revisionCalls, 2);
      },
    );

    test('open runs now and again on each change', () async {
      final source = FakeNotifSource(revisions: [rev(1, text: 'Rs 10 paid')]);
      final repo = NotifRepository(source, db);
      repo.open();
      await repo.runProcessors();
      expect(await rows(db), isNotEmpty);
      source.revisions.add(rev(2, text: 'Rs 20 paid'));
      source.change();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await repo.runProcessors();
      expect((await rows(db)).any((r) => r.startsWith('2|')), isTrue);
      await repo.dispose();
    });

    test('clear removes derived rows by app, by time, or all', () async {
      final source = FakeNotifSource(
        revisions: [
          rev(1, pkg: 'a', text: 'Rs 1 paid', firstSeen: 1000),
          rev(2, pkg: 'b', text: 'Rs 2 paid', firstSeen: 2000),
          rev(3, pkg: 'b', text: 'Rs 3 paid', firstSeen: 3000),
        ],
      );
      final repo = NotifRepository(source, db);
      await repo.runProcessors();
      Future<Set<String>> pkgs() async => {
        for (final r in await db.select(db.results).get()) r.pkg,
      };
      expect(await pkgs(), {'a', 'b'});

      await repo.clear(pkg: 'a');
      expect(source.cleared.last, ('a', null));
      expect(await pkgs(), {'b'});

      // rev 2 first seen at 2002, rev 3 at 3003: cut at 3000
      await repo.clear(beforeTime: 3000);
      expect(source.cleared.last, (null, 3000));
      final left = await db.select(db.results).get();
      expect(left.map((r) => r.revisionId).toSet(), {3});

      await repo.clear();
      expect(source.cleared.last, (null, null));
      expect(await db.select(db.results).get(), isEmpty);
    });
  });

  group('BasicExtractProcessor', () {
    const p = BasicExtractProcessor();
    Map<String, List<String>> run(RawRevision r) {
      final out = <String, List<String>>{};
      for (final v in p.process(r)) {
        (out[v.key] ??= []).add(v.value);
      }
      return out;
    }

    test('finds links, e-mails and phone numbers', () {
      final out = run(
        rev(
          1,
          title: 'Delivery update',
          text:
              'Track at https://example.com/t/123 or write to '
              'help@example.com or call 9876543210',
        ),
      );
      expect(out['url'], ['https://example.com/t/123']);
      expect(out['email'], ['help@example.com']);
      expect(out['phone'], ['9876543210']);
    });

    test('finds amounts with their currency', () {
      final out = run(
        rev(
          1,
          text:
              'Paid ₹1,299.50 to Shop. Also Rs. 499 and INR 250 '
              'and \$12.99 and 40 USD.',
        ),
      );
      expect(out['amount'], ['1299.50', '499', '250', '12.99', '40']);
      expect(out['amount_currency'], [
        'INR 1299.50',
        'INR 499',
        'INR 250',
        'USD 12.99',
        'USD 40',
      ]);
    });

    test('takes an OTP only when it is stated as one', () {
      expect(run(rev(1, text: '482913 is your OTP for sign in'))['otp'], [
        '482913',
      ]);
      expect(
        run(
          rev(1, text: 'Avl Bal Rs 45000 in A/c. Never share OTP with anyone.'),
        ).containsKey('otp'),
        isFalse,
      );
    });

    test('lists each value once per revision', () {
      final out = run(
        rev(
          1,
          text: 'See https://example.com/a now',
          bigText:
              'See https://example.com/a now, and again '
              'https://example.com/a',
          lines: [
            NotifChatLine(
              sender: 'Sam',
              time: 1,
              text: 'https://example.com/a',
            ),
          ],
        ),
      );
      expect(out['url'], ['https://example.com/a']);
    });

    test('reads chat lines too', () {
      final out = run(
        rev(
          1,
          lines: [
            NotifChatLine(sender: 'Sam', time: 1, text: 'mail me at a@b.com'),
          ],
        ),
      );
      expect(out['email'], ['a@b.com']);
    });
  });

  group('exportRecord', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('sift_export_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('writes one line per revision with extras and results', () async {
      final source = FakeNotifSource(
        exportPath: dir.path,
        revisions: [
          rev(
            1,
            text: 'Paid Rs 499',
            rawExtras: '{"android.title":"Hi","n":1}',
            lines: [NotifChatLine(sender: 'Sam', time: 5, text: 'hello')],
            actions: ['Shop now', 'Mute'],
          ),
          rev(2, text: 'plain', rawExtras: 'not json'),
        ],
      );
      await ProcessorRunner(source, db, const [BasicExtractProcessor()]).run();
      final r = await exportRecord(
        source,
        db,
        now: DateTime(2026, 11, 22, 9, 5, 7),
      );
      expect(r.lines, 2);
      expect(r.path, endsWith('sift-notifications-20261122-090507.jsonl'));
      final lines = File(r.path).readAsLinesSync();
      expect(lines.length, 2);
      final a = jsonDecode(lines[0]) as Map<String, dynamic>;
      expect(a['id'], 1);
      expect(a['rawExtras'], {'android.title': 'Hi', 'n': 1});
      expect((a['lines'] as List).single['text'], 'hello');
      // The buttons' titles.
      expect(a['actions'], ['Shop now', 'Mute']);
      final results = (a['results'] as List).cast<Map<String, dynamic>>();
      expect(
        results.any((x) => x['key'] == 'amount' && x['value'] == '499'),
        isTrue,
      );
      expect(results.first['processor'], 'basic_extract');
      expect(results.first['version'], 1);
      final b = jsonDecode(lines[1]) as Map<String, dynamic>;
      expect(b['rawExtras'], 'not json');
      expect(b['results'], isEmpty);
      expect(b['actions'], isEmpty);
    });

    test('when you answered the check is in the line', () async {
      final source = FakeNotifSource(
        exportPath: dir.path,
        revisions: [
          RawRevision(
            id: 1,
            notificationId: 9,
            pkg: 'in.shop',
            label: 'Shop',
            kind: 'normal',
            decision: 'allowed',
            title: 'Sale',
            text: 'made up',
            bigText: '',
            subText: '',
            firstSeen: 1,
            lastSeen: 1,
            updateCount: 1,
            rawExtras: '{}',
            lines: const [],
            checkAnswer: 'fine',
            checkTag: 'noise',
            checkAt: 1765290000000,
          ),
          rev(2),
        ],
      );
      final r = await exportRecord(
        source,
        db,
        now: DateTime(2026, 12, 9, 21, 5, 7),
      );
      final a = jsonDecode(File(r.path).readAsLinesSync()[0]) as Map;
      expect(a['checkAt'], 1765290000000);
    });

    test('pages through more than 500 revisions', () async {
      final source = FakeNotifSource(
        exportPath: dir.path,
        revisions: [for (var i = 1; i <= 520; i++) rev(i)],
      );
      final r = await exportRecord(source, db);
      expect(r.lines, 520);
      expect(File(r.path).readAsLinesSync().length, 520);
    });
  });
}
