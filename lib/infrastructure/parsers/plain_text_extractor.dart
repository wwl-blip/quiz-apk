import 'dart:convert';
import 'dart:io';

import '../../domain/entities/document.dart';
import 'canonical_document.dart';
import 'text_extractor.dart';

/// 纯文本 / Markdown 题库抽取器：兼容 UTF-8（含 BOM）与 GBK 编码。
class PlainTextExtractor implements TextExtractor {
  @override
  Future<CanonicalDocument> extract(String filePath, String fileName) async {
    final bytes = await File(filePath).readAsBytes();
    String raw;
    try {
      raw = utf8.decode(bytes, allowMalformed: false);
    } catch (_) {
      try {
        raw = gbk.decode(bytes);
      } catch (_) {
        raw = utf8.decode(bytes, allowMalformed: true);
      }
    }
    if (raw.startsWith('\uFEFF')) raw = raw.substring(1);
    final lines = <SourceLine>[];
    var section = '';
    for (final l in TextUtils.normalize(raw).split('\n')) {
      final clean = TextUtils.cleanLine(l);
      if (clean.isEmpty || TextUtils.isPageNoise(clean)) continue;
      final sec = TextUtils.sectionTitle(clean);
      if (sec != null) section = sec;
      lines.add(SourceLine(clean, 1, section));
    }
    return CanonicalDocument(
      fileName: fileName,
      format: SourceFormat.text,
      lines: lines,
      pageCount: 1,
      warnings: TextUtils.hasFormula(raw)
          ? ['检测到 LaTeX 公式（\$...\$ / \$\$...\$\$），已保留并渲染']
          : const [],
    );
  }
}
