import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../domain/copy_practice.dart';

/// 从 hanzi-writer-data CDN 拉笔画，逐笔播放（对照用，非手写板）。
class HanziStrokeView extends StatefulWidget {
  const HanziStrokeView({
    super.key,
    required this.char,
    this.size = 132,
  });

  final String char;
  final double size;

  @override
  State<HanziStrokeView> createState() => _HanziStrokeViewState();
}

class _HanziStrokeViewState extends State<HanziStrokeView>
    with SingleTickerProviderStateMixin {
  List<Path> _strokes = const [];
  Object? _error;
  int _visible = 0;
  bool _loading = false;
  int _playGen = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant HanziStrokeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.char != widget.char) {
      _load();
    }
  }

  /// 按字在线拉（约 1–5KB/字）。整库打进 APK 会到数十 MB，故不打包。
  static List<Uri> _strokeUris(String ch) {
    final enc = Uri.encodeComponent(ch);
    return [
      Uri.parse(
        'https://cdn.jsdelivr.net/npm/hanzi-writer-data@2.0.1/$enc.json',
      ),
      Uri.parse(
        'https://fastly.jsdelivr.net/npm/hanzi-writer-data@2.0.1/$enc.json',
      ),
      Uri.parse(
        'https://unpkg.com/hanzi-writer-data@2.0.1/$enc.json',
      ),
    ];
  }

  Future<void> _load() async {
    final ch = widget.char.trim();
    if (ch.isEmpty || !isCopyHanChar(ch)) {
      setState(() {
        _strokes = const [];
        _error = null;
        _visible = 0;
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _strokes = const [];
      _visible = 0;
    });
    try {
      http.Response? res;
      Object? lastErr;
      for (final uri in _strokeUris(ch)) {
        try {
          final r = await http.get(uri).timeout(const Duration(seconds: 12));
          if (r.statusCode == 200 && r.bodyBytes.isNotEmpty) {
            res = r;
            break;
          }
          lastErr = 'HTTP ${r.statusCode}';
        } catch (e) {
          lastErr = e;
        }
      }
      if (!mounted) return;
      if (res == null) {
        setState(() {
          _loading = false;
          _error = '笔画加载失败，请检查网络后重试';
        });
        return;
      }
      final map = jsonDecode(utf8.decode(res.bodyBytes));
      final raw = map is Map ? map['strokes'] : null;
      final list = <Path>[];
      if (raw is List) {
        for (final s in raw) {
          final p = _parseSvgPath('$s');
          if (p != null) list.add(p);
        }
      }
      if (list.isEmpty) {
        setState(() {
          _loading = false;
          _error = lastErr == null ? '暂无此字笔画' : '笔画数据无法解析';
        });
        return;
      }
      setState(() {
        _strokes = list;
        _loading = false;
        _visible = 0;
      });
      _play();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '笔画加载失败，请检查网络后重试';
      });
    }
  }

  Future<void> _play() async {
    if (_strokes.isEmpty) return;
    final gen = ++_playGen;
    setState(() => _visible = 0);
    for (var i = 1; i <= _strokes.length; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 320));
      if (!mounted || gen != _playGen) return;
      setState(() => _visible = i);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ch = widget.char.trim();
    final size = widget.size;
    if (ch.isEmpty || !isCopyHanChar(ch)) {
      return SizedBox(
        width: size,
        height: size + 36,
        child: Center(
          child: Text(
            '标点无需笔画',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFFEBEBEB)),
            borderRadius: BorderRadius.circular(8),
            color: Colors.white,
          ),
          child: _loading
              ? const Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          '$_error',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    )
                  : CustomPaint(
                      size: Size(size, size),
                      painter: _HanziPainter(
                        strokes: _strokes,
                        visibleCount: _visible,
                      ),
                    ),
        ),
        IconButton(
          tooltip: _strokes.isEmpty ? '重新加载' : '重播笔画',
          visualDensity: VisualDensity.compact,
          onPressed: _loading
              ? null
              : () {
                  if (_strokes.isEmpty) {
                    _load();
                  } else {
                    _play();
                  }
                },
          icon: Icon(
            _strokes.isEmpty ? Icons.refresh : Icons.replay,
            size: 20,
          ),
        ),
      ],
    );
  }
}

