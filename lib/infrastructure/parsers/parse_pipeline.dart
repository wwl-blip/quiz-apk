import 'package:path/path.dart' as p;

import '../../domain/entities/document.dart';
import '../../domain/entities/parse_report.dart';
import '../../domain/repositories/document_repository.dart';
import '../../domain/repositories/question_repository.dart';
import 'answer_table_matcher.dart';
import 'canonical_document.dart';
import 'question_splitter.dart';
import 'text_extractor.dart';

/// 解析流水线：抽取 → 切题 → 速查表回填 → 持久化 → 生成解析报告。
class ParsePipeline {
  final DocumentRepository docRepo;
  final QuestionRepository qRepo;
  final Map<String, TextExtractor> extractors;

  ParsePipeline({
    required this.docRepo,
    required this.qRepo,
    required this.extractors,
  });

  Future<ParseReport> run({
    required String filePath,
    required String fileName,
    required String docId,
  }) async {
    final sw = Stopwatch()..start();
    final ext = p.extension(fileName).toLowerCase();
    final extractor = extractors[ext];
    if (extractor == null) {
      throw UnsupportedError('暂不支持 $ext 格式，请使用文本型/扫描型 PDF、.docx 或 .html');
    }

    final CanonicalDocument doc;
    try {
      doc = await extractor.extract(filePath, fileName);
    } catch (e) {
      throw FormatException('文档解析失败：$e');
    }

    final questions = QuestionSplitter.split(
      doc,
      docId: docId,
      ocrUsed: doc.ocrUsed,
    );
    await qRepo.insertMany(questions);

    var tableEntries = 0;
    for (final slice in QuestionSplitter.splitByVolume(doc.lines)) {
      tableEntries += AnswerTableMatcher.extract(slice.lines).answers.length;
    }

    final needsReview = questions.where((q) => q.needsAttention).length;
    final conflicts = questions
        .where((q) => q.reviewStatus == ReviewStatus.conflict)
        .length;
    final warnings = <String>[...doc.warnings];
    if (questions.isEmpty) {
      warnings.add('未识别到题目，请检查文档排版或手动新增题目');
    }

    final report = ParseReport(
      documentId: docId,
      format: doc.format,
      pageCount: doc.pageCount,
      totalQuestions: questions.length,
      needsReviewCount: needsReview,
      conflictCount: conflicts,
      answerTableEntries: tableEntries,
      ocrUsed: doc.ocrUsed,
      warnings: warnings,
      elapsedMs: sw.elapsedMilliseconds,
    );

    final status = questions.isEmpty
        ? DocumentStatus.failed
        : needsReview > 0
            ? DocumentStatus.needsReview
            : DocumentStatus.ready;
    await docRepo.updateParseResult(docId, report, status);
    return report;
  }
}
