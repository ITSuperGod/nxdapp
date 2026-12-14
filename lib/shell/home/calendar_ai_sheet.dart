import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/colors.dart';
import '../../core/logging/app_log.dart';
import '../../core/ui/app_bottom_sheet.dart';
import '../../mini_apps/calendar/calendar_ai.dart';
import '../../mini_apps/calendar/calendar_controller.dart';
import '../../mini_apps/calendar/calendar_models.dart';
import '../../mini_apps/calendar/calendar_voice.dart';

/// 打开「添加日程」弹层：自然语言或语音转写后交给 AI 解析。
Future<void> showCalendarAiSheet(
  BuildContext context,
  CalendarController controller, {
  CalendarAiClient? ai,
  CalendarVoice? voice,
}) => showAppModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _AiSheet(controller: controller, ai: ai, voice: voice),
);

class _AiSheet extends StatefulWidget {
  const _AiSheet({required this.controller, this.ai, this.voice});

  final CalendarController controller;
  final CalendarAiClient? ai;
  final CalendarVoice? voice;

  @override
  State<_AiSheet> createState() => _AiSheetState();
}

class _AiSheetState extends State<_AiSheet> {
  static final _log = AppLog.logger('shell.home.calendar_ai');
  final TextEditingController _text = TextEditingController();
  final List<CalendarAiDraft> _drafts = [];
  StreamSubscription<CalendarSpeechEvent>? _voiceSubscription;

  bool _busy = false;
  bool _listening = false;
  bool _awaitingResult = false;
  bool _voiceAvailable = false;
  String _partial = '';
  String _message = '';

