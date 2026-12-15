import 'package:flutter/material.dart';

import '../../core/colors.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/time_format.dart';
import 'campus_card_controller.dart';
import 'campus_card_models.dart';

/// 一卡通（校园卡）页面：余额与电子账户、本月收支统计、个人消费流水。
class CampusCardPage extends StatefulWidget {
  const CampusCardPage({super.key, this.controller});

  /// 可注入独立状态；默认使用全局实例。
  final CampusCardController? controller;

  @override
  State<CampusCardPage> createState() => _CampusCardPageState();
}

class _CampusCardPageState extends State<CampusCardPage> {
  late final _controller = widget.controller ?? CampusCardController.instance;

  @override
  void initState() {
    super.initState();
    _controller.ensureStarted();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(title: const Text('一卡通')),
      body: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          final c = _controller;
          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              if (!c.portalBound)
                _Card(
                  child: _Placeholder(
                    icon: Icons.link_off,
                    title: '未绑定统一门户',
                    subtitle: '一卡通查询需要门户身份，请先到「我的 → 统一门户」完成绑定。',
                    onTap: () => AppNavigation.push(context, '/portal-bind'),
                  ),
                )
              else if (c.cards.isEmpty)
                _Card(child: _EmptyState(controller: c))
              else ...[
                if (c.cards.length > 1) ...[
                  _CardSwitch(controller: c),
                  const SizedBox(height: 12),
                ],
                _Card(child: _BalanceCard(controller: c)),
                const SizedBox(height: 12),
                _Card(child: _MonthStatsCard(controller: c)),
                const SizedBox(height: 12),
                _Card(child: _TurnoverCard(controller: c)),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.controller});

  final CampusCardController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.loading && !c.loaded) {
      return const _Placeholder(
        icon: Icons.credit_card,
        title: '正在获取校园卡…',
        subtitle: '数据来自学校一卡通服务。',
      );
    }
    if (c.loaded) {
      return _Placeholder(
        icon: Icons.credit_card_off_outlined,
        title: '未查询到校园卡',
        subtitle: c.error ?? '当前账号下没有可用的校园卡。',
        isError: c.error != null,
        onTap: c.refresh,
        action: '刷新',
      );
    }
    return _Placeholder(
      icon: Icons.credit_card,
      title: '暂无数据',
      subtitle: c.error ?? '数据来自学校一卡通服务。',
      isError: c.error != null,
      onTap: c.refresh,
      action: '重试',
    );
  }
}

class _CardSwitch extends StatelessWidget {
  const _CardSwitch({required this.controller});

  final CampusCardController controller;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final c = controller;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final card in c.cards)
          _CardChip(
            key: ValueKey('campus_card_option_${card.account}'),
            card: card,
            selected: card.account == c.selectedAccount,
            palette: palette,
            onTap: () => c.selectCard(card.account),
          ),
      ],
    );
  }
}

