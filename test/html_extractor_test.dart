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

  test('HTML 内嵌 JSON 数组题库可结构化恢复（含 4 位题号与英文文字答案）', () async {
    final dir = await Directory.systemTemp.createTemp('quiz_json_bank_');
    final f = File('${dir.path}/bank.html');
    await f.writeAsString(
      '<html><body><script>\n'
      'const DATA = ['
      '{"id":1,"part":"第一部分","chap":"第1章","type":"选择题","stem":"第一题题干",'
      '"opts":[{"k":"A","v":"甲"},{"k":"B","v":"乙"}],"ans":"B","ana":"解析内容"},'
      '{"id":1001,"part":"第一部分","chap":"第2章","type":"名词解释","stem":"解释 DNA",'
      '"opts":[],"ans":"DNA 是遗传物质","ana":""}'
      '];\n'
      'render();\n'
      '</script></body></html>',
    );
    addTearDown(() => dir.delete(recursive: true));
    final doc = await HtmlExtractor().extract(f.path, 'bank.html');
    expect(doc.warnings.any((w) => w.contains('内嵌 JSON 题库')), isTrue);
    final qs = QuestionSplitter.split(doc, docId: 'h2');
    expect(qs.length, 2);
    expect(qs[0].qNo, 1);
    expect(qs[0].answer, 'B');
    expect(qs[0].options.length, 2);
    expect(qs[0].explanation, contains('解析内容'));
    expect(qs[1].qNo, 1001);
    expect(qs[1].answer, contains('DNA'));
  });

  test('HTML 卡片式题库（details.qcard）可结构化恢复', () async {
    final dir = await Directory.systemTemp.createTemp('quiz_card_bank_');
    final f = File('${dir.path}/cards.html');
    await f.writeAsString(
      '<html><body><details class="juan-card"><summary>徐涛 第1卷</summary>'
      '<details class="qcard"><summary><span class="qno">1</span></summary>'
      '<div class="qbody"><div class="stem">题干内容</div>'
      '<div class="opts"><div class="opt"><span class="ol">A.</span> 甲</div>'
      '<div class="opt hit"><span class="ol">B.</span> 乙</div></div>'
      '<div class="ans-line">正确答案<b>B</b></div>'
      '<div class="analysis"><div class="ana-text">解析正文</div></div>'
      '</div></details></details></body></html>',
    );
    addTearDown(() => dir.delete(recursive: true));
    final doc = await HtmlExtractor().extract(f.path, 'cards.html');
    expect(doc.warnings.any((w) => w.contains('卡片式题库')), isTrue);
    final qs = QuestionSplitter.split(doc, docId: 'h3');
    expect(qs.length, 1);
    expect(qs.first.stem, contains('题干内容'));
    expect(qs.first.options.length, 2);
    expect(qs.first.answer, 'B');
    expect(qs.first.explanation, contains('解析正文'));
  });
}
