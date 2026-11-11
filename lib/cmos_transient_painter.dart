import 'display_number_format.dart';
import 'package:flutter/material.dart';

class CmosTransientPainter extends CustomPainter {
  final List<Map<String, double>> waveform;
  final double vdd;

  const CmosTransientPainter({required this.waveform, required this.vdd});

  static const double _padL = 50.0;
  static const double _padR = 18.0;
  static const double _padT = 20.0;
  static const double _padB = 38.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (waveform.isEmpty) return;

    final double tMin = waveform.first['t']!;
    final double tMax = waveform.last['t']!;
    final double vMin = 0.0;
    final double vMax = vdd;
    if (tMax <= tMin || vMax <= vMin) return;

    final double w = size.width - _padL - _padR;
    final double h = size.height - _padT - _padB;

    Offset toCanvas(double t, double v) {
      final double x = _padL + (t - tMin) / (tMax - tMin) * w;
      final double y = _padT + h - (v - vMin) / (vMax - vMin) * h;
      return Offset(x, y);
    }

    // ── Grid ─────────────────────────────────────────────────────────────
    final gridPaint = Paint()
      ..color = const Color(0xFFE5E7EB)
      ..strokeWidth = 0.5;

    const int gridV = 5;
    const int gridT = 5;

    for (int i = 0; i <= gridV; i++) {
      final double y = _padT + h * i / gridV;
      canvas.drawLine(Offset(_padL, y), Offset(_padL + w, y), gridPaint);
      final double v = vMax * (gridV - i) / gridV;
      _text(
        canvas,
        v.toDisplay(),
        Offset(_padL - 4, y - 5),
        align: TextAlign.right,
      );
    }

    for (int i = 0; i <= gridT; i++) {
      final double x = _padL + w * i / gridT;
      canvas.drawLine(Offset(x, _padT), Offset(x, _padT + h), gridPaint);
      final double t = tMin + (tMax - tMin) * i / gridT;
      final String label = t < 1e-3
          ? '${(t * 1e6).toDisplay()} μs'
          : '${(t * 1e3).toDisplay()} ms';
      _text(canvas, label, Offset(x, _padT + h + 4), align: TextAlign.center);
    }

    // ── Axes ─────────────────────────────────────────────────────────────
    final axisPaint = Paint()
      ..color = Colors.black87
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(_padL, _padT), Offset(_padL, _padT + h), axisPaint);
    canvas.drawLine(
      Offset(_padL, _padT + h),
      Offset(_padL + w, _padT + h),
      axisPaint,
    );

    // Axis labels
    _text(
      canvas,
      'V',
      Offset(_padL - 4, _padT - 14),
      align: TextAlign.right,
      bold: true,
    );
    _text(
      canvas,
      't',
      Offset(_padL + w + 4, _padT + h + 1),
      align: TextAlign.left,
      bold: true,
    );

    // ── Waveforms ─────────────────────────────────────────────────────────
    _drawTrace(canvas, waveform, 'vin', toCanvas, const Color(0xFF3B82F6));
    _drawTrace(canvas, waveform, 'vout', toCanvas, const Color(0xFFEF4444));

    // ── Legend ────────────────────────────────────────────────────────────
    _legendItem(
      canvas,
      Offset(_padL + 8, _padT + 6),
      'Vin',
      const Color(0xFF3B82F6),
    );
    _legendItem(
      canvas,
      Offset(_padL + 68, _padT + 6),
      'Vout',
      const Color(0xFFEF4444),
    );
  }

  void _drawTrace(
    Canvas canvas,
    List<Map<String, double>> data,
    String yKey,
    Offset Function(double, double) toCanvas,
    Color color,
  ) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    bool first = true;
    for (final p in data) {
      final Offset pt = toCanvas(p['t']!, p[yKey]!);
      if (first) {
        path.moveTo(pt.dx, pt.dy);
        first = false;
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    canvas.drawPath(path, paint);
  }

  void _legendItem(Canvas canvas, Offset pos, String label, Color color) {
    canvas.drawLine(
      pos,
      Offset(pos.dx + 20, pos.dy),
      Paint()
        ..color = color
        ..strokeWidth = 2,
    );
    _text(
      canvas,
      label,
      Offset(pos.dx + 24, pos.dy - 5),
      align: TextAlign.left,
    );
  }

  void _text(
    Canvas canvas,
    String text,
    Offset pos, {
    TextAlign align = TextAlign.left,
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: Colors.black87,
          fontSize: 10,
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      textAlign: align,
      textDirection: TextDirection.ltr,
    )..layout();

    double dx = pos.dx;
    if (align == TextAlign.right) dx -= tp.width;
    if (align == TextAlign.center) dx -= tp.width / 2;

    tp.paint(canvas, Offset(dx, pos.dy));
  }

  @override
  bool shouldRepaint(covariant CmosTransientPainter old) =>
      old.waveform != waveform || old.vdd != vdd;
}

/// Four-trace painter for MOS Differential Pair transient.
/// Expects waveform entries with keys: 't', 'vinp', 'vinn', 'vout1', 'vout2'.
class DiffPairTransientPainter extends CustomPainter {
  final List<Map<String, double>> waveform;
  final double vdd;

