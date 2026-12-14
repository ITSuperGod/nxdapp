import 'package:flutter/material.dart';

import '../../core/app_snack_bar.dart';
import '../../core/colors.dart';
import '../../core/navigation/app_page.dart';
import '../../core/ui/app_bottom_sheet.dart';
import '../../core/ui/miuix_dialog.dart';
import 'timetable_controller.dart';
import 'timetable_import_page.dart';
import 'timetable_models.dart';
import 'timetable_multi_models.dart';
import 'timetable_partner_login_page.dart';
import 'timetable_theme.dart';

/// 情侣课表入口：登录 TA 的账号自动同步，或让 TA 发口令。
Future<void> showCoupleScheduleSheet(
  BuildContext context, {
  TimetableController? controller,
}) {
  final host = controller ?? TimetableController.instance;
  return showAppModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black38,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (ctx) => _CoupleScheduleSheet(controller: host),
  );
}

class _CoupleScheduleSheet extends StatefulWidget {
  const _CoupleScheduleSheet({required this.controller});

  final TimetableController controller;

  @override
  State<_CoupleScheduleSheet> createState() => _CoupleScheduleSheetState();
}

class _CoupleScheduleSheetState extends State<_CoupleScheduleSheet> {
  bool _busy = false;

  /// TA 的密码是否保存在本机；决定「现在更新」能不能静默续期。
  bool _passwordSaved = false;

  @override
  void initState() {
    super.initState();
    // 打开面板时顺手补一次状态，避免「刚绑定完但还没刷新」的空白。
    widget.controller.refreshCouplePartnerStatus();
    widget.controller.ensureCoupleLoaded();
    _loadPasswordState();
  }

  Future<void> _loadPasswordState() async {
    final saved = await widget.controller.coupleAutoRefreshAvailable();
    if (!mounted || saved == _passwordSaved) return;
    setState(() => _passwordSaved = saved);
  }

  Future<void> _openLogin() async {
    final nav = Navigator.of(context);
    nav.pop();
    await nav.push(
      AppPageRoute<void>(
        builder: (_) =>
            TimetablePartnerLoginPage(controller: widget.controller),
      ),
    );
  }

  Future<void> _openImport() async {
    final nav = Navigator.of(context);
    nav.pop();
    await nav.push(
      AppPageRoute<void>(
        builder: (_) => TimetableImportPage(
          controller: widget.controller,
          coupleMode: true,
        ),
      ),
    );
  }

