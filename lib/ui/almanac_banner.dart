import 'package:flutter/material.dart';

import '../domain/almanac.dart';

/// 当下「今日」顶上：农历、节气、节日、宜忌。
class AlmanacBanner extends StatelessWidget {
  const AlmanacBanner({super.key});

  @override
  Widget build(BuildContext context) {
    AlmanacInfo? info;
    try {
      info = getAlmanac();
    } catch (_) {
      return const SizedBox.shrink();
    }

    final line1 = [
      info.lunarText,
      if (info.jieqi.isNotEmpty) info.jieqi,
    ].join(' · ');
    final festival = info.festivals.isNotEmpty
        ? '节日：${info.festivals.join('、')}'
        : (info.jieqi.isEmpty && info.jieqiHint.isNotEmpty
            ? info.jieqiHint
            : '');

    final muted = Theme.of(context).textTheme.bodySmall?.color ??
        const Color(0xFF6B6B6B);

    TextStyle lineStyle({bool title = false}) => TextStyle(
          fontSize: title ? 14 : 12,
          height: 1.45,
          fontWeight: title ? FontWeight.w600 : FontWeight.w400,
          color: title ? const Color(0xFF1A1A1A) : muted,
        );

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
        ),
      ),
    );
  }
}
