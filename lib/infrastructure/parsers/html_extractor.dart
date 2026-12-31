import 'dart:convert';
import 'dart:io';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' show parse;

import '../../domain/entities/document.dart';
import 'canonical_document.dart';
import 'text_extractor.dart';

/// HTML 题库抽取器：按块级标签切行，保留 LaTeX 公式标记。
class HtmlExtractor implements TextExtractor {
  static const _blockTags = {
    'p', 'div', 'li', 'tr', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'blockquote', 'pre',
  };
  static const _skipTags = {'script', 'style', 'noscript'};

  @override
  Future<CanonicalDocument> extract(String filePath, String fileName) async {
    final bytes = await File(filePath).readAsBytes();
    final warnings = <String>[];
    String raw;
    try {
      raw = utf8.decode(bytes, allowMalformed: false);
    } catch (_) {
      final gbk = Encoding.getByName('gbk');
      if (gbk != null) {
        try {
          raw = gbk.decode(bytes);
        } catch (_) {
          raw = utf8.decode(bytes, allowMalformed: true);
        }
      } else {
        raw = utf8.decode(bytes, allowMalformed: true);
        warnings.add('文件可能为非 UTF-8 编码（如 GBK/GB2312），当前按 UTF-8 容错解码；若出现乱码请先另存为 UTF-8 再导入');
      }
    }
    if (raw.startsWith('\uFEFF')) raw = raw.substring(1);
    // 交互题库网页：题目常内嵌在 <script> JSON 或卡片 DOM 中，优先走结构化通道
    final structured = _tryExtractStructuredBank(raw, fileName, warnings);
    if (structured != null) return structured;
    final document = parse(raw);
    final body = document.body ?? document.documentElement;
    final lines = <SourceLine>[];
    var section = '';
    var page = 1;

    void emit(String raw) {
      for (final part in TextUtils.normalize(raw).split('\n')) {
        final clean = TextUtils.cleanLine(part);
        if (clean.isEmpty || TextUtils.isPageNoise(clean)) continue;
        final sec = TextUtils.sectionTitle(clean);
        if (sec != null) section = sec;
        lines.add(SourceLine(clean, page, section));
      }
    }

    if (body != null) {
      void walk(dom.Node node) {
        if (node is dom.Text) {
          emit(node.text);
          return;
        }
        if (node is! dom.Element) return;
        final tag = node.localName?.toLowerCase() ?? '';
        if (_skipTags.contains(tag)) return;
        if (tag == 'img') {
          lines.add(SourceLine('【图片，请对照原文档】', page, section));
          return;
        }
        if (tag == 'br') return;
        if (RegExp(r'^h[1-6]$').hasMatch(tag)) {
          emit(node.text);
          return;
        }
        if (tag == 'tr') {
          final cells = node.children
              .where((e) => e.localName == 'td' || e.localName == 'th')
              .map((e) => TextUtils.cleanLine(e.text))
              .toList();
          if (cells.isNotEmpty) {
            lines.add(SourceLine('|${cells.join('|')}|', page, section));
          }
          return;
        }
        if (_blockTags.contains(tag)) {
          // <br> 与嵌套块级标签在 _inlineText 中转为换行，按行 emit，避免整块压成一行
          emit(_inlineText(node));
          return;
        }
        for (final child in node.nodes) {
          walk(child);
        }
      }

      for (final child in body.nodes) {
        walk(child);
      }
    }

    final cleaned = lines.where((l) => l.text.isNotEmpty).toList();
    if (TextUtils.hasFormula(cleaned.map((l) => l.text).join('\n'))) {
      warnings.add('检测到 LaTeX 公式（\$...\$ / \$\$...\$\$），已保留并渲染');
    }
    return CanonicalDocument(
      fileName: fileName,
      format: SourceFormat.html,
      lines: cleaned,
      pageCount: 1,
      warnings: warnings,
    );
  }

