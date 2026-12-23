import 'package:flutter/material.dart';

import '../../domain/entities/question.dart';
import '../widgets/latex_text.dart';

enum EditorAction { saved, deleted, merged, split, cancelled }

class EditorResult {
  final EditorAction action;
  final Question? question;

  const EditorResult(this.action, [this.question]);
}

/// 题目校对编辑抽屉：编辑、标记已校对、删除、合并上一题、拆分。
class QuestionEditorSheet extends StatefulWidget {
  final Question question;
  final Question? previous;

  const QuestionEditorSheet({
    super.key,
    required this.question,
    this.previous,
  });

  static Future<EditorResult> show(
    BuildContext context, {
    required Question question,
    Question? previous,
  }) async {
    final res = await showModalBottomSheet<EditorResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => QuestionEditorSheet(question: question, previous: previous),
    );
    return res ?? const EditorResult(EditorAction.cancelled);
  }

  @override
  State<QuestionEditorSheet> createState() => _QuestionEditorSheetState();
}

class _QuestionEditorSheetState extends State<QuestionEditorSheet> {
  late final TextEditingController _stem;
  late final TextEditingController _answer;
  late final TextEditingController _explanation;
  late final Map<String, TextEditingController> _options;
  late QuestionType _type;

  @override
  void initState() {
    super.initState();
    final q = widget.question;
    _stem = TextEditingController(text: q.stem);
    _answer = TextEditingController(text: q.answer);
    _explanation = TextEditingController(text: q.explanation);
    _options = {
      for (final o in q.options) o.key: TextEditingController(text: o.text),
    };
    _type = q.type;
  }

  @override
  void dispose() {
    _stem.dispose();
    _answer.dispose();
    _explanation.dispose();
    for (final c in _options.values) {
      c.dispose();
    }
    super.dispose();
  }

  Question _buildEdited() => widget.question.copyWith(
        stem: _stem.text.trim(),
        options: _options.entries
            .map((e) => QuestionOption(e.key, e.value.text.trim()))
            .where((o) => o.text.isNotEmpty)
            .toList(),
        answer: _answer.text.trim(),
        explanation: _explanation.text.trim(),
        type: _type,
        confidence: 1.0,
        reviewStatus: ReviewStatus.edited,
        conflictNote: null,
      );

  @override
  Widget build(BuildContext context) {
    final q = widget.question;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      maxChildSize: 0.95,
      builder: (context, scrollController) => Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 12,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: ListView(
          controller: scrollController,
          children: [
            Row(
              children: [
                Text('第 ${q.qNo} 题 · 校对', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.pop(context, const EditorResult(EditorAction.cancelled)),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, EditorResult(EditorAction.saved, _buildEdited())),
                  child: const Text('保存'),
                ),
              ],
            ),
            if (q.conflictNote != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('⚠ ${q.conflictNote}',
                    style: const TextStyle(color: Colors.red, fontSize: 12)),
              ),
            Text('置信度 ${(q.confidence * 100).toStringAsFixed(0)}% · 第 ${q.sourcePage} 页 · ${q.section}',
                style: const TextStyle(fontSize: 11, color: Colors.grey)),
            const SizedBox(height: 12),
            const Text('题型', style: TextStyle(fontWeight: FontWeight.w600)),
            Wrap(
              spacing: 6,
              children: QuestionType.values.map((t) => ChoiceChip(
                    label: Text(t.label),
                    selected: _type == t,
                    onSelected: (_) => setState(() => _type = t),
                  )).toList(),
            ),
            const SizedBox(height: 12),
            const Text('题干（支持 \$...\$ LaTeX）', style: TextStyle(fontWeight: FontWeight.w600)),
            TextField(controller: _stem, maxLines: 5, decoration: const InputDecoration(border: OutlineInputBorder())),
            const SizedBox(height: 12),
            const Text('选项', style: TextStyle(fontWeight: FontWeight.w600)),
            ..._options.entries.map((e) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: TextField(
                    controller: e.value,
                    decoration: InputDecoration(
                      prefixText: '${e.key}. ',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                )),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () {
                    for (final ch in 'ABCDEFGH'.split('')) {
                      if (!_options.containsKey(ch)) {
                        setState(() => _options[ch] = TextEditingController());
                        return;
                      }
                    }
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('添加选项'),
                ),
              ],
            ),
            const Text('答案', style: TextStyle(fontWeight: FontWeight.w600)),
            TextField(controller: _answer, decoration: const InputDecoration(border: OutlineInputBorder())),
            const SizedBox(height: 12),
            const Text('解析 / 参考答案要点', style: TextStyle(fontWeight: FontWeight.w600)),
            TextField(controller: _explanation, maxLines: 6, decoration: const InputDecoration(border: OutlineInputBorder())),
            const SizedBox(height: 8),
            const Text('公式渲染预览', style: TextStyle(fontSize: 12, color: Colors.grey)),
            Card(child: Padding(padding: const EdgeInsets.all(8), child: LatexText(text: _stem.text))),
            const Divider(height: 24),
            Wrap(
              spacing: 8,
              children: [
                if (widget.previous != null)
                  OutlinedButton(
                    onPressed: () => Navigator.pop(
                        context, const EditorResult(EditorAction.merged)),
                    child: const Text('合并到上一题'),
                  ),
                OutlinedButton(
                  onPressed: () => Navigator.pop(
                      context, EditorResult(EditorAction.split, null)),
                  child: const Text('拆分为两题'),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                  onPressed: () => Navigator.pop(
                      context, const EditorResult(EditorAction.deleted)),
                  child: const Text('删除本题'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
