import '../../domain/entities/question.dart';
import 'answer_table_matcher.dart';
import 'canonical_document.dart';
import 'text_extractor.dart';

/// 按套卷切分出的文档片段（单套卷文档只有一个片段）。
class VolumeSlice {
  final String volumeKey;
  final List<SourceLine> lines;

  const VolumeSlice(this.volumeKey, this.lines);
}

/// 规则切题引擎（纯 Dart，可单元测试）。
/// 输入 CanonicalDocument，输出带置信度与冲突标记的结构化题目。
class QuestionSplitter {
  static final _volumeHeader = RegExp(
    r'(套卷|模拟试题|终极预测|冲刺卷|试卷)\s*[（(]\s*([一二三四五六七八九十\d]+)\s*[）)]',
  );
  static final _questionHeader = RegExp(r'^#*\s*(\d{1,2})\s*[.．、]\s*(.*)$');
  static final _optionLine = RegExp(r'^#*\s*([A-H])\s*[.．、)）]\s*(.*)$');
  static final _parenOption = RegExp(r'^#*\s*[（(]([A-H])[）)]\s*(.*)$');
  static final _answerLine = RegExp(r'^#*\s*(?:【?参考答案】?|【?答案】?|答案)\s*[：:．.]?\s*(.*)$');
  static final _explanationLine = RegExp(r'^#*\s*(?:【?解析】?|【?答案要点】|【?解析要点】|解析)\s*[：:]?\s*(.*)$');

