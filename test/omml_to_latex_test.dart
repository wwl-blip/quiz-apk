import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_app/infrastructure/parsers/omml_to_latex.dart';
import 'package:xml/xml.dart';

const mNs = 'http://schemas.openxmlformats.org/officeDocument/2006/math';

XmlElement parseMath(String inner) =>
    XmlDocument.parse('<m:oMath xmlns:m="$mNs">$inner</m:oMath>').rootElement;

String r(String text) => '<m:r><m:t>$text</m:t></m:r>';

void main() {
  test('分式转换为 LaTeX', () {
    final node = parseMath(
        '<m:f><m:num>${r('1')}</m:num><m:den>${r('2')}</m:den></m:f>');
    expect(OmmlToLatex.convert(node), r'\frac{1}{2}');
  });

  test('上标与下标', () {
    final sup = parseMath(
        '<m:sSup><m:e>${r('x')}</m:e><m:sup>${r('2')}</m:sup></m:sSup>');
    expect(OmmlToLatex.convert(sup), '{x}^{2}');
    final sub = parseMath(
        '<m:sSub><m:e>${r('a')}</m:e><m:sub>${r('n')}</m:sub></m:sSub>');
    expect(OmmlToLatex.convert(sub), '{a}_{n}');
  });

  test('平方根', () {
    final rad = parseMath('<m:rad><m:e>${r('x')}</m:e></m:rad>');
    expect(OmmlToLatex.convert(rad), r'\sqrt{x}');
  });
}
