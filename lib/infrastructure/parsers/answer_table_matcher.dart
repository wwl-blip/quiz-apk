import 'canonical_document.dart';

/// 速查表解析结果。
class AnswerTableResult {
  final Map<int, String> answers;
  final bool foundTable;
  final List<String> warnings;

  const AnswerTableResult({
    required this.answers,
    required this.foundTable,
    this.warnings = const [],
  });
}

/// 解析「答案速查表」，支持行式交替表与列式表两种形态。
///
/// 行式：`|1|A|2|D|3|ABC|` 或 `1.A 2.D 3.ABC`
/// 列式：`|题号|1|2|3|...|` 下一行 `|答案|B|D|A|...|`
class AnswerTableMatcher {
  static final _answerCell = RegExp(r'^[A-H]{1,8}$');
  static final _numCell = RegExp(r'^\d{1,4}$');

  /// 仅扫描速查表候选区（卷首到正文开始），降低误匹配。
  static AnswerTableResult extract(List<SourceLine> lines) {
    final (start, end) = tableZoneRange(lines);
    final zone = lines.sublist(start, end);
    final answers = <int, String>{};
    final warnings = <String>[];

    // ① 列式表
    for (var i = 0; i < zone.length; i++) {
      final nums = _headerNumbers(zone[i].text);
      if (nums.length < 2) continue;
      for (var k = i + 1; k < zone.length && k <= i + 3; k++) {
        final vals = _rowAnswers(zone[k].text);
        if (vals.isEmpty) continue;
        for (var j = 0; j < nums.length && j < vals.length; j++) {
          if (nums[j] >= 1 && nums[j] <= 9999) answers[nums[j]] = vals[j];
        }
        break;
      }
    }

    // ② 行式交替表 / 紧凑答案行
    for (final line in zone) {
      final text = line.text;
      if (text.contains('答案') && !text.contains('|') && !RegExp(r'\d+\s*[.．、)）:：]\s*[A-H]').hasMatch(text)) {
        continue;
      }
      final pairs = _pairsFromLine(text);
      answers.addAll(pairs);
    }

    if (answers.isNotEmpty) {
      final miss = <int>[];
      for (var n = 1; n <= 33; n++) {
        if (!answers.containsKey(n)) miss.add(n);
      }
      if (miss.length > 10) {
        warnings.add('速查表仅识别到 ${answers.length} 题，可能与逐题解析排版不一致');
      }
    }

    return AnswerTableResult(
      answers: answers,
      foundTable: answers.isNotEmpty,
      warnings: warnings,
    );
  }

  /// 返回速查表在 lines 中的 [start, end) 索引区间。
  static (int, int) tableZoneRange(List<SourceLine> lines) {
    var start = 0;
    for (var i = 0; i < lines.length && i < 40; i++) {
      final t = lines[i].text;
      if (RegExp(r'(答案速查|参考答案速查|选择题答案|参考答案)').hasMatch(t) &&
          !RegExp(r'^#*\s*\d{1,4}\s*[.．、)）]').hasMatch(t)) {
        start = i;
        break;
      }
    }
    var end = start;
    for (var i = start; i < lines.length && i < start + 80; i++) {
      final t = lines[i].text;
      if (i > start) {
        // 逐题解析标题（兼容 "# 3. 答案 D"），排除紧凑答案行；
        // 注意 "### 一、单项选择题" 可能是速查表内的小标题，不能据此停止
        if (RegExp(r'^#*\s*\d{1,4}\s*[.．、)）]\s*[^|]').hasMatch(t) &&
            !RegExp(r'^#*\s*\d{1,4}[.．、][A-H]{1,8}(\s+#*\d{1,4}[.．、][A-H]{1,8})*$')
                .hasMatch(t)) {
          break;
        }
      }
      end = i + 1;
    }
    return (start, end);
  }

  static List<SourceLine> tableZone(List<SourceLine> lines) {
    final (start, end) = tableZoneRange(lines);
    return lines.sublist(start, end);
  }

  /// 列式表题号行：`|题号|1|2|3|...|`
  static List<int> _headerNumbers(String line) {
    if (!line.contains('题号')) return [];
    final parts = _cells(line);
    if (parts.isEmpty || !parts.first.contains('题号')) return [];
    final nums = <int>[];
    for (final p in parts.skip(1)) {
      if (!_numCell.hasMatch(p)) return [];
      nums.add(int.parse(p));
    }
    return nums.length >= 2 ? nums : [];
  }

  /// 列式表答案行：`|答案|B|D|A|...|`
  static List<String> _rowAnswers(String line) {
    if (!line.contains('答案')) return [];
    final parts = _cells(line);
    if (parts.isEmpty || !parts.first.contains('答案')) return [];
    final vals = <String>[];
    for (final p in parts.skip(1)) {
      if (!_answerCell.hasMatch(p)) return [];
      vals.add(p);
    }
    return vals;
  }

  static List<String> _cells(String line) => line
      .split('|')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  /// 从单行中提取 `(题号, 答案)` 对。
  static Map<int, String> _pairsFromLine(String line) {
    final out = <int, String>{};
    final parts = line.contains('|')
        ? _cells(line)
        : line
            .split(RegExp(r'[\s,，]+'))
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList();
    var i = 0;
    while (i + 1 < parts.length) {
      var numStr = parts[i];
      // 兼容 "1.A" / "1、" / "（1）"
      final lead = RegExp(r'^[（(]?(\d{1,4})[）).．、]?$').firstMatch(numStr);
      if (lead != null) {
        numStr = lead.group(1)!;
        final n = int.parse(numStr);
        final ans = parts[i + 1].replaceAll(RegExp(r'^[.．、:：]'), '');
        if (n >= 1 && n <= 9999 && _answerCell.hasMatch(ans)) {
          out[n] = ans;
          i += 2;
          continue;
        }
      }
      i++;
    }
    // 兼容带前缀的紧凑答案行："答案速查：1.A 2.D 3.B" / "1.A 2.D 3.B"
    final inline = RegExp(r'(?<!\d)(\d{1,4})[.．、)）:：]\s*([A-H]{1,8})(?![A-Za-z])');
    for (final m in inline.allMatches(line)) {
      final n = int.parse(m.group(1)!);
      if (n >= 1 && n <= 9999) out[n] = m.group(2)!;
    }
    // 兼容区间速查："1-5 ABCDA" / "1～5 ABCDA"
    final range = RegExp(r'(?<!\d)(\d{1,4})\s*[-—～~]\s*(\d{1,4})\s*[：:．.]?\s*([A-H]{2,12})(?![A-Za-z])');
    for (final m in range.allMatches(line)) {
      final a = int.parse(m.group(1)!);
      final b = int.parse(m.group(2)!);
      final letters = m.group(3)!.replaceAll(RegExp(r'\s+'), '');
      if (b - a + 1 == letters.length && a >= 1 && b <= 9999) {
        for (var k = 0; k < letters.length; k++) {
          out[a + k] = letters[k];
        }
      }
    }
    return out;
  }
}
