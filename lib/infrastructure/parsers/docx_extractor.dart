import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../../domain/entities/document.dart';
import 'canonical_document.dart';
import 'mojibake_repair.dart';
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
    final xml = XmlDocument.parse(decodeXmlBytes(docFile.content as List<int>));
    ArchiveFile? numberingFile;
    for (final f in archive.files) {
      if (f.name == 'word/numbering.xml') {
        numberingFile = f;
        break;
      }
    }
    final numbering = _WordNumbering(numberingFile == null
        ? null
        : XmlDocument.parse(decodeXmlBytes(numberingFile.content as List<int>))
            .rootElement);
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
        final rawText = _paragraphText(child);
        final prefix = _autoNumberPrefix(child, numbering);
        final text = prefix != null &&
                !RegExp(r'^\d{1,4}\s*[.．、)）]').hasMatch(rawText.trim())
            ? '$prefix ${rawText.trim()}'
            : rawText;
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

  /// OOXML 的 word/document.xml 只可能是 UTF-8 或 UTF-16，
  /// 必须按字节编码解码；String.fromCharCodes 会把 UTF-8 中文变成 Latin-1 乱码。
  static String decodeXmlBytes(List<int> bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return utf8.decode(bytes.sublist(3));
    }
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return _decodeUtf16(bytes.sublist(2), true);
    }
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _decodeUtf16(bytes.sublist(2), false);
    }
    final headLen = bytes.length < 256 ? bytes.length : 256;
    final head = String.fromCharCodes(bytes.sublist(0, headLen));
    final encMatch = RegExp(r'encoding\s*=\s*["\x27]([A-Za-z0-9_\-]+)["\x27]')
        .firstMatch(head);
    if (encMatch != null) {
      final enc = Encoding.getByName(encMatch.group(1)!);
      if (enc != null) {
        try {
          return enc.decode(bytes);
        } catch (_) {}
      }
    }
    try {
      return utf8.decode(bytes);
    } catch (_) {}
    final gbk = Encoding.getByName('gbk');
    if (gbk != null) {
      try {
        return gbk.decode(bytes);
      } catch (_) {}
    }
    return MojibakeRepair.fix(String.fromCharCodes(bytes));
  }

  static String _decodeUtf16(List<int> bytes, bool littleEndian) {
    final units = <int>[];
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      units.add(littleEndian
          ? bytes[i] | (bytes[i + 1] << 8)
          : (bytes[i] << 8) | bytes[i + 1]);
    }
    return String.fromCharCodes(units);
  }

  static String? _attr(XmlElement element, String local) {
    for (final a in element.attributes) {
      if (a.name.local == local) return a.value;
    }
    return null;
  }

  /// Word 自动编号（w:numPr）还原：numbering.xml 中定义的列表号不会出现在 w:t 中，
  /// 不还原会导致题号全部丢失或整体错位。
  static String? _autoNumberPrefix(
    XmlElement paragraph,
    _WordNumbering numbering,
  ) {
    final pPr = paragraph.childElements
        .where((e) => e.name.local == 'pPr')
        .firstOrNull;
    if (pPr == null) return null;
    final numPr = pPr.childElements
        .where((e) => e.name.local == 'numPr')
        .firstOrNull;
    if (numPr == null) return null;
    final ilvlEl = numPr.childElements
        .where((e) => e.name.local == 'ilvl')
        .firstOrNull;
    final numIdEl = numPr.childElements
        .where((e) => e.name.local == 'numId')
        .firstOrNull;
    final numId = numIdEl == null ? null : _attr(numIdEl, 'val');
    if (numId == null || numId == '0') return null;
    final ilvl = int.tryParse(ilvlEl == null ? '0' : (_attr(ilvlEl, 'val') ?? '0')) ?? 0;
    return numbering.next(numId, ilvl);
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

class _NumLevel {
  final int start;
  final String text;
  final String format;

  const _NumLevel({required this.start, required this.text, required this.format});
}

/// 解析 word/numbering.xml 的自动编号定义并维护每个列表的计数。
class _WordNumbering {
  final Map<String, String> _numToAbstract = {};
  final Map<String, Map<int, _NumLevel>> _abstractLevels = {};
  final Map<String, Map<int, int>> _counters = {};

  _WordNumbering(XmlElement? root) {
    if (root == null) return;
    for (final num in root.childElements.where((e) => e.name.local == 'num')) {
      final id = DocxExtractor._attr(num, 'numId');
      final abs = num.childElements
          .where((e) => e.name.local == 'abstractNumId')
          .firstOrNull;
      if (id == null || abs == null) continue;
      final v = DocxExtractor._attr(abs, 'val');
      if (v != null) _numToAbstract[id] = v;
    }
    for (final abs in root.childElements.where((e) => e.name.local == 'abstractNum')) {
      final id = DocxExtractor._attr(abs, 'abstractNumId');
      if (id == null) continue;
      final levels = <int, _NumLevel>{};
      for (final lvl in abs.childElements.where((e) => e.name.local == 'lvl')) {
        final ilvl = int.tryParse(DocxExtractor._attr(lvl, 'ilvl') ?? '0') ?? 0;
        final startEl = lvl.childElements
            .where((e) => e.name.local == 'start')
            .firstOrNull;
        final textEl = lvl.childElements
            .where((e) => e.name.local == 'lvlText')
            .firstOrNull;
        final fmtEl = lvl.childElements
            .where((e) => e.name.local == 'numFmt')
            .firstOrNull;
        levels[ilvl] = _NumLevel(
          start: int.tryParse(startEl == null ? '1' : (DocxExtractor._attr(startEl, 'val') ?? '1')) ?? 1,
          text: textEl == null ? '%1.' : (DocxExtractor._attr(textEl, 'val') ?? '%1.'),
          format: fmtEl == null ? 'decimal' : (DocxExtractor._attr(fmtEl, 'val') ?? 'decimal'),
        );
      }
      _abstractLevels[id] = levels;
    }
  }

  String? next(String numId, int ilvl) {
    final absId = _numToAbstract[numId];
    if (absId == null) return null;
    final levels = _abstractLevels[absId];
    if (levels == null || levels.isEmpty) return null;
    final level = levels[ilvl] ?? levels[levels.keys.first];
    final counter = _counters.putIfAbsent(numId, () => {});
    final current = counter[ilvl] ?? level.start;
    counter[ilvl] = current + 1;
    for (final k in counter.keys.toList()) {
      if (k > ilvl) counter[k] = levels[k]?.start ?? 1;
    }
    var out = level.text;
    for (var i = 1; i <= 9; i++) {
      final token = '%$i';
      if (!out.contains(token)) continue;
      final lv = levels[i - 1];
      final val = i - 1 == ilvl ? current : (counter[i - 1] ?? lv?.start ?? 1);
      out = out.replaceAll(token, _format(val, lv?.format ?? 'decimal'));
    }
    return out.trim();
  }

  static String _format(int n, String fmt) {
    switch (fmt) {
      case 'upperLetter':
        var x = n;
        final buf = StringBuffer();
        while (x > 0) {
          buf.write(String.fromCharCode(65 + (x - 1) % 26));
          x = (x - 1) ~/ 26;
        }
        return buf.toString().split('').reversed.join();
      case 'lowerLetter':
        return _format(n, 'upperLetter').toLowerCase();
      case 'upperRoman':
      case 'lowerRoman':
        const vals = [
          [1000, 'M'], [900, 'CM'], [500, 'D'], [400, 'CD'],
          [100, 'C'], [90, 'XC'], [50, 'L'], [40, 'XL'],
          [10, 'X'], [9, 'IX'], [5, 'V'], [4, 'IV'], [1, 'I'],
        ];
        var x = n;
        final buf = StringBuffer();
        for (final pair in vals) {
          while (x >= pair[0] as int) {
            buf.write(pair[1]);
            x -= pair[0] as int;
          }
        }
        return fmt == 'lowerRoman' ? buf.toString().toLowerCase() : buf.toString();
      default:
        return '$n';
    }
  }
}