  Future<void> _refreshNow() async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final ok = await widget.controller.refreshCoupleFromPortal();
    if (!mounted) return;
    setState(() => _busy = false);
    messenger.showSnackBar(
      AppSnackBar(
        tone: ok ? AppSnackBarTone.success : AppSnackBarTone.warning,
        content: Text(ok ? '已更新 TA 的课表' : '更新失败，已保留原课表，请稍后重试'),
      ),
    );
  }

  Future<void> _unlink() async {
    final confirmed = await showMiuixConfirmDialog(
      context,
      title: '解除情侣课表',
      message: '会删除本机保存的 TA 的课表、登录凭据与登录状态，立即生效且不可恢复。',
      confirmLabel: '解除',
      cancelLabel: '取消',
      destructive: true,
      confirmKey: const Key('couple_unlink_confirm'),
    );
    if (!confirmed || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final nav = Navigator.of(context);
    var closed = false;
    try {
      await widget.controller.unlinkCouplePartner();
      if (!mounted) return;
      closed = true;
      nav.pop();
      messenger.showSnackBar(
        AppSnackBar(tone: AppSnackBarTone.info, content: const Text('已解除情侣课表')),
      );
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        AppSnackBar(
          tone: AppSnackBarTone.warning,
          content: const Text('解除失败，请稍后重试'),
        ),
      );
    } finally {
      if (!closed && mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final controller = widget.controller;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.82;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Material(
        color: palette.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              final meta = controller.coupleScheduleMeta;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(palette),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: meta == null
                          ? _buildEmpty(palette)
                          : _buildLinked(palette, meta),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _header(AppPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Row(
        children: [
          const Icon(Icons.favorite, size: 16, color: Color(kCoupleAccentArgb)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '情侣课表',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: palette.titleText,
              ),
            ),
          ),
          if (_busy)
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ],
      ),
    );
  }

  Widget _buildEmpty(AppPalette palette) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '把 TA 的课表叠进你的周视图：TA 有课的格子会变成粉色，撞课时标「TA 也在这」，'
          '底部再列出你们共同的空闲时间。',
          style: TextStyle(fontSize: 13, height: 1.6, color: palette.hint),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          key: const Key('couple_login_entry'),
          onPressed: _busy ? null : _openLogin,
          icon: const Icon(Icons.lock_outline, size: 18),
          label: const Text('用 TA 的学号密码登录'),
        ),
        const SizedBox(height: 6),
        Text(
          '只读取课表；凭据加密存在本机，不上传，不影响你自己的账号。',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: palette.hint),
        ),
        const SizedBox(height: 16),
        Divider(color: palette.divider, height: 1),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          key: const Key('couple_import_entry'),
          onPressed: _busy ? null : _openImport,
          icon: const Icon(Icons.file_download_outlined, size: 18),
          label: const Text('让 TA 发一个口令（不用给密码）'),
        ),
        const SizedBox(height: 6),
        Text(
          'TA 在星历里「从口令导入」后把口令发给你，粘贴即可；不能自动更新，'
          'TA 改课后需要重发。',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, height: 1.5, color: palette.hint),
        ),
        const SizedBox(height: 18),
        _Tips(palette: palette),
      ],
    );
  }

  Widget _buildLinked(AppPalette palette, ScheduleMetadata meta) {
    final controller = widget.controller;
    final linked = controller.couplePartnerLinked;
    final studentId = controller.couplePartnerStudentId;
    final syncedAt = meta.syncedAt;
    final count = meta.courseCount;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(kCoupleAccentArgb).withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: const Color(kCoupleAccentArgb).withValues(alpha: 0.28),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                meta.name,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: palette.titleText,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                [
                  if (count != null) '$count 门课程',
                  if (studentId != null) '学号 $studentId',
                  syncedAt != null
                      ? '更新于 ${_formatTime(syncedAt)}'
                      : '口令导入 · 不会自动更新',
                ].join(' · '),
                style: TextStyle(fontSize: 12, color: palette.hint),
              ),
              if (controller.coupleRefreshFailed) ...[
                const SizedBox(height: 6),
                Text(
                  '上次自动更新失败，已保留旧课表。点「现在更新」重试。',
                  style: TextStyle(fontSize: 11, color: palette.warning),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (linked)
          ListTile(
            key: const Key('couple_refresh_now'),
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            leading: const Icon(Icons.sync, size: 20),
            title: const Text('现在更新'),
            subtitle: Text(
              _passwordSaved
                  ? '会话过期时星历会用保存的密码自动重新登录'
                  : '没有保存密码：会话过期后需要重新登录 TA 的账号',
              style: TextStyle(fontSize: 11, color: palette.hint),
            ),
            trailing: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : null,
            onTap: _busy ? null : _refreshNow,
          )
        else
          ListTile(
            key: const Key('couple_bind_entry'),
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            leading: const Icon(Icons.lock_outline, size: 20),
            title: const Text('登录 TA 的账号，改成自动更新'),
            subtitle: Text(
              '口令导入的课表只能手动替换；登录后每 12 小时自动更新一次',
              style: TextStyle(fontSize: 11, color: palette.hint),
            ),
            onTap: _busy ? null : _openLogin,
          ),
        if (!linked)
          ListTile(
            key: const Key('couple_reimport_entry'),
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            leading: const Icon(Icons.file_download_outlined, size: 20),
            title: const Text('重新导入口令'),
            subtitle: Text(
              'TA 改了课就再发一次口令，粘贴进来会替换当前课表',
              style: TextStyle(fontSize: 11, color: palette.hint),
            ),
            onTap: _busy ? null : _openImport,
          ),
        Divider(height: 16, color: palette.divider),
        SwitchListTile.adaptive(
          key: const Key('couple_overlay_switch'),
          contentPadding: EdgeInsets.zero,
          value: controller.coupleOverlayEnabled,
          onChanged: _busy
              ? null
              : (v) => controller.setCoupleOverlayEnabled(v),
          title: const Text('在周视图里显示 TA 的课'),
          subtitle: Text(
            '关闭后只在情侣课表面板里保留数据，周视图与首页日历都不显示',
            style: TextStyle(fontSize: 11, color: palette.hint),
          ),
        ),
        SwitchListTile.adaptive(
          key: const Key('couple_align_switch'),
          contentPadding: EdgeInsets.zero,
          value: controller.coupleAlignByDate,
          onChanged: _busy ? null : (v) => controller.setCoupleAlignByDate(v),
          title: const Text('按日期对齐周次'),
          subtitle: Text(
            '两边开学日期不同也能对上；同一学校时保持开启即可',
            style: TextStyle(fontSize: 11, color: palette.hint),
          ),
        ),
        Divider(height: 16, color: palette.divider),
        ListTile(
          key: const Key('couple_relogin_entry'),
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          leading: const Icon(Icons.person_outline, size: 20),
          title: Text(linked ? '换一个 TA 的账号' : '登录 TA 的账号'),
          onTap: _busy ? null : _openLogin,
        ),
        ListTile(
          key: const Key('couple_unlink_entry'),
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          leading: Icon(Icons.link_off, size: 20, color: palette.danger),
          title: Text('解除情侣课表', style: TextStyle(color: palette.danger)),
          subtitle: Text(
            '删除本机的 TA 课表与登录凭据',
            style: TextStyle(fontSize: 11, color: palette.hint),
          ),
          onTap: _busy ? null : _unlink,
        ),
      ],
    );
  }

  static String _formatTime(DateTime time) {
    String two(int v) => v.toString().padLeft(2, '0');
    final local = time.toLocal();
    return '${local.month}/${local.day} ${two(local.hour)}:${two(local.minute)}';
  }
}

/// 面板底部的三条边界说明：本地、只读、可解除。
class _Tips extends StatelessWidget {
  const _Tips({required this.palette});

  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    const items = [
      (Icons.phone_android, '只保存在这台手机'),
      (Icons.visibility_outlined, '只读取课表，不改 TA 的数据'),
      (Icons.link_off, '随时可解除并删除'),
    ];
    final colors = TimetableTheme.colorsOf(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (icon, label) in items)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: colors.chipBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 13, color: palette.hint),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(fontSize: 11, color: palette.labelText),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
