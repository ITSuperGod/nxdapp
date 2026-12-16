import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/app_snack_bar.dart';
import '../../core/colors.dart';
import '../../core/ui/miuix_dialog.dart';
import 'canteen_api.dart';
import 'canteen_controller.dart';
import 'canteen_location_picker.dart';
import 'canteen_models.dart';
import 'canteen_widgets.dart';

/// 推荐食堂页面：匿名填写名称、地点、描述，上传 1–6 张照片和可选下单二维码。
class CanteenSubmitPage extends StatefulWidget {
  const CanteenSubmitPage({super.key, required this.controller});

  /// 食堂控制器，用于读取地点目录与提交内容。
  final CanteenController controller;

  @override
  State<CanteenSubmitPage> createState() => _CanteenSubmitPageState();
}

class _CanteenSubmitPageState extends State<CanteenSubmitPage> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _scroll = ScrollController();

  CanteenMeta? _meta;
  bool _metaLoading = true;
  String? _metaError;
  String _area = '';
  String _spot = '';
  List<CanteenUploadFile> _photos = const [];
  CanteenUploadFile? _qr;
  bool _pickingPhotos = false;
  bool _pickingQr = false;
  bool _submitting = false;
  bool _dirty = false;
  CanteenReceipt? _receipt;

  @override
  void initState() {
    super.initState();
    final cached = widget.controller.meta;
    if (cached != null) {
      _meta = cached;
      _metaLoading = false;
    } else {
      unawaited(_loadMeta());
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadMeta() async {
    setState(() {
      _metaLoading = true;
      _metaError = null;
    });
    try {
      final meta = await widget.controller.ensureMeta();
      if (!mounted) return;
      setState(() {
        _meta = meta;
        _metaLoading = false;
      });
    } on CanteenException catch (error) {
      if (!mounted) return;
      setState(() {
        _metaError = error.message;
        _metaLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _metaError = '地点信息加载失败，请稍后重试';
        _metaLoading = false;
      });
    }
  }

  void _showMessage(
    String message, {
    AppSnackBarTone tone = AppSnackBarTone.info,
  }) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(AppSnackBar(tone: tone, content: Text(message)));
  }

  void _markDirty() {
    if (!_dirty) setState(() => _dirty = true);
  }

  String get _locationLabel {
    if (_area.isEmpty) return '';
    return _spot.isEmpty ? _area : '$_area · $_spot';
  }

  Future<void> _pickLocation() async {
    final meta = _meta;
    if (meta == null) return;
    final result = await showCanteenLocationPicker(
      context: context,
      meta: meta,
      selectedArea: _area,
      selectedSpot: _spot,
      allowAll: false,
    );
    if (!mounted || result == null) return;
    setState(() {
      _area = result.area;
      _spot = result.spot;
      _dirty = true;
    });
  }

  Future<void> _pickPhotos() async {
    final meta = _meta;
    if (meta == null || _pickingPhotos) return;
    final remaining = meta.maxPhotos - _photos.length;
    if (remaining <= 0) {
      _showMessage('照片最多 ${meta.maxPhotos} 张', tone: AppSnackBarTone.warning);
      return;
    }
    setState(() => _pickingPhotos = true);
    List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles(
        dialogTitle: '选择食堂照片',
        type: FileType.custom,
        allowedExtensions: List<String>.of(canteenImageExtensions),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _pickingPhotos = false);
      _showMessage('无法打开文件选择器，请稍后重试', tone: AppSnackBarTone.error);
      return;
    }
    if (!mounted) return;
    setState(() => _pickingPhotos = false);
    if (picked.isEmpty) return;

    final added = <CanteenUploadFile>[];
    final problems = <String>[];
    var overflow = false;
    for (final file in picked) {
      if (added.length >= remaining) {
        overflow = true;
        break;
      }
      final name = file.name;
      Uint8List bytes;
      try {
        bytes = await file.readAsBytes();
      } catch (_) {
        problems.add('读取“$name”失败，请重新选择');
        continue;
      }
      final problem = canteenValidateImageFile(
        name: name,
        size: bytes.length,
        maxBytes: meta.maxPhotoBytes,
      );
      if (problem != null) {
        problems.add(problem);
        continue;
      }
      final mime = canteenImageMimeTypeForName(name);
      if (mime == null) continue;
      added.add(CanteenUploadFile(name: name, bytes: bytes, mimeType: mime));
    }
    if (!mounted) return;
    if (added.isNotEmpty) {
      setState(() {
        _photos = List.unmodifiable([..._photos, ...added]);
        _dirty = true;
      });
    }
    if (problems.isNotEmpty) {
      _showMessage(problems.first, tone: AppSnackBarTone.warning);
    } else if (overflow) {
      _showMessage(
        '照片最多 ${meta.maxPhotos} 张，已保留前 ${added.length} 张',
        tone: AppSnackBarTone.warning,
      );
    }
  }

  Future<void> _pickQr() async {
    final meta = _meta;
    if (meta == null || _pickingQr) return;
    setState(() => _pickingQr = true);
    PlatformFile? file;
    try {
      file = await FilePicker.pickFile(
        dialogTitle: '选择下单二维码图片',
        type: FileType.custom,
        allowedExtensions: List<String>.of(canteenImageExtensions),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _pickingQr = false);
      _showMessage('无法打开文件选择器，请稍后重试', tone: AppSnackBarTone.error);
      return;
    }
    if (!mounted) return;
    if (file == null) {
      setState(() => _pickingQr = false);
      return;
    }
    final name = file.name;
    Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } catch (_) {
      if (!mounted) return;
      setState(() => _pickingQr = false);
      _showMessage('读取二维码图片失败，请重新选择', tone: AppSnackBarTone.error);
      return;
    }
    if (!mounted) return;
    final problem = canteenValidateImageFile(
      name: name,
      size: bytes.length,
      maxBytes: meta.maxQrBytes,
      qr: true,
    );
    if (problem != null) {
      setState(() => _pickingQr = false);
      _showMessage(problem, tone: AppSnackBarTone.warning);
      return;
    }
    final mime = canteenImageMimeTypeForName(name);
    setState(() {
      _pickingQr = false;
      if (mime != null) {
        _qr = CanteenUploadFile(name: name, bytes: bytes, mimeType: mime);
        _dirty = true;
      }
    });
  }

  Future<void> _submit() async {
    final meta = _meta;
    if (meta == null || _submitting) return;
    final problem = canteenValidateSubmission(
      meta: meta,
      name: _name.text,
      area: _area,
      spot: _spot,
      description: _description.text,
      photoCount: _photos.length,
    );
    if (problem != null) {
      _showMessage(problem, tone: AppSnackBarTone.warning);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _submitting = true);
    try {
      final receipt = await widget.controller.submit(
        name: _name.text.trim(),
        area: _area,
        spot: _spot,
        description: _description.text.trim(),
        photos: List<CanteenUploadFile>.unmodifiable(_photos),
        qr: _qr,
      );
      if (!mounted) return;
      setState(() {
        _receipt = receipt;
        _submitting = false;
        _dirty = false;
      });
      unawaited(widget.controller.refresh());
    } on CanteenException catch (error) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showMessage(error.message, tone: AppSnackBarTone.error);
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showMessage('提交失败，请稍后重试', tone: AppSnackBarTone.error);
    }
  }

  void _continueSubmit() {
    setState(() {
      _receipt = null;
      _name.clear();
      _description.clear();
      _area = '';
      _spot = '';
      _photos = const [];
      _qr = null;
      _dirty = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final meta = _meta;
    final receipt = _receipt;
    final canLeave = !_dirty || receipt != null;
    return PopScope<bool>(
      canPop: canLeave,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (_submitting) {
          _showMessage('正在提交，请稍候…', tone: AppSnackBarTone.info);
          return;
        }
        final navigator = Navigator.of(context);
        final leave = await showMiuixConfirmDialog(
          context,
          title: '放弃本次推荐？',
          message: '填写的内容和已选图片都不会保存。',
          confirmLabel: '放弃',
          cancelLabel: '继续填写',
          destructive: true,
        );
        if (leave) navigator.pop(false);
      },
      child: Scaffold(
        backgroundColor: palette.pageBg,
        appBar: AppBar(title: Text(receipt != null ? '提交成功' : '推荐食堂')),
        body: _buildBody(context, meta, receipt),
        bottomNavigationBar: receipt == null && meta != null
            ? _SubmitBar(submitting: _submitting, onSubmit: _submit)
            : null,
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    CanteenMeta? meta,
    CanteenReceipt? receipt,
  ) {
    final palette = AppPalette.of(context);
    if (receipt != null) {
      return _ReceiptView(
        receipt: receipt,
        onContinue: _continueSubmit,
        onDone: () => Navigator.of(context).pop(true),
      );
    }
    if (_metaLoading && meta == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 14),
            Text(
              '正在加载地点信息…',
              style: TextStyle(fontSize: 14, color: palette.labelText),
            ),
          ],
        ),
      );
    }
    if (meta == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: 44, color: palette.hint),
              const SizedBox(height: 12),
              Text(
                _metaError ?? '地点信息加载失败',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: palette.titleText,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => unawaited(_loadMeta()),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }

    final locationLabel = _locationLabel;
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        CanteenCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const CanteenSectionTitle('基本信息'),
              const SizedBox(height: 14),
              TextField(
                controller: _name,
                maxLength: meta.maxName,
                textInputAction: TextInputAction.next,
                onChanged: (_) => _markDirty(),
                decoration: _inputDecoration(
                  context,
                  label: '食堂名称',
                  hint: '例如：西老2层麻辣香锅',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '所在地点',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.labelText,
                ),
              ),
              const SizedBox(height: 6),
              Material(
                color: palette.pageBg,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => unawaited(_pickLocation()),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: palette.divider),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.place_rounded,
                          size: 19,
                          color: canteenAccentOf(palette),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            locationLabel.isEmpty
                                ? '请选择区域和具体地点'
                                : locationLabel,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: locationLabel.isEmpty
                                  ? FontWeight.w400
                                  : FontWeight.w600,
                              color: locationLabel.isEmpty
                                  ? palette.hint
                                  : palette.titleText,
                            ),
                          ),
                        ),
                        Icon(Icons.expand_more_rounded, color: palette.hint),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _description,
                maxLength: meta.maxDescription,
                minLines: 4,
                maxLines: 7,
                textInputAction: TextInputAction.newline,
                onChanged: (_) => _markDirty(),
                decoration: _inputDecoration(
                  context,
                  label: '介绍与推荐理由',
                  hint: '有什么招牌菜、价格如何、什么时候人多？写下来帮同学们参考',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        CanteenCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CanteenSectionTitle(
                '食堂照片',
                trailing: '${_photos.length}/${meta.maxPhotos} 张',
              ),
              const SizedBox(height: 4),
              Text(
                '至少 1 张，最多 ${meta.maxPhotos} 张，单张不超过 ${meta.maxPhotoMb}MB；第一张会作为封面。',
                style: TextStyle(
                  fontSize: 12.5,
                  color: palette.hint,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (var index = 0; index < _photos.length; index++)
                    _SelectedImage(
                      file: _photos[index],
                      cover: index == 0,
                      onRemove: () {
                        setState(() {
                          _photos = List.unmodifiable(
                            [..._photos]..removeAt(index),
                          );
                          _dirty = true;
                        });
                      },
                    ),
                  if (_photos.length < meta.maxPhotos)
                    _AddImageTile(
                      label: '添加照片',
                      icon: Icons.add_photo_alternate_rounded,
                      busy: _pickingPhotos,
                      onTap: () => unawaited(_pickPhotos()),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        CanteenCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const CanteenSectionTitle('下单二维码（可选）'),
              const SizedBox(height: 4),
              Text(
                '如果有该食堂或窗口的小程序/点餐码，可以上传方便同学扫码；仅支持 JPG、PNG、WebP、GIF，不超过 ${meta.maxQrMb}MB。',
                style: TextStyle(
                  fontSize: 12.5,
                  color: palette.hint,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              if (_qr case final qr?)
                Row(
                  children: [
                    _SelectedImage(
                      file: qr,
                      onRemove: () {
                        setState(() {
                          _qr = null;
                          _dirty = true;
                        });
                      },
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            qr.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: palette.titleText,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _formatFileSize(qr.size),
                            style: TextStyle(fontSize: 12, color: palette.hint),
                          ),
                          const SizedBox(height: 6),
                          TextButton.icon(
                            onPressed: _pickingQr
                                ? null
                                : () => unawaited(_pickQr()),
                            icon: const Icon(
                              Icons.swap_horiz_rounded,
                              size: 17,
                            ),
                            label: const Text('更换二维码'),
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              else
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _pickingQr ? null : () => unawaited(_pickQr()),
                    icon: _pickingQr
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.qr_code_2_rounded, size: 18),
                    label: const Text('选择二维码图片'),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: canteenTintOf(palette, alpha: palette.isDark ? 0.14 : 0.08),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 18,
                color: canteenAccentOf(palette),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '匿名提交：不记录你的身份、学号或任何个人信息。内容经后台审核通过后才会公开展示，提交后只需等待，无需重复提交。',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: palette.labelText,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  InputDecoration _inputDecoration(
    BuildContext context, {
    required String label,
    required String hint,
  }) {
    final palette = AppPalette.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: palette.divider),
    );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      hintMaxLines: 3,
      filled: true,
      fillColor: palette.pageBg,
      alignLabelWithHint: true,
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: canteenAccentOf(palette), width: 1.5),
      ),
    );
  }
}

String _formatFileSize(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '$bytes B';
}

// ==================== 图片选择 ====================

class _SelectedImage extends StatelessWidget {
  const _SelectedImage({
    required this.file,
    this.cover = false,
    required this.onRemove,
  });

  final CanteenUploadFile file;
  final bool cover;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return SizedBox(
      width: 96,
      height: 96,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(
              file.bytes,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (context, error, stackTrace) =>
                  const CanteenImageFallback(iconSize: 24),
            ),
          ),
          if (cover)
            Positioned(
              left: 5,
              bottom: 5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  child: Text(
                    '封面',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            right: 3,
            top: 3,
            child: Semantics(
              button: true,
              label: '移除 ${file.name}',
              child: InkResponse(
                onTap: onRemove,
                radius: 16,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: palette.isDark
                        ? Colors.black.withValues(alpha: 0.72)
                        : Colors.black.withValues(alpha: 0.58),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddImageTile extends StatelessWidget {
  const _AddImageTile({
    required this.label,
    required this.icon,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    return Material(
      color: palette.pageBg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: busy ? null : onTap,
        child: Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: palette.divider),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (busy)
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: accent,
                  ),
                )
              else
                Icon(icon, size: 26, color: accent),
              const SizedBox(height: 6),
              Text(
                busy ? '读取中…' : label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.labelText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ==================== 回执与底部提交栏 ====================

class _ReceiptView extends StatelessWidget {
  const _ReceiptView({
    required this.receipt,
    required this.onContinue,
    required this.onDone,
  });

  final CanteenReceipt receipt;
  final VoidCallback onContinue;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    final message = receipt.message.isEmpty
        ? '感谢分享！审核通过后就会出现在食堂列表里，无需再次提交。'
        : receipt.message;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        24,
        40,
        24,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Center(
          child: Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: palette.success.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.check_circle_rounded,
              size: 48,
              color: palette.success,
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          receipt.receipt,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: palette.titleText,
            height: 1.3,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14.5,
            color: palette.labelText,
            height: 1.55,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '这是匿名提交，我们不会记录你的身份，也不会单独通知审核结果。',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: palette.hint, height: 1.5),
        ),
        const SizedBox(height: 28),
        FilledButton(
          onPressed: onContinue,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            backgroundColor: accent,
            foregroundColor: canteenOnAccentOf(context),
          ),
          child: const Text('继续推荐另一家'),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: onDone,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
          child: const Text('完成'),
        ),
      ],
    );
  }
}

class _SubmitBar extends StatelessWidget {
  const _SubmitBar({required this.submitting, required this.onSubmit});

  final bool submitting;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    return Material(
      color: palette.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: palette.divider)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: FilledButton(
              onPressed: submitting ? null : onSubmit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                backgroundColor: accent,
                foregroundColor: canteenOnAccentOf(context),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: submitting
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: canteenOnAccentOf(context),
                          ),
                        ),
                        SizedBox(width: 10),
                        Text('正在提交…'),
                      ],
                    )
                  : const Text('匿名提交'),
            ),
          ),
        ),
      ),
    );
  }
}
