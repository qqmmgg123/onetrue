import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/models.dart';
import '../domain/note_recur.dart';
import '../state/app_store.dart';
import 'busy.dart';
import 'format.dart';
import 'memo_quill_preview.dart';
import 'note_editor_page.dart';
import 'note_quill.dart';

/// 践行详情：富文本正文；可编辑 / 删除（重复系列可选仅此次或全部）。
class MemoDetailPage extends StatelessWidget {
  const MemoDetailPage({
    super.key,
    required this.noteId,
    this.occurrenceAt,
  });

  final int noteId;

  /// 日历点开的某一实例时间；删除「仅此次」时用。
  final DateTime? occurrenceAt;

  Future<void> _confirmDelete(
    BuildContext context,
    AppStore store,
    Note note,
  ) async {
    final recurring = note.isScheduledPractice &&
        isRecurringFreq(note.recurFreq);
    if (!recurring) {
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
      if (ok != true || !context.mounted) return;
      await runBusy(
        context,
        message: '正在删除…',
        task: () => store.removeNote(note.id),
      );
      if (!context.mounted) return;
      Navigator.of(context).pop();
      return;
    }

    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除重复践行'),
        content: Text('「${note.displayTitle}」是重复系列，要删除哪一种？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'one'),
            child: const Text('仅此次'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'all'),
            child: const Text('全部重复'),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;

    if (choice == 'all') {
      await runBusy(
        context,
        message: '正在删除…',
        task: () => store.removeNote(note.id),
      );
      if (!context.mounted) return;
      Navigator.of(context).pop();
      return;
    }

    final after = occurrenceAt ??
        note.scheduleAt ??
        DateTime.now();
    final next = nextOccurrenceAfter(note, after);
    if (next == null) {
      await runBusy(
        context,
        message: '正在删除…',
        task: () => store.removeNote(note.id),
      );
    } else {
      final newRemind = remindAtFromOffset(next, note.remindOffsetMin);
      await runBusy(
        context,
        message: '正在跳过此次…',
        task: () => store.saveNote(
          id: note.id,
          scheduleAt: next,
          remindAt: newRemind,
          clearRemindAt: newRemind == null,
        ),
      );
    }
    if (!context.mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    Note? note;
    for (final n in store.notes) {
      if (n.id == noteId) {
        note = n;
        break;
      }
    }

    if (note == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('践行')),
        body: const Center(child: Text('这条践行已不存在。')),
      );
    }

    final n = note;
    final title = n.hasTitle ? n.title.trim() : n.displayTitle;
    final when = occurrenceAt ?? n.scheduleAt;

    return Scaffold(
      appBar: AppBar(
        title: const Text('践行'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => NoteEditorPage(noteId: n.id),
                ),
              );
            },
            child: const Text('编辑'),
          ),
          TextButton(
            onPressed: () => _confirmDelete(context, store, n),
            child: const Text('删除'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            when != null
                ? '排期 ${ymdHm(when.toLocal())}'
                : '添加时间 ${ymdHm(n.updatedAt.toLocal())}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (n.isScheduledPractice && isRecurringFreq(n.recurFreq)) ...[
            const SizedBox(height: 4),
            Text(
              noteRecurRemindSummary(n),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 16),
          MemoQuillPreview(
            body: n.body,
            format: n.format.isEmpty ? kStoredQuill : n.format,
            scrollable: false,
            enableSelection: true,
          ),
        ],
      ),
    );
  }
}
