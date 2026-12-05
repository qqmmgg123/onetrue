import 'package:flutter/material.dart';

import 'widgets/user_avatar.dart';

/// 头像全图预览；[onChangeAvatar] 非空时显示「更换头像」。
Future<void> showAvatarPreview(
  BuildContext context, {
  required String nickname,
  String? avatarUrl,
  Future<void> Function()? onChangeAvatar,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (ctx) {
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            UserAvatar(
              url: avatarUrl,
              nickname: nickname,
              radius: 96,
            ),
            const SizedBox(height: 16),
            Text(
              nickname.trim().isEmpty ? '用户' : nickname.trim(),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 20),
            if (onChangeAvatar != null)
              FilledButton(
                onPressed: () async {
                  Navigator.of(ctx).pop();
                  await onChangeAvatar();
                },
                child: const Text('更换头像'),
              ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text(
                '关闭',
                style: TextStyle(color: Colors.white70),
              ),
            ),
          ],
        ),
      );
    },
  );
}
