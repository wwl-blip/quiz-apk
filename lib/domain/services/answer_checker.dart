import '../entities/question.dart';

/// 客观题答案标准化比对结果。
class AnswerEvaluation {
  /// null 表示主观题需用户自评，不能直接机器判分。
  final bool? isCorrect;
  final String userAnswer;
  final String correctAnswer;

  const AnswerEvaluation({
    required this.isCorrect,
    required this.userAnswer,
    required this.correctAnswer,
  });

  bool get gradable => isCorrect != null;
}

/// 客观题答案标准化比对（纯 Dart，便于单元测试）。
///
/// 支持：
/// - 单选 / 判断：全半角、大小写、常见同义判断词归一
/// - 多选：集合相等，忽略分隔符与顺序
/// - 填空：去空白与全半角，支持多空按 `|` / `;` / `；` 分隔
/// - 分析 / 简答题：返回 [AnswerEvaluation.isCorrect] == null，交由用户自评
class AnswerChecker {
  /// 全角字符归一到半角（含全角字母、数字与常见标点）。
  static String toHalfWidth(String s) {
    final buf = StringBuffer();
    for (final r in s.runes) {
      if (r >= 0xFF01 && r <= 0xFF5E) {
        buf.writeCharCode(r - 0xFEE0);
      } else if (r == 0x3000) {
        buf.write(' ');
      } else {
        buf.writeCharCode(r);
      }
    }
    return buf.toString();
  }

  /// 清理答案中的「答案：」等前缀与尾随句号。
  static String extractAnswer(String raw) {
    var s = toHalfWidth(raw).trim();
    s = s.replaceFirst(RegExp(r'^(?:参考)?答案\s*[:：]?\s*'), '');
    s = s.replaceFirst(RegExp(r'^【答案】\s*'), '');
    return s.trim();
  }

  /// 判断题同义词归一。
  static String? normalizeJudgment(String s) {
    final t = toHalfWidth(s).trim().toLowerCase();
    if (const ['对', '正确', '是', '√', 't', 'true', 'y', 'yes', 'a'].contains(t)) {
      return 'true';
    }
    if (const ['错', '错误', '否', '×', 'x', 'f', 'false', 'n', 'no', 'b'].contains(t)) {
      return 'false';
    }
    return null;
  }

  /// 多选字母集合解析。
  static Set<String> letterSet(String s) {
    final t = toHalfWidth(s).toUpperCase();
    return Set<String>.from(RegExp(r'[A-H]').allMatches(t).map((m) => m.group(0)!));
  }

  /// 填空/文本答案标准化：去空白、统一标点、小写化。
  static String normalizeText(String s) {
    var t = toHalfWidth(s).toLowerCase();
    t = t.replaceAll(
        RegExp(r'[\s\u3000,，.。、;；:：!！?？()\[\]{}（）【】《》\-—_]'), '');
    t = t.replaceAll('"', '').replaceAll("'", '');
    return t;
  }

  static List<String> splitBlanks(String s) => toHalfWidth(s)
      .split(RegExp(r'[|｜;；]'))
      .map(normalizeText)
      .where((e) => e.isNotEmpty)
      .toList();

  static AnswerEvaluation evaluate(Question question, String userAnswer) {
    final correct = extractAnswer(question.answer);
    final user = extractAnswer(userAnswer);
    if (correct.isEmpty) {
      return AnswerEvaluation(isCorrect: null, userAnswer: user, correctAnswer: '');
    }

    switch (question.type) {
      case QuestionType.multiple:
        final a = letterSet(user);
        final b = letterSet(correct);
        return AnswerEvaluation(
          isCorrect: a.isNotEmpty && a.length == b.length && a.containsAll(b),
          userAnswer: user,
          correctAnswer: correct,
        );

      case QuestionType.judge:
        final u = normalizeJudgment(user);
        final c = normalizeJudgment(correct);
        return AnswerEvaluation(
          isCorrect: u != null && c != null && u == c,
          userAnswer: user,
          correctAnswer: correct,
        );

      case QuestionType.blank:
        final uParts = splitBlanks(user);
        final cParts = splitBlanks(correct);
        return AnswerEvaluation(
          isCorrect: uParts.isNotEmpty &&
              uParts.length == cParts.length &&
              _listEquals(uParts, cParts),
          userAnswer: user,
          correctAnswer: correct,
        );

      case QuestionType.single:
        // 仅当题目自身为 A/B 二选一（常见于判断题以单选形式出现）时启用判断词归一
        if (question.options.length <= 2) {
          final u = normalizeJudgment(user);
          final c = normalizeJudgment(correct);
          if (u != null && c != null && u == c) {
            return AnswerEvaluation(
              isCorrect: true,
              userAnswer: user,
              correctAnswer: correct,
            );
          }
        }
        final uLetter = letterSet(user);
        final cLetter = letterSet(correct);
        return AnswerEvaluation(
          isCorrect: uLetter.isNotEmpty &&
              cLetter.isNotEmpty &&
              uLetter.length == 1 &&
              cLetter.length == 1 &&
              uLetter.containsAll(cLetter),
          userAnswer: user,
          correctAnswer: correct,
        );

      case QuestionType.essay:
      case QuestionType.unknown:
        return AnswerEvaluation(isCorrect: null, userAnswer: user, correctAnswer: correct);
    }
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
