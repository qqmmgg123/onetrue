import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/memo_sort.dart';
import '../domain/note_recur.dart';
import '../domain/models.dart';
import '../domain/note_title.dart';
import '../state/app_store.dart';
import 'almanac_banner.dart';
import 'auth_page.dart';
import 'busy.dart';
import 'memo_detail_page.dart';
import 'note_editor_page.dart';
import 'format.dart';

/// 践行卡片列表（今日 / 已过期 / 未排期 / 已办结）。
class MemoListPage extends StatefulWidget {
  const MemoListPage({
    super.key,
    this.mode = kPracticeListUnscheduled,
  });

  final String mode;

  @override
  State<MemoListPage> createState() => _MemoListPageState();
}

class _MemoListPageState extends State<MemoListPage> {
  static const _pageSize = 40;
  final _scroll = ScrollController();
  int _visible = _pageSize;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant MemoListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode) {
      _visible = _pageSize;
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  List<PracticeListItem> _sortedMemos(AppStore store) {
    if (store.isGuest) return const [];
    return practiceItemsForList(store.notes, mode: widget.mode);
  }

  String get _emptyHint {
    switch (widget.mode) {
      case kPracticeListToday:
        return '今日暂无排期践行';
      case kPracticeListExpired:
        return '没有已过期的践行';
      case kPracticeListCompleted:
        return '还没有已办结的践行';
      default:
        return '暂无未排期践行\n点右上角 + 添加';
    }
  }

  String _footTime(PracticeListItem item) {
    final n = item.note;
    if (widget.mode == kPracticeListCompleted) {
      final doneAt = item.itemCompletedAt ?? n.completedAt;
      if (item.seriesEnded && doneAt != null) {
        return '结束重复 ${formatFriendlyWhen(doneAt)}';
      }
      if (item.occurrenceAt != null && doneAt != null) {
        final occ = item.occurrenceAt!;
        final t = occ.isUtc ? occ.toLocal() : occ;
        return '${formatFriendlyWhen(t)} · 已办结';
      }
      if (doneAt != null) {
        return '办结 ${formatFriendlyWhen(doneAt)}';
      }
    }
    final showSchedule = widget.mode == kPracticeListToday ||
        widget.mode == kPracticeListExpired;
    final at = item.occurrenceAt ?? n.scheduleAt;
    if (showSchedule && at != null) {
      final t = at.isUtc ? at.toLocal() : at;
      return formatFriendlyWhen(t);
    }
    return formatFriendlyWhen(n.updatedAt);
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels < _scroll.position.maxScrollExtent - 120) {
      return;
    }
    final total = _sortedMemos(context.read<AppStore>()).length;
    if (_visible >= total) return;
    setState(() => _visible = (_visible + _pageSize).clamp(0, total));
  }

  Future<void> _openAuth(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AuthPage()),
    );
  }

  Future<void> _openNew(BuildContext context, AppStore store) async {
    if (store.isGuest) {
      await _openAuth(context);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const NoteEditorPage(initialKind: kNoteKindPractice),
      ),
    );
  }

  Future<void> _onRefresh(AppStore store) async {
    if (store.isGuest || _refreshing) return;
    setState(() => _refreshing = true);
    try {
      await store.refreshMyCache();
      if (mounted) setState(() => _visible = _pageSize);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    AppStore store,
    Note note,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这条践行？'),
        content: Text('确认删除「${note.displayTitle}」？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (!context.mounted) return;
    await runBusy(
      context,
      message: '正在删除…',
      task: () => store.removeNote(note.id),
    );
  }

  Future<void> _togglePin(AppStore store, Note note) async {
    await runBusy(
      context,
      message: note.isPinned ? '取消置顶…' : '置顶中…',
      task: () => store.setMemoPinned(note.id, pinned: !note.isPinned),
    );
  }

  Future<void> _toggleDone(AppStore store, PracticeListItem item) async {
    final note = item.note;
    // 已办结列表：取消次级办结 / 取消整条
    if (widget.mode == kPracticeListCompleted) {
      if (item.seriesEnded ||
          (note.isCompleted &&
              item.occurrenceAt == null &&
              item.itemCompletedAt != null &&
              note.completedOccurrences.isEmpty)) {
        await runBusy(
          context,
          message: '取消办结…',
          task: () => store.setMemoCompleted(note.id, completed: false),
        );
        return;
      }
      if (item.occurrenceAt != null) {
        await runBusy(
          context,
          message: '取消办结…',
          task: () => store.undoPracticeOccurrence(
            note.id,
            occurrenceAt: item.occurrenceAt!,
          ),
        );
        return;
      }
      await runBusy(
        context,
        message: '取消办结…',
        task: () => store.setMemoCompleted(note.id, completed: false),
      );
      return;
    }

    final recurring =
        isRecurringFreq(note.recurFreq) && note.scheduleAt != null;
    if (!note.isCompleted && recurring) {
      await runBusy(
        context,
        message: '办结中…',
        task: () => store.completePracticeOccurrence(
          note.id,
          occurrenceAt: item.occurrenceAt,
        ),
      );
      return;
    }
    await runBusy(
      context,
      message: note.isCompleted ? '取消办结…' : '办结中…',
      task: () => store.setMemoCompleted(note.id, completed: !note.isCompleted),
    );
  }

  Future<void> _endSeries(AppStore store, Note note) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('结束重复？'),
        content: Text('「${note.displayTitle}」将整条系列办结，不再出现在今日/日历。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('结束重复'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await runBusy(
      context,
      message: '结束中…',
      task: () => store.endPracticeSeries(note.id),
    );
  }

  String _excerpt(Note n) {
    final plain = plainTextFromNoteBody(n.body).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (plain.isEmpty) return '';
    return plain.length > 180 ? '${plain.substring(0, 180)}…' : plain;
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final guest = store.isGuest;
    final all = _sortedMemos(store);
    final showCount = _visible < _pageSize ? _pageSize : _visible;
    final list = all.take(showCount).toList();

    final showAlmanac = widget.mode == kPracticeListToday;
    final almanac = showAlmanac ? const AlmanacBanner() : null;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: () => _onRefresh(store),
        child: guest
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  24,
                  showAlmanac ? 0 : 24,
                  24,
                  24,
                ),
                children: [
                  if (almanac != null) almanac,
                  const SizedBox(height: 48),
                  const Text('登录后开始记践行', textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  Center(
                    child: FilledButton(
                      onPressed: () => _openAuth(context),
                      child: const Text('去登录'),
                    ),
                  ),
                ],
              )
            : list.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      24,
                      showAlmanac ? 0 : 24,
                      24,
                      24,
                    ),
                    children: [
                      if (almanac != null) almanac,
                      const SizedBox(height: 48),
                      Text(
                        _emptyHint,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFF6B6B6B)),
                      ),
                    ],
                  )
                : ListView.builder(
                    controller: _scroll,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                    itemCount: (showAlmanac ? 1 : 0) +
                        list.length +
                        (list.length < all.length ? 1 : 0),
                    itemBuilder: (context, i) {
                      var index = i;
                      if (showAlmanac) {
                        if (index == 0) {
                          return Padding(
                            padding: const EdgeInsets.only(
                              left: 0,
                              right: 0,
                              bottom: 8,
                            ),
                            child: almanac,
                          );
                        }
                        index -= 1;
                      }
                      if (index >= list.length) {
                        return const Padding(
                          padding: EdgeInsets.all(16),
                          child: Center(
                            child: Text(
                              '加载更多…',
                              style: TextStyle(color: Color(0xFF888888)),
                            ),
                          ),
                        );
                      }
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _memoCard(context, store, list[index]),
                      );
                    },
                  ),
      ),
    );
  }

  Widget _memoCard(BuildContext context, AppStore store, PracticeListItem item) {
    final n = item.note;
    final done = widget.mode == kPracticeListCompleted || n.isCompleted;
    final recurringActive = !n.isCompleted &&
        isRecurringFreq(n.recurFreq) &&
        n.scheduleAt != null;
    final title = n.displayTitle;
    final summary = _excerpt(n);
    final muted = done ? const Color(0xFF9A9A9A) : const Color(0xFF6B6B6B);
    final titleColor = done ? const Color(0xFF9A9A9A) : const Color(0xFF1A1A1A);
    final bg = done ? const Color(0xFFF3F3F3) : Colors.white;

    return Material(
      color: bg,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: done ? const Color(0xFFE5E5E5) : const Color(0xFFDDDDDD),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => MemoDetailPage(
                noteId: n.id,
                occurrenceAt: item.occurrenceAt,
              ),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4, right: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              height: 1.4,
                              color: titleColor,
                              decoration: done
                                  ? TextDecoration.lineThrough
                                  : TextDecoration.none,
                            ),
                          ),
                          if (summary.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              summary,
                              maxLines: 5,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.5,
                                color: muted,
                                decoration: done
                                    ? TextDecoration.lineThrough
                                    : TextDecoration.none,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: '更多',
                    padding: EdgeInsets.zero,
                    icon: Icon(Icons.more_vert, size: 20, color: muted),
                    onSelected: (v) async {
                      if (v == 'edit') {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => NoteEditorPage(noteId: n.id),
                          ),
                        );
                      } else if (v == 'end') {
                        await _endSeries(store, n);
                      } else if (v == 'delete') {
                        await _confirmDelete(context, store, n);
                      }
                    },
                    itemBuilder: (ctx) => [
                      if (!done)
                        const PopupMenuItem(
                          value: 'edit',
                          child: Text('编辑'),
                        ),
                      if (recurringActive)
                        const PopupMenuItem(
                          value: 'end',
                          child: Text('结束重复'),
                        ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text('删除'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _footTime(item),
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ),
                  IconButton(
                    tooltip: n.isPinned ? '取消置顶' : '置顶',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      n.isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                      size: 20,
                      color: done
                          ? muted
                          : (n.isPinned
                              ? const Color(0xFF1A1A1A)
                              : const Color(0xFF888888)),
                    ),
                    onPressed: () => _togglePin(store, n),
                  ),
                  Checkbox(
                    value: done,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    onChanged: (_) => _toggleDone(store, item),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