class _CardChip extends StatelessWidget {
  const _CardChip({
    super.key,
    required this.card,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final CampusCard card;
  final bool selected;
  final AppPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? palette.accent.withValues(alpha: 0.12)
              : palette.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? palette.accent : palette.divider,
          ),
        ),
        child: Text(
          card.maskedAccount.isEmpty
              ? card.displayName
              : '${card.displayName} · ${card.maskedAccount}',
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? palette.accent : palette.labelText,
          ),
        ),
      ),
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.controller});

  final CampusCardController controller;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final c = controller;
    final detail = c.detail;
    if (detail == null) {
      return _Placeholder(
        icon: Icons.credit_card,
        title: c.loading ? '正在查询余额…' : '余额暂不可用',
        subtitle: c.error ?? '稍后重试即可重新查询。',
        isError: !c.loading && c.error != null,
        onTap: c.loading ? null : c.refresh,
        action: c.loading ? null : '重试',
      );
    }
    final statusText = detail.lost && detail.frozen
        ? '已挂失 · 已冻结'
        : detail.lost
        ? '已挂失'
        : detail.frozen
        ? '已冻结'
        : '正常';
    final statusColor = detail.isNormal ? palette.success : palette.danger;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: palette.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.credit_card, color: palette.accent, size: 21),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          detail.displayName,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: palette.titleText,
                          ),
                        ),
                        _Tag(text: statusText, color: statusColor),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (detail.maskedAccount.isNotEmpty)
                          detail.maskedAccount,
                        if (c.fetchedAt case final at?)
                          '更新于 ${formatFullTime(at)}',
                      ].join(' · '),
                      style: TextStyle(fontSize: 11, color: palette.hint),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 40,
                height: 40,
                child: c.manualRefreshing
                    ? const Center(
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : IconButton(
                        tooltip: '刷新一卡通',
                        icon: const Icon(Icons.refresh),
                        color: palette.accent,
                        onPressed: c.refresh,
                      ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: formatCampusCardMoney(detail.balanceFen),
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          color: palette.titleText,
                          height: 1.1,
                        ),
                      ),
                      TextSpan(
                        text: ' 校园卡余额',
                        style: TextStyle(
                          fontSize: 13,
                          color: palette.labelText,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!detail.isNormal) ...[
                  const SizedBox(height: 6),
                  Text(
                    detail.lost ? '卡片已挂失，请及时处理' : '卡片已冻结，请及时处理',
                    style: TextStyle(fontSize: 12, color: palette.danger),
                  ),
                ],
                if (c.error != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    c.error!,
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                if (detail.subAccounts.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Divider(height: 1, color: palette.rowDivider),
                  for (final account in detail.subAccounts) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              account.displayName,
                              style: TextStyle(
                                fontSize: 13,
                                color: palette.labelText,
                              ),
                            ),
                          ),
                          Text(
                            formatCampusCardMoney(account.balanceFen),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: palette.titleText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthStatsCard extends StatelessWidget {
  const _MonthStatsCard({required this.controller});

  final CampusCardController controller;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final stats = controller.monthStats;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '本月收支',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: palette.titleText,
                ),
              ),
              const Spacer(),
              Text(
                '按已加载 ${controller.records.length} 条流水统计',
                style: TextStyle(fontSize: 11, color: palette.hint),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _StatItem(
                  label: '本月支出',
                  value: formatCampusCardMoney(stats.spentFen),
                  detail: '${stats.expenseCount} 笔',
                  color: palette.titleText,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StatItem(
                  label: '本月充值',
                  value: formatCampusCardMoney(stats.incomeFen),
                  detail: '${stats.incomeCount} 笔',
                  color: palette.success,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatItem extends StatelessWidget {
  const _StatItem({
    required this.label,
    required this.value,
    required this.detail,
    required this.color,
  });

  final String label;
  final String value;
  final String detail;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: palette.hint)),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
        const SizedBox(height: 2),
        Text(detail, style: TextStyle(fontSize: 11, color: palette.hint)),
      ],
    );
  }
}

class _TurnoverCard extends StatelessWidget {
  const _TurnoverCard({required this.controller});

  final CampusCardController controller;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final c = controller;
    final records = c.records;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Row(
            children: [
              Text(
                '消费流水',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: palette.titleText,
                ),
              ),
              const Spacer(),
              if (c.total > 0)
                Text(
                  '共 ${c.total} 条',
                  style: TextStyle(fontSize: 11, color: palette.hint),
                ),
            ],
          ),
        ),
        if (records.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Text(
              c.loading ? '正在加载流水…' : '暂无流水记录',
              style: TextStyle(fontSize: 13, color: palette.hint),
            ),
          )
        else
          for (var i = 0; i < records.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: palette.rowDivider,
              ),
            _TurnoverRow(record: records[i]),
          ],
        if (c.error != null && records.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              c.error!,
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        if (c.hasMore || c.loadingMore)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Center(
              child: c.loadingMore
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : TextButton(
                      key: const Key('campus_card_load_more'),
                      onPressed: c.loadMore,
                      child: const Text('加载更多'),
                    ),
            ),
          ),
      ],
    );
  }
}

class _TurnoverRow extends StatelessWidget {
  const _TurnoverRow({required this.record});

  final CampusTurnoverRecord record;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final clock = record.clockLabel;
    final timeText = clock.isEmpty
        ? record.dateLabel
        : '${record.dateLabel} $clock';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  record.title,
                  style: TextStyle(
                    fontSize: 13,
                    color: palette.titleText,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  timeText,
                  style: TextStyle(fontSize: 11, color: palette.hint),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            record.signedAmountText,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: record.isIncome ? palette.success : palette.titleText,
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.action,
    this.isError = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final String? action;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: palette.accent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: palette.accent, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: palette.titleText,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: isError
                          ? Theme.of(context).colorScheme.error
                          : palette.hint,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
            if (action != null)
              TextButton(
                onPressed: onTap,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(action!),
              )
            else if (onTap != null)
              Icon(Icons.chevron_right, color: palette.chevron),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
