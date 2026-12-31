import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_app/application/mistake_service.dart';
import 'package:quiz_app/application/quiz_service.dart';
import 'package:quiz_app/application/recite_service.dart';
import 'package:quiz_app/domain/entities/question.dart';
import 'package:quiz_app/domain/entities/study.dart';
import 'package:quiz_app/domain/repositories/question_repository.dart';
import 'package:quiz_app/domain/repositories/study_repository.dart';
import 'package:quiz_app/domain/services/answer_checker.dart';

class _FakeQuestionRepo implements QuestionRepository {
  final Map<String, Question> items = {};

  @override
  Future<void> insertMany(List<Question> questions) async {
    for (final q in questions) items[q.id] = q;
  }

  @override
  Future<void> upsert(Question question) async => items[question.id] = question;

  @override
  Future<Question?> getById(String id) async => items[id];

  @override
  Future<List<Question>> listByDocument(
    String documentId, {
    bool onlyNeedsAttention = false,
    int limit = 200,
    int offset = 0,
  }) async {
    final list = items.values
        .where((q) => q.documentId == documentId)
        .where((q) => !onlyNeedsAttention || q.needsAttention)
        .toList()
      ..sort((a, b) => a.sourcePage.compareTo(b.sourcePage) == 0
          ? a.qNo.compareTo(b.qNo)
          : a.sourcePage.compareTo(b.sourcePage));
    return list.skip(offset).take(limit).toList();
  }

  @override
  Future<int> countByDocument(String documentId,
          {bool onlyNeedsAttention = false}) async =>
      (await listByDocument(documentId, onlyNeedsAttention: onlyNeedsAttention))
          .length;

  @override
  Future<void> delete(String id) async => items.remove(id);

  @override
  Future<void> deleteByDocument(String documentId) async =>
      items.removeWhere((_, q) => q.documentId == documentId);
}

class _FakeStudyRepo implements StudyRepository {
  final List<Attempt> attempts = [];
  final Map<String, Mistake> mistakes = {};
  final Map<String, ReciteProgress> progress = {};
  final Map<String, ReciteMark> marks = {};

  @override
  Future<void> insertAttempt(Attempt attempt) async => attempts.add(attempt);

  @override
  Future<List<Attempt>> listAttempts({
    String? questionId,
    String? sessionId,
    int limit = 500,
  }) async =>
      attempts
          .where((a) => questionId == null || a.questionId == questionId)
          .where((a) => sessionId == null || a.sessionId == sessionId)
          .toList();

  @override
  Future<List<Attempt>> listAttemptsByDocument(String documentId,
          {int limit = 100000}) async =>
      attempts;

  @override
  Future<Mistake?> getMistake(String questionId) async => mistakes[questionId];

  @override
  Future<void> upsertMistake(Mistake mistake) async =>
      mistakes[mistake.questionId] = mistake;

  @override
  Future<List<Mistake>> listMistakes({String? documentId, bool activeOnly = true}) async =>
      mistakes.values.where((m) => !activeOnly || m.isActive).toList();

  @override
  Future<void> deleteMistake(String questionId) async =>
      mistakes.remove(questionId);

  @override
  Future<ReciteProgress?> getReciteProgress(String documentId) async =>
      progress[documentId];

  @override
  Future<void> upsertReciteProgress(ReciteProgress p) async =>
      progress[p.documentId] = p;

  @override
  Future<ReciteMark> getReciteMark(String questionId) async =>
      marks[questionId] ?? ReciteMark.none;

  @override
  Future<void> setReciteMark(String questionId, ReciteMark mark) async =>
      marks[questionId] = mark;

  @override
  Future<Map<String, ReciteMark>> listReciteMarks(String documentId) async =>
      Map<String, ReciteMark>.from(marks);
}

