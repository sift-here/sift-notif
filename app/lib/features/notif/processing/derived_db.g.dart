// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'derived_db.dart';

// ignore_for_file: type=lint
class $ResultsTable extends Results with TableInfo<$ResultsTable, DerivedRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ResultsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _revisionIdMeta = const VerificationMeta(
    'revisionId',
  );
  @override
  late final GeneratedColumn<int> revisionId = GeneratedColumn<int>(
    'revision_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pkgMeta = const VerificationMeta('pkg');
  @override
  late final GeneratedColumn<String> pkg = GeneratedColumn<String>(
    'pkg',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _timeMeta = const VerificationMeta('time');
  @override
  late final GeneratedColumn<int> time = GeneratedColumn<int>(
    'time',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _processorMeta = const VerificationMeta(
    'processor',
  );
  @override
  late final GeneratedColumn<String> processor = GeneratedColumn<String>(
    'processor',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _processorVersionMeta = const VerificationMeta(
    'processorVersion',
  );
  @override
  late final GeneratedColumn<int> processorVersion = GeneratedColumn<int>(
    'processor_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _confidenceMeta = const VerificationMeta(
    'confidence',
  );
  @override
  late final GeneratedColumn<double> confidence = GeneratedColumn<double>(
    'confidence',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    revisionId,
    pkg,
    time,
    processor,
    processorVersion,
    key,
    value,
    confidence,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'results';
  @override
  VerificationContext validateIntegrity(
    Insertable<DerivedRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('revision_id')) {
      context.handle(
        _revisionIdMeta,
        revisionId.isAcceptableOrUnknown(data['revision_id']!, _revisionIdMeta),
      );
    } else if (isInserting) {
      context.missing(_revisionIdMeta);
    }
    if (data.containsKey('pkg')) {
      context.handle(
        _pkgMeta,
        pkg.isAcceptableOrUnknown(data['pkg']!, _pkgMeta),
      );
    } else if (isInserting) {
      context.missing(_pkgMeta);
    }
    if (data.containsKey('time')) {
      context.handle(
        _timeMeta,
        time.isAcceptableOrUnknown(data['time']!, _timeMeta),
      );
    } else if (isInserting) {
      context.missing(_timeMeta);
    }
    if (data.containsKey('processor')) {
      context.handle(
        _processorMeta,
        processor.isAcceptableOrUnknown(data['processor']!, _processorMeta),
      );
    } else if (isInserting) {
      context.missing(_processorMeta);
    }
    if (data.containsKey('processor_version')) {
      context.handle(
        _processorVersionMeta,
        processorVersion.isAcceptableOrUnknown(
          data['processor_version']!,
          _processorVersionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_processorVersionMeta);
    }
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    if (data.containsKey('confidence')) {
      context.handle(
        _confidenceMeta,
        confidence.isAcceptableOrUnknown(data['confidence']!, _confidenceMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  DerivedRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DerivedRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      revisionId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision_id'],
      )!,
      pkg: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}pkg'],
      )!,
      time: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}time'],
      )!,
      processor: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}processor'],
      )!,
      processorVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}processor_version'],
      )!,
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
      confidence: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}confidence'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $ResultsTable createAlias(String alias) {
    return $ResultsTable(attachedDatabase, alias);
  }
}

class DerivedRow extends DataClass implements Insertable<DerivedRow> {
  final int id;
  final int revisionId;
  final String pkg;

