import 'models.dart';
import 'note_recur.dart';
import 'practice_completion.dart';

/// 当下列表里的一条：重复践行带上「这一次」的时间，笔记本身仍是系列。
class PracticeListItem {
  const PracticeListItem({
    required this.note,
    this.occurrenceAt,
    this.itemCompletedAt,
    this.seriesEnded = false,
  });

  final Note note;
  final DateTime? occurrenceAt;

  /// 本卡片办结时刻（次级办结或整条/结束重复）。
  final DateTime? itemCompletedAt;

  /// 「结束重复」或整条系列办结（非某一次排期）。
  final bool seriesEnded;

  bool get isDoneItem =>
      seriesEnded || itemCompletedAt != null || note.isCompleted;
}

/// 当下列表分栏。
const kPracticeListToday = 'today';
const kPracticeListExpired = 'expired';
/// 历史兼容常量；UI 已移除「未排期」分栏。
const kPracticeListUnscheduled = 'unscheduled';
const kPracticeListCompleted = 'completed';

/// 备忘列表排序：
/// 1) 未办结且置顶：最近置顶靠前
/// 2) 未办结未置顶：最近更新靠前
/// 3) 已办结：最近办结靠后
int compareMemosForList(Note a, Note b) {
  final ga = _memoGroup(a);
  final gb = _memoGroup(b);
  if (ga != gb) return ga.compareTo(gb);
  if (ga == 0) {
    final pa = a.pinnedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final pb = b.pinnedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final c = pb.compareTo(pa);
    if (c != 0) return c;
  } else if (ga == 2) {
    final ca = a.completedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final cb = b.completedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final c = ca.compareTo(cb);
    if (c != 0) return c;
  }
  final u = b.updatedAt.compareTo(a.updatedAt);
  if (u != 0) return u;
  return b.id.compareTo(a.id);
}

/// 今日 / 已过期：按排期时间升序；同刻度再走通用排序。
int compareByScheduleAt(Note a, Note b) {
  final sa = a.scheduleAt;
  final sb = b.scheduleAt;
  if (sa != null && sb != null) {
    final c = sa.compareTo(sb);
    if (c != 0) return c;
  }
  return compareMemosForList(a, b);
}

/// 0=置顶未办结，1=普通，2=已办结
int _memoGroup(Note n) {
  if (n.isCompleted) return 2;
  if (n.isPinned) return 0;
  return 1;
}

bool _isPractice(Note n) => n.isPractice;

DateTime _day(DateTime t) =>
    DateTime(t.year, t.month, t.day);

bool matchesPracticeListMode(Note n, String mode, {DateTime? now}) {
  if (!_isPractice(n)) return false;
  final n0 = now ?? DateTime.now();
  final today = _day(n0);
  switch (mode) {
    case kPracticeListToday:
      if (n.isCompleted || n.scheduleAt == null) return false;
      final local = n.scheduleAt!.isUtc ? n.scheduleAt!.toLocal() : n.scheduleAt!;
      return _day(local) == today;
    case kPracticeListExpired:
      if (n.isCompleted || n.scheduleAt == null) return false;
      final local = n.scheduleAt!.isUtc ? n.scheduleAt!.toLocal() : n.scheduleAt!;
      return _day(local).isBefore(today);
    case kPracticeListUnscheduled:
      return !n.isCompleted && n.scheduleAt == null;
    case kPracticeListCompleted:
      return n.isCompleted || n.completedOccurrences.isNotEmpty;
    default:
      return n.isUnscheduledPractice;
  }
}

List<Note> sortMemosForList(
  Iterable<Note> notes, {
  String mode = kPracticeListUnscheduled,
  DateTime? now,
}) {
  return practiceItemsForList(notes, mode: mode, now: now)
      .map((e) => e.note)
      .toList();
}

int _compareCompletedItems(PracticeListItem a, PracticeListItem b) {
  final ca = a.itemCompletedAt ??
      a.note.completedAt ??
      DateTime.fromMillisecondsSinceEpoch(0);
  final cb = b.itemCompletedAt ??
      b.note.completedAt ??
      DateTime.fromMillisecondsSinceEpoch(0);
  final c = cb.compareTo(ca);
  if (c != 0) return c;
  return compareMemosForList(a.note, b.note);
}

