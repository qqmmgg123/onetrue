import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';

/// 把库里存的 body 解析成 Quill Document（兼容旧纯文本）。
Document documentFromBody(String body, {String format = kStoredQuill}) {
  final trimmed = body.trim();
  if (trimmed.isEmpty) return Document();
  if (format == kStoredQuill || trimmed.startsWith('[')) {
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is List) return Document.fromJson(decoded);
    } catch (_) {}
  }
  return Document.fromJson([
    {'insert': body.endsWith('\n') ? body : '$body\n'},
  ]);
}

String bodyToStorage(QuillController controller) {
  return jsonEncode(controller.document.toDelta().toJson());
}

String bodyPlain(QuillController controller) {
  return controller.document.toPlainText().trimRight();
}

/// 展示用：把存库 body（Quill JSON 或纯文本）转成可读纯文本。
String plainTextFromStoredBody(String body, {String format = kStoredQuill}) {
  return documentFromBody(body, format: format).toPlainText().trimRight();
}

const kStoredQuill = 'quill';

/// App 正文行高对齐 Web（编辑 ~1.7，阅读 ~1.75）。
DefaultStyles noteQuillStyles({bool reading = false}) {
  final fontSize = reading ? 17.0 : 16.0;
  final height = reading ? 1.75 : 1.7;
  final base = TextStyle(
    fontSize: fontSize,
    height: height,
    fontWeight: FontWeight.w400,
    color: const Color(0xFF222222),
    decoration: TextDecoration.none,
  );
  const blockPad = VerticalSpacing(8, 8);
  final h1 = base.copyWith(
    fontSize: reading ? 26.0 : 24.0,
    fontWeight: FontWeight.w700,
    height: 1.35,
  );
  final h2 = base.copyWith(
    fontSize: reading ? 22.0 : 20.0,
    fontWeight: FontWeight.w700,
    height: 1.4,
  );
  final h3 = base.copyWith(
    fontSize: reading ? 19.0 : 18.0,
    fontWeight: FontWeight.w600,
    height: 1.45,
  );
  return DefaultStyles(
    h1: DefaultTextBlockStyle(
      h1,
      const VerticalSpacing(14, 8),
      const VerticalSpacing(0, 0),
      null,
    ),
    h2: DefaultTextBlockStyle(
      h2,
      const VerticalSpacing(12, 6),
      const VerticalSpacing(0, 0),
      null,
    ),
    h3: DefaultTextBlockStyle(
      h3,
      const VerticalSpacing(10, 6),
      const VerticalSpacing(0, 0),
      null,
    ),
    paragraph: DefaultTextBlockStyle(
      base,
      blockPad,
      const VerticalSpacing(0, 0),
      null,
    ),
    lineHeightNormal: DefaultTextBlockStyle(
      base.copyWith(height: height),
      blockPad,
      const VerticalSpacing(0, 0),
      null,
    ),
    lineHeightTight: DefaultTextBlockStyle(
      base.copyWith(height: 1.45),
      blockPad,
      const VerticalSpacing(0, 0),
      null,
    ),
    lineHeightOneAndHalf: DefaultTextBlockStyle(
      base.copyWith(height: 1.7),
      blockPad,
      const VerticalSpacing(0, 0),
      null,
    ),
    lineHeightDouble: DefaultTextBlockStyle(
      base.copyWith(height: 2.0),
      blockPad,
      const VerticalSpacing(0, 0),
      null,
    ),
    placeHolder: DefaultTextBlockStyle(
      base.copyWith(color: const Color(0xFFAAAAAA)),
      const VerticalSpacing(0, 0),
      const VerticalSpacing(0, 0),
      null,
    ),
    lists: DefaultListBlockStyle(
      base,
      blockPad,
      const VerticalSpacing(0, 6),
      null,
      null,
    ),
  );
}

void replaceDocument(QuillController controller, Document doc) {
  controller.document = doc;
  controller.updateSelection(
    const TextSelection.collapsed(offset: 0),
    ChangeSource.local,
  );
}

void replaceWithPlain(QuillController controller, String plain) {
  final text = plain.endsWith('\n') ? plain : '$plain\n';
  replaceDocument(
    controller,
    Document.fromJson([
      {'insert': text},
    ]),
  );
}

/// 在现有正文末尾追加纯文本（不覆盖原文）。
void appendWithPlain(QuillController controller, String plain) {
  final add = plain.replaceAll(RegExp(r'\n+$'), '').trim();
  if (add.isEmpty) return;
  final cur = bodyPlain(controller).trimRight();
  final next = cur.isEmpty ? add : '$cur\n$add';
  replaceWithPlain(controller, next);
}

void replaceWithDeltaJson(QuillController controller, List<dynamic> delta) {
  replaceDocument(controller, Document.fromJson(delta));
}

/// 套用格式：块级（标题/列表/对齐）只作用当前行或选中行；
/// 行内（粗体等）无选区时才扩到整篇（给 AI 用）。
void applyDraftFormat(QuillController controller, Map<String, dynamic> ops) {
  final wantsInline = ops['bold'] == true ||
      (ops['size'] != null && '${ops['size']}'.trim().isNotEmpty);
  final wantsBlock = ops.containsKey('header') ||
      ops.containsKey('list') ||
      ops.containsKey('align');

  final sel = controller.selection;
  final hasSel = sel.isValid && !sel.isCollapsed;
  if (!hasSel && wantsInline && !wantsBlock) {
    final len = controller.document.length;
    if (len > 1) {
      controller.updateSelection(
        TextSelection(baseOffset: 0, extentOffset: len - 1),
        ChangeSource.local,
      );
    }
  }

  if (ops['bold'] == true) {
    controller.formatSelection(Attribute.bold);
  }
  final header = ops['header'];
  if (header is int) {
    controller.formatSelection(HeaderAttribute(level: header));
  } else if (header == null && ops.containsKey('header')) {
    controller.formatSelection(Attribute.clone(Attribute.header, null));
  }
  final list = ops['list']?.toString();
  if (list == 'ordered') {
    controller.formatSelection(Attribute.ol);
  } else if (list == 'bullet') {
    controller.formatSelection(Attribute.ul);
  } else if (list == 'none') {
    controller.formatSelection(Attribute.clone(Attribute.list, null));
  }
  final align = ops['align']?.toString();
  if (align == 'left') {
    controller.formatSelection(Attribute.leftAlignment);
  } else if (align == 'center') {
    controller.formatSelection(Attribute.centerAlignment);
  } else if (align == 'right') {
    controller.formatSelection(Attribute.rightAlignment);
  } else if (align == 'justify') {
    controller.formatSelection(Attribute.justifyAlignment);
  }
  // 字号工具已下线；保留解析以免旧 AI 指令报错，但不再扩选整篇
  final size = ops['size']?.toString();
  if (size != null && size.isNotEmpty && hasSel) {
    controller.formatSelection(SizeAttribute(size));
  }
}
