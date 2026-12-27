// Back up and Restore. Synthetic messages only.

import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sift_notif/core/notif/notif_api.g.dart' show NotifRestored;
import 'package:sift_notif/features/notif/data/notif_repository.dart';
import 'package:sift_notif/features/notif/processing/derived_db.dart';
import 'package:sift_notif/features/notif/ui/notif_settings_screen.dart';
import 'package:sift_notif/shell/backup.dart';

import 'support/notif_fakes.dart';

/// Android's file screens: what was asked, and what you chose.
class _Files implements BackupFiles {
  _Files(this.where);

  final String where;

  /// The name you gave it; null = you went back.
  String? savedAs = 'mine.zip';

  /// The file you chose; null = you went back.
  String? chosen;
  String? fails;
  final saved = <({String path, String name, String type})>[];
  int cleaned = 0;

  @override
  Future<String> dir() async => where;

  @override
  Future<String?> save(
    String path, {
    required String name,
    required String type,
  }) async {
    if (fails case final code?) throw PlatformException(code: code);
    saved.add((path: path, name: name, type: type));
    return savedAs;
  }

  @override
  Future<String?> pick() async {
    if (fails case final code?) throw PlatformException(code: code);
    return chosen;
  }

  @override
  Future<void> clean() async => cleaned++;
}

Future<void> _tapRow(WidgetTester tester, String key) async {
  final row = find.byKey(ValueKey(key));
  await tester.scrollUntilVisible(row, 200);
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
}

Finder _says(String part) => find.textContaining(part, findRichText: true);

void main() {
  group('Sift Notif', () {
    late DerivedDb db;
    late FakeNotifSource source;
    late _Files files;

    setUp(() {
      db = DerivedDb(NativeDatabase.memory());
      source = FakeNotifSource();
      files = _Files('/own');
    });
    tearDown(() => db.close());

    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: NotifSettingsScreen(
            repository: NotifRepository(source, db),
            files: files,
          ),
        ),
      );
      await tester.pumpAndSettle();
      source.calls.clear();
    }

    testWidgets('Back up saves the file and says what is in it', (
      tester,
    ) async {
      await open(tester);
      await _tapRow(tester, 'back-up-row');
      expect(files.saved.single.path, '/own/b.zip');
      expect(
        files.saved.single.name,
        matches(r'^sift-notif-backup-\d{4}-\d\d-\d\d\.zip$'),
      );
      expect(files.saved.single.type, 'application/zip');
      expect(find.text('Backed up'), findsOneWidget);
      expect(_says('1,234 notifications'), findsOneWidget);
      expect(_says('mine.zip'), findsOneWidget);
      expect(_says('not locked'), findsOneWidget);
      expect(source.calls, ['makeBackup', 'dropBackup']);
    });

    testWidgets('Going back from the file screen says nothing', (tester) async {
      files.savedAs = null;
      await open(tester);
      await _tapRow(tester, 'back-up-row');
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      await _tapRow(tester, 'restore-row');
      expect(find.byType(AlertDialog), findsNothing);
      expect(source.calls, ['makeBackup', 'dropBackup', 'dropBackup']);
    });

    testWidgets('Restore asks first; Cancel changes nothing', (tester) async {
      files.chosen = '/own/picked';
      await open(tester);
      await _tapRow(tester, 'restore-row');
      expect(find.text('Restore this backup?'), findsOneWidget);
      expect(_says('1,234 notifications'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(source.calls, ['readBackup /own/picked', 'dropBackup']);
    });

    testWidgets('Restore adds and says how many were here', (tester) async {
      files.chosen = '/own/picked';
      await open(tester);
      await _tapRow(tester, 'restore-row');
      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pumpAndSettle();
      expect(find.text('Restored'), findsOneWidget);
      expect(_says('Added 1,200 notifications.'), findsOneWidget);
      expect(_says('34 were here already.'), findsOneWidget);
      expect(_says('Its word model came along too'), findsOneWidget);
      expect(source.calls, contains('restoreBackup'));
    });

    testWidgets('A second time there is nothing new', (tester) async {
      files.chosen = '/own/picked';
      source.restoreResult = NotifRestored(added: 0, already: 1, words: false);
      await open(tester);
      await _tapRow(tester, 'restore-row');
      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pumpAndSettle();
      expect(
        _says('No new notifications. 1 was here already.'),
        findsOneWidget,
      );
      expect(_says('word model'), findsNothing);
    });

    for (final (code, words) in [
      ('not_backup', 'This file is not a Sift\u00A0Notif backup'),
      ('newer', 'This backup is from a newer Sift\u00A0Notif'),
      ('damaged', 'This backup is damaged or not complete'),
      ('no_room', 'Not enough space on the phone'),
      ('anything', 'Could not restore. Try again'),
    ]) {
      testWidgets('A file that can\'t be used says why: $code', (tester) async {
        files.chosen = '/own/picked';
        source.backupFails = code;
        await open(tester);
        await _tapRow(tester, 'restore-row');
        expect(_says(words), findsOneWidget);
        expect(find.byType(AlertDialog), findsNothing);
        expect(source.calls.last, 'dropBackup');
      });
    }

    testWidgets('A restore that fails says so, and can be tried again', (
      tester,
    ) async {
      files.chosen = '/own/picked';
      source.restoreFails = 'no_room';
      await open(tester);
      await _tapRow(tester, 'restore-row');
      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pumpAndSettle();
      expect(_says('Not enough space on the phone'), findsOneWidget);
      source.restoreFails = null;
      await _tapRow(tester, 'restore-row');
      expect(find.text('Restore this backup?'), findsOneWidget);
    });

    testWidgets('A notification opened meanwhile doesn\'t hide how it ended', (
      tester,
    ) async {
      final wait = Completer<void>();
      files.chosen = '/own/picked';
      source.restoreWaits = wait.future;
      await open(tester);
      await _tapRow(tester, 'restore-row');
      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Restoring…'), findsOneWidget);
      // What an open from a notification does first.
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .popUntil((r) => r.isFirst || BackupCard.isBusy(r));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Restoring…'), findsOneWidget);
      wait.complete();
      await tester.pumpAndSettle();
      expect(find.text('Restoring…'), findsNothing);
      expect(find.text('Restored'), findsOneWidget);
    });

    testWidgets('A phone without a file screen says so', (tester) async {
      files.fails = 'no_screen';
      await open(tester);
      await _tapRow(tester, 'back-up-row');
      expect(_says('no screen to choose files'), findsOneWidget);
    });
  });
}
