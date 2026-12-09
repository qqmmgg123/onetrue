import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';

import 'note_quill.dart';
import 'quill_image_embed.dart';

/// 只读 Quill 预览（备忘卡片 / 详情共用）。
class MemoQuillPreview extends StatefulWidget {
  const MemoQuillPreview({
    super.key,
    required this.body,
    this.format = kStoredQuill,
    this.padding = EdgeInsets.zero,
    this.scrollable = false,
    this.showCursor = false,
    this.enableSelection = false,
  });

  final String body;
  final String format;
  final EdgeInsetsGeometry padding;
  final bool scrollable;
  final bool showCursor;
  final bool enableSelection;

  @override
  State<MemoQuillPreview> createState() => _MemoQuillPreviewState();
}

class _MemoQuillPreviewState extends State<MemoQuillPreview> {
  late QuillController _controller;
  late final FocusNode _focus;
  late final ScrollController _scroll;

  QuillController _buildController() {
    return QuillController(
      document: documentFromBody(widget.body, format: widget.format),
      selection: const TextSelection.collapsed(offset: 0),
      readOnly: true,
    );
  }

  @override
  void initState() {
    super.initState();
    _focus = FocusNode(canRequestFocus: false);
    _scroll = ScrollController();
    _controller = _buildController();
  }

  @override
  void didUpdateWidget(covariant MemoQuillPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.body != widget.body || oldWidget.format != widget.format) {
      _controller.dispose();
      _controller = _buildController();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return QuillEditor.basic(
      focusNode: _focus,
      scrollController: _scroll,
      configurations: QuillEditorConfigurations(
        controller: _controller,
        scrollable: widget.scrollable,
        padding: widget.padding,
        autoFocus: false,
        expands: false,
        showCursor: widget.showCursor,
        enableInteractiveSelection: widget.enableSelection,
        embedBuilders: kNoteEmbedBuilders,
        customStyles: noteQuillStyles(reading: true),
      ),
    );
  }
}
