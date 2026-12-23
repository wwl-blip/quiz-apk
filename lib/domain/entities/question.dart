import 'dart:convert';

/// 题型与校对状态。
enum QuestionType {
  single,
  multiple,
  judge,
  blank,
  essay,
  unknown;

  String get label => switch (this) {
        QuestionType.single => '单选题',
        QuestionType.multiple => '多选题',
        QuestionType.judge => '判断题',
        QuestionType.blank => '填空题',
        QuestionType.essay => '分析/简答题',
        QuestionType.unknown => '未识别',
      };

  static QuestionType fromString(String v) => QuestionType.values.firstWhere(
        (e) => e.name == v,
        orElse: () => QuestionType.unknown,
      );
}

enum ReviewStatus {
  ready,
  needsReview,
  conflict,
  edited;

  String get label => switch (this) {
        ReviewStatus.ready => '已就绪',
        ReviewStatus.needsReview => '待校对',
        ReviewStatus.conflict => '答案冲突',
        ReviewStatus.edited => '已人工修订',
      };

  static ReviewStatus fromString(String v) => ReviewStatus.values.firstWhere(
        (e) => e.name == v,
        orElse: () => ReviewStatus.needsReview,
      );
}

class QuestionOption {
  final String key;
  final String text;

  const QuestionOption(this.key, this.text);

  Map<String, String> toMap() => {'key': key, 'text': text};

  factory QuestionOption.fromMap(Map<String, Object?> m) =>
      QuestionOption(m['key'] as String? ?? '', m['text'] as String? ?? '');
}

/// 结构化题目（Phase 1 核心领域对象）。
class Question {
  final String id;
  final String documentId;
  final int sourcePage;
  final String section;
  final int qNo;
  final QuestionType type;
  final String stem;
  final List<QuestionOption> options;
  final String answer;
  final String explanation;
  final bool hasFormula;
  /// 解析置信度 0.0 ~ 1.0
  final double confidence;
  final ReviewStatus reviewStatus;
  final String? conflictNote;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Question({
    required this.id,
    required this.documentId,
    required this.sourcePage,
    required this.section,
    required this.qNo,
    required this.type,
    required this.stem,
    required this.options,
    required this.answer,
    required this.explanation,
    this.hasFormula = false,
    this.confidence = 1.0,
    this.reviewStatus = ReviewStatus.ready,
    this.conflictNote,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get needsAttention =>
      reviewStatus == ReviewStatus.needsReview ||
      reviewStatus == ReviewStatus.conflict;

  Question copyWith({
    int? sourcePage,
    String? section,
    int? qNo,
    QuestionType? type,
    String? stem,
    List<QuestionOption>? options,
    String? answer,
    String? explanation,
    bool? hasFormula,
    double? confidence,
    ReviewStatus? reviewStatus,
    String? conflictNote,
  }) =>
      Question(
        id: id,
        documentId: documentId,
        sourcePage: sourcePage ?? this.sourcePage,
        section: section ?? this.section,
        qNo: qNo ?? this.qNo,
        type: type ?? this.type,
        stem: stem ?? this.stem,
        options: options ?? this.options,
        answer: answer ?? this.answer,
        explanation: explanation ?? this.explanation,
        hasFormula: hasFormula ?? this.hasFormula,
        confidence: confidence ?? this.confidence,
        reviewStatus: reviewStatus ?? this.reviewStatus,
        conflictNote: conflictNote ?? this.conflictNote,
        createdAt: createdAt,
        updatedAt: DateTime.now(),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'document_id': documentId,
        'source_page': sourcePage,
        'section': section,
        'q_no': qNo,
        'type': type.name,
        'stem': stem,
        'options_json': jsonEncode(options.map((o) => o.toMap()).toList()),
        'answer': answer,
        'explanation': explanation,
        'has_formula': hasFormula ? 1 : 0,
        'confidence': confidence,
        'review_status': reviewStatus.name,
        'conflict_note': conflictNote,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory Question.fromMap(Map<String, Object?> m) {
    final rawOptions = m['options_json'];
    List<QuestionOption> opts = [];
    if (rawOptions is String && rawOptions.isNotEmpty) {
      final decoded = jsonDecode(rawOptions);
      if (decoded is List) {
        opts = decoded
            .whereType<Map>()
            .map((e) => QuestionOption.fromMap(e.cast<String, Object?>()))
            .toList();
      }
    }
    return Question(
      id: m['id'] as String,
      documentId: m['document_id'] as String,
      sourcePage: (m['source_page'] as num?)?.toInt() ?? 0,
      section: m['section'] as String? ?? '',
      qNo: (m['q_no'] as num?)?.toInt() ?? 0,
      type: QuestionType.fromString(m['type'] as String? ?? ''),
      stem: m['stem'] as String? ?? '',
      options: opts,
      answer: m['answer'] as String? ?? '',
      explanation: m['explanation'] as String? ?? '',
      hasFormula: (m['has_formula'] as num?)?.toInt() == 1,
      confidence: (m['confidence'] as num?)?.toDouble() ?? 1.0,
      reviewStatus: ReviewStatus.fromString(m['review_status'] as String? ?? ''),
      conflictNote: m['conflict_note'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (m['created_at'] as num?)?.toInt() ?? 0,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (m['updated_at'] as num?)?.toInt() ?? 0,
      ),
    );
  }

}
