import 'note_recur.dart';

/// 新用户默认每日打坐：子午卯酉，各一条重复践行。
class DefaultPracticeSlot {
  const DefaultPracticeSlot(this.title, this.hour, this.minute);

  final String title;
  final int hour;
  final int minute;
}

const kDefaultPracticeSlots = <DefaultPracticeSlot>[
  DefaultPracticeSlot('子时打坐', 23, 0),
  DefaultPracticeSlot('卯时打坐', 5, 0),
  DefaultPracticeSlot('午时打坐', 11, 0),
  DefaultPracticeSlot('酉时打坐', 17, 0),
];

/// 从今天该时辰起，每天重复。
DateTime defaultPracticeStart(DefaultPracticeSlot slot, [DateTime? now]) {
  final n = (now ?? DateTime.now()).toLocal();
  return DateTime(n.year, n.month, n.day, slot.hour, slot.minute);
}

/// 与创建笔记时写入的重复频率一致。
const kDefaultPracticeRecurFreq = kRecurDaily;
