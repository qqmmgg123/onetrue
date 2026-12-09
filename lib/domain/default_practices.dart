import 'dart:convert';

import 'note_recur.dart';

/// 来源标记前缀，写入 notes.source_note_uuids，形如 `default:ziwu-zi`。
const kDefaultPracticeSourcePrefix = 'default:';

String defaultPracticeSourceKey(String id) =>
    '$kDefaultPracticeSourcePrefix${id.trim()}';

bool isDefaultPracticeSourceKey(String raw) =>
    raw.trim().startsWith(kDefaultPracticeSourcePrefix);

String? defaultPracticeIdFromSourceKey(String raw) {
  final s = raw.trim();
  if (!s.startsWith(kDefaultPracticeSourcePrefix)) return null;
  final id = s.substring(kDefaultPracticeSourcePrefix.length).trim();
  return id.isEmpty ? null : id;
}

/// 可同步字段表：以后加 coverUrl 等只需扩此列表 + 目录 fields。
const kDefaultPracticeSyncFields = <String>[
  'title',
  'body',
  'hour',
  'minute',
];

/// 默认践行目录项：稳定 id + 字段袋。
///
/// 维护说明：与 share-web/lib/default-practices.js 保持一致。
/// 加封面等：产品支持后把键加入 [kDefaultPracticeSyncFields] 与各条 fields。
class DefaultPracticeSlot {
  const DefaultPracticeSlot({
    required this.id,
    required this.fields,
  });

  final String id;
  final Map<String, dynamic> fields;

  String get title => '${fields['title'] ?? ''}'.trim();
  String get body => '${fields['body'] ?? ''}';
  int get hour {
    final v = fields['hour'];
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? 0;
  }

  int get minute {
    final v = fields['minute'];
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? 0;
  }

  /// 当前目录中参与同步的字段快照。
  Map<String, dynamic> syncSnapshot() {
    final out = <String, dynamic>{};
    for (final k in kDefaultPracticeSyncFields) {
      if (!fields.containsKey(k)) continue;
      out[k] = fields[k];
    }
    return out;
  }
}

const kDefaultPracticeSlots = <DefaultPracticeSlot>[
  DefaultPracticeSlot(
    id: 'ziwu-yin',
    fields: {
      'title': '寅时打坐',
      'body': '寅时打坐有什么好处 寅时（凌晨3点至5点）打坐，是道家、中医等传统养生文化中备受推崇的修炼时段，被认为能带来多方面的益处，主要体现在以下几个方面： 1. 易于入静，提升修炼效果 寅时是一天中外界环境最为安静的时段，干扰最少。同时，此时人体也处于深度睡眠后的过渡阶段，杂念相对较少，心思更为简单，因此更容易进入打坐所需的“入静”状态，有助于提升专注力和冥想的质量。 2. 顺应天时，助养阳气 根据传统理论，寅时是天地间阳气开始升发、阴气逐渐消退的时刻，被称为“阳气初生”的时段。此时打坐有助于顺应自然界的阳气升发之势，培养和补充人体的阳气，为全天的活动奠定良好的能量基础。 3. 肺经当令，调理气血 从中医角度看，寅时是“肺经当令”之时，肺主呼吸，朝百脉，负责将气血输送到全身。此时打坐，通过调整呼吸（如采用腹式呼吸），有助于增强肺的功能，促进全身气血的循环和调畅，为全天的气血运行做好准备。 4. 助力脏腑修复，增强免疫力 寅时是人体处于深度休息状态的时候。此时打坐能进一步减少身体的消耗，让脾胃、肝肾等脏腑获得更多能量进行自我修复。现代研究也表明，规律的静坐有助于调节身体的代谢和免疫功能，增强身体的抵抗力。 5. 平衡身心，提升精神状态 寅时打坐有助于降低交感神经的兴奋性，缓解压力和焦虑情绪，使情绪更加平稳。许多坚持寅时打坐的人反馈，这样做完后头脑会变得异常清晰，精力更加充沛，有助于提升白天的工作效率和专注力。 注意事项： 保证充足睡眠：寅时打坐的前提是拥有充足且高质量的夜间睡眠。不应为了打坐而牺牲必要的睡眠时间，否则可能适得其反。 因人而异，循序渐进：初学者可以从较短的时间（如5-10分钟）开始，逐渐增加打坐的时长，贵在坚持。 环境舒适：选择安静、温暖、不受打扰的环境进行打坐，避免受风着凉。 总之，寅时打坐是一种顺应自然节律的养生方法，但需根据个人实际情况合理安排，以舒适、自然为原则，方能收获最佳效果。 希望大家好好打坐，把身体修养好。打坐就是入静。人能常清净，天地昔得归！打坐就是为了让自己心静，宇宙天地能量才能回到我们身体，修复我们的破损！让我们能健康长寿，这是修行的基础！',
      'hour': 3,
      'minute': 0,
    },
  ),
];

