import 'package:flutter/foundation.dart';

import '../auth/auth_models.dart';
import '../auth/auth_service.dart';
import '../billing/bill_models.dart';
import '../billing/billing_service.dart';
import '../data/app_database.dart';
import '../domain/default_practices.dart';
import '../domain/models.dart';
import '../domain/note_recur.dart';
import '../domain/note_title.dart';
import '../domain/practice_completion.dart';
import '../domain/recur_exceptions.dart';
import '../reminders/reminder_service.dart';
import '../social/social_api.dart';
import '../sync/sync_service.dart';
import '../sync/sync_settings.dart';
import '../ui/format.dart';

class AppStore extends ChangeNotifier {
  AppStore({
    AppDatabase? db,
    ReminderService? reminders,
    BillingService? billing,
    AuthService? auth,
  })  : _db = db ?? AppDatabase.instance,
        _reminders = reminders ?? ReminderService.instance,
        _billing = billing ?? BillingService(),
        _auth = auth ?? AuthService.instance;

  final AppDatabase _db;
  final ReminderService _reminders;
  final BillingService _billing;
  final AuthService _auth;

  bool loading = true;
  String? error;
  List<Property> properties = [];
  List<DueItem> pending = [];
  List<Note> notes = [];
  List<ArticleReadRecord> articleReads = [];

  /// 市集房源 / 文章。
  List<MarketplaceListing> marketplace = [];
  List<MarketplaceArticle> marketplaceArticles = [];
  bool marketplaceLoading = false;
  String? marketplaceError;
  String marketplaceCity = '';
  bool marketplaceCityReady = false;

  BillingService get billing => _billing;
  AppDatabase get db => _db;
  AuthService get auth => _auth;

  bool get isLandlord => _auth.isLandlord;
  bool get isGuest => _auth.isGuest;
  AuthUser? get user => _auth.currentUser;

  /// 近期阅读本机桶：仅登录用户的 userId。
  String get _readsScope {
    final id = user?.id.trim() ?? '';
    return id.isEmpty ? AppDatabase.kArticleReadScopeGuest : id;
  }

