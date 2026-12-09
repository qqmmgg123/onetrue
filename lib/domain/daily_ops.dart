import 'almanac.dart';

/// 上海日历日 YYYY-MM-DD（与 Web daily-ops.js 对齐的近似实现）。
String shanghaiDayKey([DateTime? date]) {
  final n = (date ?? DateTime.now()).toUtc().add(const Duration(hours: 8));
  final y = n.year.toString().padLeft(4, '0');
  final m = n.month.toString().padLeft(2, '0');
  final d = n.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

Map<String, String> almanacPlaceholderMap(AlmanacInfo info, {String weather = ''}) {
  return {
    'lunar': info.lunarText,
    'jieqi': info.jieqi,
    'jieqiHint': info.jieqiHint,
    'festivals': info.festivals.join('、'),
    'yi': info.yi.join('、'),
    'ji': info.ji.join('、'),
    'weather': weather,
  };
}

/// 运营文案占位符替换；未知键替换为空。
String fillDailyOpsPlaceholders(
  String text,
  AlmanacInfo info, {
  String weather = '',
}) {
  final map = almanacPlaceholderMap(info, weather: weather);
  return text.replaceAllMapped(RegExp(r'\{\{\s*([a-zA-Z0-9_]+)\s*\}\}'), (m) {
    final key = m.group(1)?.trim() ?? '';
    return map[key] ?? '';
  });
}

String opsTextFromFields(Map<String, dynamic>? fields) {
  if (fields == null) return '';
  final v = fields['opsText'] ?? fields['ops_text'] ?? '';
  return '$v'.trim();
}
