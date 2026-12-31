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

    // 双栏版面：大量视觉行内部存在超过页宽 12% 的水平空白间隙时，按最大间隙分栏。
    // 单栏中文 PDF 的词间/字体间空隙远小于该阈值，不会误判。
    if (pageWidth > 200 && rows.length >= 10) {
      final gapThreshold = pageWidth * 0.12;
      var gappedRows = 0;
      for (final row in rows) {
        if (_maxGap(row) > gapThreshold) gappedRows++;
      }
      if (gappedRows >= 10 && gappedRows >= rows.length * 0.5) {
        final leftRows = <List<LayoutPiece>>[];
        final rightRows = <List<LayoutPiece>>[];
        final mid = pageWidth / 2;
        for (final row in rows) {
          final ordered = _sortByLeft(row);
          final split = _splitIndex(ordered, gapThreshold);
          if (split > 0) {
            leftRows.add(ordered.sublist(0, split));
            rightRows.add(ordered.sublist(split));
          } else if (ordered.isNotEmpty &&
              (ordered.first.left + ordered.last.right) / 2 < mid) {
            leftRows.add(ordered);
          } else {
            rightRows.add(ordered);
          }
        }
        return [..._joinRows(leftRows), ..._joinRows(rightRows)];
      }
    }
    return _joinRows(rows);
  }

  static List<LayoutPiece> _sortByLeft(List<LayoutPiece> row) =>
      List<LayoutPiece>.from(row)..sort((a, b) => a.left.compareTo(b.left));

  static double _maxGap(List<LayoutPiece> row) {
    if (row.length < 2) return 0;
    final ordered = _sortByLeft(row);
    var maxGap = 0.0;
    for (var i = 1; i < ordered.length; i++) {
      final gap = ordered[i].left - ordered[i - 1].right;
      if (gap > maxGap) maxGap = gap;
    }
    return maxGap;
  }

  static int _splitIndex(List<LayoutPiece> ordered, double threshold) {
    var bestGap = 0.0;
    var bestIdx = -1;
    for (var i = 1; i < ordered.length; i++) {
      final gap = ordered[i].left - ordered[i - 1].right;
      if (gap > bestGap) {
        bestGap = gap;
        bestIdx = i;
      }
    }
    return bestGap > threshold ? bestIdx : -1;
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
      final line = _joinRow(_sortByLeft(row));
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
