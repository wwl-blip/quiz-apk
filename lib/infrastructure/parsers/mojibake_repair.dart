import 'dart:convert';

/// 修复「UTF-8 字节被按 Latin-1 / Windows-1252 解码」造成的中文乱码。
///
/// 典型表现：中文变成 `ç£·é`、`æ²¹é`、`ä¸­æ–‡`，全角标点变成 `ï¼`。
/// 常见于 PDF 特定字体编码（UniGB-UCS2-H / GBK-EUC-H 等）和错误的字节解码。
/// 只有在严格 UTF-8 回解后确实得到更多中文、且乱码字符显著减少时才采纳，
/// 因此不会误伤含 `°`、`×`、`é` 等字符的正常文本。
class MojibakeRepair {
  static const Map<String, int> _win1252 = {
    '€': 0x80, '‚': 0x82, 'ƒ': 0x83, '„': 0x84, '…': 0x85,
    '†': 0x86, '‡': 0x87, 'ˆ': 0x88, '‰': 0x89, 'Š': 0x8A,
    '‹': 0x8B, 'Œ': 0x8C, 'Ž': 0x8E, '‘': 0x91, '’': 0x92,
    '“': 0x93, '”': 0x94, '•': 0x95, '–': 0x96, '—': 0x97,
    '˜': 0x98, '™': 0x99, 'š': 0x9A, '›': 0x9B, 'œ': 0x9C,
    'ž': 0x9E, 'Ÿ': 0x9F,
  };

  static final RegExp _win1252Chars =
      RegExp(r'[€‚ƒ„…†‡ˆ‰Š‹ŒŽ‘’“”•–—˜™š›œžŸ]');
  static final RegExp _latinRun = RegExp(r'[\x00-\xFF]+');
  static final RegExp _cjk = RegExp(r'[\u4e00-\u9fff]');
  /// 中文/全角标点/常见单位符号，用于无汉字行（如 "A．Buffon"）的还原判定
  static final RegExp _cjkPunct = RegExp(r'[\u3000-\u303F\uFF00-\uFFEF\u2190-\u21FF×°]');
  static final RegExp _suspicious = RegExp(
      r'[\x80-\x9FÃÂÅÄÆÇÈÉÊËÌÍÎÏÑÒÓÔÕÖØÙÚÛÜÝÞßàáâãäåæçèéêëìíîïðñòóôõöøùúûüýÿ¡¢£¤¥§¨©ª«¬®¯´µ¶·¸¹º»¼½¾¿]');

  static int cjkCount(String s) => _cjk.allMatches(s).length;
  static int suspiciousCount(String s) => _suspicious.allMatches(s).length;

  /// 判断整段文本是否仍疑似乱码（用于 PDF 触发端侧 OCR 兜底）。
  static bool looksGarbled(String s) {
    if (s.length < 12) return false;
    final susp = suspiciousCount(s);
    if (susp < 8) return false;
    final cjk = cjkCount(s);
    return susp > cjk * 2 && susp / s.length > 0.06;
  }

  /// 尝试把可还原的乱码修复为正常中文；不可还原时原样返回。
  static String fix(String s) {
    if (s.isEmpty) return s;
    // Windows-1252 在 0x80-0x9F 区间与 Latin-1 不同，先折叠为对应控制码再按字节还原
    final folded = s.replaceAllMapped(
      _win1252Chars,
      (m) => String.fromCharCode(_win1252[m.group(0)]!),
    );
    if (!_suspicious.hasMatch(folded)) return s;

    return folded.replaceAllMapped(_latinRun, (m) {
      final run = m.group(0)!;
      final beforeSusp = suspiciousCount(run);
      if (beforeSusp < 2 || beforeSusp / run.length < 0.08) return run;
      try {
        final decoded = utf8.decode(run.codeUnits, allowMalformed: false);
        if (suspiciousCount(decoded) * 2 >= beforeSusp) return run;
        final moreCjk = cjkCount(decoded) > cjkCount(run);
        final morePunct = _cjkPunct.allMatches(decoded).length >
            _cjkPunct.allMatches(run).length;
        if (moreCjk || morePunct) return decoded;
      } catch (_) {
        // 非完整 UTF-8 序列，保持原样，交给 OCR/人工校对
      }
      return run;
    });
  }
}
