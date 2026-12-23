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
    );
  }

  @override
  String toString() =>
      '共 $totalQuestions 题 · 待校对 $needsReviewCount · 冲突 $conflictCount · 速查表 $answerTableEntries 项';
}
