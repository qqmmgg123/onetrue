import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/baked_env.dart';
import '../data/app_database.dart';
import '../domain/models.dart';
import 'sync_settings.dart';

class SyncReport {
  SyncReport({
    this.pushed = 0,
    this.pulled = 0,
    this.skipped = 0,
    this.error,
  });

  int pushed;
  int pulled;
  int skipped;
  String? error;

  bool get ok => error == null;
}

typedef SyncProgress = void Function(String message);

bool _isMissingCoverThumbColumn(Object e) {
  final s = '$e';
  return s.contains('cover_thumb_url') ||
      s.contains('PGRST204') ||
      s.contains('42703');
}

const _kArticleSelect =
    'id, title, body, format, city, cover_url, cover_thumb_url, listed_at, owner_id, '
    'parent_uuid, sort_order, '
    'note_stats(view_count, recommend_count, comment_count)';

const _kArticleSelectLegacy =
    'id, title, body, format, city, cover_url, listed_at, owner_id, '
    'parent_uuid, sort_order, '
    'note_stats(view_count, recommend_count, comment_count)';

/// 待上传的本地行（表名 + 本地 id）。
typedef SyncRef = ({String table, int id});

/// 服务端权威同步：本地 SQLite 仅缓存。
/// 通过 Supabase PostgREST 同步 `notes`（RLS 按 auth.uid）。
class SyncService {
  SyncService({
    AppDatabase? db,
    SyncSettings? settings,
  })  : _db = db ?? AppDatabase.instance,
        _settings = settings ?? SyncSettings.instance;

  final AppDatabase _db;
  final SyncSettings _settings;

  /// 互斥：同时只跑一路推/拉。
  static Completer<void>? _lock;
  static bool _abortFlag = false;

  bool get _aborted => _abortFlag;

  static const _syncOrder = ['notes'];

  SupabaseClient get _client {
    if (!BakedEnv.hasSupabase) {
      throw StateError('未配置 Supabase，无法同步');
    }
    return Supabase.instance.client;
  }

  /// 打开/回前台/刷新：只拉「当前登录用户」笔记覆盖本地缓存。
  Future<SyncReport> refreshMyCache({
    bool forceFull = false,
    SyncProgress? onProgress,
  }) async {
    void tip(String m) => onProgress?.call(m);
    tip('检查同步配置…');
    await _settings.load();
    if (!_settings.configured) {
      return SyncReport(error: 'sync_disabled');
    }

    if (_lock != null) {
      tip('等待上一次同步结束…');
      await _lock!.future;
    }

    final held = Completer<void>();
    _lock = held;
    _abortFlag = false;
    final report = SyncReport();
    try {
      await _db.database;
      tip('连接云端…');

      final since = await _db.getSyncState('last_sync_at');
      var full = forceFull || since == null || since.isEmpty;
      if (!full) {
        final t = DateTime.tryParse(since);
        if (t == null ||
            DateTime.now().toUtc().difference(t.toUtc()).inDays >= 7) {
          full = true;
        }
      }
      tip(full ? '下载我的笔记（全量）…' : '下载我的笔记（增量）…');
      report.pulled = await _pullRemote(
        full: full,
        onProgress: tip,
      );
      await _db.setSyncState(
        'last_sync_at',
        DateTime.now().toUtc().toIso8601String(),
      );
      tip('刷新完成');
    } catch (e, st) {
      debugPrint('refreshMyCache failed: $e\n$st');
      report.error = '$e';
      tip('刷新失败');
    } finally {
      if (identical(_lock, held)) {
        _lock = null;
      }
      _abortFlag = false;
      held.complete();
    }
    return report;
  }

