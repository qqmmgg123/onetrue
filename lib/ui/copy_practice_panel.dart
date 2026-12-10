import 'package:flutter/material.dart';

import '../domain/copy_practice.dart';
import 'hanzi_stroke_view.dart';
import 'widgets/pinyin_text.dart';

/// 感悟阅读内的抄写练习：逐句对照 + 当前字笔画。
class CopyPracticePanel extends StatefulWidget {
  const CopyPracticePanel({
    super.key,
    required this.plainBody,
    this.showPinyin = false,
    this.onExit,
  });

  final String plainBody;
  final bool showPinyin;
  final VoidCallback? onExit;

  @override
  State<CopyPracticePanel> createState() => _CopyPracticePanelState();
}

class _CopyPracticePanelState extends State<CopyPracticePanel> {
  late List<String> _units;
  var _idx = 0;
  var _peek = true;
  var _strict = true;
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  final _inputKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _units = splitCopyUnits(widget.plainBody);
    _input.addListener(() => setState(() {}));
    _inputFocus.addListener(_ensureInputVisible);
  }

  @override
  void didUpdateWidget(covariant CopyPracticePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plainBody != widget.plainBody) {
      _units = splitCopyUnits(widget.plainBody);
      _idx = 0;
      _input.text = '';
    }
  }

  void _ensureInputVisible() {
    if (!_inputFocus.hasFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _inputKey.currentContext;
      if (ctx == null || !mounted) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.15,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    _inputFocus.removeListener(_ensureInputVisible);
    _inputFocus.dispose();
    _input.dispose();
    super.dispose();
  }

  void _go(int delta) {
    setState(() {
      _idx = (_idx + delta).clamp(0, _units.isEmpty ? 0 : _units.length - 1);
      _input.text = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (_units.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Expanded(child: Text('没有可抄写的正文')),
            TextButton(onPressed: widget.onExit, child: const Text('退出抄写')),
          ],
        ),
      );
    }

    final safeIdx = _idx.clamp(0, _units.length - 1);
    final target = _units[safeIdx];
    final cmp = compareCopyInput(target, _input.text);
    final focusI = nextHanIndex(target, _input.text);
    final tChars = copyTargetChars(target);
    final focusChar =
        focusI >= 0 && focusI < tChars.length ? tChars[focusI] : '';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '${safeIdx + 1} / ${_units.length}',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('看原文'),
                selected: _peek,
                onSelected: (v) => setState(() => _peek = v),
              ),
              const SizedBox(width: 6),
              FilterChip(
                label: const Text('对字'),
                selected: _strict,
                onSelected: (v) => setState(() => _strict = v),
              ),
              const Spacer(),
              TextButton(onPressed: widget.onExit, child: const Text('退出')),
            ],
          ),
          const SizedBox(height: 8),
          if (_peek)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF7F7F8),
                borderRadius: BorderRadius.circular(8),
              ),
              child: widget.showPinyin
                  ? PinyinText(
                      target,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            height: 1.5,
                            fontWeight: FontWeight.w600,
                          ),
                    )
                  : Text(
                      target,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            height: 1.5,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
            )
          else
            Text(
              '原文已隐藏 · 凭记忆抄写',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (_strict) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 2,
              runSpacing: 4,
              children: [
                for (var i = 0; i < tChars.length; i++)
                  _CompareChip(
                    ch: tChars[i],
                    status: cmp.status[i],
                    focused: i == focusI,
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          // 始终左右排：笔画在输入框右侧，避免落在键盘下方
          LayoutBuilder(
            builder: (context, box) {
              final strokeSize = box.maxWidth < 360 ? 96.0 : 120.0;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      key: _inputKey,
                      focusNode: _inputFocus,
                      controller: _input,
                      maxLines: 4,
                      minLines: 3,
                      onTap: _ensureInputVisible,
                      decoration: const InputDecoration(
                        labelText: '抄写',
                        hintText: '在此逐字抄写本句…',
                        border: OutlineInputBorder(),
                        alignLabelWithHint: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    children: [
                      Text(
                        focusChar.isEmpty
                            ? '笔画'
                            : '笔画 · $focusChar',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 4),
                      HanziStrokeView(
                        char: focusChar,
                        size: strokeSize,
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton(
                onPressed: safeIdx <= 0 ? null : () => _go(-1),
                child: const Text('上一句'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: safeIdx >= _units.length - 1 ||
                        (_strict && !cmp.done)
                    ? null
                    : () => _go(1),
                child: Text(
                  safeIdx >= _units.length - 1
                      ? '已是最后一句'
                      : (_strict && !cmp.done)
                          ? '抄对后再下一句'
                          : '下一句',
                ),
              ),
            ],
          ),
          if (_strict && cmp.extra)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '多打了字，请对照删减',
                style: TextStyle(color: cs.error, fontSize: 13),
              ),
            ),
          if (_strict && cmp.done)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                '本句已抄对',
                style: TextStyle(
                  color: Color(0xFF2E7D32),
                  fontSize: 13,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CompareChip extends StatelessWidget {
  const _CompareChip({
    required this.ch,
    required this.status,
    required this.focused,
  });

  final String ch;
  final CopyCharStatus status;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    Color bg;
    Color fg;
    switch (status) {
      case CopyCharStatus.ok:
        bg = const Color(0xFFE8F5E9);
        fg = const Color(0xFF1B5E20);
        break;
      case CopyCharStatus.bad:
        bg = const Color(0xFFFFEBEE);
        fg = const Color(0xFFB71C1C);
        break;
      case CopyCharStatus.skip:
        bg = Colors.transparent;
        fg = const Color(0xFF999999);
        break;
      case CopyCharStatus.pending:
        bg = const Color(0xFFF5F5F5);
        fg = const Color(0xFF666666);
        break;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: focused
            ? Border.all(color: const Color(0xFF111111), width: 1.2)
            : null,
      ),
      child: Text(ch, style: TextStyle(color: fg, fontSize: 18, height: 1.2)),
    );
  }
}
