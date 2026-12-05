import 'package:lunar/lunar.dart';

class AlmanacInfo {
  const AlmanacInfo({
    required this.lunarText,
    this.jieqi = '',
    this.jieqiHint = '',
    this.festivals = const [],
    this.yi = const [],
    this.ji = const [],
  });

  final String lunarText;
  final String jieqi;
  final String jieqiHint;
  final List<String> festivals;
  final List<String> yi;
  final List<String> ji;
}

List<String> _uniq(Iterable<dynamic> raw) {
  final out = <String>[];
  final seen = <String>{};
  for (final x in raw) {
    final s = '$x'.trim();
    if (s.isEmpty || s == '无' || seen.contains(s)) continue;
    seen.add(s);
    out.add(s);
  }
  return out;
}

AlmanacInfo getAlmanac([DateTime? date]) {
  final now = date ?? DateTime.now();
  final day = DateTime(now.year, now.month, now.day);
  final solar = Solar.fromYmd(day.year, day.month, day.day);
  final lunar = solar.getLunar();

  final leap = lunar.getMonth() < 0 ? '闰' : '';
  final lunarText =
      '农历$leap${lunar.getMonthInChinese()}月${lunar.getDayInChinese()}';

  final jieqiToday = lunar.getJieQi().trim();
  var jieqiHint = '';
  if (jieqiToday.isEmpty) {
    try {
      final next = lunar.getNextJieQi(true);
      final name = next.getName().trim();
      final ns = next.getSolar();
      final nextDay = DateTime(ns.getYear(), ns.getMonth(), ns.getDay());
      final n = nextDay.difference(day).inDays;
      if (name.isNotEmpty && n > 0) {
        jieqiHint = '距$name还有 $n 天';
      }
    } catch (_) {}
  }

  final festivals = _uniq([
    ...lunar.getFestivals(),
    ...lunar.getOtherFestivals(),
  ]);

  return AlmanacInfo(
    lunarText: lunarText,
    jieqi: jieqiToday,
    jieqiHint: jieqiHint,
    festivals: festivals,
    yi: _uniq(lunar.getDayYi()).take(5).toList(),
    ji: _uniq(lunar.getDayJi()).take(5).toList(),
  );
}