  /// 按套卷标题切分，兼容多套卷合订文档。
  static List<VolumeSlice> splitByVolume(List<SourceLine> lines) {
    final marks = <int>[];
    String? lastVol;
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      // 页眉中重复出现的套卷标题不重复切分：仅当行含"#"或含"答案"/"试题"时才作为新卷起点
      final m = _volumeHeader.firstMatch(l.text);
      if (m == null) continue;
      if (!(l.text.startsWith('#') || l.text.contains('答案') || l.text.contains('试题'))) {
        continue;
      }
      final vol = m.group(2)!;
      // 同一卷号在页眉/OCR 中重复出现，只取首次
      if (vol == lastVol) continue;
      lastVol = vol;
      marks.add(i);
    }
    if (marks.length < 2) {
      return [VolumeSlice('全卷', lines)];
    }
    final slices = <VolumeSlice>[];
    for (var i = 0; i < marks.length; i++) {
      final start = marks[i];
      final end = i + 1 < marks.length ? marks[i + 1] : lines.length;
      final key = _volumeHeader.firstMatch(lines[start].text)?.group(2) ?? '卷${i + 1}';
      final body = lines.sublist(start, end);
      if (body.length > 3) slices.add(VolumeSlice(key, body));
    }
    return slices;
  }

  static List<Question> split(
    CanonicalDocument doc, {
    required String docId,
    bool ocrUsed = false,
  }) {
    final result = <Question>[];
    for (final slice in splitByVolume(doc.lines)) {
      result.addAll(_parseSlice(slice, docId: docId, ocrUsed: ocrUsed));
    }
    return result;
  }

  static List<Question> _parseSlice(
    VolumeSlice slice, {
    required String docId,
    required bool ocrUsed,
  }) {
    final table = AnswerTableMatcher.extract(slice.lines);
    final (zoneStart, zoneEnd) = AnswerTableMatcher.tableZoneRange(slice.lines);
    final result = <Question>[];
    final usedNumbers = <int>{};
    _QuestionBuilder? cur;

    void flush() {
      if (cur == null) return;
      final q = _build(
        cur!,
        slice.volumeKey,
        docId,
        table.answers,
        ocrUsed,
      );
      result.add(q);
      usedNumbers.add(q.qNo);
      cur = null;
    }

    for (var i = 0; i < slice.lines.length; i++) {
      final line = slice.lines[i];
      final text = line.text;

      // 跳过速查表区，避免把表格当成题目
      if (i >= zoneStart && i < zoneEnd && table.foundTable) continue;

      final qm = _questionHeader.firstMatch(text);
      if (qm != null) {
        final n = int.parse(qm.group(1)!);
        if (n >= 1 && n <= 50) {
          flush();
          var effectiveNo = n;
          if (usedNumbers.contains(n)) {
            // 处理 OCR/排版错标：顺延到下一个未用题号并标记待校对
            for (var cand = 1; cand <= 50; cand++) {
              if (!usedNumbers.contains(cand)) {
                effectiveNo = cand;
                break;
              }
            }
          }
          cur = _QuestionBuilder(
            qNo: effectiveNo,
            originalNo: n,
            page: line.page,
            section: line.section,
          );
          if (effectiveNo != n) {
            cur!.renumberNote = '原文题号 $n 重复，已顺延为 $effectiveNo，请核对';
          }
          final rest = qm.group(2)!.trim();
          if (rest.isNotEmpty) {
            if (rest.startsWith('参考答案') ||
                rest.startsWith('【答案要点】') ||
                rest.startsWith('答案')) {
              // 分析题常见写法："34. 参考答案 (1)..."
              cur!.phase = _Phase.explanation;
              cur!.answerBuf.writeln(rest);
            } else if (_explanationLine.hasMatch(rest)) {
              cur!.phase = _Phase.explanation;
              cur!.explanationBuf.writeln(rest);
            } else {
              cur!.stemBuf.writeln(rest);
            }
          }
          continue;
        }
      }

      if (cur == null) continue;

      final om = _optionLine.firstMatch(text) ?? _parenOption.firstMatch(text);
      if (om != null) {
        final key = om.group(1)!;
        cur!.options[key] = (cur!.options[key] ?? '') + ' ' + (om.group(2) ?? '').trim();
        cur!.phase = _Phase.options;
        continue;
      }

      if (_answerLine.hasMatch(text) && !_explanationLine.hasMatch(text)) {
        final rest = _answerLine.firstMatch(text)!.group(1)!.trim();
        cur!.answerBuf.writeln(rest);
        cur!.phase = _Phase.answer;
        continue;
      }

      if (_explanationLine.hasMatch(text)) {
        final rest = _explanationLine.firstMatch(text)!.group(1)!.trim();
        cur!.explanationBuf.writeln(rest);
        cur!.phase = _Phase.explanation;
        continue;
      }

      // 普通正文行按当前阶段追加
      switch (cur!.phase) {
        case _Phase.stem:
          cur!.stemBuf.writeln(text);
        case _Phase.options:
          final lastKey = cur!.options.keys.isEmpty ? null : cur!.options.keys.last;
          if (lastKey != null) {
            cur!.options[lastKey] = '${cur!.options[lastKey]} $text';
          } else {
            cur!.stemBuf.writeln(text);
          }
        case _Phase.answer:
          cur!.answerBuf.writeln(text);
        case _Phase.explanation:
          cur!.explanationBuf.writeln(text);
      }
    }
    flush();
    return result;
  }

  static Question _build(
    _QuestionBuilder b,
    String volumeKey,
    String docId,
    Map<int, String> answerTable,
    bool ocrUsed,
  ) {
    final stem = b.stemBuf.toString().trim();
    final inlineAnswer = _extractAnswer(b.answerBuf.toString());
    final explanation = _cleanExplanation(b.explanationBuf.toString());
    final tableAnswer = answerTable[b.qNo];

    var answer = inlineAnswer;
    var status = ReviewStatus.ready;
    String? conflictNote = b.renumberNote;

    if (tableAnswer != null && tableAnswer.isNotEmpty) {
      if (answer.isEmpty) {
        answer = tableAnswer;
        status = ReviewStatus.needsReview;
        conflictNote = '速查表回填答案 $tableAnswer，逐题解析中未识别到答案';
      } else if (_normalizeAnswer(answer) != _normalizeAnswer(tableAnswer)) {
        answer = tableAnswer;
        status = ReviewStatus.conflict;
        conflictNote = '逐题解析为 $inlineAnswer，速查表为 $tableAnswer，已按速查表采用';
      }
    }

    final options = b.options.entries
        .map((e) => QuestionOption(e.key, e.value.trim()))
        .toList();
    final type = _detectType(stem, options, answer, explanation);
    final hasFormula = TextUtils.hasFormula('$stem $answer $explanation ${options.map((o) => o.text).join(' ')}');

    var confidence = 1.0;
    if (stem.isEmpty) confidence -= 0.30;
    final isObjective = type == QuestionType.single ||
        type == QuestionType.multiple ||
        type == QuestionType.judge;
    if (isObjective && answer.isEmpty) confidence -= 0.25;
    if ((type == QuestionType.single || type == QuestionType.multiple) && options.length < 2) {
      confidence -= 0.20;
    }
    if (status == ReviewStatus.conflict) confidence -= 0.20;
    if (status == ReviewStatus.needsReview) confidence -= 0.10;
    if (ocrUsed) confidence -= 0.10;
    confidence = confidence.clamp(0.1, 1.0);

    if (status == ReviewStatus.ready && confidence < 0.75) {
      status = ReviewStatus.needsReview;
    }

    final now = DateTime.now();
    return Question(
      id: '${docId}_${volumeKey}_${b.qNo}',
      documentId: docId,
      sourcePage: b.page,
      section: b.section,
      qNo: b.qNo,
      type: type,
      stem: stem.isEmpty ? '【题干未识别，请校对】' : stem,
      options: options,
      answer: answer,
      explanation: explanation,
      hasFormula: hasFormula,
      confidence: confidence,
      reviewStatus: status,
      conflictNote: conflictNote,
      createdAt: now,
      updatedAt: now,
    );
  }

  static String _extractAnswer(String raw) {
    final s = raw.replaceAll(RegExp(r'\s+'), '');
    // 排除"答案解析"这类词头
    final m = RegExp(r'([A-D]{1,4}|正确|错误|对|错|√|×)').firstMatch(s);
    if (m == null) return '';
    final v = m.group(1)!;
    if (v == '√' || v == '正确' || v == '对') return '正确';
    if (v == '×' || v == '错误' || v == '错') return '错误';
    return v;
  }

  static String _normalizeAnswer(String s) {
    final t = s.replaceAll(RegExp(r'\s+'), '').toUpperCase();
    final letters = t.split('')..sort();
    return letters.join();
  }

  static String _cleanExplanation(String s) {
    return s
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .join('\n')
        .trim();
  }

  static QuestionType _detectType(
    String stem,
    List<QuestionOption> options,
    String answer,
    String explanation,
  ) {
    if (answer == '正确' || answer == '错误') return QuestionType.judge;
    if (options.isEmpty) {
      if (stem.contains('____') || stem.contains('（  ）') || stem.contains('___')) {
        return QuestionType.blank;
      }
      if (explanation.length > 40 || RegExp(r'^\s*[（(]1[）)]').hasMatch(explanation)) {
        return QuestionType.essay;
      }
      return QuestionType.unknown;
    }
    if (RegExp(r'^[A-D]{2,4}$').hasMatch(answer)) return QuestionType.multiple;
    return QuestionType.single;
  }
}

enum _Phase { stem, options, answer, explanation }

class _QuestionBuilder {
  final int qNo;
  final int originalNo;
  final int page;
  final String section;
  final stemBuf = StringBuffer();
  final answerBuf = StringBuffer();
  final explanationBuf = StringBuffer();
  final Map<String, String> options = {};
  _Phase phase = _Phase.stem;
  String? renumberNote;

  _QuestionBuilder({
    required this.qNo,
    required this.originalNo,
    required this.page,
    required this.section,
  });
}
