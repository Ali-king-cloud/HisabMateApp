import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class DatabaseHelper {
  static Database? _database;
  static final DatabaseHelper instance = DatabaseHelper._();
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
      version: 1,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: _onCreate,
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

    await db.execute(
      'CREATE INDEX idx_debts_uid_status ON debts(uid, status)',
    );
    await db.execute(
      'CREATE INDEX idx_items_uid_status ON borrowed_items(uid, status)',
    );
    await db.execute(
      'CREATE INDEX idx_notifications_uid_read ON notifications(uid, is_read)',
    );
  }

  Future<void> upsert(
    String table,
    String id,
    Map<String, dynamic> values,
  ) async {
    _validateTable(table);
    final db = await database;
    await db.insert(
      table,
      <String, dynamic>{...values, 'id': id},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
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
