import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'derived_db.g.dart';

/// What processors found in a notification revision. Rebuildable:
/// delete the file and run again.
@TableIndex(name: 'results_revision', columns: {#revisionId})
@TableIndex(name: 'results_processor', columns: {#processor})
@DataClassName('DerivedRow')
class Results extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get revisionId => integer()();
  TextColumn get pkg => text()();

  /// The revision's first-seen time, millis.
  IntColumn get time => integer()();
  TextColumn get processor => text()();
  IntColumn get processorVersion => integer()();
  TextColumn get key => text()();
  TextColumn get value => text()();
  RealColumn get confidence => real().nullable()();
  IntColumn get createdAt => integer()();
}

/// How far each processor got, and with which version.
@DataClassName('CursorRow')
class Cursors extends Table {
  TextColumn get processor => text()();
  IntColumn get version => integer()();
  IntColumn get lastRevisionId => integer()();

  @override
  Set<Column<Object>> get primaryKey => {processor};
}

@DriftDatabase(tables: [Results, Cursors])
class DerivedDb extends _$DerivedDb {
  DerivedDb(super.e);

  /// `notif_derived`, in the app's private storage. Opens on first use.
  DerivedDb.onDevice() : super(driftDatabase(name: 'notif_derived'));

  @override
  int get schemaVersion => 1;

  /// Small "done" flags for the notification screens (a card dismissed). Kept
  /// as a `ui:` row in [cursors] so no schema change is needed; no processor is
  /// named that.
  Future<bool> hasFlag(String name) async =>
      (await (select(
        cursors,
      )..where((c) => c.processor.equals('ui:$name'))).getSingleOrNull()) !=
      null;

  Future<void> setFlag(String name) => into(cursors).insertOnConflictUpdate(
    CursorsCompanion.insert(
      processor: 'ui:$name',
      version: 1,
      lastRevisionId: 0,
    ),
  );

  Future<int> deleteResultsOfPkg(String pkg) =>
      (delete(results)..where((r) => r.pkg.equals(pkg))).go();

  Future<int> deleteResultsBefore(int time) =>
      (delete(results)..where((r) => r.time.isSmallerThanValue(time))).go();

  Future<int> deleteAllResults() => delete(results).go();

  /// Results of revisions with `from <= id <= to`.
  Future<List<DerivedRow>> resultsBetween(int from, int to) =>
      (select(results)
            ..where((r) => r.revisionId.isBetweenValues(from, to))
            ..orderBy([(r) => OrderingTerm.asc(r.id)]))
          .get();
}
