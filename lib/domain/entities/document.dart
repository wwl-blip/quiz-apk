/// 导入文档及其解析状态。
enum SourceFormat {
  pdfText,
  pdfScanned,
  docx,
  html,
  text;

  String get label => switch (this) {
        SourceFormat.pdfText => '文本型 PDF',
        SourceFormat.pdfScanned => '扫描件 PDF (OCR)',
        SourceFormat.docx => 'Word 文档',
        SourceFormat.html => 'HTML 文档',
        SourceFormat.text => '纯文本题库',
      };

  static SourceFormat fromString(String v) => SourceFormat.values.firstWhere(
        (e) => e.name == v,
        orElse: () => SourceFormat.pdfText,
      );
}

enum DocumentStatus {
  importing,
  parsing,
  ready,
  needsReview,
  failed;

  static DocumentStatus fromString(String v) => DocumentStatus.values.firstWhere(
        (e) => e.name == v,
        orElse: () => DocumentStatus.failed,
      );
}

class ImportedDocument {
  final String id;
  final String fileName;
  final SourceFormat format;
  final int fileSize;
  final String rawPath;
  final DateTime importedAt;
  final DocumentStatus status;
  final int questionCount;
  final int needsReviewCount;
  final String? parseReportJson;
  final String? errorMessage;

  const ImportedDocument({
    required this.id,
    required this.fileName,
    required this.format,
    required this.fileSize,
    required this.rawPath,
    required this.importedAt,
    this.status = DocumentStatus.importing,
    this.questionCount = 0,
    this.needsReviewCount = 0,
    this.parseReportJson,
    this.errorMessage,
  });

  ImportedDocument copyWith({
    SourceFormat? format,
    DocumentStatus? status,
    int? questionCount,
    int? needsReviewCount,
    String? parseReportJson,
    String? errorMessage,
  }) =>
      ImportedDocument(
        id: id,
        fileName: fileName,
        format: format ?? this.format,
        fileSize: fileSize,
        rawPath: rawPath,
        importedAt: importedAt,
        status: status ?? this.status,
        questionCount: questionCount ?? this.questionCount,
        needsReviewCount: needsReviewCount ?? this.needsReviewCount,
        parseReportJson: parseReportJson ?? this.parseReportJson,
        errorMessage: errorMessage ?? this.errorMessage,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'file_name': fileName,
        'format': format.name,
        'file_size': fileSize,
        'raw_path': rawPath,
        'imported_at': importedAt.millisecondsSinceEpoch,
        'status': status.name,
        'question_count': questionCount,
        'needs_review_count': needsReviewCount,
        'parse_report_json': parseReportJson,
        'error_message': errorMessage,
      };

  factory ImportedDocument.fromMap(Map<String, Object?> m) => ImportedDocument(
        id: m['id'] as String,
        fileName: m['file_name'] as String,
        format: SourceFormat.fromString(m['format'] as String? ?? ''),
        fileSize: (m['file_size'] as num?)?.toInt() ?? 0,
        rawPath: m['raw_path'] as String? ?? '',
        importedAt: DateTime.fromMillisecondsSinceEpoch(
          (m['imported_at'] as num?)?.toInt() ?? 0,
        ),
        status: DocumentStatus.fromString(m['status'] as String? ?? ''),
        questionCount: (m['question_count'] as num?)?.toInt() ?? 0,
        needsReviewCount: (m['needs_review_count'] as num?)?.toInt() ?? 0,
        parseReportJson: m['parse_report_json'] as String?,
        errorMessage: m['error_message'] as String?,
      );
}