  /// The revision's first-seen time, millis.
  final int time;
  final String processor;
  final int processorVersion;
  final String key;
  final String value;
  final double? confidence;
  final int createdAt;
  const DerivedRow({
    required this.id,
    required this.revisionId,
    required this.pkg,
    required this.time,
    required this.processor,
    required this.processorVersion,
    required this.key,
    required this.value,
    this.confidence,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['revision_id'] = Variable<int>(revisionId);
    map['pkg'] = Variable<String>(pkg);
    map['time'] = Variable<int>(time);
    map['processor'] = Variable<String>(processor);
    map['processor_version'] = Variable<int>(processorVersion);
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    if (!nullToAbsent || confidence != null) {
      map['confidence'] = Variable<double>(confidence);
    }
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  ResultsCompanion toCompanion(bool nullToAbsent) {
    return ResultsCompanion(
      id: Value(id),
      revisionId: Value(revisionId),
      pkg: Value(pkg),
      time: Value(time),
      processor: Value(processor),
      processorVersion: Value(processorVersion),
      key: Value(key),
      value: Value(value),
      confidence: confidence == null && nullToAbsent
          ? const Value.absent()
          : Value(confidence),
      createdAt: Value(createdAt),
    );
  }

  factory DerivedRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DerivedRow(
      id: serializer.fromJson<int>(json['id']),
      revisionId: serializer.fromJson<int>(json['revisionId']),
      pkg: serializer.fromJson<String>(json['pkg']),
      time: serializer.fromJson<int>(json['time']),
      processor: serializer.fromJson<String>(json['processor']),
      processorVersion: serializer.fromJson<int>(json['processorVersion']),
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
      confidence: serializer.fromJson<double?>(json['confidence']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'revisionId': serializer.toJson<int>(revisionId),
      'pkg': serializer.toJson<String>(pkg),
      'time': serializer.toJson<int>(time),
      'processor': serializer.toJson<String>(processor),
      'processorVersion': serializer.toJson<int>(processorVersion),
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
      'confidence': serializer.toJson<double?>(confidence),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  DerivedRow copyWith({
    int? id,
    int? revisionId,
    String? pkg,
    int? time,
    String? processor,
    int? processorVersion,
    String? key,
    String? value,
    Value<double?> confidence = const Value.absent(),
    int? createdAt,
  }) => DerivedRow(
    id: id ?? this.id,
    revisionId: revisionId ?? this.revisionId,
    pkg: pkg ?? this.pkg,
    time: time ?? this.time,
    processor: processor ?? this.processor,
    processorVersion: processorVersion ?? this.processorVersion,
    key: key ?? this.key,
    value: value ?? this.value,
    confidence: confidence.present ? confidence.value : this.confidence,
    createdAt: createdAt ?? this.createdAt,
  );
  DerivedRow copyWithCompanion(ResultsCompanion data) {
    return DerivedRow(
      id: data.id.present ? data.id.value : this.id,
      revisionId: data.revisionId.present
          ? data.revisionId.value
          : this.revisionId,
      pkg: data.pkg.present ? data.pkg.value : this.pkg,
      time: data.time.present ? data.time.value : this.time,
      processor: data.processor.present ? data.processor.value : this.processor,
      processorVersion: data.processorVersion.present
          ? data.processorVersion.value
          : this.processorVersion,
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
      confidence: data.confidence.present
          ? data.confidence.value
          : this.confidence,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DerivedRow(')
          ..write('id: $id, ')
          ..write('revisionId: $revisionId, ')
          ..write('pkg: $pkg, ')
          ..write('time: $time, ')
          ..write('processor: $processor, ')
          ..write('processorVersion: $processorVersion, ')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('confidence: $confidence, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    revisionId,
    pkg,
    time,
    processor,
    processorVersion,
    key,
    value,
    confidence,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DerivedRow &&
          other.id == this.id &&
          other.revisionId == this.revisionId &&
          other.pkg == this.pkg &&
          other.time == this.time &&
          other.processor == this.processor &&
          other.processorVersion == this.processorVersion &&
          other.key == this.key &&
          other.value == this.value &&
          other.confidence == this.confidence &&
          other.createdAt == this.createdAt);
}

class ResultsCompanion extends UpdateCompanion<DerivedRow> {
  final Value<int> id;
  final Value<int> revisionId;
  final Value<String> pkg;
  final Value<int> time;
  final Value<String> processor;
  final Value<int> processorVersion;
  final Value<String> key;
  final Value<String> value;
  final Value<double?> confidence;
  final Value<int> createdAt;
  const ResultsCompanion({
    this.id = const Value.absent(),
    this.revisionId = const Value.absent(),
    this.pkg = const Value.absent(),
    this.time = const Value.absent(),
    this.processor = const Value.absent(),
    this.processorVersion = const Value.absent(),
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.confidence = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  ResultsCompanion.insert({
    this.id = const Value.absent(),
    required int revisionId,
    required String pkg,
    required int time,
    required String processor,
    required int processorVersion,
    required String key,
    required String value,
    this.confidence = const Value.absent(),
    required int createdAt,
  }) : revisionId = Value(revisionId),
       pkg = Value(pkg),
       time = Value(time),
       processor = Value(processor),
       processorVersion = Value(processorVersion),
       key = Value(key),
       value = Value(value),
       createdAt = Value(createdAt);
  static Insertable<DerivedRow> custom({
    Expression<int>? id,
    Expression<int>? revisionId,
    Expression<String>? pkg,
    Expression<int>? time,
    Expression<String>? processor,
    Expression<int>? processorVersion,
    Expression<String>? key,
    Expression<String>? value,
    Expression<double>? confidence,
    Expression<int>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (revisionId != null) 'revision_id': revisionId,
      if (pkg != null) 'pkg': pkg,
      if (time != null) 'time': time,
      if (processor != null) 'processor': processor,
      if (processorVersion != null) 'processor_version': processorVersion,
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (confidence != null) 'confidence': confidence,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  ResultsCompanion copyWith({
    Value<int>? id,
    Value<int>? revisionId,
    Value<String>? pkg,
    Value<int>? time,
    Value<String>? processor,
    Value<int>? processorVersion,
    Value<String>? key,
    Value<String>? value,
    Value<double?>? confidence,
    Value<int>? createdAt,
  }) {
    return ResultsCompanion(
      id: id ?? this.id,
      revisionId: revisionId ?? this.revisionId,
      pkg: pkg ?? this.pkg,
      time: time ?? this.time,
      processor: processor ?? this.processor,
      processorVersion: processorVersion ?? this.processorVersion,
      key: key ?? this.key,
      value: value ?? this.value,
      confidence: confidence ?? this.confidence,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (revisionId.present) {
      map['revision_id'] = Variable<int>(revisionId.value);
    }
    if (pkg.present) {
      map['pkg'] = Variable<String>(pkg.value);
    }
    if (time.present) {
      map['time'] = Variable<int>(time.value);
    }
    if (processor.present) {
      map['processor'] = Variable<String>(processor.value);
    }
    if (processorVersion.present) {
      map['processor_version'] = Variable<int>(processorVersion.value);
    }
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (confidence.present) {
      map['confidence'] = Variable<double>(confidence.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ResultsCompanion(')
          ..write('id: $id, ')
          ..write('revisionId: $revisionId, ')
          ..write('pkg: $pkg, ')
          ..write('time: $time, ')
          ..write('processor: $processor, ')
          ..write('processorVersion: $processorVersion, ')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('confidence: $confidence, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $CursorsTable extends Cursors with TableInfo<$CursorsTable, CursorRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CursorsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _processorMeta = const VerificationMeta(
    'processor',
  );
  @override
  late final GeneratedColumn<String> processor = GeneratedColumn<String>(
    'processor',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastRevisionIdMeta = const VerificationMeta(
    'lastRevisionId',
  );
  @override
  late final GeneratedColumn<int> lastRevisionId = GeneratedColumn<int>(
    'last_revision_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [processor, version, lastRevisionId];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'cursors';
  @override
  VerificationContext validateIntegrity(
    Insertable<CursorRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('processor')) {
      context.handle(
        _processorMeta,
        processor.isAcceptableOrUnknown(data['processor']!, _processorMeta),
      );
    } else if (isInserting) {
      context.missing(_processorMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    if (data.containsKey('last_revision_id')) {
      context.handle(
        _lastRevisionIdMeta,
        lastRevisionId.isAcceptableOrUnknown(
          data['last_revision_id']!,
          _lastRevisionIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lastRevisionIdMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {processor};
  @override
  CursorRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CursorRow(
      processor: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}processor'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      lastRevisionId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_revision_id'],
      )!,
    );
  }

  @override
  $CursorsTable createAlias(String alias) {
    return $CursorsTable(attachedDatabase, alias);
  }
}

class CursorRow extends DataClass implements Insertable<CursorRow> {
  final String processor;
  final int version;
  final int lastRevisionId;
  const CursorRow({
    required this.processor,
    required this.version,
    required this.lastRevisionId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['processor'] = Variable<String>(processor);
    map['version'] = Variable<int>(version);
    map['last_revision_id'] = Variable<int>(lastRevisionId);
    return map;
  }

  CursorsCompanion toCompanion(bool nullToAbsent) {
    return CursorsCompanion(
      processor: Value(processor),
      version: Value(version),
      lastRevisionId: Value(lastRevisionId),
    );
  }

  factory CursorRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CursorRow(
      processor: serializer.fromJson<String>(json['processor']),
      version: serializer.fromJson<int>(json['version']),
      lastRevisionId: serializer.fromJson<int>(json['lastRevisionId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'processor': serializer.toJson<String>(processor),
      'version': serializer.toJson<int>(version),
      'lastRevisionId': serializer.toJson<int>(lastRevisionId),
    };
  }

  CursorRow copyWith({String? processor, int? version, int? lastRevisionId}) =>
      CursorRow(
        processor: processor ?? this.processor,
        version: version ?? this.version,
        lastRevisionId: lastRevisionId ?? this.lastRevisionId,
      );
  CursorRow copyWithCompanion(CursorsCompanion data) {
    return CursorRow(
      processor: data.processor.present ? data.processor.value : this.processor,
      version: data.version.present ? data.version.value : this.version,
      lastRevisionId: data.lastRevisionId.present
          ? data.lastRevisionId.value
          : this.lastRevisionId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CursorRow(')
          ..write('processor: $processor, ')
          ..write('version: $version, ')
          ..write('lastRevisionId: $lastRevisionId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(processor, version, lastRevisionId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CursorRow &&
          other.processor == this.processor &&
          other.version == this.version &&
          other.lastRevisionId == this.lastRevisionId);
}

class CursorsCompanion extends UpdateCompanion<CursorRow> {
  final Value<String> processor;
  final Value<int> version;
  final Value<int> lastRevisionId;
  final Value<int> rowid;
  const CursorsCompanion({
    this.processor = const Value.absent(),
    this.version = const Value.absent(),
    this.lastRevisionId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CursorsCompanion.insert({
    required String processor,
    required int version,
    required int lastRevisionId,
    this.rowid = const Value.absent(),
  }) : processor = Value(processor),
       version = Value(version),
       lastRevisionId = Value(lastRevisionId);
  static Insertable<CursorRow> custom({
    Expression<String>? processor,
    Expression<int>? version,
    Expression<int>? lastRevisionId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (processor != null) 'processor': processor,
      if (version != null) 'version': version,
      if (lastRevisionId != null) 'last_revision_id': lastRevisionId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CursorsCompanion copyWith({
    Value<String>? processor,
    Value<int>? version,
    Value<int>? lastRevisionId,
    Value<int>? rowid,
  }) {
    return CursorsCompanion(
      processor: processor ?? this.processor,
      version: version ?? this.version,
      lastRevisionId: lastRevisionId ?? this.lastRevisionId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (processor.present) {
      map['processor'] = Variable<String>(processor.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (lastRevisionId.present) {
      map['last_revision_id'] = Variable<int>(lastRevisionId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CursorsCompanion(')
          ..write('processor: $processor, ')
          ..write('version: $version, ')
          ..write('lastRevisionId: $lastRevisionId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$DerivedDb extends GeneratedDatabase {
  _$DerivedDb(QueryExecutor e) : super(e);
  $DerivedDbManager get managers => $DerivedDbManager(this);
  late final $ResultsTable results = $ResultsTable(this);
  late final $CursorsTable cursors = $CursorsTable(this);
  late final Index resultsRevision = Index(
    'results_revision',
    'CREATE INDEX results_revision ON results (revision_id)',
  );
  late final Index resultsProcessor = Index(
    'results_processor',
    'CREATE INDEX results_processor ON results (processor)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    results,
    cursors,
    resultsRevision,
    resultsProcessor,
  ];
}

typedef $$ResultsTableCreateCompanionBuilder =
    ResultsCompanion Function({
      Value<int> id,
      required int revisionId,
      required String pkg,
      required int time,
      required String processor,
      required int processorVersion,
      required String key,
      required String value,
      Value<double?> confidence,
      required int createdAt,
    });
typedef $$ResultsTableUpdateCompanionBuilder =
    ResultsCompanion Function({
      Value<int> id,
      Value<int> revisionId,
      Value<String> pkg,
      Value<int> time,
      Value<String> processor,
      Value<int> processorVersion,
      Value<String> key,
      Value<String> value,
      Value<double?> confidence,
      Value<int> createdAt,
    });

class $$ResultsTableFilterComposer
    extends Composer<_$DerivedDb, $ResultsTable> {
  $$ResultsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revisionId => $composableBuilder(
    column: $table.revisionId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pkg => $composableBuilder(
    column: $table.pkg,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get time => $composableBuilder(
    column: $table.time,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get processor => $composableBuilder(
    column: $table.processor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get processorVersion => $composableBuilder(
    column: $table.processorVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ResultsTableOrderingComposer
    extends Composer<_$DerivedDb, $ResultsTable> {
  $$ResultsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revisionId => $composableBuilder(
    column: $table.revisionId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pkg => $composableBuilder(
    column: $table.pkg,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get time => $composableBuilder(
    column: $table.time,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get processor => $composableBuilder(
    column: $table.processor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get processorVersion => $composableBuilder(
    column: $table.processorVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ResultsTableAnnotationComposer
    extends Composer<_$DerivedDb, $ResultsTable> {
  $$ResultsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get revisionId => $composableBuilder(
    column: $table.revisionId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get pkg =>
      $composableBuilder(column: $table.pkg, builder: (column) => column);

  GeneratedColumn<int> get time =>
      $composableBuilder(column: $table.time, builder: (column) => column);

  GeneratedColumn<String> get processor =>
      $composableBuilder(column: $table.processor, builder: (column) => column);

  GeneratedColumn<int> get processorVersion => $composableBuilder(
    column: $table.processorVersion,
    builder: (column) => column,
  );

  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);

  GeneratedColumn<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$ResultsTableTableManager
    extends
        RootTableManager<
          _$DerivedDb,
          $ResultsTable,
          DerivedRow,
          $$ResultsTableFilterComposer,
          $$ResultsTableOrderingComposer,
          $$ResultsTableAnnotationComposer,
          $$ResultsTableCreateCompanionBuilder,
          $$ResultsTableUpdateCompanionBuilder,
          (DerivedRow, BaseReferences<_$DerivedDb, $ResultsTable, DerivedRow>),
          DerivedRow,
          PrefetchHooks Function()
        > {
  $$ResultsTableTableManager(_$DerivedDb db, $ResultsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ResultsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ResultsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ResultsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> revisionId = const Value.absent(),
                Value<String> pkg = const Value.absent(),
                Value<int> time = const Value.absent(),
                Value<String> processor = const Value.absent(),
                Value<int> processorVersion = const Value.absent(),
                Value<String> key = const Value.absent(),
                Value<String> value = const Value.absent(),
                Value<double?> confidence = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
              }) => ResultsCompanion(
                id: id,
                revisionId: revisionId,
                pkg: pkg,
                time: time,
                processor: processor,
                processorVersion: processorVersion,
                key: key,
                value: value,
                confidence: confidence,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int revisionId,
                required String pkg,
                required int time,
                required String processor,
                required int processorVersion,
                required String key,
                required String value,
                Value<double?> confidence = const Value.absent(),
                required int createdAt,
              }) => ResultsCompanion.insert(
                id: id,
                revisionId: revisionId,
                pkg: pkg,
                time: time,
                processor: processor,
                processorVersion: processorVersion,
                key: key,
                value: value,
                confidence: confidence,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ResultsTableProcessedTableManager =
    ProcessedTableManager<
      _$DerivedDb,
      $ResultsTable,
      DerivedRow,
      $$ResultsTableFilterComposer,
      $$ResultsTableOrderingComposer,
      $$ResultsTableAnnotationComposer,
      $$ResultsTableCreateCompanionBuilder,
      $$ResultsTableUpdateCompanionBuilder,
      (DerivedRow, BaseReferences<_$DerivedDb, $ResultsTable, DerivedRow>),
      DerivedRow,
      PrefetchHooks Function()
    >;
typedef $$CursorsTableCreateCompanionBuilder =
    CursorsCompanion Function({
      required String processor,
      required int version,
      required int lastRevisionId,
      Value<int> rowid,
    });
typedef $$CursorsTableUpdateCompanionBuilder =
    CursorsCompanion Function({
      Value<String> processor,
      Value<int> version,
      Value<int> lastRevisionId,
      Value<int> rowid,
    });

class $$CursorsTableFilterComposer
    extends Composer<_$DerivedDb, $CursorsTable> {
  $$CursorsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get processor => $composableBuilder(
    column: $table.processor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastRevisionId => $composableBuilder(
    column: $table.lastRevisionId,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CursorsTableOrderingComposer
    extends Composer<_$DerivedDb, $CursorsTable> {
  $$CursorsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get processor => $composableBuilder(
    column: $table.processor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastRevisionId => $composableBuilder(
    column: $table.lastRevisionId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CursorsTableAnnotationComposer
    extends Composer<_$DerivedDb, $CursorsTable> {
  $$CursorsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get processor =>
      $composableBuilder(column: $table.processor, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<int> get lastRevisionId => $composableBuilder(
    column: $table.lastRevisionId,
    builder: (column) => column,
  );
}

class $$CursorsTableTableManager
    extends
        RootTableManager<
          _$DerivedDb,
          $CursorsTable,
          CursorRow,
          $$CursorsTableFilterComposer,
          $$CursorsTableOrderingComposer,
          $$CursorsTableAnnotationComposer,
          $$CursorsTableCreateCompanionBuilder,
          $$CursorsTableUpdateCompanionBuilder,
          (CursorRow, BaseReferences<_$DerivedDb, $CursorsTable, CursorRow>),
          CursorRow,
          PrefetchHooks Function()
        > {
  $$CursorsTableTableManager(_$DerivedDb db, $CursorsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CursorsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CursorsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CursorsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> processor = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<int> lastRevisionId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CursorsCompanion(
                processor: processor,
                version: version,
                lastRevisionId: lastRevisionId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String processor,
                required int version,
                required int lastRevisionId,
                Value<int> rowid = const Value.absent(),
              }) => CursorsCompanion.insert(
                processor: processor,
                version: version,
                lastRevisionId: lastRevisionId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CursorsTableProcessedTableManager =
    ProcessedTableManager<
      _$DerivedDb,
      $CursorsTable,
      CursorRow,
      $$CursorsTableFilterComposer,
      $$CursorsTableOrderingComposer,
      $$CursorsTableAnnotationComposer,
      $$CursorsTableCreateCompanionBuilder,
      $$CursorsTableUpdateCompanionBuilder,
      (CursorRow, BaseReferences<_$DerivedDb, $CursorsTable, CursorRow>),
      CursorRow,
      PrefetchHooks Function()
    >;

class $DerivedDbManager {
  final _$DerivedDb _db;
  $DerivedDbManager(this._db);
  $$ResultsTableTableManager get results =>
      $$ResultsTableTableManager(_db, _db.results);
  $$CursorsTableTableManager get cursors =>
      $$CursorsTableTableManager(_db, _db.cursors);
}
