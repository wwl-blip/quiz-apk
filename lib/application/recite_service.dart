import '../domain/entities/question.dart';
import '../domain/entities/study.dart';
import '../domain/repositories/question_repository.dart';
import '../domain/repositories/study_repository.dart';

/// 顺序背诵服务：稳定游标、断点续读、已背/需复习标记。
class ReciteService {
  final QuestionRepository questionRepo;
  final StudyRepository studyRepo;

  ReciteService(this.questionRepo, this.studyRepo);

  /// 按 (source_page, q_no, created_at) 稳定排序，与导入顺序一致。
  Future<List<Question>> orderedQuestions(String documentId) =>
      questionRepo.listByDocument(documentId, limit: 5000);

  Future<ReciteProgress?> loadProgress(String documentId) =>
      studyRepo.getReciteProgress(documentId);

  Future<void> saveProgress(
    String documentId, {
    required String? lastQuestionId,
    required int position,
  }) async {
    await studyRepo.upsertReciteProgress(ReciteProgress(
      documentId: documentId,
      lastQuestionId: lastQuestionId,
      lastPosition: position,
      updatedAt: DateTime.now(),
    ));
  }

  /// 根据断点计算恢复位置；题目被删改后回退到 0，不会越界。
  static int restorePosition(List<Question> questions, ReciteProgress? progress) {
    if (progress == null || questions.isEmpty) return 0;
    final byId = progress.lastQuestionId;
    if (byId != null && byId.isNotEmpty) {
      final idx = questions.indexWhere((q) => q.id == byId);
      if (idx >= 0) return idx;
    }
    final pos = progress.lastPosition;
    return pos >= 0 && pos < questions.length ? pos : 0;
  }

  Future<ReciteMark> getMark(String questionId) =>
      studyRepo.getReciteMark(questionId);

  Future<void> setMark(String questionId, ReciteMark mark) =>
      studyRepo.setReciteMark(questionId, mark);

  Future<Map<String, ReciteMark>> loadMarks(String documentId) =>
      studyRepo.listReciteMarks(documentId);

  /// 背诵统计：已背 / 需复习 / 未标记。
  Future<ReciteStats> statsForDocument(String documentId) async {
    final questions = await orderedQuestions(documentId);
    final marks = await loadMarks(documentId);
    var memorized = 0;
    var review = 0;
    for (final q in questions) {
      switch (marks[q.id]) {
        case ReciteMark.memorized:
          memorized++;
        case ReciteMark.review:
          review++;
        default:
          break;
      }
    }
    return ReciteStats(
      total: questions.length,
      memorized: memorized,
      review: review,
    );
  }
}

class ReciteStats {
  final int total;
  final int memorized;
  final int review;

  const ReciteStats({
    required this.total,
    required this.memorized,
    required this.review,
  });

  double get memorizedRatio => total == 0 ? 0 : memorized / total;
}
