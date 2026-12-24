import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';

/// 支持 $...$ 行内与 $$...$$ 块级 LaTeX 的文本组件。
/// 公式解析失败时回退显示原始字符串，不崩溃。
class LatexText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final Color? formulaColor;
  final int? maxLines;

  static final _formulaPattern = RegExp(r'(\$\$[\s\S]*?\$\$|\$[^$\n]+?\$)');

  const LatexText({
    super.key,
    required this.text,
    this.style,
    this.formulaColor,
    this.maxLines,
  });

  @override
  Widget build(BuildContext context) {
    final baseStyle = style ?? Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    final parts = _formulaPattern.allMatches(text).toList();
    if (parts.isEmpty) {
      return Text(text, style: baseStyle, maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis);
    }

    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in parts) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start), style: baseStyle));
      }
      final raw = m.group(0)!;
      final isBlock = raw.startsWith('\$\$');
      final tex = isBlock ? raw.substring(2, raw.length - 2) : raw.substring(1, raw.length - 1);
      spans.add(WidgetSpan(
        alignment: isBlock ? PlaceholderAlignment.bottom : PlaceholderAlignment.middle,
        child: isBlock
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Math.tex(
                  tex,
                  textStyle: baseStyle,
                  mathStyle: MathStyle.display,
                  onErrorFallback: (e) => Text(raw, style: baseStyle),
                ),
              )
            : Math.tex(
                tex,
                textStyle: baseStyle,
                onErrorFallback: (e) => Text(raw, style: baseStyle),
              ),
      ));
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: baseStyle));
    }
    return RichText(
      text: TextSpan(style: baseStyle, children: spans),
      maxLines: maxLines,
      overflow: maxLines == null ? TextOverflow.clip : TextOverflow.ellipsis,
    );
  }
}
