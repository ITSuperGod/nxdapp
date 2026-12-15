/// 从服务端渲染的 HTML 里截取一张表格，按表头文本索引每一行。
///
/// 双创学分（cxxf）与劳动教育（labor）两个系统没有 JSON 接口，数据只在页面
/// 表格里。两边用的是同一套前端框架（`c-table`），结构一致：
/// `<thead>` 一行 `<th>` 是表头，`<tbody>` 每个 `<tr>` 的 `<td>` 按下标对应表头。
/// 这里用正则截取而不引入 HTML 解析库——页面结构固定、字段靠表头名取，够用。
///
/// 已知的坑，都在这里处理：
/// - 单元格里塞了自定义元素 `<td-data data-name=… data-value=…>`，标签正则
///   必须写成 `<td(?:\s…)?>`，否则 `<td-data` 会被当成单元格起始；
/// - 属性值里可能出现 `>`（如 `data-responsive--bind-click="td>span.c-link"`），
///   所以标签匹配要认引号；但引号也可能多出一个孤立的（劳动成绩表的复选框
///   表头），认引号只能是「优先」，配不上得能退回，见 [_attrs]；
/// - 隐藏列（复选框、「专业劳动」「自证材料积分」）表头和单元格同时存在，
///   下标天然对齐，不需要也不应该跳过；
/// - 空表时 `<tbody>` 只有一行 `<th colspan>暂无数据</th>`，没有 `<td>`，跳过即可。
library;

/// 解析后的表格单元格：可见文本、隐藏 `td-data` 与单元格内链接。
class HtmlTableCell {
  const HtmlTableCell({
    required this.text,
    required this.data,
    required this.hrefs,
  });

  /// 去标签、解实体、折叠空白后的可见文本。
  final String text;

  /// 隐藏 `<td-data data-name=… data-value=…>` 提供的字段。
  final Map<String, String> data;

  /// 单元格内 `<a href=…>` 的原始地址（已解实体，未做相对路径解析）。
  final List<String> hrefs;
}

/// 一行表格：按表头索引的文本、按列对齐的完整单元格。
class HtmlTableRow {
  const HtmlTableRow({required this.values, required this.cells});

  /// 表头非空列的表头文本 → 单元格可见文本。
  final Map<String, String> values;

  /// 与表头下标对齐的全部单元格（包含空表头与隐藏列）。
  final List<HtmlTableCell> cells;
}

/// 带表头与完整单元格信息的表格。
class HtmlTable {
  const HtmlTable({required this.headers, required this.rows});

  final List<String> headers;
  final List<HtmlTableRow> rows;

  /// 所有行、所有单元格中的隐藏数据，按出现顺序返回第一个非空值。
  String? firstData(String name) {
    for (final row in rows) {
      for (final cell in row.cells) {
        final value = cell.data[name]?.trim();
        if (value != null && value.isNotEmpty) return value;
      }
    }
    return null;
  }

  /// 所有行、所有单元格中的链接，返回第一个匹配 [pattern] 的原始地址。
  String? firstHrefMatching(Pattern pattern) {
    for (final row in rows) {
      for (final cell in row.cells) {
        for (final href in cell.hrefs) {
          if (href.contains(pattern)) return href;
        }
      }
    }
    return null;
  }
}

/// 解析 id 为 [tableId] 的表格，返回每行「表头文本 → 单元格文本」。
///
/// 找不到该表格返回 null（调用方据此判断是否被弹回了登录页）；表格存在但
/// 没有数据行返回空列表。单元格文本已去标签、解实体、折叠空白。
List<Map<String, String>>? parseHtmlTable(String html, String tableId) {
  final table = parseHtmlTableDetailed(html, tableId);
  return table?.rows.map((row) => row.values).toList();
}

/// 解析 id 为 [tableId] 的表格，保留隐藏 `td-data` 与单元格链接。
///
/// 找不到表格返回 null；空表返回没有数据行的 [HtmlTable]。
HtmlTable? parseHtmlTableDetailed(String html, String tableId) {
  final table = _sliceTable(html, tableId);
  if (table == null) return null;

  final headers = [
    for (final m in _cells('th').allMatches(_section(table, 'thead') ?? ''))
      cleanHtmlText(m.group(1)!),
  ];
  final body = _section(table, 'tbody') ?? table;
  final rows = <HtmlTableRow>[];
  for (final tr in _rowPattern.allMatches(body)) {
    final cells = [
      for (final m in _cells('td').allMatches(tr.group(1)!))
        _parseCell(m.group(1)!),
    ];
    if (cells.isEmpty) continue;
    rows.add(
      HtmlTableRow(
        values: {
          for (var i = 0; i < cells.length && i < headers.length; i++)
            if (headers[i].isNotEmpty) headers[i]: cells[i].text,
        },
        cells: cells,
      ),
    );
  }
  return HtmlTable(headers: headers, rows: rows);
}

