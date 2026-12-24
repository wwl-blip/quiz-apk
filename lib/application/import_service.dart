import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../domain/entities/document.dart';
import '../domain/entities/parse_report.dart';
import '../domain/entities/question.dart';
import '../domain/repositories/document_repository.dart';
import '../domain/repositories/question_repository.dart';
import '../infrastructure/parsers/answer_table_matcher.dart';
import '../infrastructure/parsers/canonical_document.dart';
import '../infrastructure/parsers/docx_extractor.dart';
import '../infrastructure/parsers/html_extractor.dart';
import '../infrastructure/parsers/ocr_extractor.dart';
import '../infrastructure/parsers/pdf_extractor.dart';
import '../infrastructure/parsers/plain_text_extractor.dart';
import '../infrastructure/parsers/question_splitter.dart';
import '../infrastructure/parsers/text_extractor.dart';

const supportedExtensions = ['pdf', 'docx', 'html', 'htm', 'txt', 'md'];

class ImportProgress {
  final String fileName;
  final String stage;
  final double? percent;

  const ImportProgress(this.fileName, this.stage, [this.percent]);
}

class _ParsedPayload {
  final CanonicalDocument doc;
  final List<Question> questions;

  const _ParsedPayload(this.doc, this.questions);
}

/// 导入编排：复制原文件到沙盒（只读）→ 解析 → 切题 → 持久化。
/// 文本型文档在 Isolate 中解析避免阻塞 UI；OCR 因平台通道限制在主 isolate 逐页执行。
class ImportService {
  final DocumentRepository docRepo;
  final QuestionRepository qRepo;

  ImportService({required this.docRepo, required this.qRepo});

