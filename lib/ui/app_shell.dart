import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../agent/agent_settings.dart';
import '../domain/models.dart';
import '../state/app_store.dart';
import '../update/app_update_banner.dart';
import 'about_page.dart';
import 'auth_page.dart';
import 'contact_feedback_page.dart';
import 'legal_doc_page.dart';
import 'mine_settings_page.dart';
import 'note_editor_page.dart';
import 'notes_home_page.dart';
import 'present_page.dart';
import 'rooms_page.dart';

/// 一级：当下 → 觉照 → 记持(+) → 念池 → 其他
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  /// 底部栏：0当下 1觉照 2加号 3念池 4其他
  static const _kNavPresent = 0;
  static const _kNavInsight = 1;
  static const _kNavCreate = 2;
  static const _kNavThought = 3;
  static const _kNavOther = 4;

  /// IndexedStack：0当下 1觉照 2念池
  static const _kPagePresent = 0;
  static const _kPageInsight = 1;
  static const _kPageThought = 2;

  int _pageIndex = _kPagePresent;
  bool? _wasGuest;
  DateTime? _lastResumePull;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AgentSettings.instance.load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (!mounted) return;
    final store = context.read<AppStore>();
    if (store.isGuest) return;
    final now = DateTime.now();
    if (_lastResumePull != null &&
        now.difference(_lastResumePull!) < const Duration(seconds: 8)) {
      return;
    }
    _lastResumePull = now;
    // ignore: unawaited_futures
    store.refreshMyCache();
  }

  void _syncDefaultTab(bool isGuest) {
    if (_wasGuest == null) {
      _wasGuest = isGuest;
      _pageIndex = isGuest ? _kPageInsight : _kPagePresent;
      return;
    }
    if (_wasGuest == isGuest) return;
    _wasGuest = isGuest;
    _pageIndex = isGuest ? _kPageInsight : _kPagePresent;
  }

  int get _navSelected {
    switch (_pageIndex) {
      case _kPageInsight:
        return _kNavInsight;
      case _kPageThought:
        return _kNavThought;
      case _kPagePresent:
      default:
        return _kNavPresent;
    }
  }

  Future<void> _onOtherAction() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 8),
                Text('其他', style: Theme.of(ctx).textTheme.titleMedium),
                const Divider(height: 16),
                ListTile(
                  leading: const Icon(Icons.settings_outlined),
                  title: const Text('账号设置'),
                  onTap: () => Navigator.pop(ctx, 'settings'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.support_agent_outlined),
                  title: const Text('联系与反馈'),
                  onTap: () => Navigator.pop(ctx, 'support'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.flag_outlined),
                  title: const Text('投诉举报'),
                  onTap: () => Navigator.pop(ctx, 'report'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('关于我们'),
                  onTap: () => Navigator.pop(ctx, 'about'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: const Text('隐私政策'),
                  onTap: () => Navigator.pop(ctx, 'privacy'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('用户协议'),
                  onTap: () => Navigator.pop(ctx, 'terms'),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || choice == null) return;
    final Widget? page = switch (choice) {
      'settings' => const MineSettingsPage(),
      'support' => const ContactFeedbackPage(),
      'report' => const ContactFeedbackPage(asReport: true),
      'about' => const AboutPage(),
      'privacy' => const LegalDocPage(kind: LegalDocKind.privacy),
      'terms' => const LegalDocPage(kind: LegalDocKind.terms),
      _ => null,
    };
    if (page == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => page),
    );
  }

  Future<void> _onCreateAction() async {
    final store = context.read<AppStore>();
    if (store.isGuest) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const AuthPage()),
      );
      return;
    }
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Text('记持', style: Theme.of(ctx).textTheme.titleMedium),
              const Divider(height: 16),
              ListTile(
                leading: const Icon(Icons.check_circle_outline),
                title: const Text('践行'),
                subtitle: const Text('添加践行'),
                onTap: () => Navigator.pop(ctx, 'practice'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.auto_stories_outlined),
                title: const Text('感悟'),
                subtitle: const Text('分享感悟'),
                onTap: () => Navigator.pop(ctx, 'insight'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.edit_note_outlined),
                title: const Text('碎碎念'),
                subtitle: const Text('新念头'),
                onTap: () => Navigator.pop(ctx, 'thought'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (!mounted || choice == null) return;
    final kind = switch (choice) {
      'practice' => kNoteKindPractice,
      'insight' => kNoteKindInsight,
      _ => kNoteKindThought,
    };
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NoteEditorPage(initialKind: kind),
      ),
    );
  }

  void _onNavSelected(int i) {
    if (i == _kNavCreate) {
      _onCreateAction();
      return;
    }
    if (i == _kNavOther) {
      _onOtherAction();
      return;
    }
    setState(() {
      if (i == _kNavPresent) {
        _pageIndex = _kPagePresent;
      } else if (i == _kNavInsight) {
        _pageIndex = _kPageInsight;
      } else if (i == _kNavThought) {
        _pageIndex = _kPageThought;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    _syncDefaultTab(store.isGuest);

    final pages = <Widget>[
      const PresentPage(),
      const RoomsPage(),
      const NotesHomePage(),
    ];

    final safeIndex = _pageIndex.clamp(0, pages.length - 1);

    return Scaffold(
      // 当下 / 觉照 / 念池 各自带 AppBar（含顶栏 +）
      body: AppUpdateHost(
        child: IndexedStack(
          index: safeIndex,
          children: pages,
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _navSelected,
        onDestinationSelected: _onNavSelected,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.wb_sunny_outlined),
            selectedIcon: Icon(Icons.wb_sunny),
            label: '当下',
          ),
          const NavigationDestination(
            icon: Icon(Icons.self_improvement_outlined),
            selectedIcon: Icon(Icons.self_improvement),
            label: '觉照',
          ),
          NavigationDestination(
            icon: _CreateNavIcon(selected: false),
            selectedIcon: _CreateNavIcon(selected: true),
            label: ' ',
          ),
          const NavigationDestination(
            icon: Icon(Icons.edit_note_outlined),
            selectedIcon: Icon(Icons.edit_note),
            label: '念池',
          ),
          const NavigationDestination(
            icon: Icon(Icons.more_horiz),
            selectedIcon: Icon(Icons.more_horiz),
            label: '其他',
          ),
        ],
      ),
    );
  }
}

/// 中间加号：黑底白加，比两侧图标更醒目。
class _CreateNavIcon extends StatelessWidget {
  const _CreateNavIcon({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: const Color(0xFF111111),
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: const Icon(Icons.add, color: Colors.white, size: 28),
    );
  }
}
