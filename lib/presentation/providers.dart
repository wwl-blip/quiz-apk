import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/backup_service.dart';
import '../application/import_service.dart';
import '../application/mistake_service.dart';
import '../application/quiz_service.dart';
import '../application/recite_service.dart';
import '../domain/entities/document.dart';
import '../domain/entities/question.dart';
import '../domain/repositories/document_repository.dart';
import '../domain/repositories/question_repository.dart';
import '../domain/repositories/study_repository.dart';
import '../infrastructure/database/app_database.dart';
import '../infrastructure/repositories/sqlite_repositories.dart';
import '../infrastructure/repositories/sqlite_study_repository.dart';

final databaseProvider = FutureProvider<AppDatabase>(
  (ref) => AppDatabase.getInstance(),
);

final docRepoProvider = FutureProvider<DocumentRepository>((ref) async =>
    SqliteDocumentRepository(await ref.watch(databaseProvider.future)));

final qRepoProvider = FutureProvider<QuestionRepository>((ref) async =>
    SqliteQuestionRepository(await ref.watch(databaseProvider.future)));

final studyRepoProvider = FutureProvider<StudyRepository>((ref) async =>
    SqliteStudyRepository(await ref.watch(databaseProvider.future)));

final importServiceProvider = FutureProvider<ImportService>((ref) async =>
    ImportService(
      docRepo: await ref.watch(docRepoProvider.future),
      qRepo: await ref.watch(qRepoProvider.future),
    ));

final backupServiceProvider = FutureProvider<BackupService>((ref) async =>
    BackupService(await ref.watch(databaseProvider.future)));

final quizServiceProvider = FutureProvider<QuizService>((ref) async =>
    QuizService(
      await ref.watch(qRepoProvider.future),
      await ref.watch(studyRepoProvider.future),
    ));

final reciteServiceProvider = FutureProvider<ReciteService>((ref) async =>
    ReciteService(
      await ref.watch(qRepoProvider.future),
      await ref.watch(studyRepoProvider.future),
    ));

final mistakeServiceProvider = FutureProvider<MistakeService>((ref) async =>
    MistakeService(
      await ref.watch(qRepoProvider.future),
      await ref.watch(studyRepoProvider.future),
    ));

final documentsProvider = FutureProvider<List<ImportedDocument>>((ref) async =>
    (await ref.watch(docRepoProvider.future)).listAll());

final selectedDocumentProvider = StateProvider<String?>((ref) => null);
final selectedStudyDocProvider = StateProvider<String?>((ref) => null);
final onlyNeedsAttentionProvider = StateProvider<bool>((ref) => false);

final questionsProvider =
    FutureProvider.family<List<Question>, String>((ref, docId) async =>
        (await ref.watch(qRepoProvider.future)).listByDocument(docId, limit: 5000));

final activeMistakesProvider = FutureProvider.family<List<MistakeEntry>, String?>(
  (ref, docId) async =>
      (await ref.watch(mistakeServiceProvider.future)).listActive(documentId: docId),
);
