import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../core/auth/portal_credential_store.dart';
import '../../core/auth/portal_exceptions.dart';
import '../../core/logging/app_log.dart';
import '../../core/logging/diagnostic_error.dart';
import 'venue_booking_api.dart';
import 'venue_booking_models.dart';

/// 场馆预约的数据网关，控制器依赖它而不直接依赖静态 API，便于注入测试替身。
abstract class VenueBookingGateway {
  /// 本机是否已绑定统一门户凭据。
  Future<bool> isPortalBound();

  /// 拉取可预约场馆列表。
  Future<List<VenueSummary>> listVenues();

  /// 拉取场馆活动详情。
  Future<VenueEventDetail> eventDetail(String eventId);

  /// 拉取可预约日期。
  Future<List<String>> visibleDates(String eventId);

  /// 拉取指定场地下各日期状态。
  Future<List<VenueDateStatus>> dateStatuses({
    required String eventId,
    required String resourceId,
  });

  /// 拉取某天开放的场地。
  Future<VenueResourcePage> resources({
    required String eventId,
    required String bookDate,
  });

  /// 拉取场地详情。
  Future<VenueResourceDetail> resourceDetail(String resourceId);

  /// 拉取指定日期与场地的时段。
  Future<List<VenueSlot>> slots({
    required String eventId,
    required String resourceId,
    required String bookDate,
  });

  /// 拉取并解析场馆规则。
  Future<VenueRules> rules(String eventId);

  /// 分页拉取我的预约。
  Future<VenueMinePage> myBookings({
    required int pageNum,
    required int pageSize,
    int? bookStatus,
  });

  /// 拉取我的预约详情。
  Future<VenueMineDetail> myBookingDetail(String bookMineId);

  /// 提交预约。
  Future<void> createBooking({
    required String eventId,
    required String resourceId,
    required String resourceName,
    required String bookDate,
    required List<VenueSlot> slots,
  });

  /// 取消预约，可指定只取消部分时段记录。
  Future<void> cancelBooking({required String id, List<String>? mineRecordIds});
}

/// 默认网关：把调用转发给 [VenueBookingApi] 与门户凭据存储。
class VenueBookingHttpGateway implements VenueBookingGateway {
  const VenueBookingHttpGateway();

  @override
  Future<bool> isPortalBound() async =>
      await PortalCredentialStore.read() != null;

  @override
  Future<List<VenueSummary>> listVenues() => VenueBookingApi.listVenues();

  @override
  Future<VenueEventDetail> eventDetail(String eventId) =>
      VenueBookingApi.eventDetail(eventId);

  @override
  Future<List<String>> visibleDates(String eventId) =>
      VenueBookingApi.visibleDates(eventId);

  @override
  Future<List<VenueDateStatus>> dateStatuses({
    required String eventId,
    required String resourceId,
  }) => VenueBookingApi.dateStatuses(eventId: eventId, resourceId: resourceId);

  @override
  Future<VenueResourcePage> resources({
    required String eventId,
    required String bookDate,
  }) => VenueBookingApi.resources(eventId: eventId, bookDate: bookDate);

  @override
  Future<VenueResourceDetail> resourceDetail(String resourceId) =>
      VenueBookingApi.resourceDetail(resourceId);

  @override
  Future<List<VenueSlot>> slots({
    required String eventId,
    required String resourceId,
    required String bookDate,
  }) => VenueBookingApi.slots(
    eventId: eventId,
    resourceId: resourceId,
    bookDate: bookDate,
  );

  @override
  Future<VenueRules> rules(String eventId) => VenueBookingApi.rules(eventId);

  @override
  Future<VenueMinePage> myBookings({
    required int pageNum,
    required int pageSize,
    int? bookStatus,
  }) => VenueBookingApi.myBookings(
    pageNum: pageNum,
    pageSize: pageSize,
    bookStatus: bookStatus,
  );

  @override
  Future<VenueMineDetail> myBookingDetail(String bookMineId) =>
      VenueBookingApi.myBookingDetail(bookMineId);

