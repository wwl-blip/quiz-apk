import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/mistake_service.dart';
import '../../application/quiz_service.dart';
import '../../core/theme.dart';
import '../../domain/entities/question.dart';
import '../../domain/entities/study.dart';
import '../app.dart';
import '../providers.dart';
import 'quiz_session_screen.dart';

/// 错题本页：查看活跃错题、按错题重做、移出或重置。
class MistakesScreen extends ConsumerWidget {
  const MistakesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final docsAsync = ref.watch(documentsProvider);
    final selectedId = ref.watch(selectedStudyDocProvider);
    final entriesAsync = ref.watch(activeMistakesProvider(selectedId));

    return Scaffold(
      appBar: AppBar(
        title: const Text('错题本'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
            onPressed: () {
              ref.invalidate(activeMistakesProvider(selectedId));
              ref.invalidate(documentsProvider);
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: DropdownButtonFormField<String?>(
              initialValue: selectedId,
              decoration: const InputDecoration(
                labelText: '错题范围',
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('全部题库'),
                ),
                ...(docsAsync.value ?? const []).map(
                  (d) => DropdownMenuItem<String?>(
                    value: d.id,
                    child: Text(d.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ],
              onChanged: (v) =>
                  ref.read(selectedStudyDocProvider.notifier).state = v,
            ),
          ),
          entriesAsync.when(
            loading: () => const Expanded(
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Expanded(child: Center(child: Text('加载失败：$e'))),
            data: (entries) {
              if (entries.isEmpty) {
                return const Expanded(
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.verified_outlined, size: 56, color: Colors.green),
                          SizedBox(height: 12),
                          Text('暂无错题'),
                          SizedBox(height: 6),
                          Text('答错或自评「需复习」的题目会自动收录于此',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: AppTheme.muted, fontSize: 13)),
                        ],
                      ),
                    ),
                  ),
                );
              }
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(
                      children: [
                        Text('共 ${entries.length} 道错题',
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        const Spacer(),
                        FilledButton.tonalIcon(
                          onPressed: () => _redo(
                            context,
                            ref,
                            selectedId,
                            entries,
                          ),
                          icon: const Icon(Icons.play_arrow, size: 18),
                          label: const Text('重做错题'),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                      itemCount: entries.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final e = entries[i];
                        return Card(
                          child: ListTile(
                            title: Text(
                              '第 ${e.question.qNo} 题 · ${e.question.stem}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  StatusChip('错 ${e.mistake.wrongCount} 次', AppTheme.primary),
                                  StatusChip(
                                    '连对 ${e.mistake.correctStreak}/${Mistake.graduateStreak}',
                                    Colors.orange,
                                  ),
                                  if (e.question.section.isNotEmpty)
                                    Text(e.question.section,
                                        style: const TextStyle(fontSize: 12)),
                                ],
                              ),
                            ),
                            trailing: PopupMenuButton<String>(
                              onSelected: (action) async {
                                final service = await ref.read(
                                    mistakeServiceProvider.future);
                                if (action == 'remove') {
                                  await service.remove(e.question.id);
                                } else {
                                  await service.reactivate(e.question.id);
                                }
                                if (!context.mounted) return;
                                ref.invalidate(activeMistakesProvider(selectedId));
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'remove',
                                  child: Text('移出错题本'),
                                ),
                                PopupMenuItem(
                                  value: 'reset',
                                  child: Text('重置连续答对'),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _redo(
    BuildContext context,
    WidgetRef ref,
    String? docId,
    List<MistakeEntry> entries,
  ) async {
    final service = await ref.read(quizServiceProvider.future);
    final questions = <Question>[];
    for (final e in entries) {
      if (docId == null || docId == e.question.documentId) {
        questions.add(e.question);
      }
    }
    if (questions.isEmpty || !context.mounted) return;
    final sessionId = 'mistake_${DateTime.now().microsecondsSinceEpoch}';
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => QuizSessionScreen(
          questions: questions,
          mode: QuizMode.mistakes,
          sessionId: sessionId,
        ),
      ),
    );
    if (!context.mounted) return;
    ref.invalidate(activeMistakesProvider(docId));
    ref.invalidate(documentsProvider);
  }
}
