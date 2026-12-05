import 'package:flutter/material.dart';
import 'package:lpinyin/lpinyin.dart';

bool isHanChar(String ch) {
  if (ch.isEmpty) return false;
  final c = ch.codeUnitAt(0);
  return (c >= 0x3400 && c <= 0x9fff) || (c >= 0xf900 && c <= 0xfaff);
}

String pinyinForChar(String ch) {
  if (!isHanChar(ch)) return '';
  try {
    final py = PinyinHelper.getPinyin(
      ch,
      separator: '',
      format: PinyinFormat.WITH_TONE_MARK,
    );
    return py.trim();
  } catch (_) {
    return '';
  }
}

/// 汉字上方带声调拼音。每个字符（含标点）同一占位高度，避免基线漂移「飘字」。
class PinyinText extends StatelessWidget {
  const PinyinText(
    this.text, {
    super.key,
    this.style,
    this.pinyinStyle,
    this.textAlign = TextAlign.start,
  });

  final String text;
  final TextStyle? style;
  final TextStyle? pinyinStyle;
  final TextAlign textAlign;

  CrossAxisAlignment get _cross {
    switch (textAlign) {
      case TextAlign.center:
      case TextAlign.justify:
        return CrossAxisAlignment.center;
      case TextAlign.right:
      case TextAlign.end:
        return CrossAxisAlignment.end;
      default:
        return CrossAxisAlignment.start;
    }
  }

  WrapAlignment get _wrapAlign {
    switch (textAlign) {
      case TextAlign.center:
        return WrapAlignment.center;
      case TextAlign.right:
      case TextAlign.end:
        return WrapAlignment.end;
      default:
        return WrapAlignment.start;
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = (style ?? DefaultTextStyle.of(context).style).copyWith(
      height: 1.15,
    );
    final fontSize = base.fontSize ?? 16;
    final pyFontSize = fontSize * 0.52;
    final pyStyle = pinyinStyle ??
        base.copyWith(
          fontSize: pyFontSize,
          height: 1.0,
          color: const Color(0xFF666666),
          fontWeight: FontWeight.w400,
        );
    // 拼音行固定高度，无拼音的标点也占同一行，汉字与标点底对齐
    final pySlotH = pyFontSize * 1.25;

    final lines = text.replaceAll('\r\n', '\n').split('\n');
    return Column(
      crossAxisAlignment: _cross,
      children: [
        for (var i = 0; i < lines.length; i++) ...[
          if (i > 0) SizedBox(height: fontSize * 0.55),
          Wrap(
            alignment: _wrapAlign,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              for (final ch in lines[i].characters)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 0.6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: pySlotH,
                        child: isHanChar(ch)
                            ? Text(
                                pinyinForChar(ch),
                                style: pyStyle,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.visible,
                              )
                            : const SizedBox.shrink(),
                      ),
                      Text(ch, style: base),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
