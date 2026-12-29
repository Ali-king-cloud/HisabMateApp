import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

import 'shared_query.dart';

/// Identity of one confirmed user operation, distinct from its duplicate hint.
class WriteIdentity {
  WriteIdentity(this.fingerprint, {this.allowDuplicate = false})
    : id = List.generate(
        16,
        (_) => Random.secure().nextInt(256),
      ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  final String id;
  final String fingerprint;
  bool allowDuplicate;
}

class PossibleDuplicate extends StateError {
  PossibleDuplicate()
    : super('Possible duplicate. Review your recent entries.');
}

class PendingWrite {
  const PendingWrite({
    required this.id,
    required this.uid,
    required this.entity,
    required this.documentId,
    required this.payload,
    required this.createdAt,
    this.failure,
    this.attempts = 0,
    this.nextAttemptAt,
  });

  final String id;
  final String uid;
  final String entity;
  final String documentId;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final String? failure;
  final int attempts;
  final DateTime? nextAttemptAt;
}

/// Queued payloads are immutable for an operation ID. Retry counters and
/// timestamps affect queue management, but do not change financial rows.
bool samePendingRows(List<PendingWrite> a, List<PendingWrite> b) =>
    a.length == b.length &&
    a.indexed.every((entry) {
      final (i, row) = entry;
      return row.id == b[i].id &&
          row.uid == b[i].uid &&
          row.failure == b[i].failure;
    });

class DatabaseHelper {
  static Database? _database;
  static final DatabaseHelper instance = DatabaseHelper._();
  static final StreamController<void> _pendingChanges =
      StreamController<void>.broadcast();
  static const Set<String> _tables = <String>{
    'contacts',
    'debts',
    'repayments',
    'borrowed_items',
    'groups',
    'group_members',
    'expenses',
    'settlements',
    'activities',
    'notifications',
  };

  DatabaseHelper._();

  /// Only app-owned table definitions. No user text enters a SQL statement.
  Future<List<String>> describeTables() async {
    final db = await database;
    final result = <String>[];
    for (final table in {
      ..._tables,
      'smart_aliases',
      'assistant_settings',
      'pending_writes',
      'operation_receipts',
    }) {
      final columns = await db.rawQuery('PRAGMA table_info($table)');
      if (columns.isEmpty) continue;
      final fields = columns.map((c) => "${c['name']} ${c['type']}");
      result.add('$table (${fields.join(', ')})');
    }
    return result;
  }

