import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/baked_env.dart';
import '../domain/daily_ops.dart';

class DailyOpsApi {
  DailyOpsApi._();
  static final instance = DailyOpsApi._();

  SupabaseClient? get _client {
    if (!BakedEnv.hasSupabase) return null;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> fetchFields({String? day}) async {
    final c = _client;
    if (c == null || c.auth.currentUser == null) return {};
    final d = (day ?? shanghaiDayKey()).trim();
    try {
      final row = await c
          .from('daily_ops')
          .select('fields')
          .eq('day', d)
          .maybeSingle();
      if (row is Map && row['fields'] is Map) {
        return Map<String, dynamic>.from(row['fields'] as Map);
      }
    } catch (_) {}
    return {};
  }

  Future<void> upsertFields({
    required Map<String, dynamic> fields,
    String? day,
  }) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) {
      throw StateError('请先登录');
    }
    final d = (day ?? shanghaiDayKey()).trim();
    await c.from('daily_ops').upsert(
      {
        'day': d,
        'fields': fields,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'updated_by': uid,
      },
      onConflict: 'day',
    );
  }
}
