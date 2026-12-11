import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../../core/app_snack_bar.dart';
import '../../core/colors.dart';
import '../../core/ui/miuix_dialog.dart';

/// 隐私政策的 Markdown 长文档渲染：自带滚动、按段落懒构建，不选中文本，
/// 表格列宽按比例分配，避免整篇一次性排版造成掉帧。
class PrivacyMarkdown extends StatelessWidget {
  const PrivacyMarkdown({
    super.key,
    required this.data,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 24),
  });

  final String data;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final body = TextStyle(color: palette.titleText, fontSize: 15, height: 1.5);
    TextStyle heading(double size) => body.copyWith(
      fontSize: size,
      height: 1.35,
      fontWeight: FontWeight.w600,
    );
    final styleSheet = MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: body,
      a: body.copyWith(
        color: appSnackBarActionColor(palette),
        decoration: TextDecoration.underline,
      ),
      h1: heading(22),
      h2: heading(20),
      h3: heading(18),
      h4: heading(16),
      h5: heading(15),
      h6: heading(15),
      em: const TextStyle(fontStyle: FontStyle.italic),
      strong: const TextStyle(fontWeight: FontWeight.w700),
      listBullet: body,
      listIndent: 20,
      blockSpacing: 12,
      blockquote: body.copyWith(color: palette.labelText),
      blockquotePadding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      blockquoteDecoration: BoxDecoration(
        color: palette.pageBg,
        border: Border(left: BorderSide(color: palette.divider, width: 3)),
      ),
      code: body.copyWith(fontFamily: 'monospace', fontSize: 13),
      codeblockPadding: const EdgeInsets.all(12),
      codeblockDecoration: BoxDecoration(
        color: palette.pageBg,
        borderRadius: BorderRadius.circular(8),
      ),
      tableHead: body.copyWith(fontWeight: FontWeight.w600),
      tableBody: body,
      tableColumnWidth: const FlexColumnWidth(),
      tableCellsPadding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 8,
      ),
      tableBorder: TableBorder.all(color: palette.divider),
      tableHeadCellsDecoration: BoxDecoration(color: palette.pageBg),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: palette.divider)),
      ),
      textScaler: MediaQuery.textScalerOf(context),
    );

    Future<void> onTapLink(String text, String? href, String title) async {
      final uri = href == null ? null : Uri.tryParse(href);
      if (uri == null || !uri.hasScheme) return;
      final copy = await showMiuixConfirmDialog(
        context,
        title: '外部链接',
        message: uri.toString(),
        confirmLabel: '复制链接',
        cancelLabel: '关闭',
      );
      if (!copy || !context.mounted) return;
      await Clipboard.setData(ClipboardData(text: uri.toString()));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(AppSnackBar(content: const Text('链接已复制')));
    }

    return Markdown(
      data: data,
      padding: padding,
      selectable: false,
      listItemCrossAxisAlignment: MarkdownListItemCrossAxisAlignment.start,
      styleSheet: styleSheet,
      onTapLink: (text, href, title) {
        onTapLink(text, href, title);
      },
    );
  }
}
