import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_app/domain/entities/document.dart';
import 'package:quiz_app/domain/entities/question.dart';
import 'package:quiz_app/infrastructure/parsers/canonical_document.dart';
import 'package:quiz_app/infrastructure/parsers/question_splitter.dart';

CanonicalDocument docOf(List<String> lines) => CanonicalDocument(
      fileName: 'sample.pdf',
      format: SourceFormat.pdfText,
      lines: [
        for (var i = 0; i < lines.length; i++) SourceLine(lines[i], 1, ''),
      ],
      pageCount: 1,
    );

void main() {
  test('切分单选、多选与分析题，并以速查表回填', () {
    final doc = docOf([
      '2027考研政治冲刺8套卷（一）答案及解析',
      '答案速查',
      '|1|B|2|AC|',
      '一、单项选择题',
      '1. 下列选项正确的是',
      'A. 甲',
      'B. 乙',
      'C. 丙',
      'D. 丁',
      '答案 A',
      '解析：速查表为B，此处用于验证冲突检测',
      '2. 下列问题中，正确的有',
      'A. 甲',
      'B. 乙',
      'C. 丙',
      'D. 丁',
      '答案 AC',
      '解析：多选解析',
      '三、材料分析题',
      '34. 参考答案 (1) 第一要点 (2) 第二要点',
    ]);
    final qs = QuestionSplitter.split(doc, docId: 'd1');
    expect(qs.length, 3);
    expect(qs[0].qNo, 1);
    expect(qs[0].answer, 'B');
    expect(qs[0].reviewStatus, ReviewStatus.conflict);
    expect(qs[0].conflictNote, contains('速查表'));
    expect(qs[0].type, QuestionType.single);
    expect(qs[1].answer, 'AC');
    expect(qs[1].type, QuestionType.multiple);
    expect(qs[2].qNo, 34);
    expect(qs[2].type, QuestionType.essay);
    expect(qs[2].explanation, contains('第一要点'));
  });

  test('识别 LaTeX 公式并标记 hasFormula', () {
    final doc = docOf([
      '1. 计算 \$\$x = \\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}\$\$ 的值',
      'A. \$1\$',
      'B. \$2\$',
      '答案 A',
    ]);
    final qs = QuestionSplitter.split(doc, docId: 'd2');
    expect(qs.length, 1);
    expect(qs.first.hasFormula, true);
  });

  test('重复题号顺延并标记待校对', () {
    final doc = docOf([
      '34. 参考答案 (1) 分析题一',
      '35. 参考答案 (1) 分析题二',
      '36. 参考答案 (1) 分析题三',
      '37. 参考答案 (1) 分析题四',
      '36. 参考答案 (1) 东京审判',
    ]);
    final qs = QuestionSplitter.split(doc, docId: 'd3');
    expect(qs.length, 5);
    expect(qs.last.qNo, 38);
    expect(qs.last.reviewStatus, ReviewStatus.needsReview);
    expect(qs.last.explanation, contains('东京审判'));
  });

  test('按卷标题切分多套卷文档', () {
    final doc = docOf([
      '# 2027考研政治冲刺8套卷（一）答案及解析',
      '|1|A|',
      '1. 第一卷第一题',
      '答案 A',
      '# 2027考研政治冲刺8套卷（二）答案及解析',
      '|1|D|',
      '1. 第二卷第一题',
      '答案 D',
    ]);
    final slices = QuestionSplitter.splitByVolume(doc.lines);
    expect(slices.length, 2);
    final qs = QuestionSplitter.split(doc, docId: 'd4');
    expect(qs.length, 2);
    expect(qs[0].answer, 'A');
    expect(qs[1].answer, 'D');
    expect(qs[0].id, isNot(qs[1].id));
  });

  test('兼容常见通用题库排版', () {
    final doc = docOf([
      '1) 判断：该说法正确',
      'A. 正确',
      'B. 错误',
      '正确答案：A',
      '第2题 下列选项正确的是 A. 甲 B. 乙 C. 丙 D. 丁 答案：B',
      '3. 五选项题示例',
      '（A）甲',
      '（B）乙',
      '（C）丙',
      '（D）丁',
      '（E）戊',
      '【参考答案】ACE',
      '4、填空题：____ 是根本',
      '答案：生产力',
    ]);
    final qs = QuestionSplitter.split(doc, docId: 'd5');
    expect(qs.length, 4);
    expect(qs[0].answer, 'A');
    expect(qs[1].answer, 'B');
    expect(qs[1].options.length, 4);
    expect(qs[2].answer, 'ACE');
    expect(qs[2].options.length, 5);
    expect(qs[3].type, QuestionType.blank);
    expect(qs[3].answer, '生产力');
  });

  test('兼容区间式答案速查表', () {
    final doc = docOf([
      '答案速查',
      '1-5 ABCDA',
      '1. 第一题',
      '答案 A',
    ]);
    final qs = QuestionSplitter.split(doc, docId: 'd6');
    expect(qs.length, 1);
    expect(qs.first.answer, 'A');
    expect(qs.first.reviewStatus, ReviewStatus.ready);
  });

  test('超长单行内嵌多个题号时自动拆行', () {
    final long = '2027考研政治冲刺背诵手册 ' +
        List.generate(
          20,
          (i) =>
              '${i + 1}. 第${i + 1}题 内容 ${'X' * 20}',
        ).join(' ');
    final qs = QuestionSplitter.split(docOf([long]), docId: 'd7');
    expect(qs.length, 20);
    expect(qs.first.qNo, 1);
    expect(qs.last.qNo, 20);
  });

  test('长解析中的小数与零散数字不被误拆为新题', () {
    final longExp = '解析：关于旋光性与变旋性的说明，比旋值从低于30℃的乙醇中结晶可获得 a 型，熔点146℃。'
        '在不同条件下比旋达到恒定值 +18.7°,称之为β -型，熔点148～155℃。' +
        List.filled(6, '任何不对称碳原子均可能产生手性，详见教材相关章节。').join();
    final qs = QuestionSplitter.split(
      docOf(['1. 第一题', '正确答案：B', longExp]),
      docId: 'd8',
    );
    expect(qs.length, 1);
    expect(qs.first.answer, 'B');
    expect(qs.first.explanation, contains('18.7'));
  });

  test('4 位题号与含英文缩写的文字答案', () {
    final qs = QuestionSplitter.split(
      docOf(['1001. 名词解释 DNA', '正确答案：DNA 是遗传物质']),
      docId: 'd9',
    );
    expect(qs.length, 1);
    expect(qs.first.qNo, 1001);
    expect(qs.first.answer, contains('DNA'));
  });

  test('填空题多空文字答案完整保留，不被截成第一句', () {
    final qs = QuestionSplitter.split(
      docOf([
        '1．糖原和支链淀粉结构上非常相似，构件分子均是______。',
        '【答案】D-葡萄糖； a-1.4- 糖苷键； a-1.6- 糖苷键',
      ]),
      docId: 'd11',
    );
    expect(qs.length, 1);
    expect(qs.first.type, QuestionType.blank);
    expect(qs.first.answer, contains('a-1.6- 糖苷键'));
  });

  test('答案以「表」开头不被误当速查表提示', () {
    final qs = QuestionSplitter.split(
      docOf([
        '1．叶的表皮由______组织与______组织构成。',
        '【答案】表皮；机械',
      ]),
      docId: 'd12',
    );
    expect(qs.length, 1);
    expect(qs.first.answer, '表皮；机械');
    expect(qs.first.stem, isNot(contains('【答案】')));
  });

  test('含下一题内容的答案行不被行内选项拆开', () {
    final qs = QuestionSplitter.split(
      docOf([
        '1. 遗传密码中三个终止密码子是( )。',
        'A. UAA、UUA、UGA',
        'B. UGA、UAG、UAC',
        'C. UAG、UAA、AUG',
        'D. UAA、UAG、UGA',
        '正确答案：D 遗传密码的简并性是指( )。 A. 密码子之间无标点间隔 B. 一个氨基酸可以有一个以上的密码子编码',
        '2. 下一题',
        '答案：B',
      ]),
      docId: 'd13',
    );
    expect(qs.length, 2);
    expect(qs[0].answer, 'D');
    expect(qs[0].stem, isNot(contains('简并性')));
    expect(qs[0].options.length, 4);
  });

  test('E.coli 不被误判为选项 E，5.8S 不被误判为题号', () {
    final qs = QuestionSplitter.split(
      docOf([
        '7．T4 DNA 连接酶和E.coli 连接酶都能催化平末端和黏性末端的连接。（  ）',
        '【答案】错',
        '【解析】E.coli 连接酶只能催化黏性末端的连接。',
        '5.8S 和26～28SrRNA 基因组成一个转录单位，由RNA 聚合酶Ⅰ转录。',
      ]),
      docId: 'd14',
    );
    expect(qs.length, 1);
    expect(qs.first.type, QuestionType.judge);
    expect(qs.first.options, isEmpty);
    expect(qs.first.answer, '错误');
    expect(qs.first.stem, contains('E.coli'));
  });

  test('卷标题行不混入分析题解析', () {
    final qs = QuestionSplitter.split(
      docOf([
        '# 肖八 第1卷 共38题',
        '1. 结合材料回答问题：',
        '解析：材料分析要点',
        '# 肖八 第2卷 共38题',
        '2. 下一卷题目',
        '答案：A',
      ]),
      docId: 'd15',
    );
    expect(qs.length, 2);
    expect(qs.first.explanation, isNot(contains('共38题')));
  });

  test('源文档缺题号的新题按顺序切分并标记待校对', () {
    final qs = QuestionSplitter.split(
      docOf([
        '1．第一题题干',
        '【答案】A',
        '【解析】第一题解析。',
        'RNA有哪三种：______、______、______。[云南大学2007研]',
        '【答案】rRNA；mRNA；tRNA',
      ]),
      docId: 'd16',
    );
    expect(qs.length, 2);
    expect(qs[1].stem, contains('RNA有哪三种'));
    expect(qs[1].answer, 'rRNA；mRNA；tRNA');
    expect(qs[1].conflictNote, contains('缺题号'));
  });

  test('章节题库每章从 1 重新编号时按卷独立编号', () {
    final qs = QuestionSplitter.split(
      docOf([
        '第1章 绪论',
        '一、选择题',
        '1．第一题',
        'A．甲',
        'B．乙',
        '【答案】A',
        '2．第二题',
        '【答案】B',
        '第2章 染色体与DNA',
        '一、选择题',
        '1．第三章第一题',
        '【答案】C',
        '2．第三章第二题',
        '【答案】D',
      ]),
      docId: 'd10',
    );
    expect(qs.length, 4);
    expect(qs.map((q) => q.qNo).toList(), [1, 2, 1, 2]);
    expect(qs.every((q) => q.conflictNote == null), isTrue);
    expect(qs.map((q) => q.answer).toList(), ['A', 'B', 'C', 'D']);
    expect(qs.map((q) => q.id).toSet().length, 4);
  });
}
