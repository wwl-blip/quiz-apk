import 'dart:io';
import 'dart:typed_data';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfx/pdfx.dart' as pdfx;

/// 扫描页 OCR 结果。
class OcrResult {
  final Map<int, String> textByPage;
  final Map<int, String> pageImages;
  final List<String> warnings;

  const OcrResult({
    required this.textByPage,
    required this.pageImages,
    this.warnings = const [],
  });
}

/// 用 pdfx(pdfium) 把 PDF 页渲染成 PNG，再交给 Google ML Kit 中文端侧识别。
///
/// 说明：原先依赖的 pdf_render 仍在使用 Flutter v1 嵌入 API（Registrar），
/// 在 Flutter 3.x 新构建流程下无法编译，故改用 pdfx 渲染。
class OcrExtractor {
  /// 相对 72 DPI 的渲染倍数。
  final double renderScale;

  /// 渲染后的最大像素宽度，避免超大页占用内存。
  final double maxRenderWidth;

  OcrExtractor({this.renderScale = 2.0, this.maxRenderWidth = 1800});

  Future<OcrResult> ocrPages({
    required String filePath,
    required Uint8List bytes,
    required List<int> pageNumbers,
  }) async {
    final textByPage = <int, String>{};
    final pageImages = <int, String>{};
    final warnings = <String>[];
    final tmpDir = await getTemporaryDirectory();
    final recognizer = TextRecognizer(script: TextRecognitionScript.chinese);

    final document = await pdfx.PdfDocument.openFile(filePath);
    try {
      for (final pageNo in pageNumbers) {
        try {
          final page = await document.getPage(pageNo);
          double width = page.width * renderScale;
          double height = page.height * renderScale;
          if (width > maxRenderWidth) {
            final ratio = maxRenderWidth / width;
            width = maxRenderWidth;
            height = height * ratio;
          }

          final pageImage = await page.render(
            width: width.roundToDouble(),
            height: height.roundToDouble(),
            format: pdfx.PdfPageImageFormat.png,
          );
          await page.close();
          if (pageImage == null) {
            warnings.add('第 $pageNo 页渲染失败：返回空图像');
            continue;
          }

          final pngFile = File(
              '${tmpDir.path}/ocr_page_${DateTime.now().microsecondsSinceEpoch}_$pageNo.png');
          await pngFile.writeAsBytes(pageImage.bytes);
          pageImages[pageNo] = pngFile.path;

          final inputImage = InputImage.fromFilePath(pngFile.path);
          final recognized = await recognizer.processImage(inputImage);
          textByPage[pageNo] = recognized.text;
        } catch (e) {
          warnings.add('第 $pageNo 页 OCR 失败：$e');
        }
      }
    } finally {
      await document.close();
      await recognizer.close();
    }

    return OcrResult(
      textByPage: textByPage,
      pageImages: pageImages,
      warnings: warnings,
    );
  }
}