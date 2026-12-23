import '../../domain/entities/document.dart';

/// 带来源信息的单行文本，作为切题器的统一输入。
class SourceLine {
  final String text;
  final int page;
  final String section;

  const SourceLine(this.text, this.page, this.section);
}

/// 三类/四类抽取器的统一中间表示。
class CanonicalDocument {
  final String fileName;
  final SourceFormat format;
  final List<SourceLine> lines;
  final int pageCount;
  final bool ocrUsed;
  final List<String> warnings;
  /// OCR 页面图片路径：page -> 本地 png 路径，供校对界面对照原页
  final Map<int, String> pageImages;

  const CanonicalDocument({
    required this.fileName,
    required this.format,
    required this.lines,
    required this.pageCount,
    this.ocrUsed = false,
    this.warnings = const [],
    this.pageImages = const {},
  });

  String get plainText => lines.map((l) => l.text).join('\n');
}
