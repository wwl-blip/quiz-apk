import 'package:xml/xml.dart';

/// OOXML Math (OMML) → LaTeX 转换器。
/// 覆盖中学/考研数学与物理题库的常见结构；不支持的节点降级为占位提示。
class OmmlToLatex {
  static const String unsupportedPlaceholder = r'【公式，请校对】';

  static String convert(XmlElement math) => _node(math).trim();

  static String _node(XmlNode node) {
    if (node is XmlText) return node.text;
    if (node is! XmlElement) return '';
    final tag = node.name.local;
    final children = node.childElements.toList();

    switch (tag) {
      case 'oMathPara':
      case 'oMath':
        return children.map(_node).join();
      case 'r':
        // 带 m: 命名空间的 <m:t> 无法被 findElements('t') 命中，按 localName 匹配
        return node.childElements
            .where((e) => e.name.local == 't')
            .map((e) => e.text)
            .join();
      case 't':
        return node.text;
      case 'f': // 分式
        final num = _first(children, 'num');
        final den = _first(children, 'den');
        return r'\frac{' + _nodeOf(num) + '}{' + _nodeOf(den) + '}';
      case 'sSup': // 上标
        return '{' + _nodeOf(_first(children, 'e')) + '}^{' +
            _nodeOf(_first(children, 'sup')) + '}';
      case 'sSub': // 下标
        return '{' + _nodeOf(_first(children, 'e')) + '}_{' +
            _nodeOf(_first(children, 'sub')) + '}';
      case 'sSubSup':
        return '{' + _nodeOf(_first(children, 'e')) + '}_{' +
            _nodeOf(_first(children, 'sub')) + '}^{' +
            _nodeOf(_first(children, 'sup')) + '}';
      case 'rad': // 根号
        final deg = _first(children, 'deg');
        final e = _nodeOf(_first(children, 'e'));
        final degText = deg == null ? '' : _nodeOf(deg).trim();
        return degText.isEmpty || degText == '2'
            ? r'\sqrt{' + e + '}'
            : r'\sqrt[' + degText + ']{' + e + '}';
      case 'd': // 括号定界符
        final beg = _attr(children, 'begChr', 'dPr') ?? '(';
        final end = _attr(children, 'endChr', 'dPr') ?? ')';
        final inner = _nodeOf(_first(children, 'e'));
        final left = _escapeDelimiter(beg);
        final right = _escapeDelimiter(end);
        return (left.isEmpty ? '' : r'\left' + left) +
            inner +
            (right.isEmpty ? '' : r'\right' + right);
      case 'nary': // 求和/积分等大型运算符
        final chr = _attr(children, 'chr', 'naryPr') ?? '∑';
        final sub = _nodeOf(_first(children, 'sub'));
        final sup = _nodeOf(_first(children, 'sup'));
        final e = _nodeOf(_first(children, 'e'));
        final op = _symbol(chr);
        var out = op;
        if (sub.isNotEmpty) out += '_{$sub}';
        if (sup.isNotEmpty) out += '^{$sup}';
        return '$out $e';
      case 'bar': // 上划线
        return r'\overline{' + _nodeOf(_first(children, 'e')) + '}';
      case 'acc': // 重音（如向量箭头）
        final chr = _attr(children, 'chr', 'accPr') ?? '̂';
        return _symbol(chr) + '{' + _nodeOf(_first(children, 'e')) + '}';
      case 'func':
        return _nodeOf(_first(children, 'fName')) + _nodeOf(_first(children, 'e'));
      case 'limLow':
        return r'\lim_{' + _nodeOf(_first(children, 'lim')) + '}' +
            _nodeOf(_first(children, 'e'));
      case 'm': // 矩阵
        final rows = children.where((c) => c.name.local == 'mr').map(_nodeOf).toList();
        return r'\begin{matrix}' + rows.join(r' \\ ') + r'\end{matrix}';
      case 'mr':
        return children
            .where((c) => c.name.local == 'm')
            .map(_nodeOf)
            .join(' & ');
      case 'e':
      case 'num':
      case 'den':
      case 'deg':
      case 'sub':
      case 'sup':
      case 'lim':
      case 'fName':
      case 'ePr':
      case 'numPr':
      case 'denPr':
      case 'dPr':
      case 'naryPr':
      case 'accPr':
      case 'radPr':
      case 'ctrlPr':
        return children.map(_node).join();
      default:
        // 对未知容器尝试递归；若仍无有效字符则降级占位
        final inner = children.map(_node).join();
        return inner.trim().isEmpty ? unsupportedPlaceholder : inner;
    }
  }

  static String _nodeOf(XmlElement? e) => e == null ? '' : _node(e);

  static XmlElement? _first(List<XmlElement> elements, String local) {
    for (final e in elements) {
      if (e.name.local == local) return e;
    }
    return null;
  }

  static String? _attr(List<XmlElement> elements, String attr, String container) {
    final pr = _first(elements, container);
    if (pr == null) return null;
    for (final c in pr.childElements) {
      if (c.name.local == attr) {
        final v = c.getAttribute('m:val') ?? c.getAttribute('val');
        return v;
      }
    }
    return null;
  }

  static String _escapeDelimiter(String s) {
    const map = {
      '(': r'(',
      ')': r')',
      '[': r'[',
      ']': r']',
      '{': r'\{',
      '}': r'\}',
      '|': r'|',
    };
    return map[s] ?? '';
  }

  static String _symbol(String s) {
    const map = {
      '∑': r'\sum',
      '∫': r'\int',
      '∏': r'\prod',
      '√': r'\sqrt',
      '∞': r'\infty',
      '±': r'\pm',
      '×': r'\times',
      '÷': r'\div',
      '≤': r'\leq',
      '≥': r'\geq',
      '≠': r'\neq',
      '≈': r'\approx',
      '→': r'\to',
      '⇒': r'\Rightarrow',
      'α': r'\alpha',
      'β': r'\beta',
      'γ': r'\gamma',
      'δ': r'\delta',
      'θ': r'\theta',
      'λ': r'\lambda',
      'μ': r'\mu',
      'π': r'\pi',
      'σ': r'\sigma',
      'φ': r'\varphi',
      'ω': r'\omega',
      'Δ': r'\Delta',
      'Ω': r'\Omega',
      '̂': r'\hat',
      '¯': r'\bar',
    };
    return map[s] ?? s;
  }
}
