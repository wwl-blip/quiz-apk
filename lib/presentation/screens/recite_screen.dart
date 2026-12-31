import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/recite_service.dart';
import '../../core/theme.dart';
import '../../domain/entities/question.dart';
import '../../domain/entities/study.dart';
import '../app.dart';
import '../providers.dart';
import '../widgets/latex_text.dart';
import '../widgets/study_widgets.dart';

/// 顺序背诵页：稳定游标、默认隐藏答案、已背/需复习标记、断点续读。
class ReciteScreen extends ConsumerStatefulWidget {
  const ReciteScreen({super.key});

  @override
  ConsumerState<ReciteScreen> createState() => _ReciteScreenState();
}

class _ReciteScreenState extends ConsumerState<ReciteScreen> {
  int _index = 0;
  bool _showAnswer = false;
  String? _loadedDocId;
  bool _saveBusy = false;

  @override
  Widget build(BuildContext context) {
    final docsAsync = ref.watch(documentsProvider);
    final selectedId = ref.watch(selectedStudyDocProvider);
    final usableDocs = docsAsync.value
            ?.where((d) => d.questionCount > 0)
            .toList() ??
        const [];

    if (selectedId == null && usableDocs.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(selectedStudyDocProvider.notifier).state = usableDocs.first.id;
      });
    }
    if (selectedId == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('顺序背诵')),
        body: docsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('加载失败：$e')),
          data: (_) => const Center(child: Text('请先导入题库')),
        ),
      );
    }

    final qsAsync = ref.watch(questionsProvider(selectedId));
    final progressAsync = ref.watch(_reciteProgressProvider(selectedId));
    final marksAsync = ref.watch(_reciteMarksProvider(selectedId));
    final statsAsync = ref.watch(_reciteStatsProvider(selectedId));

    return Scaffold(
      appBar: AppBar(
        title: const Text('顺序背诵'),
        actions: [
          if (statsAsync.value != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: Text(
                  '已背 ${statsAsync.value!.memorized}/${statsAsync.value!.total}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
        ],
      ),
      body: qsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (questions) {
          if (questions.isEmpty) {
            return const Center(child: Text('该题库暂无题目'));
          }
          final progress = progressAsync.value;
          if (_loadedDocId != selectedId && progressAsync.hasValue) {
            _loadedDocId = selectedId;
            final restored =
                ReciteService.restorePosition(questions, progress);
            _index = restored;
            _showAnswer = false;
            if (restored > 0) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('已恢复上次背诵位置：第 ${restored + 1} 题')),
                  );
                }
              });
            }
          }
          if (_index >= questions.length) _index = questions.length - 1;
          final q = questions[_index];
          final marks = marksAsync.value ?? const <String, ReciteMark>{};
          final mark = marks[q.id] ?? ReciteMark.none;

          return Column(
            children: [
              DocumentSelector(
                documents: usableDocs,
                selectedId: selectedId,
                onChanged: (v) {
                  ref.read(selectedStudyDocProvider.notifier).state = v;
                  setState(() {
                    _loadedDocId = null;
                    _index = 0;
                    _showAnswer = false;
                  });
                },
              ),
              LinearProgressIndicator(
                value: (_index + 1) / questions.length,
                backgroundColor: Colors.grey.shade200,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('第 ${_index + 1} / ${questions.length} 题',
                        style: const TextStyle(fontSize: 13, color: AppTheme.muted)),
                    StatusChip(mark.label,
                        mark == ReciteMark.memorized ? Colors.green : AppTheme.primary),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    QuestionMetaRow(q),
                    const SizedBox(height: 12),
                    LatexText(text: q.stem,
                        style: const TextStyle(fontSize: 16, height: 1.5)),
                    if (q.options.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      ...q.options.map(
                        (o) => Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${o.key}. ',
                                  style: const TextStyle(fontWeight: FontWeight.w600)),
                              Expanded(child: LatexText(text: o.text)),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _showAnswer = !_showAnswer),
                      icon: Icon(_showAnswer ? Icons.visibility_off : Icons.visibility),
                      label: Text(_showAnswer ? '隐藏答案' : '显示答案'),
                    ),
                    if (_showAnswer) ...[
                      const SizedBox(height: 12),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (q.answer.isNotEmpty)
                                Text('答案：${q.answer}',
                                    style: const TextStyle(fontWeight: FontWeight.bold)),
                              if (q.explanation.trim().isNotEmpty) ...[
                                const SizedBox(height: 8),
                                const Text('解析',
                                    style: TextStyle(fontWeight: FontWeight.w600)),
                                const SizedBox(height: 4),
                                LatexText(text: q.explanation,
                                    style: const TextStyle(height: 1.5)),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _index > 0
                                  ? () => _goTo(_index - 1, questions)
                                  : null,
                              icon: const Icon(Icons.arrow_back, size: 18),
                              label: const Text('上一题'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _index + 1 < questions.length
                                  ? () => _goTo(_index + 1, questions)
                                  : null,
                              icon: const Icon(Icons.arrow_forward, size: 18),
                              label: const Text('下一题'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _saveBusy
                                  ? null
                                  : () => _markAndNext(
                                      q, questions, ReciteMark.memorized),
                              icon: const Icon(Icons.check, size: 18),
                              label: const Text('已背'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _saveBusy
                                  ? null
                                  : () =>
                                      _markAndNext(q, questions, ReciteMark.review),
                              icon: const Icon(Icons.bookmark_border, size: 18),
                              label: const Text('需复习'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _goTo(int idx, List<Question> questions) async {
    final docId = ref.read(selectedStudyDocProvider);
    setState(() {
      _index = idx;
      _showAnswer = false;
    });
    if (docId != null && idx < questions.length) {
      await _saveProgress(docId, questions[idx].id, idx);
    }
  }

  Future<void> _markAndNext(
    Question q,
    List<Question> questions,
    ReciteMark mark,
  ) async {
    final docId = ref.read(selectedStudyDocProvider);
    setState(() => _saveBusy = true);
    try {
      final service = await ref.read(reciteServiceProvider.future);
      await service.setMark(q.id, mark);
      final next = _index + 1 < questions.length ? _index + 1 : _index;
      if (docId != null) {
        await service.saveProgress(
          docId,
          lastQuestionId: questions[next].id,
          position: next,
        );
      }
      if (!mounted) return;
      setState(() {
        _index = next;
        _showAnswer = false;
      });
      if (docId != null) {
        ref.invalidate(_reciteMarksProvider(docId));
        ref.invalidate(_reciteStatsProvider(docId));
      }
    } finally {
      if (mounted) setState(() => _saveBusy = false);
    }
  }

  Future<void> _saveProgress(String docId, String? qId, int position) async {
    final service = await ref.read(reciteServiceProvider.future);
    await service.saveProgress(
      docId,
      lastQuestionId: qId,
      position: position,
    );
  }
}

final _reciteProgressProvider =
    FutureProvider.autoDispose.family<ReciteProgress?, String>(
  (ref, docId) async =>
      (await ref.watch(reciteServiceProvider.future)).loadProgress(docId),
);

final _reciteMarksProvider =
    FutureProvider.autoDispose.family<Map<String, ReciteMark>, String>(
  (ref, docId) async =>
      (await ref.watch(reciteServiceProvider.future)).loadMarks(docId),
);

final _reciteStatsProvider =
    FutureProvider.autoDispose.family<ReciteStats, String>(
  (ref, docId) async =>
      (await ref.watch(reciteServiceProvider.future)).statsForDocument(docId),
);
