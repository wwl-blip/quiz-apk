import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/quiz_service.dart';
import '../../core/theme.dart';
import '../../domain/entities/question.dart';
import '../../domain/entities/study.dart';
import '../providers.dart';
import '../widgets/study_widgets.dart';
import 'quiz_session_screen.dart';

/// 刷题组卷配置页（Phase 2）。
class QuizSetupScreen extends ConsumerStatefulWidget {
  const QuizSetupScreen({super.key});

  @override
  ConsumerState<QuizSetupScreen> createState() => _QuizSetupScreenState();
}

class _QuizSetupScreenState extends ConsumerState<QuizSetupScreen> {
  QuizMode _mode = QuizMode.sequence;
  String? _section;
  final Set<QuestionType> _types = {};
  int _limit = 50;
  bool _starting = false;

  @override
  Widget build(BuildContext context) {
    final docsAsync = ref.watch(documentsProvider);
    final selectedId = ref.watch(selectedStudyDocProvider);
    final statsAsync = selectedId == null
        ? null
        : ref.watch(_docStatsProvider(selectedId));
    final qsAsync = selectedId == null
        ? null
        : ref.watch(questionsProvider(selectedId));
    final usableDocs = docsAsync.value
            ?.where((d) => d.questionCount > 0)
            .toList() ??
        const [];

    // 异步加载完成后自动选中第一份有题文档
    if (selectedId == null && usableDocs.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(selectedStudyDocProvider.notifier).state = usableDocs.first.id;
      });
    }

    final sections = <String>[];
    final qs = qsAsync?.value ?? const <Question>[];
    for (final q in qs) {
      if (q.section.isNotEmpty && !sections.contains(q.section)) {
        sections.add(q.section);
      }
    }
    if (_section != null && !sections.contains(_section)) _section = null;

    return Scaffold(
      appBar: AppBar(title: const Text('刷题')),
      body: docsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (_) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(documentsProvider);
            if (selectedId != null) {
              ref.invalidate(_docStatsProvider(selectedId));
            }
          },
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              DocumentSelector(
                documents: docsAsync.value ?? const [],
                selectedId: selectedId,
                onChanged: (v) {
                  ref.read(selectedStudyDocProvider.notifier).state = v;
                  setState(() => _section = null);
                },
              ),
              const SizedBox(height: 12),
              if (statsAsync != null)
                statsAsync.when(
                  loading: () => const SizedBox(height: 70),
                  error: (_, __) => const SizedBox.shrink(),
                  data: (s) => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _stat('总题数', '${s.questionCount}'),
                          _stat('已作答', '${s.attemptCount}'),
                          _stat('正确率', '${(s.accuracy * 100).toStringAsFixed(0)}%'),
                          _stat('错题', '${s.activeMistakeCount}'),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              const Text('练习模式',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in QuizMode.values)
                    ChoiceChip(
                      label: Text(m.label),
                      selected: _mode == m,
                      onSelected: (_) => setState(() => _mode = m),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              const Text('章节范围',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
              const SizedBox(height: 8),
              if (sections.isEmpty)
                const Text('当前题库未识别章节，默认全部',
                    style: TextStyle(color: AppTheme.muted, fontSize: 13))
              else
                DropdownButtonFormField<String?>(
                  initialValue: _section,
                  decoration: const InputDecoration(
                    labelText: '选择章节',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('全部章节')),
                    for (final s in sections)
                      DropdownMenuItem<String?>(value: s, child: Text(s, maxLines: 1)),
                  ],
                  onChanged: (v) => setState(() => _section = v),
                ),
              const SizedBox(height: 18),
              const Text('题型筛选（不选表示全部）',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in QuestionType.values.where(
                      (e) => e != QuestionType.unknown))
                    FilterChip(
                      label: Text(t.label),
                      selected: _types.contains(t),
                      onSelected: (sel) => setState(() {
                        if (sel) {
                          _types.add(t);
                        } else {
                          _types.remove(t);
                        }
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  const Expanded(
                    child: Text('本次题量',
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                  ),
                  Text('$_limit 题',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ),
              Slider(
                value: _limit.toDouble(),
                min: 5,
                max: 200,
                divisions: 39,
                label: '$_limit',
                onChanged: (v) => setState(() => _limit = v.toInt()),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: (_starting || selectedId == null) ? null : _start,
                child: Text(_starting ? '组卷中…' : '开始刷题'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stat(String label, String value) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 12, color: AppTheme.muted)),
        ],
      );

  Future<void> _start() async {
    final docId = ref.read(selectedStudyDocProvider);
    if (docId == null) return;
    setState(() => _starting = true);
    try {
      final service = await ref.read(quizServiceProvider.future);
      final questions = await service.buildQuiz(QuizFilter(
        documentId: docId,
        section: _section,
        types: _types.toList(),
        mode: _mode,
        limit: _limit,
      ));
      if (!mounted) return;
      if (questions.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('当前筛选条件下没有题目，请调整筛选')),
        );
        return;
      }
      final sessionId = 'quiz_${DateTime.now().microsecondsSinceEpoch}';
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => QuizSessionScreen(
            questions: questions,
            mode: _mode,
            sessionId: sessionId,
          ),
        ),
      );
      if (!mounted) return;
      ref.invalidate(_docStatsProvider(docId));
      ref.invalidate(activeMistakesProvider(docId));
      ref.invalidate(documentsProvider);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }
}

final _docStatsProvider = FutureProvider.autoDispose.family<QuizStats, String>(
  (ref, docId) async =>
      (await ref.watch(quizServiceProvider.future)).statsForDocument(docId),
);
