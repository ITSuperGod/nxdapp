import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/config/campus_config.dart';
import 'aolan_models.dart';

/// 奥蓝评分专用页地址（与原生 API 共用同一主机和 HTTP 协议）。
Uri aolanEvaluationPageUri(AolanEvaluationKind kind) =>
    Uri.parse('http://${CampusHosts.aolan}${kind.pagePath}');

/// 评分表里的一项指标。
@immutable
class AolanEvaluationCriterion {
  const AolanEvaluationCriterion({
    required this.title,
    required this.max,
    this.current,
  });

  /// 指标说明。
  final String title;

  /// 该项满分。
  final int max;

  /// 当前已填分数；未填或无法解析时为 `null`。
  final int? current;

  factory AolanEvaluationCriterion.fromJson(Map<String, dynamic> json) {
    final title = (json['title'] ?? '').toString().trim();
    final max = json['max'];
    final current = json['current'];
    if (title.isEmpty ||
        max is! int ||
        max <= 0 ||
        max > 100 ||
        (current != null &&
            (current is! int || current < 0 || current > max))) {
      throw const FormatException('评分项内容异常');
    }
    return AolanEvaluationCriterion(
      title: title,
      max: max,
      current: current is int ? current : null,
    );
  }
}

/// 从奥蓝评分页读取到的完整评分表快照。
@immutable
class AolanEvaluationForm {
  const AolanEvaluationForm({
    required this.signature,
    required this.kind,
    required this.term,
    required this.target,
    required this.canSubmit,
    required this.criteria,
  });

  /// 页面结构签名，用于填写和提交时确认页面未变化。
  final String signature;
  final AolanEvaluationKind kind;
  final String term;
  final String target;

  /// 是否识别到学期、评分对象和原生保存按钮，可以一键提交。
  final bool canSubmit;
  final List<AolanEvaluationCriterion> criteria;

  /// 各项满分之和。
  int get maximum => criteria.fold(0, (sum, item) => sum + item.max);

  /// 当前已填总分；存在未填项时为 `null`。
  int? get currentTotal {
    var total = 0;
    for (final item in criteria) {
      final current = item.current;
      if (current == null) return null;
      total += current;
    }
    return total;
  }

  /// 按各项满分的比例分配整数，余数由比例小数最大的项补足。
  List<int> distribute(int total) {
    if (total < 0 || total > maximum) {
      throw RangeError.range(total, 0, maximum);
    }
    final max = maximum;
    if (max <= 0) throw const FormatException('评分项内容异常');
    final shares = [for (final item in criteria) item.max * total];
    final scores = [for (final share in shares) share ~/ max];
    final order = List<int>.generate(scores.length, (index) => index)
      ..sort((a, b) {
        final remainder = (shares[b] % max).compareTo(shares[a] % max);
        return remainder != 0 ? remainder : a.compareTo(b);
      });
    final remaining = total - scores.fold<int>(0, (sum, score) => sum + score);
    for (final index in order.take(remaining)) {
      scores[index] += 1;
    }
    return List.unmodifiable(scores);
  }

  factory AolanEvaluationForm.fromJson(Map<String, dynamic> json) {
    final signature = (json['signature'] ?? '').toString();
    final kindName = (json['kind'] ?? '').toString();
    AolanEvaluationKind? kind;
    for (final value in AolanEvaluationKind.values) {
      if (value.name == kindName) {
        kind = value;
        break;
      }
    }
    final rawCriteria = json['criteria'];
    if (signature.isEmpty || kind == null || rawCriteria is! List) {
      throw const FormatException('评分表内容异常');
    }
    final criteria = <AolanEvaluationCriterion>[];
    for (final item in rawCriteria) {
      if (item is! Map) throw const FormatException('评分表内容异常');
      criteria.add(
        AolanEvaluationCriterion.fromJson(Map<String, dynamic>.from(item)),
      );
    }
    if (criteria.isEmpty || criteria.length > 60) {
      throw const FormatException('评分表内容异常');
    }
    if (criteria.fold<int>(0, (sum, item) => sum + item.max) > 1000) {
      throw const FormatException('评分表内容异常');
    }
    return AolanEvaluationForm(
      signature: signature,
      kind: kind,
      term: (json['term'] ?? '').toString().trim(),
      target: (json['target'] ?? '').toString().trim(),
      canSubmit: json['canSubmit'] == true,
      criteria: List.unmodifiable(criteria),
    );
  }
}

/// 同学互评表格进度（不回传同学姓名、学号或具体分数）。
@immutable
class AolanPeerProgress {
  const AolanPeerProgress({
    required this.term,
    required this.count,
    required this.total,
    required this.signature,
    required this.filled,
    required this.ready,
  });