HtmlTableCell _parseCell(String raw) {
  final data = <String, String>{};
  for (final tag in _tdDataTag.allMatches(raw)) {
    final attrs = tag.group(1) ?? '';
    final name = _attrValue(attrs, 'data-name')?.trim() ?? '';
    if (name.isEmpty) continue;
    data[name] = decodeHtmlEntities(_attrValue(attrs, 'data-value') ?? '')
        .trim();
  }
  final hrefs = <String>[];
  for (final tag in _anchorTag.allMatches(raw)) {
    final href = _attrValue(tag.group(1) ?? '', 'href')?.trim() ?? '';
    if (href.isNotEmpty) hrefs.add(decodeHtmlEntities(href));
  }
  return HtmlTableCell(text: cleanHtmlText(raw), data: data, hrefs: hrefs);
}

/// 去标签、解常见实体、把连续空白折叠成一个空格。
String cleanHtmlText(String fragment) =>
    decodeHtmlEntities(fragment.replaceAll(_anyTag, ' '))
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

/// 解码页面常见的 HTML 实体（数值实体与常用命名实体）。
String decodeHtmlEntities(String text) => text
    .replaceAllMapped(
      RegExp(r'&#x([0-9a-fA-F]+);'),
      (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
    )
    .replaceAllMapped(
      RegExp(r'&#(\d+);'),
      (m) => String.fromCharCode(int.parse(m.group(1)!)),
    )
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&quot;', '"')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&amp;', '&');

// ==================== 内部实现 ====================

/// 标签内属性部分。优先按引号配对（引号里允许出现 `>`）；页面里也见过
/// `class="x" " data-y="1"` 这种多出一个孤立引号的写法，配对会一路吞到下一个
/// 标签去，所以引号里不许有 `<`，配不上就退回「到第一个 `>` 为止」。
const _attrs = '''(?:(?:[^>"']|"[^"<]*"|'[^'<]*')*|[^>]*)''';

final _anyTag = RegExp('<[^\\s>]*$_attrs>', dotAll: true);

final _tdDataTag = RegExp('<td-data\\s($_attrs)>', dotAll: true);

final _anchorTag = RegExp('<a\\s($_attrs)>', dotAll: true);

/// 从标签属性片段中取一个属性值，兼容单引号、双引号与无引号写法。
String? _attrValue(String attrs, String name) {
  final pattern = RegExp(
    '(?:^|\\s)${RegExp.escape(name)}\\s*=\\s*'
    '(?:"([^"]*)"|\'([^\']*)\'|([^\\s>]+))',
    caseSensitive: false,
  );
  final match = pattern.firstMatch(attrs);
  if (match == null) return null;
  return match.group(1) ?? match.group(2) ?? match.group(3);
}

final _rowPattern = RegExp('<tr(?:\\s$_attrs)?>(.*?)</tr>', dotAll: true);

/// `<td>` / `<th>` 的匹配。`(?:\s…)?` 保证 `<td-data` 不会被误认。
RegExp _cells(String tag) =>
    RegExp('<$tag(?:\\s$_attrs)?>(.*?)</$tag>', dotAll: true);

/// 取出 `<table … id="tableId" …>` 到最近的 `</table>` 之间的内容。
String? _sliceTable(String html, String tableId) {
  final open = RegExp(
    '<table(?:\\s$_attrs)?\\sid=["\']${RegExp.escape(tableId)}["\']$_attrs>',
    dotAll: true,
  ).firstMatch(html);
  if (open == null) return null;
  final close = html.indexOf('</table>', open.end);
  return html.substring(open.end, close < 0 ? html.length : close);
}

String? _section(String table, String tag) => RegExp(
  '<$tag(?:\\s$_attrs)?>(.*?)</$tag>',
  dotAll: true,
).firstMatch(table)?.group(1);
