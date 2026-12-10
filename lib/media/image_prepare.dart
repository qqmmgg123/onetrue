import 'dart:typed_data';

/// 选图体积上限：超限直接拒绝（不在端上压缩，省时；缩略图交给七牛 imageView）。
/// 与常见平台一致：封面约 5MB，头像约 2MB。
const kCoverPickMaxBytes = 5 * 1024 * 1024;
const kAvatarPickMaxBytes = 2 * 1024 * 1024;
/// 正文插图：选图时系统已限边长，此处作兜底。
const kNoteImagePickMaxBytes = 8 * 1024 * 1024;

void assertPickSize(
  Uint8List raw, {
  required int maxBytes,
  String label = '图片',
}) {
  if (raw.lengthInBytes > maxBytes) {
    final mb = (maxBytes / (1024 * 1024));
    final shown = mb == mb.roundToDouble()
        ? mb.toStringAsFixed(0)
        : mb.toStringAsFixed(1);
    throw StateError('$label过大，请选择不超过 ${shown}MB 的图片');
  }
}
