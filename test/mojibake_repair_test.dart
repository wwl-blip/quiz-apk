import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_app/infrastructure/parsers/docx_extractor.dart';
import 'package:quiz_app/infrastructure/parsers/mojibake_repair.dart';
import 'package:quiz_app/infrastructure/parsers/text_extractor.dart';

void main() {
  test('修复 UTF-8 按 Latin-1 解码的中文乱码与全角题号', () {
    const original = '1．葡萄糖从血液进入红细胞的转运为。[南开大学2016研]';
    final garbled = String.fromCharCodes(utf8.encode(original));
    expect(garbled, isNot(contains('葡萄糖')));
    expect(MojibakeRepair.fix(garbled), original);
  });

  test('修复 Windows-1252 区间乱码', () {
    const original = '3-磷酸甘油醛在糖酵解中生成';
    const table = <int, int>{
      0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E,
      0x85: 0x2026, 0x86: 0x2020, 0x87: 0x2021, 0x88: 0x02C6,
      0x89: 0x2030, 0x8A: 0x0160, 0x8B: 0x2039, 0x8C: 0x0152,
      0x8E: 0x017D, 0x91: 0x2018, 0x92: 0x2019, 0x93: 0x201C,
      0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014,
      0x98: 0x02DC, 0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A,
      0x9C: 0x0153, 0x9E: 0x017E, 0x9F: 0x0178,
    };
    final win1252 = String.fromCharCodes(utf8.encode(original)).replaceAllMapped(
      RegExp(r'[\x80-\x9F]'),
      (m) => String.fromCharCode(table[m.group(0)!.codeUnitAt(0)] ?? m.group(0)!.codeUnitAt(0)),
    );
    expect(MojibakeRepair.fix(win1252), original);
  });

  test('不误伤含度数、乘号或合法拉丁字符的正常文本', () {
    const normal = '比旋达到恒定值 +18.7°，ATP × 2，pH 7.4，café';
    expect(MojibakeRepair.fix(normal), normal);
    expect(MojibakeRepair.looksGarbled(normal), isFalse);
  });

  test('normalize 自动修复乱码', () {
    const original = '正确答案：A。解析：磷酸化反应';
    final garbled = String.fromCharCodes(utf8.encode(original));
    expect(TextUtils.normalize(garbled), original);
  });

  test('DOCX OOXML 字节按 UTF-8 / UTF-16 正确解码', () {
    const xml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document><w:t>1．普通生物化学考研真题</w:t></w:document>';
    expect(DocxExtractor.decodeXmlBytes(utf8.encode(xml)), contains('普通生物化学'));
    final utf16Bytes = <int>[0xFF, 0xFE];
    for (final u in xml.codeUnits) {
      utf16Bytes.add(u & 0xFF);
      utf16Bytes.add(u >> 8);
    }
    expect(DocxExtractor.decodeXmlBytes(utf16Bytes), contains('普通生物化学'));
  });

  test('DOCX 抽取保留 UTF-8 中文并还原 Word 自动编号', () async {
    const ns = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
    final docXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="$ns"><w:body>
<w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr></w:pPr><w:r><w:t>葡萄糖转运</w:t></w:r></w:p>
<w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr></w:pPr><w:r><w:t>磷酸化反应</w:t></w:r></w:p>
</w:body></w:document>''';
    final numXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:numbering xmlns:w="$ns">
<w:abstractNum w:abstractNumId="1"><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="decimal"/><w:lvlText w:val="%1．"/></w:lvl></w:abstractNum>
<w:num w:numId="1"><w:abstractNumId w:val="1"/></w:num>
</w:numbering>''';
    final docBytes = utf8.encode(docXml);
    final numBytes = utf8.encode(numXml);
    final archive = Archive()
      ..addFile(ArchiveFile('word/document.xml', docBytes.length, docBytes))
      ..addFile(ArchiveFile('word/numbering.xml', numBytes.length, numBytes));
    final tmp = File('${Directory.systemTemp.path}/docx_encoding_test.docx');
    await tmp.writeAsBytes(ZipEncoder().encode(archive)!);
    try {
      final canonical = await DocxExtractor().extract(tmp.path, 'sample.docx');
      expect(canonical.lines.map((l) => l.text).toList(),
          ['1． 葡萄糖转运', '2． 磷酸化反应']);
    } finally {
      if (await tmp.exists()) await tmp.delete();
    }
  });
}
