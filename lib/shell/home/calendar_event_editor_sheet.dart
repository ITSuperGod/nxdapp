import 'package:flutter/material.dart';

import '../../core/colors.dart';
import '../../core/ui/app_bottom_sheet.dart';
import '../../mini_apps/calendar/calendar_controller.dart';
import '../../mini_apps/calendar/calendar_models.dart';

/// 打开日程编辑器；[event] 为空时新建。
Future<void> showCalendarEventEditor(
  BuildContext context,
  CalendarController controller, {
  CalendarEvent? event,
  DateTime? initialDate,
}) => showAppModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _EventEditorSheet(
    controller: controller,
    event: event,
    initialDate: initialDate,
  ),
);

class _EventEditorSheet extends StatefulWidget {
  const _EventEditorSheet({
    required this.controller,
    this.event,
    this.initialDate,
  });

  final CalendarController controller;
  final CalendarEvent? event;
  final DateTime? initialDate;

  @override
  State<_EventEditorSheet> createState() => _EventEditorSheetState();
}

class _EventEditorSheetState extends State<_EventEditorSheet> {
  late final TextEditingController _title;
  late final TextEditingController _location;
  late final TextEditingController _description;
  late final TextEditingController _reminder;
  late DateTime _start;
  late DateTime _end;
  late bool _allDay;
  bool _busy = false;
  String? _error;

  bool get _editing => widget.event != null;

  @override
  void initState() {
    super.initState();
    final event = widget.event;
    final day = widget.initialDate ?? widget.controller.selectedDate;
    _title = TextEditingController(text: event?.title ?? '');
    _location = TextEditingController(text: event?.location ?? '');
    _description = TextEditingController(text: event?.description ?? '');
    _reminder = TextEditingController(
      text: event?.reminderMinutes?.toString() ?? '',
    );
    if (event != null) {
      _start = event.start;
      _end = event.end;
      _allDay = event.allDay;
    } else {
      final hour = DateTime.now().hour;
      _start = DateTime(
        day.year,
        day.month,
        day.day,
        hour < 8 ? 8 : (hour > 20 ? 20 : hour),
      );
      _end = _start.add(const Duration(hours: 1));
      _allDay = false;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _description.dispose();
    _reminder.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool isStart}) async {
    final current = isStart ? _start : _end;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        final delta = _end.difference(_start);
        _start = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _start.hour,
          _start.minute,
        );
        _end = _start.add(delta.isNegative ? const Duration(hours: 1) : delta);
      } else {
        _end = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _end.hour,
          _end.minute,
        );
      }
    });
  }

  Future<void> _pickTime({required bool isStart}) async {
    final current = isStart ? _start : _end;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final next = DateTime(
        current.year,
        current.month,
        current.day,
        picked.hour,
        picked.minute,
      );
      if (isStart) {
        _start = next;
        if (!_end.isAfter(_start)) _end = _start.add(const Duration(hours: 1));
      } else {
        _end = next;
      }
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = '请填写标题');
      return;
    }
    var start = _start;
    var end = _end;
    if (_allDay) {
      start = DateTime(_start.year, _start.month, _start.day);
      end = start.add(const Duration(days: 1));
    }
    if (!end.isAfter(start)) {
      setState(() => _error = '结束时间必须晚于开始时间');
      return;
    }
    final reminderText = _reminder.text.trim();
    final reminder = reminderText.isEmpty ? null : int.tryParse(reminderText);
    if (reminderText.isNotEmpty && (reminder == null || reminder < 0)) {
      setState(() => _error = '提醒分钟必须是非负整数');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.controller.saveEvent(
        existing: widget.event,
        title: title,
        start: start,
        end: end,
        allDay: _allDay,
        location: _location.text,
        description: _description.text,
        reminderMinutes: reminder,
        status: widget.event?.status ?? CalendarEventStatus.confirmed,
      );
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final event = widget.event;
    if (event == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除「${event.title}」？'),
        content: const Text('删除后可以通过底部提示撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: AppPalette.of(context).danger,
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    await widget.controller.deleteEvent(event.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final labelStyle = TextStyle(fontSize: 13, color: palette.hint);
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _editing ? '编辑日程' : '添加日程',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: palette.titleText,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _title,
              autofocus: !_editing,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: '标题',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _allDay,
              title: const Text('全天日程'),
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _allDay = value),
            ),
            if (!_allDay) ...[
              _timeRow(
                context,
                label: '开始',
                value: _start,
                onPickDate: () => _pickDate(isStart: true),
                onPickTime: () => _pickTime(isStart: true),
              ),
              _timeRow(
                context,
                label: '结束',
                value: _end,
                onPickDate: () => _pickDate(isStart: false),
                onPickTime: () => _pickTime(isStart: false),
              ),
            ] else
              _timeRow(
                context,
                label: '日期',
                value: _start,
                onPickDate: () => _pickDate(isStart: true),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _location,
              decoration: const InputDecoration(
                labelText: '地点（可选）',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _description,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: '备注（可选）',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reminder,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '提前提醒分钟（留空不提醒）',
                helperText: '当前只保存，不调度系统通知',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error case final message?) ...[
              const SizedBox(height: 10),
              Text(
                message,
                style: TextStyle(color: palette.danger, fontSize: 13),
              ),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                if (_editing)
                  TextButton.icon(
                    onPressed: _busy ? null : _delete,
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('删除'),
                    style: TextButton.styleFrom(
                      foregroundColor: palette.danger,
                    ),
                  ),
                const Spacer(),
                TextButton(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _busy ? null : _save,
                  child: Text(_busy ? '保存中' : '保存'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text('时间按本机时区保存', style: labelStyle),
          ],
        ),
      ),
    );
  }

  Widget _timeRow(
    BuildContext context, {
    required String label,
    required DateTime value,
    required VoidCallback onPickDate,
    VoidCallback? onPickTime,
  }) {
    final palette = AppPalette.of(context);
    final date = '${value.year}-${value.month.toString().padLeft(2, '0')}-'
        '${value.day.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: Text(label, style: TextStyle(color: palette.hint)),
          ),
          Expanded(
            child: OutlinedButton(
              onPressed: onPickDate,
              child: Text(date),
            ),
          ),
          if (onPickTime != null) ...[
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: onPickTime,
              child: Text(calendarClock(value)),
            ),
          ],
        ],
      ),
    );
  }
}
