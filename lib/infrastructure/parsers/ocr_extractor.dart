import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf_render/pdf_render.dart';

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

/// 使用 pdf_render 渲染页面 + Google ML Kit 中文端侧识别。
class OcrExtractor {
  final double renderScale;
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

    final pdf = await PdfDocument.openFile(filePath);
    try {
      for (final pageNo in pageNumbers) {
        try {
          final page = await pdf.getPage(pageNo);
          final rendered = await page.render(
            scale: renderScale,
            fullWidth: maxRenderWidth,
          );
          final byteData =
              await rendered.image.toByteData(format: ui.ImageByteFormat.png);
          if (byteData == null) continue;
          final pngBytes = byteData.buffer.asUint8List();
          final pngFile =
              File('${tmpDir.path}/ocr_page_${DateTime.now().microsecondsSinceEpoch}_$pageNo.png');
          await pngFile.writeAsBytes(pngBytes);
          pageImages[pageNo] = pngFile.path;

          final inputImage = InputImage.fromFilePath(pngFile.path);
          final recognized = await recognizer.processImage(inputImage);
          textByPage[pageNo] = recognized.text;
        } catch (e) {
          warnings.add('第 $pageNo 页 OCR 失败：$e');
        }
      }
    } finally {
      await pdf.dispose();
      await recognizer.close();
    }
    return OcrResult(
      textByPage: textByPage,
      pageImages: pageImages,
      warnings: warnings,
    );
  }
}
