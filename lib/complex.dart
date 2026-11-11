import 'dart:math';
import 'display_number_format.dart';

/// Parse a numeric string with optional SI suffix.
/// Supports: G(1e9) M(1e6) k/K(1e3) m(1e-3) u/µ(1e-6) n(1e-9) p(1e-12)
double? parseVal(String s) {
  s = s.trim();
  if (s.isEmpty) return null;
  final plain = double.tryParse(s);
  if (plain != null) return plain;
  if (s.length < 2) return null;
  final num = double.tryParse(s.substring(0, s.length - 1));
  if (num == null) return null;
  switch (s[s.length - 1]) {
    case 'G':
    case 'g':
      return num * 1e9;
    case 'M':
      return num * 1e6;
    case 'k':
    case 'K':
      return num * 1e3;
    case 'm':
      return num * 1e-3;
    case 'u':
    case 'U':
    case 'µ':
    case 'μ':
      return num * 1e-6;
    case 'n':
    case 'N':
      return num * 1e-9;
    case 'p':
    case 'P':
      return num * 1e-12;
    default:
      return null;
  }
}

class Complex {
  final double real;
  final double imag;
  const Complex(this.real, this.imag);

  double get re => real;
  double get im => imag;

  Complex operator +(Complex o) => Complex(real + o.real, imag + o.imag);
  Complex operator -(Complex o) => Complex(real - o.real, imag - o.imag);
  Complex operator -() => Complex(-real, -imag);

  Complex operator *(Complex o) =>
      Complex(real * o.real - imag * o.imag, real * o.imag + imag * o.real);

  Complex operator /(Complex o) {
    final denom = o.real * o.real + o.imag * o.imag;
    if (denom == 0 || denom.isNaN) {
      return const Complex(double.infinity, double.infinity);
    }
    return Complex(
      (real * o.real + imag * o.imag) / denom,
      (imag * o.real - real * o.imag) / denom,
    );
  }

  Complex scale(double k) => Complex(real * k, imag * k);

  Complex conj() => Complex(real, -imag);

  bool get isZero => real == 0.0 && imag == 0.0;
  bool get isInfinite => real.isInfinite || imag.isInfinite;
  bool get isNaN => real.isNaN || imag.isNaN;

  Complex reciprocal() {
    if (isInfinite) return const Complex(0, 0);
    if (isZero) return const Complex(double.infinity, double.infinity);
    final denom = real * real + imag * imag;
    if (denom == 0) return const Complex(double.infinity, double.infinity);
    return Complex(real / denom, -imag / denom);
  }

  double magnitude() => sqrt(real * real + imag * imag);
  double phaseRad() => atan2(imag, real);
  double angleDeg() => phaseRad() * 180 / pi;

  static Complex fromPolar(double mag, double rad) {
    if (mag.isNaN || rad.isNaN) return const Complex(double.nan, double.nan);
    if (mag.isInfinite) return const Complex(double.infinity, double.infinity);
    return Complex(mag * cos(rad), mag * sin(rad));
  }

  static Complex complexPower(Complex v, Complex i) => v * i.conj();

  String toPrettyString({int digits = 3}) {
    return formatDisplayComplex(real, imag);
  }

  String toPolarString({int magDigits = 3, int angDigits = 2}) {
    final mag = formatDisplayNumber(magnitude());
    final ang = formatDisplayNumber(angleDeg());
    return '$mag ∠ $ang°';
  }

  @override
  String toString() => formatDisplayComplex(real, imag);
}
