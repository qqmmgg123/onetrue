import 'package:flutter/foundation.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

/// Shorebird 热更新封装（Dart 层补丁；原生变更仍走 APK 整包更新）。
///
/// 默认 `shorebird.yaml` 里 `auto_update` 为 true：启动后后台静默下载补丁，
/// 下次冷启动生效。本类用于设置页展示状态与手动检查。
class ShorebirdUpdate {
  ShorebirdUpdate._();
  static final ShorebirdUpdate instance = ShorebirdUpdate._();

  final ShorebirdCodePush _cp = ShorebirdCodePush();

  bool get isAvailable {
    try {
      return _cp.isShorebirdAvailable();
    } catch (_) {
      return false;
    }
  }

  Future<int?> currentPatchNumber() async {
    if (!isAvailable) return null;
    try {
      return await _cp.currentPatchNumber();
    } catch (e) {
      debugPrint('shorebird currentPatch: $e');
      return null;
    }
  }

  Future<int?> nextPatchNumber() async {
    if (!isAvailable) return null;
    try {
      return await _cp.nextPatchNumber();
    } catch (e) {
      debugPrint('shorebird nextPatch: $e');
      return null;
    }
  }

  /// 手动检查并下载补丁。返回给人看的短文案。
  Future<String> checkAndDownload() async {
    if (!isAvailable) {
      return '当前安装包未包含 Shorebird（需用 shorebird release 打的包）';
    }
    try {
      final ready = await _cp.isNewPatchReadyToInstall();
      if (ready) {
        final n = await _cp.nextPatchNumber();
        return n == null
            ? '补丁已就绪，请完全退出 App 后重开'
            : '补丁 #$n 已就绪，请完全退出 App 后重开';
      }
      final available = await _cp.isNewPatchAvailableForDownload();
      if (!available) {
        final cur = await _cp.currentPatchNumber();
        return cur == null
            ? '热更新已是最新（基线包）'
            : '热更新已是最新（补丁 #$cur）';
      }
      await _cp.downloadUpdateIfAvailable();
      final next = await _cp.nextPatchNumber();
      return next == null
          ? '已下载热更新补丁，请完全退出 App 后重开'
          : '已下载补丁 #$next，请完全退出 App 后重开';
    } catch (e) {
      return '热更新检查失败：$e';
    }
  }

  Future<String> statusSubtitle() async {
    if (!isAvailable) {
      return '未启用（开发版或非 Shorebird 包）';
    }
    try {
      final cur = await _cp.currentPatchNumber();
      final ready = await _cp.isNewPatchReadyToInstall();
      final next = await _cp.nextPatchNumber();
      if (ready && next != null && next != cur) {
        return '补丁 #$next 待重启生效（当前 #${cur ?? 0}）';
      }
      if (cur != null) return '当前补丁 #$cur';
      return '基线包（尚无补丁）';
    } catch (_) {
      return '状态未知';
    }
  }
}
