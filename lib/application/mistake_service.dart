import '../domain/entities/question.dart';
import '../domain/entities/study.dart';
import '../domain/repositories/question_repository.dart';
import '../domain/repositories/study_repository.dart';

/// 错题本服务：查询活跃错题、手动移出/重置。
class MistakeService {
  final QuestionRepository questionRepo;
  final StudyRepository studyRepo;

  MistakeService(this.questionRepo, this.studyRepo);

  Future<List<MistakeEntry>> listActive({String? documentId}) async {
    final mistakes = await studyRepo.listMistakes(
      documentId: documentId,
      activeOnly: true,
    );
    final entries = <MistakeEntry>[];
    for (final m in mistakes) {
      final q = await questionRepo.getById(m.questionId);
      if (q != null) entries.add(MistakeEntry(mistake: m, question: q));
    }
    return entries;
  }

  Future<int> activeCount({String? documentId}) async {
    final mistakes = await studyRepo.listMistakes(
      documentId: documentId,
      activeOnly: true,
    );
    return mistakes.length;
  }

  /// 手动移出错题本（删除错题记录，保留历史作答流水）。
  Future<void> remove(String questionId) =>
      studyRepo.deleteMistake(questionId);

  /// 重新加入错题本（清零连续答对次数）。
  Future<void> reactivate(String questionId) async {
    final existing = await studyRepo.getMistake(questionId);
    final now = DateTime.now();
    await studyRepo.upsertMistake(
      existing == null
          ? Mistake(
              questionId: questionId,
              wrongCount: 1,
              lastWrongAt: now,
            )
          : Mistake(
              questionId: questionId,
              wrongCount: existing.wrongCount,
              lastWrongAt: existing.lastWrongAt,
              correctStreak: 0,
              reasonTag: existing.reasonTag,
              isActive: true,
            ),
    );
  }
}

class MistakeEntry {
  final Mistake mistake;
  final Question question;

  const MistakeEntry({required this.mistake, required this.question});
}
