import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../domain/models.dart';
import '../domain/note_title.dart';
import '../social/avatar_io.dart';
import '../social/social_api.dart';
import '../social/social_models.dart';
import '../state/app_store.dart';
import '../sync/sync_service.dart';
import 'article_feed_card.dart';
import 'avatar_preview.dart';
import 'busy.dart';
import 'contact_feedback_page.dart';
import 'copy_practice_panel.dart';
import 'format.dart';
import 'note_editor_page.dart';
import 'note_quill.dart';
import 'open_article.dart';
import 'quill_image_embed.dart';
import 'widgets/cover_image.dart';
import 'widgets/pinyin_text.dart';
import 'widgets/user_avatar.dart';

/// 文章详情：作者头像可点进作者文章列表；本人可编辑本机笔记。
class MarketplaceArticlePage extends StatefulWidget {
  const MarketplaceArticlePage({
    super.key,
    required this.article,
    this.highlightCommentId,
  });

  final MarketplaceArticle article;
  final String? highlightCommentId;

  @override
  State<MarketplaceArticlePage> createState() => _MarketplaceArticlePageState();
}

class _MarketplaceArticlePageState extends State<MarketplaceArticlePage> {
  late MarketplaceArticle _article;
  MarketplaceArticle? _rootArticle;
  late QuillController _quill;
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _commentInput = TextEditingController();
  final _commentKeys = <String, GlobalKey>{};

  bool _liked = false;
  bool _favorited = false;
  int _recommendCount = 0;
  int _commentCount = 0;
  List<ArticleComment> _comments = const [];
  bool _loadingSocial = true;
  ArticleComment? _replyingTo;
  UserProfile? _author;
  List<MarketplaceArticle> _chapters = const [];
  bool _tocOpen = false;
  bool _switching = false;
  final FlutterTts _tts = FlutterTts();
  bool _ttsReady = false;
  bool _ttsSpeaking = false;
  bool _ttsPaused = false;
  bool _showPinyin = false;
  bool _copyMode = false;

  bool get _isSelf {
    final me = AuthService.instance.currentUser?.id ?? '';
    final oid = _article.ownerId.trim();
    return me.isNotEmpty && oid.isNotEmpty && me == oid;
  }

  Note? _localNote(AppStore store) {
    final uuid = _article.noteUuid.trim();
    if (uuid.isEmpty) return null;
    for (final n in store.notes) {
      if (n.uuid == uuid) return n;
    }
    return null;
  }

  String get _rootId {
    final parent = (_article.parentUuid ?? '').trim();
    if (parent.isNotEmpty) return parent;
    return _article.noteUuid;
  }