  CalendarVoice get _voice => widget.voice ?? CalendarVoice.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_initVoice());
  }

  Future<void> _initVoice() async {
    final available = await _voice.available();
    if (!mounted) return;
    setState(() => _voiceAvailable = available);
    // 没有原生实现（测试、桌面、iOS）时不订阅事件通道，避免无意义的错误提示。
    if (!available) return;
    _voiceSubscription = _voice.events.listen(_onVoiceEvent);
  }

  @override
  void dispose() {
    _voiceSubscription?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _onVoiceEvent(CalendarSpeechEvent event) {
    if (!mounted) return;
    switch (event.type) {
      case 'partial':
        setState(() => _partial = event.text);
      case 'final':
        setState(() {
          _partial = '';
          _listening = false;
          _awaitingResult = false;
          if (event.text.isNotEmpty) _text.text = event.text;
        });
      case 'error':
        setState(() {
          _partial = '';
          _listening = false;
          _awaitingResult = false;
          _message = '语音识别未完成，可改用文字输入';
        });
      default:
        break;
    }
  }

  Future<void> _beginVoice() async {
    if (_busy || _awaitingResult) return;
    FocusScope.of(context).unfocus();
    final granted = await _voice.requestPermission();
    if (!mounted) return;
    if (!granted) {
      setState(() => _message = '未获得麦克风权限，请改用文字输入');
      return;
    }
    try {
      await _voice.start();
      if (mounted) setState(() => _listening = true);
    } catch (_) {
      if (mounted) setState(() => _message = '无法启动语音识别，请改用文字输入');
    }
  }

  Future<void> _endVoice() async {
    if (!_listening) return;
    setState(() {
      _listening = false;
      _awaitingResult = true;
    });
    await _voice.stop();
  }

  Future<void> _parse() async {
    final text = _text.text.trim();
    if (text.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      final drafts = await widget.controller.parseWithAi(
        text,
        client: widget.ai,
      );
      if (!mounted) return;
      setState(() {
        _drafts
          ..clear()
          ..addAll(drafts);
        _message = drafts.isEmpty ? '没有识别到日程，换个说法试试' : '已解析，请确认后保存';
      });
    } on CalendarAiException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) setState(() => _message = '解析失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveAll() async {
    if (_busy || _drafts.isEmpty) return;
    setState(() {
      _busy = true;
      _message = '';
    });
    var savedCount = 0;
    try {
      // 先校验全部草稿，避免前几条已保存后才发现后续格式错误。
      final prepared =
          <
            ({
              String title,
              DateTime start,
              DateTime end,
              bool allDay,
              String location,
              int? reminder,
            })
          >[];
      for (final draft in List<CalendarAiDraft>.of(_drafts)) {
        final range = CalendarController.draftRange(draft);
        final reminderText = draft.reminder.trim();
        final reminder = reminderText.isEmpty
            ? null
            : int.tryParse(reminderText);
        if (reminderText.isNotEmpty &&
            (reminder == null || reminder < 0 || reminder > 10080)) {
          throw const FormatException('提醒分钟需在 0～10080 之间');
        }
        prepared.add((
          title: draft.title,
          start: range.start,
          end: range.end,
          allDay: range.allDay,
          location: draft.location,
          reminder: reminder,
        ));
      }
      for (final item in prepared) {
        await widget.controller.saveEvent(
          title: item.title,
          start: item.start,
          end: item.end,
          allDay: item.allDay,
          location: item.location,
          reminderMinutes: item.reminder,
          source: CalendarEventSource.llm,
        );
        savedCount++;
        // 已保存的草稿立即移除，后续失败重试时不会重复创建。
        if (mounted) {
          setState(() {
            if (_drafts.isNotEmpty) _drafts.removeAt(0);
          });
        }
      }
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text('已添加 $savedCount 条日程')));
        Navigator.of(context).pop();
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _message = '保存失败：${error.message}');
    } catch (error, stackTrace) {
      _log.warning(
        'save_failed',
        error: error,
        stackTrace: stackTrace,
        fields: {'saved_count': savedCount, 'pending_count': _drafts.length},
      );
      if (mounted) {
        setState(() {
          _message = savedCount > 0
              ? '已保存 $savedCount 条，其余保存失败，请重试'
              : '保存失败，请稍后重试';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '添加日程',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: palette.titleText,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '轻点输入，或长按麦克风说出计划',
              style: TextStyle(fontSize: 13, color: palette.hint),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    minLines: 1,
                    maxLines: 3,
                    enabled: !_busy,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _parse(),
                    decoration: const InputDecoration(
                      hintText: '例如：明天下午三点在明德楼开会',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                if (_voiceAvailable) ...[
                  const SizedBox(width: 8),
                  GestureDetector(
                    onLongPressStart: (_) => _beginVoice(),
                    onLongPressEnd: (_) => _endVoice(),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _listening
                            ? palette.accent
                            : palette.accent.withValues(alpha: 0.12),
                      ),
                      child: Icon(
                        Icons.mic,
                        color: _listening ? palette.surface : palette.accent,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _busy || _listening ? null : _parse,
                  child: Text(_busy ? '解析中' : '发送'),
                ),
              ],
            ),
            if (_listening || _awaitingResult) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(
                minHeight: 2,
                color: palette.accent,
                backgroundColor: palette.divider,
              ),
              const SizedBox(height: 4),
              Text(
                _listening
                    ? (_partial.isEmpty ? '正在聆听，请说出你的安排…' : _partial)
                    : '正在转写语音…',
                style: TextStyle(fontSize: 12, color: palette.hint),
              ),
            ],
            if (_message.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                _message,
                style: TextStyle(fontSize: 13, color: palette.labelText),
              ),
            ],
            const SizedBox(height: 12),
            for (var index = 0; index < _drafts.length; index++)
              _draftCard(context, index),
            if (_drafts.isNotEmpty) ...[
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _busy ? null : _saveAll,
                child: Text('确认保存 ${_drafts.length} 条日程'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _draftCard(BuildContext context, int index) {
    final palette = AppPalette.of(context);
    final draft = _drafts[index];
    void update(CalendarAiDraft next) => setState(() => _drafts[index] = next);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '日程 ${index + 1} · 置信度 ${(draft.confidence * 100).round()}%',
              style: TextStyle(fontSize: 12, color: palette.hint),
            ),
            const SizedBox(height: 8),
            TextFormField(
              initialValue: draft.title,
              decoration: const InputDecoration(
                labelText: '标题',
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => update(draft.copyWith(title: value)),
            ),
            const SizedBox(height: 8),
            TextFormField(
              initialValue: draft.start,
              decoration: const InputDecoration(
                labelText: '开始（ISO8601）',
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => update(draft.copyWith(start: value)),
            ),
            const SizedBox(height: 8),
            TextFormField(
              initialValue: draft.end,
              decoration: const InputDecoration(
                labelText: '结束（不包含此刻）',
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => update(draft.copyWith(end: value)),
            ),
            const SizedBox(height: 8),
            TextFormField(
              initialValue: draft.location,
              decoration: const InputDecoration(
                labelText: '地点',
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => update(draft.copyWith(location: value)),
            ),
            const SizedBox(height: 8),
            TextFormField(
              initialValue: draft.reminder,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '提前提醒分钟（留空不提醒）',
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => update(draft.copyWith(reminder: value)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: draft.allDay,
              title: const Text('全天日程'),
              onChanged: (value) => update(draft.copyWith(allDay: value)),
            ),
          ],
        ),
      ),
    );
  }
}