/// 今日 / 已过期按实例展开：
/// - 一次性：过期的每一条都显示
/// - 重复：今日显示当天这一次；已过期每个系列只显示最近一次未完成
/// 已办结：展开「办结这一次」记录 + 整条/结束重复
List<PracticeListItem> practiceItemsForList(
  Iterable<Note> notes, {
  String mode = kPracticeListUnscheduled,
  DateTime? now,
}) {
  final n0 = now ?? DateTime.now();
  final today = _day(n0.toLocal());
  final items = <PracticeListItem>[];

  for (final n in notes) {
    if (!_isPractice(n)) continue;
    if (mode == kPracticeListCompleted) {
      for (final c in n.completedOccurrences) {
        items.add(PracticeListItem(
          note: n,
          occurrenceAt: c.occurrenceAt,
          itemCompletedAt: c.completedAt,
        ));
      }
      if (n.isCompleted) {
        final recurring = isRecurringFreq(n.recurFreq);
        if (!recurring || n.completedOccurrences.isEmpty) {
          items.add(PracticeListItem(
            note: n,
            occurrenceAt: n.scheduleAt,
            itemCompletedAt: n.completedAt,
            seriesEnded: recurring,
          ));
        } else {
          items.add(PracticeListItem(
            note: n,
            occurrenceAt: null,
            itemCompletedAt: n.completedAt,
            seriesEnded: true,
          ));
        }
      }
      continue;
    }
    if (mode == kPracticeListUnscheduled) {
      if (!n.isCompleted && n.scheduleAt == null) {
        items.add(PracticeListItem(note: n));
      }
      continue;
    }
    if (n.isCompleted || n.scheduleAt == null) continue;

    if (!isRecurringFreq(n.recurFreq)) {
      final local =
          n.scheduleAt!.isUtc ? n.scheduleAt!.toLocal() : n.scheduleAt!;
      final day = _day(local);
      if (mode == kPracticeListToday && day == today) {
        items.add(PracticeListItem(note: n, occurrenceAt: local));
      } else if (mode == kPracticeListExpired && day.isBefore(today)) {
        items.add(PracticeListItem(note: n, occurrenceAt: local));
      }
      continue;
    }

    if (mode == kPracticeListToday) {
      for (final at in occurrencesOnDay(n, today)) {
        final already = n.completedOccurrences.any(
          (c) => samePracticeOccurrence(c.occurrenceAt, at),
        );
        if (already) continue;
        items.add(PracticeListItem(note: n, occurrenceAt: at));
      }
    } else if (mode == kPracticeListExpired) {
      final missed = lastOccurrenceBefore(n, today);
      if (missed != null) {
        final already = n.completedOccurrences.any(
          (c) => samePracticeOccurrence(c.occurrenceAt, missed),
        );
        if (!already) {
          items.add(PracticeListItem(note: n, occurrenceAt: missed));
        }
      }
    }
  }

  if (mode == kPracticeListCompleted) {
    items.sort(_compareCompletedItems);
  } else if (mode == kPracticeListToday || mode == kPracticeListExpired) {
    items.sort((a, b) {
      final sa = a.occurrenceAt;
      final sb = b.occurrenceAt;
      if (sa != null && sb != null) {
        final c = sa.compareTo(sb);
        if (c != 0) return c;
      }
      return compareMemosForList(a.note, b.note);
    });
  } else {
    items.sort((a, b) => compareMemosForList(a.note, b.note));
  }
  return items;
}

/// 念池：置顶优先，其余按更新时间；无办结分组。
int compareThoughtsForList(Note a, Note b) {
  final pa = a.isPinned;
  final pb = b.isPinned;
  if (pa != pb) return pa ? -1 : 1;
  if (pa) {
    final ca = a.pinnedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final cb = b.pinnedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final c = cb.compareTo(ca);
    if (c != 0) return c;
  }
  final u = b.updatedAt.compareTo(a.updatedAt);
  if (u != 0) return u;
  return b.id.compareTo(a.id);
}

List<Note> sortThoughtsForList(Iterable<Note> notes) {
  final list = notes.where((n) => n.kind == kNoteKindThought).toList();
  list.sort(compareThoughtsForList);
  return list;
}
