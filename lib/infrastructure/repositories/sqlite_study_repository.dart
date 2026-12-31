import 'package:sqflite/sqflite.dart';

import '../../domain/entities/study.dart';
import '../../domain/repositories/study_repository.dart';
import '../database/app_database.dart';

class SqliteStudyRepository implements StudyRepository {
  final AppDatabase db;

  SqliteStudyRepository(this.db);

  Future<Database> get _d => db.database;

  @override
  Future<void> insertAttempt(Attempt attempt) async {
    await (await _d).insert('attempts', attempt.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<List<Attempt>> listAttempts({
    String? questionId,
    String? sessionId,
    int limit = 500,
  }) async {
    final clauses = <String>[];
    final args = <Object?>[];
    if (questionId != null) {
      clauses.add('question_id = ?');
      args.add(questionId);
    }
    if (sessionId != null) {
      clauses.add('session_id = ?');
      args.add(sessionId);
    }
    final where = clauses.isEmpty ? '' : ' WHERE ${clauses.join(' AND ')}';
    final rows = await (await _d).query(
      'attempts',
      where: where.isEmpty ? null : where,
      whereArgs: args,
      orderBy: 'answered_at DESC',
      limit: limit,
    );
    return rows.map(Attempt.fromMap).toList();
  }

  @override
  Future<List<Attempt>> listAttemptsByDocument(
    String documentId, {
    int limit = 100000,
  }) async {
    final rows = await (await _d).rawQuery(
      'SELECT a.* FROM attempts a '
      'INNER JOIN questions q ON q.id = a.question_id '
      'WHERE q.document_id = ? ORDER BY a.answered_at DESC LIMIT ?',
      [documentId, limit],
    );
    return rows.map(Attempt.fromMap).toList();
  }

  @override
  Future<Mistake?> getMistake(String questionId) async {
    final rows = await (await _d)
        .query('mistakes', where: 'question_id = ?', whereArgs: [questionId]);
    if (rows.isEmpty) return null;
    return Mistake.fromMap(rows.first);
  }

  @override
  Future<void> upsertMistake(Mistake mistake) async {
    await (await _d).insert('mistakes', mistake.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<List<Mistake>> listMistakes({
    String? documentId,
    bool activeOnly = true,
  }) async {
    final clauses = <String>[];
    final args = <Object?>[];
    if (activeOnly) clauses.add('m.is_active = 1');
    if (documentId != null) {
      clauses.add('q.document_id = ?');
      args.add(documentId);
    }
    final where = clauses.isEmpty ? '' : ' WHERE ${clauses.join(' AND ')}';
    final rows = await (await _d).rawQuery(
      'SELECT m.* FROM mistakes m '
      'INNER JOIN questions q ON q.id = m.question_id'
      '$where ORDER BY m.wrong_count DESC, m.last_wrong_at DESC',
      args,
    );
    return rows.map(Mistake.fromMap).toList();
  }

  @override
  Future<void> deleteMistake(String questionId) async {
    await (await _d)
        .delete('mistakes', where: 'question_id = ?', whereArgs: [questionId]);
  }

  @override
  Future<ReciteProgress?> getReciteProgress(String documentId) async {
    final rows = await (await _d).query('recite_progress',
        where: 'document_id = ?', whereArgs: [documentId]);
    if (rows.isEmpty) return null;
    return ReciteProgress.fromMap(rows.first);
  }

  @override
  Future<void> upsertReciteProgress(ReciteProgress progress) async {
    await (await _d).insert('recite_progress', progress.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<ReciteMark> getReciteMark(String questionId) async {
    final rows = await (await _d)
        .query('recite_marks', where: 'question_id = ?', whereArgs: [questionId]);
    if (rows.isEmpty) return ReciteMark.none;
    return ReciteMarkEntry.fromMap(rows.first).mark;
  }

  @override
  Future<void> setReciteMark(String questionId, ReciteMark mark) async {
    final d = await _d;
    if (mark == ReciteMark.none) {
      await d.delete('recite_marks',
          where: 'question_id = ?', whereArgs: [questionId]);
      return;
    }
    await d.insert(
      'recite_marks',
      ReciteMarkEntry(
        questionId: questionId,
        mark: mark,
        updatedAt: DateTime.now(),
      ).toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<Map<String, ReciteMark>> listReciteMarks(String documentId) async {
    final rows = await (await _d).rawQuery(
      'SELECT rm.* FROM recite_marks rm '
      'INNER JOIN questions q ON q.id = rm.question_id '
      'WHERE q.document_id = ?',
      [documentId],
    );
    return {
      for (final r in rows)
        r['question_id'] as String: ReciteMarkEntry.fromMap(r).mark,
    };
  }
}
