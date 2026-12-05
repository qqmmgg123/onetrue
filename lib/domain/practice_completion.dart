import 'dart:convert';

/// 重复践行「办结这一次」的历史记录（存在 notes.completed_occurrences）。
class PracticeOccurrenceCompletion {
  const PracticeOccurrenceCompletion({
    required this.occurrenceAt,
    required this.completedAt,
  });

  final DateTime occurrenceAt;
  final DateTime completedAt;

  Map<String, dynamic> toJson() => {
        'occurrence_at': occurrenceAt.toUtc().toIso8601String(),
        'completed_at': completedAt.toUtc().toIso8601String(),
      };

  static PracticeOccurrenceCompletion? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final oa = DateTime.tryParse('${raw['occurrence_at'] ?? ''}');
    final ca = DateTime.tryParse('${raw['completed_at'] ?? ''}');
    if (oa == null || ca == null) return null;
    return PracticeOccurrenceCompletion(
      occurrenceAt: oa.toUtc(),
      completedAt: ca.toUtc(),
    );
  }
}

DateTime _occKey(DateTime t) {
  final l = t.isUtc ? t.toLocal() : t;
  return DateTime(l.year, l.month, l.day, l.hour, l.minute);
}

bool samePracticeOccurrence(DateTime a, DateTime b) =>
    _occKey(a) == _occKey(b);

List<PracticeOccurrenceCompletion> parseCompletedOccurrences(Object? raw) {
  if (raw == null) return const [];
  dynamic decoded = raw;
  if (raw is String) {
    final s = raw.trim();
    if (s.isEmpty) return const [];
    try {
      decoded = jsonDecode(s);
    } catch (_) {
      return const [];
    }
  }
  if (decoded is! List) return const [];
  final out = <PracticeOccurrenceCompletion>[];
  for (final e in decoded) {
    final c = PracticeOccurrenceCompletion.fromJson(e);
    if (c != null) out.add(c);
  }
  return out;
}

String encodeCompletedOccurrences(List<PracticeOccurrenceCompletion> list) {
  return jsonEncode(list.map((e) => e.toJson()).toList());
}

List<PracticeOccurrenceCompletion> appendPracticeCompletion(
  List<PracticeOccurrenceCompletion> current, {
  required DateTime occurrenceAt,
  DateTime? completedAt,
}) {
  final doneAt = (completedAt ?? DateTime.now()).toUtc();
  final at = occurrenceAt.toUtc();
  final next = current
      .where((e) => !samePracticeOccurrence(e.occurrenceAt, at))
      .toList();
  next.add(PracticeOccurrenceCompletion(
    occurrenceAt: at,
    completedAt: doneAt,
  ));
  next.sort((a, b) => b.completedAt.compareTo(a.completedAt));
  return next;
}

List<PracticeOccurrenceCompletion> removePracticeCompletion(
  List<PracticeOccurrenceCompletion> current,
  DateTime occurrenceAt,
) {
  return current
      .where((e) => !samePracticeOccurrence(e.occurrenceAt, occurrenceAt))
      .toList();
}
