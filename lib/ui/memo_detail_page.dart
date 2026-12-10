import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/models.dart';
import '../domain/note_recur.dart';
import '../state/app_store.dart';
import 'busy.dart';
import 'format.dart';
import 'memo_quill_preview.dart';
import 'note_editor_page.dart';
import 'practice_scope_dialog.dart';

/// 践行详情：富文本正文；可编辑 / 删除（重复系列可选作用域）。
class MemoDetailPage extends StatelessWidget {
  const MemoDetailPage({
    super.key,
    required this.noteId,
    this.occurrenceAt,
  });

  final int noteId;

  /// 日历/列表点开的某一实例时间。
  final DateTime? occurrenceAt;

  Future<void> _confirmDelete(
    BuildContext context,
    AppStore store,
    Note note,
  ) async {
    final recurring =
        note.isScheduledPractice && isRecurringFreq(note.recurFreq);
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

    final scope = await showPracticeScopeDialog(
      context,
      title: '删除重复践行',
      actionLabel: '删除',
    );
    if (scope == null || !context.mounted) return;

    final at = occurrenceAt ?? note.scheduleAt ?? DateTime.now();
    await runBusy(
      context,
      message: '正在删除…',
      task: () => store.deletePracticeOccurrence(
        id: note.id,
        occurrenceAt: at,
        scope: scope,
      ),
    );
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
        body: const Center(child: Text('已删除或不存在')),
      );
    }
    final n = note;
    final seriesAt = occurrenceAt ?? n.scheduleAt;
    final ov =
        seriesAt == null ? null : n.recurExceptions.overrideFor(seriesAt);
    final title = (ov?.title?.trim().isNotEmpty == true)
        ? ov!.title!.trim()
        : n.displayTitle;
    final body = ov?.body ?? n.body;
    final span = seriesAt == null
        ? null
        : occurrenceDisplaySpan(n, seriesAt);
    final when = span == null
        ? ''
        : span.allDay
            ? '全天 · ${ymd(span.start)}'
            : (span.end.difference(span.start).inMinutes >= 1
                ? '${ymdHm(span.start)} – ${ymdHm(span.end)}'
                : ymdHm(span.start));

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (!n.isCompleted)
            IconButton(
              tooltip: '编辑',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => NoteEditorPage(
                      noteId: n.id,
                      initialOccurrenceAt: seriesAt,
                    ),
                  ),
                );
              },
            ),
          IconButton(
            tooltip: '删除',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _confirmDelete(context, store, n),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
        children: [
          if (when.isNotEmpty) ...[
            Text(when, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 12),
          ],
          if (body.trim().isEmpty)
            const Text('（无正文）', style: TextStyle(color: Color(0xFF888888)))
          else
            MemoQuillPreview(body: body, format: n.format),
        ],
      ),
    );
  }
}
