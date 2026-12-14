import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/app_snack_bar.dart';
import '../../../core/colors.dart';
import '../../../core/logging/app_log.dart';
import '../../../mini_apps/timetable/timetable_controller.dart';
import '../../broadcast/broadcast_settings.dart';
import '../../broadcast/broadcast_tts.dart';
import '../../broadcast/broadcast_voice.dart';

/// 设置 → 播报：内容勾选、城市、语速、音色与推荐音乐偏好。
class BroadcastSettingsPage extends StatefulWidget {
  const BroadcastSettingsPage({super.key});

  @override
  State<BroadcastSettingsPage> createState() => _BroadcastSettingsPageState();
}

class _BroadcastSettingsPageState extends State<BroadcastSettingsPage> {
  static final _log = AppLog.logger('shell.profile.broadcast_settings');
  final BroadcastSettingsController _settings =
      BroadcastSettingsController.instance;
  final TextEditingController _city = TextEditingController();
  final FocusNode _cityFocus = FocusNode();
  double _rate = 1.0;
  bool _previewing = false;
  StreamSubscription<BroadcastTtsEvent>? _previewSubscription;

  /// 是否已连接情侣课表；没连接时「TA 的课」开关置灰。
  bool _coupleConnected = false;

  List<BroadcastOnlineVoice> _onlineVoices = const <BroadcastOnlineVoice>[];
  bool _voicesLoading = false;
  String? _voicesError;

  @override
  void initState() {
    super.initState();
    _rate = _settings.value.speechRate;
    _city.text = _settings.value.city;
    unawaited(_load());
    unawaited(_loadVoices());
    unawaited(_loadCoupleState());
  }

  /// 读一次「有没有情侣课表」，决定「TA 的课」开关是否可用。
  Future<void> _loadCoupleState() async {
    final timetable = TimetableController.instance;
    try {
      await timetable.ensureLocalReady();
    } catch (_) {
      // 读不出本地课表时按未连接处理，开关置灰即可。
    }
    if (!mounted) return;
    final connected = timetable.hasCoupleSchedule;
    if (connected == _coupleConnected) return;
    setState(() => _coupleConnected = connected);
  }

  Future<void> _load() async {
    await _settings.load();
    if (!mounted) return;
    if (!_cityFocus.hasFocus) {
      setState(() {
        _rate = _settings.value.speechRate;
        _city.text = _settings.value.city;
      });
    }
  }

  @override
  void dispose() {
    _previewSubscription?.cancel();
    unawaited(BroadcastSpeechPlayer.instance.stop());
    _city.dispose();
    _cityFocus.dispose();
    super.dispose();
  }

  /// 拉取服务端音色列表；失败时保留系统音色并允许重试。
  Future<void> _loadVoices() async {
    if (_voicesLoading) return;
    setState(() {
      _voicesLoading = true;
      _voicesError = null;
    });
    try {
      final voices = await BroadcastVoiceClient.instance.fetchVoices();
      if (!mounted) return;
      setState(() {
        _onlineVoices = voices;
        _voicesLoading = false;
      });
    } on BroadcastVoiceException catch (error) {
      if (!mounted) return;
      setState(() {
        _voicesLoading = false;
        _voicesError = error.message;
      });
    }
  }

  Future<void> _update(BroadcastSettings next) => _settings.update(next);

  void _message(String text) {
    ScaffoldMessenger.of(context)
        .showSnackBar(AppSnackBar(content: Text(text)));
  }

  Future<void> _saveCity() async {
    final city = _city.text.trim();
    if (city.isEmpty) {
      _city.text = _settings.value.city;
      _message('城市不能为空');
      return;
    }
    await _update(_settings.value.copyWith(city: city));
    if (mounted) _message('天气城市已保存');
  }