/// 从基准日该时辰起（默认今天）。
DateTime defaultPracticeStart(
  DefaultPracticeSlot slot, [
  DateTime? now,
]) {
  final n = (now ?? DateTime.now()).toLocal();
  return DateTime(n.year, n.month, n.day, slot.hour, slot.minute);
}

DateTime practiceScheduleWithClock({
  required DateTime base,
  required int hour,
  required int minute,
}) {
  final b = base.toLocal();
  return DateTime(b.year, b.month, b.day, hour, minute);
}

Map<String, dynamic> noteClockSnapshot(DateTime? scheduleAt) {
  final at = (scheduleAt ?? DateTime.now()).toLocal();
  return {'hour': at.hour, 'minute': at.minute};
}

bool sameDefaultPracticeField(dynamic a, dynamic b) {
  if (a == null && b == null) return true;
  if (a is num || b is num) {
    return (a is num ? a.toDouble() : double.tryParse('$a')) ==
        (b is num ? b.toDouble() : double.tryParse('$b'));
  }
  return '$a' == '$b';
}

/// 相对上次同步快照是否整条未手改（可安全跟随目录改/删）。
bool isDefaultPracticeUntouched({
  required String title,
  required String body,
  required DateTime? scheduleAt,
  required Map<String, dynamic>? snap,
}) {
  if (snap == null) return false;
  final clock = noteClockSnapshot(scheduleAt);
  for (final key in kDefaultPracticeSyncFields) {
    if (!snap.containsKey(key)) continue;
    final current = switch (key) {
      'title' => title.trim(),
      'body' => body,
      'hour' => clock['hour'],
      'minute' => clock['minute'],
      _ => null,
    };
    if (!sameDefaultPracticeField(current, snap[key])) return false;
  }
  return true;
}

/// 当前目录里所有稳定 id。
Set<String> defaultPracticeCatalogIds() =>
    {for (final s in kDefaultPracticeSlots) s.id};

/// 已从目录下线的旧默认 id（曾种过 default: 标记的可据此识别）。
const kRetiredDefaultPracticeIds = <String>{
  'ziwu-zi',
  'ziwu-mao',
  'ziwu-wu',
  'ziwu-you',
};

/// 已下线默认条的标题（早期无 default: 标记时只能靠标题认）。
const kRetiredDefaultPracticeTitles = <String>{
  '子时打坐',
  '卯时打坐',
  '午时打坐',
  '酉时打坐',
};

bool noteHasDefaultPracticeSourceTag(Iterable<String> sources) {
  for (final s in sources) {
    if (isDefaultPracticeSourceKey(s)) return true;
  }
  return false;
}

/// 解析 notes.default_catalog_snap（本地 TEXT / 远端 jsonb）。
Map<String, dynamic>? parseDefaultCatalogSnap(Object? raw) {
  if (raw == null) return null;
  if (raw is Map) {
    return Map<String, dynamic>.from(raw);
  }
  final s = '$raw'.trim();
  if (s.isEmpty || s == 'null') return null;
  try {
    final decoded = jsonDecode(s);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (_) {}
  return null;
}

String? encodeDefaultCatalogSnap(Map<String, dynamic>? snap) {
  if (snap == null) return null;
  return jsonEncode(snap);
}

bool sameDefaultCatalogSnap(
  Map<String, dynamic>? a,
  Map<String, dynamic>? b,
) {
  if (a == null && b == null) return true;
  if (a == null || b == null) return false;
  final keys = {...a.keys, ...b.keys};
  for (final k in keys) {
    if (!sameDefaultPracticeField(a[k], b[k])) return false;
  }
  return true;
}

const kDefaultPracticeRecurFreq = kRecurDaily;
