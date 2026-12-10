import 'dart:convert';

import 'practice_completion.dart';

/// 重复系列例外：跳过日 + 单次覆盖（本机 TEXT / 远端 jsonb）。
class RecurExceptions {
  const RecurExceptions({
    this.exdates = const [],
    this.overrides = const [],
  });

  final List<DateTime> exdates;
  final List<OccurrenceOverride> overrides;

  static const empty = RecurExceptions();

  bool get isEmpty => exdates.isEmpty && overrides.isEmpty;

  bool isExcluded(DateTime at) {
    for (final e in exdates) {
      if (samePracticeOccurrence(e, at)) return true;
    }
    return false;
  }

  OccurrenceOverride? overrideFor(DateTime at) {
    for (final o in overrides) {
      if (samePracticeOccurrence(o.occurrenceAt, at)) return o;
    }
    return null;
  }

  RecurExceptions withExdate(DateTime at) {
    if (isExcluded(at)) return this;
    final nextEx = [...exdates, at.toUtc()];
    final nextOv = overrides
        .where((o) => !samePracticeOccurrence(o.occurrenceAt, at))
        .toList();
    return RecurExceptions(exdates: nextEx, overrides: nextOv);
  }

  RecurExceptions withOverride(OccurrenceOverride o) {
    final nextEx =
        exdates.where((e) => !samePracticeOccurrence(e, o.occurrenceAt)).toList();
    final nextOv = [
      for (final x in overrides)
        if (!samePracticeOccurrence(x.occurrenceAt, o.occurrenceAt)) x,
      o,
    ];
    return RecurExceptions(exdates: nextEx, overrides: nextOv);
  }

  /// 去掉 [from] 及之后的例外（截断「此及后续」时用）。
  RecurExceptions truncatedBefore(DateTime from) {
    final f = from.toUtc();
    return RecurExceptions(
      exdates: [
        for (final e in exdates)
          if (e.toUtc().isBefore(f)) e,
      ],
      overrides: [
        for (final o in overrides)
          if (o.occurrenceAt.toUtc().isBefore(f)) o,
      ],
    );
  }

  Map<String, dynamic> toJson() => {
        'exdates': [
          for (final e in exdates) e.toUtc().toIso8601String(),
        ],
        'overrides': [for (final o in overrides) o.toJson()],
      };

  static RecurExceptions parse(Object? raw) {
    if (raw == null) return empty;
    dynamic decoded = raw;
    if (raw is String) {
      final s = raw.trim();
      if (s.isEmpty || s == 'null' || s == '{}') return empty;
      try {
        decoded = jsonDecode(s);
      } catch (_) {
        return empty;
      }
    }
    if (decoded is! Map) return empty;
    final ex = <DateTime>[];
    final exRaw = decoded['exdates'];
    if (exRaw is List) {
      for (final e in exRaw) {
        final t = DateTime.tryParse('$e');
        if (t != null) ex.add(t.toUtc());
      }
    }
    final ov = <OccurrenceOverride>[];
    final ovRaw = decoded['overrides'];
    if (ovRaw is List) {
      for (final e in ovRaw) {
        final o = OccurrenceOverride.fromJson(e);
        if (o != null) ov.add(o);
      }
    }
    return RecurExceptions(exdates: ex, overrides: ov);
  }

  static String encode(RecurExceptions? v) {
    if (v == null || v.isEmpty) return '{}';
    return jsonEncode(v.toJson());
  }
}

class OccurrenceOverride {
  const OccurrenceOverride({
    required this.occurrenceAt,
    this.scheduleAt,
    this.scheduleEndAt,
    this.allDay,
    this.title,
    this.body,
  });

  final DateTime occurrenceAt;
  final DateTime? scheduleAt;
  final DateTime? scheduleEndAt;
  final bool? allDay;
  final String? title;
  final String? body;

  Map<String, dynamic> toJson() => {
        'occurrenceAt': occurrenceAt.toUtc().toIso8601String(),
        if (scheduleAt != null)
          'scheduleAt': scheduleAt!.toUtc().toIso8601String(),
        if (scheduleEndAt != null)
          'scheduleEndAt': scheduleEndAt!.toUtc().toIso8601String(),
        if (allDay != null) 'allDay': allDay,
        if (title != null) 'title': title,
        if (body != null) 'body': body,
      };

  static OccurrenceOverride? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final oa = DateTime.tryParse(
      '${raw['occurrenceAt'] ?? raw['occurrence_at'] ?? ''}',
    );
    if (oa == null) return null;
    DateTime? parseTs(Object? v) {
      if (v == null) return null;
      return DateTime.tryParse('$v');
    }

    bool? allDay;
    final ad = raw['allDay'] ?? raw['all_day'];
    if (ad is bool) allDay = ad;
    final title = raw['title'];
    final body = raw['body'];
    return OccurrenceOverride(
      occurrenceAt: oa.toUtc(),
      scheduleAt: parseTs(raw['scheduleAt'] ?? raw['schedule_at'])?.toUtc(),
      scheduleEndAt:
          parseTs(raw['scheduleEndAt'] ?? raw['schedule_end_at'])?.toUtc(),
      allDay: allDay,
      title: title == null ? null : '$title',
      body: body == null ? null : '$body',
    );
  }
}

/// 编辑/删除重复系列的作用域（对齐 Google 日历）。
enum PracticeEditScope {
  thisOnly,
  thisAndFollowing,
  all,
}

/// 系列模板时长；无结束时间则默认 1 小时（全天按当日）。
Duration noteScheduleDuration({
  required DateTime? scheduleAt,
  required DateTime? scheduleEndAt,
  required bool allDay,
}) {
  if (scheduleAt == null) {
    return allDay ? const Duration(hours: 24) : const Duration(hours: 1);
  }
  if (scheduleEndAt != null) {
    final d = scheduleEndAt.difference(scheduleAt);
    if (d.inMinutes >= 1) return d;
  }
  if (allDay) {
    final day = DateTime(scheduleAt.year, scheduleAt.month, scheduleAt.day);
    final end = day.add(const Duration(days: 1));
    return end.difference(scheduleAt);
  }
  return const Duration(hours: 1);
}

DateTime normalizeAllDayStart(DateTime day) {
  final l = day.isUtc ? day.toLocal() : day;
  // 用本地正午存盘，减轻 UTC 午夜跨日问题
  return DateTime(l.year, l.month, l.day, 12);
}

DateTime normalizeAllDayEndExclusive(DateTime startDay, {int dayCount = 1}) {
  final s = normalizeAllDayStart(startDay);
  return s.add(Duration(days: dayCount < 1 ? 1 : dayCount));
}