  /// 业务写入后：按行直推（仅 notes）。
  Future<SyncReport> pushLocalRows(
    List<SyncRef> refs, {
    SyncProgress? onProgress,
  }) async {
    void tip(String m) => onProgress?.call(m);
    await _settings.load();
    if (!_settings.configured) {
      return SyncReport(error: '未登录或未配置同步，无法保存到云端');
    }
    final noteRefs = refs.where((r) => r.table == 'notes').toList();
    if (noteRefs.isEmpty) return SyncReport();

    if (_lock != null) {
      await _lock!.future;
    }
    final held = Completer<void>();
    _lock = held;
    _abortFlag = false;
    final report = SyncReport();
    try {
      tip('上传…');
      final ordered = _orderedUnique(noteRefs);
      var failed = 0;
      for (final ref in ordered) {
        if (_aborted) break;
        tip('上传笔记…');
        // 1=已推 0=LWW跳过（远程不旧） -1=失败
        final code = await _upsertLocalById(ref.id);
        if (code > 0) {
          report.pushed++;
        } else if (code == 0) {
          report.skipped++;
        } else {
          failed++;
          report.skipped++;
        }
      }
      if (failed > 0 && report.pushed == 0) {
        report.error = '部分数据未能上传，请稍后重试';
      }
      tip('上传完成');
    } catch (e, st) {
      debugPrint('pushLocalRows failed: $e\n$st');
      report.error = '$e';
    } finally {
      if (identical(_lock, held)) {
        _lock = null;
      }
      _abortFlag = false;
      held.complete();
    }
    return report;
  }

  /// 登录认领：上传全部本地笔记。
  Future<SyncReport> uploadAllLocal({SyncProgress? onProgress}) async {
    final refs = <SyncRef>[];
    final db = await _db.database;
    for (final table in _syncOrder) {
      final rows = await db.query(table, columns: ['id']);
      for (final r in rows) {
        refs.add((table: table, id: r['id'] as int));
      }
    }
    onProgress?.call('上传本机数据（${refs.length} 条）…');
    return pushLocalRows(refs, onProgress: onProgress);
  }

  /// 兼容旧调用：房源树已不再同步，返回空。
  Future<List<SyncRef>> refsForLease(int leaseId) async => const [];

  /// 兼容旧调用：账期树已不再同步，返回空。
  Future<List<SyncRef>> refsForPeriod(int periodId) async => const [];

  List<SyncRef> _orderedUnique(List<SyncRef> refs) {
    final seen = <String>{};
    final list = <SyncRef>[];
    for (final r in refs) {
      final key = '${r.table}:${r.id}';
      if (seen.add(key)) list.add(r);
    }
    list.sort((a, b) => a.id.compareTo(b.id));
    return list;
  }

  /// 比较 updated_at：正数表示 a 更新。
  int _cmpUpdated(Object? a, Object? b) {
    final da = DateTime.tryParse('${_normalizeRemote(a) ?? ''}');
    final db = DateTime.tryParse('${_normalizeRemote(b) ?? ''}');
    if (da == null && db == null) return 0;
    if (da == null) return -1;
    if (db == null) return 1;
    return da.toUtc().compareTo(db.toUtc());
  }

  /// 按 uuid 上传；远程已更新且不旧于本地则跳过，避免归户/离线把远端新数据打旧。
  /// 返回：1 已推送，0 跳过（远程更新或不需传），-1 失败。
  Future<int> _upsertLocalById(int localId) async {
    final rows = await (await _db.database).query(
      'notes',
      where: 'id = ?',
      whereArgs: [localId],
      limit: 1,
    );
    if (rows.isEmpty) return -1;
    final payload = await _toRemotePayload(rows.first);
    if (payload == null) return -1;
    final uuid = '${payload['id']}';
    final localUpdated = payload['updated_at'];

    try {
      final remote = await _client
          .from('notes')
          .select()
          .eq('id', uuid)
          .maybeSingle();
      if (remote != null) {
        final remoteUpdated = remote['updated_at'];
        // 远程 >= 本地：保留远程，并回写本地缓存（防重复/混乱）
        if (_cmpUpdated(remoteUpdated, localUpdated) >= 0) {
          await _applyRemoteRow(
            Map<String, dynamic>.from(remote),
            force: true,
          );
          return 0;
        }
      }
    } catch (e) {
      debugPrint('upsert LWW check failed for $uuid: $e');
    }

    try {
      await _client.from('notes').upsert(payload);
    } catch (e) {
      // Schema cache 未含 cover_thumb_url 时，仍推送封面原图，避免整单失败。
      if (_isMissingCoverThumbColumn(e) &&
          payload.containsKey('cover_thumb_url')) {
        final slim = Map<String, Object?>.from(payload)
          ..remove('cover_thumb_url');
        await _client.from('notes').upsert(slim);
      } else {
        rethrow;
      }
    }
    return 1;
  }

