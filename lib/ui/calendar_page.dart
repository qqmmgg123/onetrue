import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/calendar_layout.dart';
import '../domain/models.dart';
import '../domain/note_recur.dart';
import '../state/app_store.dart';
import 'auth_page.dart';
import 'busy.dart';
import 'format.dart';
import 'memo_detail_page.dart';
import 'note_editor_page.dart';

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  static const _hourStart = 0;
  static const _hourEnd = 23;

  late DateTime _selected;
  late final PageController _threePage;
  static const _threeBase = 400;

  @override
  void initState() {
    super.initState();
    final today = dateOnly(DateTime.now());
    _selected = today;
    _threePage = PageController(initialPage: _threeBase);
  }

  @override
  void dispose() {
    _threePage.dispose();
    super.dispose();
  }

  DateTime _threeAnchorAt(int page) {
    final today = dateOnly(DateTime.now());
    // 每页以中间日为锚；页 0 对应今天为中间日
    return today.add(Duration(days: (page - _threeBase) * 3));
  }

  List<DateTime> _threeDays(DateTime mid) => [
        mid.subtract(const Duration(days: 1)),
        mid,
        mid.add(const Duration(days: 1)),
      ];

  Map<DateTime, List<({Note note, DateTime at})>> _notesWindow(
    List<Note> notes, {
    required DateTime from,
    required DateTime to,
  }) {
    return notesGroupedByDay(notes, from: from, to: to);
  }

  Future<void> _openAuth() {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AuthPage()),
    );
  }

  Future<void> _openNewSchedule(DateTime at, {String kind = kNoteKindPractice}) {
    final store = context.read<AppStore>();
    if (store.isGuest) {
      return _openAuth();
    }
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NoteEditorPage(
          initialKind: kind,
          initialScheduleAt: at,
        ),
      ),
    );
  }

  /// 拖到新时间：按「该实例」相对位移平移整条日程的 scheduleAt（重复系列一并移动）。
  /// 失败抛错，供三日视图回滚乐观位置。
  Future<void> _moveSchedule({
    required Note note,
    required DateTime fromOccurrence,
    required DateTime toAt,
  }) async {
    final store = context.read<AppStore>();
    if (store.isGuest) {
      await _openAuth();
      throw StateError('需要登录');
    }
    final base = note.scheduleAt;
    if (base == null) return;
    final localBase = base.isUtc ? base.toLocal() : base;
    if (toAt.isAtSameMomentAs(fromOccurrence)) return;
    final newSchedule = localBase.add(toAt.difference(fromOccurrence));
    final newRemind = remindAtFromOffset(newSchedule, note.remindOffsetMin);
    if (!mounted) return;
    // 与 Web 一致：松手后模态 loading，失败抛错供乐观定位回滚。
    await runBusy(
      context,
      message: '时间重新设置中…',
      task: () async {
        await store.saveNote(
          id: note.id,
          scheduleAt: newSchedule,
          remindAt: newRemind,
          clearRemindAt: newRemind == null,
        );
      },
    );
  }

  void _selectDay(DateTime day) {
    final d = dateOnly(day);
    setState(() => _selected = d);
    // 中间日 = today + (page - base)*3
    final today = dateOnly(DateTime.now());
    final targetPage =
        _threeBase + ((d.difference(today).inDays) / 3).round();
    if (_threePage.hasClients) {
      _threePage.animateToPage(
        targetPage,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final today = dateOnly(DateTime.now());
    final threeDays = _threeDays(_selected);

    return RefreshIndicator(
      onRefresh: () async {
        if (store.isGuest) return;
        await store.refreshMyCache();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              '${ymd(threeDays.first)} – ${ymd(threeDays.last)}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              '左右滑换三日；点空白叠卡；长按卡片拖到其他时间。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Expanded(
            child: PageView.builder(
              controller: _threePage,
              onPageChanged: (page) {
                final mid = _threeAnchorAt(page);
                setState(() => _selected = mid);
              },
              itemBuilder: (context, page) {
                final mid = _threeAnchorAt(page);
                final days = _threeDays(mid);
                final from = DateTime(
                  days.first.year,
                  days.first.month,
                  days.first.day,
                );
                final to = DateTime(
                  days.last.year,
                  days.last.month,
                  days.last.day,
                  23,
                  59,
                  59,
                );
                final pageNotes = _notesWindow(
                  store.notes,
                  from: from,
                  to: to,
                );
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: _ThreeDayView(
                    days: days,
                    selected: _selected,
                    today: today,
                    hourStart: _hourStart,
                    hourEnd: _hourEnd,
                    notesByDay: pageNotes,
                    onSelectDay: (d) => setState(() => _selected = d),
                    onTapSlot: (at) => _openNewSchedule(at),
                    onLongPressSlot: (at) => _openNewSchedule(at),
                      onTapNote: (n, at) {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => MemoDetailPage(
                              noteId: n.id,
                              occurrenceAt: at,
                            ),
                          ),
                        );
                      },
                    onMoveNote: (note, from, to) => _moveSchedule(
                      note: note,
                      fromOccurrence: from,
                      toAt: to,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}


class _ThreeDayView extends StatefulWidget {
  const _ThreeDayView({
    required this.days,
    required this.selected,
    required this.today,
    required this.hourStart,
    required this.hourEnd,
    required this.notesByDay,
    required this.onSelectDay,
    required this.onTapSlot,
    required this.onLongPressSlot,
    required this.onTapNote,
    required this.onMoveNote,
  });

  final List<DateTime> days;
  final DateTime selected;
  final DateTime today;
  final int hourStart;
  final int hourEnd;
  final Map<DateTime, List<({Note note, DateTime at})>> notesByDay;
  final ValueChanged<DateTime> onSelectDay;
  final ValueChanged<DateTime> onTapSlot;
  final ValueChanged<DateTime> onLongPressSlot;
  final void Function(Note note, DateTime at) onTapNote;
  final Future<void> Function(Note note, DateTime from, DateTime to) onMoveNote;

  static const _rowH = 48.0;

  @override
  State<_ThreeDayView> createState() => _ThreeDayViewState();
}

class _CalDragPreview {
  const _CalDragPreview({
    required this.note,
    required this.from,
    required this.day,
    required this.startMin,
    required this.durationMin,
  });

  final Note note;
  final DateTime from;
  final DateTime day;
  final int startMin;
  final int durationMin;
}

class _ThreeDayViewState extends State<_ThreeDayView> {
  late final List<GlobalKey> _colKeys;
  final Map<String, DateTime> _optimistic = {};
  _CalDragPreview? _preview;
  String? _draggingKey;
  int? _lastPreviewDayIndex;
  int? _lastPreviewStartMin;

  @override
  void initState() {
    super.initState();
    _colKeys = List.generate(widget.days.length, (_) => GlobalKey());
  }

  @override
  void didUpdateWidget(covariant _ThreeDayView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.days.length != widget.days.length) {
      _colKeys
        ..clear()
        ..addAll(List.generate(widget.days.length, (_) => GlobalKey()));
    }
  }

  Map<DateTime, List<({Note note, DateTime at})>> get _effectiveByDay {
    if (_optimistic.isEmpty) return widget.notesByDay;
    final next = <DateTime, List<({Note note, DateTime at})>>{
      for (final e in widget.notesByDay.entries) e.key: List.of(e.value),
    };
    for (final entry in _optimistic.entries) {
      final parts = entry.key.split(':');
      if (parts.length != 2) continue;
      final noteId = int.tryParse(parts[0]);
      final fromTs = int.tryParse(parts[1]);
      if (noteId == null || fromTs == null) continue;
      final toAt = entry.value;
      ({Note note, DateTime at})? moved;
      for (final list in next.values) {
        final i = list.indexWhere(
          (e) =>
              e.note.id == noteId && e.at.millisecondsSinceEpoch == fromTs,
        );
        if (i >= 0) {
          moved = list.removeAt(i);
          break;
        }
      }
      if (moved == null) continue;
      final day = dateOnly(toAt);
      next.putIfAbsent(day, () => <({Note note, DateTime at})>[]);
      next[day]!.add((note: moved.note, at: toAt));
      next[day]!.sort((a, b) => a.at.compareTo(b.at));
    }
    return next;
  }

  DateTime? _snapFromGlobal(Offset global) {
    int? bestIdx;
    double bestDist = double.infinity;
    Offset? bestLocal;
    for (var i = 0; i < widget.days.length; i++) {
      final box =
          _colKeys[i].currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final local = box.globalToLocal(global);
      if (local.dx >= 0 && local.dx < box.size.width) {
        final y = local.dy.clamp(0.0, box.size.height);
        return calendarTimeFromY(
          day: widget.days[i],
          localY: y,
          rowH: _ThreeDayView._rowH,
          hourStart: widget.hourStart,
          hourEnd: widget.hourEnd,
        );
      }
      final mid = box.localToGlobal(Offset(box.size.width / 2, 0)).dx;
      final dist = (global.dx - mid).abs();
      if (dist < bestDist) {
        bestDist = dist;
        bestIdx = i;
        bestLocal = Offset(
          box.size.width / 2,
          local.dy.clamp(0.0, box.size.height),
        );
      }
    }
    if (bestIdx == null || bestLocal == null) return null;
    return calendarTimeFromY(
      day: widget.days[bestIdx],
      localY: bestLocal.dy,
      rowH: _ThreeDayView._rowH,
      hourStart: widget.hourStart,
      hourEnd: widget.hourEnd,
    );
  }

  void _onDragStart(Note note, DateTime at, int startMin, int endMin) {
    _draggingKey = calendarOccKey(note.id, at);
    _lastPreviewDayIndex = null;
    _lastPreviewStartMin = null;
    setState(() {
      _preview = _CalDragPreview(
        note: note,
        from: at,
        day: dateOnly(at),
        startMin: startMin,
        durationMin: (endMin - startMin).clamp(15, 24 * 60),
      );
    });
  }

  void _onDragUpdate(Offset global) {
    final to = _snapFromGlobal(global);
    if (to == null || _preview == null) return;
    final dayIdx = widget.days.indexWhere((d) => dateOnly(d) == dateOnly(to));
    final startMin = to.hour * 60 + to.minute;
    if (dayIdx == _lastPreviewDayIndex && startMin == _lastPreviewStartMin) {
      return;
    }
    _lastPreviewDayIndex = dayIdx;
    _lastPreviewStartMin = startMin;
    setState(() {
      _preview = _CalDragPreview(
        note: _preview!.note,
        from: _preview!.from,
        day: dateOnly(to),
        startMin: startMin,
        durationMin: _preview!.durationMin,
      );
    });
  }

  Future<void> _onDragEnd({required bool cancelled}) async {
    final preview = _preview;
    final from = preview?.from;
    final note = preview?.note;
    final key = _draggingKey;
    setState(() {
      _preview = null;
      _draggingKey = null;
    });
    if (cancelled || preview == null || note == null || from == null) return;
    final to = DateTime(
      preview.day.year,
      preview.day.month,
      preview.day.day,
      preview.startMin ~/ 60,
      preview.startMin % 60,
    );
    if (to.isAtSameMomentAs(from)) return;
    final occ = key ?? calendarOccKey(note.id, from);
    setState(() => _optimistic[occ] = to);
    try {
      await widget.onMoveNote(note, from, to);
      if (mounted) setState(() => _optimistic.remove(occ));
    } catch (e) {
      if (mounted) {
        setState(() => _optimistic.remove(occ));
        final msg = e.toString().contains('需要登录')
            ? '请先登录后再调整时间'
            : '时间调整失败，已恢复原位置';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
  final notesByDay = _effectiveByDay;
    final hourStart = widget.hourStart;
    final hourEnd = widget.hourEnd;
    final hours = hourEnd - hourStart + 1;
    final rowH = _ThreeDayView._rowH;
    return Container(
      decoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: Color(0xFFE5E5E5)),
          bottom: BorderSide(color: Color(0xFFE5E5E5)),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 40),
              for (final d in widget.days)
                Expanded(
                  child: InkWell(
                    onTap: () => widget.onSelectDay(d),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      color: dateOnly(d) == dateOnly(widget.selected)
                          ? const Color(0xFFEEEEEE)
                          : null,
                      child: Column(
                        children: [
                          Text(
                            const ['一', '二', '三', '四', '五', '六', '日']
                                [d.weekday - 1],
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                          Text(
                            '${d.day}',
                            style: TextStyle(
                              fontWeight: dateOnly(d) == widget.today
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              child: SizedBox(
                height: hours * rowH,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 40,
                      child: Column(
                        children: [
                          for (var h = hourStart; h <= hourEnd; h++)
                            SizedBox(
                              height: rowH,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: Text(
                                  h.toString().padLeft(2, '0'),
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    for (var i = 0; i < widget.days.length; i++)
                      Expanded(
                        key: _colKeys[i],
                        child: _DayColumn(
                          day: widget.days[i],
                          hourStart: hourStart,
                          hourEnd: hourEnd,
                          rowH: rowH,
                          events: notesByDay[dateOnly(widget.days[i])] ??
                              const [],
                          preview: _preview,
                          draggingKey: _draggingKey,
                          onTapSlot: widget.onTapSlot,
                          onLongPressSlot: widget.onLongPressSlot,
                          onTapNote: widget.onTapNote,
                          onDragStart: _onDragStart,
                          onDragUpdate: _onDragUpdate,
                          onDragEnd: _onDragEnd,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayColumn extends StatelessWidget {
  const _DayColumn({
    required this.day,
    required this.hourStart,
    required this.hourEnd,
    required this.rowH,
    required this.events,
    required this.preview,
    required this.draggingKey,
    required this.onTapSlot,
    required this.onLongPressSlot,
    required this.onTapNote,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final DateTime day;
  final int hourStart;
  final int hourEnd;
  final double rowH;
  final List<({Note note, DateTime at})> events;
  final _CalDragPreview? preview;
  final String? draggingKey;
  final ValueChanged<DateTime> onTapSlot;
  final ValueChanged<DateTime> onLongPressSlot;
  final void Function(Note note, DateTime at) onTapNote;
  final void Function(Note note, DateTime at, int startMin, int endMin)
      onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final Future<void> Function({required bool cancelled}) onDragEnd;

  /// 右侧永久留白，点空白可继续叠卡
  static const double gutter = 14;

  @override
  Widget build(BuildContext context) {
    final allDayEvents = <({Note note, DateTime at})>[
      for (final e in events)
        if (occurrenceDisplaySpan(e.note, e.at).allDay) e,
    ];
    final timed = <({Note note, DateTime at})>[
      for (final e in events)
        if (!occurrenceDisplaySpan(e.note, e.at).allDay) e,
    ];
    final visible = [
      for (final e in timed)
        if (() {
          final span = occurrenceDisplaySpan(e.note, e.at);
          final h = span.start.hour;
          return h >= hourStart && h <= hourEnd;
        }())
          e,
    ];
    final laid = layoutCalendarEvents<({Note note, DateTime at})>(
      visible,
      startMinuteOf: (e) {
        final span = occurrenceDisplaySpan(e.note, e.at);
        return span.start.hour * 60 + span.start.minute;
      },
      durationMinuteOf: (e) {
        final span = occurrenceDisplaySpan(e.note, e.at);
        return span.end.difference(span.start).inMinutes.clamp(15, 24 * 60);
      },
    );
    final showPreview =
        preview != null && dateOnly(preview!.day) == dateOnly(day);
    final previewTop =
        showPreview ? (preview!.startMin / 60.0 - hourStart) * rowH : 0.0;
    final previewH = showPreview
        ? ((preview!.durationMin / 60.0) * rowH - 4).clamp(22.0, rowH * 8)
        : 0.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final usableW =
            (constraints.maxWidth - gutter).clamp(0.0, double.infinity);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              children: [
                for (var h = hourStart; h <= hourEnd; h++)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTapSlot(
                      DateTime(day.year, day.month, day.day, h),
                    ),
                    onLongPress: () => onLongPressSlot(
                      DateTime(day.year, day.month, day.day, h),
                    ),
                    child: Container(
                      height: rowH,
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: Color(0xFFEEEEEE)),
                          left: BorderSide(color: Color(0xFFEEEEEE)),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            // 全天条：钉在日列顶部，避免掉进 0:00 被滚走
            if (allDayEvents.isNotEmpty)
              Positioned(
                top: 2,
                left: 2,
                right: gutter,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final e in allDayEvents)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Material(
                          color: const Color(0xFFE8F0FE),
                          borderRadius: BorderRadius.circular(4),
                          child: InkWell(
                            onTap: () => onTapNote(e.note, e.at),
                            borderRadius: BorderRadius.circular(4),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 4,
                              ),
                              child: Text(
                                () {
                                  final ov = e.note.recurExceptions
                                      .overrideFor(e.at);
                                  final t = ov?.title?.trim();
                                  if (t != null && t.isNotEmpty) return '全天 · $t';
                                  return '全天 · ${e.note.displayTitle}';
                                }(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF1A73E8),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            for (final item in laid)
              Positioned(
                top: (item.startMin / 60.0 - hourStart) * rowH,
                left: 2.0 + item.leftFrac * usableW,
                width: (item.widthFrac * usableW - 4).clamp(18.0, usableW),
                height: ((item.endMin - item.startMin) / 60.0 * rowH - 4)
                    .clamp(22.0, rowH * 8),
                child: _EventChip(
                  note: item.data.note,
                  at: item.data.at,
                  startMin: item.startMin,
                  endMin: item.endMin,
                  fading: draggingKey ==
                      calendarOccKey(item.data.note.id, item.data.at),
                  onTap: () => onTapNote(item.data.note, item.data.at),
                  onDragStart: onDragStart,
                  onDragUpdate: onDragUpdate,
                  onDragEnd: onDragEnd,
                ),
              ),
            if (showPreview)
              Positioned(
                top: previewTop,
                left: 2,
                right: gutter,
                height: previewH,
                child: IgnorePointer(
                  child: Material(
                    color: const Color(0xCC111111),
                    borderRadius: BorderRadius.circular(4),
                    elevation: 4,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Text(
                        preview!.note.displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _EventChip extends StatelessWidget {
  const _EventChip({
    required this.note,
    required this.at,
    required this.startMin,
    required this.endMin,
    required this.fading,
    required this.onTap,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final Note note;
  final DateTime at;
  final int startMin;
  final int endMin;
  final bool fading;
  final VoidCallback onTap;
  final void Function(Note note, DateTime at, int startMin, int endMin)
      onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final Future<void> Function({required bool cancelled}) onDragEnd;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: fading ? 0.28 : 1,
      child: Material(
        color: const Color(0xFF111111),
        borderRadius: BorderRadius.circular(4),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: fading ? null : onTap,
          onLongPressStart: (_) {
            Feedback.forLongPress(context);
            onDragStart(note, at, startMin, endMin);
          },
          onLongPressMoveUpdate: (details) {
            onDragUpdate(details.globalPosition);
          },
          onLongPressEnd: (_) {
            onDragEnd(cancelled: false);
          },
          onLongPressCancel: () {
            onDragEnd(cancelled: true);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Text(
              note.displayTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