  @override
  void initState() {
    super.initState();
    _article = widget.article;
    if (!_article.isChapter) {
      _rootArticle = _article;
    }
    _recommendCount = _article.recommendCount;
    _commentCount = _article.commentCount;
    _quill = QuillController(
      document: documentFromBody(_article.body, format: _article.format),
      selection: const TextSelection.collapsed(offset: 0),
      readOnly: true,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<AppStore>().recordArticleOpen(_article);
    });
    _loadSocial();
    _loadAuthor();
    _loadChapters();
    _initTts();
  }

  Future<void> _initTts() async {
    try {
      await _tts.setLanguage('zh-CN');
      await _tts.setSpeechRate(0.45);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      _tts.setStartHandler(() {
        if (!mounted) return;
        setState(() {
          _ttsSpeaking = true;
          _ttsPaused = false;
        });
      });
      _tts.setCompletionHandler(() {
        if (!mounted) return;
        setState(() {
          _ttsSpeaking = false;
          _ttsPaused = false;
        });
      });
      _tts.setCancelHandler(() {
        if (!mounted) return;
        setState(() {
          _ttsSpeaking = false;
          _ttsPaused = false;
        });
      });
      _tts.setPauseHandler(() {
        if (!mounted) return;
        setState(() {
          _ttsSpeaking = true;
          _ttsPaused = true;
        });
      });
      _tts.setContinueHandler(() {
        if (!mounted) return;
        setState(() {
          _ttsSpeaking = true;
          _ttsPaused = false;
        });
      });
      if (mounted) setState(() => _ttsReady = true);
    } catch (_) {
      if (mounted) setState(() => _ttsReady = false);
    }
  }

  String _readAloudText() {
    final title = _article.displayTitle.trim();
    final plain = plainTextFromNoteBody(_article.body)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return [if (title.isNotEmpty) title, if (plain.isNotEmpty) plain]
        .join('。');
  }

  Future<void> _stopTts() async {
    try {
      await _tts.stop();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _ttsSpeaking = false;
        _ttsPaused = false;
      });
    }
  }

  Future<void> _toggleTts() async {
    if (!_ttsReady) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('本机暂不支持朗读')),
      );
      return;
    }
    if (_ttsSpeaking && !_ttsPaused) {
      try {
        await _tts.pause();
      } catch (_) {
        await _stopTts();
      }
      return;
    }
    if (_ttsSpeaking && _ttsPaused) {
      try {
        await _tts.speak(_readAloudText());
      } catch (_) {
        await _stopTts();
      }
      return;
    }
    final text = _readAloudText();
    if (text.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('没有可朗读的正文')),
      );
      return;
    }
    try {
      await _tts.speak(text);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('朗读失败：$e')),
      );
    }
  }

  Future<void> _loadChapters() async {
    try {
      final sync = SyncService(db: context.read<AppStore>().db);
      final list = await sync.fetchChapters(_rootId);
      if (!mounted) return;
      setState(() => _chapters = list);
      if (_rootArticle == null) {
        final root = await sync.fetchArticleById(_rootId);
        if (!mounted) return;
        if (root != null) setState(() => _rootArticle = root);
      }
    } catch (_) {}
  }

  /// 同页切换章节 / 序言，不 push 新路由。
  Future<void> _switchArticle(MarketplaceArticle next) async {
    final id = next.noteUuid.trim();
    if (id.isEmpty || id == _article.noteUuid || _switching) return;
    await _stopTts();
    setState(() => _switching = true);
    try {
      var target = next;
      // 目录项若正文为空则补拉全文
      if (target.body.trim().isEmpty) {
        final sync = SyncService(db: context.read<AppStore>().db);
        final full = await sync.fetchArticleById(id);
        if (full != null) target = full;
      }
      if (!mounted) return;
      final status = await SocialApi.instance.resolveArticleAvailability(
        target.noteUuid,
        hintDeleted: target.deleted,
        hintDelisted: target.delisted,
      );
      if (!mounted) return;
      if (status != ArticleAvailability.ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(status.userMessage)),
        );
        return;
      }
      final oldQuill = _quill;
      _quill = QuillController(
        document: documentFromBody(target.body, format: target.format),
        selection: const TextSelection.collapsed(offset: 0),
        readOnly: true,
      );
      oldQuill.dispose();
      setState(() {
        _article = target;
        if (!target.isChapter) _rootArticle = target;
        _recommendCount = target.recommendCount;
        _commentCount = target.commentCount;
        _liked = false;
        _favorited = false;
        _comments = const [];
        _replyingTo = null;
        _loadingSocial = true;
        _commentInput.clear();
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
      context.read<AppStore>().recordArticleOpen(target);
      await _loadSocial();
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  Future<void> _openChapter(MarketplaceArticle ch) => _switchArticle(ch);

  Future<void> _backToIntro() async {
    var root = _rootArticle;
    if (root == null || root.noteUuid != _rootId) {
      try {
        final sync = SyncService(db: context.read<AppStore>().db);
        root = await sync.fetchArticleById(_rootId);
        if (root != null && mounted) {
          setState(() => _rootArticle = root);
        }
      } catch (_) {}
    }
    if (root == null || !mounted) return;
    await _switchArticle(root);
  }

  Future<void> _loadAuthor() async {
    final oid = _article.ownerId.trim();
    if (oid.isEmpty) return;
    try {
      final p = await SocialApi.instance.fetchProfile(oid);
      if (!mounted) return;
      setState(() => _author = p);
    } catch (_) {}
  }

  Future<void> _loadSocial() async {
    final id = _article.noteUuid;
    try {
      final liked = await SocialApi.instance.hasRecommended(id);
      final favorited = await SocialApi.instance.hasFavorited(id);
      final count = await SocialApi.instance.recommendCount(id);
      final comments = await SocialApi.instance.listComments(id);
      if (!mounted) return;
      setState(() {
        _liked = liked;
        _favorited = favorited;
        _recommendCount = count;
        _comments = comments;
        _commentCount = comments.where((c) => !c.isReply).length;
        _loadingSocial = false;
      });
      final hid = widget.highlightCommentId?.trim() ?? '';
      if (hid.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final ctx = _commentKeys[hid]?.currentContext;
          if (ctx != null) {
            Scrollable.ensureVisible(
              ctx,
              duration: const Duration(milliseconds: 320),
              alignment: 0.2,
            );
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingSocial = false);
    }
  }

  @override
  void dispose() {
    _tts.stop();
    _focus.dispose();
    _scroll.dispose();
    _commentInput.dispose();
    _quill.dispose();
    super.dispose();
  }

  Future<void> _openAuthor() async {
    final oid = _article.ownerId.trim();
    if (oid.isEmpty) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AuthorArticlesPage(ownerId: oid),
      ),
    );
  }

  Future<void> _editLocal(Note note) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NoteEditorPage(
          noteId: note.id,
          initialKind: kNoteKindInsight,
          initialParentUuid: note.parentUuid,
        ),
      ),
    );
    // 返回详情页：刷新本机正文，停留在当前阅读入口（不跳回列表）
    if (!mounted) return;
    final store = context.read<AppStore>();
    Note? updated;
    for (final n in store.notes) {
      if (n.id == note.id) {
        updated = n;
        break;
      }
    }
    if (updated == null) return;
    final doc = documentFromBody(updated.body, format: updated.format);
    final old = _quill;
    _quill = QuillController(
      document: doc,
      selection: const TextSelection.collapsed(offset: 0),
      readOnly: true,
    );
    old.dispose();
    setState(() {
      _article = MarketplaceArticle(
        noteUuid: _article.noteUuid,
        title: updated!.title,
        body: updated.body,
        format: updated.format,
        city: updated.city,
        coverUrl: updated.coverUrl,
        coverThumbUrl: updated.coverThumbUrl,
        listedAt: updated.listedAt ?? _article.listedAt,
        ownerId: _article.ownerId,
        parentUuid: updated.parentUuid,
        sortOrder: updated.sortOrder,
        viewCount: _article.viewCount,
        recommendCount: _article.recommendCount,
        commentCount: _article.commentCount,
        deleted: _article.deleted,
        delisted: _article.delisted,
      );
    });
  }

  Future<void> _deleteLocal(Note note) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这篇文章？'),
        content: Text('确认删除「${note.displayTitle}」？删除后无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final store = context.read<AppStore>();
    await runBusy(
      context,
      message: '正在删除…',
      task: () => store.removeNote(note.id),
    );
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _toggleLike() async {
    final store = context.read<AppStore>();
    if (store.user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先登录再推荐')),
      );
      return;
    }
    try {
      final r = await runBusy(
        context,
        message: _liked ? '取消推荐…' : '推荐中…',
        task: () => SocialApi.instance.toggleRecommend(
          noteId: _article.noteUuid,
          ownerId: _article.ownerId,
        ),
      );
      if (!mounted) return;
      setState(() {
        _liked = r.recommended;
        _recommendCount = r.count;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'.replaceFirst('Bad state: ', ''))),
      );
    }
  }

  Future<void> _toggleFavorite() async {
    final store = context.read<AppStore>();
    if (store.user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先登录再收藏')),
      );
      return;
    }
    try {
      final on = await runBusy(
        context,
        message: _favorited ? '取消收藏…' : '收藏中…',
        task: () =>
            SocialApi.instance.toggleFavorite(_article.noteUuid),
      );
      if (!mounted) return;
      setState(() => _favorited = on);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(on ? '已收藏' : '已取消收藏'),
          duration: const Duration(seconds: 1),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'.replaceFirst('Bad state: ', ''))),
      );
    }
  }

  Future<void> _sendComment() async {
    final store = context.read<AppStore>();
    if (store.user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先登录再留言')),
      );
      return;
    }
    final text = _commentInput.text.trim();
    if (text.isEmpty) return;
    try {
      final c = await runBusy(
        context,
        message: '发送中…',
        task: () => SocialApi.instance.addComment(
          noteId: _article.noteUuid,
          body: text,
          noteOwnerId: _article.ownerId,
          parentId: _replyingTo?.parentId ?? _replyingTo?.id,
          replyToUserId: _replyingTo?.authorId,
        ),
      );
      if (!mounted) return;
      setState(() {
        _comments = [..._comments, c];
        _commentInput.clear();
        _replyingTo = null;
        if (!c.isReply) _commentCount += 1;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'.replaceFirst('Bad state: ', ''))),
      );
    }
  }

  List<Widget> _buildCommentTree() {
    final roots = _comments.where((c) => !c.isReply).toList();
    final replies = <String, List<ArticleComment>>{};
    for (final c in _comments.where((c) => c.isReply)) {
      final pid = c.parentId!;
      replies.putIfAbsent(pid, () => []).add(c);
    }
    final widgets = <Widget>[];
    for (final root in roots) {
      widgets.add(_commentTile(root, isRoot: true));
      for (final r in replies[root.id] ?? const <ArticleComment>[]) {
        widgets.add(_commentTile(r, isRoot: false));
      }
    }
    return widgets;
  }

  Widget _commentTile(ArticleComment c, {required bool isRoot}) {
    final key = _commentKeys.putIfAbsent(c.id, GlobalKey.new);
    final highlight = widget.highlightCommentId == c.id;
    return Container(
      key: key,
      margin: EdgeInsets.only(left: isRoot ? 0 : 28, bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: highlight ? const Color(0xFFFFF6E8) : const Color(0xFFF7F7F7),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: () {
                  final id = c.authorId.trim();
                  if (id.isEmpty) return;
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => AuthorArticlesPage(ownerId: id),
                    ),
                  );
                },
                child: UserAvatar(
                  url: c.authorAvatarUrl,
                  nickname: c.authorNickname,
                  radius: 14,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    final id = c.authorId.trim();
                    if (id.isEmpty) return;
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => AuthorArticlesPage(ownerId: id),
                      ),
                    );
                  },
                  child: Text(
                    c.authorNickname.isEmpty ? '用户' : c.authorNickname,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                ),
              ),
              Text(
                formatFriendlyWhen(c.createdAt),
                style: const TextStyle(fontSize: 13, color: Color(0xFF999999)),
              ),
            ],
          ),
          if (c.replyToNickname.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '回复 @${c.replyToNickname}',
              style: const TextStyle(fontSize: 13, color: Color(0xFF888888)),
            ),
          ],
          const SizedBox(height: 6),
          Text(c.body, style: const TextStyle(fontSize: 16, height: 1.45)),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                minimumSize: const Size(0, 0),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: const Color(0xFF666666),
              ),
              onPressed: () => setState(() => _replyingTo = c),
              child: const Text('回复', style: TextStyle(fontSize: 14)),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final article = _article;
    final store = context.watch<AppStore>();
    final local = _isSelf ? _localNote(store) : null;
    final isChapter = article.isChapter;
    final coverUrl = isChapter
        ? ''
        : () {
            if (local != null) {
              final full = local.coverUrl.trim();
              if (full.isNotEmpty) return full;
              final thumb = local.coverThumbUrl.trim();
              if (thumb.isNotEmpty) return thumb;
            }
            final full = article.coverUrl.trim();
            if (full.isNotEmpty) return full;
            return article.coverThumbUrl.trim();
          }();
    final nick = _author?.displayName.trim().isNotEmpty == true
        ? _author!.displayName
        : (_isSelf
            ? (AuthService.instance.currentUser?.displayName ?? '我')
            : '作者');
    final avatarList = _isSelf
        ? (AuthService.instance.currentUser?.avatarUrl ??
            _author?.avatarListUrl ??
            '')
        : (_author?.avatarListUrl ?? '');
    final chapterIndex = isChapter
        ? _chapters.indexWhere((c) => c.noteUuid == article.noteUuid)
        : -1;
    final chapterPos = chapterIndex >= 0 ? chapterIndex + 1 : null;
    final prev = chapterIndex > 0 ? _chapters[chapterIndex - 1] : null;
    final next = chapterIndex >= 0 && chapterIndex < _chapters.length - 1
        ? _chapters[chapterIndex + 1]
        : (!isChapter && _chapters.isNotEmpty ? _chapters.first : null);

    return Scaffold(
      appBar: AppBar(
        title: Text(article.displayTitle),
        actions: [
          TextButton(
            onPressed: () => setState(() => _showPinyin = !_showPinyin),
            child: Text(_showPinyin ? '关注音' : '注音'),
          ),
          TextButton(
            onPressed: _toggleTts,
            child: Text(
              !_ttsSpeaking
                  ? '朗读'
                  : (_ttsPaused ? '继续' : '暂停'),
            ),
          ),
          TextButton(
            onPressed: () {
              setState(() {
                _copyMode = !_copyMode;
                if (_copyMode && _ttsSpeaking) {
                  _tts.stop();
                  _ttsSpeaking = false;
                  _ttsPaused = false;
                }
              });
            },
            child: Text(_copyMode ? '在抄写' : '抄写'),
          ),
          if (local != null) ...[
            TextButton(
              onPressed: () => _editLocal(local),
              child: const Text('编辑'),
            ),
            TextButton(
              onPressed: () => _deleteLocal(local),
              child: Text(
                '删除',
                style: TextStyle(color: Colors.red.shade700),
              ),
            ),
          ] else if (!_isSelf)
            TextButton(
              onPressed: () {
                final title = _article.displayTitle.trim();
                final target = title.isEmpty
                    ? '感悟 ${_article.noteUuid}'
                    : '感悟「$title」';
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ContactFeedbackPage(
                      asReport: true,
                      initialTarget: target,
                    ),
                  ),
                );
              },
              child: const Text('举报'),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                if (coverUrl.trim().isNotEmpty) ...[
                  CoverImage(
                    url: coverUrl,
                    aspectRatio: 16 / 9,
                    borderRadius: 10,
                  ),
                  const SizedBox(height: 14),
                ],
                Builder(
                  builder: (context) {
                    final titleText = article.displayTitle.trim().isEmpty
                        ? '感悟'
                        : article.displayTitle.trim();
                    final titleStyle = Theme.of(context)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1.35,
                          color: const Color(0xFF1A1A1A),
                        );
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _showPinyin
                          ? PinyinText(titleText, style: titleStyle)
                          : Text(titleText, style: titleStyle),
                    );
                  },
                ),
                if (isChapter && _chapters.isNotEmpty) ...[
                  Row(
                    children: [
                      TextButton(
                        onPressed: (prev == null || _switching)
                            ? null
                            : () => _openChapter(prev),
                        child: const Text('上一章'),
                      ),
                      Expanded(
                        child: Text(
                          '第 ${chapterPos ?? "?"} / ${_chapters.length} 章',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      TextButton(
                        onPressed: (next == null || _switching)
                            ? null
                            : () => _openChapter(next),
                        child: const Text('下一章'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                if (article.ownerId.trim().isNotEmpty)
                  InkWell(
                    onTap: _openAuthor,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(
                        children: [
                          UserAvatar(
                            url: avatarList,
                            nickname: nick,
                            radius: 18,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              nick,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 17,
                              ),
                            ),
                          ),
                          const Icon(Icons.chevron_right, size: 20),
                        ],
                      ),
                    ),
                  ),
                if (article.city.isNotEmpty || article.listedAt != null)
                  Text(
                    [
                      if (article.city.isNotEmpty) article.city,
                      if (article.listedAt != null)
                        ymdCn(article.listedAt!.toLocal()),
                    ].join(' · '),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                const SizedBox(height: 12),
                if (_copyMode)
                  CopyPracticePanel(
                    plainBody: plainTextFromNoteBody(_article.body),
                    showPinyin: _showPinyin,
                    onExit: () => setState(() => _copyMode = false),
                  )
                else if (_showPinyin)
                  PinyinText(
                    plainTextFromNoteBody(
                      _article.body,
                    ),
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontSize: 17,
                          height: 1.75,
                          color: const Color(0xFF222222),
                        ),
                  )
                else
                  QuillEditor.basic(
                    focusNode: _focus,
                    scrollController: ScrollController(),
                    configurations: QuillEditorConfigurations(
                      controller: _quill,
                      scrollable: false,
                      padding: EdgeInsets.zero,
                      autoFocus: false,
                      expands: false,
                      showCursor: false,
                      enableInteractiveSelection: true,
                      embedBuilders: kNoteEmbedBuilders,
                      customStyles: noteQuillStyles(reading: true),
                    ),
                  ),
                if (_chapters.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Divider(height: 1),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (!isChapter)
                        TextButton(
                          onPressed: (next == null || _switching)
                              ? null
                              : () => _openChapter(next),
                          child: const Text('阅读第 1 章'),
                        ),
                      if (isChapter) ...[
                        TextButton(
                          onPressed: (prev == null || _switching)
                              ? null
                              : () => _openChapter(prev),
                          child: const Text('上一章'),
                        ),
                        TextButton(
                          onPressed: (next == null || _switching)
                              ? null
                              : () => _openChapter(next),
                          child: const Text('下一章'),
                        ),
                      ],
                      const Spacer(),
                      TextButton(
                        onPressed: () =>
                            setState(() => _tocOpen = !_tocOpen),
                        child: Text(_tocOpen ? '收起目录' : '目录'),
                      ),
                    ],
                  ),
                  if (_tocOpen) ...[
                    if (isChapter)
                      ListTile(
                        dense: true,
                        title: const Text('返回简介 / 序言'),
                        onTap: _switching ? null : _backToIntro,
                      ),
                    ...List.generate(_chapters.length, (i) {
                      final c = _chapters[i];
                      final cur = c.noteUuid == article.noteUuid;
                      return ListTile(
                        dense: true,
                        leading: Text('${i + 1}'),
                        title: Text(
                          cur ? '${c.displayTitle}（当前）' : c.displayTitle,
                        ),
                        onTap: (cur || _switching)
                            ? null
                            : () => _openChapter(c),
                      );
                    }),
                  ],
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    IconButton(
                      tooltip: '推荐',
                      onPressed: _toggleLike,
                      icon: Icon(
                        _liked ? Icons.favorite : Icons.favorite_border,
                        color: _liked ? Colors.redAccent : null,
                      ),
                    ),
                    Text('$_recommendCount'),
                    IconButton(
                      tooltip: _favorited ? '取消收藏' : '收藏',
                      onPressed: _toggleFavorite,
                      icon: Icon(
                        _favorited ? Icons.star : Icons.star_border,
                        color: _favorited ? const Color(0xFFE6A800) : null,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.chat_bubble_outline, size: 20),
                    const SizedBox(width: 6),
                    Text('$_commentCount'),
                    const Spacer(),
                    Text(
                      '浏览 ${article.viewCount}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Text(
                  '留言',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (_loadingSocial)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_comments.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('还没有留言，来抢沙发吧'),
                  )
                else
                  ..._buildCommentTree(),
              ],
            ),
          ),
          if (_replyingTo != null)
            Material(
              color: const Color(0xFFF0F0F0),
              child: ListTile(
                dense: true,
                title: Text(
                  '回复 ${_replyingTo!.authorNickname.isEmpty ? '用户' : _replyingTo!.authorNickname}',
                  style: const TextStyle(fontSize: 13),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => setState(() => _replyingTo = null),
                ),
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _commentInput,
                      minLines: 1,
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText:
                            _replyingTo == null ? '写留言…' : '写回复…',
                        isDense: true,
                        filled: true,
                        fillColor: const Color(0xFFF5F5F5),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  TextButton(onPressed: _sendComment, child: const Text('发送')),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 作者文章列表（由头像/昵称点入；「我的」同构）。
class AuthorArticlesPage extends StatefulWidget {
  const AuthorArticlesPage({super.key, required this.ownerId});

  final String ownerId;

  @override
  State<AuthorArticlesPage> createState() => _AuthorArticlesPageState();
}

class _AuthorArticlesPageState extends State<AuthorArticlesPage> {
  bool _loading = true;
  String? _error;
  List<MarketplaceArticle> _articles = const [];
  UserProfile? _profile;
  bool _following = false;
  bool _followBusy = false;

  bool get _isSelf {
    final me = AuthService.instance.currentUser?.id ?? '';
    return me.isNotEmpty && me == widget.ownerId.trim();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final oid = widget.ownerId.trim();
    if (oid.isEmpty) {
      setState(() {
        _loading = false;
        _error = '暂无作者信息';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final sync = SyncService(db: context.read<AppStore>().db);
      final articles = await sync.fetchListedArticles(ownerId: oid);
      final profile = await SocialApi.instance.fetchProfile(oid);
      var following = false;
      if (!_isSelf && AuthService.instance.isLoggedIn) {
        following = await SocialApi.instance.isFollowing(oid);
      }
      if (!mounted) return;
      setState(() {
        _articles = articles;
        _profile = profile;
        _following = following;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _toggleFollow() async {
    if (_isSelf) return;
    if (!AuthService.instance.isLoggedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先登录再留意')),
      );
      return;
    }
    setState(() => _followBusy = true);
    try {
      if (_following) {
        await SocialApi.instance.unfollow(widget.ownerId);
      } else {
        await SocialApi.instance.follow(widget.ownerId);
      }
      if (!mounted) return;
      setState(() => _following = !_following);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    } finally {
      if (mounted) setState(() => _followBusy = false);
    }
  }

  Future<void> _changeAvatar() async {
    if (!_isSelf) return;
    final uid = AuthService.instance.currentUser?.id ?? '';
    if (uid.isEmpty) return;
    try {
      final url =
          await pickCropUploadAvatar(context: context, userId: uid);
      if (url == null || !mounted) return;
      await runBusy(
        context,
        message: '更新头像…',
        task: () => AuthService.instance.updateAvatarUrl(url),
      );
      await AuthService.instance.refreshProfile();
      imageCache.clear();
      imageCache.clearLiveImages();
      if (!mounted) return;
      setState(() {
        _profile = UserProfile(
          id: uid,
          nickname: AuthService.instance.currentUser?.displayName ??
              _profile?.nickname ??
              '',
          avatarUrl: url,
          avatarThumbUrl: '',
        );
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('上传失败：$e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final nick = _profile?.displayName ??
        AuthService.instance.currentUser?.displayName ??
        '作者';
    final avatarFull = _isSelf
        ? (AuthService.instance.currentUser?.avatarUrl ??
            _profile?.avatarDisplayUrl ??
            '')
        : (_profile?.avatarDisplayUrl ?? '');
    final avatarList = _isSelf
        ? (AuthService.instance.currentUser?.avatarUrl ??
            _profile?.avatarListUrl ??
            '')
        : (_profile?.avatarListUrl ?? '');

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Column(
        children: [
          GestureDetector(
            onTap: () {
              showAvatarPreview(
                context,
                nickname: nick,
                avatarUrl: avatarFull,
                onChangeAvatar: _isSelf ? _changeAvatar : null,
              );
            },
            child: UserAvatar(url: avatarList, nickname: nick, radius: 40),
          ),
          const SizedBox(height: 10),
          Text(
            nick,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (!_isSelf && widget.ownerId.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _followBusy ? null : _toggleFollow,
              child: Text(_following ? '已留意' : '留意'),
            ),
          ],
          const SizedBox(height: 16),
          const Divider(height: 1),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(_isSelf ? '我的感悟' : '作者文章')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : ArticleFeedGrid(
                  articles: _articles,
                  header: header,
                  onRefresh: _load,
                  onOpen: (a) => openMarketplaceArticle(context, a),
                  empty: const Padding(
                    padding: EdgeInsets.only(top: 48),
                    child: Center(child: Text('这位作者还没有文章')),
                  ),
                ),
    );
  }
}
