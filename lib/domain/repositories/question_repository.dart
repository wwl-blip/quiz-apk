import '../entities/question.dart';

abstract class QuestionRepository {
  Future<void> insertMany(List<Question> questions);
  Future<void> upsert(Question question);
  Future<Question?> getById(String id);
  Future<List<Question>> listByDocument(
    String documentId, {
    bool onlyNeedsAttention = false,
    int limit = 200,
    int offset = 0,
  });
  Future<int> countByDocument(String documentId, {bool onlyNeedsAttention = false});
  Future<void> delete(String id);
  Future<void> deleteByDocument(String documentId);
}