  Future<int> _pullRemote({
    bool full = false,
    SyncProgress? onProgress,
  }) async {
    final since = full ? null : await _db.getSyncState('last_sync_at');
    onProgress?.call(full ? '下载笔记…' : '检查线上笔记更新…');

    var query = _client.from('notes').select().eq('owner_id', _settings.ownerId);
    if (since != null && since.isNotEmpty) {
      final cursor = DateTime.tryParse(since)?.toUtc();
      if (cursor != null) {
        final sinceAdj = cursor.subtract(const Duration(minutes: 2));
        query = query.gt('updated_at', sinceAdj.toIso8601String());
      }
    }
    final rows = await query.order('updated_at', ascending: true);
    var count = 0;
    for (final row in rows as List) {
      if (_aborted) break;
      final map = Map<String, dynamic>.from(row as Map);
      final applied = await _applyRemoteRow(map);
      if (applied) count++;
    }
    if (count > 0) {
      onProgress?.call('已更新笔记 $count 条');
    }
    return count;
  }

  Object? _normalizeRemote(Object? v) {
    if (v == null) return null;
    if (v is DateTime) return v.toUtc().toIso8601String();
    if (v is BigInt) return v.toInt();
    return v;
  }

  Future<Map<String, dynamic>?> _toRemotePayload(
    Map<String, Object?> row,
  ) async {
    final uuid = row['uuid'] as String?;
    if (uuid == null || uuid.isEmpty) return null;
    final updatedAt = row['updated_at'] as String? ??
        DateTime.now().toUtc().toIso8601String();
    final createdAt = row['created_at'] as String? ?? updatedAt;

    Object? sourceUuids = row['source_note_uuids'] ?? '[]';
    if (sourceUuids is String) {
      try {
        sourceUuids = jsonDecode(sourceUuids);
      } catch (_) {
        sourceUuids = [];
      }
    }

    Object? catalogSnap = row['default_catalog_snap'];
    if (catalogSnap is String) {
      final s = catalogSnap.trim();
      if (s.isEmpty || s == 'null') {
        catalogSnap = null;
      } else {
        try {
          catalogSnap = jsonDecode(s);
        } catch (_) {
          catalogSnap = null;
        }
      }
    }

    return {
      'id': uuid,
      'created_at': createdAt,
      'updated_at': updatedAt,
      'deleted_at': row['deleted_at'],
      'owner_id': _settings.ownerId,
      'kind': row['kind'] ?? 'thought',
      'title': row['title'] ?? '',
      'body': row['body'] ?? '',
      'format': row['format'] ?? 'plain',
      'schedule_at': row['schedule_at'],
      'schedule_end_at': row['schedule_end_at'],
      'all_day': () {
        final v = row['all_day'];
        if (v is bool) return v;
        if (v is int) return v == 1;
        return false;
      }(),
      'remind_at': row['remind_at'],
      'recur_freq': row['recur_freq'] ?? '',
      'recur_interval': row['recur_interval'] ?? 1,
      'recur_byday': row['recur_byday'],
      'recur_until': row['recur_until'],
      'recur_count': row['recur_count'],
      'remind_offset_min': row['remind_offset_min'] ?? 0,
      'recur_exceptions': () {
        final raw = row['recur_exceptions'];
        if (raw == null) return <String, dynamic>{};
        if (raw is Map) return Map<String, dynamic>.from(raw);
        if (raw is String) {
          final s = raw.trim();
          if (s.isEmpty || s == 'null') return <String, dynamic>{};
          try {
            final d = jsonDecode(s);
            if (d is Map) return Map<String, dynamic>.from(d);
          } catch (_) {}
        }
        return <String, dynamic>{};
      }(),
      'listing_status': row['listing_status'] ?? 'draft',
      'listed_at': row['listed_at'],
      'city': row['city'] ?? '',
      'cover_url': row['cover_url'] ?? '',
      'cover_thumb_url': row['cover_thumb_url'] ?? '',
      'parent_uuid': row['parent_uuid'],
      'sort_order': row['sort_order'] ?? 0,
      'pinned_at': row['pinned_at'],
      'completed_at': row['completed_at'],
      'completed_occurrences': _decodeJsonList(row['completed_occurrences']),
      'source_note_uuids': sourceUuids,
      'default_catalog_snap': catalogSnap,
    };
  }

