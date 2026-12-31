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
  // 题号兼容：1. / 1． / 1、 / 1) / 1） / 1: / 1： / 第1题 / 1.（无空格） / 四位题号
  // 排除 `5.8S`、`18.7°` 这类以小数/版本号开头的正文行（点后紧跟数字不算题号）
  static final _questionHeader = RegExp(
      r'^#*\s*(?:第\s*)?(\d{1,4})\s*(?:题\s*[.．、)）:：]?|[.．](?!\d)|[、)）:：])\s*(.*)$');
  /// 选项行；半角 `.` 后紧跟 ASCII 字母视为英文缩写（如 `E.coli`）不算选项，
  /// 全角 `．` 后允许接英文（如 `B．DNA 去甲基化`）。
  static final _optionLine =
      RegExp(r'^#*\s*([A-H])\s*(?:\.(?![A-Za-z])|[．、)）:：])\s*(.*)$');
  static final _spaceOption = RegExp(r'^#*\s*([A-H])\s+(.+)$');
  static final _parenOption = RegExp(r'^#*\s*[（(]([A-H])[）)]\s*(.*)$');
  static final _answerLine = RegExp(
      r'^#*\s*(?:【?\s*(?:正确|参考)?\s*答案\s*】?|答)\s*[：:．.、]?\s*(.*)$');
  static final _explanationLine = RegExp(
      r'^#*\s*(?:【?\s*(?:试题\s*)?解析\s*】?|答案解析|【?\s*答案要点\s*】?|【?解析要点】?|解析)\s*[：:]?\s*(.*)$');
  /// 行内选项标记，用于拆分 "A. 甲 B. 乙 C. 丙 D. 丁"；排除 `E.coli` 这类英文缩写，
  /// 也排除 `(A) 泛酸； (B) 烟酸` 这种连线题题干里的括号编号（只认行首/空白 + 字母 + 标点）。
  static final _inlineOptionMark =
      RegExp(r'(?:^|\s)([A-H])\s*(?:\.(?![A-Za-z])|[．、)）:：])\s*');
  /// 行内答案标记，用于拆分 "答案：A。解析：..."
  static final _inlineAnswerMark = RegExp(
      r'(?:【?\s*(?:正确|参考)?\s*答案\s*】?\s*[：:．.]?\s*)([A-H]{1,8}|正确|错误|对|错|√|×)');
  /// 超长行兜底：识别内嵌题号（行首/空白/句读之后），防止 HTML <br> 丢失导致整卷压成一行
  static final _longLineQuestionMark = RegExp(
      r'(?:^|[\s。；;：:])((?:第\s*)?(\d{1,4})\s*(?:题\s*[.．、)）:：]?|[.．、)）:：])\s*(?!\d))');
  /// 章/部分/大题标题：用于为「每章从 1 重新编号」的题库自动分卷
  static final _titleLike = RegExp(
      r'^#*\s*(?:[一二三四五六七八九十]+\s*[、.．]\s*(?:单项|多项|选择|判断|填空|名词解释|简答|问答|材料|分析|论述|综合)'
      r'|第\s*[一二三四五六七八九十\d]+\s*[套章讲节]'
      r'|第\s*[一二三四五六七八九十]+\s*部分)');

  /// 抽取器生成的 `# 卷/章节标题` 行（如卡片题库的「# 肖八 第1卷 共38题」）也视为标题，
  /// 避免被拼进上一题的题干或解析。
  static bool _isTitleLike(String text) =>
      !text.contains('....') &&
      text.length < 60 &&
      (_titleLike.hasMatch(text) || text.startsWith('# '));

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
    final lines = _expandLongLines(doc.lines);
    for (final slice in splitByVolume(lines)) {
      result.addAll(_parseSlice(slice, docId: docId, ocrUsed: ocrUsed));
    }
    return result;
  }

  /// 兜底切分：若某行超过 300 字符且行内嵌多个不同题号，则按题号起点拆成多行。
  /// 正常排版（每行一题或独立速查表）不受影响。
  static List<SourceLine> _expandLongLines(List<SourceLine> lines) {
    const maxLineLen = 300;
    final out = <SourceLine>[];
    for (final l in lines) {
      if (l.text.length <= maxLineLen ||
          l.text.startsWith('解析') ||
          l.text.startsWith('正确答案') ||
          l.text.startsWith('【解析') ||
          l.text.startsWith('【参考答案')) {
        out.add(l);
        continue;
      }
      final matches = _longLineQuestionMark.allMatches(l.text).toList();
      final nums = matches
          .map((m) => int.tryParse(m.group(2)!) ?? 0)
          .where((n) => n >= 1 && n <= 9999)
          .toSet()
          .toList()
        ..sort();
      if (nums.length < 2 ||
          !nums.any((n) => nums.contains(n + 1) || nums.contains(n + 2))) {
        out.add(l);
        continue;
      }
      final cuts = <int>[0];
      for (final m in matches) {
        final g1 = m.group(1)!;
        final pos = m.start + m.group(0)!.indexOf(g1);
        if (pos > cuts.last) cuts.add(pos);
      }
      if (cuts.length < 2) {
        out.add(l);
        continue;
      }
      for (var i = 0; i < cuts.length; i++) {
        final start = cuts[i];
        final end = i + 1 < cuts.length ? cuts[i + 1] : l.text.length;
        final chunk = l.text.substring(start, end).trim();
        if (chunk.isNotEmpty) out.add(SourceLine(chunk, l.page, l.section));
      }
    }
    return out;
  }

  /// 按题号回绕自动分卷：章/题型题库常从 1 重新编号，若整篇共用一套 usedNumbers，
  /// 会把几乎全部题号顺延改写。这里在回绕处切分子卷，各卷独立编号与匹配速查表。
  static List<VolumeSlice> _splitByNumberReset(List<SourceLine> lines) {
    final marks = <int>[];
    var prev = 0;
    var titleChanged = false;
    for (var i = 0; i < lines.length; i++) {
      final m = _questionHeader.firstMatch(lines[i].text);
      if (m != null) {
        final n = int.tryParse(m.group(1)!) ?? 0;
        if (n >= 1 && n <= 9999) {
          if ((n < prev && n <= 3) || (titleChanged && n <= prev && prev > 0)) {
            marks.add(i);
          }
          prev = n;
          titleChanged = false;
        }
        continue;
      }
      if (_isTitleLike(lines[i].text)) titleChanged = true;
    }
    if (marks.isEmpty) return [VolumeSlice('全卷', lines)];

    final bounds = <int>[0, ...marks, lines.length];
    final out = <VolumeSlice>[];
    for (var k = 0; k < bounds.length - 1; k++) {
      final start = bounds[k];
      final end = bounds[k + 1];
      var title = '';
      var typeTitle = '';
      final lower = k > 0 ? bounds[k - 1] : 0;
      for (var j = start - 1; j >= lower && j >= start - 60; j--) {
        final t = lines[j].text;
        if (!_isTitleLike(t)) continue;
        final short = t.length > 40 ? t.substring(0, 40) : t;
        if (typeTitle.isEmpty) typeTitle = short;
        if (RegExp(r'^#*\s*第\s*[一二三四五六七八九十\d]+\s*[章部]').hasMatch(t) ||
            t.contains('部分')) {
          title = short;
          break;
        }
      }
      if (title.isEmpty) title = typeTitle;
      out.add(VolumeSlice(
        '卷${k + 1}${title.isEmpty ? '' : '·$title'}',
        lines.sublist(start, end),
      ));
    }
    return out;
  }

  static List<Question> _parseSlice(
    VolumeSlice slice, {
    required String docId,
    required bool ocrUsed,
  }) {
    final parts = _splitByNumberReset(slice.lines);
    final result = <Question>[];
    for (var i = 0; i < parts.length; i++) {
      final key = parts.length == 1
          ? slice.volumeKey
          : '${slice.volumeKey}·${parts[i].volumeKey}';
      result.addAll(_parseVolume(
        VolumeSlice(key, parts[i].lines),
        docId: docId,
        ocrUsed: ocrUsed,
      ));
    }
    return result;
  }

  static List<Question> _parseVolume(
    VolumeSlice slice, {
    required String docId,
    required bool ocrUsed,
  }) {
    final table = AnswerTableMatcher.extract(slice.lines);
    final (zoneStart, zoneEnd) = AnswerTableMatcher.tableZoneRange(slice.lines);
    final result = <Question>[];
    final usedNumbers = <int>{};
    _QuestionBuilder? cur;
    // 原书「相关试题：」附录段落：跳过其内容，避免拼进本题题干
    var inRelated = false;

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
        if (n >= 1 && n <= 9999) {
          flush();
          inRelated = false;
          var effectiveNo = n;
          if (usedNumbers.contains(n)) {
            // 处理 OCR/排版错标：顺延到下一个未用题号并标记待校对
            for (var cand = n + 1; cand <= 9999; cand++) {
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
              // 分析题常见写法："34. 参考答案 (1)..."，作为背诵要点归入解析
              cur!.phase = _Phase.explanation;
              cur!.explanationBuf.writeln(rest);
            } else if (_explanationLine.hasMatch(rest)) {
              cur!.phase = _Phase.explanation;
              cur!.explanationBuf.writeln(rest);
            } else {
              final prefix = _splitInlineOptions(rest, cur!);
              if (prefix != null) {
                if (prefix.isNotEmpty) cur!.stemBuf.writeln(prefix);
                _captureInlineAnswer(rest, cur!);
              } else {
                cur!.stemBuf.writeln(rest);
                _captureInlineAnswer(rest, cur!);
              }
            }
          }
          continue;
        }
      }

      if (cur == null) continue;

      // 章节/大题标题不属于任何题目：跳过，避免拼入答案或解析，也不截断当前题
      if (_isTitleLike(text)) {
        inRelated = false;
        continue;
      }

      // 原书「相关试题：」段落是延伸考题，不属于本题正文；跳过直到答案/解析行
      if (RegExp(r'^相关试题\s*[：:]?').hasMatch(text)) {
        inRelated = true;
        continue;
      }
      if (inRelated) {
        if (_answerLine.hasMatch(text) || _explanationLine.hasMatch(text)) {
          inRelated = false;
        } else {
          continue;
        }
      }

      // 1) 答案行 / 解析行优先处理：避免「正确答案：D …… A. …… B. ……」这类含下一题内容的
      //    答案行被行内选项逻辑拆开，把下一题题干与选项塞进当前题。
      if (_answerLine.hasMatch(text) && !_explanationLine.hasMatch(text)) {
        final rest = _answerLine.firstMatch(text)!.group(1)!.trim();
        // 仅排除真正的「速查表」提示，不能单看首字「表」（表皮/表达/表型…都是正常答案）
        if (!rest.startsWith('速查') &&
            !rest.startsWith('答案速查') &&
            !rest.startsWith('见速查')) {
          cur!.answerBuf.writeln(rest);
          cur!.phase = _Phase.answer;
          continue;
        }
      }

      if (_explanationLine.hasMatch(text)) {
        final rest = _explanationLine.firstMatch(text)!.group(1)!.trim();
        cur!.explanationBuf.writeln(rest);
        cur!.phase = _Phase.explanation;
        continue;
      }

      // 2) 源文档漏写题号的新题：上一题已进入答案/解析阶段，本行以来源标记结尾（[XX大学2014研]）
      //    或下一行紧跟答案且本行含填空/括号/问号，则按新题切分并顺延题号。
      final nextText =
          i + 1 < slice.lines.length ? slice.lines[i + 1].text : null;
      if (_looksLikeUnnumberedStem(cur!, text, nextText)) {
        flush();
        var effectiveNo = 0;
        for (final cand in usedNumbers) {
          if (cand > effectiveNo) effectiveNo = cand;
        }
        effectiveNo += 1;
        cur = _QuestionBuilder(
          qNo: effectiveNo,
          originalNo: effectiveNo,
          page: line.page,
          section: line.section,
        );
        cur!.renumberNote = '原文档此处缺题号，已按顺序编为 $effectiveNo，请核对';
        cur!.stemBuf.writeln(text);
        continue;
      }

      // 2b) 跨行题干：本行不以句末标点结尾，且「本行+下一行」整体以来源标记结尾，
      //     说明下一行才是题干最后一行，两行应同属新题。
      if (nextText != null &&
          (cur!.phase == _Phase.answer || cur!.phase == _Phase.explanation) &&
          text.length < 120 &&
          !text.startsWith('|') &&
          _questionHeader.firstMatch(nextText) == null &&
          _optionLine.firstMatch(nextText) == null &&
          _answerLine.firstMatch(nextText) == null &&
          _explanationLine.firstMatch(nextText) == null &&
          !RegExp(r'[。！？!?；;]$').hasMatch(text) &&
          RegExp(r'[\[［][^\]］]{2,30}研[\]］]\s*$').hasMatch('$text$nextText')) {
        flush();
        var effectiveNo = 0;
        for (final cand in usedNumbers) {
          if (cand > effectiveNo) effectiveNo = cand;
        }
        effectiveNo += 1;
        cur = _QuestionBuilder(
          qNo: effectiveNo,
          originalNo: effectiveNo,
          page: line.page,
          section: line.section,
        );
        cur!.renumberNote = '原文档此处缺题号，已按顺序编为 $effectiveNo，请核对';
        cur!.stemBuf.writeln('$text$nextText');
        i++; // 下一行已并入题干
        continue;
      }

      // 行内多选项："A. 甲 B. 乙 C. 丙 D. 丁"
      final inlinePrefix =
          (cur!.phase == _Phase.stem || cur!.phase == _Phase.options)
              ? _splitInlineOptions(text, cur!)
              : null;
      if (inlinePrefix != null) {
        if (inlinePrefix.isNotEmpty) cur!.stemBuf.writeln(inlinePrefix);
        _captureInlineAnswer(text, cur!);
        continue;
      }

      final om = _optionLine.firstMatch(text) ?? _parenOption.firstMatch(text);
      if (om != null) {
        final key = om.group(1)!;
        final val = (om.group(2) ?? '').trim();
        cur!.options[key] = (cur!.options[key] ?? '') + ' ' + val;
        cur!.phase = _Phase.options;
        _captureInlineAnswer(val, cur!);
        continue;
      }

      // "A 甲" 空格分隔选项，仅在题干/选项阶段且尚未积累过多选项时启用
      if (cur!.phase == _Phase.stem || cur!.phase == _Phase.options) {
        final som = _spaceOption.firstMatch(text);
        if (som != null && cur!.options.length < 8) {
          final val = som.group(2)!.trim();
          cur!.options[som.group(1)!] =
              (cur!.options[som.group(1)!] ?? '') + ' ' + val;
          cur!.phase = _Phase.options;
          _captureInlineAnswer(val, cur!);
          continue;
        }
      }

      _captureInlineAnswer(text, cur!);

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
    // 选择题的答案若混入了后续文字（如源数据「D 遗传密码的简并性…」），取开头的选项字母。
    // 负向前瞻避免把 "ArRNA" 这类以 A 开头的英文词误截成 "A"。
    if (b.options.length >= 2 &&
        answer.isNotEmpty &&
        !RegExp(r'^[A-H]{1,8}$|^(?:正确|错误)$').hasMatch(answer)) {
      final m = RegExp(r'^([A-H]{1,8})(?![A-Za-z])').firstMatch(answer);
      if (m != null) answer = m.group(1)!;
    }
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

  /// 拆分同一行内的多个选项，成功时返回题干前缀；不足 2 个选项返回 null。
  static String? _splitInlineOptions(String text, _QuestionBuilder cur) {
    final marks = _inlineOptionMark.allMatches(text).toList();
    if (marks.length < 2) return null;
    final keys = marks.map((m) => m.group(1)!).toList();
    if (keys.toSet().length < 2) return null;
    // 防止把解析正文中的 "A. ... B. ..." 误当选项
    if (cur.phase == _Phase.answer || cur.phase == _Phase.explanation) return null;
    // 行首已是选项标记时，后续选项必须按字母顺序递增（A→B→C…）；
    // 否则行内的 "B、" 可能是选项正文里的化学式/编号（如 "组蛋白H₂ B、H₃"）。
    if (_optionLine.hasMatch(text)) {
      var expect = keys.first.codeUnitAt(0) + 1;
      for (var j = 1; j < keys.length; j++) {
        if (keys[j].codeUnitAt(0) != expect) return null;
        expect++;
      }
    }
    final prefix = text.substring(0, marks.first.start).trim();
    for (var j = 0; j < marks.length; j++) {
      final start = marks[j].end;
      final end = j + 1 < marks.length ? marks[j + 1].start : text.length;
      final val = text.substring(start, end).trim();
      final key = keys[j];
      cur.options[key] = (cur.options[key] ?? '') + ' ' + val;
    }
    cur.phase = _Phase.options;
    return prefix;
  }

  /// 捕获行内答案标记（如 "A. 甲 B. 乙 答案：A"）。
  static void _captureInlineAnswer(String text, _QuestionBuilder cur) {
    if (cur.phase == _Phase.explanation) return;
    final m = _inlineAnswerMark.firstMatch(text);
    if (m == null) return;
    cur.answerBuf.writeln(m.group(1));
    cur.phase = _Phase.answer;
  }

  static String _extractAnswer(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    // 截掉行内解析部分：只认明确的「解析：/【解析】/答案要点：/见解析」标记
    var s = trimmed.replaceFirst(
      RegExp(
        r'[。；;，,、\.\s]*(?:【\s*解析\s*】|解析\s*[：:]|【\s*答案要点\s*】|答案要点\s*[：:]|见解析)[\s\S]*$',
      ),
      '',
    );
    s = s.trim();
    if (s.isEmpty) return '';
    // 纯答案（选项字母 / 判断）：去空白与分隔符后归一化（"B;C" → "BC"，"√" → "正确"）
    final compact = s.replaceAll(RegExp(r'[\s,，、;；]'), '');
    final m = RegExp(r'^([A-H]{1,8}|正确|错误|对|错|√|×)[。\.]?$').firstMatch(compact);
    if (m != null) {
      final v = m.group(1)!;
      if (v == '√' || v == '正确' || v == '对') return '正确';
      if (v == '×' || v == '错误' || v == '错') return '错误';
      return v;
    }
    // 填空/名词解释/简答/论述的文字答案：完整保留，不能截成第一句
    return s;
  }

  /// 源文档漏写题号的新题判定：上一题已进入答案/解析阶段，
  /// 当前行以来源标记（如「[云南大学2007研]」）结尾，或下一行紧跟答案且本行含填空/括号/问号。
  static bool _looksLikeUnnumberedStem(
    _QuestionBuilder cur,
    String text,
    String? nextText,
  ) {
    if (cur.phase != _Phase.answer && cur.phase != _Phase.explanation) {
      return false;
    }
    if (text.length > 200) return false;
    // 排除分析题小问「（1）…」「(2)…」等续行
    if (RegExp(r'^[（(]\s*\d+\s*[）)]').hasMatch(text)) return false;
    if (RegExp(r'[\[［][^\]］]{2,30}研[\]］]\s*$').hasMatch(text)) return true;
    final nextIsAnswer = nextText != null &&
        (_answerLine.hasMatch(nextText) || _explanationLine.hasMatch(nextText));
    final nextIsOption = nextText != null && _optionLine.hasMatch(nextText);
    if (!nextIsAnswer && !nextIsOption) return false;
    final hasBlank = RegExp(r'_{2,}|（\s*）|\(\s*\)').hasMatch(text);
    final isQuestion = text.endsWith('?') || text.endsWith('？');
    return hasBlank || isQuestion;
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
      if (RegExp(r'_{2,}|（\s+）|\(\s+\)|【\s+】').hasMatch(stem)) {
        return QuestionType.blank;
      }
      if (answer.isNotEmpty && answer.length > 15) return QuestionType.essay;
      // 分析题常见写法 "34. 参考答案 (1)..."，先剥离答案/要点前缀再判定
      final expBody = explanation.replaceFirst(
        RegExp(r'^\s*【?\s*(?:参考)?\s*答案(?:要点)?\s*】?\s*[：:]?\s*'),
        '',
      );
      if (expBody.length > 40 ||
          RegExp(r'^\s*[（(]1[）)]').hasMatch(expBody) ||
          (stem.isEmpty && expBody.length > 10)) {
        return QuestionType.essay;
      }
      return QuestionType.unknown;
    }
    if (RegExp(r'^[A-H]{2,8}$').hasMatch(answer)) return QuestionType.multiple;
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
