// What the README and PRIVACY.md promise, and the app's own name.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml');

  test('no INTERNET permission: notifications can’t leave the phone', () {
    final text = manifest.readAsStringSync();
    expect(text, contains('android.permission.POST_NOTIFICATIONS'));
    expect(text, isNot(contains('"android.permission.INTERNET"')));
  });

  test('exactly the permissions PRIVACY.md explains', () {
    final asked = RegExp(r'<uses-permission android:name="([\w.]+)"')
        .allMatches(manifest.readAsStringSync())
        .map((m) => m[1]!.replaceFirst('android.permission.', ''))
        .toSet();
    final explained = RegExp(r'^\| `(\w+)`', multiLine: true)
        .allMatches(File('../PRIVACY.md').readAsStringSync())
        .map((m) => m[1]!)
        .toSet();
    expect(asked, isNotEmpty);
    expect(explained, asked);
  });

  test('the saved notifications stay out of cloud backup', () {
    expect(
      manifest.readAsStringSync(),
      contains('android:allowBackup="false"'),
    );
  });

  test('only Android itself may bind the listener', () {
    final text = manifest.readAsStringSync();
    final start = text.indexOf('.notif.NotifListener');
    expect(start, greaterThan(0));
    final entry = text.substring(start, text.indexOf('>', start));
    expect(
      entry,
      contains('android.permission.BIND_NOTIFICATION_LISTENER_SERVICE'),
    );
    // The row to look for on the phone's Notification access page.
    expect(entry, contains('android:label="Sift Notif"'));
  });

  // "Sift SMS" is another app, so "Sift" alone would leave people guessing. In
  // Dart the name comes from `siftNotif` (ui/app_name.dart), whose no-break
  // space keeps it on one line, so a plain "Sift Notif" is flagged too.
  test('the app calls itself Sift Notif, never Sift alone', () {
    final found = <String>[];
    void look(String dir, String end, RegExp wrong) {
      for (final f in Directory(dir).listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith(end) || f.path.contains('.g.')) {
          continue;
        }
        for (final line in f.readAsLinesSync()) {
          if (RegExp(r'^\s*(//|\*|/\*|import |export )').hasMatch(line)) {
            continue;
          }
          final code = line.replaceFirst(RegExp(r'\s//\s.*$'), '');
          if (RegExp('[\'"].*${wrong.pattern}').hasMatch(code)) {
            found.add('${f.path}: ${line.trim()}');
          }
        }
      }
    }

    look('lib/features', '.dart', RegExp(r'\bSift\b(?!\\u00A0Notif)'));
    look('lib/shell', '.dart', RegExp(r'\bSift\b(?!( |\\u00A0)Notif)'));
    look('android/app/src/main/kotlin', '.kt', RegExp(r'\bSift\b(?! Notif)'));
    expect(found, isEmpty);
  });
}
