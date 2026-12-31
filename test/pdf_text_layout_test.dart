import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_app/infrastructure/parsers/pdf_text_layout.dart';

void main() {
  group('PdfTextLayout 坐标重排', () {
    test('按字体分组的内容流可恢复阅读顺序，不串题', () {
      // 模拟 Word 导出 PDF：同一行先画 Times New Roman 的数字/字母，再画宋体中文
      final pieces = <LayoutPiece>[
        LayoutPiece(top: 92.7, left: 63.8, right: 70.0, fontSize: 10, text: '1'),
        LayoutPiece(top: 93.1, left: 69.1, right: 240.0, fontSize: 10, text: '．双链断裂的修复主要采用'),
        LayoutPiece(top: 92.7, left: 347.7, right: 355.0, fontSize: 10, text: '['),
        LayoutPiece(top: 93.1, left: 351.5, right: 400.0, fontSize: 10, text: '扬州大学'),
        LayoutPiece(top: 92.7, left: 396.5, right: 420.0, fontSize: 10, text: '2018'),
        LayoutPiece(top: 93.1, left: 417.5, right: 430.0, fontSize: 10, text: ' 研'),
        LayoutPiece(top: 92.7, left: 431.0, right: 436.0, fontSize: 10, text: ']'),
        LayoutPiece(top: 108.5, left: 63.8, right: 70.0, fontSize: 10, text: 'A'),
        LayoutPiece(top: 108.8, left: 70.6, right: 150.0, fontSize: 10, text: '．同源重组修复'),
        LayoutPiece(top: 171.1, left: 63.8, right: 100.0, fontSize: 10, text: '【答案】'),
        LayoutPiece(top: 170.8, left: 105.9, right: 112.0, fontSize: 10, text: 'A'),
      ];
      final lines = PdfTextLayout.rebuildLines(pieces, pageWidth: 595.5);
      expect(lines.length, 3);
      expect(lines[0], '1．双链断裂的修复主要采用[扬州大学2018 研]');
      expect(lines[1], 'A．同源重组修复');
      expect(lines[2], '【答案】A');
    });

    test('行内英文数字间距保留，中文间不插入多余空格', () {
      final pieces = <LayoutPiece>[
        LayoutPiece(top: 10, left: 10, right: 28, fontSize: 10, text: 'DNA'),
        LayoutPiece(top: 10, left: 32, right: 60, fontSize: 10, text: 'double'),
        LayoutPiece(top: 10, left: 64, right: 110, fontSize: 10, text: '双螺旋结构'),
      ];
      final lines = PdfTextLayout.rebuildLines(pieces);
      expect(lines.single, 'DNA double 双螺旋结构');
    });

    test('双栏版面先左栏后右栏', () {
      final pieces = <LayoutPiece>[];
      for (var i = 0; i < 10; i++) {
        final y = 40.0 + i * 20;
        pieces.add(LayoutPiece(top: y, left: 40, right: 260, fontSize: 10, text: 'L$i'));
        pieces.add(LayoutPiece(top: y, left: 320, right: 540, fontSize: 10, text: 'R$i'));
      }
      final lines = PdfTextLayout.rebuildLines(pieces, pageWidth: 595.5);
      expect(lines.length, 20);
      expect(lines.sublist(0, 10).join(','), List.generate(10, (i) => 'L$i').join(','));
      expect(lines.sublist(10, 20).join(','), List.generate(10, (i) => 'R$i').join(','));
    });

    test('空输入返回空列表', () {
      expect(PdfTextLayout.rebuildLines(const <LayoutPiece>[]), isEmpty);
    });
  });
}
