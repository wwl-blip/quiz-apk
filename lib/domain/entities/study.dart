import 'package:quiz_app/domain/entities/question.dart';

/// 刷题与背诵模式。
enum QuizMode {
  sequence,
  random,
  mistakes,
  needsReview;

  String get label => switch (this) {
        QuizMode.sequence => '顺序练习',
        QuizMode.random => '随机练习',
        QuizMode.mistakes => '错题重做',
        QuizMode.needsReview => '待校对练习',
      };
}

/// 组卷筛选条件（纯 Dart，便于单测）。
class QuizFilter {
  final String? documentId;
  final String? section;
  final List<QuestionType> types;
  final QuizMode mode;
  final int limit;
  final int? seed;

  const QuizFilter({
    this.documentId,
    this.section,
    this.types = const [],
    this.mode = QuizMode.sequence,
    this.limit = 50,
    this.seed,
  });

  QuizFilter copyWith({
    String? documentId,
    String? section,
    List<QuestionType>? types,
    QuizMode? mode,
    int? limit,
    int? seed,
  }) =>
      QuizFilter(
        documentId: documentId ?? this.documentId,
        section: section ?? this.section,
        types: types ?? this.types,
        mode: mode ?? this.mode,
        limit: limit ?? this.limit,
        seed: seed ?? this.seed,
      );
}

/// 一次作答流水。
class Attempt {
  final String id;
  final String questionId;
  final String sessionId;
  final QuizMode mode;
  final String userAnswer;
  final bool isCorrect;
  final int durationMs;
  final DateTime answeredAt;

  const Attempt({
    required this.id,
    required this.questionId,
    required this.sessionId,
    required this.mode,
    required this.userAnswer,
    required this.isCorrect,
    this.durationMs = 0,
    required this.answeredAt,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'question_id': questionId,
        'session_id': sessionId,
        'mode': mode.name,
        'user_answer': userAnswer,
        'is_correct': isCorrect ? 1 : 0,
        'duration_ms': durationMs,
        'answered_at': answeredAt.millisecondsSinceEpoch,
      };

  factory Attempt.fromMap(Map<String, Object?> m) => Attempt(
        id: m['id'] as String,
        questionId: m['question_id'] as String,
        sessionId: m['session_id'] as String,
        mode: QuizMode.values.firstWhere(
          (e) => e.name == m['mode'],
          orElse: () => QuizMode.sequence,
        ),
        userAnswer: m['user_answer'] as String? ?? '',
        isCorrect: (m['is_correct'] as num?)?.toInt() == 1,
        durationMs: (m['duration_ms'] as num?)?.toInt() ?? 0,
        answeredAt: DateTime.fromMillisecondsSinceEpoch(
          (m['answered_at'] as num?)?.toInt() ?? 0,
        ),
      );
}

/// 错题状态机。
class Mistake {
  final String questionId;
  final int wrongCount;
  final DateTime lastWrongAt;
  final int correctStreak;
  final String? reasonTag;
  final bool isActive;

  /// 连续答对达到该次数后自动移出错题本。
  static const int graduateStreak = 3;

  const Mistake({
    required this.questionId,
    required this.wrongCount,
    required this.lastWrongAt,
    this.correctStreak = 0,
    this.reasonTag,
    this.isActive = true,
  });

  /// 答错：累计错误次数 +1，连续答对清零，重新激活。
  Mistake recordWrong(DateTime now, {String? reasonTag}) => Mistake(
        questionId: questionId,
        wrongCount: wrongCount + 1,
        lastWrongAt: now,
        correctStreak: 0,
        reasonTag: reasonTag ?? this.reasonTag,
        isActive: true,
      );

  /// 答对：连续答对 +1，达到 [graduateStreak] 自动迁出。
  Mistake recordCorrect() {
    final streak = correctStreak + 1;
    return Mistake(
      questionId: questionId,
      wrongCount: wrongCount,
      lastWrongAt: lastWrongAt,
      correctStreak: streak,
      reasonTag: reasonTag,
      isActive: streak < graduateStreak,
    );
  }

  Map<String, Object?> toMap() => {
        'question_id': questionId,
        'wrong_count': wrongCount,
        'last_wrong_at': lastWrongAt.millisecondsSinceEpoch,
        'correct_streak': correctStreak,
        'reason_tag': reasonTag,
        'is_active': isActive ? 1 : 0,
      };

  factory Mistake.fromMap(Map<String, Object?> m) => Mistake(
        questionId: m['question_id'] as String,
        wrongCount: (m['wrong_count'] as num?)?.toInt() ?? 0,
        lastWrongAt: DateTime.fromMillisecondsSinceEpoch(
          (m['last_wrong_at'] as num?)?.toInt() ?? 0,
        ),
        correctStreak: (m['correct_streak'] as num?)?.toInt() ?? 0,
        reasonTag: m['reason_tag'] as String?,
        isActive: (m['is_active'] as num?)?.toInt() == 1,
      );
}

/// 顺序背诵断点（按文档持久化）。
class ReciteProgress {
  final String documentId;
  final String? lastQuestionId;
  final int lastPosition;
  final DateTime updatedAt;

  const ReciteProgress({
    required this.documentId,
    this.lastQuestionId,
    this.lastPosition = 0,
    required this.updatedAt,
  });

  Map<String, Object?> toMap() => {
        'document_id': documentId,
        'last_question_id': lastQuestionId,
        'last_position': lastPosition,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory ReciteProgress.fromMap(Map<String, Object?> m) => ReciteProgress(
        documentId: m['document_id'] as String,
        lastQuestionId: m['last_question_id'] as String?,
        lastPosition: (m['last_position'] as num?)?.toInt() ?? 0,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          (m['updated_at'] as num?)?.toInt() ?? 0,
        ),
      );
}

/// 顺序背诵的单题标记。
enum ReciteMark {
  none,
  memorized,
  review;

  String get label => switch (this) {
        ReciteMark.none => '未标记',
        ReciteMark.memorized => '已背',
        ReciteMark.review => '需复习',
      };
}

class ReciteMarkEntry {
  final String questionId;
  final ReciteMark mark;
  final DateTime updatedAt;

  const ReciteMarkEntry({
    required this.questionId,
    required this.mark,
    required this.updatedAt,
  });

  Map<String, Object?> toMap() => {
        'question_id': questionId,
        'mark': mark.name,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory ReciteMarkEntry.fromMap(Map<String, Object?> m) => ReciteMarkEntry(
        questionId: m['question_id'] as String,
        mark: ReciteMark.values.firstWhere(
          (e) => e.name == m['mark'],
          orElse: () => ReciteMark.none,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          (m['updated_at'] as num?)?.toInt() ?? 0,
        ),
      );
}
