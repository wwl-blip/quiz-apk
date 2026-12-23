import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_app/infrastructure/parsers/answer_table_matcher.dart';
import 'package:quiz_app/infrastructure/parsers/canonical_document.dart';

SourceLine l(String s, [int page = 1]) => SourceLine(s, page, '');

void main() {
  test('解析行式交替速查表', () {
    final res = AnswerTableMatcher.extract([
      l('2027考研政治冲刺8套卷（一）答案及解析'),
      l('答案速查'),
      l('|1|B|2|D|3|A|4|ABC|'),
      l('|5|AC|6|D|7|B|8|ABD|'),
      l('一、单项选择题'),
    ]);
    expect(res.answers.length, 8);
    expect(res.answers[1], 'B');
    expect(res.answers[4], 'ABC');
    expect(res.answers[8], 'ABD');
  });

  test('解析列式速查表（徐涛格式）', () {
    final res = AnswerTableMatcher.extract([
      l('思想政治理论模拟试题（一）'),
      l('参考答案'),
      l('|题号|1|2|3|4|5|'),
      l('|---|'),
      l('|答案|B|D|A|AC|ABC|'),
      l('一、单项选择题'),
    ]);
    expect(res.answers.length, 5);
    expect(res.answers[3], 'A');
    expect(res.answers[5], 'ABC');
  });

  test('解析紧凑答案行 1.A 2.D', () {
    final res = AnswerTableMatcher.extract([
      l('答案速查：1.A 2.D 3.B 4.ABC'),
    ]);
    expect(res.answers[1], 'A');
    expect(res.answers[2], 'D');
    expect(res.answers[4], 'ABC');
  });

  test('不把逐题解析误判为速查表', () {
    final res = AnswerTableMatcher.extract([
      l('1. 答案 B'),
      l('本题考查矛盾的特殊性…'),
      l('2. 答案 D'),
    ]);
    expect(res.foundTable, false);
  });
}