class _HanziPainter extends CustomPainter {
  _HanziPainter({required this.strokes, required this.visibleCount});

  final List<Path> strokes;
  final int visibleCount;

  @override
  void paint(Canvas canvas, Size size) {
    // Make Me a Hanzi / hanzi-writer-data：原点在左下，Y 向上；
    // Flutter 画布 Y 向下，需翻转，否则字是倒的。
    const src = 1024.0;
    final pad = size.width * 0.08;
    final s = (size.width - pad * 2) / src;
    canvas.save();
    canvas.translate(pad, pad + (size.height - pad * 2));
    canvas.scale(s, -s);

    final outline = Paint()
      ..color = const Color(0xFFDDDDDD)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 48
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final ink = Paint()
      ..color = const Color(0xFF222222)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 48
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (final p in strokes) {
      canvas.drawPath(p, outline);
    }
    for (var i = 0; i < visibleCount && i < strokes.length; i++) {
      canvas.drawPath(strokes[i], ink);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HanziPainter oldDelegate) {
    return oldDelegate.visibleCount != visibleCount ||
        oldDelegate.strokes != strokes;
  }
}

/// 极简 SVG path → Path（覆盖 hanzi-writer-data 常用 M/L/Q/C/Z）。
Path? _parseSvgPath(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;
  final path = Path();
  final re = RegExp(r'([MLQCZmlqcz])|(-?\d*\.?\d+(?:e[-+]?\d+)?)');
  final tokens = <String>[];
  for (final m in re.allMatches(s)) {
    final t = m.group(0);
    if (t != null && t.isNotEmpty) tokens.add(t);
  }
  var i = 0;
  var cmd = '';
  double cx = 0, cy = 0;
  double cpx() => double.tryParse(tokens[i++]) ?? 0;
  try {
    while (i < tokens.length) {
      final t = tokens[i];
      if (RegExp(r'^[MLQCZmlqcz]$').hasMatch(t)) {
        cmd = t;
        i++;
      }
      if (cmd == 'M' || cmd == 'm') {
        final x = cpx();
        final y = cpx();
        if (cmd == 'm') {
          cx += x;
          cy += y;
        } else {
          cx = x;
          cy = y;
        }
        path.moveTo(cx, cy);
        cmd = cmd == 'm' ? 'l' : 'L';
      } else if (cmd == 'L' || cmd == 'l') {
        final x = cpx();
        final y = cpx();
        if (cmd == 'l') {
          cx += x;
          cy += y;
        } else {
          cx = x;
          cy = y;
        }
        path.lineTo(cx, cy);
      } else if (cmd == 'Q' || cmd == 'q') {
        final x1 = cpx();
        final y1 = cpx();
        final x = cpx();
        final y = cpx();
        if (cmd == 'q') {
          path.relativeQuadraticBezierTo(x1, y1, x, y);
          cx += x;
          cy += y;
        } else {
          path.quadraticBezierTo(x1, y1, x, y);
          cx = x;
          cy = y;
        }
      } else if (cmd == 'C' || cmd == 'c') {
        final x1 = cpx();
        final y1 = cpx();
        final x2 = cpx();
        final y2 = cpx();
        final x = cpx();
        final y = cpx();
        if (cmd == 'c') {
          path.relativeCubicTo(x1, y1, x2, y2, x, y);
          cx += x;
          cy += y;
        } else {
          path.cubicTo(x1, y1, x2, y2, x, y);
          cx = x;
          cy = y;
        }
      } else if (cmd == 'Z' || cmd == 'z') {
        path.close();
      } else {
        break;
      }
    }
  } catch (_) {
    return null;
  }
  return path;
}