  final String term;
  final int count;
  final int total;
  final String signature;

  /// 所有同学的各项分数是否都已填为满分。
  final bool filled;

  /// 所有同学的各项分数是否都已填成该项上限内的整数，可以提交。
  final bool ready;

  factory AolanPeerProgress.fromJson(Map<String, dynamic> json) {
    final term = (json['term'] ?? '').toString().trim();
    final count = json['count'];
    final total = json['total'];
    final signature = (json['signature'] ?? '').toString();
    if (term.isEmpty ||
        count is! int ||
        count <= 0 ||
        total is! int ||
        total <= 0 ||
        total > 1000 ||
        signature.isEmpty) {
      throw const FormatException('互评表内容异常');
    }
    return AolanPeerProgress(
      term: term,
      count: count,
      total: total,
      signature: signature,
      filled: json['filled'] == true,
      ready: json['ready'] == true,
    );
  }
}

/// 评分页 JS 协议：只操作奥蓝同源页面 DOM，不直接发送任何网络请求。
///
/// 所有动作通过 `runJavaScriptReturningResult` 执行，返回 JSON 字符串。
/// 同学互评的姓名、学号与逐项分数仅留在页面内，不返回给 Dart。
class AolanEvaluationScript {
  const AolanEvaluationScript._();

  /// 生成一次命令脚本。
  static String command(
    String action, {
    required String origin,
    Object? data,
  }) =>
      '$_bridge(${jsonEncode(action)}, ${jsonEncode(data)}, '
      '${jsonEncode(origin)})';

  /// 解析 JS 返回值，兼容 Android 的双层 JSON 编码与 iOS 的原始字符串。
  static Map<String, dynamic> decode(Object? value) {
    var decoded = value;
    if (decoded is String) {
      decoded = jsonDecode(decoded);
      if (decoded is String) decoded = jsonDecode(decoded);
    }
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    throw const FormatException('评分页响应格式异常');
  }

