import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/baked_env.dart';
import '../legal/legal_content.dart';

class _FeedbackItem {
  _FeedbackItem({
    required this.id,
    required this.body,
    required this.contact,
    required this.createdAt,
  });

  final String id;
  final String body;
  final String contact;
  final DateTime createdAt;

  factory _FeedbackItem.fromMap(Map<String, dynamic> m) {
    final raw = m['created_at'];
    return _FeedbackItem(
      id: '${m['id'] ?? ''}',
      body: '${m['body'] ?? ''}',
      contact: '${m['contact'] ?? ''}',
      createdAt: DateTime.tryParse('$raw')?.toLocal() ?? DateTime.now(),
    );
  }
}

/// 联系与反馈 / 投诉举报（Supabase feedback 表 + RLS）。
class ContactFeedbackPage extends StatefulWidget {
  const ContactFeedbackPage({
    super.key,
    this.asReport = false,
    this.initialTarget = '',
  });

  /// true：投诉举报模式
  final bool asReport;

  /// 预填被举报对象说明（如文章标题/链接）
  final String initialTarget;

  @override
  State<ContactFeedbackPage> createState() => _ContactFeedbackPageState();
}

class _ContactFeedbackPageState extends State<ContactFeedbackPage> {
  bool _composeView = false;

  @override
  void initState() {
    super.initState();
    if (widget.asReport) _composeView = true;
  }

  @override
  Widget build(BuildContext context) {
    if (_composeView) {
      return _FeedbackComposePage(
        asReport: widget.asReport,
        initialTarget: widget.initialTarget,
        onBack: () {
          if (widget.asReport) {
            Navigator.of(context).pop();
          } else {
            setState(() => _composeView = false);
          }
        },
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('联系与反馈')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          Text(
            '使用问题、账号与上架相关，可通过下方方式联系我们，或提交应用内反馈。',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 20),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('邮箱'),
            subtitle: const Text(LegalContent.supportEmail),
            trailing: IconButton(
              tooltip: '复制',
              icon: const Icon(Icons.copy_outlined, size: 20),
              onPressed: () async {
                await Clipboard.setData(
                  const ClipboardData(text: LegalContent.supportEmail),
                );
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已复制邮箱')),
                );
              },
            ),
          ),
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('提交反馈'),
            subtitle: const Text('意见与问题'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() => _composeView = true),
          ),
        ],
      ),
    );
  }
}

class _FeedbackComposePage extends StatefulWidget {
  const _FeedbackComposePage({
    required this.onBack,
    this.asReport = false,
    this.initialTarget = '',
  });

  final VoidCallback onBack;
  final bool asReport;
  final String initialTarget;

  @override
  State<_FeedbackComposePage> createState() => _FeedbackComposePageState();
}

class _FeedbackComposePageState extends State<_FeedbackComposePage> {
  final _bodyCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  final _targetCtrl = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<_FeedbackItem> _items = const [];

  SupabaseClient get _client => Supabase.instance.client;
  String? get _uid => _client.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _bodyCtrl.addListener(() => setState(() {}));
    if (widget.initialTarget.trim().isNotEmpty) {
      _targetCtrl.text = widget.initialTarget.trim();
    }
    _load();
  }

  @override
  void dispose() {
    _bodyCtrl.dispose();
    _contactCtrl.dispose();
    _targetCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!BakedEnv.hasSupabase || _uid == null) {
      setState(() {
        _loading = false;
        _items = const [];
        _error = _uid == null ? '请先登录后再提交' : null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _client
          .from('feedback')
          .select('id, body, contact, created_at')
          .eq('user_id', _uid!)
          .order('created_at', ascending: false)
          .limit(100);
      final list = <_FeedbackItem>[];
      for (final r in (rows as List)) {
        list.add(_FeedbackItem.fromMap(Map<String, dynamic>.from(r as Map)));
      }
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载失败：$e';
      });
    }
  }

  Future<void> _submit() async {
    final text = _bodyCtrl.text.trim();
    if (text.isEmpty) return;
    if (_uid == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先登录')),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final target = _targetCtrl.text.trim();
      final prefix = widget.asReport
          ? '[投诉举报]${target.isNotEmpty ? ' 对象:$target' : ''}\n'
          : '';
      final row = await _client
          .from('feedback')
          .insert({
            'user_id': _uid,
            'body': '$prefix$text',
            'contact': _contactCtrl.text.trim(),
          })
          .select('id, body, contact, created_at')
          .single();
      final item = _FeedbackItem.fromMap(Map<String, dynamic>.from(row as Map));
      if (!mounted) return;
      setState(() {
        _bodyCtrl.clear();
        if (widget.asReport) _targetCtrl.clear();
        _items = [item, ..._items];
        _busy = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(widget.asReport ? '举报已提交，我们会尽快处理' : '已提交反馈'),
        ),
      );
      if (widget.asReport && mounted) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('提交失败：$e')),
      );
    }
  }

  String _fmt(DateTime d) {
    final mm = d.month.toString().padLeft(2, '0');
    final dd = d.day.toString().padLeft(2, '0');
    final hh = d.hour.toString().padLeft(2, '0');
    final mi = d.minute.toString().padLeft(2, '0');
    return '${d.year}-$mm-$dd $hh:$mi';
  }

  @override
  Widget build(BuildContext context) {
    final isReport = widget.asReport;
    return Scaffold(
      appBar: AppBar(
        title: Text(isReport ? '投诉举报' : '我的反馈'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: widget.onBack,
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          Text(
            isReport
                ? '请描述违法违规、侵权或不适内容。我们会尽快核查处理。'
                : '描述问题或建议，我们会尽快查看。',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 16),
          if (isReport) ...[
            TextField(
              controller: _targetCtrl,
              decoration: const InputDecoration(
                labelText: '举报对象（可选）',
                hintText: '文章标题、作者或链接说明',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _bodyCtrl,
            maxLines: 5,
            maxLength: 4000,
            decoration: InputDecoration(
              labelText: isReport ? '举报说明' : '反馈内容',
              alignLabelWithHint: true,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _contactCtrl,
            decoration: const InputDecoration(
              labelText: '联系方式（可选）',
              hintText: '邮箱 / 微信号等',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy || _bodyCtrl.text.trim().isEmpty ? null : _submit,
            child: Text(
              _busy
                  ? '提交中…'
                  : (isReport ? '提交举报' : '提交反馈'),
            ),
          ),
          if (!isReport) ...[
            const SizedBox(height: 28),
            Text('已提交', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              )
            else if (_items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('还没有反馈记录'),
              )
            else
              ..._items.map(
                (it) => Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _fmt(it.createdAt),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(it.body),
                      if (it.contact.trim().isNotEmpty)
                        Text(
                          '联系：${it.contact}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
