import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_app/infrastructure/parsers/html_extractor.dart';
import 'package:quiz_app/infrastructure/parsers/question_splitter.dart';

void main() {
  test('HTML 中 br 与嵌套块换行后可正常切题', () async {
    final dir = await Directory.systemTemp.createTemp('quiz_html_');
    final f = File('${dir.path}/sample.html');
    await f.writeAsString(
      '<html><body><div>2027考研政治冲刺背诵手册<br>'
      '1. 第一题题干 A. 甲 B. 乙 C. 丙 D. 丁 答案 A<br>'
      '<p>2. 第二题题干 A. 甲 B. 乙 C. 丙 D. 丁 答案 B</p>'
      '</div></body></html>',
    );
    addTearDown(() => dir.delete(recursive: true));
    final doc = await HtmlExtractor().extract(f.path, 'sample.html');
    expect(doc.lines.length, greaterThanOrEqualTo(3));
    final qs = QuestionSplitter.split(doc, docId: 'h1');
    expect(qs.length, 2);
    expect(qs[0].qNo, 1);
    expect(qs[0].answer, 'A');
    expect(qs[1].qNo, 2);
    expect(qs[1].answer, 'B');
  });
}
