import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../auth/auth_service.dart';
import '../domain/ai_text.dart';
import '../domain/feature_flags.dart';
import '../domain/models.dart';
import '../domain/note_recur.dart';
import '../domain/note_title.dart';
import '../domain/recur_exceptions.dart';
import '../media/note_image_upload.dart';
import '../state/app_store.dart';
import 'busy.dart';
import 'format.dart';
import 'note_ai_panel.dart';
import 'note_quill.dart';
import 'practice_scope_dialog.dart';
import 'quill_image_embed.dart';
import 'voice_input_bar.dart';
import 'widgets/cover_image.dart';

class NoteEditorPage extends StatefulWidget {
  const NoteEditorPage({
    super.key,
    this.noteId,
    this.initialKind,
    this.initialScheduleAt,
    this.initialOccurrenceAt,
    this.initialParentUuid,
    this.seedTitle,
    this.seedBody,
    this.seedFormat,
  });

  final int? noteId;
  final String? initialKind;
  final DateTime? initialScheduleAt;

  /// 编辑重复系列中的某一实例（用于作用域保存）。
  final DateTime? initialOccurrenceAt;

  /// 非空表示编辑/新建章节（无封面）。
  final String? initialParentUuid;

  /// 从其他形态「分享/安排」带入的草稿（无 noteId 时生效）。
  final String? seedTitle;
  final String? seedBody;
  final String? seedFormat;