  @override
  Future<void> createBooking({
    required String eventId,
    required String resourceId,
    required String resourceName,
    required String bookDate,
    required List<VenueSlot> slots,
  }) => VenueBookingApi.createBooking(
    eventId: eventId,
    resourceId: resourceId,
    resourceName: resourceName,
    bookDate: bookDate,
    slots: slots,
  );

  @override
  Future<void> cancelBooking({
    required String id,
    List<String>? mineRecordIds,
  }) => VenueBookingApi.cancelBooking(id: id, mineRecordIds: mineRecordIds);
}

/// 场馆预约控制器基类：统一销毁保护、通知与异常文案处理。
abstract class VenueController extends ChangeNotifier {
  VenueController(String scope) : _log = AppLog.logger(scope);

  final AppLogger _log;
  bool _disposed = false;

  /// 销毁后忽略迟到的异步结果通知。
  @protected
  void notifyChanged() {
    if (!_disposed) notifyListeners();
  }

  /// 把异常转为可展示文案：门户与诊断异常保留原始消息，其余记日志兜底。
  @protected
  String userMessage(
    Object error,
    StackTrace stackTrace, {
    required String event,
    required String fallback,
  }) {
    if (error is PortalException) return error.message;
    if (error is DiagnosticException) return error.message;
    _log.warning(event, error: error, stackTrace: stackTrace);
    return fallback;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// 场馆列表页状态：首次进入读取绑定状态，已绑定则拉取场馆列表。
class VenueListController extends VenueController {
  VenueListController({VenueBookingGateway? gateway})
    : _gateway = gateway ?? const VenueBookingHttpGateway(),
      super('venue_booking.list');

  final VenueBookingGateway _gateway;

  bool _portalBound = false;
  bool _loading = false;
  bool _loaded = false;
  String? _error;
  List<VenueSummary> _venues = const [];
  List<VenueSummary> _mainVenues = const [];
  List<VenueSummary> _jinlingVenues = const [];

  /// 本机是否已绑定统一门户。
  bool get portalBound => _portalBound;

  /// 是否正在加载场馆列表。
  bool get loading => _loading;

  /// 是否已完成过一次成功的加载。
  bool get loaded => _loaded;

  /// 列表加载失败时的提示。
  String? get error => _error;

  /// 全部可预约场馆。
  List<VenueSummary> get venues => _venues;

  /// 主校区场馆。
  List<VenueSummary> get mainVenues => _mainVenues;

  /// 金牛湖园区场馆。
  List<VenueSummary> get jinlingVenues => _jinlingVenues;

  /// 页面首次进入时调用：先读绑定状态，已绑定时加载场馆。
  Future<void> start() async {
    if (await checkBinding()) await refresh();
  }

  /// 只读取门户绑定状态并通知页面，不等待场馆列表网络请求。
  Future<bool> checkBinding() async {
    _portalBound = await _readBound();
    notifyChanged();
    return _portalBound;
  }

  /// 从绑定页返回后重新检查绑定状态，首次绑定时拉取场馆列表。
  Future<void> recheckPortal() async {
    final bound = await _readBound();
    if (bound == _portalBound) return;
    _portalBound = bound;
    notifyChanged();
    if (bound) await refresh();
  }

  Future<bool> _readBound() async {
    try {
      return await _gateway.isPortalBound();
    } catch (error, stackTrace) {
      _log.warning('portal.check_failed', error: error, stackTrace: stackTrace);
      return false;
    }
  }

  /// 重新拉取场馆列表。
  Future<void> refresh() async {
    if (_loading) return;
    _loading = true;
    _error = null;
    notifyChanged();
    try {
      final list = await _log.operation(
        'venues.refresh',
        () => _gateway.listVenues(),
      );
      _venues = List.unmodifiable(list);
      _mainVenues = List.unmodifiable(
        _venues.where((venue) => !venue.isJinlingLake),
      );
      _jinlingVenues = List.unmodifiable(
        _venues.where((venue) => venue.isJinlingLake),
      );
      _loaded = true;
    } catch (error, stackTrace) {
      _error = userMessage(
        error,
        stackTrace,
        event: 'venues.refresh_failed',
        fallback: '加载场馆失败，请稍后重试',
      );
    } finally {
      _loading = false;
      notifyChanged();
    }
  }
}

/// 单个场馆的预约页状态：日期、场地、时段选择与提交预约。
class VenueBookingController extends VenueController {
  VenueBookingController({
    required this.eventId,
    this.eventName = '',
    VenueBookingGateway? gateway,
    DateTime Function()? clock,
  }) : _gateway = gateway ?? const VenueBookingHttpGateway(),
       _clock = clock ?? DateTime.now,
       super('venue_booking.controller');

  final String eventId;

  /// 从列表页带来的场馆名称，详情返回前用于标题占位。
  final String eventName;

  final VenueBookingGateway _gateway;
  final DateTime Function() _clock;

  VenueEventDetail? _detail;
  VenueRules _rules = const VenueRules();
  List<String> _visibleDates = const [];
  List<VenueDateStatus> _dateStatuses = const [];
  String? _selectedDate;
  List<VenueResource> _resources = const [];
  String _minAndMax = '';
  String? _selectedResourceId;
  List<VenueSlot> _slots = const [];
  final Map<String, VenueSlot> _selected = {};
  VenueResourceDetail? _resourceDetail;
  bool _detailLoading = false;

  bool _initialLoading = true;
  String? _error;
  bool _resourcesLoading = false;
  String? _resourcesError;
  bool _slotsLoading = false;
  String? _slotsError;
  bool _submitting = false;
  int _seq = 0;
  int _detailRequestId = 0;

  /// 场馆活动详情；首次加载完成前为 `null`。
  VenueEventDetail? get detail => _detail;

  /// 当前场馆规则。
  VenueRules get rules => _rules;

  /// 可预约日期列表。
  List<String> get visibleDates => _visibleDates;

  /// 当前场地各日期的可约状态。
  List<VenueDateStatus> get dateStatuses => _dateStatuses;

  /// 当前选中的日期。
  String? get selectedDate => _selectedDate;

  /// 当前日期的场地列表。
  List<VenueResource> get resources => _resources;

  /// 平台返回的开放时间范围（如 `08:30:00-21:30:00`），可能为空。
  String get minAndMax => _minAndMax;

  /// 当前选中的场地 id。
  String? get selectedResourceId => _selectedResourceId;

  /// 当前选中的场地。
  VenueResource? get selectedResource {
    final id = _selectedResourceId;
    if (id == null) return null;
    for (final resource in _resources) {
      if (resource.id == id) return resource;
    }
    return null;
  }

  /// 当前日期、场地的时段列表。
  List<VenueSlot> get slots => _slots;

  /// 已选时段，按时段序号排列。
  List<VenueSlot> get selectedSlots {
    final list = _selected.values.toList()
      ..sort((a, b) => a.slotOrder.compareTo(b.slotOrder));
    return list;
  }

  /// 是否首次加载中。
  bool get initialLoading => _initialLoading;

  /// 首次加载失败的提示。
  String? get error => _error;

  /// 场地列表是否加载中。
  bool get resourcesLoading => _resourcesLoading;

  /// 场地列表加载失败提示。
  String? get resourcesError => _resourcesError;

  /// 时段列表是否加载中。
  bool get slotsLoading => _slotsLoading;

  /// 时段列表加载失败提示。
  String? get slotsError => _slotsError;

  /// 是否正在提交预约。
  bool get submitting => _submitting;

  /// 场地详情是否加载中。
  bool get detailLoading => _detailLoading;

  /// 已加载的场地详情。
  VenueResourceDetail? get resourceDetail => _resourceDetail;

  /// 标题：优先接口详情名称，退回到列表带来的名称。
  String get title {
    final name = _detail?.name.trim() ?? '';
    if (name.isNotEmpty) return name;
    return eventName.trim().isNotEmpty ? eventName.trim() : '场馆预约';
  }

  /// 当前不在每日开放时段时的提示文案。
  String? get openNotice => _rules.closedNoticeAt(_clock());

  /// 当前是否允许点选时段。
  bool get canSelectSlots =>
      !_slotsLoading &&
      !_submitting &&
      !_initialLoading &&
      _slotsError == null &&
      _rules.isOpenAt(_clock());

  /// 当前是否满足提交条件（非空选择、不在提交中等）。
  bool get canSubmit =>
      selectedSlots.isNotEmpty &&
      !_submitting &&
      !_slotsLoading &&
      _rules.isOpenAt(_clock());

  /// 某时段是否已选中。
  bool isSlotSelected(VenueSlot slot) =>
      _selected.containsKey(slot.selectionKey);

  /// 首次加载：并行获取详情、可见日期与规则，再加载首日场地。
  Future<void> load() async {
    if (_submitting) return;
    final seq = ++_seq;
    _detailRequestId++;
    _initialLoading = true;
    _error = null;
    _detail = null;
    _rules = const VenueRules();
    _visibleDates = const [];
    _dateStatuses = const [];
    _selected.clear();
    _resources = const [];
    _minAndMax = '';
    _slots = const [];
    _selectedResourceId = null;
    _selectedDate = null;
    _resourceDetail = null;
    _resourcesLoading = false;
    _resourcesError = null;
    _slotsLoading = false;
    _slotsError = null;
    _detailLoading = false;
    notifyChanged();
    try {
      final (detail, dates, rules) = await _log.operation(
        'venue.load',
        () => venueWait3(
          _gateway.eventDetail(eventId),
          _gateway.visibleDates(eventId),
          _gateway.rules(eventId),
        ),
      );
      if (seq != _seq) return;
      _detail = detail;
      _visibleDates = List.unmodifiable(dates);
      _rules = rules;
      _selectedDate = _visibleDates.isEmpty ? null : _visibleDates.first;
      _initialLoading = false;
      notifyChanged();
      if (_selectedDate case final date?) {
        await _loadDate(date, seq: seq);
      }
    } catch (error, stackTrace) {
      if (seq != _seq) return;
      _error = userMessage(
        error,
        stackTrace,
        event: 'venue.load_failed',
        fallback: '加载场馆信息失败，请稍后重试',
      );
      _initialLoading = false;
      notifyChanged();
    }
  }

  /// 重新加载当前日期的场地、状态与时段（下拉刷新或刷新按钮）。
  Future<void> reloadCurrent() async {
    if (_submitting) return;
    final date = _selectedDate;
    if (date == null) {
      await load();
      return;
    }
    final seq = ++_seq;
    _resourcesError = null;
    _slotsError = null;
    notifyChanged();
    await _loadDate(date, seq: seq);
  }

  /// 切换日期，清空已选时段并重新加载场地与时段。
  Future<void> selectDate(String date) async {
    if (date == _selectedDate || _initialLoading || _submitting) return;
    final seq = ++_seq;
    await _loadDate(date, seq: seq);
  }

  /// 切换场地，清空已选时段并重新加载时段。
  Future<void> selectResource(String id) async {
    if (id == _selectedResourceId || _submitting) return;
    final seq = ++_seq;
    _detailRequestId++;
    _detailLoading = false;
    _selectedResourceId = id;
    _selected.clear();
    _resourceDetail = null;
    _dateStatuses = const [];
    _slots = const [];
    _slotsError = null;
    notifyChanged();
    await _loadSlotsAndStatuses(seq: seq);
  }

  /// 重新加载当前场地与日期的时段和状态（时段加载失败后的重试入口）。
  Future<void> retrySlots() async {
    if (_submitting) return;
    if (_selectedDate == null || _selectedResourceId == null) return;
    final seq = ++_seq;
    await _loadSlotsAndStatuses(seq: seq);
  }

  /// 点选或取消时段，返回需要提示给用户的文案（如达到上限）。
  String? toggleSlot(VenueSlot slot) {
    if (!slot.isSelectable || _submitting || _slotsLoading) return null;
    final closed = _rules.closedNoticeAt(_clock());
    if (closed != null) {
      notifyChanged();
      return closed;
    }
    final key = slot.selectionKey;
    if (_selected.containsKey(key)) {
      if (_rules.isContinuousSlot) {
        final index = _slotIndex(slot);
        if (index < 0) {
          _selected.remove(key);
        } else {
          _selected.removeWhere((_, selected) => _slotIndex(selected) >= index);
        }
      } else {
        _selected.remove(key);
      }
      notifyChanged();
      return null;
    }
    final max = _rules.maxSlotsOnce;
    if (max != null && max <= 0) return '当前场馆暂不可预约';
    // 单次只能选 1 个时，新点选直接替换旧选择。
    if (max == 1) {
      _selected
        ..clear()
        ..[key] = slot;
      notifyChanged();
      return null;
    }
    if (_rules.isContinuousSlot) {
      return _selectContinuous(slot, max);
    }
    if (max != null && _selected.length >= max) {
      return '最多可以选择$max个时段';
    }
    _selected[key] = slot;
    notifyChanged();
    return null;
  }

  /// 连续规则下选中完整区间：区间内有不可约时段或超过上限时保持原选择。
  String? _selectContinuous(VenueSlot slot, int? max) {
    final target = _slotIndex(slot);
    if (target < 0) return null;
    var low = target;
    var high = target;
    for (final selected in _selected.values) {
      final index = _slotIndex(selected);
      if (index < 0) continue;
      low = math.min(low, index);
      high = math.max(high, index);
    }
    final range = <VenueSlot>[];
    for (var i = low; i <= high; i++) {
      final candidate = _slots[i];
      if (!candidate.isSelectable) return '所选时段需连续且均可预约';
      range.add(candidate);
    }
    if (max != null && range.length > max) return '最多可以选择$max个时段';
    _selected
      ..clear()
      ..addEntries(range.map((s) => MapEntry(s.selectionKey, s)));
    notifyChanged();
    return null;
  }

  /// 清空当前已选时段。
  void clearSelection() {
    if (_selected.isEmpty) return;
    _selected.clear();
    notifyChanged();
  }

  /// 加载当前场地的详情（地址、说明等）。
  Future<String?> loadResourceDetail() async {
    final id = _selectedResourceId;
    if (id == null) return '请先选择场地';
    if (_resourceDetail?.id == id) return null;
    if (_detailLoading) return null;
    final requestId = ++_detailRequestId;
    _detailLoading = true;
    notifyChanged();
    try {
      final detail = await _log.operation(
        'resource.detail',
        () => _gateway.resourceDetail(id),
      );
      if (requestId != _detailRequestId || _selectedResourceId != id) {
        return null;
      }
      _resourceDetail = detail;
      return null;
    } catch (error, stackTrace) {
      if (requestId != _detailRequestId || _selectedResourceId != id) {
        return null;
      }
      return userMessage(
        error,
        stackTrace,
        event: 'resource.detail_failed',
        fallback: '加载场地详情失败，请稍后重试',
      );
    } finally {
      if (requestId == _detailRequestId) {
        _detailLoading = false;
        notifyChanged();
      }
    }
  }

  /// 提交当前所选时段的预约；成功返回 `null`，失败返回提示文案。
  ///
  /// 成功后立即清空已选时段以便页面反馈成功，再在后台刷新当前场地时段与
  /// 日期状态，避免成功提示被刷新请求阻塞。
  Future<String?> submitBooking() async {
    if (_submitting) return '正在提交，请稍候';
    final slots = selectedSlots;
    if (slots.isEmpty) return '请先选择预约时段';
    final closed = _rules.closedNoticeAt(_clock());
    if (closed != null) {
      notifyChanged();
      return closed;
    }
    final detail = _detail;
    if (detail != null && (detail.needForm == 1 || detail.needApproval == 1)) {
      return '该场馆需要填写表单或审批，请前往学校平台办理';
    }
    final date = _selectedDate;
    final resource = selectedResource;
    if (date == null || resource == null) return '请先选择日期和场地';
    _submitting = true;
    notifyChanged();
    try {
      await _log.operation(
        'booking.submit',
        () => _gateway.createBooking(
          eventId: eventId,
          resourceId: resource.id,
          resourceName: resource.name,
          bookDate: date,
          slots: slots,
        ),
        fields: {'slot_count': slots.length},
      );
      _selected.clear();
      notifyChanged();
      final seq = ++_seq;
      unawaited(_loadSlotsAndStatuses(seq: seq));
      return null;
    } catch (error, stackTrace) {
      return userMessage(
        error,
        stackTrace,
        event: 'booking.submit_failed',
        fallback: '预约失败，请稍后重试',
      );
    } finally {
      _submitting = false;
      notifyChanged();
    }
  }

  // ==================== 内部实现 ====================

  Future<void> _loadDate(String date, {required int seq}) async {
    _detailRequestId++;
    _detailLoading = false;
    _selectedDate = date;
    _selected.clear();
    _selectedResourceId = null;
    _resourceDetail = null;
    _resources = const [];
    _slots = const [];
    _dateStatuses = const [];
    _minAndMax = '';
    _resourcesLoading = true;
    _resourcesError = null;
    _slotsError = null;
    _slotsLoading = false;
    notifyChanged();
    try {
      final page = await _log.operation(
        'resources.load',
        () => _gateway.resources(eventId: eventId, bookDate: date),
      );
      if (seq != _seq) return;
      _minAndMax = page.minAndMax;
      _resources = List.unmodifiable(page.resources);
      _resourcesLoading = false;
      if (_resources.isEmpty) {
        notifyChanged();
        return;
      }
      _selectedResourceId = _resources.first.id;
      notifyChanged();
      await _loadSlotsAndStatuses(seq: seq);
    } catch (error, stackTrace) {
      if (seq != _seq) return;
      _resourcesLoading = false;
      _resourcesError = userMessage(
        error,
        stackTrace,
        event: 'resources.load_failed',
        fallback: '加载场地失败，请稍后重试',
      );
      notifyChanged();
    }
  }

  Future<void> _loadSlotsAndStatuses({required int seq}) async {
    final date = _selectedDate;
    final resourceId = _selectedResourceId;
    if (date == null || resourceId == null) return;
    _slotsLoading = true;
    _slotsError = null;
    notifyChanged();
    try {
      final (slots, statuses) = await _log.operation(
        'slots.load',
        () => venueWait2(
          _gateway.slots(
            eventId: eventId,
            resourceId: resourceId,
            bookDate: date,
          ),
          _gateway.dateStatuses(eventId: eventId, resourceId: resourceId),
        ),
      );
      if (seq != _seq) return;
      _slots = List.unmodifiable(slots);
      _dateStatuses = List.unmodifiable(statuses);
      _slotsLoading = false;
      notifyChanged();
    } catch (error, stackTrace) {
      if (seq != _seq) return;
      _slots = const [];
      _slotsLoading = false;
      _slotsError = userMessage(
        error,
        stackTrace,
        event: 'slots.load_failed',
        fallback: '加载时段失败，请稍后重试',
      );
      notifyChanged();
    }
  }

  int _slotIndex(VenueSlot slot) {
    final key = slot.selectionKey;
    return _slots.indexWhere((item) => item.selectionKey == key);
  }
}

/// 我的预约列表状态：首屏加载、下拉刷新与翻页加载。
class VenueMineController extends VenueController {
  VenueMineController({VenueBookingGateway? gateway})
    : _gateway = gateway ?? const VenueBookingHttpGateway(),
      super('venue_booking.mine');

  final VenueBookingGateway _gateway;
  static const _pageSize = 20;

  List<VenueMineRecord> _items = const [];
  int _total = 0;
  int _pageNum = 1;
  bool _loading = false;
  bool _loadingMore = false;
  bool _loaded = false;
  String? _error;
  int _seq = 0;

  /// 已加载的预约列表。
  List<VenueMineRecord> get items => _items;

  /// 平台返回的总条数。
  int get total => _total;

  /// 是否正在首屏加载。
  bool get loading => _loading;

  /// 是否正在加载下一页。
  bool get loadingMore => _loadingMore;

  /// 是否完成过至少一次成功加载。
  bool get loaded => _loaded;

  /// 加载失败提示。
  String? get error => _error;

  /// 是否还有下一页。
  bool get hasMore => _loaded && _items.length < _total;

  /// 刷新第一页。
  Future<void> refresh() async {
    if (_loading) return;
    final seq = ++_seq;
    _loading = true;
    _error = null;
    notifyChanged();
    try {
      final page = await _log.operation(
        'mine.refresh',
        () => _gateway.myBookings(pageNum: 1, pageSize: _pageSize),
      );
      if (seq != _seq) return;
      _items = List.unmodifiable(page.items);
      _total = page.total;
      _pageNum = 1;
      _loaded = true;
    } catch (error, stackTrace) {
      if (seq == _seq) {
        _error = userMessage(
          error,
          stackTrace,
          event: 'mine.refresh_failed',
          fallback: '加载我的预约失败，请稍后重试',
        );
      }
    } finally {
      if (seq == _seq) {
        _loading = false;
        notifyChanged();
      }
    }
  }

  /// 加载下一页；失败返回提示文案，由页面弹出提示。
  Future<String?> loadMore() async {
    if (_loading || _loadingMore || !hasMore) return null;
    final seq = _seq;
    final nextPage = _pageNum + 1;
    _loadingMore = true;
    notifyChanged();
    try {
      final page = await _log.operation(
        'mine.load_more',
        () => _gateway.myBookings(pageNum: nextPage, pageSize: _pageSize),
        fields: {'page': nextPage},
      );
      if (seq != _seq) return null;
      final existing = {for (final item in _items) item.id};
      _items = List.unmodifiable([
        ..._items,
        ...page.items.where((item) => existing.add(item.id)),
      ]);
      _total = page.total;
      _pageNum = nextPage;
      return null;
    } catch (error, stackTrace) {
      if (seq != _seq) return null;
      return userMessage(
        error,
        stackTrace,
        event: 'mine.load_more_failed',
        fallback: '加载更多预约失败，请稍后重试',
      );
    } finally {
      // 刷新会让旧的翻页结果失效，但加载态必须复位，否则按钮会一直转圈。
      _loadingMore = false;
      notifyChanged();
    }
  }
}

/// 我的预约详情状态与取消操作。
class VenueDetailController extends VenueController {
  VenueDetailController({
    required this.bookMineId,
    VenueBookingGateway? gateway,
  }) : _gateway = gateway ?? const VenueBookingHttpGateway(),
       super('venue_booking.detail');

  final String bookMineId;
  final VenueBookingGateway _gateway;

  VenueMineDetail? _detail;
  bool _loading = true;
  String? _error;
  bool _cancelling = false;
  int _loadSeq = 0;

  /// 预约详情；加载完成前为 `null`。
  VenueMineDetail? get detail => _detail;

  /// 是否正在加载详情。
  bool get loading => _loading;

  /// 加载失败提示。
  String? get error => _error;

  /// 是否正在取消。
  bool get cancelling => _cancelling;

  /// 拉取预约详情。
  Future<void> load() async {
    final seq = ++_loadSeq;
    _loading = true;
    _error = null;
    notifyChanged();
    try {
      final detail = await _log.operation(
        'mine.detail',
        () => _gateway.myBookingDetail(bookMineId),
      );
      if (seq != _loadSeq) return;
      _detail = detail;
    } catch (error, stackTrace) {
      if (seq != _loadSeq) return;
      _error = userMessage(
        error,
        stackTrace,
        event: 'mine.detail_failed',
        fallback: '加载预约详情失败，请稍后重试',
      );
    } finally {
      if (seq == _loadSeq) {
        _loading = false;
        notifyChanged();
      }
    }
  }

  /// 取消整条预约或指定时段；成功返回 `null`，失败返回提示文案。
  Future<String?> cancel({List<String>? mineRecordIds}) async {
    final detail = _detail;
    if (detail == null) return '预约详情尚未加载';
    if (!detail.canCancel) return '当前预约状态不可取消';
    if (mineRecordIds != null && mineRecordIds.isEmpty) return '请先选择要取消的时段';
    if (_cancelling) return '正在取消，请稍候';
    final id = detail.mine.id.isNotEmpty ? detail.mine.id : bookMineId;
    _cancelling = true;
    notifyChanged();
    try {
      await _log.operation(
        'booking.cancel',
        () => _gateway.cancelBooking(id: id, mineRecordIds: mineRecordIds),
        fields: {'mode': mineRecordIds == null ? 'all' : 'selected'},
      );
      return null;
    } catch (error, stackTrace) {
      return userMessage(
        error,
        stackTrace,
        event: 'booking.cancel_failed',
        fallback: '取消预约失败，请稍后重试',
      );
    } finally {
      _cancelling = false;
      notifyChanged();
    }
  }
}
