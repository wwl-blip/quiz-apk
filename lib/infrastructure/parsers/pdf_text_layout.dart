import 'dart:math' as math;

/// 单个带坐标的 PDF 文本片段（只依赖几何与文本，便于纯 Dart 单测）。
class LayoutPiece {
  final double top;
  final double left;
  final double right;
  final double fontSize;
  final String text;

  const LayoutPiece({
    required this.top,
    required this.left,
    required this.right,
    required this.fontSize,
    required this.text,
  });
}

/// 按坐标重建 PDF 阅读顺序。
///
/// 很多 Word 导出的中文 PDF 在内容流里按字体分组绘制：同一行先画 Times New Roman
/// 的数字/字母，再画宋体中文，导致纯内容流顺序把一行拆散、把不同行交错。
/// 这里先做视觉行聚类（按 top），再在同一行内按 left 排序拼接，
/// 从而恢复「题干—选项—答案—解析」的正确顺序。
class PdfTextLayout {
  static bool _isAsciiWordChar(int r) =>
      (r >= 0x30 && r <= 0x39) ||
      (r >= 0x41 && r <= 0x5A) ||
      (r >= 0x61 && r <= 0x7A);

  /// 将片段按视觉行重建为文本行列表。
  static List<String> rebuildLines(
    List<LayoutPiece> pieces, {
    double pageWidth = 0,
  }) {
    if (pieces.isEmpty) return const <String>[];
    final usable = pieces.where((p) => p.text.trim().isNotEmpty).toList();
    if (usable.isEmpty) return const <String>[];

    final rows = _clusterRows(usable);

    // 双栏版面检测：必须基于已聚类的视觉行（整行较窄且分列两侧），
    // 不能用零散片段判断，否则单栏中文 PDF 会被误拆。
    if (pageWidth > 200 && rows.length >= 20) {
      final leftRows = <List<LayoutPiece>>[];
      final rightRows = <List<LayoutPiece>>[];
      for (final row in rows) {
        var minL = double.infinity;
        var maxR = 0.0;
        for (final p in row) {
          if (p.left < minL) minL = p.left;
          if (p.right > maxR) maxR = p.right;
        }
        if (maxR - minL >= pageWidth * 0.45) continue;
        if (maxR < pageWidth * 0.50) {
          leftRows.add(row);
        } else if (minL > pageWidth * 0.50) {
          rightRows.add(row);
        }
      }
      if (leftRows.length >= 10 &&
          rightRows.length >= 10 &&
          leftRows.length + rightRows.length >= rows.length * 0.6) {
        return [
          ..._joinRows(leftRows),
          ..._joinRows(rightRows),
        ];
      }
    }
    return _joinRows(rows);
  }

  static List<List<LayoutPiece>> _clusterRows(List<LayoutPiece> pieces) {
    final sorted = List<LayoutPiece>.from(pieces)
      ..sort((a, b) => a.top.compareTo(b.top));
    final rows = <List<LayoutPiece>>[];
    var rowTop = sorted.first.top;
    var tolerance = 3.0;
    for (final p in sorted) {
      if (rows.isEmpty || p.top - rowTop > tolerance) {
        rows.add(<LayoutPiece>[p]);
        rowTop = p.top;
        tolerance = math.max(2.5, p.fontSize * 0.28);
      } else {
        rows.last.add(p);
      }
    }
    return rows;
  }

  static List<String> _joinRows(List<List<LayoutPiece>> rows) {
    final out = <String>[];
    for (final row in rows) {
      final ordered = List<LayoutPiece>.from(row)
        ..sort((a, b) => a.left.compareTo(b.left));
      final line = _joinRow(ordered);
      if (line.isNotEmpty) out.add(line);
    }
    return out;
  }

  static String _joinRow(List<LayoutPiece> row) {
    final buf = StringBuffer();
    var prevRight = 0.0;
    var prevFontSize = 10.0;
    var prevLastRune = 0;
    var hasPrev = false;
    for (final p in row) {
      final text = p.text;
      if (text.trim().isEmpty) continue;
      if (hasPrev) {
        final first = text.runes.first;
        if (!buf.toString().endsWith(' ') &&
            !text.startsWith(' ') &&
            _isAsciiWordChar(prevLastRune) &&
            _isAsciiWordChar(first) &&
            p.left - prevRight > prevFontSize * 0.15) {
          buf.write(' ');
        }
      }
      buf.write(text);
      prevRight = p.right;
      prevFontSize = p.fontSize > 0 ? p.fontSize : 10.0;
      prevLastRune = text.runes.last;
      hasPrev = true;
    }
    return buf.toString().trim();
  }
}
