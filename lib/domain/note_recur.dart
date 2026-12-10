import 'models.dart';

const kRecurOnce = 'once';
const kRecurDaily = 'daily';
const kRecurWeekly = 'weekly';
const kRecurMonthly = 'monthly';
const kRecurYearly = 'yearly';

const kRecurByDayCodes = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

String weekdayToByDay(DateTime dt) => kRecurByDayCodes[dt.weekday - 1];

int? byDayToWeekday(String? code) {
  final i = kRecurByDayCodes.indexOf((code ?? '').toUpperCase());
  return i < 0 ? null : i + 1;
}

String normalizeRecurFreq(String? raw) {
  final f = (raw ?? '').trim().toLowerCase();
  switch (f) {
    case kRecurDaily:
    case kRecurWeekly:
    case kRecurMonthly:
    case kRecurYearly:
      return f;
    default:
      return kRecurOnce;
  }
}

bool isRecurringFreq(String? freq) {
  final f = normalizeRecurFreq(freq);
  return f != kRecurOnce;
}

/// 将相对偏移写回绝对 remindAt（日程用）。
/// [offsetMin] < 0 表示不提醒。
DateTime? remindAtFromOffset(DateTime? scheduleAt, int offsetMin) {
  if (scheduleAt == null || offsetMin < 0) return null;
  return scheduleAt.subtract(Duration(minutes: offsetMin));
}

int offsetMinFromRemind(DateTime? scheduleAt, DateTime? remindAt) {
  if (scheduleAt == null || remindAt == null) return 0;
  final diff = scheduleAt.difference(remindAt).inMinutes;
  return diff < 0 ? 0 : diff;
}

String formatRemindOffset(int minutes) {
  if (minutes < 0) return '不提醒';
  if (minutes <= 0) return '日程开始时';
  if (minutes % (24 * 60) == 0) {
    final d = minutes ~/ (24 * 60);
    return '提前 $d 天';
  }
  if (minutes % 60 == 0) {
    final h = minutes ~/ 60;
    return '提前 $h 小时';
  }
  return '提前 $minutes 分钟';
}

/// 提醒时间若已过去则视为无效（不提醒）。
DateTime? sanitizeFutureRemind(DateTime? remindAt, {DateTime? now}) {
  if (remindAt == null) return null;
  final n = now ?? DateTime.now();
  final local = remindAt.isUtc ? remindAt.toLocal() : remindAt;
  if (!local.isAfter(n)) return null;
  return local;
}

String formatRecurSummary({
  required String? freq,
  String? byday,
  DateTime? until,
  int? count,
  DateTime? scheduleAt,
}) {
  final f = normalizeRecurFreq(freq);
  if (f == kRecurOnce) return '一次性';
  String base;
  switch (f) {
    case kRecurDaily:
      base = '每天';
      break;
    case kRecurWeekly:
      final wd = byDayToWeekday(byday) ?? scheduleAt?.weekday ?? 1;
      const labels = ['一', '二', '三', '四', '五', '六', '日'];
      base = '每周${labels[wd - 1]}';
      break;
    case kRecurMonthly:
      final day = scheduleAt?.day ?? 1;
      base = '每月$day日';
      break;
    case kRecurYearly:
      if (scheduleAt != null) {
        base = '每年${scheduleAt.month}月${scheduleAt.day}日';
      } else {
        base = '每年';
      }
      break;
    default:
      base = '一次性';
  }
  if (count != null && count > 0) return '$base · ${count}次';
  if (until != null) {
    final u = until.isUtc ? until.toLocal() : until;
    return '$base · 至${u.year}-${u.month.toString().padLeft(2, '0')}-'
        '${u.day.toString().padLeft(2, '0')}';
  }
  return '$base · 永不结束';
}

/// 删除「仅此次」：把系列起点推到 [after] 之后的下一次；若无下一次返回 null（应整条删除）。
DateTime? nextOccurrenceAfter(Note note, DateTime after) {
  final startRaw = note.scheduleAt;
  if (startRaw == null) return null;
  if (!isRecurringFreq(note.recurFreq)) return null;
  final afterLocal = after.isUtc ? after.toLocal() : after;
  final from = afterLocal.add(const Duration(minutes: 1));
  final to = from.add(const Duration(days: 400));
  final occ = expandOccurrences(note, from: from, to: to, safetyCap: 80);
  if (occ.isEmpty) return null;
  return occ.first;
}