  Future<String?> _askText(String title, String hint) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _TextPromptDialog(title: title, hint: hint),
    );
    final text = value?.trim() ?? '';
    return text.isEmpty ? null : text;
  }

  Future<void> _addFavorite({required bool artist}) async {
    final text = await _askText(
      artist ? '添加喜欢的歌手' : '添加喜欢的歌曲',
      artist ? '例如：周杰伦' : '例如：晴天',
    );
    if (text == null || !mounted) return;
    final current = _settings.value;
    final list = artist
        ? [...current.favoriteArtists]
        : [...current.favoriteSongs];
    if (list.contains(text)) {
      _message('已经添加过了');
      return;
    }
    if (list.length >= 50) {
      _message('最多添加 50 个');
      return;
    }
    list.add(text);
    await _update(
      artist
          ? current.copyWith(favoriteArtists: list)
          : current.copyWith(favoriteSongs: list),
    );
  }

  Future<void> _removeFavorite({
    required bool artist,
    required String value,
  }) async {
    final current = _settings.value;
    final list = artist
        ? ([...current.favoriteArtists]..remove(value))
        : ([...current.favoriteSongs]..remove(value));
    await _update(
      artist
          ? current.copyWith(favoriteArtists: list)
          : current.copyWith(favoriteSongs: list),
    );
  }

  static const _previewText = '你好，我是星历。今天的天气、课程和待办都整理好了。';

  Future<void> _preview() async {
    if (_previewing) {
      await BroadcastTts.instance.stop();
      await BroadcastSpeechPlayer.instance.stop();
      if (mounted) setState(() => _previewing = false);
      return;
    }
    final voiceId = _settings.value.voiceId;
    setState(() => _previewing = true);
    if (BroadcastVoice.isOnlineId(voiceId)) {
      try {
        final bytes = await BroadcastVoiceClient.instance.synthesize(
          text: _previewText,
          voice: voiceId,
          rate: _rate,
        );
        if (!mounted) return;
        await BroadcastSpeechPlayer.instance.play(bytes);
      } on BroadcastVoiceException catch (error) {
        if (mounted) _message(error.message);
      } catch (error, stackTrace) {
        _log.warning('preview_failed', error: error, stackTrace: stackTrace);
        if (mounted) _message('在线音色播放失败，请稍后重试');
      } finally {
        if (mounted) setState(() => _previewing = false);
      }
      return;
    }
    var started = false;
    try {
      if (!await BroadcastTts.instance.available()) {
        if (mounted) _message('当前设备暂不支持语音播报');
        return;
      }
      _previewSubscription ??= BroadcastTts.instance.events.listen((event) {
        if (BroadcastVoice.isOnlineId(_settings.value.voiceId)) return;
        if (event.type == BroadcastTtsEventType.done ||
            event.type == BroadcastTtsEventType.stopped ||
            event.type == BroadcastTtsEventType.error ||
            event.type == BroadcastTtsEventType.unavailable) {
          if (mounted) setState(() => _previewing = false);
        }
      });
      await BroadcastTts.instance.speak(_previewText, rate: _rate);
      started = true;
    } on BroadcastTtsException catch (error) {
      if (mounted) _message(error.message);
    } catch (error, stackTrace) {
      _log.warning('preview_failed', error: error, stackTrace: stackTrace);
      if (mounted) _message('系统音色播放失败，请稍后重试');
    } finally {
      // 启动失败或停止事件先到时统一复位；成功启动后由事件回调复位。
      if (!started && mounted) setState(() => _previewing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('播报')),
      body: ListenableBuilder(
        listenable: _settings,
        builder: (context, _) {
          final value = _settings.value;
          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              16 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              const _SectionLabel('播报内容'),
              _Card(
                children: [
                  _SwitchRow(
                    key: const Key('broadcast_toggle_weather'),
                    icon: Icons.wb_cloudy_outlined,
                    title: '天气',
                    subtitle: '当前城市与今日温度',
                    value: value.weatherEnabled,
                    onChanged: (next) =>
                        _update(value.copyWith(weatherEnabled: next)),
                  ),
                  _SwitchRow(
                    key: const Key('broadcast_toggle_courses'),
                    icon: Icons.calendar_today_outlined,
                    title: '课程与考试',
                    subtitle: '今天要上的课和考试安排',
                    value: value.coursesEnabled,
                    onChanged: (next) =>
                        _update(value.copyWith(coursesEnabled: next)),
                  ),
                  _SwitchRow(
                    key: const Key('broadcast_toggle_couple'),
                    icon: Icons.favorite_border,
                    title: '加上 TA 的课（可选）',
                    subtitle: _coupleConnected
                        ? value.coursesEnabled
                              ? '在课程之后播报 TA 今天的课，需要先连接情侣课表'
                              : '需先开启上面的「课程与考试」'
                        : '还没连接情侣课表，去课表页的爱心按钮连接',
                    value: value.coupleEnabled,
                    enabled: _coupleConnected && value.coursesEnabled,
                    onChanged: (next) =>
                        _update(value.copyWith(coupleEnabled: next)),
                  ),
                  _SwitchRow(
                    key: const Key('broadcast_toggle_todos'),
                    icon: Icons.checklist_outlined,
                    title: '待办',
                    subtitle: '今天还没完成的待办',
                    value: value.todosEnabled,
                    onChanged: (next) =>
                        _update(value.copyWith(todosEnabled: next)),
                  ),
                  _SwitchRow(
                    key: const Key('broadcast_toggle_music'),
                    icon: Icons.music_note_outlined,
                    title: '今日推荐音乐',
                    subtitle: '每天一首可在线播放的免费曲目',
                    value: value.musicEnabled,
                    onChanged: (next) =>
                        _update(value.copyWith(musicEnabled: next)),
                    showDivider: false,
                  ),
                ],
              ),
              const _SectionLabel('天气城市'),
              _Card(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('broadcast_city'),
                            controller: _city,
                            focusNode: _cityFocus,
                            textInputAction: TextInputAction.done,
                            decoration: const InputDecoration(
                              labelText: '城市',
                              hintText: '例如：南京',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            onSubmitted: (_) => _saveCity(),
                          ),
                        ),
                        IconButton(
                          tooltip: '保存城市',
                          onPressed: _saveCity,
                          icon: const Icon(Icons.check),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const _SectionLabel('音色'),
              _Card(
                children: [
                  for (final voice in BroadcastVoice.builtIn)
                    _VoiceTile(
                      key: Key('broadcast_voice_${voice.id}'),
                      title: voice.label,
                      subtitle: voice.description,
                      selected: value.voiceId == voice.id,
                      onTap: () => _update(
                        value.copyWith(
                          voiceId: voice.id,
                          voiceName: voice.label,
                        ),
                      ),
                    ),
                  if (_voicesLoading)
                    const ListTile(
                      leading: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      title: Text('正在获取在线音色'),
                      subtitle: Text('需要联网，首次加载稍慢'),
                    )
                  else if (_voicesError != null)
                    ListTile(
                      leading: Icon(
                        Icons.cloud_off_outlined,
                        color: AppPalette.of(context).warning,
                      ),
                      title: const Text('在线音色暂不可用'),
                      subtitle: Text(_voicesError!),
                      trailing: TextButton(
                        onPressed: _voicesLoading ? null : _loadVoices,
                        child: const Text('重试'),
                      ),
                    )
                  else ...[
                    for (final voice in _onlineVoices)
                      _VoiceTile(
                        key: Key('broadcast_voice_${voice.id}'),
                        title: voice.label,
                        subtitle: voice.description,
                        selected: value.voiceId == voice.id,
                        onTap: () => _update(
                          value.copyWith(
                            voiceId: voice.id,
                            voiceName: voice.label,
                          ),
                        ),
                      ),
                    if (BroadcastVoice.isOnlineId(value.voiceId) &&
                        !_onlineVoices.any(
                          (voice) => voice.id == value.voiceId,
                        ))
                      ListTile(
                        leading: Icon(
                          Icons.warning_amber_outlined,
                          color: AppPalette.of(context).warning,
                        ),
                        title: Text(value.voiceName),
                        subtitle: const Text('服务端已不提供该音色，播报会回落到系统语音'),
                      ),
                  ],
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                child: Text(
                  '在线音色由服务端合成，比系统语音自然。选中后播报文稿会发到自己的服务器，'
                  '再由它转发给微软语音服务；不选就不发。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: AppPalette.of(context).hint,
                  ),
                ),
              ),
              const _SectionLabel('语速'),
              _Card(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: Row(
                      children: [
                        Text(
                          '慢',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppPalette.of(context).hint,
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            key: const Key('broadcast_rate'),
                            value: _rate,
                            min: 0.5,
                            max: 2.0,
                            divisions: 15,
                            label: '${_rate.toStringAsFixed(1)}×',
                            onChanged: (next) => setState(() => _rate = next),
                            onChangeEnd: (next) =>
                                _update(value.copyWith(speechRate: next)),
                          ),
                        ),
                        Text(
                          '快',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppPalette.of(context).hint,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const _SectionLabel('今日推荐音乐'),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                child: Text(
                  '播报结束后会自动接着播放；点「下一首」会按喜好随机换一首，同一天不重复听同一首。'
                  '热门原唱大多需要会员，实际播放的是可用的现场版或翻唱，界面上会如实显示。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: AppPalette.of(context).hint,
                  ),
                ),
              ),
              _Card(
                children: [
                  _FavoriteRow(
                    title: '喜欢的歌手',
                    values: value.favoriteArtists,
                    onAdd: () => _addFavorite(artist: true),
                    onRemove: (item) =>
                        _removeFavorite(artist: true, value: item),
                  ),
                  _FavoriteRow(
                    title: '喜欢的歌曲',
                    values: value.favoriteSongs,
                    onAdd: () => _addFavorite(artist: false),
                    onRemove: (item) =>
                        _removeFavorite(artist: false, value: item),
                    showDivider: false,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                key: const Key('broadcast_preview'),
                onPressed: _preview,
                icon: Icon(
                  _previewing ? Icons.stop_rounded : Icons.volume_up_outlined,
                ),
                label: Text(_previewing ? '停止试听' : '试听音色'),
              ),
              const SizedBox(height: 8),
              Text(
                '播报文稿在本机拼装。用系统语音时文稿不离开手机；只有选择了在线音色，'
                '文稿才会发到自己的服务器合成语音。天气只发送城市名，音乐只发送歌名或歌手名。',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: AppPalette.of(context).hint,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 输入歌手或歌曲名的对话框；自行持有并释放输入控制器。
class _TextPromptDialog extends StatefulWidget {
  const _TextPromptDialog({required this.title, required this.hint});

  final String title;
  final String hint;

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 40,
        decoration: InputDecoration(hintText: widget.hint),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('添加'),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 6),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: TextStyle(color: palette.labelText, fontSize: 13),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.showDivider = true,
    this.enabled = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool showDivider;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      children: [
        SwitchListTile(
          contentPadding: const EdgeInsets.fromLTRB(16, 2, 12, 2),
          secondary: Icon(icon, color: value ? palette.accent : palette.hint),
          title: Text(title),
          subtitle: Text(subtitle),
          value: value,
          onChanged: enabled ? onChanged : null,
        ),
        if (showDivider)
          Divider(
            height: 1,
            indent: 56,
            endIndent: 16,
            color: palette.rowDivider,
          ),
      ],
    );
  }
}

class _VoiceTile extends StatelessWidget {
  const _VoiceTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListTile(
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
        color: selected ? palette.accent : palette.hint,
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      onTap: onTap,
    );
  }
}

class _FavoriteRow extends StatelessWidget {
  const _FavoriteRow({
    required this.title,
    required this.values,
    required this.onAdd,
    required this.onRemove,
    this.showDivider = true,
  });

  final String title;
  final List<String> values;
  final VoidCallback onAdd;
  final ValueChanged<String> onRemove;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: palette.titleText,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('添加'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: values.isEmpty
              ? Text(
                  '还没有添加',
                  style: TextStyle(fontSize: 12, color: palette.hint),
                )
              : Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final value in values)
                      InputChip(
                        label: Text(value),
                        onDeleted: () => onRemove(value),
                      ),
                  ],
                ),
        ),
        if (showDivider)
          Divider(
            height: 1,
            indent: 16,
            endIndent: 16,
            color: palette.rowDivider,
          ),
      ],
    );
  }
}