  Future<ParseReport> importFile(
    String? sourcePath,
    String fileName, {
    Uint8List? sourceBytes,
    void Function(ImportProgress)? onProgress,
  }) async {
    final ext = p.extension(fileName).toLowerCase().replaceFirst('.', '');
    if (!supportedExtensions.contains(ext)) {
      throw UnsupportedError('暂不支持 .$ext，仅支持 PDF / DOCX / HTML / TXT / MD');
    }
    final docId = '${DateTime.now().microsecondsSinceEpoch}_${fileName.hashCode.abs()}';
    final appDir = await getApplicationDocumentsDirectory();
    final targetDir = Directory(p.join(appDir.path, 'imports', docId));
    await targetDir.create(recursive: true);
    final rawPath = p.join(targetDir.path, 'source.$ext');
    if (sourcePath != null && sourcePath.isNotEmpty) {
      await File(sourcePath).copy(rawPath);
    } else if (sourceBytes != null) {
      await File(rawPath).writeAsBytes(sourceBytes);
    } else {
      throw ArgumentError('无法获取文件内容：Android 文件 URI 无直接路径，请通过系统「文件管理」选择或勾选「使用文档」');
    }

    final doc = ImportedDocument(
      id: docId,
      fileName: fileName,
      format: SourceFormat.pdfText,
      fileSize: await File(rawPath).length(),
      rawPath: rawPath,
      importedAt: DateTime.now(),
      status: DocumentStatus.parsing,
    );
    await docRepo.upsert(doc);

    final sw = Stopwatch()..start();
    try {
      onProgress?.call(ImportProgress(fileName, '正在抽取文本…', 0.1));

      _ParsedPayload payload;
      if (ext == 'pdf') {
        // 纯 Dart 在 Isolate 中判读是否有文本层；扫描件才走主 isolate OCR
        final needsOcr = await _pdfHasScannedPages(rawPath);
        if (needsOcr) {
          onProgress?.call(ImportProgress(fileName, '检测到扫描页，正在端侧 OCR…', 0.2));
          final ocr = OcrExtractor();
          final pdfExtractor = PdfExtractor(ocrExtractor: ocr);
          final canonical = await pdfExtractor.extract(rawPath, fileName);
          final questions = QuestionSplitter.split(
            canonical,
            docId: docId,
            ocrUsed: canonical.ocrUsed,
          );
          payload = _ParsedPayload(canonical, questions);
        } else {
          payload = await compute(_parseTextInIsolate, {
            'path': rawPath,
            'name': fileName,
            'ext': ext,
            'docId': docId,
          });
        }
      } else {
        payload = await compute(_parseTextInIsolate, {
          'path': rawPath,
          'name': fileName,
          'ext': ext,
          'docId': docId,
        });
      }

      onProgress?.call(ImportProgress(fileName, '正在写入题库…', 0.9));
      await qRepo.insertMany(payload.questions);

      final needsReview = payload.questions.where((q) => q.needsAttention).length;
      final conflicts = payload.questions
          .where((q) => q.reviewStatus == ReviewStatus.conflict)
          .length;
      final warnings = <String>[...payload.doc.warnings];
      final textLines = payload.doc.lines.length;
      final textChars = payload.doc.plainText.length;
      final sampleLines = payload.doc.lines
          .where((l) => l.text.isNotEmpty)
          .take(6)
          .map((l) => l.text)
          .toList();
      if (payload.questions.isEmpty) {
        warnings.add(textChars == 0
            ? '未抽取到任何文字：可能是图片扫描件（需 Google Play 服务下载 OCR 模型）或 PDF 字体编码不兼容'
            : '已抽取 $textLines 行文字但未识别到题目，请检查题号/选项排版或手动新增');
      }
      var tableEntries = 0;
      for (final slice in QuestionSplitter.splitByVolume(payload.doc.lines)) {
        tableEntries += AnswerTableMatcher.extract(slice.lines).answers.length;
      }
      final report = ParseReport(
        documentId: docId,
        format: payload.doc.format,
        pageCount: payload.doc.pageCount,
        totalQuestions: payload.questions.length,
        needsReviewCount: needsReview,
        conflictCount: conflicts,
        answerTableEntries: tableEntries,
        ocrUsed: payload.doc.ocrUsed,
        warnings: warnings,
        elapsedMs: sw.elapsedMilliseconds,
        textLines: textLines,
        textChars: textChars,
        sampleLines: sampleLines,
      );
      final status = payload.questions.isEmpty
          ? DocumentStatus.failed
          : needsReview > 0
              ? DocumentStatus.needsReview
              : DocumentStatus.ready;
      await docRepo.updateParseResult(docId, report, status);
      onProgress?.call(ImportProgress(fileName, '导入完成', 1.0));
      return report;
    } catch (e) {
      await docRepo.upsert(doc.copyWith(
        status: DocumentStatus.failed,
        errorMessage: e.toString(),
      ));
      rethrow;
    }
  }

  /// 在 Isolate 中检测 PDF 是否含扫描页（纯 Dart，不触发 OCR 平台通道）。
  static Future<bool> _pdfHasScannedPages(String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      return await compute(_pdfScanHintIsolate, bytes);
    } catch (_) {
      return false;
    }
  }

  static Future<void> deleteDocument(String docId) async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(appDir.path, 'imports', docId));
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}

bool _pdfScanHintIsolate(Uint8List bytes) =>
    PdfExtractor.hasScannedPages(bytes);

Future<_ParsedPayload> _parseTextInIsolate(Map<String, String> args) async {
  final path = args['path']!;
  final name = args['name']!;
  final ext = args['ext']!;
  final docId = args['docId']!;
  final TextExtractor extractor = switch (ext) {
    'pdf' => PdfExtractor(),
    'docx' => DocxExtractor(),
    'html' || 'htm' => HtmlExtractor(),
    _ => PlainTextExtractor(),
  };
  final doc = await extractor.extract(path, name);
  final questions = QuestionSplitter.split(doc, docId: docId, ocrUsed: false);
  return _ParsedPayload(doc, questions);
}
