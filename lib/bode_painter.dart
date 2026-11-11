import 'display_number_format.dart';
import 'dart:math';
import 'package:flutter/material.dart';

/// Draws a two-panel Bode plot (gain dB / phase deg) from AC sweep data.
///
/// Each entry in [data] must have keys:
///   'freq'     : double  (Hz)
///   'gainDb'   : double  (dB)
///   'phaseDeg' : double  (degrees)
class BodePainter extends CustomPainter {
  const BodePainter({
    required this.data,
    this.f3dB,
    this.fMin = 10.0,
    this.fMax = 10e6,
  });

  final List<Map<String, dynamic>> data;
  final double? f3dB;
  final double fMin;
  final double fMax;

  // ── layout ──────────────────────────────────────────────────────────────
  static const double _leftPad = 78.0;
  static const double _rightPad = 16.0;
  static const double _topPad = 12.0;
  static const double _midGap = 28.0;
  static const double _botPad = 28.0;

  // ── colours ─────────────────────────────────────────────────────────────
  static const Color _gainColor = Color(0xFF1565C0);
  static const Color _phaseColor = Color(0xFF2E7D32);
  static const Color _gridColor = Color(0xFFE5E7EB);
  static const Color _axisColor = Color(0xFF6B7280);
  static const Color _f3dbColor = Color(0xFFEF4444);
  static const Color _labelColor = Color(0xFF374151);

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;

    final double panelH = (size.height - _topPad - _midGap - _botPad) / 2;
    final double plotW = size.width - _leftPad - _rightPad;

    final Rect gainRect = Rect.fromLTWH(_leftPad, _topPad, plotW, panelH);
    final Rect phaseRect = Rect.fromLTWH(
      _leftPad,
      _topPad + panelH + _midGap,
      plotW,
      panelH,
    );

