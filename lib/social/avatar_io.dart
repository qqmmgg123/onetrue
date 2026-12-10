import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../media/image_prepare.dart';
import '../media/qiniu_uploader.dart';

/// 选图 → 裁剪为正方形 → 上传单张原图（列表缩略图用七牛 imageView）。
Future<String?> pickCropUploadAvatar({
  required BuildContext context,
  required String userId,
}) async {
  final picker = ImagePicker();
  final x = await picker.pickImage(source: ImageSource.gallery);
  if (x == null) return null;
  final bytes = await x.readAsBytes();
  assertPickSize(bytes, maxBytes: kAvatarPickMaxBytes, label: '头像');
  if (!context.mounted) return null;

  final cropped = await Navigator.of(context).push<Uint8List>(
    MaterialPageRoute(
      builder: (_) => AvatarCropPage(imageBytes: bytes),
      fullscreenDialog: true,
    ),
  );
  if (cropped == null || cropped.isEmpty) return null;
  assertPickSize(cropped, maxBytes: kAvatarPickMaxBytes, label: '头像');

  final ts = DateTime.now().millisecondsSinceEpoch;
  final key = 'avatars/$userId/$ts.jpg';
  final uploader = QiniuUploader();
  final url = await uploader.putBytes(
    bytes: cropped,
    objectKey: key,
    contentType: 'image/jpeg',
    filename: 'avatar.jpg',
  );
  final sep = url.contains('?') ? '&' : '?';
  return '$url${sep}v=$ts';
}

class AvatarCropPage extends StatefulWidget {
  const AvatarCropPage({super.key, required this.imageBytes});

  final Uint8List imageBytes;

  @override
  State<AvatarCropPage> createState() => _AvatarCropPageState();
}

class _AvatarCropPageState extends State<AvatarCropPage> {
  final _boundaryKey = GlobalKey();
  bool _busy = false;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      final boundary = _boundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('裁剪区域不可用');
      final shot = await boundary.toImage(pixelRatio: 2);
      final bd = await shot.toByteData(format: ui.ImageByteFormat.png);
      shot.dispose();
      if (bd == null) throw StateError('截取失败');
      final png = bd.buffer.asUint8List();
      final decoded = img.decodeImage(png);
      if (decoded == null) throw StateError('解码失败');
      final side =
          decoded.width < decoded.height ? decoded.width : decoded.height;
      final x = ((decoded.width - side) / 2).round();
      final y = ((decoded.height - side) / 2).round();
      var cropped = img.copyCrop(
        decoded,
        x: x,
        y: y,
        width: side,
        height: side,
      );
      // 导出固定边长，便于展示；非体积压缩阶梯
      const exportSize = 512;
      if (cropped.width != exportSize) {
        cropped = img.copyResize(
          cropped,
          width: exportSize,
          height: exportSize,
          interpolation: img.Interpolation.linear,
        );
      }
      final out = Uint8List.fromList(img.encodeJpg(cropped, quality: 88));
      if (!mounted) return;
      Navigator.pop(context, out);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('裁剪失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('裁剪头像'),
        actions: [
          TextButton(
            onPressed: _busy ? null : _confirm,
            child: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('完成', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  key: _boundaryKey,
                  child: InteractiveViewer(
                    minScale: 1,
                    maxScale: 4,
                    child: Center(
                      child: Image.memory(
                        widget.imageBytes,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: CustomPaint(
                    painter: _CropMaskPainter(),
                    child: const SizedBox.expand(),
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Text(
              '双指缩放、拖动。列表小图由七牛自动缩放。',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _CropMaskPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide * 0.78;
    final crop = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: side,
      height: side,
    );
    final overlay = Path()..addRect(Offset.zero & size);
    final hole = Path()..addRRect(RRect.fromRectXY(crop, 8, 8));
    canvas.drawPath(
      Path.combine(PathOperation.difference, overlay, hole),
      Paint()..color = Colors.black54,
    );
    canvas.drawRRect(
      RRect.fromRectXY(crop, 8, 8),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