String noteRecurRemindSummary(Note note) {
  final parts = <String>[];
  if (note.isScheduledPractice) {
    parts.add(
      formatRecurSummary(
        freq: note.recurFreq,
        byday: note.recurByday,
        until: note.recurUntil,
        count: note.recurCount,
        scheduleAt: note.scheduleAt?.toLocal(),
      ),
    );
    parts.add(formatRemindOffset(note.remindOffsetMin));
  } else if (note.isUnscheduledPractice && note.remindAt != null) {
    final r = note.remindAt!.toLocal();
    parts.add(
      '提醒 ${r.year}-${r.month.toString().padLeft(2, '0')}-'
      '${r.day.toString().padLeft(2, '0')} '
      '${r.hour.toString().padLeft(2, '0')}:'
      '${r.minute.toString().padLeft(2, '0')}',
    );
  }
  return parts.join(' · ');
}

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime _withTime(DateTime day, DateTime template) => DateTime(
      day.year,
      day.month,
      day.day,
      template.hour,
      template.minute,
      template.second,
      template.millisecond,
    );

DateTime _addMonthsClamped(DateTime base, int months) {
  final targetMonth = base.month + months;
  final y = base.year + ((targetMonth - 1) ~/ 12);
  final m = ((targetMonth - 1) % 12) + 1;
  final last = DateTime(y, m + 1, 0).day;
  final day = base.day > last ? last : base.day;
  return DateTime(
    y,
    m,
    day,
    base.hour,
    base.minute,
    base.second,
    base.millisecond,
  );
}

/// 在 [from, to] 窗口内展开日程实例开始时间（本地时区）。
List<DateTime> expandOccurrences(
  Note note, {
  required DateTime from,
  required DateTime to,
  int safetyCap = 400,
}) {
  final startRaw = note.scheduleAt;
  if (startRaw == null) return const [];
  final start = startRaw.isUtc ? startRaw.toLocal() : startRaw;
  final windowFrom = from.isUtc ? from.toLocal() : from;
  final windowTo = to.isUtc ? to.toLocal() : to;
  if (!windowTo.isAfter(windowFrom) && windowTo != windowFrom) {
    return const [];
  }

  final freq = normalizeRecurFreq(note.recurFreq);
  if (freq == kRecurOnce || !note.isScheduledPractice) {
    if (!start.isBefore(windowFrom) && !start.isAfter(windowTo)) {
      return [start];
    }
    return const [];
  }

  final interval =
      note.recurInterval < 1 ? 1 : note.recurInterval;
  final until = note.recurUntil == null
      ? null
      : (note.recurUntil!.isUtc
          ? note.recurUntil!.toLocal()
          : note.recurUntil!);
  final untilEnd = until == null
      ? null
      : DateTime(until.year, until.month, until.day, 23, 59, 59, 999);
  final count = note.recurCount;

  DateTime? cursor;
  switch (freq) {
    case kRecurDaily:
      cursor = start;
      break;
    case kRecurWeekly:
      final want = byDayToWeekday(note.recurByday) ?? start.weekday;
      var d = _dateOnly(start);
      while (d.weekday != want) {
        d = d.add(const Duration(days: 1));
      }
      cursor = _withTime(d, start);
      break;
    case kRecurMonthly:
    case kRecurYearly:
      cursor = start;
      break;
    default:
      cursor = start;
  }

  final out = <DateTime>[];
  var seriesIndex = 0;
  var guard = 0;
  while (cursor != null && guard < safetyCap * 8) {
    guard++;
    if (untilEnd != null && cursor.isAfter(untilEnd)) break;
    if (count != null && count > 0 && seriesIndex >= count) break;
    if (cursor.isAfter(windowTo)) break;

    final inWindow =
        !cursor.isBefore(windowFrom) && !cursor.isAfter(windowTo);
    if (inWindow && !note.recurExceptions.isExcluded(cursor)) {
      out.add(cursor);
      if (out.length >= safetyCap) break;
    }
    seriesIndex++;

    switch (freq) {
      case kRecurDaily:
        cursor = cursor.add(Duration(days: interval));
        break;
      case kRecurWeekly:
        cursor = cursor.add(Duration(days: 7 * interval));
        break;
      case kRecurMonthly:
        cursor = _addMonthsClamped(cursor, interval);
        break;
      case kRecurYearly:
        cursor = _addMonthsClamped(cursor, 12 * interval);
        break;
      default:
        cursor = null;
    }
  }
  return out;
}

