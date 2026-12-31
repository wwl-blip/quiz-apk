import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/quiz_service.dart';
import '../../core/theme.dart';
import '../../domain/entities/question.dart';
import '../../domain/entities/study.dart';
import '../../domain/services/answer_checker.dart';
import '../app.dart';
import '../providers.dart';
import '../widgets/latex_text.dart';
import '../widgets/study_widgets.dart';

/// 刷题会话页：作答、判分、解析展示、错题联动。
class QuizSessionScreen extends ConsumerStatefulWidget {
  final List<Question> questions;
  final QuizMode mode;
  final String sessionId;

  const QuizSessionScreen({
    super.key,
    required this.questions,
    required this.mode,
    required this.sessionId,
  });

  @override
  ConsumerState<QuizSessionScreen> createState() => _QuizSessionScreenState();
}

class _QuizSessionScreenState extends ConsumerState<QuizSessionScreen> {
  int _index = 0;
  final Set<String> _selected = {};
  final TextEditingController _input = TextEditingController();
  final Map<String, QuizAnswerResult> _results = {};
  DateTime _questionStart = DateTime.now();
  bool _busy = false;

  Question get _q => widget.questions[_index];
  QuizAnswerResult? get _result => _results[_q.id];

  @override
  void initState() {
    super.initState();
    _questionStart = DateTime.now();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _goTo(int idx) {
    if (idx < 0 || idx >= widget.questions.length) return;
    setState(() {
      _index = idx;
      _selected.clear();
      _input.clear();
      _questionStart = DateTime.now();
    });
  }

  bool get _isTextAnswer =>
      _q.type == QuestionType.blank || _q.type == QuestionType.essay;

  String _currentUserAnswer() {
    if (_isTextAnswer) return _input.text;
    final sorted = _selected.toList()..sort();
    return sorted.join('');
  }

  Future<void> _submit({bool? selfRating}) async {
    if (_busy || _result != null) return;
    final userAnswer = _currentUserAnswer();
    if (userAnswer.trim().isEmpty && selfRating == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先作答或选择选项')),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final service = await ref.read(quizServiceProvider.future);
      final res = await service.submitAnswer(
        question: _q,
        userAnswer: userAnswer,
        sessionId: widget.sessionId,
        mode: widget.mode,
        selfRating: selfRating,
        durationMs: DateTime.now().difference(_questionStart).inMilliseconds,
      );
      if (!mounted) return;
      setState(() => _results[_q.id] = res);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _finish() {
    final answered = _results.length;
    final correct = _results.values.where((r) => r.isCorrect).length;
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('本次练习完成'),
        content: Text(
          '共 ${widget.questions.length} 题，已作答 $answered 题，答对 $correct 题。\n'
          '错题已自动记入错题本，可在「错题」页重做。',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('完成'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.questions.length;
    final result = _result;
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.mode.label} · ${_index + 1}/$total'),
        actions: [
          IconButton(
            icon: const Icon(Icons.checklist_outlined),
            tooltip: '查看答题卡',
            onPressed: _showCard,
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              OutlinedButton(
                onPressed: _index > 0 ? () => _goTo(_index - 1) : null,
                child: const Text('上一题'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: result == null
                    ? FilledButton(
                        onPressed: _busy ? null : () => _submit(),
                        child: const Text('提交答案'),
                      )
                    : FilledButton(
                        onPressed: _index + 1 < total
                            ? () => _goTo(_index + 1)
                            : _finish,
                        child: Text(_index + 1 < total ? '下一题' : '交卷'),
                      ),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          LinearProgressIndicator(
            value: (_index + 1) / total,
            backgroundColor: Colors.grey.shade200,
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                QuestionMetaRow(_q),
                const SizedBox(height: 12),
                LatexText(
                  text: _q.stem,
                  style: const TextStyle(fontSize: 16, height: 1.5),
                ),
                const SizedBox(height: 16),
                if (_isTextAnswer)
                  TextField(
                    controller: _input,
                    enabled: result == null,
                    minLines: _q.type == QuestionType.essay ? 3 : 1,
                    maxLines: 6,
                    decoration: const InputDecoration(
                      labelText: '输入你的答案',
                      border: OutlineInputBorder(),
                    ),
                  )
                else
                  ..._q.options.map((o) => _optionTile(o, result)),
                const SizedBox(height: 16),
                if (result != null) _resultPanel(result),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _optionTile(QuestionOption o, QuizAnswerResult? result) {
    final selected = _selected.contains(o.key);
    final correctSet = _q.type == QuestionType.multiple
        ? AnswerChecker.letterSet(result?.correctAnswer ?? '')
        : <String>{};
    final isCorrectOption = result != null &&
        (correctSet.contains(o.key) ||
            (result.correctAnswer.replaceAll(' ', '') == o.key));
    Color? tileColor;
    if (result != null) {
      if (isCorrectOption) {
        tileColor = Colors.green.withOpacity(0.10);
      } else if (selected) {
        tileColor = Colors.red.withOpacity(0.10);
      }
    } else if (selected) {
      tileColor = AppTheme.primary.withOpacity(0.08);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: result == null
            ? () => setState(() {
                if (_q.type == QuestionType.multiple) {
                  if (selected) {
                    _selected.remove(o.key);
                  } else {
                    _selected.add(o.key);
                  }
                } else {
                  _selected
                    ..clear()
                    ..add(o.key);
                }
              })
            : null,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: tileColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? AppTheme.primary : Colors.grey.shade300),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${o.key}. ',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
              Expanded(child: LatexText(text: o.text)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _resultPanel(QuizAnswerResult result) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!result.gradable) ...[
              const Text('主观题请对照答案自评：',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _submit(selfRating: true),
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text('已掌握'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _submit(selfRating: false),
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('需复习'),
                    ),
                  ),
                ],
              ),
            ] else
              Row(
                children: [
                  Icon(result.isCorrect ? Icons.check_circle : Icons.cancel,
                      color: result.isCorrect ? Colors.green : Colors.red),
                  const SizedBox(width: 6),
                  Text(result.isCorrect ? '回答正确' : '回答错误',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: result.isCorrect ? Colors.green : Colors.red,
                      )),
                  if (!result.isCorrect && result.mistakeActive)
                    const Padding(
                      padding: EdgeInsets.only(left: 8),
                      child: StatusChip('已记入错题本', AppTheme.primary),
                    ),
                ],
              ),
            const SizedBox(height: 10),
            if (result.correctAnswer.isNotEmpty)
              Text('正确答案：${result.correctAnswer}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            if (_q.explanation.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('解析',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
              const SizedBox(height: 4),
              LatexText(text: _q.explanation, style: const TextStyle(height: 1.5)),
            ],
          ],
        ),
      ),
    );
  }

  void _showCard() {
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('答题卡'),
        content: SizedBox(
          width: 300,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < widget.questions.length; i++)
                SizedBox(
                  width: 36,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.zero,
                      backgroundColor: _results.containsKey(widget.questions[i].id)
                          ? (_results[widget.questions[i].id]!.isCorrect
                              ? Colors.green.withOpacity(0.15)
                              : Colors.red.withOpacity(0.15))
                          : null,
                    ),
                    onPressed: () {
                      Navigator.pop(c);
                      _goTo(i);
                    },
                    child: Text('${i + 1}'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
