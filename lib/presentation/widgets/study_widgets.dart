import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../domain/entities/document.dart';
import '../../domain/entities/question.dart';
import '../app.dart';

/// 刷题 / 背诵 / 错题页共用的文档选择器。
class DocumentSelector extends StatelessWidget {
  final List<ImportedDocument> documents;
  final String? selectedId;
  final ValueChanged<String?> onChanged;

  const DocumentSelector({
    super.key,
    required this.documents,
    required this.selectedId,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (documents.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('还没有题库，请先到「导入」页添加文档。'),
      );
    }
    final usable = documents.where((d) => d.questionCount > 0).toList();
    if (usable.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('题库尚未解析出题目，请先在题库页校对或重新导入。'),
      );
    }
    final current = usable.any((d) => d.id == selectedId)
        ? selectedId
        : usable.first.id;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: DropdownButtonFormField<String>(
        initialValue: current,
        decoration: const InputDecoration(
          labelText: '选择题库',
          border: OutlineInputBorder(),
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        ),
        items: [
          for (final d in usable)
            DropdownMenuItem(
              value: d.id,
              child: Text(
                '${d.fileName}（${d.questionCount} 题）',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: onChanged,
      ),
    );
  }
}

/// 题目元信息行：题号 / 题型 / 章节 / 页码 / 待校对标记。
class QuestionMetaRow extends StatelessWidget {
  final Question question;

  const QuestionMetaRow(this.question, {super.key});

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[
      Text('第 ${question.qNo} 题',
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
      Text(question.type.label,
          style: const TextStyle(fontSize: 12, color: AppTheme.muted)),
      if (question.section.isNotEmpty)
        Text(question.section,
            style: const TextStyle(fontSize: 12, color: AppTheme.muted)),
      if (question.sourcePage > 0)
        Text('P${question.sourcePage}',
            style: const TextStyle(fontSize: 12, color: AppTheme.muted)),
      if (question.needsAttention)
        StatusChip(question.reviewStatus.label, AppTheme.primary),
    ];
    return Wrap(spacing: 8, runSpacing: 4, children: items);
  }
}
