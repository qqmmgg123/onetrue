import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/memo_sort.dart';
import '../domain/models.dart';
import '../state/app_store.dart';
import 'auth_page.dart';
import 'calendar_page.dart';
import 'memo_list_page.dart';
import 'note_editor_page.dart';

/// 一级「当下」：今日 / 已过期 / 未排期 / 已办结 / 日历（顶栏与觉照一致）。
class PresentPage extends StatefulWidget {
  const PresentPage({super.key});

  @override
  State<PresentPage> createState() => _PresentPageState();
}

class _PresentPageState extends State<PresentPage>
    with SingleTickerProviderStateMixin {
  static const _tabs = [
    (kPracticeListToday, '今日'),
    (kPracticeListExpired, '已过期'),
    (kPracticeListUnscheduled, '未排期'),
    (kPracticeListCompleted, '已办结'),
    ('calendar', '日历'),
  ];

  late final TabController _tabsCtrl;

  @override
  void initState() {
    super.initState();
    _tabsCtrl = TabController(length: _tabs.length, vsync: this);
  }

  @override
  void dispose() {
    _tabsCtrl.dispose();
    super.dispose();
  }

  Future<void> _openAuth() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AuthPage()),
    );
  }

  Future<void> _openNewPractice(AppStore store) async {
    if (store.isGuest) {
      await _openAuth();
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            const NoteEditorPage(initialKind: kNoteKindPractice),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final guest = store.isGuest;

    return Scaffold(
      appBar: AppBar(
        title: const Text('当下'),
        actions: [
          if (guest)
            TextButton(
              onPressed: _openAuth,
              child: const Text('登录'),
            )
          else
            IconButton(
              tooltip: '添加践行',
              icon: const Icon(Icons.add),
              onPressed: () => _openNewPractice(store),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(40),
          child: Align(
            alignment: Alignment.center,
            child: TabBar(
              controller: _tabsCtrl,
              isScrollable: true,
              tabs: [
                for (final t in _tabs) Tab(height: 36, text: t.$2),
              ],
            ),
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabsCtrl,
        children: [
          for (final t in _tabs)
            if (t.$1 == 'calendar')
              const CalendarPage()
            else
              MemoListPage(mode: t.$1),
        ],
      ),
    );
  }
}