/// 早于 [exclusive] 的最后一次实例。重复系列只取这一次，不把历史每天都展开出来。
DateTime? lastOccurrenceBefore(Note note, DateTime exclusive) {
  final startRaw = note.scheduleAt;
  if (startRaw == null || !note.isScheduledPractice) return null;
  final start = startRaw.isUtc ? startRaw.toLocal() : startRaw;
  final end = (exclusive.isUtc ? exclusive.toLocal() : exclusive)
      .subtract(const Duration(milliseconds: 1));
  if (start.isAfter(end)) return null;
  if (!isRecurringFreq(note.recurFreq)) return start;

  final freq = normalizeRecurFreq(note.recurFreq);
  final interval = note.recurInterval < 1 ? 1 : note.recurInterval;
  final until = note.recurUntil == null
      ? null
      : (note.recurUntil!.isUtc ? note.recurUntil!.toLocal() : note.recurUntil!);
  final untilEnd = until == null
      ? null
      : DateTime(until.year, until.month, until.day, 23, 59, 59, 999);
  final count = note.recurCount;

  DateTime? cursor;
  switch (freq) {
    case kRecurWeekly:
      final want = byDayToWeekday(note.recurByday) ?? start.weekday;
      var d = _dateOnly(start);
      while (d.weekday != want) {
        d = d.add(const Duration(days: 1));
      }
      cursor = _withTime(d, start);
      break;
    default:
      cursor = start;
  }

  DateTime? last;
  var seriesIndex = 0;
  var guard = 0;
  while (cursor != null && guard < 12000) {
    guard++;
    if (untilEnd != null && cursor.isAfter(untilEnd)) break;
    if (count != null && count > 0 && seriesIndex >= count) break;
    if (cursor.isAfter(end)) break;
    last = cursor;
    seriesIndex++;
    switch (freq) {
      case kRecurDaily:
        cursor = cursor.add(Duration(days: interval));
        break;
      case kRecurWeekly:
        cursor = cursor.add(Duration(days: 7 * interval));
        break;
      case kRecurMonthly:
        cursor = _addMonthsClamped(cursor, interval);
        break;
      case kRecurYearly:
        cursor = _addMonthsClamped(cursor, 12 * interval);
        break;
      default:
        cursor = null;
    }
  }
  return last;
}

/// 某一天内的实例（本地日历日）。
List<DateTime> occurrencesOnDay(Note note, DateTime day) {
  final local = day.isUtc ? day.toLocal() : day;
  final from = DateTime(local.year, local.month, local.day);
  final to = DateTime(local.year, local.month, local.day, 23, 59, 59, 999);
  return expandOccurrences(note, from: from, to: to, safetyCap: 8);
}

/// 月历/列表：按「展示日」归桶；全天优先用系列实例日，避免 UTC 午夜偏一天。
Map<DateTime, List<({Note note, DateTime at})>> notesGroupedByDay(
  List<Note> notes, {
  required DateTime from,
  required DateTime to,
}) {
  final map = <DateTime, List<({Note note, DateTime at})>>{};
  final windowFrom = from.isUtc ? from.toLocal() : from;
  final windowTo = to.isUtc ? to.toLocal() : to;
  final fromDay = _dateOnly(windowFrom);
  final toDay = _dateOnly(windowTo);
  // 稍扩大展开窗，以便覆盖把实例挪进窗口内
  final expandFrom = windowFrom.subtract(const Duration(days: 2));
  final expandTo = windowTo.add(const Duration(days: 2));
  for (final n in notes) {
    if (!n.isScheduledPractice) continue;
    final occ = expandOccurrences(n, from: expandFrom, to: expandTo);
    for (final seriesAt in occ) {
      final span = occurrenceDisplaySpan(n, seriesAt);
      // 全天：用系列实例的日历日，避免存 UTC 午夜导致偏天
      final bucket = span.allDay
          ? _dateOnly(seriesAt)
          : _dateOnly(span.start);
      if (bucket.isBefore(fromDay) || bucket.isAfter(toDay)) continue;
      map.putIfAbsent(bucket, () => []).add((note: n, at: seriesAt));
    }
  }
  return map;
}

/// 某次实例的展示开始/结束（应用 override）。
({DateTime start, DateTime end, bool allDay}) occurrenceDisplaySpan(
  Note note,
  DateTime seriesAt,
) {
  final ov = note.recurExceptions.overrideFor(seriesAt);
  final allDay = ov?.allDay ?? note.allDay;
  final seriesLocal = seriesAt.isUtc ? seriesAt.toLocal() : seriesAt;
  if (allDay) {
    // 全天统一按系列日的 0:00–次日 0:00，不跟 UTC 存盘偏移走
    final day = _dateOnly(
      ov?.scheduleAt != null
          ? (ov!.scheduleAt!.isUtc ? ov.scheduleAt!.toLocal() : ov.scheduleAt!)
          : seriesLocal,
    );
    // 若 override 的日期和系列日差太远，仍以系列日为准（此活动改全天）
    final bucket = ov?.allDay == true ? _dateOnly(seriesLocal) : day;
    return (
      start: bucket,
      end: bucket.add(const Duration(days: 1)),
      allDay: true,
    );
  }
  final startRaw = ov?.scheduleAt ?? seriesAt;
  final start = startRaw.isUtc ? startRaw.toLocal() : startRaw;
  if (ov?.scheduleEndAt != null) {
    final end = ov!.scheduleEndAt!.isUtc
        ? ov.scheduleEndAt!.toLocal()
        : ov.scheduleEndAt!;
    if (end.isAfter(start)) {
      return (start: start, end: end, allDay: false);
    }
  }
  final end = note.endAtForStart(start) ?? start.add(const Duration(hours: 1));
  return (start: start, end: end, allDay: false);
}