  List<dynamic> _decodeJsonList(Object? raw) {
    if (raw == null) return <dynamic>[];
    if (raw is List) return List<dynamic>.from(raw);
    try {
      final d = jsonDecode('$raw');
      return d is List ? List<dynamic>.from(d) : <dynamic>[];
    } catch (_) {
      return <dynamic>[];
    }
  }

  String _encodeJsonList(Object? raw) {
    if (raw == null) return '[]';
    if (raw is String) {
      final s = raw.trim();
      return s.isEmpty ? '[]' : s;
    }
    try {
      return jsonEncode(raw);
    } catch (_) {
      return '[]';
    }
  }

  Future<bool> _upsertByUuid(
    String uuid,
    Map<String, Object?> data,
    Map<String, Object?>? local,
  ) async {
    final db = await _db.database;
    final row = {
      ...data,
      'uuid': uuid,
    };
    if (local == null) {
      await db.insert('notes', row);
    } else {
      await db.update(
        'notes',
        row,
        where: 'id = ?',
        whereArgs: [local['id']],
      );
    }
    return true;
  }

  /// 拉取远程行：默认 LWW（本地更新则跳过）；[force] 用于推送冲突时强制对齐远程。
  Future<bool> _applyRemoteRow(
    Map<String, dynamic> remote, {
    bool force = false,
  }) async {
    final uuid = '${remote['id']}';
    final remoteUpdated = '${_normalizeRemote(remote['updated_at'])}';
    final local = await _db.rowByUuid('notes', uuid);

    if (!force && local != null) {
      final localUpdated = local['updated_at'];
      // 本地严格更新 → 保留本地，等下次推送；同版本跳过避免无意义写库
      if (_cmpUpdated(localUpdated, remoteUpdated) >= 0) {
        return false;
      }
    }

    final sourceRaw = remote['source_note_uuids'];
    final sourceStr = sourceRaw is String
        ? sourceRaw
        : jsonEncode(sourceRaw ?? []);

    return _upsertByUuid(
      uuid,
      {
        'kind': remote['kind'] ?? 'thought',
        'title': remote['title'] ?? '',
        'body': remote['body'] ?? '',
        'format': remote['format'] ?? 'plain',
        'schedule_at': remote['schedule_at'] == null
            ? null
            : _normalizeRemote(remote['schedule_at']),
        'schedule_end_at': remote['schedule_end_at'] == null
            ? null
            : _normalizeRemote(remote['schedule_end_at']),
        'all_day': () {
          final v = remote['all_day'];
          if (v == true || v == 1 || v == '1') return 1;
          return 0;
        }(),
        'remind_at': remote['remind_at'] == null
            ? null
            : _normalizeRemote(remote['remind_at']),
        'recur_freq': remote['recur_freq'] ?? '',
        'recur_interval': remote['recur_interval'] ?? 1,
        'recur_byday': remote['recur_byday'],
        'recur_until': remote['recur_until'] == null
            ? null
            : _normalizeRemote(remote['recur_until']),
        'recur_exceptions': () {
          final raw = remote['recur_exceptions'];
          if (raw == null) return '{}';
          if (raw is String) {
            final s = raw.trim();
            return s.isEmpty || s == 'null' ? '{}' : s;
          }
          try {
            return jsonEncode(raw);
          } catch (_) {
            return '{}';
          }
        }(),
        'deleted_at': remote['deleted_at'] == null
            ? null
            : _normalizeRemote(remote['deleted_at']),
        'listed_at': remote['listed_at'] == null
            ? null
            : _normalizeRemote(remote['listed_at']),
        'city': remote['city'] ?? '',
        'cover_url': remote['cover_url'] ?? '',
        'cover_thumb_url': remote['cover_thumb_url'] ?? '',
        'parent_uuid': remote['parent_uuid']?.toString(),
        'sort_order': remote['sort_order'] ?? 0,
        'pinned_at': remote['pinned_at'] == null
            ? null
            : _normalizeRemote(remote['pinned_at']),
        'completed_at': remote['completed_at'] == null
            ? null
            : _normalizeRemote(remote['completed_at']),
        'completed_occurrences':
            _encodeJsonList(remote['completed_occurrences']),
        'source_note_uuids': sourceStr,
        'default_catalog_snap': () {
          final snapRaw = remote['default_catalog_snap'];
          if (snapRaw == null) return null;
          if (snapRaw is String) {
            final s = snapRaw.trim();
            return s.isEmpty || s == 'null' ? null : s;
          }
          try {
            return jsonEncode(snapRaw);
          } catch (_) {
            return null;
          }
        }(),
        'created_at': () {
          final raw = remote['created_at'];
          if (raw == null) {
            final localCreated = local?['created_at'] as String?;
            if (localCreated != null && localCreated.trim().isNotEmpty) {
              return localCreated;
            }
            return remoteUpdated;
          }
          return '${_normalizeRemote(raw)}';
        }(),
        'updated_at': remoteUpdated,
        'recur_count': remote['recur_count'],
        'remind_offset_min': remote['remind_offset_min'] ?? 0,
        'listing_status': remote['listing_status'] ?? 'draft',
      },
      local,
    );
  }