  void _validateTable(String table) {
    if (!_tables.contains(table)) {
      throw ArgumentError.value(table, 'table', 'Unknown cache table');
    }
  }

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final String path = join(await getDatabasesPath(), 'hisabmate.db');
    return await openDatabase(
      path,
      version: 5,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: _onCreate,
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) await _createOutbox(db);
        if (oldVersion < 3) await _createVocabulary(db);
        if (oldVersion < 4) await _upgradeOutbox(db);
        if (oldVersion < 5) await _createAssistantSettings(db);
      },
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE contacts (
        id TEXT PRIMARY KEY,
        uid TEXT NOT NULL,
        name TEXT NOT NULL,
        name_lower TEXT NOT NULL,
        phone TEXT,
        email TEXT,
        linked_uid TEXT,
        net_balance REAL NOT NULL DEFAULT 0,
        active_debt_count INTEGER NOT NULL DEFAULT 0,
        active_items_count INTEGER NOT NULL DEFAULT 0,
        created_at TEXT,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE debts (
        id TEXT PRIMARY KEY,
        uid TEXT NOT NULL,
        direction TEXT NOT NULL,
        contact_id TEXT,
        person_name TEXT NOT NULL,
        title TEXT,
        total_amount REAL NOT NULL,
        paid_amount REAL NOT NULL DEFAULT 0,
        remaining_amount REAL NOT NULL,
        currency TEXT NOT NULL DEFAULT 'PKR',
        status TEXT NOT NULL DEFAULT 'pending',
        issued_date TEXT,
        due_date TEXT,
        reminder_enabled INTEGER NOT NULL DEFAULT 0,
        notes TEXT,
        created_at TEXT,
        updated_at TEXT,
        settled_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE repayments (
        id TEXT PRIMARY KEY,
        uid TEXT NOT NULL,
        debt_id TEXT NOT NULL,
        amount REAL NOT NULL,
        payment_method TEXT NOT NULL,
        note TEXT,
        paid_at TEXT,
        created_at TEXT,
        FOREIGN KEY (debt_id) REFERENCES debts(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE borrowed_items (
        id TEXT PRIMARY KEY,
        uid TEXT NOT NULL,
        item_name TEXT NOT NULL,
        category TEXT,
        direction TEXT NOT NULL,
        contact_id TEXT,
        person_name TEXT NOT NULL,
        quantity INTEGER NOT NULL DEFAULT 1,
        condition_notes TEXT,
        photo_url TEXT,
        borrowed_date TEXT,
        expected_return_date TEXT,
        returned_date TEXT,
        status TEXT NOT NULL DEFAULT 'active',
        reminder_enabled INTEGER NOT NULL DEFAULT 0,
        reminder_at TEXT,
        created_at TEXT,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE groups (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        description TEXT,
        currency TEXT NOT NULL DEFAULT 'PKR',
        created_by_uid TEXT NOT NULL,
        member_count INTEGER NOT NULL DEFAULT 0,
        total_expenses_amount REAL NOT NULL DEFAULT 0,
        expenses_count INTEGER NOT NULL DEFAULT 0,
        member_uids TEXT NOT NULL,
        created_at TEXT,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE group_members (
        id TEXT PRIMARY KEY,
        group_id TEXT NOT NULL,
        name TEXT NOT NULL,
        name_lower TEXT NOT NULL,
        linked_uid TEXT,
        contact_id TEXT,
        total_paid REAL NOT NULL DEFAULT 0,
        total_owed_share REAL NOT NULL DEFAULT 0,
        net_balance REAL NOT NULL DEFAULT 0,
        added_at TEXT,
        FOREIGN KEY (group_id) REFERENCES groups(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE expenses (
        id TEXT PRIMARY KEY,
        group_id TEXT NOT NULL,
        title TEXT NOT NULL,
        amount REAL NOT NULL,
        currency TEXT NOT NULL DEFAULT 'PKR',
        category TEXT,
        payer_member_id TEXT,
        payer_name TEXT,
        split_type TEXT NOT NULL,
        participants TEXT,
        participant_member_ids TEXT,
        date TEXT,
        notes TEXT,
        receipt_image_url TEXT,
        status TEXT NOT NULL DEFAULT 'pending',
        created_by_uid TEXT,
        created_at TEXT,
        updated_at TEXT,
        FOREIGN KEY (group_id) REFERENCES groups(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE settlements (
        id TEXT PRIMARY KEY,
        group_id TEXT NOT NULL,
        from_member_id TEXT NOT NULL,
        from_name TEXT,
        to_member_id TEXT NOT NULL,
        to_name TEXT,
        amount REAL NOT NULL,
        payment_method TEXT,
        note TEXT,
        settled_at TEXT,
        recorded_by_uid TEXT,
        FOREIGN KEY (group_id) REFERENCES groups(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE activities (
        id TEXT PRIMARY KEY,
        uid TEXT NOT NULL,
        type TEXT NOT NULL,
        title TEXT NOT NULL,
        subtitle TEXT,
        amount REAL,
        currency TEXT NOT NULL DEFAULT 'PKR',
        status TEXT,
        reference_path TEXT,
        created_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE notifications (
        id TEXT PRIMARY KEY,
        uid TEXT NOT NULL,
        type TEXT NOT NULL,
        title TEXT NOT NULL,
        body TEXT,
        related_type TEXT,
        related_id TEXT,
        is_read INTEGER NOT NULL DEFAULT 0,
        scheduled_for TEXT,
        created_at TEXT
      )
    ''');

    await db.execute('CREATE INDEX idx_debts_uid_status ON debts(uid, status)');
    await db.execute(
      'CREATE INDEX idx_items_uid_status ON borrowed_items(uid, status)',
    );
    await db.execute(
      'CREATE INDEX idx_notifications_uid_read ON notifications(uid, is_read)',
    );
    await _createOutbox(db);
    await _createVocabulary(db);
    await _upgradeOutbox(db);
    await _createAssistantSettings(db);
  }

  Future<void> _createAssistantSettings(Database db) => db.execute(
    'CREATE TABLE assistant_settings(uid TEXT PRIMARY KEY, chat TEXT NOT NULL, voice TEXT NOT NULL, reports INTEGER NOT NULL, device INTEGER NOT NULL, language TEXT NOT NULL)',
  );

  Future<Map<String, Object?>?> assistantSettings(String uid) async {
    final rows = await (await database).query(
      'assistant_settings',
      where: 'uid = ?',
      whereArgs: [uid],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> saveAssistantSettings(
    String uid, {
    required String chat,
    required String voice,
    required bool reports,
    required bool device,
    required String language,
  }) async {
    await (await database).insert('assistant_settings', {
      'uid': uid,
      'chat': chat,
      'voice': voice,
      'reports': reports ? 1 : 0,
      'device': device ? 1 : 0,
      'language': language,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> _createVocabulary(Database db) => db.execute(
    'CREATE TABLE smart_aliases(uid TEXT NOT NULL, alias TEXT NOT NULL, name TEXT NOT NULL, PRIMARY KEY(uid,alias))',
  );

  Future<Map<String, String>> aliases(String uid) async {
    final rows = await (await database).query(
      'smart_aliases',
      where: 'uid = ?',
      whereArgs: [uid],
    );
    return {
      for (final row in rows) row['alias'] as String: row['name'] as String,
    };
  }

  Future<void> rememberAlias(String uid, String alias, String? name) async {
    final db = await database;
    if (name == null) {
      await db.delete(
        'smart_aliases',
        where: 'uid = ? AND alias = ?',
        whereArgs: [uid, alias],
      );
    } else {
      await db.insert('smart_aliases', {
        'uid': uid,
        'alias': alias,
        'name': name,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Future<void> _createOutbox(Database db) {
    return db
        .execute('''
      CREATE TABLE pending_writes (
        id TEXT PRIMARY KEY,
        uid TEXT NOT NULL,
        entity TEXT NOT NULL,
        document_id TEXT NOT NULL,
        payload TEXT NOT NULL,
        created_at TEXT NOT NULL,
        attempts INTEGER NOT NULL DEFAULT 0,
        last_error TEXT
      )
    ''')
        .then(
          (_) => db.execute(
            'CREATE INDEX idx_pending_writes_user ON pending_writes(uid, created_at)',
          ),
        );
  }

  Future<void> _upgradeOutbox(Database db) async {
    await db.execute(
      'ALTER TABLE pending_writes ADD COLUMN next_attempt_at TEXT',
    );
    await db.execute(
      'CREATE TABLE operation_receipts('
      'uid TEXT NOT NULL, operation_id TEXT NOT NULL, fingerprint TEXT NOT NULL, '
      'entity TEXT NOT NULL, document_id TEXT NOT NULL, created_at TEXT NOT NULL, '
      'PRIMARY KEY(uid, operation_id))',
    );
    await db.execute(
      'CREATE INDEX idx_receipt_fingerprint '
      'ON operation_receipts(uid, fingerprint, created_at)',
    );
  }

  late final _pending = SharedQuery<String, List<PendingWrite>>(
    (owner) async => List.unmodifiable(await getPendingWrites(uid: owner)),
    _pendingChanges.stream,
  );

  Stream<List<PendingWrite>> watchPending(String owner) =>
      _pending.watch(owner);

  Future<void> enqueueWrite({
    required String id,
    required String uid,
    required String entity,
    required String documentId,
    required Map<String, dynamic> payload,
    WriteIdentity? identity,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      final now = DateTime.now().toUtc();
      if (identity != null) {
        final existing = await txn.query(
          'operation_receipts',
          where: 'uid = ? AND operation_id = ?',
          whereArgs: [uid, identity.id],
        );
        if (existing.isNotEmpty) {
          final receipt = existing.single;
          if (receipt['fingerprint'] != identity.fingerprint ||
              receipt['entity'] != entity ||
              receipt['document_id'] != documentId) {
            throw StateError('Operation identity conflict.');
          }
          return; // Already queued or acknowledged on this device.
        }
        if (!identity.allowDuplicate) {
          final similar = await txn.query(
            'operation_receipts',
            where: 'uid = ? AND fingerprint = ? AND created_at >= ?',
            whereArgs: [
              uid,
              identity.fingerprint,
              now.subtract(const Duration(hours: 24)).toIso8601String(),
            ],
            limit: 1,
          );
          if (similar.isNotEmpty) throw PossibleDuplicate();
        }
        await txn.insert('operation_receipts', {
          'uid': uid,
          'operation_id': identity.id,
          'fingerprint': identity.fingerprint,
          'entity': entity,
          'document_id': documentId,
          'created_at': now.toIso8601String(),
        });
      }
      if (entity == 'repayment') {
        final rows = await txn.query(
          'pending_writes',
          columns: ['payload'],
          where: 'uid = ? AND entity = ?',
          whereArgs: [uid, entity],
        );
        if (rows.any(
          (r) =>
              jsonDecode(r['payload'] as String)['debtId'] == payload['debtId'],
        )) {
          throw StateError(
            'A repayment for this debt is already queued. Wait for sync.',
          );
        }
      }
      await txn.insert('pending_writes', <String, Object?>{
        'id': id,
        'uid': uid,
        'entity': entity,
        'document_id': documentId,
        'payload': jsonEncode(_jsonSafe(payload)),
        'created_at': DateTime.now().toUtc().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.abort);
    });
    _pendingChanges.add(null);
  }

  Future<List<PendingWrite>> getPendingWrites({String? uid}) async {
    final db = await database;
    final rows = await db.query(
      'pending_writes',
      where: uid == null ? null : 'uid = ?',
      whereArgs: uid == null ? null : <Object?>[uid],
      orderBy: 'created_at ASC, rowid ASC',
    );
    return rows.map((row) {
      Map<String, dynamic> payload;
      String? issue;
      try {
        payload = Map<String, dynamic>.from(
          jsonDecode(row['payload'] as String) as Map,
        );
      } catch (_) {
        payload = {};
        issue = 'review: unreadable operation';
      }
      return PendingWrite(
        id: row['id']! as String,
        uid: row['uid']! as String,
        entity: row['entity']! as String,
        documentId: row['document_id']! as String,
        payload: payload,
        failure:
            issue ??
            ((row['last_error'] as String?)?.startsWith('review: ') == true
                ? row['last_error'] as String
                : null),
        createdAt:
            DateTime.tryParse(row['created_at']! as String) ??
            DateTime.utc(1970),
        attempts: row['attempts'] as int,
        nextAttemptAt: DateTime.tryParse(
          row['next_attempt_at'] as String? ?? '',
        ),
      );
    }).toList();
  }

  Future<bool> hasPendingWrite(String id, {required String uid}) async {
    final db = await database;
    final rows = await db.query(
      'pending_writes',
      columns: <String>['id'],
      where: 'id = ? AND uid = ?',
      whereArgs: <Object?>[id, uid],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> discard(PendingWrite write, {required String uid}) async {
    if (write.uid != uid) throw StateError('Account changed.');
    final db = await database;
    await db.transaction((tx) async {
      if (write.entity == 'debt') {
        final children = await tx.query(
          'pending_writes',
          columns: ['payload'],
          where: 'uid = ? AND entity = ?',
          whereArgs: [uid, 'repayment'],
        );
        if (children.any(
          (r) =>
              jsonDecode(r['payload'] as String)['debtId'] == write.documentId,
        )) {
          throw StateError(
            'Review the queued payment before discarding this loan.',
          );
        }
      }
      await tx.delete(
        'pending_writes',
        where: 'uid = ? AND id = ? AND document_id = ?',
        whereArgs: [uid, write.id, write.documentId],
      );
    });
    _pendingChanges.add(null);
  }

  Future<void> removePendingWrite(String id, {String? uid}) async {
    final db = await database;
    await db.delete(
      'pending_writes',
      where: uid == null ? 'id = ?' : 'id = ? AND uid = ?',
      whereArgs: <Object?>[id, ?uid],
    );
    _pendingChanges.add(null);
  }

  Future<void> retryPendingWrite(String id, {required String uid}) async {
    final db = await database;
    await db.update(
      'pending_writes',
      {'last_error': null, 'next_attempt_at': null, 'attempts': 0},
      where: 'id = ? AND uid = ?',
      whereArgs: [id, uid],
    );
    _pendingChanges.add(null);
  }

  Future<void> recordPendingWriteFailure(
    String id,
    String error, {
    DateTime? nextAttemptAt,
  }) async {
    final db = await database;
    await db.rawUpdate(
      'UPDATE pending_writes SET attempts = attempts + 1, last_error = ?, next_attempt_at = ? WHERE id = ?',
      <Object?>[error, nextAttemptAt?.toUtc().toIso8601String(), id],
    );
    _pendingChanges.add(null);
  }

  Object? _jsonSafe(Object? value) {
    if (value is DateTime) return value.toUtc().toIso8601String();
    if (value is Map) {
      return value.map(
        (key, entry) => MapEntry(key.toString(), _jsonSafe(entry)),
      );
    }
    if (value is Iterable) return value.map(_jsonSafe).toList();
    return value;
  }

  Future<void> upsert(
    String table,
    String id,
    Map<String, dynamic> values,
  ) async {
    _validateTable(table);
    final db = await database;
    await db.insert(table, <String, dynamic>{
      ...values,
      'id': id,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, dynamic>>> getAll(
    String table, {
    String? uid,
    String? orderBy,
  }) async {
    _validateTable(table);
    final db = await database;
    const uidTables = <String>{
      'contacts',
      'debts',
      'borrowed_items',
      'activities',
      'notifications',
    };
    final hasUid = uidTables.contains(table);
    return db.query(
      table,
      where: uid != null && hasUid ? 'uid = ?' : null,
      whereArgs: uid != null && hasUid ? <Object?>[uid] : null,
      orderBy: orderBy,
    );
  }

  Future<void> delete(String table, String id) async {
    _validateTable(table);
    final db = await database;
    await db.delete(table, where: 'id = ?', whereArgs: <Object?>[id]);
  }

  Future<void> clear(String table) async {
    _validateTable(table);
    final db = await database;
    await db.delete(table);
  }

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }
}