  const DiffPairTransientPainter({required this.waveform, required this.vdd});

  static const double _padL = 50.0;
  static const double _padR = 18.0;
  static const double _padT = 20.0;
  static const double _padB = 38.0;

  static const _traceSpecs = [
    _TraceSpec('vinp', Color(0xFF3B82F6), 'Vinp'), // blue
    _TraceSpec('vinn', Color(0xFF94A3B8), 'Vinn'), // slate (DC line)
    _TraceSpec('vout1', Color(0xFFEF4444), 'Vout1'), // red  (inverted)
    _TraceSpec('vout2', Color(0xFF22C55E), 'Vout2'), // green (in-phase)
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (waveform.isEmpty) return;

    final double tMin = waveform.first['t']!;
    final double tMax = waveform.last['t']!;
    if (tMax <= tMin || vdd <= 0) return;

    final double w = size.width - _padL - _padR;
    final double h = size.height - _padT - _padB;

    Offset toCanvas(double t, double v) {
      final double x = _padL + (t - tMin) / (tMax - tMin) * w;
      final double y = _padT + h - v / vdd * h;
      return Offset(x, y);
    }

    // ── Grid ───────────────────────────────────────────────────────────────
    final gridPaint = Paint()
      ..color = const Color(0xFFE5E7EB)
      ..strokeWidth = 0.5;

    const int gridV = 5;
    const int gridT = 5;

    for (int i = 0; i <= gridV; i++) {
      final double y = _padT + h * i / gridV;
      canvas.drawLine(Offset(_padL, y), Offset(_padL + w, y), gridPaint);
      final double v = vdd * (gridV - i) / gridV;
      _text(
        canvas,
        v.toDisplay(),
        Offset(_padL - 4, y - 5),
        align: TextAlign.right,
      );
    }

    for (int i = 0; i <= gridT; i++) {
      final double x = _padL + w * i / gridT;
      canvas.drawLine(Offset(x, _padT), Offset(x, _padT + h), gridPaint);
      final double t = tMin + (tMax - tMin) * i / gridT;
      final String label = t < 1e-3
          ? '${(t * 1e6).toDisplay()} μs'
          : '${(t * 1e3).toDisplay()} ms';
      _text(canvas, label, Offset(x, _padT + h + 4), align: TextAlign.center);
    }

    // ── Axes ───────────────────────────────────────────────────────────────
    final axisPaint = Paint()
      ..color = Colors.black87
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(_padL, _padT), Offset(_padL, _padT + h), axisPaint);
    canvas.drawLine(
      Offset(_padL, _padT + h),
      Offset(_padL + w, _padT + h),
      axisPaint,
    );

    _text(
      canvas,
      'V',
      Offset(_padL - 4, _padT - 14),
      align: TextAlign.right,
      bold: true,
    );
    _text(
      canvas,
      't',
      Offset(_padL + w + 4, _padT + h + 1),
      align: TextAlign.left,
      bold: true,
    );

    // ── Traces ─────────────────────────────────────────────────────────────
    for (final spec in _traceSpecs) {
      _drawTrace(canvas, waveform, spec.key, toCanvas, spec.color);
    }

    // ── Legend ─────────────────────────────────────────────────────────────
    double lx = _padL + 8;
    for (final spec in _traceSpecs) {
      _legendItem(canvas, Offset(lx, _padT + 6), spec.label, spec.color);
      lx += 58;
    }
  }

  void _drawTrace(
    Canvas canvas,
    List<Map<String, double>> data,
    String yKey,
    Offset Function(double, double) toCanvas,
    Color color,
  ) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    bool first = true;
    for (final p in data) {
      final v = p[yKey];
      if (v == null) continue;
      final Offset pt = toCanvas(p['t']!, v);
      if (first) {
        path.moveTo(pt.dx, pt.dy);
        first = false;
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    canvas.drawPath(path, paint);
  }

  void _legendItem(Canvas canvas, Offset pos, String label, Color color) {
    canvas.drawLine(
      pos,
      Offset(pos.dx + 16, pos.dy),
      Paint()
        ..color = color
        ..strokeWidth = 2,
    );
    _text(
      canvas,
      label,
      Offset(pos.dx + 20, pos.dy - 5),
      align: TextAlign.left,
    );
  }

  void _text(
    Canvas canvas,
    String text,
    Offset pos, {
    TextAlign align = TextAlign.left,
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: Colors.black87,
          fontSize: 10,
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      textAlign: align,
      textDirection: TextDirection.ltr,
    )..layout();

    double dx = pos.dx;
    if (align == TextAlign.right) dx -= tp.width;
    if (align == TextAlign.center) dx -= tp.width / 2;

    tp.paint(canvas, Offset(dx, pos.dy));
  }

  @override
  bool shouldRepaint(covariant DiffPairTransientPainter old) =>
      old.waveform != waveform || old.vdd != vdd;
}

class _TraceSpec {
  final String key;
  final Color color;
  final String label;
  const _TraceSpec(this.key, this.color, this.label);
}