  /// 市集房源已下线（notes-only）；保留 API 兼容。
  Future<List<MarketplaceListing>> fetchListedRooms({String? city}) async {
    return const [];
  }

  Future<List<MarketplaceListing>> fetchListedRoomsByOwner(
    String ownerId,
  ) async {
    return const [];
  }

  /// 市集：全部感悟（anon/authenticated 可读 kind=insight；不再要求 listed）。
  Future<List<MarketplaceArticle>> fetchListedArticles({
    String? city,
    String? ownerId,
  }) async {
    await _settings.load();
    if (!BakedEnv.hasSupabase) {
      throw StateError('未配置 Supabase，无法浏览市集文章');
    }

    final cityFilter = city?.trim() ?? '';
    final ownerFilter = ownerId?.trim() ?? '';

    Future<List<dynamic>> runSelect(String select) async {
      var query = _client
          .from('notes')
          .select(select)
          .is_('deleted_at', null)
          .eq('kind', 'insight')
          .is_('parent_uuid', null);

      if (ownerFilter.isNotEmpty) {
        query = query.eq('owner_id', ownerFilter);
      }
      if (cityFilter.isNotEmpty) {
        // PostgREST：city = filter OR city = ''
        query = query.or('city.eq.$cityFilter,city.eq.');
      }

      return await query.order('listed_at', ascending: false).limit(200) as List;
    }

    List<dynamic> rows;
    try {
      rows = await runSelect(_kArticleSelect);
    } catch (e) {
      if (_isMissingCoverThumbColumn(e)) {
        rows = await runSelect(_kArticleSelectLegacy);
      } else {
        rethrow;
      }
    }

    final list = rows.map((row) {
      final map = Map<String, dynamic>.from(row as Map);
      return _articleFromMap(map);
    }).toList();
    // 推荐流按热度；指定作者时保持 listed_at 新→旧
    if (ownerFilter.isEmpty) {
      list.sort((a, b) => b.hotScore.compareTo(a.hotScore));
    }
    return list;
  }

