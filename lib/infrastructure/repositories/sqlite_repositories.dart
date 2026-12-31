import 'package:sqflite/sqflite.dart';

import '../../domain/entities/document.dart';
import '../../domain/entities/parse_report.dart';
import '../../domain/entities/question.dart';
import '../../domain/repositories/document_repository.dart';
import '../../domain/repositories/question_repository.dart';
import '../database/app_database.dart';

class SqliteDocumentRepository implements DocumentRepository {
  final AppDatabase db;

  SqliteDocumentRepository(this.db);

  Future<Database> get _d => db.database;

  @override
  Future<void> upsert(ImportedDocument doc) async {
    await (await _d).insert('documents', doc.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<ImportedDocument?> getById(String id) async {
    final rows = await (await _d).query('documents', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return ImportedDocument.fromMap(rows.first);
  }

  @override
  Future<List<ImportedDocument>> listAll() async {
    final rows = await (await _d).query('documents', orderBy: 'imported_at DESC');
    return rows.map(ImportedDocument.fromMap).toList();
  }

  @override
  Future<void> delete(String id) async {
    final d = await _d;
    await d.transaction((txn) async {
      final qRows = await txn.query('questions',
          columns: ['id'], where: 'document_id = ?', whereArgs: [id]);
      final qIds = qRows.map((r) => r['id'] as String).toList();
      if (qIds.isNotEmpty) {
        final placeholders = List.filled(qIds.length, '?').join(',');
        await txn.delete('attempts',
            where: 'question_id IN ($placeholders)', whereArgs: qIds);
        await txn.delete('mistakes',
            where: 'question_id IN ($placeholders)', whereArgs: qIds);
        await txn.delete('recite_marks',
            where: 'question_id IN ($placeholders)', whereArgs: qIds);
      }
      await txn.delete('recite_progress',
          where: 'document_id = ?', whereArgs: [id]);
      await txn.delete('questions', where: 'document_id = ?', whereArgs: [id]);
      await txn.delete('documents', where: 'id = ?', whereArgs: [id]);
    });
  }

  @override
  Future<void> updateParseResult(
    String id,
    ParseReport report,
    DocumentStatus status,
  ) async {
    await (await _d).update(
      'documents',
      {
        'format': report.format.name,
        'status': status.name,
        'question_count': report.totalQuestions,
        'needs_review_count': report.needsReviewCount,
        'parse_report_json': report.toJson(),
        'error_message': null,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}

class SqliteQuestionRepository implements QuestionRepository {
  final AppDatabase db;

  SqliteQuestionRepository(this.db);

  Future<Database> get _d => db.database;

  @override
  Future<void> insertMany(List<Question> questions) async {
    if (questions.isEmpty) return;
    final d = await _d;
    await d.transaction((txn) async {
      final batch = txn.batch();
      for (final q in questions) {
        batch.insert('questions', q.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }

  @override
  Future<void> upsert(Question question) async {
    await (await _d).insert('questions', question.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<Question?> getById(String id) async {
    final rows = await (await _d).query('questions', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return Question.fromMap(rows.first);
  }

  @override
  Future<List<Question>> listByDocument(
    String documentId, {
    bool onlyNeedsAttention = false,
    int limit = 200,
    int offset = 0,
  }) async {
    String where = 'document_id = ?';
    final args = <Object?>[documentId];
    if (onlyNeedsAttention) {
      where += " AND review_status IN ('needsReview', 'conflict')";
    }
    final rows = await (await _d).query(
      'questions',
      where: where,
      whereArgs: args,
      orderBy: 'source_page ASC, q_no ASC, created_at ASC',
      limit: limit,
      offset: offset,
    );
    return rows.map(Question.fromMap).toList();
  }

  @override
  Future<int> countByDocument(String documentId,
      {bool onlyNeedsAttention = false}) async {
    String where = 'document_id = ?';
    final args = <Object?>[documentId];
    if (onlyNeedsAttention) {
      where += " AND review_status IN ('needsReview', 'conflict')";
    }
    final rows = await (await _d).rawQuery(
      'SELECT COUNT(*) AS c FROM questions WHERE $where',
      args,
    );
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<void> delete(String id) async {
    await (await _d).delete('questions', where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<void> deleteByDocument(String documentId) async {
    await (await _d).delete('questions',
        where: 'document_id = ?', whereArgs: [documentId]);
  }
}
