import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/memo_sort.dart';
import '../domain/models.dart';
import '../domain/note_title.dart';
import '../state/app_store.dart';
import 'auth_page.dart';
import 'busy.dart';
import 'format.dart';
import 'note_editor_page.dart';

/// 底部「念池」：念头卡片（置顶排序；无办结）。
class NotesHomePage extends StatefulWidget {
  const NotesHomePage({super.key});

  @override
  State<NotesHomePage> createState() => _NotesHomePageState();
}

class _NotesHomePageState extends State<NotesHomePage> {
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
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels < _scroll.position.maxScrollExtent - 120) {
      return;
    }
    final store = context.read<AppStore>();
    final total =
        store.isGuest ? 0 : sortThoughtsForList(store.notes).length;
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
        builder: (_) =>
            const NoteEditorPage(initialKind: kNoteKindThought),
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
        title: const Text('删除这条念头？'),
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
    if (ok != true || !context.mounted) return;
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

  String _excerpt(Note n) {
    final plain =
        plainTextFromNoteBody(n.body).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (plain.isEmpty) return '';
    return plain.length > 180 ? '${plain.substring(0, 180)}…' : plain;
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final guest = store.isGuest;
    final all = guest ? const <Note>[] : sortThoughtsForList(store.notes);
    final showCount = _visible < _pageSize ? _pageSize : _visible;
    final list = all.take(showCount).toList();
    final hasMore = list.length < all.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('念池'),
        actions: [
          if (guest)
            TextButton(
              onPressed: () => _openAuth(context),
              child: const Text('登录'),
            )
          else
            IconButton(
              tooltip: '新念头',
              icon: const Icon(Icons.add),
              onPressed: () => _openNew(context, store),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _onRefresh(store),
        child: guest
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(24),
                children: [
                  const SizedBox(height: 48),
                  const Text(
                    '登录后开始写念头',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: FilledButton(
                      onPressed: () => _openAuth(context),
                      child: const Text('去登录'),
                    ),
                  ),
                ],
              )
            : all.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(24),
                    children: const [
                      SizedBox(height: 48),
                      Text(
                        '还没有念头。点右上角 ＋ 写一条。\n下拉可刷新。',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  )
                : ListView.builder(
                    controller: _scroll,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    itemCount: list.length + (hasMore ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (i >= list.length) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: Text(
                              '上拉加载更多…',
                              style: TextStyle(color: Color(0xFF888888)),
                            ),
                          ),
                        );
                      }
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _thoughtCard(context, store, list[i]),
                      );
                    },
                  ),
      ),
    );
  }

  Widget _thoughtCard(BuildContext context, AppStore store, Note n) {
    final title = n.displayTitle;
    final summary = _excerpt(n);
    final muted = const Color(0xFF6B6B6B);
    final pinned = n.isPinned;

    return Material(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFDDDDDD)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => NoteEditorPage(noteId: n.id),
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
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              height: 1.4,
                              color: Color(0xFF1A1A1A),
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
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '删除',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    icon: Icon(Icons.delete_outline, size: 20, color: muted),
                    onPressed: () => _confirmDelete(context, store, n),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      formatFriendlyWhen(n.updatedAt),
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ),
                  IconButton(
                    tooltip: pinned ? '取消置顶' : '置顶',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _togglePin(store, n),
                    icon: Icon(
                      pinned ? Icons.push_pin : Icons.push_pin_outlined,
                      size: 20,
                      color: pinned ? const Color(0xFFE91E63) : muted,
                    ),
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