  MarketplaceArticle _articleFromMap(Map<String, dynamic> map) {
    DateTime? listedAt;
    final raw = map['listed_at'];
    if (raw is DateTime) {
      listedAt = raw.toUtc();
    } else if (raw != null) {
      listedAt = DateTime.tryParse('$raw');
    }
    var viewCount = 0;
    var recommendCount = 0;
    var commentCount = 0;
    final stats = map['note_stats'];
    Map? statsMap;
    if (stats is Map) {
      statsMap = stats;
    } else if (stats is List && stats.isNotEmpty && stats.first is Map) {
      statsMap = stats.first as Map;
    }
    if (statsMap != null) {
      viewCount = statsMap['view_count'] is int
          ? statsMap['view_count'] as int
          : int.tryParse('${statsMap['view_count']}') ?? 0;
      recommendCount = statsMap['recommend_count'] is int
          ? statsMap['recommend_count'] as int
          : int.tryParse('${statsMap['recommend_count']}') ?? 0;
      commentCount = statsMap['comment_count'] is int
          ? statsMap['comment_count'] as int
          : int.tryParse('${statsMap['comment_count']}') ?? 0;
    }
    final parentRaw = '${map['parent_uuid'] ?? ''}'.trim();
    return MarketplaceArticle(
      noteUuid: '${map['id'] ?? ''}',
      title: '${map['title'] ?? ''}',
      body: '${map['body'] ?? ''}',
      format: '${map['format'] ?? 'plain'}',
      city: '${map['city'] ?? ''}',
      coverUrl: '${map['cover_url'] ?? ''}',
      coverThumbUrl: '${map['cover_thumb_url'] ?? ''}',
      listedAt: listedAt,
      ownerId: '${map['owner_id'] ?? ''}',
      parentUuid: parentRaw.isEmpty ? null : parentRaw,
      sortOrder: map['sort_order'] is int
          ? map['sort_order'] as int
          : int.tryParse('${map['sort_order']}') ?? 0,
      viewCount: viewCount,
      recommendCount: recommendCount,
      commentCount: commentCount,
    );
  }

  /// 按 id 拉取一篇感悟（含章节正文）。
  Future<MarketplaceArticle?> fetchArticleById(String noteUuid) async {
    final id = noteUuid.trim();
    if (id.isEmpty || !BakedEnv.hasSupabase) return null;
    await _settings.load();
    Future<Map<String, dynamic>?> run(String select) async {
      final row = await _client
          .from('notes')
          .select(select)
          .is_('deleted_at', null)
          .eq('kind', 'insight')
          .eq('id', id)
          .maybeSingle();
      if (row == null) return null;
      return Map<String, dynamic>.from(row);
    }

    Map<String, dynamic>? map;
    try {
      map = await run(_kArticleSelect);
    } catch (e) {
      if (_isMissingCoverThumbColumn(e)) {
        map = await run(_kArticleSelectLegacy);
      } else {
        rethrow;
      }
    }
    if (map == null) return null;
    return _articleFromMap(map);
  }

  /// 某感悟下的章节目录。
  Future<List<MarketplaceArticle>> fetchChapters(String parentUuid) async {
    final pid = parentUuid.trim();
    if (pid.isEmpty) return const [];
    await _settings.load();
    if (!BakedEnv.hasSupabase) return const [];
    Future<List<dynamic>> run(String select) async {
      return await _client
          .from('notes')
          .select(select)
          .is_('deleted_at', null)
          .eq('kind', 'insight')
          .eq('parent_uuid', pid)
          .order('sort_order', ascending: true)
          .limit(200) as List;
    }

    List<dynamic> rows;
    try {
      rows = await run(_kArticleSelect);
    } catch (e) {
      if (_isMissingCoverThumbColumn(e)) {
        rows = await run(_kArticleSelectLegacy);
      } else {
        rethrow;
      }
    }
    return rows
        .map((row) => _articleFromMap(Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  /// 非作者访问：累计文章浏览次数。
  Future<void> incrementArticleView({
    required String noteUuid,
    String? viewerId,
  }) async {
    final id = noteUuid.trim();
    if (id.isEmpty || !BakedEnv.hasSupabase) return;
    final viewer = viewerId?.trim() ?? '';
    try {
      final note = await _client
          .from('notes')
          .select('id, owner_id, deleted_at, kind')
          .eq('id', id)
          .maybeSingle();
      if (note == null) return;
      if (note['deleted_at'] != null) return;
      if ('${note['kind']}' != 'insight' && '${note['kind']}' != 'article') {
        return;
      }
      if (viewer.isNotEmpty && '${note['owner_id']}' == viewer) return;

      final existing = await _client
          .from('note_stats')
          .select('view_count')
          .eq('note_id', id)
          .maybeSingle();
      if (existing == null) {
        await _client.from('note_stats').insert({
          'note_id': id,
          'view_count': 1,
        });
      } else {
        final vc = existing['view_count'];
        final n = vc is int ? vc : int.tryParse('$vc') ?? 0;
        await _client
            .from('note_stats')
            .update({'view_count': n + 1}).eq('note_id', id);
      }
    } catch (_) {
      // 远端策略未就绪时不挡阅读
    }
  }
}
