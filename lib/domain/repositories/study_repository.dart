import '../entities/study.dart';

/// Phase 2 学习数据仓储接口（作答流水、错题状态、背诵断点与标记）。
abstract class StudyRepository {
  Future<void> insertAttempt(Attempt attempt);
  Future<List<Attempt>> listAttempts({
    String? questionId,
    String? sessionId,
    int limit = 500,
  });
  Future<List<Attempt>> listAttemptsByDocument(
    String documentId, {
    int limit = 100000,
  });

  Future<Mistake?> getMistake(String questionId);
  Future<void> upsertMistake(Mistake mistake);
  Future<List<Mistake>> listMistakes({
    String? documentId,
    bool activeOnly = true,
  });
  Future<void> deleteMistake(String questionId);

  Future<ReciteProgress?> getReciteProgress(String documentId);
  Future<void> upsertReciteProgress(ReciteProgress progress);

  Future<ReciteMark> getReciteMark(String questionId);
  Future<void> setReciteMark(String questionId, ReciteMark mark);
  Future<Map<String, ReciteMark>> listReciteMarks(String documentId);
}