  static String _inlineText(dom.Element element) {
    final buf = StringBuffer();
    void walk(dom.Node node) {
      if (node is dom.Text) {
        buf.write(node.text);
      } else if (node is dom.Element) {
        final tag = node.localName?.toLowerCase() ?? '';
        if (tag == 'br') {
          buf.write('\n');
        } else if (tag == 'img') {
          buf.write('\n【图片，请对照原文档】\n');
        } else if (_skipTags.contains(tag)) {
          return;
        } else if (_blockTags.contains(tag)) {
          buf.write('\n');
          for (final c in node.nodes) {
            walk(c);
          }
          buf.write('\n');
        } else {
          for (final c in node.nodes) {
            walk(c);
          }
        }
      }
    }

    for (final c in element.nodes) {
      walk(c);
    }
    return buf.toString();
  }

  /// 交互题库网页的结构化通道：
  /// ① <script> 中的 `const DATA = [{stem, opts, ans, ana}, ...]` 内嵌题库；
  /// ② 卡片式 DOM（details.qcard / .stem / .opt / .ans-line / .ana-text）。
  /// 命中后统一转为规范行，复用下游切题引擎与人工校对流程。
  static CanonicalDocument? _tryExtractStructuredBank(
    String raw,
    String fileName,
    List<String> warnings,
  ) {
    final jsonLines = _extractJsonBank(raw, warnings);
    if (jsonLines != null) {
      return CanonicalDocument(
        fileName: fileName,
        format: SourceFormat.html,
        lines: jsonLines,
        pageCount: 1,
        warnings: warnings,
      );
    }
    final cardLines = _extractCardBank(raw, warnings);
    if (cardLines != null) {
      return CanonicalDocument(
        fileName: fileName,
        format: SourceFormat.html,
        lines: cardLines,
        pageCount: 1,
        warnings: warnings,
      );
    }
    return null;
  }

  static String _asText(Object? v) =>
      v == null ? '' : TextUtils.cleanLine(v.toString());

  /// 取元素文本但跳过 class 含 `mark` 的子元素（卡片题库里的 ✓ 标记）。
  static String _textWithoutMark(dom.Element el) {
    final buf = StringBuffer();
    void walk(dom.Node node) {
      if (node is dom.Text) {
        buf.write(node.text);
        return;
      }
      if (node is dom.Element) {
        if (node.classes.contains('mark')) return;
        for (final c in node.nodes) {
          walk(c);
        }
      }
    }

    for (final c in el.nodes) {
      walk(c);
    }
    return _asText(buf.toString());
  }

  static int? _matchJsonArrayEnd(String raw, int start) {
    var depth = 0;
    var inStr = false;
    var esc = false;
    for (var i = start; i < raw.length; i++) {
      final c = raw.codeUnitAt(i);
      if (inStr) {
        if (esc) {
          esc = false;
        } else if (c == 92) {
          esc = true;
        } else if (c == 34) {
          inStr = false;
        }
      } else if (c == 34) {
        inStr = true;
      } else if (c == 91) {
        depth++;
      } else if (c == 93) {
        depth--;
        if (depth == 0) return i + 1;
      }
    }
    return null;
  }

