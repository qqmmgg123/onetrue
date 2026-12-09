import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../legal/legal_content.dart';
import '../state/app_store.dart';
import '../update/app_update_banner.dart';
import '../update/shorebird_update.dart';
import 'about_page.dart';
import 'auth_page.dart';
import 'busy.dart';
import 'contact_feedback_page.dart';
import 'legal_doc_page.dart';
import 'sync_dialog.dart';

/// 「其他 → 设置」：账号与本机偏好（原求索「我的 → 设置」）。
class MineSettingsPage extends StatefulWidget {
  const MineSettingsPage({super.key});

  @override
  State<MineSettingsPage> createState() => _MineSettingsPageState();
}

class _MineSettingsPageState extends State<MineSettingsPage> {
  String _patchStatus = '读取中…';

  @override
  void initState() {
    super.initState();
    _refreshPatchStatus();
  }

  Future<void> _refreshPatchStatus() async {
    final s = await ShorebirdUpdate.instance.statusSubtitle();
    if (mounted) setState(() => _patchStatus = s);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final email = store.user?.emailMasked ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('账号设置')),
      body: ListView(
        children: [
          if (email.isNotEmpty) ...[
            ListTile(
              title: const Text('邮箱'),
              subtitle: Text(email),
            ),
            const Divider(height: 1),
          ],
          ListTile(
            title: const Text('检查更新'),
            subtitle: Text('热更新：$_patchStatus'),
            onTap: () async {
              await runManualUpdateCheck(context);
              await _refreshPatchStatus();
            },
          ),
          const Divider(height: 1),
          if (store.isLandlord) ...[
            ListTile(
              title: const Text('刷新数据'),
              subtitle: const Text('拉取我的云端最新数据'),
              onTap: () => runSyncDialog(context, store),
            ),
            const Divider(height: 1),
            ListTile(
              title: const Text('8 秒后测试闹钟'),
              onTap: () async {
                try {
                  await store.testNotification();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          '已预约约 8 秒后提醒。请保持屏幕亮着、不要杀后台；'
                          '若仍无声，到系统设置打开本 App 的通知与「闹钟和提醒」权限。',
                        ),
                        duration: Duration(seconds: 6),
                      ),
                    );
                  }
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('$e')),
                    );
                  }
                }
              },
            ),
            const Divider(height: 1),
            ListTile(
              title: const Text('退出登录'),
              onTap: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('退出登录？'),
                    content: const Text('将清空本机业务缓存并回到游客模式。'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('取消'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('退出'),
                      ),
                    ],
                  ),
                );
                if (ok == true && context.mounted) {
                  await runBusy(
                    context,
                    message: '正在退出…',
                    task: () => store.logout(),
                  );
                  if (context.mounted) Navigator.of(context).pop();
                }
              },
            ),
          ] else
            ListTile(
              title: const Text('登录 / 注册'),
              subtitle: const Text('登录后可同步与上架'),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AuthPage()),
                );
              },
            ),
          const Divider(height: 1),
          ListTile(
            title: const Text(LegalContent.privacyTitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      const LegalDocPage(kind: LegalDocKind.privacy),
                ),
              );
            },
          ),
          const Divider(height: 1),
          ListTile(
            title: const Text(LegalContent.termsTitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      const LegalDocPage(kind: LegalDocKind.terms),
                ),
              );
            },
          ),
          const Divider(height: 1),
          ListTile(
            title: const Text('关于我们'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AboutPage()),
              );
            },
          ),
          if (store.isLandlord) ...[
            const Divider(height: 1),
            ListTile(
              title: const Text('申请注销账号'),
              subtitle: const Text('通过反馈或邮件申请，人工处理'),
              onTap: () async {
                final go = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('注销账号'),
                    content: Text(
                      '注销后将无法登录并可能删除云端个人数据（法律另有规定除外）。'
                      '请通过「联系反馈」提交注销申请，或发送邮件至 '
                      '${LegalContent.supportEmail}。',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('取消'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('去反馈'),
                      ),
                    ],
                  ),
                );
                if (go == true && context.mounted) {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const ContactFeedbackPage(),
                    ),
                  );
                }
              },
            ),
          ],
        ],
      ),
    );
  }
}
