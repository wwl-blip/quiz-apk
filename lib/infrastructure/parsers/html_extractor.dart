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
    final document = parse(raw);
    final body = document.body ?? document.documentElement;
    final lines = <SourceLine>[];
    var section = '';
    var page = 1;

    if (body != null) {
      void walk(dom.Node node) {
        if (node is dom.Text) {
          final t = TextUtils.cleanLine(node.text);
          if (t.isNotEmpty) lines.add(SourceLine(t, page, section));
          return;
        }
        if (node is! dom.Element) return;
        final tag = node.localName?.toLowerCase() ?? '';
        if (_skipTags.contains(tag)) return;
        if (tag == 'img') {
          lines.add(SourceLine('【图片，请对照原文档】', page, section));
          return;
        }
        if (tag == 'br') {
          lines.add(const SourceLine('', 0, ''));
          return;
        }
        if (RegExp(r'^h[1-6]$').hasMatch(tag)) {
          final title = TextUtils.cleanLine(node.text);
          if (title.isNotEmpty) {
            section = title;
            lines.add(SourceLine(title, page, section));
          }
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
          final text = _inlineText(node);
          final clean = TextUtils.cleanLine(text);
          if (clean.isNotEmpty && !TextUtils.isPageNoise(clean)) {
            final sec = TextUtils.sectionTitle(clean);
            if (sec != null) section = sec;
            lines.add(SourceLine(clean, page, section));
          }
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
          buf.write(' ');
        } else if (tag == 'img') {
          buf.write('【图片，请对照原文档】');
        } else if (_skipTags.contains(tag)) {
          return;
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
}
