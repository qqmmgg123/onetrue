import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import 'image_prepare.dart';
import 'qiniu_uploader.dart';

String _guessContentType(String? name, Uint8List bytes) {
  final n = (name ?? '').toLowerCase();
  if (n.endsWith('.png')) return 'image/png';
  if (n.endsWith('.webp')) return 'image/webp';
  if (n.endsWith('.gif')) return 'image/gif';
  if (n.endsWith('.jpg') || n.endsWith('.jpeg')) return 'image/jpeg';
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'image/png';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'image/jpeg';
  }
  return 'image/jpeg';
}

String _extForContentType(String contentType) {
  switch (contentType) {
    case 'image/png':
      return 'png';
    case 'image/webp':
      return 'webp';
    case 'image/gif':
      return 'gif';
    default:
      return 'jpg';
  }
}

/// 仅选本地封面字节（不上传），供预览；过大则抛错。
Future<Uint8List?> pickLocalCoverBytes() async {
  final picker = ImagePicker();
  final x = await picker.pickImage(source: ImageSource.gallery);
  if (x == null) return null;
  final raw = await x.readAsBytes();
  assertPickSize(raw, maxBytes: kCoverPickMaxBytes, label: '封面');
  return raw;
}

/// 上传封面原图（不压缩、不另传缩略图；列表用七牛 imageView）。
Future<String> uploadCoverBytes({
  required String userId,
  required Uint8List rawBytes,
  String? filename,
}) async {
  final uid = userId.trim();
  if (uid.isEmpty) throw StateError('请先登录');
  assertPickSize(rawBytes, maxBytes: kCoverPickMaxBytes, label: '封面');
  final uploader = QiniuUploader();
  if (!uploader.configured) {
    throw StateError('未配置七牛，无法上传图片');
  }
  final ts = DateTime.now().millisecondsSinceEpoch;
  final contentType = _guessContentType(filename, rawBytes);
  final ext = _extForContentType(contentType);
  final url = await uploader.putBytes(
    bytes: rawBytes,
    objectKey: 'covers/$uid/$ts.$ext',
    contentType: contentType,
    filename: filename ?? 'cover.$ext',
  );
  final sep = url.contains('?') ? '&' : '?';
  return '$url${sep}v=$ts';
}

/// 正文插图：先选图（系统侧限制边长，避免超大原图），再上传。
/// 返回 null 表示用户取消。
Future<Uint8List?> pickNoteImageBytes() async {
  final picker = ImagePicker();
  // maxWidth/maxHeight 由系统处理，比端上再编解码快，且能过体积上限。
  final x = await picker.pickImage(
    source: ImageSource.gallery,
    maxWidth: 2048,
    maxHeight: 2048,
    imageQuality: 90,
  );
  if (x == null) return null;
  final raw = await x.readAsBytes();
  assertPickSize(raw, maxBytes: kNoteImagePickMaxBytes, label: '图片');
  return raw;
}

/// 上传正文插图字节（调用方先 [pickNoteImageBytes]）。
Future<String> uploadNoteImageBytes({
  required String userId,
  required String folder,
  required Uint8List rawBytes,
  String? filename,
}) async {
  final uid = userId.trim();
  if (uid.isEmpty) throw StateError('请先登录');
  assertPickSize(rawBytes, maxBytes: kNoteImagePickMaxBytes, label: '图片');
  final uploader = QiniuUploader();
  if (!uploader.configured) {
    throw StateError('未配置七牛，无法上传图片');
  }
  final ts = DateTime.now().millisecondsSinceEpoch;
  final contentType = _guessContentType(filename, rawBytes);
  final ext = _extForContentType(contentType);
  final url = await uploader.putBytes(
    bytes: rawBytes,
    objectKey: '$folder/$uid/$ts.$ext',
    contentType: contentType,
    filename: filename ?? 'image.$ext',
  );
  final sep = url.contains('?') ? '&' : '?';
  return '$url${sep}v=$ts';
}

/// 选图并上传正文插图（兼容旧调用）。
Future<String?> pickAndUploadNoteImage({
  required String userId,
  required String folder,
}) async {
  final raw = await pickNoteImageBytes();
  if (raw == null) return null;
  return uploadNoteImageBytes(
    userId: userId,
    folder: folder,
    rawBytes: raw,
  );
}
