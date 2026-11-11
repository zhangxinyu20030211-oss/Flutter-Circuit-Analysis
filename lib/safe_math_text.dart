import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';

class SafeMathText extends StatelessWidget {
  final String text;
  final TextStyle? textStyle;
  final double fontSize;
  final bool forceMath;

  const SafeMathText(
    this.text, {
    super.key,
    this.textStyle,
    this.fontSize = 14,
    this.forceMath = false,
  });

  bool _looksLikeLatex(String s) {
    if (forceMath) return true;

    final t = s.trim();

    return t.contains(r'\frac') ||
        t.contains(r'\sum') ||
        t.contains(r'\int') ||
        t.contains(r'\sqrt') ||
        t.contains(r'\begin') ||
        t.contains(r'\matrix') ||
        t.contains('_') ||
        t.contains('^') ||
        t.contains(r'\Omega') ||
        t.contains(r'\mu') ||
        t.contains(r'\approx') ||
        t.contains(r'\cdot') ||
        t.contains(r'\left') ||
        t.contains(r'\right');
  }

  String _sanitizeLatex(String input) {
    String s = input.trim();

    // 去掉 markdown 包裹
    s = s.replaceAll(r'$$', '');
    s = s.replaceAll(r'\[', '');
    s = s.replaceAll(r'\]', '');
    s = s.replaceAll(r'\(', '');
    s = s.replaceAll(r'\)', '');

    // 常见 unicode 替换
    s = s.replaceAll('≈', r'\approx');
    s = s.replaceAll('∞', r'\infty');
    s = s.replaceAll('Ω', r'\Omega');
    s = s.replaceAll('ω', r'\omega');
    s = s.replaceAll('μ', r'\mu');
    s = s.replaceAll('π', r'\pi');
    s = s.replaceAll('θ', r'\theta');
    s = s.replaceAll('Δ', r'\Delta');
    s = s.replaceAll('→', r'\to');
    s = s.replaceAll('←', r'\leftarrow');
    s = s.replaceAll('↔', r'\leftrightarrow');
    s = s.replaceAll('×', r'\times');
    s = s.replaceAll('·', r'\cdot');
    s = s.replaceAll('−', '-');

    // flutter_math_fork 对中文和普通说明不友好
    // 如果混入中文，建议不要渲染为 Latex
    if (RegExp(r'[\u4e00-\u9fff]').hasMatch(s)) {
      return input;
    }

    // 避免 \text{中文} 崩
    s = s.replaceAllMapped(RegExp(r'\\text\{([^}]*)\}'), (m) {
      final inner = m.group(1) ?? '';
      if (RegExp(r'[\u4e00-\u9fff]').hasMatch(inner)) {
        return r'\mathrm{Text}';
      }
      return r'\mathrm{' + inner.replaceAll(' ', r'\ ') + '}';
    });

    return s;
  }

  @override
  Widget build(BuildContext context) {
    final raw = text.trim();

    if (!_looksLikeLatex(raw)) {
      return SelectableText(
        raw,
        style: textStyle ?? TextStyle(fontSize: fontSize),
      );
    }

    final sanitized = _sanitizeLatex(raw);

    // 如果 sanitize 后仍含中文，直接普通文本显示
    if (RegExp(r'[\u4e00-\u9fff]').hasMatch(sanitized)) {
      return SelectableText(
        raw,
        style: textStyle ?? TextStyle(fontSize: fontSize),
      );
    }

    try {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Math.tex(
          sanitized,
          textStyle: TextStyle(fontSize: fontSize),
          mathStyle: MathStyle.text,
          onErrorFallback: (FlutterMathException e) {
            return SelectableText(
              raw,
              style: textStyle ??
                  TextStyle(
                    fontSize: fontSize,
                    color: Colors.red.shade700,
                  ),
            );
          },
        ),
      );
    } catch (_) {
      return SelectableText(
        raw,
        style: textStyle ??
            TextStyle(
              fontSize: fontSize,
              color: Colors.red.shade700,
            ),
      );
    }
  }
}