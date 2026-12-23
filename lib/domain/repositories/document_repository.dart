import '../entities/document.dart';
import '../entities/parse_report.dart';

abstract class DocumentRepository {
  Future<void> upsert(ImportedDocument doc);
  Future<ImportedDocument?> getById(String id);
  Future<List<ImportedDocument>> listAll();
  Future<void> delete(String id);
  Future<void> updateParseResult(String id, ParseReport report, DocumentStatus status);
}