  static List<SourceLine>? _extractJsonBank(
    String raw,
    List<String> warnings,
  ) {
    final arrayStart = RegExp(r'\b(?:const|let|var)\s+\w+\s*=\s*(?=\[\s*\{)');
    for (final m in arrayStart.allMatches(raw)) {
      final start = m.end;
      final end = _matchJsonArrayEnd(raw, start);
      if (end == null) continue;
      Object? decoded;
      try {
        decoded = json.decode(raw.substring(start, end));
      } catch (_) {
        continue;
      }
      if (decoded is! List || decoded.isEmpty) continue;
      final items = decoded.whereType<Map>().toList();
      if (items.length != decoded.length) continue;
      final sample = items.take(5).toList();
      final hasStem = sample.isNotEmpty &&
          sample.every((d) => d.containsKey('stem'));
      final hasAns = sample.any(
          (d) => d.containsKey('ans') || d.containsKey('answer'));
      if (!hasStem || !hasAns) continue;

      final lines = <SourceLine>[];
      var section = '';
      for (var i = 0; i < items.length; i++) {
        final d = items[i];
        final sec = [
          _asText(d['part']),
          _asText(d['pian']),
          _asText(d['chap']),
        ].where((s) => s.isNotEmpty).join(' ');
        if (sec.isNotEmpty && sec != section) {
          section = sec;
          lines.add(SourceLine('# $section', 1, section));
        }
        final rawNo = d['id'] ?? d['num'] ?? (i + 1);
        final no = int.tryParse('$rawNo') ?? (i + 1);
        final stem = _asText(d['stem']);
        if (stem.isNotEmpty) lines.add(SourceLine('$no. $stem', 1, section));
        final opts = d['opts'];
        if (opts is List) {
          for (final o in opts) {
            if (o is Map) {
              final k = _asText(o['k']);
              final v = _asText(o['v']);
              if (k.isNotEmpty && v.isNotEmpty) {
                lines.add(SourceLine('$k. $v', 1, section));
              }
            }
          }
        }
        final ans = _asText(d['ans'] ?? d['answer']);
        if (ans.isNotEmpty) lines.add(SourceLine('正确答案：$ans', 1, section));
        final ana = _asText(d['ana'] ?? d['analysis']);
        if (ana.isNotEmpty) lines.add(SourceLine('解析：$ana', 1, section));
      }
      warnings.add('从内嵌 JSON 题库恢复 ${items.length} 题');
      return lines;
    }
    return null;
  }

  static List<SourceLine>? _extractCardBank(
    String raw,
    List<String> warnings,
  ) {
    final body = parse(raw).body;
    if (body == null) return null;
    final cards = body.querySelectorAll('.qcard');
    if (cards.isEmpty) return null;
    if (!cards.take(5).any((c) =>
        c.querySelector('.stem') != null || c.querySelector('.qbody') != null)) {
      return null;
    }

    final lines = <SourceLine>[];
    var section = '';
    var serial = 0;
    for (final card in cards) {
      dom.Node? p = card.parent;
      dom.Element? juan;
      while (p != null) {
        if (p is dom.Element && p.classes.contains('juan-card')) {
          juan = p;
          break;
        }
        p = p.parent;
      }
      if (juan != null) {
        final jt = _asText(juan.querySelector('summary')?.text);
        if (jt.isNotEmpty && jt != section) {
          section = jt;
          lines.add(SourceLine('# $section', 1, section));
        }
      }
      final stemEl =
          card.querySelector('.stem') ?? card.querySelector('.qstem-preview');
      final stem = _asText(stemEl?.text);
      serial++;
      lines.add(SourceLine('$serial. $stem', 1, section));
      for (final opt in card.querySelectorAll('.opt')) {
        final label = _asText(opt.querySelector('.ol')?.text);
        if (label.isEmpty) continue;
        // 跳过 .mark 子元素（正确答案后的 ✓ 标记），避免混入选项文本或泄露答案
        final full = _textWithoutMark(opt);
        final val =
            full.startsWith(label) ? full.substring(label.length).trim() : full;
        lines.add(SourceLine('$label $val', 1, section));
      }
      final ansLine = card.querySelector('.ans-line');
      final ansChip = card.querySelector('.qans-chip');
      var ans = '';
      if (ansLine != null) {
        ans = _asText(ansLine.text)
            .replaceFirst(RegExp(r'^正确答案\s*'), '')
            .trim();
      } else if (ansChip != null) {
        ans = _asText(ansChip.text);
      }
      if (ans.isNotEmpty) lines.add(SourceLine('正确答案：$ans', 1, section));
      final ana = card.querySelector('.ana-text');
      if (ana != null) {
        final t = _asText(ana.text);
        if (t.isNotEmpty) lines.add(SourceLine('解析：$t', 1, section));
      }
    }
    warnings.add('从卡片式题库恢复 $serial 题');
    return lines;
  }
}
