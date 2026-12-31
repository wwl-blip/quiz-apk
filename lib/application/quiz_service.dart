import 'dart:math';

import '../domain/entities/question.dart';
import '../domain/entities/study.dart';
import '../domain/repositories/question_repository.dart';
import '../domain/repositories/study_repository.dart';
import '../domain/services/answer_checker.dart';

/// 单题提交结果。
class QuizAnswerResult {
  final bool isCorrect;
  final String userAnswer;
  final String correctAnswer;
  final bool gradable;
  final bool mistakeActive;

  const QuizAnswerResult({
    required this.isCorrect,
    required this.userAnswer,
    required this.correctAnswer,
    required this.gradable,
    required this.mistakeActive,
  });
}

/// 文档学习统计。
class QuizStats {
  final int questionCount;
  final int attemptCount;
  final int correctCount;
  final int activeMistakeCount;

  double get accuracy => attemptCount == 0 ? 0 : correctCount / attemptCount;

  const QuizStats({
    required this.questionCount,
    required this.attemptCount,
    required this.correctCount,
    required this.activeMistakeCount,
  });
}

/// 组卷、判分与错题联动服务（纯 Dart 依赖仓储接口，便于单测）。
class QuizService {
  final QuestionRepository questionRepo;
  final StudyRepository studyRepo;

  QuizService(this.questionRepo, this.studyRepo);

  /// 按筛选条件组卷；结果顺序稳定（随机模式使用 [QuizFilter.seed] 可复现）。
  Future<List<Question>> buildQuiz(QuizFilter filter) async {
    final sourceId = filter.documentId;
    if (sourceId == null || sourceId.isEmpty) return const [];

    var questions = await questionRepo.listByDocument(sourceId, limit: 5000);

    if (filter.mode == QuizMode.mistakes) {
      final mistakes = await studyRepo.listMistakes(
        documentId: sourceId,
        activeOnly: true,
      );
      final ids = mistakes.map((m) => m.questionId).toSet();
      questions = questions.where((q) => ids.contains(q.id)).toList();
    } else if (filter.mode == QuizMode.needsReview) {
      questions = questions.where((q) => q.needsAttention).toList();
    }

    if (filter.section != null && filter.section!.isNotEmpty) {
      questions = questions.where((q) => q.section == filter.section).toList();
    }
    if (filter.types.isNotEmpty) {
      questions = questions.where((q) => filter.types.contains(q.type)).toList();
    }

    if (filter.mode == QuizMode.random) {
      questions = List<Question>.from(questions)
        ..shuffle(Random(filter.seed ?? DateTime.now().microsecondsSinceEpoch));
    }

    final limit = filter.limit > 0 ? filter.limit : questions.length;
    if (questions.length <= limit) return questions;
    return questions.sublist(0, limit);
  }

  /// 提交一题作答：写 attempts，按结果 upsert mistakes。
  ///
  /// 主观题（[AnswerEvaluation.gradable] == false）必须用 [selfRating] 自评：
  /// true = 掌握，false = 需复习（记入错题本）。
  Future<QuizAnswerResult> submitAnswer({
    required Question question,
    required String userAnswer,
    required String sessionId,
    required QuizMode mode,
    bool? selfRating,
    int durationMs = 0,
  }) async {
    final evaluation = AnswerChecker.evaluate(question, userAnswer);
    final bool isCorrect;
    if (evaluation.gradable) {
      isCorrect = evaluation.isCorrect!;
    } else {
      if (selfRating == null) {
        return QuizAnswerResult(
          isCorrect: false,
          userAnswer: evaluation.userAnswer,
          correctAnswer: evaluation.correctAnswer,
          gradable: false,
          mistakeActive: (await studyRepo.getMistake(question.id))?.isActive ?? false,
        );
      }
      isCorrect = selfRating;
    }

    final now = DateTime.now();
    await studyRepo.insertAttempt(Attempt(
      id: '${sessionId}_${question.id}_${now.microsecondsSinceEpoch}',
      questionId: question.id,
      sessionId: sessionId,
      mode: mode,
      userAnswer: evaluation.userAnswer,
      isCorrect: isCorrect,
      durationMs: durationMs,
      answeredAt: now,
    ));

    Mistake? mistake = await studyRepo.getMistake(question.id);
    if (isCorrect) {
      if (mistake != null) {
        mistake = mistake.recordCorrect();
        await studyRepo.upsertMistake(mistake);
      }
    } else {
      mistake = (mistake ??
              Mistake(
                questionId: question.id,
                wrongCount: 0,
                lastWrongAt: now,
              ))
          .recordWrong(now);
      await studyRepo.upsertMistake(mistake);
    }

    return QuizAnswerResult(
      isCorrect: isCorrect,
      userAnswer: evaluation.userAnswer,
      correctAnswer: evaluation.correctAnswer,
      gradable: evaluation.gradable,
      mistakeActive: mistake?.isActive ?? false,
    );
  }

  /// 文档维度统计（用于首页/刷题配置页展示）。
  Future<QuizStats> statsForDocument(String documentId) async {
    final questions = await questionRepo.listByDocument(documentId, limit: 5000);
    final attempts = await studyRepo.listAttemptsByDocument(documentId);
    final mistakes = await studyRepo.listMistakes(
      documentId: documentId,
      activeOnly: true,
    );
    return QuizStats(
      questionCount: questions.length,
      attemptCount: attempts.length,
      correctCount: attempts.where((a) => a.isCorrect).length,
      activeMistakeCount: mistakes.length,
    );
  }
}