  Future<void> bootstrap() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      await _reminders.init();
      await SyncSettings.instance.load();
      await _auth.loadSession();
      await reload();
      if (isGuest) {
        // ignore: unawaited_futures
        Future<void>.delayed(const Duration(seconds: 1), refreshMarketplace);
      } else {
        // 打开即拉当前用户云端缓存（增量/全量）
        await refreshMyCache();
        await syncArticleReadsFromCloud();
        await ensureDefaultPractices();
      }
    } catch (e) {
      error = e.toString();
      loading = false;
      notifyListeners();
    }
  }

  /// 拉取当前登录用户云端数据覆盖本地缓存（市集不走这里）。
  Future<SyncReport> refreshMyCache({
    bool forceFull = false,
    void Function(String message)? onProgress,
  }) async {
    if (!_auth.isLandlord) {
      return SyncReport(error: 'sync_disabled');
    }
    final report = await SyncService(db: _db).refreshMyCache(
      forceFull: forceFull,
      onProgress: onProgress,
    );
    if (report.ok) {
      onProgress?.call('刷新界面…');
      await reload();
    }
    return report;
  }

  /// 本地业务写入后按行直推 Neon；失败抛错（需联网）。
  Future<void> _publish(List<SyncRef> refs) async {
    if (!_auth.isLandlord) return;
    if (refs.isEmpty) return;
    final report = await SyncService(db: _db).pushLocalRows(refs);
    if (!report.ok) {
      throw StateError(report.error ?? '上传失败，请检查网络后重试');
    }
  }

  Future<void> _publishLease(int leaseId) async {
    final sync = SyncService(db: _db);
    await _publish(await sync.refsForLease(leaseId));
  }

  Future<void> _publishPeriod(int periodId) async {
    final sync = SyncService(db: _db);
    final period = await _db.getPeriod(periodId);
    final refs = await sync.refsForPeriod(periodId);
    if (period != null) {
      refs.addAll(await sync.refsForLease(period.leaseId));
    }
    await _publish(refs);
  }

  Future<void> reload() async {
    if (isGuest) {
      properties = [];
      pending = [];
      notes = [];
      articleReads = [];
      loading = false;
      error = null;
      notifyListeners();
      return;
    }
    // 房产/账期数据仍保留在本地库（兼容旧版同步），UI 不再展示；提醒只排笔记。
    properties = await _db.listProperties();
    pending = const [];
    notes = await _db.listNotes();
    await _demoteUnscheduledPractices();
    articleReads = await _db.listArticleReads(scope: _readsScope);
    await _reminders.reschedule(const [], notes: notes);
    loading = false;
    error = null;
    notifyListeners();
  }

  /// 云端若仍残留「未排期践行」，降为念头进念池（不递归 reload）。
  Future<void> _demoteUnscheduledPractices() async {
    final bad = notes.where((n) => n.isUnscheduledPractice).toList();
    if (bad.isEmpty) return;
    final refs = <SyncRef>[];
    for (final n in bad) {
      await _db.updateNote(
        id: n.id,
        kind: kNoteKindThought,
        clearScheduleAt: true,
        clearRemindAt: true,
        recurFreq: '',
        clearRecurByday: true,
        clearRecurUntil: true,
        clearRecurCount: true,
        remindOffsetMin: 0,
      );
      refs.add((table: 'notes', id: n.id));
    }
    try {
      await _publish(refs);
    } catch (_) {
      // 离线时先改本地；下次同步再推
    }
    notes = await _db.listNotes();
  }

  /// 登录用户：拉云端近期阅读覆盖本机用户缓存；游客跳过。
  Future<void> syncArticleReadsFromCloud() async {
    final uid = user?.id.trim() ?? '';
    if (uid.isEmpty) return;
    try {
      final cloud = await SocialApi.instance.fetchMyArticleReads();
      await _db.replaceUserArticleReads(userId: uid, items: cloud);
      articleReads = await _db.listArticleReads(scope: uid);
      notifyListeners();
    } catch (_) {
      /* 离线用本机用户缓存 */
    }
  }

  Future<void> refreshMarketplace({String? city}) async {
    if (city != null) {
      marketplaceCity = city.trim();
      marketplaceCityReady = true;
    }
    marketplaceLoading = true;
    marketplaceError = null;
    notifyListeners();
    try {
      final sync = SyncService(db: _db);
      final articles = await sync.fetchListedArticles(
        city: marketplaceCityReady ? marketplaceCity : null,
      );
      marketplace = [];
      marketplaceArticles = articles;
      marketplaceError = null;
    } catch (e) {
      marketplaceError = e.toString();
      // 保留旧列表，避免拉失败时把已有封面卡片清空
    } finally {
      marketplaceLoading = false;
      notifyListeners();
    }
  }

  /// 注册/登录成功后：可选认领本机旧数据，再全量拉取。
  Future<void> onLoggedIn({bool claimLocalData = false}) async {
    if (claimLocalData) {
      final report = await SyncService(db: _db).uploadAllLocal();
      if (!report.ok) {
        throw StateError(report.error ?? '认领本机数据上传失败');
      }
    } else if (await _db.hasLocalBusinessData()) {
      // 不认领则清空，避免旧 owner 数据混进新账号
      await _db.clearBusinessData();
    }
    await reload();
    await refreshMyCache(forceFull: true);
    // 不把游客本机阅读迁上云；只拉该账号云端阅读
    await syncArticleReadsFromCloud();
    await ensureDefaultPractices();
    notifyListeners();
  }

  Future<void> logout() async {
    await _auth.logout();
    await _db.clearBusinessData();
    properties = [];
    pending = [];
    notes = [];
    articleReads = [];
    notifyListeners();
    await refreshMarketplace();
  }

  Future<List<Note>> notesOf({String? kind}) => _db.listNotes(kind: kind);

  Future<int> addNote({
    required String kind,
    String title = '',
    required String body,
    String format = kNoteFormatPlain,
    DateTime? scheduleAt,
    DateTime? scheduleEndAt,
    bool allDay = false,
    DateTime? remindAt,
    String recurFreq = '',
    int recurInterval = 1,
    String? recurByday,
    DateTime? recurUntil,
    int? recurCount,
    int remindOffsetMin = 0,
    RecurExceptions recurExceptions = RecurExceptions.empty,
    String city = '',
    String coverUrl = '',
    String coverThumbUrl = '',
    String? parentUuid,
    int? sortOrder,
    List<String> sourceNoteUuids = const [],
    Map<String, dynamic>? defaultCatalogSnap,
  }) async {
    final resolved = resolveNoteTitleForSave(
      kind: kind,
      title: title,
      body: body,
    );
    var so = sortOrder ?? 0;
    if (sortOrder == null &&
        parentUuid != null &&
        parentUuid.trim().isNotEmpty) {
      final sibs = notes.where(
        (n) =>
            n.kind == kNoteKindInsight &&
            (n.parentUuid ?? '') == parentUuid.trim(),
      );
      var maxSo = 0;
      for (final s in sibs) {
        if (s.sortOrder > maxSo) maxSo = s.sortOrder;
      }
      so = maxSo + 1;
    }
    final id = await _db.insertNote(
      kind: kind,
      title: resolved,
      body: body,
      format: format,
      scheduleAt: scheduleAt,
      scheduleEndAt: scheduleEndAt,
      allDay: allDay,
      remindAt: remindAt,
      recurFreq: recurFreq,
      recurInterval: recurInterval,
      recurByday: recurByday,
      recurUntil: recurUntil,
      recurCount: recurCount,
      remindOffsetMin: remindOffsetMin,
      recurExceptions: recurExceptions,
      city: city,
      coverUrl: coverUrl,
      coverThumbUrl: coverThumbUrl,
      parentUuid: parentUuid,
      sortOrder: so,
      sourceNoteUuids: sourceNoteUuids,
      defaultCatalogSnap: defaultCatalogSnap,
    );
    await _publish([(table: 'notes', id: id)]);
    await reload();
    return id;
  }

  Future<void> saveNote({
    required int id,
    String? kind,
    String? title,
    String? body,
    String? format,
    DateTime? scheduleAt,
    bool clearScheduleAt = false,
    DateTime? scheduleEndAt,
    bool clearScheduleEndAt = false,
    bool? allDay,
    DateTime? remindAt,
    bool clearRemindAt = false,
    String? recurFreq,
    int? recurInterval,
    String? recurByday,
    bool clearRecurByday = false,
    DateTime? recurUntil,
    bool clearRecurUntil = false,
    int? recurCount,
    bool clearRecurCount = false,
    int? remindOffsetMin,
    RecurExceptions? recurExceptions,
    String? city,
    String? coverUrl,
    bool clearCoverUrl = false,
    String? coverThumbUrl,
    bool clearCoverThumbUrl = false,
    String? parentUuid,
    bool clearParentUuid = false,
    int? sortOrder,
    List<String>? sourceNoteUuids,
    Map<String, dynamic>? defaultCatalogSnap,
    bool clearDefaultCatalogSnap = false,
    bool clearCompletedAt = false,
  }) async {
    final existing = await _db.noteById(id);
    final nextKind = kind ?? existing?.kind ?? kNoteKindThought;
    final nextBody = body ?? existing?.body ?? '';
    final nextTitle = title != null
        ? resolveNoteTitleForSave(
            kind: nextKind,
            title: title,
            body: nextBody,
          )
        : title;
    await _db.updateNote(
      id: id,
      kind: kind,
      title: nextTitle,
      body: body,
      format: format,
      scheduleAt: scheduleAt,
      clearScheduleAt: clearScheduleAt,
      scheduleEndAt: scheduleEndAt,
      clearScheduleEndAt: clearScheduleEndAt,
      allDay: allDay,
      remindAt: remindAt,
      clearRemindAt: clearRemindAt,
      recurFreq: recurFreq,
      recurInterval: recurInterval,
      recurByday: recurByday,
      clearRecurByday: clearRecurByday,
      recurUntil: recurUntil,
      clearRecurUntil: clearRecurUntil,
      recurCount: recurCount,
      clearRecurCount: clearRecurCount,
      remindOffsetMin: remindOffsetMin,
      recurExceptions: recurExceptions,
      city: city,
      coverUrl: coverUrl,
      clearCoverUrl: clearCoverUrl,
      coverThumbUrl: coverThumbUrl,
      clearCoverThumbUrl: clearCoverThumbUrl,
      parentUuid: parentUuid,
      clearParentUuid: clearParentUuid,
      sortOrder: sortOrder,
      sourceNoteUuids: sourceNoteUuids,
      defaultCatalogSnap: defaultCatalogSnap,
      clearDefaultCatalogSnap: clearDefaultCatalogSnap,
      clearCompletedAt: clearCompletedAt,
    );
    await _publish([(table: 'notes', id: id)]);
    await reload();
  }

  /// 删除重复践行的某一作用域。
  Future<void> deletePracticeOccurrence({
    required int id,
    required DateTime occurrenceAt,
    required PracticeEditScope scope,
  }) async {
    final note = await _db.noteById(id);
    if (note == null) return;
    final at = occurrenceAt.isUtc ? occurrenceAt.toLocal() : occurrenceAt;

    if (scope == PracticeEditScope.all || !isRecurringFreq(note.recurFreq)) {
      await removeNote(id);
      return;
    }

    if (scope == PracticeEditScope.thisOnly) {
      final next = note.recurExceptions.withExdate(at);
      await saveNote(id: id, recurExceptions: next);
      return;
    }

    // 此及后续：截断原系列到此次之前
    final untilDay = DateTime(at.year, at.month, at.day)
        .subtract(const Duration(days: 1));
    final untilEnd = DateTime(
      untilDay.year,
      untilDay.month,
      untilDay.day,
      23,
      59,
      59,
      999,
    );
    final start = note.scheduleAt;
    if (start != null) {
      final startLocal = start.isUtc ? start.toLocal() : start;
      if (!startLocal.isBefore(at)) {
        // 从系列起点开始删后续 ≈ 整条
        await removeNote(id);
        return;
      }
    }
    await saveNote(
      id: id,
      recurUntil: untilEnd,
      clearRecurCount: true,
      recurExceptions: note.recurExceptions.truncatedBefore(at),
    );
  }

  /// 按作用域保存重复践行编辑。
  Future<void> savePracticeWithScope({
    required int id,
    required PracticeEditScope scope,
    required DateTime occurrenceAt,
    required String title,
    required String body,
    required String format,
    required DateTime scheduleAt,
    DateTime? scheduleEndAt,
    bool allDay = false,
    String recurFreq = '',
    int recurInterval = 1,
    String? recurByday,
    DateTime? recurUntil,
    int? recurCount,
    int remindOffsetMin = 0,
    DateTime? remindAt,
  }) async {
    final note = await _db.noteById(id);
    if (note == null) return;
    final seriesAt =
        occurrenceAt.isUtc ? occurrenceAt.toLocal() : occurrenceAt;
    final start = scheduleAt.isUtc ? scheduleAt.toLocal() : scheduleAt;
    final end = scheduleEndAt == null
        ? null
        : (scheduleEndAt.isUtc ? scheduleEndAt.toLocal() : scheduleEndAt);

    if (scope == PracticeEditScope.all || !isRecurringFreq(note.recurFreq)) {
      await saveNote(
        id: id,
        title: title,
        body: body,
        format: format,
        scheduleAt: start,
        scheduleEndAt: end,
        clearScheduleEndAt: end == null,
        allDay: allDay,
        recurFreq: recurFreq,
        recurInterval: recurInterval,
        recurByday: recurByday,
        clearRecurByday: recurByday == null,
        recurUntil: recurUntil,
        clearRecurUntil: recurUntil == null,
        recurCount: recurCount,
        clearRecurCount: recurCount == null,
        remindOffsetMin: remindOffsetMin,
        remindAt: remindAt,
        clearRemindAt: remindAt == null,
      );
      return;
    }

    if (scope == PracticeEditScope.thisOnly) {
      final ov = OccurrenceOverride(
        occurrenceAt: seriesAt.toUtc(),
        scheduleAt: start.toUtc(),
        scheduleEndAt: end?.toUtc(),
        allDay: allDay,
        title: title,
        body: body,
      );
      await saveNote(
        id: id,
        recurExceptions: note.recurExceptions.withOverride(ov),
      );
      return;
    }

    // 此及后续：截断旧系列，从此次起新建系列
    final untilDay = DateTime(seriesAt.year, seriesAt.month, seriesAt.day)
        .subtract(const Duration(days: 1));
    final untilEnd = DateTime(
      untilDay.year,
      untilDay.month,
      untilDay.day,
      23,
      59,
      59,
      999,
    );
    final oldStart = note.scheduleAt;
    if (oldStart != null) {
      final os = oldStart.isUtc ? oldStart.toLocal() : oldStart;
      if (!os.isBefore(seriesAt)) {
        await saveNote(
          id: id,
          title: title,
          body: body,
          format: format,
          scheduleAt: start,
          scheduleEndAt: end,
          clearScheduleEndAt: end == null,
          allDay: allDay,
          recurFreq: recurFreq,
          recurInterval: recurInterval,
          recurByday: recurByday,
          clearRecurByday: recurByday == null,
          recurUntil: recurUntil,
          clearRecurUntil: recurUntil == null,
          recurCount: recurCount,
          clearRecurCount: recurCount == null,
          remindOffsetMin: remindOffsetMin,
          remindAt: remindAt,
          clearRemindAt: remindAt == null,
          recurExceptions: RecurExceptions.empty,
        );
        return;
      }
    }
    await saveNote(
      id: id,
      recurUntil: untilEnd,
      clearRecurCount: true,
      recurExceptions: note.recurExceptions.truncatedBefore(seriesAt),
    );
    await addNote(
      kind: note.kind,
      title: title,
      body: body,
      format: format,
      scheduleAt: start,
      scheduleEndAt: end,
      allDay: allDay,
      remindAt: remindAt,
      recurFreq: recurFreq,
      recurInterval: recurInterval,
      recurByday: recurByday,
      recurUntil: recurUntil,
      recurCount: recurCount,
      remindOffsetMin: remindOffsetMin,
    );
  }

  /// 备忘拖拽排序（已弃用 UI；保留 API 兼容）。
  Future<void> reorderMemos(List<int> orderedIds) async {
    if (orderedIds.isEmpty) return;
    for (var i = 0; i < orderedIds.length; i++) {
      await _db.updateNote(id: orderedIds[i], sortOrder: i);
    }
    await _publish([
      for (final id in orderedIds) (table: 'notes', id: id),
    ]);
    await reload();
  }

  /// 备忘置顶 / 取消置顶。
  Future<void> setMemoPinned(int id, {required bool pinned}) async {
    await _db.updateNote(
      id: id,
      pinnedAt: pinned ? DateTime.now().toUtc() : null,
      clearPinnedAt: !pinned,
    );
    await _publish([(table: 'notes', id: id)]);
    await reload();
  }

  bool _seedingDefaults = false;

  Note? _findDefaultPracticeNote(List<Note> notes, DefaultPracticeSlot slot) {
    final key = defaultPracticeSourceKey(slot.id);
    for (final n in notes) {
      if (n.sourceNoteUuids.any((s) => s.trim() == key)) return n;
    }
    final title = slot.title;
    if (title.isEmpty) return null;
    for (final n in notes) {
      if (n.kind == kNoteKindPractice && n.title.trim() == title) return n;
    }
    return null;
  }

  /// 按稳定 id 幂等补齐默认践行；未手改字段同步目录；目录已下线且未手改则删除。
  /// 目录快照存在 notes.default_catalog_snap（云端），不再依赖本机 prefs。
  Future<void> ensureDefaultPractices() async {
    if (_seedingDefaults || isGuest) return;
    final uid = user?.id.trim() ?? '';
    if (uid.isEmpty) return;
    _seedingDefaults = true;
    try {
      var existing = await _db.listNotes();
      final catalogIds = defaultPracticeCatalogIds();

      // 目录已移除 / 从未打标的旧默认条：
      // - 有 orphan default:id：无快照，或快照相对未手改 → 删
      // - 无 default: 标记但标题命中已下线默认标题 → 删（早期种子）
      for (final note in List<Note>.from(existing)) {
        if (note.kind != kNoteKindPractice) continue;
        String? orphanId;
        for (final s in note.sourceNoteUuids) {
          final id = defaultPracticeIdFromSourceKey(s);
          if (id != null && !catalogIds.contains(id)) {
            orphanId = id;
            break;
          }
        }
        final title = note.title.trim();
        final untaggedRetired = orphanId == null &&
            !noteHasDefaultPracticeSourceTag(note.sourceNoteUuids) &&
            kRetiredDefaultPracticeTitles.contains(title);
        if (orphanId == null && !untaggedRetired) continue;

        if (orphanId != null) {
          final snap = note.defaultCatalogSnap;
          if (snap != null) {
            final untouched = isDefaultPracticeUntouched(
              title: note.title,
              body: note.body,
              scheduleAt: note.scheduleAt,
              snap: snap,
            );
            if (!untouched) continue;
          }
        }

        await removeNote(note.id);
      }
      existing = await _db.listNotes();
      // 用户软删过的默认条（仍带 default:id）不再自动补回
      final dismissedIds = await _db.deletedDefaultPracticeIds();

      for (final slot in kDefaultPracticeSlots) {
        final catalog = slot.syncSnapshot();
        final sourceKey = defaultPracticeSourceKey(slot.id);
        final note = _findDefaultPracticeNote(existing, slot);
        if (note == null) {
          if (dismissedIds.contains(slot.id)) continue;
          final at = defaultPracticeStart(slot).toUtc();
          await addNote(
            kind: kNoteKindPractice,
            title: slot.title,
            body: slot.body,
            format: kNoteFormatPlain,
            scheduleAt: at,
            remindAt: at,
            recurFreq: kDefaultPracticeRecurFreq,
            recurInterval: 1,
            remindOffsetMin: 0,
            sourceNoteUuids: [sourceKey],
            defaultCatalogSnap: catalog,
          );
          existing = await _db.listNotes();
          continue;
        }

        final snap = note.defaultCatalogSnap;
        var sources = List<String>.from(note.sourceNoteUuids);
        var needSource = !sources.any((s) => s.trim() == sourceKey);
        if (needSource) {
          sources = [...sources, sourceKey];
        }

        String? nextTitle;
        String? nextBody;
        DateTime? nextSchedule;
        final clock = noteClockSnapshot(note.scheduleAt);
        final curH = clock['hour'];
        final curM = clock['minute'];

        if (snap == null) {
          // 首次：仅给「空」字段补目录默认，不覆盖已有手改
          if (note.title.trim().isEmpty && slot.title.isNotEmpty) {
            nextTitle = slot.title;
          }
          if (note.body.trim().isEmpty && slot.body.trim().isNotEmpty) {
            nextBody = slot.body;
          }
        } else {
          for (final key in kDefaultPracticeSyncFields) {
            if (!catalog.containsKey(key)) continue;
            if (key == 'hour' || key == 'minute') continue;
            final desired = catalog[key];
            final current = key == 'title'
                ? note.title.trim()
                : (key == 'body' ? note.body : null);
            if (!snap.containsKey(key)) {
              if (!sameDefaultPracticeField(current, desired)) {
                if (key == 'title') nextTitle = '$desired';
                if (key == 'body') nextBody = '$desired';
              }
              continue;
            }
            final prev = snap[key];
            if (sameDefaultPracticeField(current, prev) &&
                !sameDefaultPracticeField(current, desired)) {
              if (key == 'title') nextTitle = '$desired';
              if (key == 'body') nextBody = '$desired';
            }
          }

          final wantH = slot.hour;
          final wantM = slot.minute;
          final snapH = snap['hour'];
          final snapM = snap['minute'];
          final clockUntouched = snapH == null ||
              snapM == null ||
              (sameDefaultPracticeField(curH, snapH) &&
                  sameDefaultPracticeField(curM, snapM));
          if (clockUntouched &&
              (!sameDefaultPracticeField(curH, wantH) ||
                  !sameDefaultPracticeField(curM, wantM))) {
            final base = note.scheduleAt ?? DateTime.now();
            nextSchedule = practiceScheduleWithClock(
              base: base,
              hour: wantH,
              minute: wantM,
            ).toUtc();
          }
        }

        final needSnapWrite = !sameDefaultCatalogSnap(snap, catalog);
        if (needSource ||
            nextTitle != null ||
            nextBody != null ||
            nextSchedule != null ||
            needSnapWrite) {
          await saveNote(
            id: note.id,
            title: nextTitle,
            body: nextBody,
            scheduleAt: nextSchedule,
            remindAt: nextSchedule,
            sourceNoteUuids: needSource ? sources : null,
            defaultCatalogSnap: catalog,
          );
          existing = await _db.listNotes();
        }
      }
    } finally {
      _seedingDefaults = false;
    }
  }

  /// 办结重复践行的「这一次」：写入办结记录，系列起点推到下一次；没有下一次才整条办结。
  Future<void> completePracticeOccurrence(
    int id, {
    DateTime? occurrenceAt,
  }) async {
    final note = await _db.noteById(id);
    if (note == null) return;
    if (!isRecurringFreq(note.recurFreq) || note.scheduleAt == null) {
      await setMemoCompleted(id, completed: true);
      return;
    }
    final at = occurrenceAt ?? note.scheduleAt!;
    final history = appendPracticeCompletion(
      note.completedOccurrences,
      occurrenceAt: at,
    );
    final next = nextOccurrenceAfter(note, at);
    if (next == null) {
      await _db.updateNote(
        id: id,
        completedOccurrences: history,
        completedAt: DateTime.now().toUtc(),
      );
      await _publish([(table: 'notes', id: id)]);
      await reload();
      return;
    }
    final remind = remindAtFromOffset(next, note.remindOffsetMin);
    await _db.updateNote(
      id: id,
      completedOccurrences: history,
      scheduleAt: next.toUtc(),
      remindAt: remind?.toUtc(),
      clearRemindAt: remind == null,
      clearCompletedAt: true,
    );
    await _publish([(table: 'notes', id: id)]);
    await reload();
  }

  /// 取消「办结这一次」（仅删历史，不回拨排期）。
  Future<void> undoPracticeOccurrence(
    int id, {
    required DateTime occurrenceAt,
  }) async {
    final note = await _db.noteById(id);
    if (note == null) return;
    final history = removePracticeCompletion(
      note.completedOccurrences,
      occurrenceAt,
    );
    await _db.updateNote(id: id, completedOccurrences: history);
    await _publish([(table: 'notes', id: id)]);
    await reload();
  }

  /// 结束整条重复系列（进已办结；历史次级办结保留）。
  Future<void> endPracticeSeries(int id) async {
    await setMemoCompleted(id, completed: true);
  }

  /// 备忘办结 / 取消办结。
  Future<void> setMemoCompleted(int id, {required bool completed}) async {
    await _db.updateNote(
      id: id,
      completedAt: completed ? DateTime.now().toUtc() : null,
      clearCompletedAt: !completed,
    );
    await _publish([(table: 'notes', id: id)]);
    await reload();
  }

  Future<void> removeNote(int id) async {
    final existing = await _db.noteById(id);
    final childIds = <int>[];
    if (existing != null &&
        existing.kind == kNoteKindInsight &&
        (existing.parentUuid == null || existing.parentUuid!.isEmpty)) {
      for (final n in notes) {
        if (n.parentUuid == existing.uuid && n.kind == kNoteKindInsight) {
          childIds.add(n.id);
        }
      }
    }
    for (final cid in childIds) {
      await _db.deleteNote(cid);
    }
    await _db.deleteNote(id);
    await _publish([
      for (final cid in childIds) (table: 'notes', id: cid),
      (table: 'notes', id: id),
    ]);
    await reload();
    // 推荐流缓存需立刻刷新；近期/收藏是用户侧记录，保留，点开再提示已删除。
    await refreshMarketplace();
  }

  /// 某感悟下的章节（本机）。
  List<Note> chaptersOf(String parentUuid) {
    final pid = parentUuid.trim();
    if (pid.isEmpty) return const [];
    final list = notes
        .where(
          (n) =>
              n.kind == kNoteKindInsight &&
              (n.parentUuid ?? '') == pid,
        )
        .toList();
    list.sort((a, b) {
      final c = a.sortOrder.compareTo(b.sortOrder);
      if (c != 0) return c;
      return a.updatedAt.compareTo(b.updatedAt);
    });
    return list;
  }

  /// 从近期阅读移除（本机 + 云端）。
  Future<void> removeArticleRead(String noteUuid) async {
    final uid = user?.id.trim() ?? '';
    final nid = noteUuid.trim();
    if (uid.isEmpty || nid.isEmpty) return;
    await _db.deleteArticleRead(noteUuid: nid, scope: uid);
    articleReads = await _db.listArticleReads(scope: uid);
    notifyListeners();
    try {
      await SocialApi.instance.deleteArticleReadCloud(nid);
    } catch (_) {
      /* 离线稍后同步时可再清 */
    }
  }

  Future<void> setNoteListing({
    required int noteId,
    required bool listed,
    String? city,
  }) async {
    await _db.setNoteListed(noteId, listed: listed, city: city);
    await _publish([(table: 'notes', id: noteId)]);
    await reload();
  }

  /// 打开文章详情：仅登录用户记近期阅读（本机 + 云端）；游客不记。非作者则远端 +1 访问。
  Future<void> recordArticleOpen(MarketplaceArticle article) async {
    final uid = user?.id.trim() ?? '';
    if (uid.isNotEmpty) {
      await _db.upsertArticleRead(
        noteUuid: article.noteUuid,
        title: article.title,
        body: article.body,
        format: article.format,
        city: article.city,
        coverUrl: article.coverUrl,
        ownerId: article.ownerId,
        scope: uid,
      );
      articleReads = await _db.listArticleReads(scope: uid);
      notifyListeners();
      // ignore: unawaited_futures
      SocialApi.instance
          .upsertArticleReadCloud(
            noteUuid: article.noteUuid,
            title: article.title,
            body: article.body,
            format: article.format,
            city: article.city,
            coverUrl: article.coverUrl,
            ownerId: article.ownerId,
          )
          .catchError((_) {});
    }
    final viewer = user?.id;
    final owner = article.ownerId.trim();
    if (owner.isNotEmpty && viewer != null && viewer == owner) {
      return;
    }
    // ignore: unawaited_futures
    SyncService(db: _db).incrementArticleView(
      noteUuid: article.noteUuid,
      viewerId: viewer,
    );
  }

  ArticleReadRecord? get latestArticleRead =>
      articleReads.isEmpty ? null : articleReads.first;

  List<DueItem> get overdue {
    final today = dateOnly(DateTime.now());
    return pending.where((e) => e.period.dueDate.isBefore(today)).toList();
  }

  List<DueItem> get dueToday {
    final today = dateOnly(DateTime.now());
    return pending.where((e) => e.period.dueDate == today).toList();
  }

  List<DueItem> get upcoming14 {
    final today = dateOnly(DateTime.now());
    final until = today.add(const Duration(days: 14));
    return pending
        .where(
          (e) =>
              e.period.dueDate.isAfter(today) &&
              !e.period.dueDate.isAfter(until),
        )
        .toList();
  }

  Future<int> addProperty(String name, String address, {String city = ''}) async {
    final id = await _db.insertProperty(name, address, city: city);
    await _publish([(table: 'properties', id: id)]);
    await reload();
    return id;
  }

  Future<void> removeProperty(int id) async {
    await _db.deleteProperty(id);
    await _publish([(table: 'properties', id: id)]);
    await reload();
  }

  Future<void> renameProperty({
    required int id,
    required String name,
    String? address,
    String? city,
  }) async {
    await _db.updateProperty(
      id: id,
      name: name,
      address: address,
      city: city,
    );
    await _publish([(table: 'properties', id: id)]);
    await reload();
  }

  Future<List<RoomSnapshot>> roomsOf(int propertyId) {
    return _db.roomsForProperty(propertyId);
  }

  Future<int> addRoom(int propertyId, String label) async {
    final id = await _db.insertRoom(propertyId, label);
    await _publish([(table: 'rooms', id: id)]);
    await reload();
    return id;
  }

  Future<void> renameRoom({
    required int id,
    required String label,
  }) async {
    await _db.updateRoomLabel(id: id, label: label);
    await _publish([(table: 'rooms', id: id)]);
    await reload();
  }

  Future<void> removeRoom(int id) async {
    await _db.deleteRoom(id);
    await _publish([(table: 'rooms', id: id)]);
    await reload();
  }

  Future<void> setRoomListing({
    required int roomId,
    required bool listed,
  }) async {
    await _db.setRoomListing(roomId: roomId, listed: listed);
    await _publish([(table: 'rooms', id: roomId)]);
    await reload();
  }

  Future<void> saveLease({
    int? leaseId,
    required int roomId,
    required String tenantName,
    required String tenantPhone,
    required DateTime startDate,
    DateTime? endDate,
    required int rentDueDay,
    required double baseRent,
    required double deposit,
    double electricPrice = 0,
    double waterPrice = 0,
    double gasPrice = 0,
    List<LeaseExtraItem> extras = const [],
  }) async {
    late final int id;
    if (leaseId == null) {
      id = await _db.saveNewLease(
        roomId: roomId,
        tenantName: tenantName,
        tenantPhone: tenantPhone,
        startDate: startDate,
        endDate: endDate,
        rentDueDay: rentDueDay,
        baseRent: baseRent,
        deposit: deposit,
        electricPrice: electricPrice,
        waterPrice: waterPrice,
        gasPrice: gasPrice,
        extras: extras,
      );
    } else {
      id = leaseId;
      await _db.updateLease(
        leaseId: leaseId,
        tenantName: tenantName,
        tenantPhone: tenantPhone,
        startDate: startDate,
        endDate: endDate,
        rentDueDay: rentDueDay,
        baseRent: baseRent,
        deposit: deposit,
        electricPrice: electricPrice,
        waterPrice: waterPrice,
        gasPrice: gasPrice,
        extras: extras,
      );
      await _billing.syncOpenPeriodAmounts(leaseId);
    }
    // 新登记会结束同房旧约，一并推送该房全部租约树
    final db = await _db.database;
    final roomLeases = await db.query(
      'leases',
      columns: ['id'],
      where: 'room_id = ?',
      whereArgs: [roomId],
    );
    final sync = SyncService(db: _db);
    final refs = <SyncRef>[(table: 'rooms', id: roomId)];
    for (final row in roomLeases) {
      refs.addAll(await sync.refsForLease(row['id'] as int));
    }
    if (roomLeases.every((r) => r['id'] != id)) {
      refs.addAll(await sync.refsForLease(id));
    }
    await _publish(refs);
    await reload();
  }

  Future<void> setLeaseExtras({
    required int leaseId,
    required List<LeaseExtraItem> extras,
  }) async {
    await _db.replaceLeaseExtras(leaseId, extras);
    await _billing.syncOpenPeriodAmounts(leaseId);
    await _publishLease(leaseId);
    await reload();
  }

  Future<void> endLease({
    required int leaseId,
    DateTime? endDate,
  }) async {
    await _db.endLease(leaseId: leaseId, endDate: endDate);
    await _publishLease(leaseId);
    await reload();
  }

  Future<void> setMeterRates({
    required int leaseId,
    required double electricPrice,
    required double waterPrice,
    required double gasPrice,
  }) async {
    await _db.updateLeaseMeterRates(
      leaseId: leaseId,
      electricPrice: electricPrice,
      waterPrice: waterPrice,
      gasPrice: gasPrice,
    );
    await _billing.syncOpenPeriodAmounts(leaseId);
    await _publishLease(leaseId);
    await reload();
  }

  Future<void> recordMeterReading({
    required int leaseId,
    required String kind,
    double? reading,
    int? periodId,
    double? previousReading,
    String note = '',
  }) async {
    if (reading == null && previousReading == null) {
      throw StateError('上期/本期读数至少提供一个');
    }
    final openId = periodId ?? await _db.latestOpenPeriodIdForLease(leaseId);
    if (openId == null) {
      throw StateError('没有可抄表的账期');
    }
    final invoice = await _db.latestInvoiceForPeriod(openId);
    if (invoice != null) {
      throw StateError('该账期已出单冻结，请先解除冻结再改抄表');
    }
    await _db.setPeriodMeterPair(
      leaseId: leaseId,
      kind: kind,
      periodId: openId,
      current: reading,
      previous: previousReading,
    );
    await _billing.syncOpenPeriodAmounts(leaseId);
    await _publishPeriod(openId);
    await reload();
  }

  Future<void> applyDiscount({
    required int periodId,
    required double amount,
    String note = '',
  }) async {
    final period = await _db.getPeriod(periodId);
    if (period == null) throw StateError('账期不存在');
    if (period.isPaid) throw StateError('已收款不能改优惠');
    final invoice = await _db.latestInvoiceForPeriod(periodId);
    if (invoice != null) {
      throw StateError('已出单冻结，请先解除冻结再改优惠');
    }
    await _db.upsertDiscount(periodId: periodId, amount: amount, note: note);
    await _billing.syncOpenPeriodAmounts(period.leaseId);
    await _publishPeriod(periodId);
    await reload();
  }

  /// 本月房租备注（不影响金额，显示在应收/账期列表）。
  Future<void> updatePeriodRemark({
    required int periodId,
    required String remark,
  }) async {
    final period = await _db.getPeriod(periodId);
    if (period == null) throw StateError('账期不存在');
    await _db.updatePeriodRemark(periodId: periodId, remark: remark);
    await _publish([(table: 'rent_periods', id: periodId)]);
    await reload();
  }

  /// 本月一次性额外费用（不是每月附加费）。
  Future<void> upsertPeriodFee({
    required int periodId,
    required String name,
    required double amount,
  }) async {
    final period = await _db.getPeriod(periodId);
    if (period == null) throw StateError('账期不存在');
    if (period.isPaid) throw StateError('已收款不能改额外费用');
    final invoice = await _db.latestInvoiceForPeriod(periodId);
    if (invoice != null) {
      throw StateError('已出单冻结，请先解除冻结再改额外费用');
    }
    await _db.upsertPeriodFee(periodId: periodId, name: name, amount: amount);
    await _billing.syncOpenPeriodAmounts(period.leaseId);
    await _publishPeriod(periodId);
    await reload();
  }

  Future<void> removePeriodFee({
    required int periodId,
    required String name,
  }) async {
    await upsertPeriodFee(periodId: periodId, name: name, amount: 0);
  }

  Future<BillPreview> previewBill(int periodId) =>
      _billing.previewPeriod(periodId);

  Future<BillPreview> issueBill(int periodId) async {
    final bill = await _billing.issuePeriod(periodId);
    await _publishPeriod(periodId);
    await reload();
    return bill;
  }

  /// 删除冻结清单，账期回到试算，可再改抄表/优惠。
  Future<BillPreview> unfreezeBill(int periodId) async {
    final period = await _db.getPeriod(periodId);
    if (period == null) throw StateError('账期不存在');
    if (period.isPaid) throw StateError('已收款不能解除冻结');
    await _db.deleteInvoicesForPeriod(periodId);
    await _db.updatePeriodAmountStatus(
      periodId,
      amount: period.amount,
      status: 'pending',
    );
    await _billing.syncOpenPeriodAmounts(period.leaseId);
    await _publishPeriod(periodId);
    await reload();
    return previewBill(periodId);
  }

  Future<void> markPaid(int periodId) async {
    await _db.markPaid(periodId);
    await _publishPeriod(periodId);
    await reload();
  }

  Future<void> markUnpaid(int periodId) async {
    await _db.markUnpaid(periodId);
    await _publishPeriod(periodId);
    await reload();
  }

  Future<void> seedDemo() async {
    final today = dateOnly(DateTime.now());
    final propertyId = await _db.insertProperty(
      '示例小区',
      '本地测试，可删',
      city: '杭州',
    );
    final roomId = await _db.insertRoom(propertyId, '302');
    final leaseId = await _db.saveNewLease(
      roomId: roomId,
      tenantName: '张三',
      tenantPhone: '13800000000',
      startDate: DateTime(today.year, today.month, 1),
      rentDueDay: today.day,
      baseRent: 2800,
      deposit: 2800,
      electricPrice: 1.2,
      waterPrice: 5,
      extras: const [LeaseExtraItem(name: '物业费', amount: 150)],
    );
    await _db.insertMeterReading(
      leaseId: leaseId,
      kind: 'electric',
      reading: 1180,
      note: '上期',
      recordedAt: DateTime(today.year, today.month, 1),
    );
    final periodId = await _db.latestOpenPeriodIdForLease(leaseId);
    await _db.insertMeterReading(
      leaseId: leaseId,
      kind: 'electric',
      reading: 1234,
      periodId: periodId,
      note: '本期',
    );
    await reload();
  }

  Future<void> testNotification() {
    return _reminders.showTestInSeconds(8);
  }
}