  @override
  State<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends State<NoteEditorPage> {
  final _titleCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _recurCountCtrl = TextEditingController();
  final _editorFocus = FocusNode();
  final _editorScroll = ScrollController();
  late QuillController _quill;

  String _kind = kNoteKindThought;
  /// 践行一律排期；开关仅作内部态，UI 不再提供「不排期」。
  bool _scheduleEnabled = true;
  DateTime? _scheduleAt;
  DateTime? _scheduleEndAt;
  bool _allDay = false;
  DateTime? _occurrenceAt;
  DateTime? _remindAt;
  String _recurFreq = kRecurOnce;
  String? _recurByday;
  DateTime? _recurUntil;
  int? _recurCount;
  /// never | until | count
  String _recurEndMode = 'never';
  int _remindOffsetMin = 0;
  bool _listed = false;
  String _coverUrl = '';
  /// 本地新选封面（未上传）；发布时直传原图，缩略图用七牛。
  Uint8List? _coverLocalBytes;
  bool _loading = true;
  bool _saving = false;
  /// 进入页 / 成功保存后的指纹；未改动则跳过落库。
  String? _baselineFingerprint;
  bool _voiceInserting = false;
  final _micKey = GlobalKey<NoteMicButtonState>();
  Note? _existing;
  String? _parentUuid;
  bool _tocOpen = false;
  late String _aiRefKey;

  bool get _isChapter =>
      (_parentUuid ?? '').trim().isNotEmpty;

  bool get _titleRequired => _kind == kNoteKindInsight;

  bool get _isPractice => _kind == kNoteKindPractice;

  bool get _scheduleActive => _isPractice && _scheduleEnabled;

  bool _aiBusy = false;

  String get _kindNoun {
    switch (_kind) {
      case kNoteKindPractice:
        return '践行';
      case kNoteKindInsight:
        return '感悟';
      default:
        return '念头';
    }
  }

  String get _primaryActionLabel {
    switch (_kind) {
      case kNoteKindPractice:
        return _scheduleActive ? '安排' : '添加';
      case kNoteKindInsight:
        return '发布';
      default:
        return '保存';
    }
  }

  String get _busyMessage {
    switch (_kind) {
      case kNoteKindPractice:
        return _scheduleActive ? '正在安排…' : '正在添加…';
      case kNoteKindInsight:
        return '正在发布…';
      default:
        return '正在保存…';
    }
  }

  String get _titlePlaceholder =>
      _titleRequired ? '标题（必填）' : '标题（可选）';

  String get _bodyPlaceholder {
    switch (_kind) {
      case kNoteKindPractice:
        return '写下当下可践行的重要事项';
      case kNoteKindInsight:
        return '分享你觉察到的与感悟';
      default:
        return '记录你的念头和思绪';
    }
  }

  void _ensurePracticeSchedule() {
    _scheduleEnabled = true;
    _scheduleAt ??= DateTime.now().add(const Duration(minutes: 5));
    if (_allDay && _scheduleAt != null) {
      _scheduleAt = normalizeAllDayStart(_scheduleAt!);
      _scheduleEndAt = normalizeAllDayEndExclusive(_scheduleAt!);
    } else if (_scheduleEndAt == null && _scheduleAt != null) {
      _scheduleEndAt = _scheduleAt!.add(const Duration(hours: 1));
    }
    if (_remindOffsetMin < 0) {
      _remindAt = null;
    } else {
      _remindAt = remindAtFromOffset(_scheduleAt, _remindOffsetMin);
    }
  }

  void _clearScheduleFields() {
    _scheduleAt = null;
    _scheduleEndAt = null;
    _allDay = false;
    _remindAt = null;
    _recurFreq = kRecurOnce;
    _recurByday = null;
    _recurUntil = null;
    _recurCount = null;
    _recurEndMode = 'never';
    _recurCountCtrl.clear();
    _remindOffsetMin = 0;
  }

  @override
  void initState() {
    super.initState();
    _quill = QuillController.basic();
    _quill.addListener(_onQuillDocChanged);
    _titleCtrl.addListener(_onKeyboardSideEdit);
    _aiRefKey = 'draft:${const Uuid().v4()}';
    final ik = widget.initialKind?.trim();
    if (ik != null && ik.isNotEmpty) {
      _kind = normalizeNoteKind(ik) ?? kNoteKindThought;
    }
    if (widget.initialScheduleAt != null) {
      _kind = kNoteKindPractice;
      _scheduleAt = widget.initialScheduleAt;
      _scheduleEnabled = true;
      _remindOffsetMin = 0;
      _remindAt = remindAtFromOffset(_scheduleAt, _remindOffsetMin);
    } else if (_isPractice) {
      _ensurePracticeSchedule();
    }
    _parentUuid = widget.initialParentUuid?.trim().isNotEmpty == true
        ? widget.initialParentUuid!.trim()
        : null;
    if (_isChapter) {
      _kind = kNoteKindInsight;
    }
    _load();
  }

  bool _applySeedDraft() {
    final seedTitle = widget.seedTitle ?? '';
    final body = widget.seedBody ?? '';
    final hasSeed =
        seedTitle.trim().isNotEmpty || body.trim().isNotEmpty;
    if (!hasSeed) return false;

    final format = (widget.seedFormat ?? '').trim().isEmpty
        ? kStoredQuill
        : widget.seedFormat!.trim();
    if (body.trim().isNotEmpty) {
      _quill.removeListener(_onQuillDocChanged);
      _quill.dispose();
      _quill = QuillController(
        document: documentFromBody(body, format: format),
        selection: const TextSelection.collapsed(offset: 0),
      );
      _quill.addListener(_onQuillDocChanged);
    }

    if (seedTitle.trim().isNotEmpty) {
      _titleCtrl.text = seedTitle;
    } else if (_kind == kNoteKindInsight) {
      // 感悟标题必填：从念头正文生成可编辑默认标题
      _titleCtrl.text = suggestNoteTitle(
        title: '',
        body: body,
        fallback: '感悟',
      );
    }
    return true;
  }

  Future<void> _load() async {
    if (widget.noteId == null) {
      final seeded = _applySeedDraft();
      setState(() => _loading = false);
      // 分享/安排带入的新草稿须视为未保存脏数据，不能采成「干净」基线，
      // 否则点发布会因 !_isDirty 直接关闭且不落库。
      if (seeded) {
        _baselineFingerprint = null;
      } else {
        _captureBaseline();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _editorFocus.requestFocus();
      });
      return;
    }
    final n = await context.read<AppStore>().db.noteById(widget.noteId!);
    if (!mounted) return;
    if (n != null) {
      _existing = n;
      _kind = normalizeNoteKind(n.kind) ?? n.kind;
      _parentUuid = (n.parentUuid ?? '').trim().isEmpty
          ? null
          : n.parentUuid!.trim();
      _titleCtrl.text = n.title;
      if (n.uuid.isNotEmpty) {
        _aiRefKey = n.uuid;
      }
      _quill.removeListener(_onQuillDocChanged);
      _quill.dispose();
      _quill = QuillController(
        document: documentFromBody(n.body, format: n.format),
        selection: const TextSelection.collapsed(offset: 0),
      );
      _quill.addListener(_onQuillDocChanged);
      _occurrenceAt = widget.initialOccurrenceAt?.toLocal() ??
          n.scheduleAt?.toLocal();
      _allDay = n.allDay;
      _scheduleAt = n.scheduleAt?.toLocal();
      _scheduleEndAt = n.scheduleEndAt?.toLocal();
      if (_occurrenceAt != null) {
        final ov = n.recurExceptions.overrideFor(_occurrenceAt!);
        if (ov != null) {
          if (ov.title != null) _titleCtrl.text = ov.title!;
          if (ov.body != null) {
            _quill.removeListener(_onQuillDocChanged);
            _quill.dispose();
            _quill = QuillController(
              document: documentFromBody(ov.body!, format: n.format),
              selection: const TextSelection.collapsed(offset: 0),
            );
            _quill.addListener(_onQuillDocChanged);
          }
          if (ov.scheduleAt != null) {
            _scheduleAt = ov.scheduleAt!.toLocal();
          } else {
            _scheduleAt = _occurrenceAt;
          }
          if (ov.scheduleEndAt != null) {
            _scheduleEndAt = ov.scheduleEndAt!.toLocal();
          }
          if (ov.allDay != null) _allDay = ov.allDay!;
        } else if (isRecurringFreq(n.recurFreq)) {
          final span = occurrenceDisplaySpan(n, _occurrenceAt!);
          _scheduleAt = span.start;
          _scheduleEndAt = span.end;
          _allDay = span.allDay;
        }
      }
      _remindAt = n.remindAt?.toLocal();
      _recurFreq = normalizeRecurFreq(n.recurFreq);
      _recurByday = n.recurByday;
      _recurUntil = n.recurUntil?.toLocal();
      _recurCount = n.recurCount;
      if (_recurCount != null && _recurCount! > 0) {
        _recurEndMode = 'count';
        _recurCountCtrl.text = '${_recurCount!}';
      } else if (_recurUntil != null) {
        _recurEndMode = 'until';
      } else {
        _recurEndMode = 'never';
      }
      if (_isPractice) {
        _scheduleEnabled = true;
        if (_scheduleAt == null) {
          _ensurePracticeSchedule();
        } else if (n.remindOffsetMin < 0) {
          _remindOffsetMin = -1;
          _remindAt = null;
        } else {
          _remindOffsetMin = n.remindOffsetMin > 0
              ? n.remindOffsetMin
              : (n.remindAt == null
                  ? 0
                  : offsetMinFromRemind(_scheduleAt, _remindAt));
          if (_remindOffsetMin < 0) {
            _remindAt = null;
          } else {
            _remindAt = remindAtFromOffset(_scheduleAt, _remindOffsetMin);
          }
        }
      } else {
        _scheduleEnabled = false;
      }
      _listed = n.isListed;
      _cityCtrl.text = n.city;
      _coverUrl = _isChapter ? '' : n.coverUrl;
      _coverLocalBytes = null;
    }
    setState(() => _loading = false);
    _captureBaseline();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _editorFocus.requestFocus();
    });
  }

  void _captureBaseline() {
    _baselineFingerprint = _contentFingerprint();
  }

  String _contentFingerprint() {
    return jsonEncode({
      'kind': _kind,
      'title': _titleCtrl.text,
      'body': bodyToStorage(_quill),
      'schedule_at': _scheduleAt?.toIso8601String(),
      'schedule_end_at': _scheduleEndAt?.toIso8601String(),
      'all_day': _allDay,
      'remind_at': _remindAt?.toIso8601String(),
      'recur_freq': _recurFreq,
      'recur_byday': _recurByday,
      'recur_until': _recurUntil?.toIso8601String(),
      'recur_count': _recurCount,
      'recur_end': _recurEndMode,
      'remind_offset_min': _remindOffsetMin,
      'listed': _listed,
      'schedule_enabled': _scheduleEnabled,
      'city': _cityCtrl.text.trim(),
      'cover_url': _coverUrl.trim(),
      'cover_local': _coverLocalBytes?.length ?? 0,
    });
  }

  Future<void> _pickCover() async {
    final uid = AuthService.instance.currentUser?.id ?? '';
    if (uid.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先登录再设置封面')),
      );
      return;
    }
    try {
      final raw = await pickLocalCoverBytes();
      if (!mounted || raw == null) return;
      setState(() {
        // 仅本地预览；发布时直传（超限已在选图时拒绝）
        _coverLocalBytes = raw;
        _coverUrl = '';
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('封面选择失败：$e')),
      );
    }
  }

  Future<String?> _ensureCoverUploaded(String uid) async {
    final local = _coverLocalBytes;
    if (local == null || local.isEmpty) return null;
    return uploadCoverBytes(userId: uid, rawBytes: local);
  }

  Future<void> _insertBodyImage() async {
    final uid = AuthService.instance.currentUser?.id ?? '';
    if (uid.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先登录再插入图片')),
      );
      return;
    }
    try {
      // 先选图（勿盖在 loading 对话框上，否则部分机型选图直接失败）
      final raw = await pickNoteImageBytes();
      if (!mounted || raw == null) return;
      final url = await runBusy(
        context,
        message: '上传图片…',
        task: () => uploadNoteImageBytes(
          userId: uid,
          folder: 'note-images',
          rawBytes: raw,
        ),
      );
      if (!mounted || url.isEmpty) return;
      final index = _quill.selection.baseOffset;
      final i = index < 0 ? _quill.document.length - 1 : index;
      _quill.document.insert(i, BlockEmbed.image(url));
      _quill.document.insert(i + 1, '\n');
      _quill.updateSelection(
        TextSelection.collapsed(offset: i + 2),
        ChangeSource.local,
      );
      _onKeyboardSideEdit();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('图片上传失败：$e')),
      );
    }
  }

  bool get _isDirty {
    final base = _baselineFingerprint;
    if (base == null) return true;
    return _contentFingerprint() != base;
  }

  void _onQuillDocChanged() => _onKeyboardSideEdit();

  void _onKeyboardSideEdit() {
    // 键盘编辑时自动关掉听写，避免语音与键盘抢输入
    if (_voiceInserting) return;
    _micKey.currentState?.stopIfActive();
  }

  @override
  void dispose() {
    _quill.removeListener(_onQuillDocChanged);
    _titleCtrl.removeListener(_onKeyboardSideEdit);
    _titleCtrl.dispose();
    _cityCtrl.dispose();
    _recurCountCtrl.dispose();
    _editorFocus.dispose();
    _editorScroll.dispose();
    _quill.dispose();
    super.dispose();
  }

  Future<void> _pickDateTime({required bool schedule, bool end = false}) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    var initial = end
        ? (_scheduleEndAt ??
            _scheduleAt?.add(const Duration(hours: 1)) ??
            now.add(const Duration(hours: 1)))
        : ((schedule ? _scheduleAt : _remindAt) ??
            now.add(const Duration(minutes: 5)));
    if (!end && initial.isBefore(now)) {
      initial = now.add(const Duration(minutes: 5));
    }
    final day = await showDatePicker(
      context: context,
      initialDate: DateTime(initial.year, initial.month, initial.day),
      firstDate: _allDay || end ? DateTime(2000) : today,
      lastDate: DateTime(2100),
    );
    if (day == null || !mounted) return;
    DateTime dt;
    if (_allDay && schedule) {
      dt = DateTime(day.year, day.month, day.day);
    } else {
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(initial),
      );
      if (time == null || !mounted) return;
      dt = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    }
    if (!end && !_allDay && schedule && !dt.isAfter(DateTime.now())) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('践行开始时间须晚于现在')),
      );
      return;
    }
    setState(() {
      if (end) {
        _scheduleEndAt = _allDay ? normalizeAllDayEndExclusive(dt) : dt;
        if (_scheduleAt != null && !_scheduleEndAt!.isAfter(_scheduleAt!)) {
          _scheduleEndAt = _allDay
              ? normalizeAllDayEndExclusive(_scheduleAt!)
              : _scheduleAt!.add(const Duration(hours: 1));
        }
      } else if (schedule) {
        _scheduleAt = dt;
        if (_allDay) {
          _scheduleEndAt = normalizeAllDayEndExclusive(dt);
        } else if (_scheduleEndAt == null || !_scheduleEndAt!.isAfter(dt)) {
          _scheduleEndAt = dt.add(const Duration(hours: 1));
        }
        if (_scheduleActive) {
          if (_recurFreq == kRecurWeekly) {
            _recurByday = weekdayToByDay(dt);
          }
          _remindAt = remindAtFromOffset(dt, _remindOffsetMin);
        }
      } else {
        _remindAt = dt;
      }
    });
  }

  Future<void> _pickRecurUntil() async {
    final initial = _recurUntil ?? _scheduleAt ?? DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: DateTime(initial.year, initial.month, initial.day),
      firstDate: _scheduleAt == null
          ? DateTime(2020)
          : DateTime(_scheduleAt!.year, _scheduleAt!.month, _scheduleAt!.day),
      lastDate: DateTime(2100),
    );
    if (day == null || !mounted) return;
    setState(() {
      _recurUntil = DateTime(day.year, day.month, day.day, 23, 59);
      _recurCount = null;
      _recurEndMode = 'until';
    });
  }

  Future<void> _pickRemindOffset() async {
    const presets = <(String, int)>[
      ('不提醒', -1),
      ('开始时', 0),
      ('提前 5 分钟', 5),
      ('提前 10 分钟', 10),
      ('提前 15 分钟', 15),
      ('提前 30 分钟', 30),
      ('提前 1 小时', 60),
      ('提前 1 天', 24 * 60),
    ];
    final picked = await showModalBottomSheet<int>(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(title: Text('提醒')),
              ...presets.map(
                (p) => ListTile(
                  title: Text(p.$1),
                  trailing: _remindOffsetMin == p.$2
                      ? const Icon(Icons.check, size: 18)
                      : null,
                  onTap: () => Navigator.pop(ctx, p.$2),
                ),
              ),
              ListTile(
                title: const Text('自定义…'),
                onTap: () => Navigator.pop(ctx, -2),
              ),
            ],
          ),
        );
      },
    );
    if (!mounted || picked == null) return;
    if (picked == -1) {
      setState(() {
        _remindOffsetMin = -1;
        _remindAt = null;
      });
      return;
    }
    if (picked >= 0) {
      setState(() {
        _remindOffsetMin = picked;
        _remindAt = remindAtFromOffset(_scheduleAt, _remindOffsetMin);
      });
      return;
    }
    final custom = await _promptCustomOffset();
    if (custom == null || !mounted) return;
    setState(() {
      _remindOffsetMin = custom;
      _remindAt = remindAtFromOffset(_scheduleAt, _remindOffsetMin);
    });
  }

  Future<int?> _promptCustomOffset() async {
    var unit = 'minute';
    final ctrl = TextEditingController(text: '15');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            return AlertDialog(
              title: const Text('自定义提醒'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: ctrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '数值',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'minute', label: Text('分钟')),
                      ButtonSegment(value: 'hour', label: Text('小时')),
                      ButtonSegment(value: 'day', label: Text('天')),
                    ],
                    selected: {unit},
                    onSelectionChanged: (s) => setLocal(() => unit = s.first),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('确定'),
                ),
              ],
            );
          },
        );
      },
    );
    if (ok != true) return null;
    final n = int.tryParse(ctrl.text.trim()) ?? 0;
    if (n < 1) return 0;
    switch (unit) {
      case 'hour':
        return (n.clamp(1, 60)) * 60;
      case 'day':
        return (n.clamp(1, 30)) * 24 * 60;
      default:
        return n.clamp(1, 60);
    }
  }

  void _insertVoiceText(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    final docLen = _quill.document.length;
    final sel = _quill.selection;
    var index = sel.isValid ? sel.baseOffset : docLen - 1;
    if (index < 0) index = 0;
    if (index > docLen - 1) index = docLen - 1;
    _voiceInserting = true;
    try {
      _quill.replaceText(
        index,
        0,
        t,
        TextSelection.collapsed(offset: index + t.length),
      );
    } finally {
      _voiceInserting = false;
    }
    if (mounted) setState(() {});
  }

  Map<String, dynamic> _optionsSnapshot() {
    return {
      'kind': _kind,
      'title': _titleCtrl.text,
      'schedule_at': _scheduleAt?.toIso8601String(),
      'remind_at': _remindAt?.toIso8601String(),
      'recur_freq': _recurFreq,
      'recur_byday': _recurByday,
      'recur_until': _recurUntil?.toIso8601String(),
      'recur_count': _recurCount,
      'recur_end': _recurEndMode,
      'remind_offset_min': _remindOffsetMin,
      'listed': _kind == kNoteKindInsight || _listed,
      'schedule_enabled': _scheduleEnabled,
      'city': _cityCtrl.text.trim(),
    };
  }

  void _applyNoteOptions(Map<String, dynamic> args) {
    setState(() {
      if (args.containsKey('kind')) {
        final normalized = normalizeNoteKind('${args['kind']}');
        if (normalized != null) {
          _kind = normalized;
          if (normalized == kNoteKindInsight) {
            _listed = true;
          }
          if (normalized == kNoteKindPractice) {
            _ensurePracticeSchedule();
          } else {
            _scheduleEnabled = false;
            _clearScheduleFields();
          }
        }
      }
      if (args.containsKey('schedule_enabled') && _isPractice) {
        // 践行强制排期：忽略关闭排期的指令
        _ensurePracticeSchedule();
      }
      if (args.containsKey('title')) {
        _titleCtrl.text = '${args['title']}';
      }
      if (args.containsKey('schedule_at')) {
        final raw = args['schedule_at'];
        if (raw == null || '$raw'.trim().isEmpty) {
          _scheduleAt = null;
        } else {
          _scheduleAt = DateTime.tryParse('$raw')?.toLocal();
        }
      }
      if (args.containsKey('remind_at')) {
        final raw = args['remind_at'];
        if (raw == null || '$raw'.trim().isEmpty) {
          _remindAt = null;
          if (_scheduleActive) {
            _remindOffsetMin = -1;
          }
        } else {
          final parsed = sanitizeFutureRemind(DateTime.tryParse('$raw')?.toLocal());
          _remindAt = parsed;
          if (parsed == null && _scheduleActive) {
            _remindOffsetMin = -1;
          }
        }
      }
      if (args.containsKey('recur_freq')) {
        _recurFreq = normalizeRecurFreq('${args['recur_freq']}');
        if (_recurFreq == kRecurWeekly &&
            _scheduleAt != null &&
            (_recurByday == null || _recurByday!.isEmpty)) {
          _recurByday = weekdayToByDay(_scheduleAt!);
        }
        if (_recurFreq == kRecurOnce) {
          _recurByday = null;
          _recurUntil = null;
          _recurCount = null;
          _recurEndMode = 'never';
        }
      }
      if (args.containsKey('recur_byday')) {
        final b = '${args['recur_byday']}'.trim().toUpperCase();
        _recurByday = b.isEmpty ? null : b;
      }
      final hasUntil = args.containsKey('recur_until');
      final hasCount = args.containsKey('recur_count');
      if (hasUntil) {
        final raw = args['recur_until'];
        if (raw == null || '$raw'.trim().isEmpty) {
          _recurUntil = null;
          if (!hasCount) {
            _recurEndMode = 'never';
            _recurCount = null;
          }
        } else {
          _recurUntil = DateTime.tryParse('$raw')?.toLocal();
          _recurCount = null;
          _recurEndMode = 'until';
        }
      }
      if (hasCount) {
        final raw = args['recur_count'];
        if (raw == null || '$raw'.trim().isEmpty) {
          _recurCount = null;
          _recurCountCtrl.clear();
          if (!hasUntil) {
            _recurEndMode = 'never';
            _recurUntil = null;
          }
        } else {
          final c = raw is int ? raw : int.tryParse('$raw');
          _recurCount = c;
          _recurCountCtrl.text = c == null ? '' : '$c';
          _recurUntil = null;
          _recurEndMode = (c != null && c > 0) ? 'count' : 'never';
        }
      }
      if (args.containsKey('remind_offset_min')) {
        final o = args['remind_offset_min'];
        final m = o is int ? o : int.tryParse('$o') ?? 0;
        // <0：不提醒；否则为提前分钟数
        _remindOffsetMin = m < 0 ? -1 : m;
        if (_scheduleActive) {
          _remindAt = remindAtFromOffset(_scheduleAt, _remindOffsetMin);
        }
      } else if (_scheduleActive && args.containsKey('schedule_at')) {
        _remindAt = remindAtFromOffset(_scheduleAt, _remindOffsetMin);
      }
      if (_scheduleActive &&
          _remindAt != null &&
          _remindOffsetMin >= 0) {
        final fixed = sanitizeFutureRemind(_remindAt);
        if (fixed == null) {
          _remindOffsetMin = -1;
          _remindAt = null;
        } else {
          _remindAt = fixed;
        }
      }
      if (args.containsKey('listed')) {
        final v = args['listed'];
        final on = v == true || v == 1 || '$v' == 'true';
        _listed = on;
        if (on && _kind != kNoteKindInsight) {
          _kind = kNoteKindInsight;
        }
      }
      if (_kind == kNoteKindInsight) {
        _listed = true;
      }
      if (args.containsKey('city')) {
        _cityCtrl.text = '${args['city']}';
      }
    });
  }

  /// [strict] 为点「保存」：校验失败则提示且不落库。
  /// 返回时 [strict]=false：有内容则尽力保存，空草稿直接丢弃。
  Future<bool> _persist({required bool strict}) async {
    if (_saving) return false;
    final plain = bodyPlain(_quill);
    var title = _titleCtrl.text.trim();
    final body = bodyToStorage(_quill);

    if (plain.isEmpty && title.isEmpty && _existing == null) {
      // 全新空草稿：不落库
      return true;
    }
    if (plain.isEmpty && title.isEmpty && _existing != null) {
      // 已有笔记被清空：严格模式拦，返回仍保存空正文
      if (strict) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('写点内容再$_primaryActionLabel')),
        );
        return false;
      }
    }

    if (strict) {
      if (_titleRequired && title.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '感悟必须填写标题',
            ),
          ),
        );
        return false;
      }
      if (_isPractice) {
        _ensurePracticeSchedule();
        if (_scheduleAt == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('践行必须排期，请设置日程时间')),
          );
          return false;
        }
      }
      if (plain.isEmpty && title.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('写点内容再$_primaryActionLabel')),
        );
        return false;
      }
    } else if (title.isEmpty) {
      title = suggestNoteTitle(
        title: '',
        body: body,
        fallback: _kindNoun,
      );
    }

    final freq = _scheduleActive ? _recurFreq : kRecurOnce;
    String? byday;
    DateTime? until;
    int? count;
    var offset = 0;
    DateTime? remind = _remindAt;
    DateTime? schedule = _scheduleAt;
    DateTime? scheduleEnd = _scheduleEndAt;
    var allDay = _allDay;

    if (_scheduleActive) {
      if (allDay && schedule != null) {
        schedule = normalizeAllDayStart(schedule);
        scheduleEnd = scheduleEnd == null
            ? normalizeAllDayEndExclusive(schedule)
            : normalizeAllDayEndExclusive(
                scheduleEnd.subtract(const Duration(minutes: 1)),
              );
        if (!scheduleEnd.isAfter(schedule)) {
          scheduleEnd = normalizeAllDayEndExclusive(schedule);
        }
      }
      if (schedule != null &&
          scheduleEnd != null &&
          !scheduleEnd.isAfter(schedule)) {
        scheduleEnd = schedule.add(const Duration(hours: 1));
      }
      offset = _remindOffsetMin < 0 ? -1 : _remindOffsetMin;
      remind = schedule == null ? null : remindAtFromOffset(schedule, offset);
      if (freq == kRecurWeekly) {
        byday = (_recurByday?.isNotEmpty == true)
            ? _recurByday
            : (schedule != null ? weekdayToByDay(schedule) : 'MO');
      }
      if (isRecurringFreq(freq)) {
        if (_recurEndMode == 'until') {
          until = _recurUntil;
          count = null;
        } else if (_recurEndMode == 'count') {
          count = _recurCount;
          until = null;
        } else {
          until = null;
          count = null;
        }
      }
    } else {
      schedule = null;
      scheduleEnd = null;
      allDay = false;
      remind = null;
      byday = null;
      until = null;
      count = null;
      offset = 0;
    }

    PracticeEditScope? editScope;
    final editingRecurring = _existing != null &&
        _isPractice &&
        isRecurringFreq(_existing!.recurFreq) &&
        (_occurrenceAt ?? _existing!.scheduleAt) != null;
    if (editingRecurring) {
      editScope = await showPracticeScopeDialog(
        context,
        title: '保存重复践行',
        actionLabel: '保存',
      );
      if (editScope == null || !mounted) return false;
    }

    final store = context.read<AppStore>();
    final uid = AuthService.instance.currentUser?.id ?? '';
    _saving = true;
    try {
      Future<void> task() async {
        var cover = _kind == kNoteKindInsight && !_isChapter
            ? _coverUrl.trim()
            : '';
        if (_kind == kNoteKindInsight &&
            !_isChapter &&
            _coverLocalBytes != null &&
            _coverLocalBytes!.isNotEmpty) {
          if (uid.isEmpty) throw StateError('请先登录');
          final uploaded = await _ensureCoverUploaded(uid);
          if (uploaded != null && uploaded.isNotEmpty) {
            cover = uploaded;
            _coverUrl = cover;
            _coverLocalBytes = null;
          }
        }
        if (_kind != kNoteKindInsight || _isChapter) {
          cover = '';
        }

        if (_existing == null) {
          final id = await store.addNote(
            kind: _kind,
            title: title,
            body: body,
            format: kNoteFormatQuill,
            scheduleAt: schedule,
            scheduleEndAt: scheduleEnd,
            allDay: allDay,
            remindAt: remind,
            recurFreq: freq == kRecurOnce ? '' : freq,
            recurByday: byday,
            recurUntil: until,
            recurCount: count,
            remindOffsetMin: offset,
            city: _isChapter ? '' : _cityCtrl.text.trim(),
            coverUrl: cover,
            coverThumbUrl: '',
            parentUuid: _parentUuid,
          );
          final created = await store.db.noteById(id);
          if (created != null) _existing = created;
          if (_kind == kNoteKindInsight && created != null) {
            await store.setNoteListing(noteId: created.id, listed: true);
            _listed = true;
          }
        } else if (editScope != null) {
          await store.savePracticeWithScope(
            id: _existing!.id,
            scope: editScope,
            occurrenceAt: _occurrenceAt ?? _existing!.scheduleAt!,
            title: title,
            body: body,
            format: kNoteFormatQuill,
            scheduleAt: schedule!,
            scheduleEndAt: scheduleEnd,
            allDay: allDay,
            recurFreq: freq == kRecurOnce ? '' : freq,
            recurByday: byday,
            recurUntil: until,
            recurCount: count,
            remindOffsetMin: offset,
            remindAt: remind,
          );
        } else {
          await store.saveNote(
            id: _existing!.id,
            kind: _kind,
            title: title,
            body: body,
            format: kNoteFormatQuill,
            scheduleAt: schedule,
            clearScheduleAt: schedule == null,
            scheduleEndAt: scheduleEnd,
            clearScheduleEndAt: scheduleEnd == null,
            allDay: allDay,
            remindAt: remind,
            clearRemindAt: remind == null,
            recurFreq: freq == kRecurOnce ? '' : freq,
            recurByday: byday,
            clearRecurByday: byday == null,
            recurUntil: until,
            clearRecurUntil: until == null,
            recurCount: count,
            clearRecurCount: count == null,
            remindOffsetMin: offset,
            city: _isChapter ? '' : _cityCtrl.text.trim(),
            coverUrl: cover,
            coverThumbUrl: '',
            clearCoverUrl: _kind != kNoteKindInsight || _isChapter,
            clearCoverThumbUrl: true,
            parentUuid: _parentUuid,
          );
          if (_kind == kNoteKindInsight) {
            await store.setNoteListing(noteId: _existing!.id, listed: true);
            _listed = true;
          } else if (_existing!.isListed) {
            await store.setNoteListing(noteId: _existing!.id, listed: false);
            _listed = false;
          }
        }
        if (_kind == kNoteKindInsight) {
          await store.refreshMarketplace();
        }
      }

      if (!mounted) {
        await task();
      } else {
        final msg = (_kind == kNoteKindInsight &&
                _coverLocalBytes != null &&
                _coverLocalBytes!.isNotEmpty)
            ? '正在上传封面、发布…'
            : _busyMessage;
        await runBusy(context, message: msg, task: task);
      }
      // 采基线前同步 listed，避免文章/谏言保存后仍判脏
      _captureBaseline();
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$_primaryActionLabel失败：$e')),
        );
      }
      return false;
    } finally {
      _saving = false;
    }
  }

  Future<void> _save() async {
    // 仅「已落库且内容未改」可跳过；新草稿（含分享/安排 seed）必须落库。
    if (!_isDirty && _existing != null) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final ok = await _persist(strict: true);
    // 成功后一律 pop；跳转到阅读「我的」等深层 Tab 切换暂不做。
    if (ok && mounted) Navigator.of(context).pop();
  }

  /// 离开守卫：空草稿 / 未改动直接走；否则询问是否保存。
  Future<bool> _confirmLeave() async {
    if (_saving) return false;
    final plain = bodyPlain(_quill);
    final title = _titleCtrl.text.trim();
    if (plain.isEmpty && title.isEmpty && _existing == null) {
      return true;
    }
    if (!_isDirty) return true;

    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return AlertDialog(
          content: Text(
            '离开当前$_kindNoun可能丢失\n是否$_primaryActionLabel？',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'yes'),
              child: const Text('是'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'no'),
              child: const Text('否'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'back'),
              child: const Text('返回'),
            ),
          ],
        );
      },
    );
    if (choice == 'yes') {
      return await _persist(strict: true);
    }
    if (choice == 'no') return true;
    return false;
  }

  Widget _chaptersSection(BuildContext context) {
    final store = context.watch<AppStore>();
    final parentUuid = _existing?.uuid ?? '';
    final chapters =
        parentUuid.isEmpty ? const <Note>[] : store.chaptersOf(parentUuid);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              onPressed: _aiBusy
                  ? null
                  : () async {
                      if (_existing == null || parentUuid.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('请先保存感悟，再添加章节')),
                        );
                        return;
                      }
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => NoteEditorPage(
                            initialKind: kNoteKindInsight,
                            initialParentUuid: parentUuid,
                          ),
                        ),
                      );
                      if (mounted) setState(() {});
                    },
              child: const Text('添加章节'),
            ),
            if (chapters.isNotEmpty)
              OutlinedButton(
                onPressed: _aiBusy
                    ? null
                    : () => setState(() => _tocOpen = !_tocOpen),
                child: Text(_tocOpen ? '收起目录' : '目录（${chapters.length}）'),
              ),
          ],
        ),
        if (_tocOpen && chapters.isNotEmpty) ...[
          const SizedBox(height: 8),
          ...List.generate(chapters.length, (i) {
            final c = chapters[i];
            return ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                radius: 12,
                child: Text('${i + 1}', style: const TextStyle(fontSize: 11)),
              ),
              title: Text(c.displayTitle),
              onTap: _aiBusy
                  ? null
                  : () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => NoteEditorPage(
                            noteId: c.id,
                            initialKind: kNoteKindInsight,
                            initialParentUuid: parentUuid,
                          ),
                        ),
                      );
                      if (mounted) setState(() {});
                    },
            );
          }),
          const SizedBox(height: 4),
          Text(
            '有章节时，本篇正文可作为简介 / 序言。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }

  /// 与阅读页 `.reader-cover` / CoverImage 16:9 一致，所见即所得。
  Widget _coverPicker(ColorScheme cs) {
    final url = _coverUrl.trim();
    final local = _coverLocalBytes;
    final hasCover =
        (local != null && local.isNotEmpty) || url.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '封面（先本地预览，发布时上传；不超过 5MB）',
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: 6),
        Material(
          color: const Color(0xFFF0F0F0),
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _aiBusy ? null : _pickCover,
            child: !hasCover
                ? const AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.add_photo_alternate_outlined, size: 28),
                          SizedBox(height: 6),
                          Text('添加封面', style: TextStyle(fontSize: 13)),
                        ],
                      ),
                    ),
                  )
                : Stack(
                    children: [
                      CoverImage(
                        url: url,
                        bytes: local,
                        aspectRatio: 16 / 9,
                        borderRadius: 0,
                      ),
                      Positioned(
                        right: 4,
                        bottom: 4,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                                backgroundColor: const Color(0x88000000),
                              ),
                              onPressed: _aiBusy ? null : _pickCover,
                              child: const Text('更换'),
                            ),
                            const SizedBox(width: 4),
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                                backgroundColor: const Color(0x88000000),
                              ),
                              onPressed: _aiBusy
                                  ? null
                                  : () => setState(() {
                                        _coverUrl = '';
                                        _coverLocalBytes = null;
                                      }),
                              child: const Text('清除'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Future<void> _openArticlePreview() async {
    final title = _titleCtrl.text.trim().isEmpty
        ? suggestNoteTitle(
            title: '',
            body: jsonEncode(_quill.document.toDelta().toJson()),
            fallback: '感悟',
          )
        : _titleCtrl.text.trim();
    final previewQuill = QuillController(
      document: Document.fromJson(_quill.document.toDelta().toJson()),
      selection: const TextSelection.collapsed(offset: 0),
      readOnly: true,
    );
    final focus = FocusNode();
    if (!mounted) {
      previewQuill.dispose();
      focus.dispose();
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          appBar: AppBar(
            title: const Text('预览（发布后效果）'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              if (_coverLocalBytes != null ||
                  _coverUrl.trim().isNotEmpty) ...[
                CoverImage(
                  url: _coverUrl.trim(),
                  bytes: _coverLocalBytes,
                  aspectRatio: 16 / 9,
                  borderRadius: 10,
                ),
                const SizedBox(height: 14),
              ],
              Text(
                title,
                style: Theme.of(ctx).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 12),
              QuillEditor.basic(
                focusNode: focus,
                scrollController: ScrollController(),
                configurations: QuillEditorConfigurations(
                  controller: previewQuill,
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
            ],
          ),
        ),
      ),
    );
    previewQuill.dispose();
    focus.dispose();
  }

  Widget _freqChip(String freq, String label) {
    final selected = _recurFreq == freq;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) {
          setState(() {
            _recurFreq = freq;
            if (freq == kRecurWeekly && _scheduleAt != null) {
              _recurByday ??= weekdayToByDay(_scheduleAt!);
            }
            if (freq == kRecurOnce) {
              _recurEndMode = 'never';
              _recurUntil = null;
              _recurCount = null;
            }
          });
        },
      ),
    );
  }

  List<Widget> _scheduleOptions() {
    return [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: const Text('全天'),
        value: _allDay,
        onChanged: (v) {
          setState(() {
            _allDay = v;
            if (_scheduleAt != null) {
              if (v) {
                _scheduleAt = normalizeAllDayStart(_scheduleAt!);
                _scheduleEndAt = normalizeAllDayEndExclusive(_scheduleAt!);
              } else {
                _scheduleAt = DateTime(
                  _scheduleAt!.year,
                  _scheduleAt!.month,
                  _scheduleAt!.day,
                  9,
                );
                _scheduleEndAt = _scheduleAt!.add(const Duration(hours: 1));
              }
              _remindAt = remindAtFromOffset(_scheduleAt, _remindOffsetMin);
            }
          });
        },
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text(_allDay ? '开始日期' : '开始时间'),
        subtitle: Text(
          _scheduleAt == null
              ? '未设置'
              : (_allDay ? ymd(_scheduleAt!) : ymdHm(_scheduleAt!)),
        ),
        trailing: TextButton(
          onPressed: () => _pickDateTime(schedule: true),
          child: const Text('选择'),
        ),
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text(_allDay ? '结束日期' : '结束时间'),
        subtitle: Text(
          _scheduleEndAt == null
              ? '未设置'
              : (_allDay
                  ? ymd(_scheduleEndAt!.subtract(const Duration(minutes: 1)))
                  : ymdHm(_scheduleEndAt!)),
        ),
        trailing: TextButton(
          onPressed: () => _pickDateTime(schedule: true, end: true),
          child: const Text('选择'),
        ),
      ),
      const SizedBox(height: 4),
      Text('重复', style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 4),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _freqChip(kRecurOnce, '一次性'),
            _freqChip(kRecurDaily, '每天'),
            _freqChip(kRecurWeekly, '每周'),
            _freqChip(kRecurMonthly, '每月'),
            _freqChip(kRecurYearly, '每年'),
          ],
        ),
      ),
      if (_recurFreq == kRecurWeekly) ...[
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          children: List.generate(7, (i) {
            final code = kRecurByDayCodes[i];
            const labels = ['一', '二', '三', '四', '五', '六', '日'];
            final selected = (_recurByday ??
                    (_scheduleAt != null
                        ? weekdayToByDay(_scheduleAt!)
                        : 'MO')) ==
                code;
            return ChoiceChip(
              label: Text('周${labels[i]}'),
              selected: selected,
              onSelected: (_) => setState(() => _recurByday = code),
            );
          }),
        ),
      ],
      if (isRecurringFreq(_recurFreq)) ...[
        const SizedBox(height: 8),
        Text('结束', style: Theme.of(context).textTheme.labelLarge),
        RadioListTile<String>(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('永不'),
          value: 'never',
          groupValue: _recurEndMode,
          onChanged: (v) => setState(() {
            _recurEndMode = v!;
            _recurUntil = null;
            _recurCount = null;
          }),
        ),
        RadioListTile<String>(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(
            _recurUntil == null
                ? '结束日期'
                : '结束日期 · ${ymd(_recurUntil!)}',
          ),
          value: 'until',
          groupValue: _recurEndMode,
          onChanged: (v) async {
            setState(() => _recurEndMode = v!);
            await _pickRecurUntil();
          },
          secondary: TextButton(
            onPressed: _pickRecurUntil,
            child: const Text('选日期'),
          ),
        ),
        RadioListTile<String>(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Row(
            children: [
              const Text('重复次数'),
              const SizedBox(width: 12),
              SizedBox(
                width: 64,
                child: TextField(
                  controller: _recurCountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: '次',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (s) {
                    final c = int.tryParse(s.trim());
                    setState(() {
                      _recurEndMode = 'count';
                      _recurCount = c;
                      _recurUntil = null;
                    });
                  },
                ),
              ),
            ],
          ),
          value: 'count',
          groupValue: _recurEndMode,
          onChanged: (v) => setState(() {
            _recurEndMode = v!;
            _recurUntil = null;
            _recurCount ??= 10;
            _recurCountCtrl.text = '${_recurCount!}';
          }),
        ),
      ],
      ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: const Text('提醒'),
        subtitle: Text(formatRemindOffset(_remindOffsetMin)),
        trailing: TextButton(
          onPressed: _pickRemindOffset,
          child: const Text('选择'),
        ),
      ),
    ];
  }

  NoteDraftGetters get _draftGetters => (
        title: () => _titleCtrl.text,
        plain: () => bodyPlain(_quill),
        deltaJson: () => jsonEncode(_quill.document.toDelta().toJson()),
        optionsJson: () => jsonEncode(_optionsSnapshot()),
      );

  NoteDraftSetters get _draftSetters => (
        setTitle: (t) {
          _titleCtrl.text = t;
          setState(() {});
        },
        replacePlain: (plain) {
          replaceWithPlain(_quill, sanitizeAiPlainText(plain));
          setState(() {});
        },
        appendPlain: (plain) {
          appendWithPlain(_quill, sanitizeAiPlainText(plain));
          setState(() {});
        },
        replaceDelta: (delta) {
          replaceWithDeltaJson(_quill, delta);
          setState(() {});
        },
        applyFormat: (ops) {
          applyDraftFormat(_quill, ops);
          setState(() {});
        },
        setOptions: _applyNoteOptions,
      );

  void _openAiAssistant() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFF7F7F8),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        final h = MediaQuery.of(ctx).size.height;
        return SizedBox(
          height: h * 0.78,
          child: SafeArea(
            top: false,
            child: NoteAiPanel(
              refKey: _aiRefKey,
              onClose: () => Navigator.of(ctx).pop(),
              onBusyChanged: (v) {
                if (mounted) setState(() => _aiBusy = v);
              },
              getters: _draftGetters,
              setters: _draftSetters,
            ),
          ),
        );
      },
    );
  }

  void _forkToKind(String kind) {
    final title = _titleCtrl.text;
    final body = bodyToStorage(_quill);
    final scheduleAt = kind == kNoteKindPractice
        ? DateTime.now().add(const Duration(hours: 1))
        : null;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NoteEditorPage(
          initialKind: kind,
          initialScheduleAt: scheduleAt,
          seedTitle: title,
          seedBody: body,
          seedFormat: kStoredQuill,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final cs = Theme.of(context).colorScheme;

    return WillPopScope(
      onWillPop: _confirmLeave,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _isChapter
                ? (_existing == null ? '新章节' : '编辑章节')
                : (_existing == null ? '新$_kindNoun' : '编辑$_kindNoun'),
          ),
          actions: [
            if (_kind == kNoteKindInsight && !_isChapter)
              TextButton(
                onPressed: _aiBusy ? null : _openArticlePreview,
                child: const Text('预览'),
              ),
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: FilledButton(
                onPressed: _aiBusy ? null : _save,
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                child: Text(_primaryActionLabel),
              ),
            ),
          ],
        ),
        body: Column(
        children: [
          Expanded(
            child: AbsorbPointer(
              absorbing: _aiBusy,
              child: Opacity(
                opacity: _aiBusy ? 0.55 : 1,
                child: CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      sliver: SliverList(
                        delegate: SliverChildListDelegate([
                          TextField(
                            controller: _titleCtrl,
                            readOnly: _aiBusy,
                            decoration: InputDecoration(
                              hintText: _titlePlaceholder,
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                          if (_kind == kNoteKindInsight && !_isChapter) ...[
                            const SizedBox(height: 8),
                            _coverPicker(cs),
                            const SizedBox(height: 8),
                            _chaptersSection(context),
                          ],
                          // 践行一律排期：直接展示时间/重复/提醒（无「不排期」开关）
                          if (_isPractice) ...[
                            const SizedBox(height: 8),
                            ..._scheduleOptions(),
                          ],
                          const SizedBox(height: 8),
                        ]),
                      ),
                    ),
                    SliverPersistentHeader(
                      pinned: true,
                      delegate: _EditorToolbarHeader(
                        height: 52,
                        child: Material(
                          color: Theme.of(context).scaffoldBackgroundColor,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
                            child: Row(
                              children: [
                                Expanded(
                                  child: QuillToolbar.simple(
                                    configurations:
                                        QuillSimpleToolbarConfigurations(
                                      controller: _quill,
                                      multiRowsDisplay: false,
                                      showFontFamily: false,
                                      showInlineCode: false,
                                      showColorButton: false,
                                      showBackgroundColorButton: false,
                                      showCodeBlock: false,
                                      showQuote: false,
                                      showLink: false,
                                      showSearchButton: false,
                                      showSubscript: false,
                                      showSuperscript: false,
                                      showStrikeThrough: false,
                                      showUnderLineButton: false,
                                      showListNumbers: true,
                                      showListBullets: true,
                                      showListCheck: false,
                                      showIndent: false,
                                      showAlignmentButtons: true,
                                      showDirection: false,
                                      showHeaderStyle: true,
                                      showFontSize: false,
                                      showBoldButton: true,
                                      showItalicButton: true,
                                      showClearFormat: false,
                                      showUndo: false,
                                      showRedo: false,
                                      showClipboardCut: false,
                                      showClipboardCopy: false,
                                      showClipboardPaste: false,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: '插入图片',
                                  onPressed:
                                      _aiBusy ? null : _insertBodyImage,
                                  icon: const Icon(
                                    Icons.image_outlined,
                                    size: 22,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                      sliver: SliverToBoxAdapter(
                        child: Stack(
                          children: [
                            Container(
                              constraints:
                                  const BoxConstraints(minHeight: 220),
                              decoration: BoxDecoration(
                                border: Border.all(color: cs.outline),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              padding:
                                  const EdgeInsets.fromLTRB(8, 8, 36, 8),
                              child: Builder(
                                builder: (context) {
                                  _quill.readOnly = _aiBusy;
                                  return QuillEditor.basic(
                                    focusNode: _editorFocus,
                                    scrollController: _editorScroll,
                                    configurations:
                                        QuillEditorConfigurations(
                                      controller: _quill,
                                      scrollable: false,
                                      padding: EdgeInsets.zero,
                                      autoFocus: false,
                                      expands: false,
                                      minHeight: 200,
                                      placeholder: _bodyPlaceholder,
                                      embedBuilders: kNoteEmbedBuilders,
                                      customStyles: noteQuillStyles(),
                                    ),
                                  );
                                },
                              ),
                            ),
                            if (!_aiBusy)
                              Positioned(
                                right: 6,
                                bottom: 6,
                                child: NoteMicButton(
                                  key: _micKey,
                                  onText: _insertVoiceText,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // AI 关闭时仍保留「分享为感想 / 安排到践行」；章节编辑无底栏
          if (kAiAssistantEnabled || !_isChapter) ...[
            Divider(height: 1, color: cs.outline),
            Material(
              color: const Color(0xFFF7F7F8),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
                  child: Row(
                    children: [
                      if (kAiAssistantEnabled)
                        InkWell(
                          onTap: _aiBusy ? null : _openAiAssistant,
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.auto_awesome,
                                  size: 18,
                                  color: _aiBusy
                                      ? const Color(0xFFAAAAAA)
                                      : const Color(0xFF111111),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'AI 助手',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: _aiBusy
                                        ? const Color(0xFFAAAAAA)
                                        : const Color(0xFF111111),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      const Spacer(),
                      if (!_isChapter && _kind != kNoteKindInsight)
                        TextButton(
                          onPressed: _aiBusy
                              ? null
                              : () => _forkToKind(kNoteKindInsight),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding:
                                const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: const Text('分享为感想'),
                        ),
                      if (!_isChapter && _kind != kNoteKindPractice)
                        TextButton(
                          onPressed: _aiBusy
                              ? null
                              : () => _forkToKind(kNoteKindPractice),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding:
                                const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: const Text('安排到践行'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    ),
    );
  }
}

class _EditorToolbarHeader extends SliverPersistentHeaderDelegate {
  _EditorToolbarHeader({required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
          border: Border(
            bottom: BorderSide(
              color: Theme.of(context).dividerColor,
              width: overlapsContent ? 0.5 : 0,
            ),
          ),
        ),
        child: child,
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _EditorToolbarHeader oldDelegate) {
    return oldDelegate.height != height || oldDelegate.child != child;
  }
}