Question _q(
  String id, {
  int no = 1,
  QuestionType type = QuestionType.single,
  String answer = 'A',
  String section = '',
  String stem = '题干',
  bool needsReview = false,
  int page = 1,
  List<QuestionOption> options = const [],
}) {
  final now = DateTime(2026, 12, 31);
  return Question(
    id: id,
    documentId: 'doc1',
    sourcePage: page,
    section: section,
    qNo: no,
    type: type,
    stem: stem,
    options: options.isEmpty
        ? const [
            QuestionOption('A', '选项A'),
            QuestionOption('B', '选项B'),
            QuestionOption('C', '选项C'),
            QuestionOption('D', '选项D'),
          ]
        : options,
    answer: answer,
    explanation: '',
    reviewStatus: needsReview ? ReviewStatus.needsReview : ReviewStatus.ready,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('AnswerChecker 客观题标准化比对', () {
    test('单选：全角、空格与大小写归一', () {
      final q = _q('q1', answer: 'A');
      expect(AnswerChecker.evaluate(q, 'ａ').isCorrect, isTrue);
      expect(AnswerChecker.evaluate(q, ' A ').isCorrect, isTrue);
      expect(AnswerChecker.evaluate(q, 'B').isCorrect, isFalse);
    });

    test('多选：集合相等，忽略顺序与分隔符', () {
      final q = _q('q2', type: QuestionType.multiple, answer: 'ABC');
      expect(AnswerChecker.evaluate(q, 'C、B、A').isCorrect, isTrue);
      expect(AnswerChecker.evaluate(q, 'AB').isCorrect, isFalse);
      expect(AnswerChecker.evaluate(q, 'ABCD').isCorrect, isFalse);
    });

    test('判断：中文与英文同义词归一', () {
      final q = _q('q3', type: QuestionType.judge, answer: '正确');
      expect(AnswerChecker.evaluate(q, '对').isCorrect, isTrue);
      expect(AnswerChecker.evaluate(q, 'T').isCorrect, isTrue);
      expect(AnswerChecker.evaluate(q, '错误').isCorrect, isFalse);
    });

    test('填空：去空白与全半角，支持多空', () {
      final q = _q('q4', type: QuestionType.blank, answer: 'DNA|RNA');
      expect(AnswerChecker.evaluate(q, 'ｄｎａ；ＲＮＡ').isCorrect, isTrue);
      expect(AnswerChecker.evaluate(q, 'RNA|DNA').isCorrect, isFalse);
    });

    test('分析题返回 null，需人工自评', () {
      final q = _q('q5', type: QuestionType.essay, answer: '要点一');
      expect(AnswerChecker.evaluate(q, '要点一').isCorrect, isNull);
      expect(AnswerChecker.evaluate(q, '').gradable, isFalse);
    });
  });

  group('Mistake 错题状态机', () {
    test('答错累计次数，连续答对 3 次自动移出', () {
      final now = DateTime(2026, 12, 31);
      var m = Mistake(questionId: 'q1', wrongCount: 0, lastWrongAt: now);
      m = m.recordWrong(now);
      expect(m.wrongCount, 1);
      expect(m.correctStreak, 0);
      expect(m.isActive, isTrue);

      m = m.recordCorrect().recordCorrect();
      expect(m.isActive, isTrue);
      expect(m.correctStreak, 2);

      m = m.recordCorrect();
      expect(m.correctStreak, 3);
      expect(m.isActive, isFalse);

      m = m.recordWrong(now);
      expect(m.wrongCount, 2);
      expect(m.correctStreak, 0);
      expect(m.isActive, isTrue);
    });
  });

  group('QuizService 组卷与判分', () {
    test('按模式、章节、题型与题量筛选', () async {
      final qr = _FakeQuestionRepo();
      final sr = _FakeStudyRepo();
      await qr.insertMany([
        _q('a', no: 1, section: '第1章'),
        _q('b', no: 2, section: '第1章', type: QuestionType.multiple, answer: 'AB'),
        _q('c', no: 3, section: '第2章', needsReview: true),
      ]);
      sr.mistakes['a'] = Mistake(
          questionId: 'a', wrongCount: 1, lastWrongAt: DateTime(2026, 12, 31));
      final service = QuizService(qr, sr);

      final mistakeQuiz = await service.buildQuiz(
          const QuizFilter(documentId: 'doc1', mode: QuizMode.mistakes));
      expect(mistakeQuiz.map((q) => q.id), ['a']);

      final reviewQuiz = await service.buildQuiz(
          const QuizFilter(documentId: 'doc1', mode: QuizMode.needsReview));
      expect(reviewQuiz.map((q) => q.id), ['c']);

      final bySection = await service.buildQuiz(const QuizFilter(
          documentId: 'doc1', section: '第1章', types: [QuestionType.multiple]));
      expect(bySection.map((q) => q.id), ['b']);

      final limited = await service.buildQuiz(
          const QuizFilter(documentId: 'doc1', limit: 2));
      expect(limited.length, 2);

      final r1 = await service.buildQuiz(const QuizFilter(
          documentId: 'doc1', mode: QuizMode.random, seed: 42));
      final r2 = await service.buildQuiz(const QuizFilter(
          documentId: 'doc1', mode: QuizMode.random, seed: 42));
      expect(r1.map((q) => q.id), r2.map((q) => q.id));
    });

    test('提交客观题答案写流水并联动错题本', () async {
      final qr = _FakeQuestionRepo();
      final sr = _FakeStudyRepo();
      final q = _q('q1', answer: 'A');
      await qr.upsert(q);
      final service = QuizService(qr, sr);

      final wrong = await service.submitAnswer(
        question: q,
        userAnswer: 'B',
        sessionId: 's1',
        mode: QuizMode.sequence,
      );
      expect(wrong.isCorrect, isFalse);
      expect(wrong.mistakeActive, isTrue);
      expect(sr.attempts.length, 1);
      expect(sr.mistakes['q1']!.wrongCount, 1);

      for (var i = 0; i < 3; i++) {
        await service.submitAnswer(
          question: q,
          userAnswer: 'A',
          sessionId: 's1',
          mode: QuizMode.mistakes,
        );
      }
      expect(sr.attempts.length, 4);
      expect(sr.mistakes['q1']!.isActive, isFalse);
    });

    test('主观题自评「需复习」写入错题本', () async {
      final qr = _FakeQuestionRepo();
      final sr = _FakeStudyRepo();
      final q = _q('essay1', type: QuestionType.essay, answer: '要点');
      await qr.upsert(q);
      final service = QuizService(qr, sr);

      final res = await service.submitAnswer(
        question: q,
        userAnswer: '我的回答',
        sessionId: 's2',
        mode: QuizMode.sequence,
        selfRating: false,
      );
      expect(res.gradable, isFalse);
      expect(res.isCorrect, isFalse);
      expect(sr.mistakes['essay1']!.isActive, isTrue);
    });
  });

  group('ReciteService 断点与 MistakeService', () {
    test('按题目 id 恢复断点，id 失效时回退到 position 或 0', () {
      final qs = [_q('q1', no: 1), _q('q2', no: 2), _q('q3', no: 3)];
      final now = DateTime(2026, 12, 31);
      expect(
        ReciteService.restorePosition(
            qs, ReciteProgress(documentId: 'doc1', lastQuestionId: 'q2',
                lastPosition: 1, updatedAt: now)),
        1,
      );
      expect(
        ReciteService.restorePosition(
            qs, ReciteProgress(documentId: 'doc1', lastQuestionId: 'deleted',
                lastPosition: 2, updatedAt: now)),
        2,
      );
      expect(
        ReciteService.restorePosition(
            qs, ReciteProgress(documentId: 'doc1', lastQuestionId: 'deleted',
                lastPosition: 99, updatedAt: now)),
        0,
      );
      expect(ReciteService.restorePosition(qs, null), 0);
    });

    test('错题服务列出活跃错题并支持移出与重新激活', () async {
      final qr = _FakeQuestionRepo();
      final sr = _FakeStudyRepo();
      await qr.upsert(_q('q1'));
      final now = DateTime(2026, 12, 31);
      sr.mistakes['q1'] = Mistake(
          questionId: 'q1', wrongCount: 2, lastWrongAt: now, isActive: true);
      final service = MistakeService(qr, sr);

      expect((await service.listActive()).length, 1);
      expect(await service.activeCount(), 1);
      await service.remove('q1');
      expect(await service.activeCount(), 0);
      await service.reactivate('q1');
      expect(await service.activeCount(), 1);
      expect(sr.mistakes['q1']!.correctStreak, 0);
    });
  });
}
