/// Presentation-only formatting. Never use these strings as solver inputs.
String _trimFraction(String text) {
  if (!text.contains('.')) return text;
  return text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

String formatDisplayScientific(num value, {bool latex = false}) {
  if (!value.isFinite || value == 0) {
    return formatDisplayNumber(value, latex: latex);
  }
  final parts = value.toStringAsExponential(2).split('e');
  final mantissa = _trimFraction(parts.first);
  final exponent = int.parse(parts.last);
  return latex ? '$mantissa \\times 10^{$exponent}' : '${mantissa}e$exponent';
}

/// At most two decimal places; retain small nonzero values via scientific form.
String formatDisplayNumber(num value, {bool latex = false}) {
  if (value.isNaN) return latex ? r'\mathrm{NaN}' : 'NaN';
  if (value.isInfinite) {
    return '${value < 0 ? '-' : ''}${latex ? r'\infty' : '∞'}';
  }
  if (value == 0) return '0';
  if (value.abs() < 0.01 || value.abs() >= 1e9) {
    return formatDisplayScientific(value, latex: latex);
  }
  return _trimFraction(value.toStringAsFixed(2));
}

/// MNA/KCL coefficients use three significant digits, preserving their scale.
String formatMatrixNumber(num value, {bool latex = true}) {
  if (!value.isFinite || value == 0) {
    return formatDisplayNumber(value, latex: latex);
  }
  final rounded = double.parse(value.toStringAsPrecision(3));
  if (rounded.abs() < 0.01 || rounded.abs() >= 1000) {
    return formatDisplayScientific(rounded, latex: latex);
  }
  return _trimFraction(rounded.toStringAsPrecision(3));
}

String formatDisplayComplex(
  num real,
  num imag, {
  bool matrix = false,
  bool latex = false,
}) {
  String part(num value) => matrix
      ? formatMatrixNumber(value, latex: latex)
      : formatDisplayNumber(value, latex: latex);
  final j = latex ? r'\mathrm{j}' : 'j';
  if (imag == 0) return part(real);
  if (real == 0) return '${imag < 0 ? '-' : ''}$j${part(imag.abs())}';
  return '${part(real)} ${imag < 0 ? '-' : '+'} $j${part(imag.abs())}';
}

/// Legacy step data includes already-formatted prose/formula strings. Normalize
/// decimal/scientific literals only, leaving node names, indices and IDs intact.
String formatDisplayText(
  String text, {
  bool latex = false,
  bool scientificOnly = false,
}) {
  // A numeric coefficient following j is a value, not part of a node name.
  text = text.replaceAllMapped(
    RegExp(r'(?<![A-Za-z0-9_])j(?=\d)'),
    (_) => 'j ',
  );
  return text.replaceAllMapped(
    RegExp(
      r'(?<![A-Za-z0-9_.])[-+]?(?:\d+\.\d+(?:[eE][-+]?\d+)?|\d+[eE][-+]?\d+)(?![\d.])',
    ),
    (match) {
      final token = match[0]!;
      if (scientificOnly && !token.toLowerCase().contains('e')) return token;
      final value = double.tryParse(token);
      if (value == null) return token;
      final formatted = formatDisplayNumber(value, latex: latex);
      return token.startsWith('+') && value >= 0 ? '+$formatted' : formatted;
    },
  );
}

extension DisplayNumber on num {
  String toDisplay() => formatDisplayNumber(this);
  String toDisplayScientific() => formatDisplayScientific(this);
}
