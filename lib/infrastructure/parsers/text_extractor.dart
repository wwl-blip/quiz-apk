import 'canonical_document.dart';
import 'mojibake_repair.dart';

/// 抽取器接口：把本地文件归一化为 CanonicalDocument。
abstract class TextExtractor {
  Future<CanonicalDocument> extract(String filePath, String fileName);
}

/// 文本清洗与通用识别工具（纯函数，便于单测）。
class TextUtils {
  /// 全角数字与拉丁字母归一化为半角，避免 "１．" 之类题号无法识别。
  static String normalizeChars(String s) {
    if (s.isEmpty) return s;
    final fixed = MojibakeRepair.fix(s);
    var needFold = false;
    bool isFullwidthAlnum(int r) =>
        (r >= 0xFF10 && r <= 0xFF19) ||
        (r >= 0xFF21 && r <= 0xFF3A) ||
        (r >= 0xFF41 && r <= 0xFF5A);
    for (final r in fixed.runes) {
      if (isFullwidthAlnum(r)) {
        needFold = true;
        break;
      }
    }
    if (!needFold) return fixed;
    final buf = StringBuffer();
    for (final r in fixed.runes) {
      if (isFullwidthAlnum(r)) {
        buf.writeCharCode(r - 0xFEE0);
      } else {
        buf.writeCharCode(r);
      }
    }
    return buf.toString();
  }

  /// 统一换行、全角空格、压缩行尾空白，保留公式中的空格语义。
  /// 同时自动修复 UTF-8 被按 Latin-1/Windows-1252 解码产生的乱码。
  static String normalize(String s) => normalizeChars(s)
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll('\u00A0', ' ')
      .replaceAll('\u3000', ' ')
      .split('\n')
      .map((l) => l.trimRight())
      .join('\n');

  /// 行首/行尾空白清理（不破坏缩进含义较多的公式行）。
  static String cleanLine(String line) => normalizeChars(line)
      .replaceAll('\u00A0', ' ')
      .replaceAll('\u3000', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// 公式检测：LaTeX 定界符、常见命令、OMML 降级占位。
  static bool hasFormula(String s) {
    if (s.contains(r'$')) return true;
    if (s.contains('【公式')) return true;
    return RegExp(r'\\(frac|sqrt|sum|int|lim|alpha|beta|pi|times|geq|leq)')
        .hasMatch(s);
  }

  /// 页眉/页脚噪声识别（页码、书眉、OCR 水印）。
  static bool isPageNoise(String line) {
    final s = cleanLine(line);
    // 以 # 开头的行是文档标题/卷标题，绝不当作页眉过滤
    if (s.startsWith('#')) return false;
    if (s.isEmpty) return true;
    if (RegExp(r'^\d{1,4}$').hasMatch(s)) return true;
    if (RegExp(r'^第\s*\d+\s*页').hasMatch(s)) return true;
    if (RegExp(r'^\d+\s*/\s*\d+$').hasMatch(s)) return true;
    if (RegExp(r'^(ZUZI|听研政治|篇图|Y AN)\b').hasMatch(s)) return true;
    // 书眉：含"套卷"且不含题号/答案/解析正文特征
    if (s.length < 60 &&
        s.contains('套卷') &&
        (s.contains('考研政治') || s.contains('答案及解析')) &&
        !RegExp(r'^\d+\s*[.．、]').hasMatch(s)) {
      return true;
    }
    return false;
  }

  /// 章节/大题标题识别。
  static String? sectionTitle(String line) {
    final s = cleanLine(line);
    if (RegExp(r'^[一二三四五六七八九十]+\s*[、.．]\s*(单项|多项|选择|判断|填空|名词解释|简答|问答|材料|分析|论述|综合)').hasMatch(s)) {
      return s;
    }
    if (RegExp(r'^第\s*[一二三四五六七八九十\d]+\s*[套章讲节]').hasMatch(s) &&
        s.length < 60 &&
        !s.contains('....')) {
      return s;
    }
    if (RegExp(r'^(单项|多项|判断|填空|简答|材料分析|分析)题\s*$').hasMatch(s)) {
      return s;
    }
    return null;
  }

  /// 将多段原始文本按页/段落转换为 SourceLine 列表，并过滤页眉噪声。
  static List<SourceLine> linesFromPages(
    List<String> pages, {
    String initialSection = '',
  }) {
    final out = <SourceLine>[];
    var section = initialSection;
    for (var i = 0; i < pages.length; i++) {
      final normalized = normalize(pages[i]);
      for (final raw in normalized.split('\n')) {
        final s = cleanLine(raw);
        if (isPageNoise(s)) continue;
        final sec = sectionTitle(s);
        if (sec != null) section = sec;
        if (s.isNotEmpty) out.add(SourceLine(s, i + 1, section));
      }
    }
    return out;
  }
}
