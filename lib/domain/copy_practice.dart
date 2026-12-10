final _hanRe = RegExp(r'[\u3400-\u9fff\uf900-\ufaff]');

List<String> _chars(String s) =>
    <String>[for (final r in s.runes) String.fromCharCode(r)];

bool isCopyHanChar(String ch) {
  if (ch.isEmpty) return false;
  return _hanRe.hasMatch(_chars(ch).first);
}

/// 正文 → 抄写单元（句读优先，过长再切）。
List<String> splitCopyUnits(String plain, {int maxLen = 24}) {
  final text = plain
      .replaceAll('\r\n', '\n')
      .replaceAll('\u00a0', ' ')
      .trim();
  if (text.isEmpty) return const [];

  final chunks = <String>[];
  final parts = text.split(RegExp(r'(?<=[。！？；!?\n])'));
  for (final raw in parts) {
    final s = raw.replaceAll(RegExp(r'^\n+|\n+$'), '').trim();
    if (s.isEmpty) continue;
    if (s.length <= maxLen) {
      chunks.add(s);
      continue;
    }
    final buf = StringBuffer();
    for (final ch in _chars(s)) {
      buf.write(ch);
      final cur = buf.toString();
      if (cur.length >= maxLen && RegExp(r'[，、,；;：:\s]').hasMatch(ch)) {
        chunks.add(cur.trim());
        buf.clear();
      } else if (cur.length >= maxLen + 8) {
        chunks.add(cur.trim());
        buf.clear();
      }
    }
    final rest = buf.toString().trim();
    if (rest.isNotEmpty) chunks.add(rest);
  }
  return chunks.where((e) => e.isNotEmpty).toList();
}

enum CopyCharStatus { ok, bad, pending, skip }

class CopyCompareResult {
  const CopyCompareResult({
    required this.status,
    required this.done,
    required this.extra,
  });

  final List<CopyCharStatus> status;
  final bool done;
  final bool extra;
}

CopyCompareResult compareCopyInput(String target, String input) {
  final tChars = _chars(target);
  final typedChars = _chars(input);
  final status = <CopyCharStatus>[];
  var j = 0;

  for (var i = 0; i < tChars.length; i++) {
    final ch = tChars[i];
    if (RegExp(r'\s').hasMatch(ch)) {
      status.add(CopyCharStatus.skip);
      continue;
    }
    while (j < typedChars.length && RegExp(r'\s').hasMatch(typedChars[j])) {
      j++;
    }
    if (j >= typedChars.length) {
      status.add(CopyCharStatus.pending);
      continue;
    }
    status.add(
      typedChars[j] == ch ? CopyCharStatus.ok : CopyCharStatus.bad,
    );
    j++;
  }
  while (j < typedChars.length && RegExp(r'\s').hasMatch(typedChars[j])) {
    j++;
  }
  final extra = j < typedChars.length;
  final done = !extra &&
      status.every(
        (s) => s == CopyCharStatus.ok || s == CopyCharStatus.skip,
      );
  return CopyCompareResult(status: status, done: done, extra: extra);
}

int nextHanIndex(String target, String input) {
  final r = compareCopyInput(target, input);
  final tChars = _chars(target);
  for (var i = 0; i < tChars.length; i++) {
    if ((r.status[i] == CopyCharStatus.pending ||
            r.status[i] == CopyCharStatus.bad) &&
        isCopyHanChar(tChars[i])) {
      return i;
    }
  }
  for (var i = 0; i < tChars.length; i++) {
    if (isCopyHanChar(tChars[i])) return i;
  }
  return -1;
}

List<String> copyTargetChars(String target) => _chars(target);
