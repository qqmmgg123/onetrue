import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../agent/agent_models.dart';
import '../agent/chat_memory.dart';
import '../billing/bill_models.dart';
import '../billing/period_generator.dart' hide dateOnly;
import '../domain/default_practices.dart';
import '../domain/models.dart';
import '../domain/practice_completion.dart';
import '../domain/recur_exceptions.dart';
import '../ui/format.dart';

const _uuid = Uuid();

class MeterPair {
  const MeterPair({required this.previous, required this.current});
  final double previous;
  final double current;
}

class PeriodContext {
  const PeriodContext({
    required this.period,
    required this.lease,
    required this.roomLabel,
    required this.propertyName,
    required this.tenantName,
    this.extras = const [],
  });

  final RentPeriod period;
  final Lease lease;
  final String roomLabel;
  final String propertyName;
  final String tenantName;
  final List<LeaseExtraItem> extras;
}

class StoredInvoice {
  const StoredInvoice({
    required this.id,
    required this.periodId,
    required this.total,
    required this.issuedAt,
    required this.lines,
  });

  final int id;
  final int periodId;
  final double total;
  final DateTime issuedAt;
  final List<BillLine> lines;
}

class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'rent_agent.db');
    _db = await openDatabase(
      path,
      version: 24,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, _) async {
        await _createV1(db);
        await _upgradeToV2(db);
        await _upgradeToV3(db);
        await _upgradeToV4(db);
        await _upgradeToV5(db);
        await _upgradeToV6(db);
        await _upgradeToV7(db);
        await _upgradeToV8(db);
        await _upgradeToV9(db);
        await _upgradeToV10(db);
        await _upgradeToV11(db);
        await _upgradeToV12(db);
        await _upgradeToV13(db);
        await _upgradeToV14(db);
        await _upgradeToV15(db);
        await _upgradeToV16(db);
        await _upgradeToV17(db);
        await _upgradeToV18(db);
        await _upgradeToV19(db);
        await _upgradeToV20(db);
        await _upgradeToV21(db);
        await _upgradeToV22(db);
        await _upgradeToV23(db);
        await _upgradeToV24(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) await _upgradeToV2(db);
        if (oldVersion < 3) await _upgradeToV3(db);
        if (oldVersion < 4) await _upgradeToV4(db);
        if (oldVersion < 5) await _upgradeToV5(db);
        if (oldVersion < 6) await _upgradeToV6(db);
        if (oldVersion < 7) await _upgradeToV7(db);
        if (oldVersion < 8) await _upgradeToV8(db);
        if (oldVersion < 9) await _upgradeToV9(db);
        if (oldVersion < 10) await _upgradeToV10(db);
        if (oldVersion < 11) await _upgradeToV11(db);
        if (oldVersion < 12) await _upgradeToV12(db);
        if (oldVersion < 13) await _upgradeToV13(db);
        if (oldVersion < 14) await _upgradeToV14(db);
        if (oldVersion < 15) await _upgradeToV15(db);
        if (oldVersion < 16) await _upgradeToV16(db);
        if (oldVersion < 17) await _upgradeToV17(db);
        if (oldVersion < 18) await _upgradeToV18(db);
        if (oldVersion < 19) await _upgradeToV19(db);
        if (oldVersion < 20) await _upgradeToV20(db);
        if (oldVersion < 21) await _upgradeToV21(db);
        if (oldVersion < 22) await _upgradeToV22(db);
        if (oldVersion < 23) await _upgradeToV23(db);
        if (oldVersion < 24) await _upgradeToV24(db);
      },
    );
    return _db!;
  }

  Future<void> _createV1(Database db) async {
    await db.execute('''
      CREATE TABLE properties (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        address TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute('''
      CREATE TABLE rooms (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        property_id INTEGER NOT NULL,
        label TEXT NOT NULL,
        FOREIGN KEY (property_id) REFERENCES properties(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE tenants (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        phone TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute('''
      CREATE TABLE leases (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        room_id INTEGER NOT NULL,
        tenant_id INTEGER NOT NULL,
        start_date TEXT NOT NULL,
        end_date TEXT,
        rent_due_day INTEGER NOT NULL,
        base_rent REAL NOT NULL,
        deposit REAL NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'active',
        FOREIGN KEY (room_id) REFERENCES rooms(id) ON DELETE CASCADE,
        FOREIGN KEY (tenant_id) REFERENCES tenants(id)
      )
    ''');
    await db.execute('''
      CREATE TABLE rent_periods (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        lease_id INTEGER NOT NULL,
        period_start TEXT NOT NULL,
        period_end TEXT NOT NULL,
        due_date TEXT NOT NULL,
        amount REAL NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        UNIQUE(lease_id, period_start),
        FOREIGN KEY (lease_id) REFERENCES leases(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE payments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        period_id INTEGER NOT NULL,
        amount REAL NOT NULL,
        paid_at TEXT NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        FOREIGN KEY (period_id) REFERENCES rent_periods(id) ON DELETE CASCADE
      )
    ''');
  }

  Future<void> _upgradeToV2(Database db) async {
    Future<void> tryExec(String sql) async {
      try {
        await db.execute(sql);
      } catch (_) {}
    }

    await tryExec(
      "ALTER TABLE leases ADD COLUMN electric_price REAL NOT NULL DEFAULT 0",
    );
    await tryExec(
      "ALTER TABLE leases ADD COLUMN water_price REAL NOT NULL DEFAULT 0",
    );
    await tryExec(
      "ALTER TABLE leases ADD COLUMN gas_price REAL NOT NULL DEFAULT 0",
    );
    await tryExec(
      "ALTER TABLE leases ADD COLUMN fixed_extra REAL NOT NULL DEFAULT 0",
    );
    await tryExec(
      "ALTER TABLE leases ADD COLUMN fixed_extra_label TEXT NOT NULL DEFAULT '固定杂费'",
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS meter_readings (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        lease_id INTEGER NOT NULL,
        kind TEXT NOT NULL,
        reading REAL NOT NULL,
        recorded_at TEXT NOT NULL,
        period_id INTEGER,
        note TEXT NOT NULL DEFAULT '',
        FOREIGN KEY (lease_id) REFERENCES leases(id) ON DELETE CASCADE,
        FOREIGN KEY (period_id) REFERENCES rent_periods(id) ON DELETE SET NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS period_adjustments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        period_id INTEGER NOT NULL,
        type TEXT NOT NULL DEFAULT 'discount',
        amount REAL NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        UNIQUE(period_id, type),
        FOREIGN KEY (period_id) REFERENCES rent_periods(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS invoices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        period_id INTEGER NOT NULL,
        total REAL NOT NULL,
        lines_json TEXT NOT NULL,
        issued_at TEXT NOT NULL,
        FOREIGN KEY (period_id) REFERENCES rent_periods(id) ON DELETE CASCADE
      )
    ''');
  }

  Future<void> _upgradeToV3(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS chat_sessions (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL DEFAULT '新对话',
        sticky_json TEXT NOT NULL DEFAULT '{}',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS chat_messages (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        session_id TEXT NOT NULL,
        role TEXT NOT NULL,
        text TEXT NOT NULL,
        pending_json TEXT,
        confirmed INTEGER,
        created_at TEXT NOT NULL,
        FOREIGN KEY (session_id) REFERENCES chat_sessions(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_chat_messages_session '
      'ON chat_messages(session_id, id)',
    );
  }

  Future<void> _upgradeToV4(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS lease_extras (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        lease_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        amount REAL NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (lease_id) REFERENCES leases(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_lease_extras_lease ON lease_extras(lease_id)',
    );
    // 把旧的单笔固定杂费迁成一项
    await db.execute('''
      INSERT INTO lease_extras (lease_id, name, amount, sort_order)
      SELECT id,
             COALESCE(NULLIF(fixed_extra_label, ''), '固定杂费'),
             fixed_extra,
             0
      FROM leases
      WHERE fixed_extra > 0
        AND NOT EXISTS (
          SELECT 1 FROM lease_extras e WHERE e.lease_id = leases.id
        )
    ''');
  }

  /// 同步元数据：uuid 跨端主键，updated_at，deleted_at 软删。
  /// dirty 列为历史遗留（v5），新逻辑不读写，保留列以免旧机 DROP 失败。
  Future<void> _upgradeToV5(Database db) async {
    const tables = [
      'properties',
      'rooms',
      'tenants',
      'leases',
      'lease_extras',
      'rent_periods',
      'meter_readings',
      'period_adjustments',
      'invoices',
      'payments',
    ];
    for (final t in tables) {
      await _tryExec(db, 'ALTER TABLE $t ADD COLUMN uuid TEXT');
      await _tryExec(db, 'ALTER TABLE $t ADD COLUMN updated_at TEXT');
      await _tryExec(db, 'ALTER TABLE $t ADD COLUMN deleted_at TEXT');
      await _tryExec(
        db,
        'ALTER TABLE $t ADD COLUMN dirty INTEGER NOT NULL DEFAULT 1',
      );
    }
    final now = DateTime.now().toUtc().toIso8601String();
    for (final t in tables) {
      final rows = await db.query(t, columns: ['id', 'uuid']);
      for (final r in rows) {
        final id = r['id'] as int;
        final existing = r['uuid'] as String?;
        await db.update(
          t,
          {
            if (existing == null || existing.isEmpty) 'uuid': _uuid.v4(),
            'updated_at': now,
            'dirty': 1,
          },
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      await _tryExec(
        db,
        'CREATE UNIQUE INDEX IF NOT EXISTS idx_${t}_uuid ON $t(uuid)',
      );
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_state (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
  }

  Future<void> _upgradeToV6(Database db) async {
    await _tryExec(
      db,
      "ALTER TABLE rooms ADD COLUMN video_url TEXT NOT NULL DEFAULT ''",
    );
    await _tryExec(
      db,
      "ALTER TABLE rooms ADD COLUMN video_poster_url TEXT NOT NULL DEFAULT ''",
    );
  }

  Future<void> _upgradeToV7(Database db) async {
    await _tryExec(
      db,
      "ALTER TABLE rent_periods ADD COLUMN remark TEXT NOT NULL DEFAULT ''",
    );
  }

  Future<void> _upgradeToV8(Database db) async {
    await _tryExec(
      db,
      "ALTER TABLE properties ADD COLUMN city TEXT NOT NULL DEFAULT ''",
    );
    await _tryExec(
      db,
      "ALTER TABLE rooms ADD COLUMN listing_status TEXT NOT NULL DEFAULT 'draft'",
    );
    await _tryExec(
      db,
      'ALTER TABLE rooms ADD COLUMN listed_at TEXT',
    );
  }

  Future<void> _upgradeToV9(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS notes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        kind TEXT NOT NULL DEFAULT 'thought',
        title TEXT NOT NULL DEFAULT '',
        body TEXT NOT NULL DEFAULT '',
        format TEXT NOT NULL DEFAULT 'plain',
        schedule_at TEXT,
        remind_at TEXT,
        listing_status TEXT NOT NULL DEFAULT 'draft',
        listed_at TEXT,
        city TEXT NOT NULL DEFAULT '',
        parent_uuid TEXT,
        sort_order INTEGER NOT NULL DEFAULT 0,
        source_note_uuids TEXT NOT NULL DEFAULT '[]',
        uuid TEXT,
        updated_at TEXT,
        deleted_at TEXT,
        dirty INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS reminder_inbox (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        dedupe_key TEXT NOT NULL UNIQUE,
        source TEXT NOT NULL,
        fire_at TEXT NOT NULL,
        title TEXT NOT NULL,
        body TEXT NOT NULL DEFAULT '',
        ref_period_id INTEGER,
        ref_note_uuid TEXT,
        read_at TEXT
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_notes_kind ON notes(kind)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_reminder_inbox_unread '
      'ON reminder_inbox(fire_at) WHERE read_at IS NULL',
    );
  }

  Future<void> _upgradeToV10(Database db) async {
    await _tryExec(
      db,
      "ALTER TABLE chat_sessions ADD COLUMN kind TEXT NOT NULL DEFAULT 'agent'",
    );
    await _tryExec(
      db,
      'ALTER TABLE chat_sessions ADD COLUMN ref_key TEXT',
    );
    await _tryExec(
      db,
      'CREATE INDEX IF NOT EXISTS idx_chat_sessions_kind_ref '
      'ON chat_sessions(kind, ref_key)',
    );
  }

  Future<void> _upgradeToV11(Database db) async {
    await _tryExec(db, "ALTER TABLE notes ADD COLUMN recur_freq TEXT NOT NULL DEFAULT ''");
    await _tryExec(
      db,
      'ALTER TABLE notes ADD COLUMN recur_interval INTEGER NOT NULL DEFAULT 1',
    );
    await _tryExec(db, 'ALTER TABLE notes ADD COLUMN recur_byday TEXT');
    await _tryExec(db, 'ALTER TABLE notes ADD COLUMN recur_until TEXT');
    await _tryExec(db, 'ALTER TABLE notes ADD COLUMN recur_count INTEGER');
    await _tryExec(
      db,
      'ALTER TABLE notes ADD COLUMN remind_offset_min INTEGER NOT NULL DEFAULT 0',
    );
  }

  Future<void> _upgradeToV12(Database db) async {
    // 醍醐页不再使用本地闹钟收件箱；系统通知仍由 ReminderService 直接排程。
    await _tryExec(db, 'DROP TABLE IF EXISTS reminder_inbox');
  }

  Future<void> _upgradeToV13(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS article_reads (
        note_uuid TEXT PRIMARY KEY,
        title TEXT NOT NULL DEFAULT '',
        body TEXT NOT NULL DEFAULT '',
        format TEXT NOT NULL DEFAULT 'plain',
        city TEXT NOT NULL DEFAULT '',
        owner_id TEXT NOT NULL DEFAULT '',
        last_read_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_article_reads_last '
      'ON article_reads(last_read_at DESC)',
    );
  }

  /// 近期阅读按 scope 隔离：guest | userId；游客永不上传云端。
  Future<void> _upgradeToV14(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS article_reads_v14 (
        scope TEXT NOT NULL,
        note_uuid TEXT NOT NULL,
        title TEXT NOT NULL DEFAULT '',
        body TEXT NOT NULL DEFAULT '',
        format TEXT NOT NULL DEFAULT 'plain',
        city TEXT NOT NULL DEFAULT '',
        owner_id TEXT NOT NULL DEFAULT '',
        last_read_at TEXT NOT NULL,
        PRIMARY KEY (scope, note_uuid)
      )
    ''');
    try {
      await db.execute('''
        INSERT OR IGNORE INTO article_reads_v14
          (scope, note_uuid, title, body, format, city, owner_id, last_read_at)
        SELECT 'guest', note_uuid, title, body, format, city, owner_id, last_read_at
        FROM article_reads
      ''');
    } catch (_) {}
    await _tryExec(db, 'DROP TABLE IF EXISTS article_reads');
    await db.execute('ALTER TABLE article_reads_v14 RENAME TO article_reads');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_article_reads_scope_last '
      'ON article_reads(scope, last_read_at DESC)',
    );
  }

  Future<void> _upgradeToV15(Database db) async {
    await _tryExec(
      db,
      "ALTER TABLE notes ADD COLUMN cover_url TEXT NOT NULL DEFAULT ''",
    );
  }

  /// 近期阅读快照带封面，列表卡片可直接显示。
  Future<void> _upgradeToV16(Database db) async {
    await _tryExec(
      db,
      "ALTER TABLE article_reads ADD COLUMN cover_url TEXT NOT NULL DEFAULT ''",
    );
  }

  /// 备忘置顶 / 办结。
  Future<void> _upgradeToV17(Database db) async {
    await _tryExec(db, 'ALTER TABLE notes ADD COLUMN pinned_at TEXT');
    await _tryExec(db, 'ALTER TABLE notes ADD COLUMN completed_at TEXT');
  }

  /// 笔记形态 v2：thought / practice / insight；下线 admonition。
  Future<void> _upgradeToV18(Database db) async {
    await db.execute(
      "UPDATE notes SET kind = 'thought' WHERE kind = 'note'",
    );
    await db.execute(
      "UPDATE notes SET kind = 'practice' WHERE kind IN ('memo', 'schedule')",
    );
    await db.execute(
      "UPDATE notes SET kind = 'insight' WHERE kind = 'article'",
    );
    await db.execute("DELETE FROM notes WHERE kind = 'admonition'");
  }

  /// 重复践行「办结这一次」历史。
  Future<void> _upgradeToV19(Database db) async {
    await _tryExec(
      db,
      "ALTER TABLE notes ADD COLUMN completed_occurrences TEXT NOT NULL DEFAULT '[]'",
    );
  }

  /// 未排期践行归念池：改 kind=thought，清排期字段。
  Future<void> _upgradeToV20(Database db) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await db.rawUpdate(
      '''
UPDATE notes SET
  kind = 'thought',
  schedule_at = NULL,
  remind_at = NULL,
  recur_freq = '',
  recur_byday = NULL,
  recur_until = NULL,
  recur_count = NULL,
  remind_offset_min = 0,
  updated_at = ?
WHERE kind = 'practice' AND schedule_at IS NULL
''',
      [now],
    );
  }

  /// 默认践行目录快照（云端同步字段，替代本机 SharedPreferences）。
  Future<void> _upgradeToV21(Database db) async {
    await _tryExec(db, 'ALTER TABLE notes ADD COLUMN default_catalog_snap TEXT');
  }

  /// notes.created_at：创建时间；老行用 updated_at 回填。
  Future<void> _upgradeToV22(Database db) async {
    await _tryExec(db, 'ALTER TABLE notes ADD COLUMN created_at TEXT');
    await _tryExec(
      db,
      '''
UPDATE notes
SET created_at = COALESCE(NULLIF(trim(created_at), ''), updated_at)
WHERE created_at IS NULL OR trim(created_at) = ''
''',
    );
  }

  /// 封面缩略图。
  Future<void> _upgradeToV23(Database db) async {
    await _tryExec(
      db,
      "ALTER TABLE notes ADD COLUMN cover_thumb_url TEXT NOT NULL DEFAULT ''",
    );
  }

  /// 践行时间段 / 全天 / 重复例外（须新版本号，已装 v21–v23 的用户才会跑到）。
  Future<void> _upgradeToV24(Database db) async {
    await _tryExec(db, 'ALTER TABLE notes ADD COLUMN schedule_end_at TEXT');
    await _tryExec(
      db,
      'ALTER TABLE notes ADD COLUMN all_day INTEGER NOT NULL DEFAULT 0',
    );
    await _tryExec(
      db,
      "ALTER TABLE notes ADD COLUMN recur_exceptions TEXT NOT NULL DEFAULT '{}'",
    );
  }

  static const String kArticleReadScopeGuest = 'guest';

  Future<void> _tryExec(Database db, String sql) async {
    try {
      await db.execute(sql);
    } catch (_) {}
  }

  Map<String, Object?> _newSyncCols() {
    final now = DateTime.now().toUtc().toIso8601String();
    return {
      'uuid': _uuid.v4(),
      'created_at': now,
      'updated_at': now,
    };
  }

  Map<String, Object?> _touchSyncCols() => {
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  Future<String?> getSyncState(String key) async {
    final rows = await (await database).query(
      'sync_state',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setSyncState(String key, String value) async {
    await (await database).insert(
      'sync_state',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, Object?>?> rowByUuid(String table, String uuid) async {
    final rows = await (await database).query(
      table,
      where: 'uuid = ?',
      whereArgs: [uuid],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first;
  }

  Future<List<Property>> listProperties() async {
    final rows = await (await database).query(
      'properties',
      where: 'deleted_at IS NULL',
      orderBy: 'id DESC',
    );
    return rows.map(_propertyFrom).toList();
  }

  Future<int> insertProperty(
    String name,
    String address, {
    String city = '',
  }) async {
    return (await database).insert('properties', {
      'name': name,
      'address': address,
      'city': city.trim(),
      ..._newSyncCols(),
    });
  }

  Future<void> deleteProperty(int id) async {
    await (await database).update(
      'properties',
      {
        'deleted_at': DateTime.now().toUtc().toIso8601String(),
        ..._touchSyncCols(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> updateProperty({
    required int id,
    required String name,
    String? address,
    String? city,
  }) async {
    final patch = <String, Object?>{'name': name, ..._touchSyncCols()};
    if (address != null) patch['address'] = address;
    if (city != null) patch['city'] = city.trim();
    await (await database).update(
      'properties',
      patch,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 退出登录时清空本地业务缓存，避免串号。
  Future<void> clearBusinessData() async {
    final db = await database;
    await db.execute('PRAGMA foreign_keys = OFF');
    const tables = [
      'payments',
      'invoices',
      'period_adjustments',
      'meter_readings',
      'rent_periods',
      'lease_extras',
      'leases',
      'tenants',
      'rooms',
      'properties',
      'notes',
    ];
    for (final t in tables) {
      await db.delete(t);
    }
    await db.execute('PRAGMA foreign_keys = ON');
    await setSyncState('last_sync_at', '');
  }

  /// 是否还有未同步归属的本地业务数据（用于登录后认领）。
  Future<bool> hasLocalBusinessData() async {
    final db = await database;
    final props = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM properties WHERE deleted_at IS NULL',
    );
    final notes = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM notes WHERE deleted_at IS NULL',
    );
    int count(List<Map<String, Object?>> rows) {
      final c = rows.first['c'];
      return c is int ? c : int.tryParse('$c') ?? 0;
    }
    return count(props) > 0 || count(notes) > 0;
  }

  Future<List<RoomSnapshot>> roomsForProperty(int propertyId) async {
    final db = await database;
    final rooms = await db.query(
      'rooms',
      where: 'property_id = ? AND deleted_at IS NULL',
      whereArgs: [propertyId],
      orderBy: 'label COLLATE NOCASE',
    );
    final result = <RoomSnapshot>[];
    for (final row in rooms) {
      final room = _roomFrom(row);
      final leaseRows = await db.query(
        'leases',
        where: "room_id = ? AND status = 'active' AND deleted_at IS NULL",
        whereArgs: [room.id],
        orderBy: 'id DESC',
        limit: 1,
      );
      Lease? lease;
      Tenant? tenant;
      if (leaseRows.isNotEmpty) {
        final lid = leaseRows.first['id'] as int;
        lease = _leaseFrom(leaseRows.first, await extrasForLease(lid));
        final tenantRows = await db.query(
          'tenants',
          where: 'id = ?',
          whereArgs: [lease.tenantId],
        );
        if (tenantRows.isNotEmpty) {
          tenant = _tenantFrom(tenantRows.first);
        }
      }
      result.add(RoomSnapshot(room: room, lease: lease, tenant: tenant));
    }
    return result;
  }

  Future<int> insertRoom(int propertyId, String label) async {
    return (await database).insert('rooms', {
      'property_id': propertyId,
      'label': label,
      ..._newSyncCols(),
    });
  }

  Future<void> updateRoomLabel({
    required int id,
    required String label,
  }) async {
    await (await database).update(
      'rooms',
      {
        'label': label.trim(),
        ..._touchSyncCols(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteRoom(int id) async {
    await (await database).update(
      'rooms',
      {
        'deleted_at': DateTime.now().toUtc().toIso8601String(),
        ..._touchSyncCols(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<Room?> getRoom(int id) async {
    final rows = await (await database).query(
      'rooms',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    return _roomFrom(rows.first);
  }

  Property _propertyFrom(Map<String, Object?> r) {
    return Property(
      id: r['id'] as int,
      name: r['name'] as String,
      address: r['address'] as String? ?? '',
      city: r['city'] as String? ?? '',
    );
  }

  Room _roomFrom(Map<String, Object?> r) {
    DateTime? listedAt;
    final rawListed = r['listed_at'] as String?;
    if (rawListed != null && rawListed.isNotEmpty) {
      listedAt = DateTime.tryParse(rawListed);
    }
    return Room(
      id: r['id'] as int,
      propertyId: r['property_id'] as int,
      label: r['label'] as String,
      videoUrl: r['video_url'] as String? ?? '',
      videoPosterUrl: r['video_poster_url'] as String? ?? '',
      listingStatus: r['listing_status'] as String? ?? kListingDraft,
      listedAt: listedAt,
    );
  }

  Future<void> setRoomListing({
    required int roomId,
    required bool listed,
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await (await database).update(
      'rooms',
      {
        'listing_status': listed ? kListingListed : kListingDraft,
        'listed_at': listed ? now : null,
        ..._touchSyncCols(),
      },
      where: 'id = ?',
      whereArgs: [roomId],
    );
  }

  Future<String?> roomUuid(int roomId) async {
    final rows = await (await database).query(
      'rooms',
      columns: ['uuid'],
      where: 'id = ?',
      whereArgs: [roomId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['uuid'] as String?;
  }

  Future<void> setRoomVideo({
    required int roomId,
    required String videoUrl,
    String posterUrl = '',
  }) async {
    await (await database).update(
      'rooms',
      {
        'video_url': videoUrl,
        'video_poster_url': posterUrl,
        ..._touchSyncCols(),
      },
      where: 'id = ?',
      whereArgs: [roomId],
    );
  }

  /// 按房号模糊匹配（忽略大小写），可带小区名缩小范围。
  Future<List<RoomSnapshot>> findRoomsByLabel(
    String label, {
    String? propertyName,
  }) async {
    final db = await database;
    final rooms = await db.rawQuery('''
      SELECT r.id, r.property_id, r.label, p.name AS property_name
      FROM rooms r
      JOIN properties p ON p.id = r.property_id
      WHERE r.label LIKE ? COLLATE NOCASE
        AND (? IS NULL OR p.name LIKE ? COLLATE NOCASE)
      ORDER BY r.label
    ''', ['%$label%', propertyName, propertyName == null ? null : '%$propertyName%']);

    final result = <RoomSnapshot>[];
    for (final row in rooms) {
      final full = await getRoom(row['id'] as int);
      if (full == null) continue;
      final lease = await activeLeaseForRoom(full.id);
      Tenant? tenant;
      if (lease != null) {
        tenant = await getTenant(lease.tenantId);
      }
      result.add(RoomSnapshot(room: full, lease: lease, tenant: tenant));
    }
    return result;
  }

  Future<Property?> findPropertyByName(String name) async {
    final rows = await (await database).query(
      'properties',
      where: 'name LIKE ? COLLATE NOCASE',
      whereArgs: ['%$name%'],
      orderBy: 'id DESC',
    );
    if (rows.isEmpty) return null;
    return _propertyFrom(rows.first);
  }

  Future<List<Map<String, Object?>>> inventorySummary() async {
    return (await database).rawQuery('''
      SELECT
        p.id AS property_id,
        p.name AS property_name,
        r.id AS room_id,
        r.label AS room_label,
        l.id AS lease_id,
        l.rent_due_day,
        l.base_rent,
        t.name AS tenant_name,
        t.phone AS tenant_phone
      FROM properties p
      LEFT JOIN rooms r ON r.property_id = p.id
      LEFT JOIN leases l ON l.room_id = r.id AND l.status = 'active'
      LEFT JOIN tenants t ON t.id = l.tenant_id
      ORDER BY p.id DESC, r.label COLLATE NOCASE
    ''');
  }

  Future<Property?> getProperty(int id) async {
    final rows = await (await database).query(
      'properties',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    return _propertyFrom(rows.first);
  }

  Future<Lease?> activeLeaseForRoom(int roomId) async {
    final rows = await (await database).query(
      'leases',
      where: "room_id = ? AND status = 'active' AND deleted_at IS NULL",
      whereArgs: [roomId],
      orderBy: 'id DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final id = rows.first['id'] as int;
    return _leaseFrom(rows.first, await extrasForLease(id));
  }

  Future<Tenant?> getTenant(int id) async {
    final rows = await (await database).query(
      'tenants',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    return _tenantFrom(rows.first);
  }

  Future<List<RentPeriod>> periodsForLease(int leaseId) async {
    final rows = await (await database).query(
      'rent_periods',
      where: 'lease_id = ? AND deleted_at IS NULL',
      whereArgs: [leaseId],
      orderBy: 'due_date DESC',
    );
    return rows.map(_periodFrom).toList();
  }

  Future<List<LeaseExtraItem>> extrasForLease(int leaseId) async {
    final rows = await (await database).query(
      'lease_extras',
      where: 'lease_id = ? AND deleted_at IS NULL',
      whereArgs: [leaseId],
      orderBy: 'sort_order ASC, id ASC',
    );
    return rows
        .map(
          (r) => LeaseExtraItem(
            id: r['id'] as int,
            name: r['name'] as String,
            amount: (r['amount'] as num).toDouble(),
            sortOrder: (r['sort_order'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList();
  }

  Future<void> replaceLeaseExtras(int leaseId, List<LeaseExtraItem> extras) async {
    final db = await database;
    final gone = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      await txn.update(
        'lease_extras',
        {'deleted_at': gone, ..._touchSyncCols()},
        where: 'lease_id = ? AND deleted_at IS NULL',
        whereArgs: [leaseId],
      );
      var i = 0;
      for (final e in extras) {
        final name = e.name.trim();
        if (name.isEmpty || e.amount == 0) continue;
        await txn.insert('lease_extras', {
          'lease_id': leaseId,
          'name': name,
          'amount': e.amount,
          'sort_order': e.sortOrder != 0 ? e.sortOrder : i,
          ..._newSyncCols(),
        });
        i++;
      }
      // 同步旧列，便于兼容查询
      final sum = extras.fold<double>(0, (a, b) => a + b.amount);
      final label = extras.isEmpty
          ? '固定杂费'
          : extras.map((e) => e.name).join('、');
      await txn.update(
        'leases',
        {
          'fixed_extra': sum,
          'fixed_extra_label':
              label.length > 40 ? '${label.substring(0, 40)}…' : label,
          ..._touchSyncCols(),
        },
        where: 'id = ?',
        whereArgs: [leaseId],
      );
    });
  }

  Future<int> saveNewLease({
    required int roomId,
    required String tenantName,
    required String tenantPhone,
    required DateTime startDate,
    DateTime? endDate,
    required int rentDueDay,
    required double baseRent,
    required double deposit,
    double electricPrice = 0,
    double waterPrice = 0,
    double gasPrice = 0,
    List<LeaseExtraItem> extras = const [],
    double fixedExtra = 0,
    String fixedExtraLabel = '固定杂费',
  }) async {
    final items = extras.isNotEmpty
        ? extras
        : (fixedExtra > 0
            ? [LeaseExtraItem(name: fixedExtraLabel, amount: fixedExtra)]
            : <LeaseExtraItem>[]);
    final db = await database;
    return db.transaction((txn) async {
      final existing = await txn.query(
        'leases',
        where: "room_id = ? AND status = 'active'",
        whereArgs: [roomId],
      );
      for (final row in existing) {
        await txn.update(
          'leases',
          {
            'status': 'ended',
            'end_date': ymd(DateTime.now()),
            ..._touchSyncCols(),
          },
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
      final tenantId = await txn.insert('tenants', {
        'name': tenantName,
        'phone': tenantPhone,
        ..._newSyncCols(),
      });
      final sum = items.fold<double>(0, (a, b) => a + b.amount);
      final label = items.isEmpty
          ? '固定杂费'
          : items.map((e) => e.name).join('、');
      final leaseId = await txn.insert('leases', {
        'room_id': roomId,
        'tenant_id': tenantId,
        'start_date': ymd(startDate),
        'end_date': endDate == null ? null : ymd(endDate),
        'rent_due_day': rentDueDay,
        'base_rent': baseRent,
        'deposit': deposit,
        'status': 'active',
        'electric_price': electricPrice,
        'water_price': waterPrice,
        'gas_price': gasPrice,
        'fixed_extra': sum,
        'fixed_extra_label': label,
        ..._newSyncCols(),
      });
      var i = 0;
      for (final e in items) {
        if (e.name.trim().isEmpty || e.amount == 0) continue;
        await txn.insert('lease_extras', {
          'lease_id': leaseId,
          'name': e.name.trim(),
          'amount': e.amount,
          'sort_order': i++,
          ..._newSyncCols(),
        });
      }
      await _insertMissingPeriods(txn, leaseId, startDate, endDate, rentDueDay, baseRent);
      return leaseId;
    });
  }

  Future<void> updateLease({
    required int leaseId,
    required String tenantName,
    required String tenantPhone,
    required DateTime startDate,
    DateTime? endDate,
    required int rentDueDay,
    required double baseRent,
    required double deposit,
    double? electricPrice,
    double? waterPrice,
    double? gasPrice,
    List<LeaseExtraItem>? extras,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      final leaseRows = await txn.query(
        'leases',
        where: 'id = ?',
        whereArgs: [leaseId],
      );
      if (leaseRows.isEmpty) return;
      final old = leaseRows.first;
      final tenantId = old['tenant_id'] as int;
      await txn.update(
        'tenants',
        {'name': tenantName, 'phone': tenantPhone, ..._touchSyncCols()},
        where: 'id = ?',
        whereArgs: [tenantId],
      );
      await txn.update(
        'leases',
        {
          'start_date': ymd(startDate),
          'end_date': endDate == null ? null : ymd(endDate),
          'rent_due_day': rentDueDay,
          'base_rent': baseRent,
          'deposit': deposit,
          'electric_price': electricPrice ?? old['electric_price'] ?? 0,
          'water_price': waterPrice ?? old['water_price'] ?? 0,
          'gas_price': gasPrice ?? old['gas_price'] ?? 0,
          ..._touchSyncCols(),
        },
        where: 'id = ?',
        whereArgs: [leaseId],
      );
      // 仅起止/收租日变化时重建未收账期；改附加费/单价/租户不要删账期（否则抄表 period_id 会断）。
      final oldStart = parseYmd(old['start_date'] as String)!;
      final oldEnd = parseYmd(old['end_date'] as String?);
      final oldDue = old['rent_due_day'] as int;
      final scheduleChanged = ymd(startDate) != ymd(oldStart) ||
          (endDate == null ? null : ymd(endDate)) !=
              (oldEnd == null ? null : ymd(oldEnd)) ||
          rentDueDay != oldDue;
      if (scheduleChanged) {
        final gone = DateTime.now().toUtc().toIso8601String();
        await txn.update(
          'rent_periods',
          {'deleted_at': gone, ..._touchSyncCols()},
          where: "lease_id = ? AND status != 'paid' AND deleted_at IS NULL",
          whereArgs: [leaseId],
        );
        await _insertMissingPeriods(
          txn,
          leaseId,
          startDate,
          endDate,
          rentDueDay,
          baseRent,
        );
      } else if ((baseRent - (old['base_rent'] as num).toDouble()).abs() >
          0.001) {
        // 只改房租：刷新未出单金额，保留账期 id
        final open = await txn.query(
          'rent_periods',
          where: "lease_id = ? AND status = 'pending' AND deleted_at IS NULL",
          whereArgs: [leaseId],
        );
        for (final p in open) {
          await txn.update(
            'rent_periods',
            {'amount': baseRent, ..._touchSyncCols()},
            where: 'id = ?',
            whereArgs: [p['id']],
          );
        }
      }
    });
    if (extras != null) {
      await replaceLeaseExtras(leaseId, extras);
    }
  }

  Future<void> updateLeaseMeterRates({
    required int leaseId,
    required double electricPrice,
    required double waterPrice,
    required double gasPrice,
  }) async {
    await (await database).update(
      'leases',
      {
        'electric_price': electricPrice,
        'water_price': waterPrice,
        'gas_price': gasPrice,
        ..._touchSyncCols(),
      },
      where: 'id = ?',
      whereArgs: [leaseId],
    );
  }

  Future<void> endLease({
    required int leaseId,
    DateTime? endDate,
  }) async {
    final end = endDate ?? DateTime(
      DateTime.now().year,
      DateTime.now().month,
      DateTime.now().day,
    );
    await (await database).update(
      'leases',
      {'status': 'ended', 'end_date': ymd(end), ..._touchSyncCols()},
      where: 'id = ?',
      whereArgs: [leaseId],
    );
  }

  Future<void> _insertMissingPeriods(
    Transaction txn,
    int leaseId,
    DateTime startDate,
    DateTime? endDate,
    int rentDueDay,
    double baseRent,
  ) async {
    final drafts = generateRentPeriods(
      leaseStart: startDate,
      leaseEnd: endDate,
      dueDay: rentDueDay,
      amount: baseRent,
    );
    for (final draft in drafts) {
      final start = ymd(draft.periodStart);
      final existing = await txn.query(
        'rent_periods',
        where: 'lease_id = ? AND period_start = ?',
        whereArgs: [leaseId, start],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        final row = existing.first;
        final paid = row['status'] == 'paid';
        // 软删后同起点账期需复活，否则 UNIQUE(lease_id, period_start) 会挡住插入
        await txn.update(
          'rent_periods',
          {
            'period_end': ymd(draft.periodEnd),
            'due_date': ymd(draft.dueDate),
            if (!paid) 'amount': draft.amount,
            if (!paid) 'status': 'pending',
            'deleted_at': null,
            ..._touchSyncCols(),
          },
          where: 'id = ?',
          whereArgs: [row['id']],
        );
        continue;
      }
      await txn.insert(
        'rent_periods',
        {
          'lease_id': leaseId,
          'period_start': start,
          'period_end': ymd(draft.periodEnd),
          'due_date': ymd(draft.dueDate),
          'amount': draft.amount,
          'status': 'pending',
          ..._newSyncCols(),
        },
      );
    }
  }

  Future<List<DueItem>> pendingDues() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT
        p.id, p.lease_id, p.period_start, p.period_end, p.due_date, p.amount, p.status,
        COALESCE(p.remark, '') AS remark,
        r.label AS room_label,
        pr.name AS property_name,
        t.name AS tenant_name,
        t.phone AS tenant_phone
      FROM rent_periods p
      JOIN leases l ON l.id = p.lease_id
      JOIN rooms r ON r.id = l.room_id
      JOIN properties pr ON pr.id = r.property_id
      JOIN tenants t ON t.id = l.tenant_id
      WHERE p.status IN ('pending', 'invoiced') AND l.status = 'active'
        AND p.deleted_at IS NULL AND l.deleted_at IS NULL
      ORDER BY p.due_date ASC
    ''');
    return rows
        .map(
          (r) => DueItem(
            period: _periodFrom(r),
            roomLabel: r['room_label'] as String,
            propertyName: r['property_name'] as String,
            tenantName: r['tenant_name'] as String,
            tenantPhone: r['tenant_phone'] as String,
          ),
        )
        .toList();
  }

  Future<void> markPaid(int periodId, {String note = ''}) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'rent_periods',
        where: 'id = ?',
        whereArgs: [periodId],
      );
      if (rows.isEmpty) return;
      final amount = rows.first['amount'] as num;
      await txn.update(
        'rent_periods',
        {'status': 'paid', ..._touchSyncCols()},
        where: 'id = ?',
        whereArgs: [periodId],
      );
      await txn.insert('payments', {
        'period_id': periodId,
        'amount': amount,
        'paid_at': DateTime.now().toIso8601String(),
        'note': note,
        ..._newSyncCols(),
      });
    });
  }

  Future<void> markUnpaid(int periodId) async {
    final db = await database;
    final now = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      await txn.update(
        'payments',
        {'deleted_at': now, ..._touchSyncCols()},
        where: 'period_id = ? AND deleted_at IS NULL',
        whereArgs: [periodId],
      );
      await txn.update(
        'rent_periods',
        {'status': 'pending', ..._touchSyncCols()},
        where: 'id = ?',
        whereArgs: [periodId],
      );
    });
  }

  Future<Lease?> getLease(int id) async {
    final rows = await (await database).query(
      'leases',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    return _leaseFrom(rows.first, await extrasForLease(id));
  }

  Future<RentPeriod?> getPeriod(int id) async {
    final rows = await (await database).query(
      'rent_periods',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    return _periodFrom(rows.first);
  }

  Future<PeriodContext?> periodContext(int periodId) async {
    final rows = await (await database).rawQuery('''
      SELECT
        p.id, p.lease_id, p.period_start, p.period_end, p.due_date, p.amount, p.status,
        COALESCE(p.remark, '') AS remark,
        l.room_id, l.tenant_id, l.start_date, l.end_date, l.rent_due_day,
        l.base_rent, l.deposit, l.status AS lease_status,
        l.electric_price, l.water_price, l.gas_price, l.fixed_extra, l.fixed_extra_label,
        r.label AS room_label,
        pr.name AS property_name,
        t.name AS tenant_name
      FROM rent_periods p
      JOIN leases l ON l.id = p.lease_id
      JOIN rooms r ON r.id = l.room_id
      JOIN properties pr ON pr.id = r.property_id
      JOIN tenants t ON t.id = l.tenant_id
      WHERE p.id = ? AND p.deleted_at IS NULL
    ''', [periodId]);
    if (rows.isEmpty) return null;
    final r = rows.first;
    final leaseId = r['lease_id'] as int;
    final extras = await extrasForLease(leaseId);
    return PeriodContext(
      period: _periodFrom(r),
      lease: _leaseFrom(r, extras, leaseIdOverride: leaseId),
      roomLabel: r['room_label'] as String,
      propertyName: r['property_name'] as String,
      tenantName: r['tenant_name'] as String,
      extras: extras,
    );
  }

  Future<int?> latestOpenPeriodIdForLease(int leaseId) async {
    // 兼容旧调用：改为「当前应操作的账期」（本月优先），避免抄表/优惠打到很早以前的未结期。
    return currentBillingPeriodIdForLease(leaseId);
  }

  /// 对话/抄表/优惠用：优先含今天的未结账期，否则到期日最接近今天的未结账期。
  Future<int?> currentBillingPeriodIdForLease(int leaseId) async {
    final periods = await periodsForLease(leaseId);
    final open = periods.where((p) => p.isOpen).toList();
    if (open.isEmpty) return null;
    final today = dateOnly(DateTime.now());
    for (final p in open) {
      if (!today.isBefore(p.periodStart) && !today.isAfter(p.periodEnd)) {
        return p.id;
      }
    }
    open.sort((a, b) {
      final da = a.dueDate.difference(today).inDays.abs();
      final db = b.dueDate.difference(today).inDays.abs();
      if (da != db) return da.compareTo(db);
      return b.periodStart.compareTo(a.periodStart);
    });
    return open.first.id;
  }

  Future<int> insertMeterReading({
    required int leaseId,
    required String kind,
    required double reading,
    int? periodId,
    String note = '',
    DateTime? recordedAt,
  }) async {
    return (await database).insert('meter_readings', {
      'lease_id': leaseId,
      'kind': kind,
      'reading': reading,
      'recorded_at': (recordedAt ?? DateTime.now()).toIso8601String(),
      'period_id': periodId,
      'note': note,
      ..._newSyncCols(),
    });
  }

  /// 同一账期同一表种只保留一条「本期」读数（覆盖更新）。
  Future<int> upsertPeriodMeterReading({
    required int leaseId,
    required String kind,
    required double reading,
    required int periodId,
    String note = '',
  }) async {
    final db = await database;
    final existing = await db.query(
      'meter_readings',
      where: 'lease_id = ? AND kind = ? AND period_id = ? AND deleted_at IS NULL',
      whereArgs: [leaseId, kind, periodId],
      orderBy: 'recorded_at DESC',
      limit: 1,
    );
    if (existing.isNotEmpty) {
      final id = existing.first['id'] as int;
      await db.update(
        'meter_readings',
        {
          'reading': reading,
          'recorded_at': DateTime.now().toIso8601String(),
          'note': note,
          'deleted_at': null,
          ..._touchSyncCols(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      return id;
    }
    return insertMeterReading(
      leaseId: leaseId,
      kind: kind,
      reading: reading,
      periodId: periodId,
      note: note,
    );
  }

  /// 为账期写入/覆盖「上期+本期」读数对，保证清单能算用量。
  /// [current]/[previous] 可只传一个：未传的一侧沿用本账期已有值或自动推断。
  Future<void> setPeriodMeterPair({
    required int leaseId,
    required String kind,
    required int periodId,
    double? current,
    double? previous,
  }) async {
    final period = await getPeriod(periodId);
    if (period == null) throw StateError('账期不存在');
    if (current == null && previous == null) {
      throw StateError('上期/本期读数至少提供一个');
    }

    final existing = await meterPairForPeriod(leaseId, kind, period);
    var cur = current ?? existing?.current;
    var prev = previous ?? existing?.previous;

    // 只改上期、尚无本期时：用上期占位本期，避免无法落库
    if (cur == null && prev != null) {
      cur = prev;
    }
    if (cur == null) {
      throw StateError('缺少本期读数');
    }

    final db = await database;
    final prevNote = '上期#$periodId';

    // 软删旧读数，便于同步到远端
    final gone = DateTime.now().toUtc().toIso8601String();
    Future<void> softDelete(String where, List<Object?> args) async {
      await db.update(
        'meter_readings',
        {'deleted_at': gone, ..._touchSyncCols()},
        where: '$where AND deleted_at IS NULL',
        whereArgs: args,
      );
    }

    await softDelete(
      'lease_id = ? AND kind = ? AND period_id = ?',
      [leaseId, kind, periodId],
    );
    await softDelete('lease_id = ? AND kind = ? AND note = ?', [
      leaseId,
      kind,
      prevNote,
    ]);
    await softDelete(
      "lease_id = ? AND kind = ? AND note = '上期读数'",
      [leaseId, kind],
    );

    if (prev == null && previous == null) {
      // 自动上期：其他账期的「本期」，或更早读数（排除其它账期的上期标签）
      final prior = await db.query(
        'meter_readings',
        where: "lease_id = ? AND kind = ? AND recorded_at < ? "
            "AND deleted_at IS NULL "
            "AND (note IS NULL OR note NOT LIKE '上期#%')",
        whereArgs: [
          leaseId,
          kind,
          period.periodStart.toIso8601String(),
        ],
        orderBy: 'recorded_at DESC',
        limit: 1,
      );
      if (prior.isNotEmpty) {
        prev = (prior.first['reading'] as num).toDouble();
      }
    }

    if (prev != null) {
      await insertMeterReading(
        leaseId: leaseId,
        kind: kind,
        reading: prev,
        note: prevNote,
        // 时间戳卡在账期起点前，且带专用 note，展示时优先认这个
        recordedAt: period.periodStart.subtract(const Duration(seconds: 1)),
      );
    }
    await insertMeterReading(
      leaseId: leaseId,
      kind: kind,
      reading: cur,
      periodId: periodId,
      note: '本期',
      recordedAt: period.periodEnd.isAfter(DateTime.now())
          ? DateTime.now()
          : period.periodEnd,
    );
  }

  Future<void> deleteInvoicesForPeriod(int periodId) async {
    await (await database).update(
      'invoices',
      {
        'deleted_at': DateTime.now().toUtc().toIso8601String(),
        ..._touchSyncCols(),
      },
      where: 'period_id = ? AND deleted_at IS NULL',
      whereArgs: [periodId],
    );
  }

  Future<List<MeterReading>> recentMeterReadings(int leaseId, {int limit = 20}) async {
    final rows = await (await database).query(
      'meter_readings',
      where: 'lease_id = ? AND deleted_at IS NULL',
      whereArgs: [leaseId],
      orderBy: 'recorded_at DESC',
      limit: limit,
    );
    return rows
        .map(
          (r) => MeterReading(
            id: r['id'] as int,
            leaseId: r['lease_id'] as int,
            kind: r['kind'] as String,
            reading: (r['reading'] as num).toDouble(),
            recordedAt: DateTime.parse(r['recorded_at'] as String),
            periodId: r['period_id'] as int?,
            note: r['note'] as String? ?? '',
          ),
        )
        .toList();
  }

  /// 本期：挂本账期 period_id；上期：优先本账期专用 note「上期#id」（避免被旧读数盖住）。
  Future<MeterPair?> meterPairForPeriod(
    int leaseId,
    String kind,
    RentPeriod period,
  ) async {
    final db = await database;
    final currentRows = await db.query(
      'meter_readings',
      where: 'lease_id = ? AND kind = ? AND period_id = ? AND deleted_at IS NULL',
      whereArgs: [leaseId, kind, period.id],
      orderBy: 'recorded_at DESC',
      limit: 1,
    );
    if (currentRows.isEmpty) {
      return null;
    }
    final currentReading = (currentRows.first['reading'] as num).toDouble();

    final taggedPrev = await db.query(
      'meter_readings',
      where: 'lease_id = ? AND kind = ? AND note = ? AND deleted_at IS NULL',
      whereArgs: [leaseId, kind, '上期#${period.id}'],
      orderBy: 'id DESC',
      limit: 1,
    );
    if (taggedPrev.isNotEmpty) {
      return MeterPair(
        previous: (taggedPrev.first['reading'] as num).toDouble(),
        current: currentReading,
      );
    }

    final currentAt = currentRows.first['recorded_at'] as String;
    final prevRows = await db.query(
      'meter_readings',
      where: "lease_id = ? AND kind = ? AND recorded_at < ? "
          "AND deleted_at IS NULL "
          "AND (note IS NULL OR note NOT LIKE '上期#%')",
      whereArgs: [leaseId, kind, currentAt],
      orderBy: 'recorded_at DESC',
      limit: 1,
    );
    if (prevRows.isEmpty) {
      return MeterPair(previous: currentReading, current: currentReading);
    }
    return MeterPair(
      previous: (prevRows.first['reading'] as num).toDouble(),
      current: currentReading,
    );
  }

  Future<void> upsertDiscount({
    required int periodId,
    required double amount,
    String note = '',
  }) async {
    final db = await database;
    final existing = await db.query(
      'period_adjustments',
      where: "period_id = ? AND type = 'discount'",
      whereArgs: [periodId],
      limit: 1,
    );
    if (amount <= 0) {
      if (existing.isNotEmpty) {
        await db.update(
          'period_adjustments',
          {
            'deleted_at': DateTime.now().toUtc().toIso8601String(),
            'amount': 0,
            ..._touchSyncCols(),
          },
          where: 'id = ?',
          whereArgs: [existing.first['id']],
        );
      }
      return;
    }
    if (existing.isNotEmpty) {
      await db.update(
        'period_adjustments',
        {
          'amount': amount,
          'note': note,
          'deleted_at': null,
          ..._touchSyncCols(),
        },
        where: 'id = ?',
        whereArgs: [existing.first['id']],
      );
      return;
    }
    await db.insert(
      'period_adjustments',
      {
        'period_id': periodId,
        'type': 'discount',
        'amount': amount,
        'note': note,
        ..._newSyncCols(),
      },
    );
  }

  Future<double> discountForPeriod(int periodId) async {
    final rows = await (await database).query(
      'period_adjustments',
      where: "period_id = ? AND type = 'discount' AND deleted_at IS NULL",
      whereArgs: [periodId],
      limit: 1,
    );
    if (rows.isEmpty) return 0;
    return (rows.first['amount'] as num).toDouble();
  }

  Future<String> discountNoteForPeriod(int periodId) async {
    final rows = await (await database).query(
      'period_adjustments',
      where: "period_id = ? AND type = 'discount' AND deleted_at IS NULL",
      whereArgs: [periodId],
      limit: 1,
    );
    if (rows.isEmpty) return '';
    return rows.first['note'] as String? ?? '';
  }

  /// 本月一次性额外费用（非每月附加费）。type 存为 fee:名称，兼容 UNIQUE(period_id, type)。
  static String periodFeeType(String name) => 'fee:${name.trim()}';

  Future<List<({String name, double amount})>> listPeriodFees(int periodId) async {
    final rows = await (await database).query(
      'period_adjustments',
      where: "period_id = ? AND type LIKE 'fee:%' AND deleted_at IS NULL",
      whereArgs: [periodId],
      orderBy: 'id ASC',
    );
    return rows.map((r) {
      final type = '${r['type']}';
      final name = type.startsWith('fee:')
          ? type.substring(4)
          : ('${r['note']}'.trim().isEmpty ? '额外费用' : '${r['note']}');
      return (name: name, amount: (r['amount'] as num).toDouble());
    }).toList();
  }

  Future<void> upsertPeriodFee({
    required int periodId,
    required String name,
    required double amount,
  }) async {
    final n = name.trim();
    if (n.isEmpty) throw StateError('费用名称不能为空');
    final type = periodFeeType(n);
    final db = await database;
    final existing = await db.query(
      'period_adjustments',
      where: 'period_id = ? AND type = ?',
      whereArgs: [periodId, type],
      limit: 1,
    );
    if (amount <= 0) {
      if (existing.isNotEmpty) {
        await db.update(
          'period_adjustments',
          {
            'deleted_at': DateTime.now().toUtc().toIso8601String(),
            'amount': 0,
            ..._touchSyncCols(),
          },
          where: 'id = ?',
          whereArgs: [existing.first['id']],
        );
      }
      return;
    }
    if (existing.isNotEmpty) {
      await db.update(
        'period_adjustments',
        {
          'amount': amount,
          'note': n,
          'deleted_at': null,
          ..._touchSyncCols(),
        },
        where: 'id = ?',
        whereArgs: [existing.first['id']],
      );
      return;
    }
    await db.insert(
      'period_adjustments',
      {
        'period_id': periodId,
        'type': type,
        'amount': amount,
        'note': n,
        ..._newSyncCols(),
      },
    );
  }

  Future<void> removePeriodFee({
    required int periodId,
    required String name,
  }) async {
    await upsertPeriodFee(periodId: periodId, name: name, amount: 0);
  }

  Future<int> insertInvoice({
    required int periodId,
    required double total,
    required String linesJson,
  }) async {
    return (await database).insert('invoices', {
      'period_id': periodId,
      'total': total,
      'lines_json': linesJson,
      'issued_at': DateTime.now().toIso8601String(),
      ..._newSyncCols(),
    });
  }

  Future<StoredInvoice?> latestInvoiceForPeriod(int periodId) async {
    final rows = await (await database).query(
      'invoices',
      where: 'period_id = ? AND deleted_at IS NULL',
      whereArgs: [periodId],
      orderBy: 'id DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    final list = (jsonDecode(r['lines_json'] as String) as List)
        .map((e) => BillLine.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    return StoredInvoice(
      id: r['id'] as int,
      periodId: r['period_id'] as int,
      total: (r['total'] as num).toDouble(),
      issuedAt: DateTime.parse(r['issued_at'] as String),
      lines: list,
    );
  }

  Future<void> updatePeriodAmountStatus(
    int periodId, {
    required double amount,
    required String status,
  }) async {
    await (await database).update(
      'rent_periods',
      {'amount': amount, 'status': status, ..._touchSyncCols()},
      where: 'id = ?',
      whereArgs: [periodId],
    );
  }

  Lease _leaseFrom(
    Map<String, Object?> r,
    List<LeaseExtraItem> extras, {
    int? leaseIdOverride,
  }) {
    final id = leaseIdOverride ?? (r['id'] as int? ?? r['lease_id'] as int);
    final status = (r['lease_status'] as String?) ?? (r['status'] as String);
    return Lease(
      id: id,
      roomId: r['room_id'] as int,
      tenantId: r['tenant_id'] as int,
      startDate: parseYmd(r['start_date'] as String)!,
      endDate: parseYmd(r['end_date'] as String?),
      rentDueDay: r['rent_due_day'] as int,
      baseRent: (r['base_rent'] as num).toDouble(),
      deposit: (r['deposit'] as num).toDouble(),
      status: status,
      electricPrice: (r['electric_price'] as num?)?.toDouble() ?? 0,
      waterPrice: (r['water_price'] as num?)?.toDouble() ?? 0,
      gasPrice: (r['gas_price'] as num?)?.toDouble() ?? 0,
      extras: extras,
      fixedExtra: (r['fixed_extra'] as num?)?.toDouble() ?? 0,
      fixedExtraLabel: (r['fixed_extra_label'] as String?) ?? '固定杂费',
    );
  }

  Tenant _tenantFrom(Map<String, Object?> r) => Tenant(
        id: r['id'] as int,
        name: r['name'] as String,
        phone: r['phone'] as String,
      );

  RentPeriod _periodFrom(Map<String, Object?> r) => RentPeriod(
        id: r['id'] as int,
        leaseId: r['lease_id'] as int,
        periodStart: parseYmd(r['period_start'] as String)!,
        periodEnd: parseYmd(r['period_end'] as String)!,
        dueDate: parseYmd(r['due_date'] as String)!,
        amount: (r['amount'] as num).toDouble(),
        status: r['status'] as String,
        remark: '${r['remark'] ?? ''}',
      );

  Future<void> updatePeriodRemark({
    required int periodId,
    required String remark,
  }) async {
    await (await database).update(
      'rent_periods',
      {
        'remark': remark.trim(),
        ..._touchSyncCols(),
      },
      where: 'id = ?',
      whereArgs: [periodId],
    );
  }

  // --- chat sessions ---

  Future<List<ChatSession>> listChatSessions({
    String kind = kChatKindAgent,
    String? refKey,
  }) async {
    final rows = await (await database).query(
      'chat_sessions',
      where: refKey == null ? 'kind = ?' : 'kind = ? AND ref_key = ?',
      whereArgs: refKey == null ? [kind] : [kind, refKey],
      orderBy: 'updated_at DESC',
    );
    return rows.map(_sessionFrom).toList();
  }

  Future<ChatSession?> getChatSession(String id) async {
    final rows = await (await database).query(
      'chat_sessions',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _sessionFrom(rows.first);
  }

  Future<void> upsertChatSession(ChatSession session) async {
    await (await database).insert(
      'chat_sessions',
      {
        'id': session.id,
        'title': session.title,
        'sticky_json': session.sticky.encode(),
        'created_at': session.createdAt.toIso8601String(),
        'updated_at': session.updatedAt.toIso8601String(),
        'kind': session.kind,
        'ref_key': session.refKey,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 清空某类会话（找 AI 或某笔记下的 AI）。保留 [preserveSessionId] 时先不动它再删其余。
  Future<int> deleteAllChatSessions({
    String kind = kChatKindAgent,
    String? refKey,
    String? preserveSessionId,
  }) async {
    final list = await listChatSessions(kind: kind, refKey: refKey);
    var n = 0;
    for (final s in list) {
      if (preserveSessionId != null && s.id == preserveSessionId) continue;
      await deleteChatSession(s.id);
      n++;
    }
    return n;
  }

  Future<void> updateChatSessionSticky(String id, SessionSticky sticky) async {
    await (await database).update(
      'chat_sessions',
      {
        'sticky_json': sticky.encode(),
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> updateChatSessionTitle(String id, String title) async {
    await (await database).update(
      'chat_sessions',
      {
        'title': title,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> touchChatSession(String id) async {
    await (await database).update(
      'chat_sessions',
      {'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteChatSession(String id) async {
    final db = await database;
    await db.delete('chat_messages', where: 'session_id = ?', whereArgs: [id]);
    await db.delete('chat_sessions', where: 'id = ?', whereArgs: [id]);
  }

  /// 滚动清理聊天占用：按会话数/每会话条数裁剪，不按「自然月」一刀切。
  /// [preserveSessionId] 当前正在用的会话不会被删。
  Future<ChatPruneReport> pruneChatStorage({
    String? preserveSessionId,
    String kind = kChatKindAgent,
    String? refKey,
    int maxSessions = 40,
    int maxMessagesPerSession = 250,
  }) async {
    final db = await database;
    var deletedSessions = 0;
    var trimmedMessages = 0;

    // 会话按 updated_at DESC；保留最近若干个，并始终保住当前会话
    final sessions = await listChatSessions(kind: kind, refKey: refKey);
    final keep = <String>{};
    for (final s in sessions) {
      if (keep.length >= maxSessions) break;
      keep.add(s.id);
    }
    if (preserveSessionId != null) keep.add(preserveSessionId);
    for (final s in sessions) {
      if (keep.contains(s.id)) continue;
      await deleteChatSession(s.id);
      deletedSessions++;
    }

    final remaining = await listChatSessions(kind: kind, refKey: refKey);
    for (final s in remaining) {
      final countRows = await db.rawQuery(
        'SELECT COUNT(*) AS c FROM chat_messages WHERE session_id = ?',
        [s.id],
      );
      final count = (countRows.first['c'] as num?)?.toInt() ?? 0;
      if (count <= maxMessagesPerSession) continue;

      final overflow = count - maxMessagesPerSession;
      await db.rawDelete(
        '''
        DELETE FROM chat_messages WHERE id IN (
          SELECT id FROM chat_messages
          WHERE session_id = ?
          ORDER BY id ASC
          LIMIT ?
        )
        ''',
        [s.id, overflow],
      );
      trimmedMessages += overflow;

      final sticky = s.sticky;
      const tip = '（较早闲聊已自动清理，关键信息仍记在便签里）';
      if (sticky.summary == null || !sticky.summary!.contains('已自动清理')) {
        sticky.summary = (sticky.summary == null || sticky.summary!.isEmpty)
            ? tip
            : '${sticky.summary}\n$tip';
        await updateChatSessionSticky(s.id, sticky);
      }
    }

    return ChatPruneReport(
      deletedSessions: deletedSessions,
      trimmedMessages: trimmedMessages,
    );
  }

  Future<List<StoredChatMessage>> listChatMessages(String sessionId) async {
    final rows = await (await database).query(
      'chat_messages',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'id ASC',
    );
    return rows.map(_messageFrom).toList();
  }

  Future<int> insertChatMessage(StoredChatMessage m) async {
    return (await database).insert('chat_messages', {
      'session_id': m.sessionId,
      'role': m.role.name,
      'text': m.text,
      'pending_json': m.pending == null
          ? null
          : jsonEncode({
              'id': m.pending!.id,
              'tool': m.pending!.tool,
              'args': m.pending!.args,
              'summary': m.pending!.summary,
            }),
      'confirmed': m.confirmed == null
          ? null
          : (m.confirmed! ? 1 : 0),
      'created_at': m.createdAt.toIso8601String(),
    });
  }

  Future<void> updateChatMessageConfirmation({
    required int id,
    required bool confirmed,
  }) async {
    await (await database).update(
      'chat_messages',
      {'confirmed': confirmed ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  ChatSession _sessionFrom(Map<String, Object?> r) => ChatSession(
        id: r['id'] as String,
        title: r['title'] as String,
        sticky: SessionSticky.decode(r['sticky_json'] as String?),
        createdAt: DateTime.parse(r['created_at'] as String),
        updatedAt: DateTime.parse(r['updated_at'] as String),
        kind: (r['kind'] as String?) ?? kChatKindAgent,
        refKey: r['ref_key'] as String?,
      );

  StoredChatMessage _messageFrom(Map<String, Object?> r) {
    PendingAction? pending;
    final raw = r['pending_json'] as String?;
    if (raw != null && raw.isNotEmpty) {
      try {
        final j = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        pending = PendingAction(
          id: j['id'] as String,
          tool: j['tool'] as String,
          args: Map<String, dynamic>.from(j['args'] as Map? ?? {}),
          summary: j['summary'] as String? ?? '',
        );
      } catch (_) {}
    }
    final conf = r['confirmed'] as int?;
    return StoredChatMessage(
      id: r['id'] as int,
      sessionId: r['session_id'] as String,
      role: ChatRole.values.firstWhere(
        (e) => e.name == r['role'],
        orElse: () => ChatRole.assistant,
      ),
      text: r['text'] as String,
      pending: pending,
      confirmed: conf == null ? null : conf == 1,
      createdAt: DateTime.parse(r['created_at'] as String),
    );
  }

  Note _noteFrom(Map<String, Object?> r) {
    List<String> sources = const [];
    final raw = r['source_note_uuids'] as String? ?? '[]';
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        sources = list.map((e) => '$e').where((s) => s.isNotEmpty).toList();
      }
    } catch (_) {}
    DateTime? parseTs(Object? v) {
      if (v == null) return null;
      final s = '$v'.trim();
      if (s.isEmpty) return null;
      return DateTime.tryParse(s);
    }

    return Note(
      id: r['id'] as int,
      uuid: r['uuid'] as String? ?? '',
      kind: r['kind'] as String? ?? kNoteKindThought,
      title: r['title'] as String? ?? '',
      body: r['body'] as String? ?? '',
      format: r['format'] as String? ?? kNoteFormatPlain,
      scheduleAt: parseTs(r['schedule_at']),
      scheduleEndAt: parseTs(r['schedule_end_at']),
      allDay: (r['all_day'] as int?) == 1 || r['all_day'] == true,
      remindAt: parseTs(r['remind_at']),
      recurFreq: r['recur_freq'] as String? ?? '',
      recurInterval: (r['recur_interval'] as int?) ?? 1,
      recurByday: r['recur_byday'] as String?,
      recurUntil: parseTs(r['recur_until']),
      recurCount: r['recur_count'] as int?,
      remindOffsetMin: (r['remind_offset_min'] as int?) ?? 0,
      recurExceptions: RecurExceptions.parse(r['recur_exceptions']),
      listingStatus: r['listing_status'] as String? ?? kListingDraft,
      listedAt: parseTs(r['listed_at']),
      city: r['city'] as String? ?? '',
      coverUrl: r['cover_url'] as String? ?? '',
      coverThumbUrl: r['cover_thumb_url'] as String? ?? '',
      parentUuid: r['parent_uuid'] as String?,
      sortOrder: (r['sort_order'] as int?) ?? 0,
      pinnedAt: parseTs(r['pinned_at']),
      completedAt: parseTs(r['completed_at']),
      completedOccurrences:
          parseCompletedOccurrences(r['completed_occurrences']),
      sourceNoteUuids: sources,
      defaultCatalogSnap: parseDefaultCatalogSnap(r['default_catalog_snap']),
      createdAt: parseTs(r['created_at']) ??
          parseTs(r['updated_at']) ??
          DateTime.now().toUtc(),
      updatedAt: parseTs(r['updated_at']) ?? DateTime.now().toUtc(),
    );
  }

  Future<List<Note>> listNotes({String? kind}) async {
    final where = StringBuffer('deleted_at IS NULL');
    final args = <Object?>[];
    if (kind != null && kind.trim().isNotEmpty) {
      where.write(' AND kind = ?');
      args.add(kind.trim());
    }
    final rows = await (await database).query(
      'notes',
      where: where.toString(),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'updated_at DESC, id DESC',
    );
    return rows.map(_noteFrom).toList();
  }

  /// 用户曾删除过的默认践行目录 id（看软删条上的 `default:` 来源标记）。
  Future<Set<String>> deletedDefaultPracticeIds() async {
    final rows = await (await database).query(
      'notes',
      columns: ['source_note_uuids'],
      where: 'deleted_at IS NOT NULL AND kind = ?',
      whereArgs: const [kNoteKindPractice],
    );
    final out = <String>{};
    for (final r in rows) {
      final raw = r['source_note_uuids'] as String? ?? '[]';
      try {
        final list = jsonDecode(raw);
        if (list is! List) continue;
        for (final e in list) {
          final id = defaultPracticeIdFromSourceKey('$e');
          if (id != null) out.add(id);
        }
      } catch (_) {}
    }
    return out;
  }

  Future<Note?> noteById(int id) async {
    final rows = await (await database).query(
      'notes',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _noteFrom(rows.first);
  }

  Future<Note?> noteByUuid(String uuid) async {
    final rows = await (await database).query(
      'notes',
      where: 'uuid = ? AND deleted_at IS NULL',
      whereArgs: [uuid],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _noteFrom(rows.first);
  }

  Future<int> insertNote({
    required String kind,
    String title = '',
    required String body,
    String format = kNoteFormatPlain,
    DateTime? scheduleAt,
    DateTime? scheduleEndAt,
    bool allDay = false,
    DateTime? remindAt,
    String recurFreq = '',
    int recurInterval = 1,
    String? recurByday,
    DateTime? recurUntil,
    int? recurCount,
    int remindOffsetMin = 0,
    RecurExceptions recurExceptions = RecurExceptions.empty,
    String listingStatus = kListingDraft,
    DateTime? listedAt,
    String city = '',
    String coverUrl = '',
    String coverThumbUrl = '',
    String? parentUuid,
    int sortOrder = 0,
    List<String> sourceNoteUuids = const [],
    Map<String, dynamic>? defaultCatalogSnap,
  }) async {
    return (await database).insert('notes', {
      'kind': kind,
      'title': title,
      'body': body,
      'format': format,
      'schedule_at': scheduleAt?.toUtc().toIso8601String(),
      'schedule_end_at': scheduleEndAt?.toUtc().toIso8601String(),
      'all_day': allDay ? 1 : 0,
      'remind_at': remindAt?.toUtc().toIso8601String(),
      'recur_freq': recurFreq,
      'recur_interval': recurInterval < 1 ? 1 : recurInterval,
      'recur_byday': recurByday,
      'recur_until': recurUntil?.toUtc().toIso8601String(),
      'recur_count': recurCount,
      'remind_offset_min': remindOffsetMin < 0 ? 0 : remindOffsetMin,
      'recur_exceptions': RecurExceptions.encode(recurExceptions),
      'listing_status': listingStatus,
      'listed_at': listedAt?.toUtc().toIso8601String(),
      'city': city.trim(),
      'cover_url': coverUrl.trim(),
      'cover_thumb_url': coverThumbUrl.trim(),
      'parent_uuid': parentUuid,
      'sort_order': sortOrder,
      'source_note_uuids': jsonEncode(sourceNoteUuids),
      'default_catalog_snap': encodeDefaultCatalogSnap(defaultCatalogSnap),
      ..._newSyncCols(),
    });
  }

  Future<void> updateNote({
    required int id,
    String? kind,
    String? title,
    String? body,
    String? format,
    DateTime? scheduleAt,
    bool clearScheduleAt = false,
    DateTime? scheduleEndAt,
    bool clearScheduleEndAt = false,
    bool? allDay,
    DateTime? remindAt,
    bool clearRemindAt = false,
    String? recurFreq,
    RecurExceptions? recurExceptions,
    int? recurInterval,
    String? recurByday,
    bool clearRecurByday = false,
    DateTime? recurUntil,
    bool clearRecurUntil = false,
    int? recurCount,
    bool clearRecurCount = false,
    int? remindOffsetMin,
    String? listingStatus,
    DateTime? listedAt,
    bool clearListedAt = false,
    String? city,
    String? coverUrl,
    bool clearCoverUrl = false,
    String? coverThumbUrl,
    bool clearCoverThumbUrl = false,
    String? parentUuid,
    bool clearParentUuid = false,
    int? sortOrder,
    DateTime? pinnedAt,
    bool clearPinnedAt = false,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    List<PracticeOccurrenceCompletion>? completedOccurrences,
    List<String>? sourceNoteUuids,
    Map<String, dynamic>? defaultCatalogSnap,
    bool clearDefaultCatalogSnap = false,
  }) async {
    final patch = <String, Object?>{..._touchSyncCols()};
    if (kind != null) patch['kind'] = kind;
    if (title != null) patch['title'] = title;
    if (body != null) patch['body'] = body;
    if (format != null) patch['format'] = format;
    if (clearScheduleAt) {
      patch['schedule_at'] = null;
    } else if (scheduleAt != null) {
      patch['schedule_at'] = scheduleAt.toUtc().toIso8601String();
    }
    if (clearScheduleEndAt) {
      patch['schedule_end_at'] = null;
    } else if (scheduleEndAt != null) {
      patch['schedule_end_at'] = scheduleEndAt.toUtc().toIso8601String();
    }
    if (allDay != null) patch['all_day'] = allDay ? 1 : 0;
    if (clearRemindAt) {
      patch['remind_at'] = null;
    } else if (remindAt != null) {
      patch['remind_at'] = remindAt.toUtc().toIso8601String();
    }
    if (recurExceptions != null) {
      patch['recur_exceptions'] = RecurExceptions.encode(recurExceptions);
    }
    if (recurFreq != null) patch['recur_freq'] = recurFreq;
    if (recurInterval != null) {
      patch['recur_interval'] = recurInterval < 1 ? 1 : recurInterval;
    }
    if (clearRecurByday) {
      patch['recur_byday'] = null;
    } else if (recurByday != null) {
      patch['recur_byday'] = recurByday;
    }
    if (clearRecurUntil) {
      patch['recur_until'] = null;
    } else if (recurUntil != null) {
      patch['recur_until'] = recurUntil.toUtc().toIso8601String();
    }
    if (clearRecurCount) {
      patch['recur_count'] = null;
    } else if (recurCount != null) {
      patch['recur_count'] = recurCount;
    }
    if (remindOffsetMin != null) {
      patch['remind_offset_min'] = remindOffsetMin < 0 ? 0 : remindOffsetMin;
    }
    if (listingStatus != null) patch['listing_status'] = listingStatus;
    if (clearListedAt) {
      patch['listed_at'] = null;
    } else if (listedAt != null) {
      patch['listed_at'] = listedAt.toUtc().toIso8601String();
    }
    if (city != null) patch['city'] = city.trim();
    if (clearCoverUrl) {
      patch['cover_url'] = '';
    } else if (coverUrl != null) {
      patch['cover_url'] = coverUrl.trim();
    }
    if (clearCoverThumbUrl) {
      patch['cover_thumb_url'] = '';
    } else if (coverThumbUrl != null) {
      patch['cover_thumb_url'] = coverThumbUrl.trim();
    }
    if (clearParentUuid) {
      patch['parent_uuid'] = null;
    } else if (parentUuid != null) {
      patch['parent_uuid'] = parentUuid;
    }
    if (sortOrder != null) patch['sort_order'] = sortOrder;
    if (clearPinnedAt) {
      patch['pinned_at'] = null;
    } else if (pinnedAt != null) {
      patch['pinned_at'] = pinnedAt.toUtc().toIso8601String();
    }
    if (clearCompletedAt) {
      patch['completed_at'] = null;
    } else if (completedAt != null) {
      patch['completed_at'] = completedAt.toUtc().toIso8601String();
    }
    if (completedOccurrences != null) {
      patch['completed_occurrences'] =
          encodeCompletedOccurrences(completedOccurrences);
    }
    if (sourceNoteUuids != null) {
      patch['source_note_uuids'] = jsonEncode(sourceNoteUuids);
    }
    if (clearDefaultCatalogSnap) {
      patch['default_catalog_snap'] = null;
    } else if (defaultCatalogSnap != null) {
      patch['default_catalog_snap'] = encodeDefaultCatalogSnap(defaultCatalogSnap);
    }
    await (await database).update(
      'notes',
      patch,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteNote(int id) async {
    await (await database).update(
      'notes',
      {
        'deleted_at': DateTime.now().toUtc().toIso8601String(),
        ..._touchSyncCols(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> setNoteListed(int id, {required bool listed, String? city}) async {
    await updateNote(
      id: id,
      listingStatus: listed ? kListingListed : kListingDraft,
      listedAt: listed ? DateTime.now().toUtc() : null,
      clearListedAt: !listed,
      city: city,
    );
  }

  Future<void> upsertArticleRead({
    required String noteUuid,
    required String title,
    required String body,
    required String format,
    String city = '',
    String coverUrl = '',
    String ownerId = '',
    String scope = kArticleReadScopeGuest,
    DateTime? lastReadAt,
  }) async {
    final sc = scope.trim().isEmpty ? kArticleReadScopeGuest : scope.trim();
    final at = (lastReadAt ?? DateTime.now()).toUtc().toIso8601String();
    final db = await database;
    await db.insert(
      'article_reads',
      {
        'scope': sc,
        'note_uuid': noteUuid,
        'title': title,
        'body': body,
        'format': format,
        'city': city,
        'cover_url': coverUrl.trim(),
        'owner_id': ownerId,
        'last_read_at': at,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 用云端列表覆盖指定用户本机缓存（不碰游客桶）。
  Future<void> replaceUserArticleReads({
    required String userId,
    required List<ArticleReadRecord> items,
  }) async {
    final uid = userId.trim();
    if (uid.isEmpty) return;
    final db = await database;
    await db.delete(
      'article_reads',
      where: 'scope = ?',
      whereArgs: [uid],
    );
    final batch = db.batch();
    for (final r in items) {
      if (r.noteUuid.trim().isEmpty) continue;
      batch.insert(
        'article_reads',
        {
          'scope': uid,
          'note_uuid': r.noteUuid,
          'title': r.title,
          'body': r.body,
          'format': r.format,
          'city': r.city,
          'cover_url': r.coverUrl.trim(),
          'owner_id': r.ownerId,
          'last_read_at': r.lastReadAt.toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<ArticleReadRecord>> listArticleReads({
    String scope = kArticleReadScopeGuest,
    int limit = 100,
  }) async {
    final sc = scope.trim().isEmpty ? kArticleReadScopeGuest : scope.trim();
    final rows = await (await database).query(
      'article_reads',
      where: 'scope = ?',
      whereArgs: [sc],
      orderBy: 'last_read_at DESC',
      limit: limit,
    );
    return rows.map((r) {
      return ArticleReadRecord(
        noteUuid: r['note_uuid'] as String? ?? '',
        title: r['title'] as String? ?? '',
        body: r['body'] as String? ?? '',
        format: r['format'] as String? ?? kNoteFormatPlain,
        city: r['city'] as String? ?? '',
        coverUrl: r['cover_url'] as String? ?? '',
        ownerId: r['owner_id'] as String? ?? '',
        lastReadAt: DateTime.tryParse(r['last_read_at'] as String? ?? '') ??
            DateTime.now().toUtc(),
      );
    }).toList();
  }

  Future<ArticleReadRecord?> latestArticleRead({
    String scope = kArticleReadScopeGuest,
  }) async {
    final list = await listArticleReads(scope: scope, limit: 1);
    return list.isEmpty ? null : list.first;
  }

  Future<void> deleteArticleRead({
    required String noteUuid,
    required String scope,
  }) async {
    final nid = noteUuid.trim();
    final sc = scope.trim().isEmpty ? kArticleReadScopeGuest : scope.trim();
    if (nid.isEmpty) return;
    await (await database).delete(
      'article_reads',
      where: 'scope = ? AND note_uuid = ?',
      whereArgs: [sc, nid],
    );
  }
}
