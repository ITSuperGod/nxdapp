import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/app_snack_bar.dart';
import '../../../core/colors.dart';
import '../../broadcast/broadcast_settings.dart';
import '../../broadcast/broadcast_tts.dart';

/// 设置 → 播报：内容勾选、城市、语速、音色与推荐音乐偏好。
class BroadcastSettingsPage extends StatefulWidget {
  const BroadcastSettingsPage({super.key});

  @override
  State<BroadcastSettingsPage> createState() => _BroadcastSettingsPageState();
}

class _BroadcastSettingsPageState extends State<BroadcastSettingsPage> {
  final BroadcastSettingsController _settings =
      BroadcastSettingsController.instance;
  final TextEditingController _city = TextEditingController();
  final FocusNode _cityFocus = FocusNode();
  double _rate = 1.0;
  bool _previewing = false;
  StreamSubscription<BroadcastTtsEvent>? _previewSubscription;

  @override
  void initState() {
    super.initState();
    _rate = _settings.value.speechRate;
    _city.text = _settings.value.city;
    unawaited(_load());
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
    _city.dispose();
    _cityFocus.dispose();
    super.dispose();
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
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('添加'),
          ),
        ],
      ),
    );
    controller.dispose();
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

  Future<void> _preview() async {
    if (_previewing) {
      await BroadcastTts.instance.stop();
      return;
    }
    try {
      if (!await BroadcastTts.instance.available()) {
        if (mounted) _message('当前设备暂不支持语音播报');
        return;
      }
      _previewSubscription ??= BroadcastTts.instance.events.listen((event) {
        if (event.type == BroadcastTtsEventType.done ||
            event.type == BroadcastTtsEventType.stopped ||
            event.type == BroadcastTtsEventType.error ||
            event.type == BroadcastTtsEventType.unavailable) {
          if (mounted) setState(() => _previewing = false);
        }
      });
      await BroadcastTts.instance.speak('你好，我是星历。这是默认女声的播报效果。', rate: _rate);
      if (mounted) setState(() => _previewing = true);
    } on BroadcastTtsException catch (error) {
      if (mounted) _message(error.message);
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
                    ListTile(
                      key: Key('broadcast_voice_${voice.id}'),
                      leading: Icon(
                        voice.id == value.voiceId
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: voice.id == value.voiceId
                            ? AppPalette.of(context).accent
                            : AppPalette.of(context).hint,
                      ),
                      title: Text(voice.label),
                      subtitle: Text(voice.description),
                      onTap: () => _update(
                        value.copyWith(
                          voiceId: voice.id,
                          voiceName: voice.label,
                        ),
                      ),
                    ),
                  ListTile(
                    enabled: false,
                    leading: const Icon(Icons.upload_file_outlined),
                    title: const Text('上传音频克隆音色'),
                    subtitle: const Text('接入音色合成服务后开放'),
                  ),
                ],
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
                  '同一天固定推荐一首：填了歌曲优先用歌曲，其次用歌手，都没填就从精选里挑。'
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
                '播报文稿只在本机拼装：课程、考试和待办不会上传；天气只发送城市名，音乐只发送歌名或歌手名。',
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
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool showDivider;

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
          onChanged: onChanged,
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
