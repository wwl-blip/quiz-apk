import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/backup_service.dart';
import '../application/import_service.dart';
import '../domain/entities/document.dart';
import '../domain/entities/question.dart';
import '../domain/repositories/document_repository.dart';
import '../domain/repositories/question_repository.dart';
import '../infrastructure/database/app_database.dart';
import '../infrastructure/repositories/sqlite_repositories.dart';

final databaseProvider = FutureProvider<AppDatabase>(
  (ref) => AppDatabase.getInstance(),
);

final docRepoProvider = FutureProvider<DocumentRepository>((ref) async =>
    SqliteDocumentRepository(await ref.watch(databaseProvider.future)));

final qRepoProvider = FutureProvider<QuestionRepository>((ref) async =>
    SqliteQuestionRepository(await ref.watch(databaseProvider.future)));

final importServiceProvider = FutureProvider<ImportService>((ref) async =>
    ImportService(
      docRepo: await ref.watch(docRepoProvider.future),
      qRepo: await ref.watch(qRepoProvider.future),
    ));

final backupServiceProvider = FutureProvider<BackupService>((ref) async =>
    BackupService(await ref.watch(databaseProvider.future)));

final documentsProvider = FutureProvider<List<ImportedDocument>>((ref) async =>
    (await ref.watch(docRepoProvider.future)).listAll());

final selectedDocumentProvider = StateProvider<String?>((ref) => null);
final onlyNeedsAttentionProvider = StateProvider<bool>((ref) => false);

final questionsProvider =
    FutureProvider.family<List<Question>, String>((ref, docId) async =>
        (await ref.watch(qRepoProvider.future)).listByDocument(docId, limit: 5000));
