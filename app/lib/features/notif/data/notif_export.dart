import 'dart:convert';
import 'dart:io';

import '../processing/derived_db.dart';
import 'notif_source.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// Writes the whole record as JSON Lines: one line per revision with
/// every raw field, its chat lines and the derived results. Returns the file
/// and how many lines it holds.
Future<({String path, int lines})> exportRecord(
  NotifSource source,
  DerivedDb db, {
  DateTime? now,
}) async {
  final t = now ?? DateTime.now();
  final stamp =
      '${t.year}${_two(t.month)}${_two(t.day)}-'
      '${_two(t.hour)}${_two(t.minute)}${_two(t.second)}';
  final dir = await source.exportDir();
  await Directory(dir).create(recursive: true);
  final path = '$dir${Platform.pathSeparator}sift-notifications-$stamp.jsonl';
  final sink = File(path).openWrite(encoding: utf8);
  var lines = 0;
  try {
    var after = 0;
    while (true) {
      final page = await source.revisionsAfter(after, 500);
      if (page.isEmpty) break;
      var lo = page.first.id;
      var hi = page.first.id;
      for (final r in page) {
        if (r.id < lo) lo = r.id;
        if (r.id > hi) hi = r.id;
      }
      final byRevision = <int, List<Map<String, Object?>>>{};
      for (final d in await db.resultsBetween(lo, hi)) {
        (byRevision[d.revisionId] ??= []).add({
          'processor': d.processor,
          'version': d.processorVersion,
          'key': d.key,
          'value': d.value,
          'confidence': d.confidence,
        });
      }
      for (final r in page) {
        sink.writeln(jsonEncode(_line(r, byRevision[r.id] ?? const [])));
        lines++;
      }
      if (hi <= after) break;
      after = hi;
    }
  } finally {
    await sink.close();
  }
  return (path: path, lines: lines);
}

Map<String, Object?> _line(RawRevision r, List<Map<String, Object?>> results) {
  Object? extras = r.rawExtras;
  try {
    extras = jsonDecode(r.rawExtras);
  } on FormatException {
    // not JSON: keep the text as it came
  }
  return {
    'id': r.id,
    'notificationId': r.notificationId,
    'pkg': r.pkg,
    'label': r.label,
    'kind': r.kind,
    'decision': r.decision,
    'title': r.title,
    'text': r.text,
    'bigText': r.bigText,
    'subText': r.subText,
    'firstSeen': r.firstSeen,
    'lastSeen': r.lastSeen,
    'updateCount': r.updateCount,
    // The classifier's answer.
    'type': r.type,
    'decidedBy': r.decidedBy,
    'confidence': r.confidence,
    // What Sift Notif would do, and the context it saw.
    'would': r.would,
    'wouldWhy': r.wouldWhy,
    'ctx': r.ctx,
    // Where it came from and what happened (channel, chat, what happened, the app's priority).
    'channelId': r.channelId,
    'channelName': r.channelName,
    'category': r.category,
    'conversation': r.conversation,
    'isGroup': r.isGroup,
    'removedReason': r.removedReason,
    'removedAt': r.removedAt,
    'notifFirstSeen': r.notifFirstSeen,
    'notifLastSeen': r.notifLastSeen,
    'priority': r.priority,
    'androidCategory': r.androidCategory,
    // Your daily-check answer and tag.
    'checkAnswer': r.checkAnswer,
    'checkTag': r.checkTag,
    // The action buttons' titles.
    'actions': r.actions ?? const <String>[],
    // When the answer was given.
    'checkAt': r.checkAt,
    'rawExtras': extras,
    'lines': [
      for (final l in r.lines)
        {'sender': l.sender, 'time': l.time, 'text': l.text},
    ],
    'results': results,
  };
}