    _drawPanel(canvas, gainRect, phaseRect, size, plotW, panelH);
  }

  void _drawPanel(
    Canvas canvas,
    Rect gainRect,
    Rect phaseRect,
    Size size,
    double plotW,
    double panelH,
  ) {
    // ── Determine data ranges ────────────────────────────────────────────
    double gainMin = double.infinity, gainMax = double.negativeInfinity;
    double phaseMin = double.infinity, phaseMax = double.negativeInfinity;
    for (final pt in data) {
      final double g = (pt['gainDb'] as num).toDouble();
      final double p = (pt['phaseDeg'] as num).toDouble();
      if (g < gainMin) gainMin = g;
      if (g > gainMax) gainMax = g;
      if (p < phaseMin) phaseMin = p;
      if (p > phaseMax) phaseMax = p;
    }
    // Nice gain axis
    // Nice gain axis, but avoid an over-compressed plot when high-frequency gain
    // falls extremely low.
    final double rawGainMax = gainMax;
    final double rawGainMin = gainMin;

    gainMax = (rawGainMax / 10).ceil() * 10.0 + 10;

    // Show at most about 60 dB vertical span for readability.
    final double desiredGainMin = gainMax - 60.0;
    gainMin = max((rawGainMin / 10).floor() * 10.0 - 10, desiredGainMin);
    // Nice phase axis
    phaseMin = (phaseMin / 45).floor() * 45.0 - 10;
    phaseMax = (phaseMax / 45).ceil() * 45.0 + 10;

    final double logFMin = log(fMin) / ln10;
    final double logFMax = log(fMax) / ln10;

    // ── coordinate helpers ───────────────────────────────────────────────
    double freqToX(double f, Rect r) {
      final double lf = log(f) / ln10;
      return r.left + (lf - logFMin) / (logFMax - logFMin) * r.width;
    }

    double gainToY(double g, Rect r) =>
        r.bottom - (g - gainMin) / (gainMax - gainMin) * r.height;

    double phaseToY(double p, Rect r) =>
        r.bottom - (p - phaseMin) / (phaseMax - phaseMin) * r.height;

    // ── Paint setup ──────────────────────────────────────────────────────
    final gridPaint = Paint()
      ..color = _gridColor
      ..strokeWidth = 0.8;
    final axisPaint = Paint()
      ..color = _axisColor
      ..strokeWidth = 1.2;
    final gainPaint = Paint()
      ..color = _gainColor
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;
    final phasePaint = Paint()
      ..color = _phaseColor
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;
    final f3dbPaint = Paint()
      ..color = _f3dbColor
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    const ts = TextStyle(fontSize: 10, color: _labelColor);
    const tsTitle = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      color: _labelColor,
    );

    // ── Helper: draw labelled tick ───────────────────────────────────────
    void drawXTick(Canvas c, double f, Rect r) {
      final double x = freqToX(f, r);
      c.drawLine(Offset(x, r.bottom), Offset(x, r.bottom + 4), axisPaint);
      final String label = f >= 1e6
          ? '${(f / 1e6).toDisplay()}M'
          : f >= 1e3
          ? '${(f / 1e3).toDisplay()}k'
          : f.toDisplay();
      _drawText(c, label, Offset(x, r.bottom + 6), ts, align: TextAlign.center);
    }

    void drawYTick(
      Canvas c,
      double val,
      Rect r, {
      required double Function(double, Rect) toY,
      String suffix = '',
    }) {
      final double y = toY(val, r);
      if (y < r.top - 2 || y > r.bottom + 2) return;
      c.drawLine(Offset(r.left - 4, y), Offset(r.left, y), axisPaint);
      c.drawLine(Offset(r.left, y), Offset(r.right, y), gridPaint);
      _drawText(
        c,
        '${val.toDisplay()}$suffix',
        Offset(r.left - 10, y),
        ts,
        align: TextAlign.right,
      );
    }

    // ── Draw panels ──────────────────────────────────────────────────────
    for (final r in [gainRect, phaseRect]) {
      // background
      canvas.drawRect(
        r,
        Paint()
          ..color = const Color(0xFFF8FAFC)
          ..style = PaintingStyle.fill,
      );
      // border
      canvas.drawRect(
        r,
        Paint()
          ..color = const Color(0xFFE2E8F0)
          ..strokeWidth = 1.0
          ..style = PaintingStyle.stroke,
      );

      // x-grid: one vertical line per decade and half-decade
      for (int dec = 1; dec <= 7; dec++) {
        for (final mult in [1.0, 2.0, 5.0]) {
          final double f = pow(10.0, dec.toDouble()) * mult;
          if (f < fMin || f > fMax) continue;
          final double x = freqToX(f, r);
          canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom), gridPaint);
        }
      }
    }

    // ── Gain Y ticks ─────────────────────────────────────────────────────
    for (double g = (gainMin / 10).ceil() * 10.0; g <= gainMax; g += 10.0) {
      drawYTick(canvas, g, gainRect, toY: gainToY, suffix: ' dB');
    }

    // ── Phase Y ticks ────────────────────────────────────────────────────
    for (double p = (phaseMin / 45).ceil() * 45.0; p <= phaseMax; p += 45.0) {
      drawYTick(canvas, p, phaseRect, toY: phaseToY, suffix: '°');
    }

    // ── X ticks (bottom of phase panel only) ─────────────────────────────
    for (int dec = 1; dec <= 7; dec++) {
      for (final mult in [1.0, 2.0, 5.0]) {
        final double f = pow(10.0, dec.toDouble()) * mult;
        if (f < fMin || f > fMax) continue;
        drawXTick(canvas, f, phaseRect);
      }
    }

    // ── Axis labels ───────────────────────────────────────────────────────
    _drawText(
      canvas,
      'Gain (dB)',
      Offset(_leftPad - 72, gainRect.top + gainRect.height / 2),
      tsTitle,
      rotated: true,
    );
    _drawText(
      canvas,
      'Phase (°)',
      Offset(_leftPad - 72, phaseRect.top + phaseRect.height / 2),
      tsTitle,
      rotated: true,
    );
    _drawText(
      canvas,
      'Frequency (Hz)',
      Offset(_leftPad + plotW / 2, phaseRect.bottom + 16),
      tsTitle,
      align: TextAlign.center,
    );

    // ── Plot gain curve ──────────────────────────────────────────────────
    final gainPath = Path();
    bool firstGain = true;
    for (final pt in data) {
      final double f = (pt['freq'] as num).toDouble();
      final double g = (pt['gainDb'] as num).toDouble();
      final double x = freqToX(f, gainRect);
      final double y = gainToY(
        g,
        gainRect,
      ).clamp(gainRect.top, gainRect.bottom);
      if (firstGain) {
        gainPath.moveTo(x, y);
        firstGain = false;
      } else {
        gainPath.lineTo(x, y);
      }
    }
    canvas.drawPath(gainPath, gainPaint);

    // ── Plot phase curve ─────────────────────────────────────────────────
    final phasePath = Path();
    bool firstPhase = true;
    for (final pt in data) {
      final double f = (pt['freq'] as num).toDouble();
      final double p = (pt['phaseDeg'] as num).toDouble();
      final double x = freqToX(f, phaseRect);
      final double y = phaseToY(
        p,
        phaseRect,
      ).clamp(phaseRect.top, phaseRect.bottom);
      if (firstPhase) {
        phasePath.moveTo(x, y);
        firstPhase = false;
      } else {
        phasePath.lineTo(x, y);
      }
    }
    canvas.drawPath(phasePath, phasePaint);

    // ── -3 dB marker ─────────────────────────────────────────────────────
    if (f3dB != null && f3dB! >= fMin && f3dB! <= fMax) {
      final double xMark = freqToX(f3dB!, gainRect);
      // Vertical dashed line on gain panel
      _drawDashed(
        canvas,
        Offset(xMark, gainRect.top),
        Offset(xMark, gainRect.bottom),
        f3dbPaint,
      );
      // Vertical dashed line on phase panel
      _drawDashed(
        canvas,
        Offset(freqToX(f3dB!, phaseRect), phaseRect.top),
        Offset(freqToX(f3dB!, phaseRect), phaseRect.bottom),
        f3dbPaint,
      );

      // Label on gain panel
      final String fLabel = f3dB! >= 1e6
          ? '${(f3dB! / 1e6).toDisplay()} MHz'
          : f3dB! >= 1e3
          ? '${(f3dB! / 1e3).toDisplay()} kHz'
          : '${f3dB!.toDisplay()} Hz';
      _drawText(
        canvas,
        '−3 dB\n$fLabel',
        Offset(xMark + 3, gainRect.top + 4),
        const TextStyle(
          fontSize: 9,
          color: _f3dbColor,
          fontWeight: FontWeight.w600,
        ),
      );
    }
  }

  static void _drawDashed(Canvas canvas, Offset p1, Offset p2, Paint paint) {
    const double dashLen = 4.0, gapLen = 3.0;
    final double dx = p2.dx - p1.dx, dy = p2.dy - p1.dy;
    final double len = sqrt(dx * dx + dy * dy);
    final double ux = dx / len, uy = dy / len;
    double d = 0;
    bool drawing = true;
    while (d < len) {
      final double seg = drawing ? dashLen : gapLen;
      final double end = (d + seg).clamp(0.0, len);
      if (drawing) {
        canvas.drawLine(
          Offset(p1.dx + ux * d, p1.dy + uy * d),
          Offset(p1.dx + ux * end, p1.dy + uy * end),
          paint,
        );
      }
      d += seg;
      drawing = !drawing;
    }
  }

  static void _drawText(
    Canvas canvas,
    String text,
    Offset pos,
    TextStyle style, {
    TextAlign align = TextAlign.left,
    bool rotated = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: align,
    )..layout(minWidth: 0, maxWidth: 80);

    if (rotated) {
      canvas.save();
      canvas.translate(pos.dx + tp.height / 2, pos.dy);
      canvas.rotate(-pi / 2);
      tp.paint(canvas, Offset(-tp.width / 2, 0));
      canvas.restore();
    } else {
      double dx = 0;
      if (align == TextAlign.center) dx = -tp.width / 2;
      if (align == TextAlign.right) dx = -tp.width;
      tp.paint(canvas, Offset(pos.dx + dx, pos.dy - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(BodePainter oldDelegate) =>
      data != oldDelegate.data || f3dB != oldDelegate.f3dB;
}
