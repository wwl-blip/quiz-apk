import 'dart:io';
import 'dart:typed_data';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../domain/entities/document.dart';
import 'canonical_document.dart';
import 'ocr_extractor.dart';
import 'text_extractor.dart';

/// PDF 抽取器：自动区分文本型与扫描型，扫描页交给端侧 ML Kit OCR。
class PdfExtractor implements TextExtractor {
  final OcrExtractor ocrExtractor;
  /// 每页有效字符数低于该阈值即判定为扫描页
  final int minCharsPerPage;

  PdfExtractor({required this.ocrExtractor, this.minCharsPerPage = 25});

  static int countMeaningfulChars(String s) =>
      RegExp(r'[\u4e00-\u9fa5A-Za-z0-9]').allMatches(s).length;

  /// 纯 Dart 快速判断 PDF 是否含扫描页，可在 Isolate 中调用。
  static bool hasScannedPages(Uint8List bytes, {int minCharsPerPage = 25}) {
    final pdf = PdfDocument(inputBytes: bytes);
    final extractor = PdfTextExtractor(pdf);
    try {
      for (var i = 0; i < pdf.pages.count; i++) {
        if (countMeaningfulChars(
                extractor.extractText(startPageIndex: i, endPageIndex: i)) <
            minCharsPerPage) {
          return true;
        }
      }
      return false;
    } finally {
      pdf.dispose();
    }
  }

  @override
  Future<CanonicalDocument> extract(String filePath, String fileName) async {
    final bytes = await File(filePath).readAsBytes();
    final pdf = PdfDocument(inputBytes: bytes);
    final extractor = PdfTextExtractor(pdf);
    final warnings = <String>[];
    final pages = <String>[];
    final scannedPages = <int>[];

    try {
      for (var i = 0; i < pdf.pages.count; i++) {
        final text = TextUtils.normalize(
            extractor.extractText(startPageIndex: i, endPageIndex: i));
        pages.add(text);
        if (countMeaningfulChars(text) < minCharsPerPage) {
          scannedPages.add(i + 1);
        }
      }
    } finally {
      pdf.dispose();
    }

    Map<int, String> pageImages = {};
    var ocrUsed = false;
    if (scannedPages.isNotEmpty) {
      ocrUsed = true;
      warnings.add('检测到 ${scannedPages.length} 个扫描页，已启用端侧 OCR；公式与选项请重点校对');
      final ocrResult = await ocrExtractor.ocrPages(
        filePath: filePath,
        bytes: bytes,
        pageNumbers: scannedPages,
      );
      for (final entry in ocrResult.textByPage.entries) {
        pages[entry.key - 1] = entry.value;
      }
      pageImages = ocrResult.pageImages;
    }

    return CanonicalDocument(
      fileName: fileName,
      format: ocrUsed ? SourceFormat.pdfScanned : SourceFormat.pdfText,
      lines: TextUtils.linesFromPages(pages),
      pageCount: pages.length,
      ocrUsed: ocrUsed,
      warnings: warnings,
      pageImages: pageImages,
    );
  }
}
