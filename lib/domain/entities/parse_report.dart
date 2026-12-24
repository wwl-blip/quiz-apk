import 'dart:convert';

import 'document.dart';

/// 单次导入的解析报告，供导入结果页与后续质量复盘使用。
class ParseReport {
  final String documentId;
  final SourceFormat format;
  final int pageCount;
  final int totalQuestions;
  final int needsReviewCount;
  final int conflictCount;
  final int answerTableEntries;
  final bool ocrUsed;
  final List<String> warnings;
  final int elapsedMs;
  /// 诊断信息：抽取出的有效文本行数、字符数、前若干行样本
  final int textLines;
  final int textChars;
  final List<String> sampleLines;

  const ParseReport({
    required this.documentId,
    required this.format,
    required this.pageCount,
    required this.totalQuestions,
    required this.needsReviewCount,
    required this.conflictCount,
    required this.answerTableEntries,
    required this.ocrUsed,
    required this.warnings,
    required this.elapsedMs,
    this.textLines = 0,
    this.textChars = 0,
    this.sampleLines = const [],
  });

  String toJson() => jsonEncode({
        'documentId': documentId,
        'format': format.name,
        'pageCount': pageCount,
        'totalQuestions': totalQuestions,
        'needsReviewCount': needsReviewCount,
        'conflictCount': conflictCount,
        'answerTableEntries': answerTableEntries,
        'ocrUsed': ocrUsed,
        'warnings': warnings,
        'elapsedMs': elapsedMs,
        'textLines': textLines,
        'textChars': textChars,
        'sampleLines': sampleLines,
      });

  factory ParseReport.fromJson(String s) {
    final m = jsonDecode(s) as Map<String, dynamic>;
    return ParseReport(
      documentId: m['documentId'] as String? ?? '',
      format: SourceFormat.fromString(m['format'] as String? ?? ''),
      pageCount: (m['pageCount'] as num?)?.toInt() ?? 0,
      totalQuestions: (m['totalQuestions'] as num?)?.toInt() ?? 0,
      needsReviewCount: (m['needsReviewCount'] as num?)?.toInt() ?? 0,
      conflictCount: (m['conflictCount'] as num?)?.toInt() ?? 0,
      answerTableEntries: (m['answerTableEntries'] as num?)?.toInt() ?? 0,
      ocrUsed: m['ocrUsed'] as bool? ?? false,
      warnings: (m['warnings'] as List?)?.cast<String>() ?? [],
      elapsedMs: (m['elapsedMs'] as num?)?.toInt() ?? 0,
      textLines: (m['textLines'] as num?)?.toInt() ?? 0,
      textChars: (m['textChars'] as num?)?.toInt() ?? 0,
      sampleLines: (m['sampleLines'] as List?)?.cast<String>() ?? [],
    );
  }

  @override
  String toString() =>
      '共 $totalQuestions 题 · 待校对 $needsReviewCount · 冲突 $conflictCount · 速查表 $answerTableEntries 项';
}
