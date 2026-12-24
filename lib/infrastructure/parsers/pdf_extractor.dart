import 'dart:io';
import 'dart:typed_data';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../domain/entities/document.dart';
import 'canonical_document.dart';
import 'ocr_extractor.dart';
import 'text_extractor.dart';

/// PDF 抽取器：自动区分文本型与扫描型，扫描页交给端侧 ML Kit OCR。
class PdfExtractor implements TextExtractor {
  /// 为 null 时（如后台 Isolate 中）跳过 OCR，仅返回已抽取文本并附警告
  final OcrExtractor? ocrExtractor;
  /// 每页有效字符数低于该阈值即判定为扫描页
  final int minCharsPerPage;

  PdfExtractor({this.ocrExtractor, this.minCharsPerPage = 8});

  static int countMeaningfulChars(String s) =>
      RegExp(r'[\u4e00-\u9fa5A-Za-z0-9]').allMatches(s).length;

  /// 纯 Dart 快速判断 PDF 是否含扫描页，可在 Isolate 中调用。
  static bool hasScannedPages(Uint8List bytes, {int minCharsPerPage = 8}) {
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
      if (ocrExtractor == null) {
        warnings.add('检测到 ${scannedPages.length} 个文字稀疏页，后台解析未启用 OCR；请确认文档为文本型 PDF');
      } else {
        ocrUsed = true;
        warnings.add('检测到 ${scannedPages.length} 个扫描页，已启用端侧 OCR；公式与选项请重点校对');
        try {
          final ocrResult = await ocrExtractor!.ocrPages(
            filePath: filePath,
            bytes: bytes,
            pageNumbers: scannedPages,
          );
          for (final entry in ocrResult.textByPage.entries) {
            pages[entry.key - 1] = entry.value;
          }
          pageImages = ocrResult.pageImages;
          warnings.addAll(ocrResult.warnings);
        } catch (e) {
          warnings.add('端侧 OCR 不可用：$e（需 Google Play 服务下载中文模型；文本型页面仍可正常识别）');
        }
      }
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