  static const _bridge = r'''((action, data, origin) => {
  const out = (value) => JSON.stringify(value);
  const clean = (value) => String(value == null ? '' : value)
      .replace(/\s+/g, ' ').trim();
  const hashText = (value) => {
    let hash = 2166136261;
    const text = String(value == null ? '' : value);
    for (let i = 0; i < text.length; i += 1) {
      hash ^= text.charCodeAt(i);
      hash = Math.imul(hash, 16777619);
    }
    return (hash >>> 0).toString(36);
  };
  let expectedHost = '';
  try {
    const parsed = new URL(origin);
    if (parsed.protocol === 'http:' || parsed.protocol === 'https:') {
      expectedHost = parsed.hostname;
    }
  } catch (_) {}
  if (!expectedHost || !/^https?:$/.test(location.protocol) ||
      location.hostname !== expectedHost) {
    return out({page: 'unknown'});
  }
  const sameHost = (url, base) => {
    try {
      const target = new URL(url || base, base || location.href);
      return /^https?:$/.test(target.protocol) &&
          target.hostname === expectedHost;
    } catch (_) {
      return false;
    }
  };
  const docs = [document];
  for (const frame of document.querySelectorAll('iframe,frame')) {
    try {
      const d = frame.contentDocument;
      if (d && d.location && /^https?:$/.test(d.location.protocol) &&
          d.location.hostname === expectedHost) docs.push(d);
    } catch (_) {}
  }
  const visible = (el) => {
    if (!el || !el.ownerDocument) return false;
    const win = el.ownerDocument.defaultView;
    if (!win) return false;
    try {
      return el.getClientRects().length > 0 &&
          win.getComputedStyle(el).visibility === 'visible';
    } catch (_) {
      return false;
    }
  };
  const controlLabel = (el) => clean(
      el.value || el.innerText || el.textContent || el.title ||
      el.getAttribute('aria-label') || '');
  const normalizedPath = (d) => {
    try { return String(d.location.pathname || '').toLowerCase(); }
    catch (_) { return ''; }
  };
  if (docs.some((d) => /(^|\/)login\.aspx$/.test(normalizedPath(d)))) {
    return out({page: 'login'});
  }
  const pathKind = (d) => {
    const path = normalizedPath(d);
    if (/\/txxm\/sthp\.aspx$/.test(path)) return 'peer';
    if (/\/r_3_3_st_fdyue\.aspx$/.test(path)) return 'counselor';
    if (/\/r_3_3_st_bzrcp\.aspx$/.test(path)) return 'adviser';
    return '';
  };
  let kind = '';
  for (const d of docs) {
    const k = pathKind(d);
    if (k) { kind = k; break; }
  }
  const nextElement = () => {
    for (const d of docs) {
      for (const el of d.querySelectorAll('[onclick]')) {
        const code = el.getAttribute('onclick') || '';
        if (/^\s*ckxyb\s*\(/i.test(code) && visible(el)) return el;
      }
    }
    return null;
  };
  const next = nextElement();
  if (action === 'next') {
    if (!next) return out({ok: false});
    next.click();
    return out({ok: true});
  }

  const evaluationForms = () => {
    const result = [];
    for (const d of docs) {
      const localKind = pathKind(d) || kind;
      if (localKind !== 'counselor' && localKind !== 'adviser') continue;
      const bodyText = clean(d.body && d.body.innerText);
      const termMatch = bodyText.match(
          /学期\s*[-：:>]*\s*(\d{4}\s*-\s*\d{4}\s*-\s*[12])/);
      const term = termMatch ? termMatch[1].replace(/\s+/g, '') : '';
      let target = '';
      if (localKind === 'counselor') {
        const select = d.querySelector('select#fdyxm');
        if (select && visible(select) && select.options.length > 0) {
          const option = select.options[select.selectedIndex] ||
              select.options[0];
          if (option && option.value) target = clean(option.text || option.value);
        }
      } else {
        const cells = Array.from(d.querySelectorAll('td,span,div'))
            .filter((el) => visible(el) && !el.querySelector('table,input,select'));
        for (const cell of cells) {
          const match = clean(cell.innerText).match(/^班主任\s*[:：]\s*(.+)$/);
          if (match) { target = clean(match[1]); break; }
        }
      }
      if (/^(无|暂无|未设置|未分配|请选择)$/.test(target)) target = '';
      for (const table of Array.from(d.querySelectorAll('table'))) {
        const rows = Array.from(table.rows || []).filter((row) => visible(row));
        const headerIndex = rows.findIndex((row) => {
          const names = Array.from(row.cells || [])
              .map((cell) => clean(cell.innerText).replace(/\s+/g, ''));
          return names.length >= 3 && names[0] === '序号' &&
              names[2] === '评分' &&
              (names[1] === '测评要点' || names[1] === '说明' ||
               names[1].includes('测评') || names[1].includes('说明'));
        });
        if (headerIndex < 0) continue;
        const total = d.getElementById('cpzf');
        const fields = [];
        const criteria = [];
        let invalid = false;
        let formEl = null;
        let totalRow = false;
        for (const row of rows.slice(headerIndex + 1)) {
          if (total && row.contains(total)) {
            const editableInRow = Array.from(row.querySelectorAll('input'))
                .filter((el) => visible(el) && !el.readOnly &&
                    !el.matches(':disabled') &&
                    /^(text|number|tel)$/.test(el.type));
            totalRow = total.readOnly && editableInRow.length === 0;
            break;
          }
          const cells = Array.from(row.cells || []);
          if (cells.length < 3) {
            if (row.querySelector('input[type=text],input[type=number],input[type=tel]')) {
              invalid = true;
            }
            continue;
          }
          const inputs = Array.from(cells[2].querySelectorAll('input'))
              .filter((el) => visible(el) && !el.readOnly &&
                  !el.matches(':disabled') &&
                  /^(text|number|tel)$/.test(el.type));
          if (inputs.length === 0) continue;
          const title = clean(cells[1].innerText);
          const limit = title.match(/[（(]\s*(\d{1,3})\s*分\s*[）)]\s*[。.]?\s*$/) ||
              title.match(/分值\s*[:：]?\s*(\d{1,3})\s*分\s*$/);
          const serial = clean(cells[0].innerText);
          const index = fields.length + 1;
          if (!/^\d+$/.test(serial) || Number(serial) !== index ||
              !limit || inputs.length !== 1) {
            invalid = true;
            break;
          }
          const max = Number(limit[1]);
          const field = inputs[0];
          const form = field.form;
          if (max <= 0 || max > 100 || !form || !cells[2].contains(field)) {
            invalid = true;
            break;
          }
          if (!sameHost(form.action || d.URL, d.URL)) {
            invalid = true;
            break;
          }
          if (field.type === 'number') {
            const min = field.min === '' ? 0 : Number(field.min);
            if (min > 0 || (field.max !== '' && Number(field.max) < max) ||
                !['', '1', 'any'].includes(field.step)) {
              invalid = true;
              break;
            }
          }
          const name = field.id || field.name;
          if (!/^cp\d+$/i.test(field.id) ||
              field.id.toLowerCase() !== 'cp' + index ||
              !name || fields.some((item) => (item.id || item.name) === name)) {
            invalid = true;
            break;
          }
          if (!formEl) formEl = form;
          else if (formEl !== form) {
            invalid = true;
            break;
          }
          fields.push(field);
          const raw = clean(field.value);
          const current = /^\d+$/.test(raw) && Number(raw) <= max
              ? Number(raw) : null;
          criteria.push({title, max, current});
        }
        if (invalid || !fields.length || fields.length > 60 || !formEl) continue;
        const maximum = criteria.reduce((sum, item) => sum + item.max, 0);
        if (maximum > 1000) continue;
        const scoreFields = Array.from(formEl.querySelectorAll('input'))
            .filter((el) => visible(el) && /^cp[0-9]+$/i.test(el.id) &&
                /^(text|number|tel)$/.test(el.type));
        if (scoreFields.length !== fields.length) continue;
        let save = null;
        const preferred = d.getElementById('databc');
        if (preferred && visible(preferred) && preferred.form === formEl &&
            !preferred.disabled && /保存|提交/.test(controlLabel(preferred))) {
          save = preferred;
        } else {
          for (const el of Array.from(formEl.querySelectorAll(
              'button,input[type=submit],input[type=button],input[type=image]'))) {
            if (visible(el) && !el.disabled && el.form === formEl &&
                /保存|提交/.test(controlLabel(el))) {
              save = el;
              break;
            }
          }
        }
        const totalInForm = total && total.form === formEl &&
            visible(total) && totalRow;
        const canSubmit = !!(term && target && save && totalInForm);
        const signature = JSON.stringify([
          normalizedPath(d), term, localKind, target, canSubmit,
          criteria.map((item, i) => [
            fields[i].id || fields[i].name, item.title, item.max
          ])
        ]);
        result.push({
          signature,
          kind: localKind,
          term: term || '请核对学期',
          target: target || (localKind === 'adviser' ? '当前班主任' : '当前辅导员'),
          canSubmit,
          criteria,
          fields,
          save,
          total: totalInForm ? total : null
        });
      }
    }
    return result;
  };

  const peerState = () => {
    for (const d of docs) {
      if (pathKind(d) !== 'peer' && kind !== 'peer') continue;
      const grid = d.getElementById('MyDataGrid');
      const save = d.getElementById('tjck1');
      const bodyText = clean(d.body && d.body.innerText);
      const termMatch = bodyText.match(
          /学期\s*[-：:>]*\s*(\d{4}\s*-\s*\d{4}\s*-\s*[12])/);
      const term = termMatch ? termMatch[1].replace(/\s+/g, '') : '';
      if (!term || !grid || !save || !visible(grid) || !visible(save) ||
          save.disabled || controlLabel(save) !== '保存记录' ||
          !save.form || grid.closest('form') !== save.form) {
        return null;
      }
      if (!sameHost(save.form.action || d.URL, d.URL)) return null;
      const rows = Array.from(grid.rows || []);
      if (!rows.length) return null;
      const header = Array.from(rows[0].cells || [])
          .map((cell) => clean(cell.innerText));
      if (header.length < 3 || header[0] !== '同学学号' ||
          header[1] !== '同学姓名') {
        return null;
      }
      const caps = header.slice(2).map((value) => {
        const match = value.match(/[（(]\s*总分\s*(\d{1,3})\s*分\s*[)）]\s*$/);
        return match ? Number(match[1]) : NaN;
      });
      if (!caps.length || !caps.every((n) => n > 0 && n <= 100) ||
          caps.reduce((sum, n) => sum + n, 0) > 1000) {
        return null;
      }
      const items = [];
      const roster = [];
      for (const row of rows.slice(1)) {
        const cells = Array.from(row.cells || []);
        if (!cells.length) continue;
        if (cells.length !== header.length) return null;
        const identity = clean(cells[0].innerText);
        if (!identity || roster.includes(identity)) return null;
        roster.push(identity);
        for (let i = 0; i < caps.length; i += 1) {
          const inputs = Array.from(cells[i + 2].querySelectorAll('input'));
          const el = inputs[0];
          if (inputs.length !== 1 || !visible(el) || el.form !== save.form ||
              el.type !== 'text' || el.disabled || el.readOnly) {
            return null;
          }
          items.push([el, caps[i]]);
        }
      }
      if (!items.length) return null;
      const valueOf = (el) => clean(el.value);
      const structural = JSON.stringify([
        term, header, roster, items.map(([el]) => el.id), caps
      ]);
      const values = JSON.stringify(items.map(([el]) => valueOf(el)));
      // 只回传不可逆摘要，姓名、学号与具体分数不离开页面。
      const signature = 'peer:' + term + ':' + items.length + ':' +
          hashText(structural) + ':' + hashText(values);
      const validOf = ([el, cap]) => {
        const value = valueOf(el);
        return /^\d+$/.test(value) && Number(value) <= cap;
      };
      return {
        signature,
        term,
        count: items.length / caps.length,
        total: caps.reduce((sum, n) => sum + n, 0),
        filled: items.every(([el, cap]) => valueOf(el) === String(cap)),
        ready: items.every(validOf),
        items,
        save
      };
    }
    return null;
  };

  if (action === 'read') {
    if (kind === 'peer') {
      if (next) return out({page: 'notice'});
      const peer = peerState();
      if (!peer) return out({page: 'blocked'});
      return out({
        page: 'peerGrid',
        term: peer.term,
        count: peer.count,
        total: peer.total,
        signature: peer.signature,
        filled: peer.filled,
        ready: peer.ready
      });
    }
    if (next) return out({page: 'notice'});
    const forms = evaluationForms();
    if (forms.length !== 1) return out({page: 'unknown'});
    const form = forms[0];
    return out({
      page: 'form',
      form: {
        signature: form.signature,
        kind: form.kind,
        term: form.term,
        target: form.target,
        canSubmit: form.canSubmit,
        criteria: form.criteria
      }
    });
  }

  if (action === 'apply' || action === 'submit') {
    if (!data || typeof data.signature !== 'string' ||
        !Array.isArray(data.scores)) return out({ok: false});
    const forms = evaluationForms();
    const form = forms.length === 1 ? forms[0] : null;
    if (!form || form.signature !== data.signature ||
        form.criteria.length !== data.scores.length ||
        !data.scores.every((score, i) => Number.isInteger(score) &&
            score >= 0 && score <= form.criteria[i].max)) {
      return out({ok: false});
    }
    const sum = data.scores.reduce((total, score) => total + score, 0);
    const currentMatches = (candidate) => !!candidate &&
        candidate.signature === data.signature &&
        candidate.criteria.every((item, i) => item.current === data.scores[i]);
    const totalMatches = (candidate) => !candidate.total ||
        clean(candidate.total.value) === String(sum);
    const ready = (candidate) => currentMatches(candidate) &&
        candidate.canSubmit && totalMatches(candidate);
    if (action === 'apply') {
      if (!Array.isArray(data.previous) ||
          data.previous.length !== form.criteria.length ||
          form.criteria.some((item, i) => item.current !== data.previous[i])) {
        return out({ok: false});
      }
      form.fields.forEach((field, i) => {
        field.value = String(data.scores[i]);
        const win = field.ownerDocument.defaultView;
        const EventCtor = win.Event;
        field.dispatchEvent(new EventCtor('input', {bubbles: true}));
        field.dispatchEvent(new EventCtor('change', {bubbles: true}));
        field.dispatchEvent(new EventCtor('blur'));
      });
      const updated = evaluationForms();
      const one = updated.length === 1 ? updated[0] : null;
      return out({ok: currentMatches(one), canSubmit: ready(one)});
    }
    if (!ready(form)) return out({ok: false});
    setTimeout(() => {
      const updated = evaluationForms();
      const one = updated.length === 1 ? updated[0] : null;
      if (ready(one)) one.save.click();
    }, 0);
    return out({ok: true});
  }

  if (action === 'peerMax') {
    if (kind !== 'peer' || !data ||
        typeof data.signature !== 'string') return out({ok: false});
    const peer = peerState();
    if (!peer || peer.signature !== data.signature) return out({ok: false});
    for (const [el, cap] of peer.items) {
      el.value = String(cap);
      const win = el.ownerDocument.defaultView;
      const EventCtor = win.Event;
      el.dispatchEvent(new EventCtor('input', {bubbles: true}));
      el.dispatchEvent(new EventCtor('change', {bubbles: true}));
      el.dispatchEvent(new EventCtor('blur'));
    }
    const ok = peer.items.every(([el, cap]) => clean(el.value) === String(cap));
    return out({ok, count: peer.count, total: peer.total});
  }

  if (action === 'peerSubmit') {
    if (kind !== 'peer' || !data ||
        typeof data.signature !== 'string') return out({ok: false});
    const peer = peerState();
    if (!peer || peer.signature !== data.signature || !peer.ready) {
      return out({ok: false});
    }
    setTimeout(() => {
      const current = peerState();
      if (current && current.signature === data.signature && current.ready &&
          current.save && !current.save.disabled) {
        current.save.click();
      }
    }, 0);
    return out({ok: true});
  }

  return out({ok: false});
})''';
}
