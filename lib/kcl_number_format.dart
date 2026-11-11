/// Formats equation coefficients without rounding small conductances to zero.
/// Scientific notation carries the scale explicitly; SI prefixes are reserved
/// for component labels where a unit is displayed alongside the value.
String formatKclNumber(double value) {
  if (value == 0) return '0';
  if (value.isNaN) return r'\mathrm{NaN}';
  if (value.isInfinite) return value < 0 ? r'-\infty' : r'\infty';

  String trimFraction(String text) => text.contains('.')
      ? text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')
      : text;

  if (value.abs() < 0.001 || value.abs() >= 1000) {
    final parts = value.toStringAsExponential(2).split('e');
    return '${trimFraction(parts.first)} \\times 10^{${int.parse(parts.last)}}';
  }
  return trimFraction(value.toStringAsPrecision(3));
}
