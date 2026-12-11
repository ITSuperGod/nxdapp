import 'package:flutter/material.dart';

import '../../core/colors.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/ui/app_bottom_sheet.dart';
import '../../mini_apps/calendar/calendar_controller.dart';
import '../../mini_apps/calendar/calendar_models.dart';

/// 打开「检索日程」弹层：按标题、备注、地点搜索，点结果跳到对应日期。
Future<void> showCalendarLibrarySheet(
  BuildContext context,
  CalendarController controller,
) => showAppModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _LibrarySheet(controller: controller),
);

class _LibrarySheet extends StatefulWidget {
  const _LibrarySheet({required this.controller});

  final CalendarController controller;

  @override
  State<_LibrarySheet> createState() => _LibrarySheetState();
}

class _LibrarySheetState extends State<_LibrarySheet> {
  final TextEditingController _query = TextEditingController();
  List<CalendarEvent> _results = const [];

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _search(String value) {
    setState(() => _results = widget.controller.search(value));
  }

  void _openEvent(CalendarEvent event) {
    widget.controller.selectDate(event.start);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '检索日程',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: palette.titleText,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '按标题、备注或地点查找手动日程',
            style: TextStyle(fontSize: 13, color: palette.hint),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _query,
            autofocus: true,
            onChanged: _search,
            decoration: const InputDecoration(
              hintText: '例如：报销、开会、明德楼',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          if (_query.text.trim().isNotEmpty && _results.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                '没有匹配的日程',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.hint),
              ),
            ),
          if (_results.isNotEmpty)
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _results.length,
                itemBuilder: (context, index) {
                  final event = _results[index];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.event_note, color: palette.accent),
                    title: Text(
                      event.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      _subtitle(event),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => _openEvent(event),
                  );
                },
              ),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              AppNavigation.push(context, '/apps/timetable');
            },
            icon: const Icon(Icons.table_chart_outlined, size: 18),
            label: const Text('管理课表与考试'),
          ),
        ],
      ),
    );
  }

  static String _subtitle(CalendarEvent event) {
    final date =
        '${event.start.year}-${event.start.month.toString().padLeft(2, '0')}-'
        '${event.start.day.toString().padLeft(2, '0')}';
    if (event.allDay) return '$date · 全天';
    return '$date · ${calendarClock(event.start)}–${calendarClock(event.end)}'
        '${event.location.isEmpty ? '' : ' · ${event.location}'}';
  }
}
