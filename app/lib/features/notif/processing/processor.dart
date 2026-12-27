import 'package:drift/drift.dart';

import '../data/notif_source.dart';
import 'derived_db.dart';

/// One value a processor found: `key = value`, optionally how sure it is.
class DerivedValue {
  const DerivedValue(this.key, this.value, [this.confidence]);

  final String key;
  final String value;
  final double? confidence;

  @override
  bool operator ==(Object other) =>
      other is DerivedValue &&
      other.key == key &&
      other.value == value &&
      other.confidence == confidence;

  @override
  int get hashCode => Object.hash(key, value, confidence);

  @override
  String toString() => 'DerivedValue($key, $value, $confidence)';
}

/// A post-processing step over raw revisions. Pure: the same revision
/// and version always give the same values. Raise [version] when the logic
/// changes and old revisions are processed again.
abstract class NotifProcessor {
  String get name;
  int get version;
  List<DerivedValue> process(RawRevision r);
}

/// Feeds revisions to processors in batches, remembering how far each got.
class ProcessorRunner {
  ProcessorRunner(this.source, this.db, this.processors, {this.batch = 200});

  final NotifSource source;
  final DerivedDb db;
  final List<NotifProcessor> processors;
  final int batch;

  Future<void> run() async {
    for (final p in processors) {
      await _runOne(p);
    }
  }

  Future<void> _runOne(NotifProcessor p) async {
    final cursor = await (db.select(
      db.cursors,
    )..where((c) => c.processor.equals(p.name))).getSingleOrNull();
    var last = cursor?.lastRevisionId ?? 0;
    if (cursor == null || cursor.version != p.version) {
      // New or upgraded processor: its old results are stale, start over.
      await db.transaction(() async {
        await (db.delete(
          db.results,
        )..where((r) => r.processor.equals(p.name))).go();
        await db
            .into(db.cursors)
            .insertOnConflictUpdate(
              CursorsCompanion.insert(
                processor: p.name,
                version: p.version,
                lastRevisionId: 0,
              ),
            );
      });
      last = 0;
    }
    while (true) {
      final rows = await source.revisionsAfter(last, batch);
      if (rows.isEmpty) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      var newLast = last;
      for (final r in rows) {
        if (r.id > newLast) newLast = r.id;
      }
      await db.transaction(() async {
        await db.batch((b) {
          for (final r in rows) {
            for (final v in p.process(r)) {
              b.insert(
                db.results,
                ResultsCompanion.insert(
                  revisionId: r.id,
                  pkg: r.pkg,
                  time: r.firstSeen,
                  processor: p.name,
                  processorVersion: p.version,
                  key: v.key,
                  value: v.value,
                  confidence: Value(v.confidence),
                  createdAt: now,
                ),
              );
            }
          }
        });
        await db
            .into(db.cursors)
            .insertOnConflictUpdate(
              CursorsCompanion.insert(
                processor: p.name,
                version: p.version,
                lastRevisionId: newLast,
              ),
            );
      });
      if (newLast <= last) return; // a source that doesn't advance
      last = newLast;
    }
  }
}
