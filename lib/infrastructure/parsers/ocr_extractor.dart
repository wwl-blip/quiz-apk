import 'dart:io';
import 'dart:typed_data';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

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

/// 使用 printing(pdfium) 渲染页面 + Google ML Kit 中文端侧识别。
///
/// 说明：原实现依赖 pdf_render，该插件仍使用 Flutter v1 嵌入 API（Registrar），
/// 在 Flutter 3.x 新构建流程下无法编译，故改为 printing 的 raster 能力。
class OcrExtractor {
  /// 渲染分辨率（DPI）。renderScale 为相对 72 DPI 的倍数。
  final double dpi;

  OcrExtractor({double renderScale = 2.0}) : dpi = 72 * renderScale;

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
    final document = PdfDocument.openData(bytes);

    try {
      await for (final raster
          in Printing.raster(document, pages: pageNumbers, dpi: dpi)) {
        final pageNo = raster.pageNumber;
        try {
          final pngBytes = await raster.toPng();
          final pngFile = File(
              '${tmpDir.path}/ocr_page_${DateTime.now().microsecondsSinceEpoch}_$pageNo.png');
          await pngFile.writeAsBytes(pngBytes);
          pageImages[pageNo] = pngFile.path;

          final inputImage = InputImage.fromFilePath(pngFile.path);
          final recognized = await recognizer.processImage(inputImage);
          textByPage[pageNo] = recognized.text;
        } catch (e) {
          warnings.add('第 $pageNo 页 OCR 失败：$e');
        }
      }
    } catch (e) {
      warnings.add('PDF 页面渲染失败：$e');
    } finally {
      await recognizer.close();
    }

    return OcrResult(
      textByPage: textByPage,
      pageImages: pageImages,
      warnings: warnings,
    );
  }
}