import 'dart:async';

import '../processing/basic_extract_processor.dart';
import '../processing/derived_db.dart';
import '../processing/processor.dart';
import 'notif_export.dart';
import 'notif_source.dart';

/// What the notification screens use: the source, plus the post-processing
/// that follows it and the derived rows that go with cleared ones.
class NotifRepository {
  NotifRepository(
    this.source,
    this.db, {
    List<NotifProcessor> processors = const [BasicExtractProcessor()],
  }) : runner = ProcessorRunner(source, db, processors);

  final NotifSource source;
  final DerivedDb db;
  final ProcessorRunner runner;

  StreamSubscription<void>? _sub;
  Future<void>? _current;
  bool _again = false;
  bool _clearing = false;
  bool _afterClear = false;

  /// Fires when the record changed (screens refresh on it).
  Stream<void> get changes => source.changes;

  /// Called when the module opens: processes what is new now and again on
  /// every change event after that.
  void open() {
    _sub ??= source.changes.listen((_) => runProcessors());
    runProcessors();
  }

  /// Never two runs at once; a request that arrives during a run makes one
  /// more run after it.
  Future<void> runProcessors() {
    final current = _current;
    if (_clearing) {
      // Don't keep a pass going while a clear waits for it; run once
      // afterwards.
      _afterClear = true;
      return current ?? Future.value();
    }
    if (current != null) {
      _again = true;
      return current;
    }
    return _current = _loop();
  }

  Future<void> _loop() async {
    try {
      do {
        _again = false;
        try {
          await runner.run();
        } catch (_) {
          // Processing is a nice-to-have: a failed run must not break screens.
        }
      } while (_again);
    } finally {
      _current = null;
    }
  }

  /// Clears the record and the derived rows that belong to it.
  ///
  /// Waits for a running processor pass and keeps new ones out until done, so
  /// a batch read before the clear can't put results back afterwards.
  Future<int> clear({String? pkg, int? beforeTime}) async {
    _clearing = true;
    try {
      final running = _current;
      if (running != null) await running;
      final removed = await source.clear(pkg, beforeTime);
      if (pkg != null) {
        await db.deleteResultsOfPkg(pkg);
      } else if (beforeTime != null) {
        await db.deleteResultsBefore(beforeTime);
      } else {
        await db.deleteAllResults();
      }
      return removed;
    } finally {
      _clearing = false;
      if (_afterClear) {
        _afterClear = false;
        unawaited(runProcessors());
      }
    }
  }

  Future<({String path, int lines})> export() => exportRecord(source, db);

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
  }
}
