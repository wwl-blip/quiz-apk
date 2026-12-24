import 'dart:io';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../../domain/entities/document.dart';
import 'canonical_document.dart';
import 'omml_to_latex.dart';
import 'text_extractor.dart';

/// DOCX 抽取器：直接读 OOXML，支持段落、表格、OMML 公式与图片占位。
class DocxExtractor implements TextExtractor {
  static const _wrapperTags = {
    'sdt', 'sdtContent', 'hyperlink', 'smartTag', 'customXml', 'ins', 'moveTo',
  };

  @override
  Future<CanonicalDocument> extract(String filePath, String fileName) async {
    final bytes = await File(filePath).readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);
    final warnings = <String>[];

    final docFile = archive.files.firstWhere(
      (f) => f.name == 'word/document.xml',
      orElse: () => throw const FormatException('不是有效的 .docx 文件（缺少 word/document.xml）'),
    );
    final xml = XmlDocument.parse(String.fromCharCodes(docFile.content as List<int>));
    final body = _findByLocal(xml.rootElement, 'body');
    if (body == null) {
      throw const FormatException('DOCX 文档结构为空');
    }

    final lines = <SourceLine>[];
    var section = '';
    var page = 1;

    // 递归收集顶层正文块，兼容内容控件(w:sdt)、超链接等包装容器
    final blocks = <XmlElement>[];
    void collectBlocks(XmlElement parent) {
      for (final child in parent.childElements) {
        final tag = child.name.local;
        if (tag == 'p' || tag == 'tbl') {
          blocks.add(child);
        } else if (_wrapperTags.contains(tag)) {
          collectBlocks(child);
        }
      }
    }
    collectBlocks(body);

    for (final child in blocks) {
      final tag = child.name.local;
      if (tag == 'p') {
        final style = _styleOf(child);
        final text = _paragraphText(child);
        if (style.isNotEmpty) {
          final sec = TextUtils.sectionTitle('$style $text') ?? (style.contains('Heading') || style.contains('Title') ? text : null);
          if (sec != null && sec.isNotEmpty) section = sec;
        }
        final clean = TextUtils.cleanLine(text);
        if (clean.isNotEmpty && !TextUtils.isPageNoise(clean)) {
          final sec = TextUtils.sectionTitle(clean);
          if (sec != null) section = sec;
          lines.add(SourceLine(clean, page, section));
        }
        // 分页符
        if (child.findElements('br').any((b) => b.getAttribute('w:type') == 'page')) {
          page++;
        }
      } else if (tag == 'tbl') {
        for (final row in child.childElements.where((e) => e.name.local == 'tr')) {
          final cells = <String>[];
          for (final cell in row.childElements.where((e) => e.name.local == 'tc')) {
            final ct = cell.childElements
                .where((e) => e.name.local == 'p')
                .map(_paragraphText)
                .join(' ')
                .trim();
            cells.add(TextUtils.cleanLine(ct));
          }
          if (cells.isNotEmpty) {
            final line = '|${cells.join('|')}|';
            lines.add(SourceLine(line, page, section));
          }
        }
      }
    }

    final mediaCount = archive.files.where((f) => f.name.startsWith('word/media/')).length;
    if (mediaCount > 0) {
      warnings.add('文档含 $mediaCount 个图片（可能为公式或配图），请使用校对界面对照原文档');
    }
    final mathCount = lines.where((l) => TextUtils.hasFormula(l.text)).length;
    if (mathCount > 0) {
      warnings.add('检测到 $mathCount 行含数学公式，已转为 LaTeX 显示');
    }

    return CanonicalDocument(
      fileName: fileName,
      format: SourceFormat.docx,
      lines: lines,
      pageCount: page,
      warnings: warnings,
    );
  }

  static XmlElement? _findByLocal(XmlElement root, String local) {
    if (root.name.local == local) return root;
    for (final c in root.childElements) {
      final found = _findByLocal(c, local);
      if (found != null) return found;
    }
    return null;
  }

  static String _styleOf(XmlElement paragraph) {
    final pPr = paragraph.childElements.where((e) => e.name.local == 'pPr').firstOrNull;
    if (pPr == null) return '';
    final pStyle = pPr.childElements.where((e) => e.name.local == 'pStyle').firstOrNull;
    return pStyle?.getAttribute('w:val') ?? '';
  }

  /// 按文档顺序提取段落文本，并原位插入 OMML 转出的 LaTeX。
  static String _paragraphText(XmlElement paragraph) {
    final buf = StringBuffer();
    void walk(XmlNode node) {
      if (node is XmlText) {
        buf.write(node.text);
        return;
      }
      if (node is! XmlElement) return;
      final tag = node.name.local;
      if (tag == 'oMathPara') {
        final latex = OmmlToLatex.convert(node);
        if (latex.isNotEmpty) buf.write('\$\$$latex\$\$');
        return;
      }
      if (tag == 'oMath') {
        final latex = OmmlToLatex.convert(node);
        if (latex.isNotEmpty) buf.write('\$$latex\$');
        return;
      }
      if (tag == 't') {
        buf.write(node.text);
        return;
      }
      if (tag == 'tab') {
        buf.write(' ');
        return;
      }
      if (tag == 'br') {
        buf.write('\n');
        return;
      }
      if (tag == 'pPr' || tag == 'rPr' || tag == 'tblPr' || tag == 'trPr') return;
      for (final c in node.childElements) {
        walk(c);
      }
    }

    for (final c in paragraph.childElements) {
      walk(c);
    }
    return buf.toString();
  }
}
