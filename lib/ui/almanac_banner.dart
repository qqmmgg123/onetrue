import 'package:flutter/material.dart';

import '../auth/auth_service.dart';
import '../domain/almanac.dart';
import '../domain/daily_ops.dart';
import '../social/daily_ops_api.dart';
import '../social/social_api.dart';

/// 当下「今日」顶上：无运营则自动黄历；有运营则只显示运营文案（可含占位符）。
class AlmanacBanner extends StatefulWidget {
  const AlmanacBanner({
    super.key,
    this.onReady,
    this.hidden = false,
  });

  /// 首次加载完成（成功或失败）后回调一次，供父级与践行列表同步显示。
  final VoidCallback? onReady;

  /// 为 true 时仍后台加载，但不渲染（父级统一 loading）。
  final bool hidden;

  @override
  State<AlmanacBanner> createState() => _AlmanacBannerState();
}

class _AlmanacBannerState extends State<AlmanacBanner> {
  AlmanacInfo? _info;
  String _opsText = '';
  bool _loading = true;
  bool _isAdmin = false;
  bool _readyNotified = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _notifyReady() {
    if (_readyNotified) return;
    _readyNotified = true;
    widget.onReady?.call();
  }

  Future<void> _load() async {
    AlmanacInfo? info;
    try {
      info = getAlmanac();
    } catch (_) {
      info = null;
    }
    var ops = '';
    var admin = false;
    try {
      final fields = await DailyOpsApi.instance.fetchFields();
      ops = opsTextFromFields(fields);
      final uid = AuthService.instance.currentUser?.id.trim() ?? '';
      if (uid.isNotEmpty) {
        final me = await SocialApi.instance.fetchProfile(uid);
        admin = me?.isAdmin == true;
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _info = info;
      _opsText = ops;
      _isAdmin = admin;
      _loading = false;
    });
    _notifyReady();
  }

  Future<void> _editOps() async {
    final info = _info;
    if (info == null) return;
    final ctrl = TextEditingController(text: _opsText);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('编辑今日运营文案'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '有内容则只显示本文（可用 {{lunar}} {{jieqiHint}} {{yi}} {{ji}} 等占位符）。'
                '清空则恢复自动黄历。',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                maxLines: 8,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                  labelText: '运营文案',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final text = ctrl.text.trim();
    try {
      await DailyOpsApi.instance.upsertFields(
        fields: text.isEmpty ? <String, dynamic>{} : {'opsText': text},
      );
      if (!mounted) return;
      setState(() => _opsText = text);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已保存今日文案')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('保存失败：$e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || widget.hidden) {
      return const SizedBox.shrink();
    }
    final info = _info;
    if (info == null) return const SizedBox.shrink();

    final muted = Theme.of(context).textTheme.bodySmall?.color ??
        const Color(0xFF6B6B6B);

    TextStyle lineStyle({bool title = false}) => TextStyle(
          fontSize: title ? 16 : 14,
          height: 1.45,
          fontWeight: title ? FontWeight.w600 : FontWeight.w400,
          color: title ? const Color(0xFF1A1A1A) : muted,
        );

    final ops = _opsText.trim();
    Widget body;
    if (ops.isNotEmpty) {
      final filled = fillDailyOpsPlaceholders(ops, info);
      body = Text(
        filled,
        style: lineStyle(title: true).copyWith(
          fontWeight: FontWeight.w400,
          height: 1.55,
        ),
      );
    } else {
      final line1 = [
        info.lunarText,
        if (info.jieqi.isNotEmpty) info.jieqi,
      ].join(' · ');
      final festival = info.festivals.isNotEmpty
          ? '节日：${info.festivals.join('、')}'
          : (info.jieqi.isEmpty && info.jieqiHint.isNotEmpty
              ? info.jieqiHint
              : '');
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(line1, style: lineStyle(title: true)),
          if (festival.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(festival, style: lineStyle()),
          ],
          if (info.yi.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '宜  ',
                    style: lineStyle().copyWith(
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF333333),
                    ),
                  ),
                  TextSpan(text: info.yi.join('、'), style: lineStyle()),
                ],
              ),
            ),
          ],
          if (info.ji.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '忌  ',
                    style: lineStyle().copyWith(
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF333333),
                    ),
                  ),
                  TextSpan(text: info.ji.join('、'), style: lineStyle()),
                ],
              ),
            ),
          ],
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: const Color(0xFFF7F7F7),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE8E8E8)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            body,
            if (_isAdmin) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _editOps,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: Text(ops.isEmpty ? '编辑今日' : '改运营文案'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
