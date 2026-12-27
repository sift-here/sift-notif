// Share in the "Record exported" dialog hands the file to the share
// sheet; Close shares nothing. Fake data only.
import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sift_notif/features/notif/data/notif_repository.dart';
import 'package:sift_notif/features/notif/processing/derived_db.dart';
import 'package:sift_notif/features/notif/ui/notif_settings_screen.dart';
import 'package:sift_notif/shell/look/parts.dart';

import 'support/notif_fakes.dart';

const _path = '/data/sift/files/sift-notifications-20261207-101500.jsonl';

/// Exports without touching the disk.
class _ExportRepo extends NotifRepository {
  _ExportRepo(super.source, super.db);

  @override
  Future<({String path, int lines})> export() async =>
      (path: _path, lines: 1234);
}

/// Export can be tapped.
bool _exportOn(WidgetTester tester) =>
    tester.widget<SetRow>(find.byKey(const ValueKey('export-row'))).onTap !=
    null;

void main() {
  late DerivedDb db;
  setUp(() => db = DerivedDb(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> openDialog(
    WidgetTester tester,
    Future<void> Function(String) share,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: NotifSettingsScreen(
          repository: _ExportRepo(FakeNotifSource(), db),
          share: share,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Export record'), 200);
    await tester.ensureVisible(find.text('Export record'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export record'));
    await tester.pumpAndSettle();
    expect(find.text('Record exported'), findsOneWidget);
    expect(
      find.text(
        '1,234 notifications, codes and bank messages too, saved to\n$_path',
      ),
      findsOneWidget,
    );
  }

  testWidgets('Share hands the exported file to the share sheet', (
    tester,
  ) async {
    final shared = <String>[];
    await openDialog(tester, (p) async => shared.add(p));
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(shared, [_path]);
    expect(find.text('Record exported'), findsNothing);
  });

  testWidgets('Close shares nothing', (tester) async {
    final shared = <String>[];
    await openDialog(tester, (p) async => shared.add(p));
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(shared, isEmpty);
    expect(find.text('Record exported'), findsNothing);
  });

  testWidgets('a share that fails says so and the screen stays usable', (
    tester,
  ) async {
    await openDialog(tester, (_) async => throw Exception('no sheet'));
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(find.text('Could not open sharing'), findsOneWidget);
    expect(_exportOn(tester), isTrue);
  });

  testWidgets('Export stays greyed while the sheet is open, then comes back', (
    tester,
  ) async {
    final sheet = Completer<void>();
    await openDialog(tester, (_) => sheet.future);
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(_exportOn(tester), isFalse);
    sheet.complete();
    await tester.pumpAndSettle();
    expect(_exportOn(tester), isTrue);
  });

  // The real share call: exactly the exported file, as JSON, nothing else.
  testWidgets('shareRecord sends the file to Android\'s share sheet', (
    tester,
  ) async {
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call);
      return 'dev.fluttercommunity.plus/share/unavailable';
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await shareRecord(_path);
    expect(calls, hasLength(1));
    expect(calls.single.method, 'share');
    final args = Map<String, Object?>.from(calls.single.arguments as Map);
    expect(args['paths'], [_path]);
    expect(args['mimeTypes'], ['application/json']);
    expect(args.containsKey('text'), isFalse);
    expect(args.containsKey('title'), isFalse);
  });
}
