import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../domain/entities/question.dart';
import '../app.dart';
import '../providers.dart';
import '../widgets/latex_text.dart';
import 'question_editor_sheet.dart';

/// 题库浏览与人工校对页（Phase 1 核心界面）。
class ReviewScreen extends ConsumerStatefulWidget {
  final String documentId;
  final VoidCallback onBack;

  const ReviewScreen({
    super.key,
    required this.documentId,
    required this.onBack,
  });

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  Future<void> _refresh() async => ref.invalidate(questionsProvider(widget.documentId));

  Future<void> _edit(Question q, Question? prev) async {
    final repo = await ref.read(qRepoProvider.future);
    final res = await QuestionEditorSheet.show(context, question: q, previous: prev);
    switch (res.action) {
      case EditorAction.saved:
        if (res.question != null) await repo.upsert(res.question!);
      case EditorAction.deleted:
        await repo.delete(q.id);
      case EditorAction.merged:
        if (prev != null) {
          await repo.upsert(prev.copyWith(
            stem: '${prev.stem}\n${q.stem}',
            explanation: '${prev.explanation}\n${q.explanation}',
            answer: prev.answer.isEmpty ? q.answer : prev.answer,
            reviewStatus: ReviewStatus.needsReview,
            conflictNote: '已合并第 ${q.qNo} 题，请核对',
          ));
          await repo.delete(q.id);
        }
      case EditorAction.split:
        final parts = q.stem.split('\n');
        final mid = parts.length > 1 ? parts.length ~/ 2 : 1;
        final first = parts.sublist(0, mid).join('\n');
        final second = parts.sublist(mid).join('\n');
        await repo.upsert(q.copyWith(stem: first, reviewStatus: ReviewStatus.needsReview));
        if (second.trim().isNotEmpty) {
          final now = DateTime.now();
          await repo.upsert(Question(
            id: '${q.id}_split_${now.microsecondsSinceEpoch}',
            documentId: q.documentId,
            sourcePage: q.sourcePage,
            section: q.section,
            qNo: q.qNo,
            type: q.type,
            stem: second.trim(),
            options: const [],
            answer: '',
            explanation: '',
            confidence: 0.5,
            reviewStatus: ReviewStatus.needsReview,
            conflictNote: '由第 ${q.qNo} 题拆分，请补充题号与答案',
            createdAt: now,
            updatedAt: now,
          ));
        }
      case EditorAction.cancelled:
        return;
    }
    await _refresh();
    ref.invalidate(documentsProvider);
  }

  Future<void> _addManual() async {
    final repo = await ref.read(qRepoProvider.future);
    final docs = await ref.read(docRepoProvider.future).then((r) => r.listAll());
    final now = DateTime.now();
    final q = Question(
      id: '${widget.documentId}_manual_${now.microsecondsSinceEpoch}',
      documentId: widget.documentId,
      sourcePage: 1,
      section: '手动新增',
      qNo: 99,
      type: QuestionType.single,
      stem: '【请填写题干】',
      options: const [
        QuestionOption('A', ''),
        QuestionOption('B', ''),
        QuestionOption('C', ''),
        QuestionOption('D', ''),
      ],
      answer: '',
      explanation: '',
      confidence: 1.0,
      reviewStatus: ReviewStatus.edited,
      createdAt: now,
      updatedAt: now,
    );
    await repo.upsert(q);
    await _edit(q, null);
    // docs 仅用于确保文档存在
    if (docs.isEmpty) return;
  }

  @override
  Widget build(BuildContext context) {
    final onlyReview = ref.watch(onlyNeedsAttentionProvider);
    final qsAsync = ref.watch(questionsProvider(widget.documentId));
    final docs = ref.watch(documentsProvider).value;
    var docName = '题库';
    if (docs != null) {
      for (final d in docs) {
        if (d.id == widget.documentId) {
          docName = d.fileName;
          break;
        }
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(docName, maxLines: 1, overflow: TextOverflow.ellipsis),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: widget.onBack,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_circle_outline),
            tooltip: '手动新增题目',
            onPressed: _addManual,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                FilterChip(
                  label: const Text('仅看待校对 / 冲突'),
                  selected: onlyReview,
                  onSelected: (_) => ref
                      .read(onlyNeedsAttentionProvider.notifier)
                      .state = !onlyReview,
                ),
                const Spacer(),
                TextButton(onPressed: _refresh, child: const Text('刷新')),
              ],
            ),
          ),
          Expanded(
            child: qsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('加载失败：$e')),
              data: (all) {
                final list = onlyReview
                    ? all.where((q) => q.needsAttention).toList()
                    : all;
                if (list.isEmpty) {
                  return const Center(child: Text('暂无题目'));
                }
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final q = list[i];
                    final prev = i > 0 ? list[i - 1] : null;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        onTap: () => _edit(q, prev),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text('第 ${q.qNo} 题',
                                      style: const TextStyle(fontWeight: FontWeight.bold)),
                                  const SizedBox(width: 8),
                                  Text(q.type.label,
                                      style: const TextStyle(fontSize: 12, color: Colors.grey)),
                                  const Spacer(),
                                  if (q.needsAttention)
                                    StatusChip(q.reviewStatus.label, AppTheme.primary)
                                  else
                                    StatusChip('已就绪', Colors.green.shade700),
                                ],
                              ),
                              if (q.conflictNote != null) ...[
                                const SizedBox(height: 4),
                                Text('⚠ ${q.conflictNote}',
                                    style: const TextStyle(fontSize: 11, color: Colors.red)),
                              ],
                              const SizedBox(height: 6),
                              LatexText(
                                text: q.stem,
                                style: const TextStyle(fontSize: 14, height: 1.45),
                              ),
                              if (q.options.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                ...q.options.map((o) => Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: LatexText(
                                        text: '${o.key}. ${o.text}',
                                        style: const TextStyle(fontSize: 12.5, color: Colors.black87),
                                      ),
                                    )),
                              ],
                              const SizedBox(height: 6),
                              Text('答案：${q.answer.isEmpty ? "（未识别）" : q.answer}',
                                  style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFFB00020))),
                              if (q.explanation.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                LatexText(
                                  text: q.explanation,
                                  maxLines: 4,
                                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
