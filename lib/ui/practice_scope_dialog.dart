import 'package:flutter/material.dart';

import '../domain/recur_exceptions.dart';

/// Google 风格：此活动 / 此活动及后续 / 所有活动。
Future<PracticeEditScope?> showPracticeScopeDialog(
  BuildContext context, {
  required String title,
  required String actionLabel,
}) {
  return showDialog<PracticeEditScope>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(title),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, PracticeEditScope.thisOnly),
          child: const ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('此活动'),
            subtitle: Text('只影响这一次'),
          ),
        ),
        SimpleDialogOption(
          onPressed: () =>
              Navigator.pop(ctx, PracticeEditScope.thisAndFollowing),
          child: const ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('此活动及后续活动'),
            subtitle: Text('从这一次起向后'),
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, PracticeEditScope.all),
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('$actionLabel所有活动'),
            subtitle: const Text('整个重复系列'),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
        ),
      ],
    ),
  );
}
