import 'dart:io';
import 'dart:typed_data';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../domain/entities/document.dart';
import 'canonical_document.dart';
import 'mojibake_repair.dart';
import 'ocr_extractor.dart';
import 'pdf_text_layout.dart';
import 'text_extractor.dart';

/// PDF 抽取器：按坐标重建阅读顺序，自动区分文本型与扫描型，扫描页交给端侧 ML Kit OCR。
class PdfExtractor implements TextExtractor {
  /// 为 null 时（如后台 Isolate 中）跳过 OCR，仅返回已抽取文本并附警告
  final OcrExtractor? ocrExtractor;
  /// 每页有效字符数低于该阈值即判定为扫描页
  final int minCharsPerPage;

  PdfExtractor({this.ocrExtractor, this.minCharsPerPage = 8});

  static int countMeaningfulChars(String s) =>
      RegExp(r'[\u4e00-\u9fa5A-Za-z0-9]').allMatches(s).length;

  /// 从单页带坐标的文字片段重建阅读顺序后的文本行。
  ///
  /// 先按 word/glyph 坐标重组，规避 PDF 内容流按字体分组导致的行内错序与串题。
  static List<String> extractOrderedPageLines(
    PdfTextExtractor extractor,
    int pageIndex, {
    double pageWidth = 0,
  }) {
    final lines = extractor.extractTextLines(
      startPageIndex: pageIndex,
      endPageIndex: pageIndex,
    );
    final pieces = <LayoutPiece>[];
    for (final line in lines) {
      final words = line.wordCollection;
      final wordChars = words.fold<int>(0, (sum, w) => sum + w.text.length);
      final lineChars = line.text.length;
      if (words.isNotEmpty && wordChars >= lineChars * 0.75) {
        for (final w in words) {
          final b = w.bounds;
          if (w.text.trim().isEmpty) continue;
          pieces.add(LayoutPiece(
            top: b.top,
            left: b.left,
            right: b.right,
            fontSize: w.fontSize > 0 ? w.fontSize : line.fontSize,
            text: w.text,
          ));
        }
      } else if (line.text.trim().isNotEmpty) {
        final b = line.bounds;
        pieces.add(LayoutPiece(
          top: b.top,
          left: b.left,
          right: b.right,
          fontSize: line.fontSize > 0 ? line.fontSize : 10,
          text: line.text,
        ));
      }
    }
    var ordered = PdfTextLayout.rebuildLines(pieces, pageWidth: pageWidth);
    // 兜底：若坐标通道异常缺失，退回 Syncfusion 版面文本抽取。
    if (ordered.isEmpty || ordered.join('').trim().length < 20) {
      final fallback = extractor.extractText(
        startPageIndex: pageIndex,
        endPageIndex: pageIndex,
        layoutText: true,
      );
      if (fallback.trim().isNotEmpty) {
        ordered = fallback.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
      }
    }
    return ordered;
  }

  /// 纯 Dart 快速判断 PDF 是否含扫描页，可在 Isolate 中调用。
  static bool hasScannedPages(Uint8List bytes, {int minCharsPerPage = 8}) {
    final pdf = PdfDocument(inputBytes: bytes);
    final extractor = PdfTextExtractor(pdf);
    try {
      for (var i = 0; i < pdf.pages.count; i++) {
        final width = pdf.pages[i].size.width;
        final raw = extractOrderedPageLines(extractor, i, pageWidth: width).join('\n');
        if (countMeaningfulChars(raw) < minCharsPerPage ||
            MojibakeRepair.looksGarbled(raw)) {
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
        final width = pdf.pages[i].size.width;
        final lines = extractOrderedPageLines(extractor, i, pageWidth: width);
        final text = TextUtils.normalize(lines.join('\n'));
        pages.add(text);
        // 文本层乱码且无法自动还原时，交给端侧 OCR 重建文本
        if (countMeaningfulChars(text) < minCharsPerPage ||
            MojibakeRepair.looksGarbled(text)) {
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
        warnings.add('检测到 ${scannedPages.length} 个扫描或字体编码乱码页，后台解析未启用 OCR；文本型 PDF 请确认字体编码兼容');
      } else {
        ocrUsed = true;
        warnings.add('检测到 ${scannedPages.length} 个扫描/乱码页，已启用端侧 OCR；公式与选项请重点校对');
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
