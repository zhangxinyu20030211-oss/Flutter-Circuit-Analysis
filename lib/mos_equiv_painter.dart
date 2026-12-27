import 'dart:math';
import 'package:flutter/material.dart';
import 'mos_symbol.dart';

enum MosEquivMode {
  cutoff,
  triode,
  deepTriode,
  saturation,
  smallSignal,
  smallSignalHF,
}

/// Standalone painter that draws [MOSFET symbol] ⇒ [Equivalent circuit].
///
/// Preferred canvas aspect ratio ≈ 2.2 : 1  (e.g. 300 × 136).
class MosEquivPainter extends CustomPainter {
  final bool isNmos;
  final MosEquivMode mode;
  final String valueLabel; // shown below component, e.g. "1.23 kΩ"

  const MosEquivPainter({
    required this.isNmos,
    required this.mode,
    this.valueLabel = '',
  });

  // ── colour palette ────────────────────────────────────────────────────────
  static const Color _mosCol = Color(0xFF3949AB); // indigo – MOS symbol
  static const Color _rCol = Color(0xFF2E7D32); // green  – resistor
  static const Color _iCol = Color(0xFFC62828); // red    – current source
  static const Color _ssCol = Color(0xFF00695C); // teal   – small-signal
  static const Color _wire = Color(0xFF37474F); // dark   – wires
  static const Color _ctrl = Color(0xFF6D4C41); // brown  – control arrow

  // ── entry point ──────────────────────────────────────────────────────────
  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    final bool hf = mode == MosEquivMode.smallSignalHF;
    final double mosRight = w * (hf ? 0.25 : 0.38);
    final double arrowCx = w * (hf ? 0.31 : 0.47);
    final double equivLeft = w * (hf ? 0.36 : 0.56);

    final Rect mosRect = Rect.fromLTRB(w * 0.02, h * 0.08, mosRight, h * 0.92);
    _drawMosLeft(canvas, mosRect);

    _drawImplies(canvas, Offset(arrowCx, h * 0.5), h * 0.18);

    final Rect eqRect = Rect.fromLTRB(equivLeft, h * 0.04, w * 0.99, h * 0.96);
    _drawEquiv(canvas, eqRect);
  }

  // ── MOS symbol (left panel) ───────────────────────────────────────────────
  void _drawMosLeft(Canvas canvas, Rect r) {
    drawMosSymbol(
      canvas,
      Rect.fromLTRB(r.left + 10, r.top, r.right - 8, r.bottom),
      isNmos: isNmos,
      gateAtCenter: false,
      color: _mosCol,
      strokeWidth: 1.6,
      fontSize: 10,
    );
  }

  void _drawImplies(Canvas canvas, Offset center, double size) {
    final Paint p = Paint()
      ..color = const Color(0xFF78909C)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final Paint fill = Paint()
      ..color = const Color(0xFF78909C)
      ..style = PaintingStyle.fill;

    final double hw = size * 0.9;
    final double hh = size * 0.55;

    // top bar
    canvas.drawLine(
      Offset(center.dx - hw, center.dy - hh * 0.5),
      Offset(center.dx, center.dy - hh * 0.5),
      p,
    );
    // bottom bar
    canvas.drawLine(
      Offset(center.dx - hw, center.dy + hh * 0.5),
      Offset(center.dx, center.dy + hh * 0.5),
      p,
    );
    // arrowhead
    final Path arr = Path()
      ..moveTo(center.dx + hw * 0.6, center.dy)
      ..lineTo(center.dx, center.dy - hh * 0.85)
      ..lineTo(center.dx, center.dy + hh * 0.85)
      ..close();
    canvas.drawPath(arr, fill);
  }

  // ── equivalent circuit (right panel) ─────────────────────────────────────
  void _drawEquiv(Canvas canvas, Rect r) {
    final double cx = r.left + r.width * 0.35;
    final double gx = r.right - r.width * 0.04;

    final Offset dPt = Offset(cx, r.top);
    final Offset sPt = Offset(cx, r.bottom);
    final Offset gPt = Offset(gx, r.center.dy);

    final double compH = r.height * 0.44;
    final double compW = r.width * 0.42;
    final Rect compR = Rect.fromCenter(
      center: Offset(cx, r.center.dy),
      width: compW,
      height: compH,
    );

    final Paint wirePaint = Paint()
      ..color = _wire
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // D-wire and S-wire (vertical, to/from component)
    if (mode != MosEquivMode.smallSignalHF) {
      canvas.drawLine(dPt, Offset(cx, compR.top), wirePaint);
      canvas.drawLine(Offset(cx, compR.bottom), sPt, wirePaint);
    }

    // ── component ──────────────────────────────────────────────────────────
    switch (mode) {
      case MosEquivMode.cutoff:
        _drawOpenCircuit(canvas, compR, _wire);

      case MosEquivMode.triode:
      case MosEquivMode.deepTriode:
        _vertZigzag(canvas, compR, _rCol);
        _controlArrow(canvas, gPt, Offset(compR.right, r.center.dy), _ctrl);
        _text(canvas, 'Vgs', Offset(gx + 3, r.center.dy - 8), _ctrl, 9);

      case MosEquivMode.saturation:
        _vertCurrentSource(canvas, compR, isNmos, _iCol);
        _controlArrow(canvas, gPt, Offset(compR.right, r.center.dy), _ctrl);
        _text(canvas, 'Vgs', Offset(gx + 3, r.center.dy - 8), _ctrl, 9);

      case MosEquivMode.smallSignal:
        _drawSmallSignal(canvas, r, cx, gx);
        _termLabels(canvas, r, dPt, sPt, gPt);
        return; // labels drawn inside _drawSmallSignal path

      case MosEquivMode.smallSignalHF:
        _drawSmallSignalHF(canvas, r, cx, gx);
        return; // all labels drawn inside _drawSmallSignalHF
    }

    // value label
    if (valueLabel.isNotEmpty) {
      _text(
        canvas,
        valueLabel,
        Offset(compR.left, compR.bottom + 4),
        const Color(0xFF555555),
        9,
      );
    }

    _termLabels(canvas, r, dPt, sPt, gPt);
  }

  // ── open circuit (cutoff) ────────────────────────────────────────────────
  void _drawOpenCircuit(Canvas canvas, Rect r, Color c) {
    final Paint p = Paint()
      ..color = c
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    // two small horizontal dashes with a gap
    final double mx = r.center.dx;
    final double cy = r.center.dy;
    canvas.drawLine(Offset(mx - 12, cy - 5), Offset(mx + 12, cy - 5), p);
    canvas.drawLine(Offset(mx - 12, cy + 5), Offset(mx + 12, cy + 5), p);
    _text(canvas, '∞', Offset(mx - 5, cy - 26), c, 13);
  }

  // ── vertical zigzag resistor ──────────────────────────────────────────────
  void _vertZigzag(Canvas canvas, Rect r, Color c) {
    final Paint p = Paint()
      ..color = c
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final double mx = r.center.dx;
    final double zw = r.width * 0.28; // narrower amplitude
    final double seg = r.height / 7.0; // 3 R-L pairs = 3 转折

    final Path path = Path()
      ..moveTo(mx, r.top)
      ..lineTo(mx + zw, r.top + 1 * seg)
      ..lineTo(mx - zw, r.top + 2 * seg)
      ..lineTo(mx + zw, r.top + 3 * seg)
      ..lineTo(mx - zw, r.top + 4 * seg)
      ..lineTo(mx + zw, r.top + 5 * seg)
      ..lineTo(mx - zw, r.top + 6 * seg)
      ..lineTo(mx, r.bottom);

    canvas.drawPath(path, p);
  }

  // ── vertical current source (circle + directional arrow) ─────────────────
  void _vertCurrentSource(Canvas canvas, Rect r, bool arrowDown, Color c) {
    final Paint stroke = Paint()
      ..color = c
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
    final Paint fill = Paint()
      ..color = c
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final Offset center = r.center;
    final double rad = min(r.width, r.height) * 0.46;
    canvas.drawCircle(center, rad, stroke);

    final double al = rad * 0.52;
    final double aw = rad * 0.28;

    if (arrowDown) {
      // shaft top→centre
      canvas.drawLine(
        Offset(center.dx, center.dy - al * 0.55),
        Offset(center.dx, center.dy + al - aw * 0.5),
        stroke,
      );
      // filled arrowhead pointing down
      final Path arr = Path()
        ..moveTo(center.dx, center.dy + al)
        ..lineTo(center.dx - aw, center.dy + al - aw * 1.1)
        ..lineTo(center.dx + aw, center.dy + al - aw * 1.1)
        ..close();
      canvas.drawPath(arr, fill);
    } else {
      canvas.drawLine(
        Offset(center.dx, center.dy + al * 0.55),
        Offset(center.dx, center.dy - al + aw * 0.5),
        stroke,
      );
      final Path arr = Path()
        ..moveTo(center.dx, center.dy - al)
        ..lineTo(center.dx - aw, center.dy - al + aw * 1.1)
        ..lineTo(center.dx + aw, center.dy - al + aw * 1.1)
        ..close();
      canvas.drawPath(arr, fill);
    }
  }

  // ── small-signal model: ro ∥ gm·Vgs ──────────────────────────────────────
  void _drawSmallSignal(Canvas canvas, Rect r, double cx, double gx) {
    final double spacing = r.width * 0.22;
    final double lx = cx - spacing * 0.5; // ro branch x
    final double rx = cx + spacing * 0.5; // VCCS branch x

    final Offset dL = Offset(lx, r.top);
    final Offset dR = Offset(rx, r.top);
    final Offset sL = Offset(lx, r.bottom);
    final Offset sR = Offset(rx, r.bottom);

    final Paint wire = Paint()
      ..color = _wire
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // D rail and S rail
    canvas.drawLine(dL, dR, wire);
    canvas.drawLine(sL, sR, wire);

    final double compH = r.height * 0.44;
    final double compW = spacing * 0.75;

    final Rect roRect = Rect.fromCenter(
      center: Offset(lx, r.center.dy),
      width: compW,
      height: compH,
    );
    final Rect vccsRect = Rect.fromCenter(
      center: Offset(rx, r.center.dy),
      width: compW * 1.1,
      height: compH * 0.72,
    );

    // ro wires
    canvas.drawLine(dL, Offset(lx, roRect.top), wire);
    canvas.drawLine(Offset(lx, roRect.bottom), sL, wire);
    // VCCS wires
    canvas.drawLine(dR, Offset(rx, vccsRect.top), wire);
    canvas.drawLine(Offset(rx, vccsRect.bottom), sR, wire);

    // ro (resistor)
    _vertZigzag(canvas, roRect, _rCol);
    _text(
      canvas,
      'ro',
      Offset(roRect.left - 14, roRect.center.dy - 5),
      _rCol,
      9,
    );

    // gm·Vgs (VCCS diamond)
    _vertVccs(canvas, vccsRect, isNmos, _ssCol);

    // G control dashed line
    final Offset gPt = Offset(gx, r.center.dy);
    _controlArrow(canvas, gPt, Offset(vccsRect.right, r.center.dy), _ctrl);
    _text(canvas, 'Vgs', Offset(gx + 3, r.center.dy - 8), _ctrl, 9);

    // labels
    final String dLbl = isNmos ? 'D' : 'S';
    final String sLbl = isNmos ? 'S' : 'D';
    _text(canvas, dLbl, Offset(dL.dx - 10, r.top - 1), _wire, 10, bold: true);
    _text(
      canvas,
      sLbl,
      Offset(sL.dx - 10, r.bottom - 11),
      _wire,
      10,
      bold: true,
    );
    _text(canvas, 'G', Offset(gx + 3, r.center.dy + 5), _wire, 10, bold: true);
    _dot(canvas, Offset((lx + rx) / 2, r.top), _wire);
    _dot(canvas, Offset((lx + rx) / 2, r.bottom), _wire);
    _dot(canvas, gPt, _ctrl);
  }

  // ── vertical VCCS (diamond) ───────────────────────────────────────────────
  void _vertVccs(
    Canvas canvas,
    Rect r,
    bool arrowDown,
    Color c, {
    bool showLabel = true,
  }) {
    final Paint p = Paint()
      ..color = c
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
    final Paint fill = Paint()
      ..color = c
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final Offset center = r.center;
    final double rx2 = r.width * 0.5;
    final double ry2 = r.height * 0.5;

    // diamond
    final Path diamond = Path()
      ..moveTo(center.dx, center.dy - ry2)
      ..lineTo(center.dx + rx2, center.dy)
      ..lineTo(center.dx, center.dy + ry2)
      ..lineTo(center.dx - rx2, center.dy)
      ..close();
    canvas.drawPath(diamond, p);

    // arrow shaft + head inside diamond
    final double al = ry2 * 0.55;
    final double aw = ry2 * 0.25;
    if (arrowDown) {
      canvas.drawLine(
        Offset(center.dx, center.dy - al),
        Offset(center.dx, center.dy + al - aw),
        p,
      );
      final Path arr = Path()
        ..moveTo(center.dx, center.dy + al)
        ..lineTo(center.dx - aw, center.dy + al - aw)
        ..lineTo(center.dx + aw, center.dy + al - aw)
        ..close();
      canvas.drawPath(arr, fill);
    } else {
      canvas.drawLine(
        Offset(center.dx, center.dy + al),
        Offset(center.dx, center.dy - al + aw),
        p,
      );
      final Path arr = Path()
        ..moveTo(center.dx, center.dy - al)
        ..lineTo(center.dx - aw, center.dy - al + aw)
        ..lineTo(center.dx + aw, center.dy - al + aw)
        ..close();
      canvas.drawPath(arr, fill);
    }

    // "gm·Vgs" label
    if (showLabel) {
      _text(
        canvas,
        'gm·Vgs',
        Offset(center.dx - rx2 - 2, center.dy + ry2 + 2),
        c,
        8,
      );
    }
  }

  // ── dashed control arrow ──────────────────────────────────────────────────
  void _controlArrow(Canvas canvas, Offset from, Offset to, Color c) {
    final Paint dash = Paint()
      ..color = c.withValues(alpha: 0.75)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    final double dx = to.dx - from.dx;
    final double dy = to.dy - from.dy;
    final double len = sqrt(dx * dx + dy * dy);
    if (len < 1) return;

    final int n = (len / 5.5).floor().clamp(2, 80);
    for (int i = 0; i < n; i++) {
      if (i.isEven) {
        final double t0 = i / n;
        final double t1 = (i + 0.55) / n;
        canvas.drawLine(
          Offset(from.dx + dx * t0, from.dy + dy * t0),
          Offset(from.dx + dx * t1, from.dy + dy * t1),
          dash,
        );
      }
    }
    // arrowhead
    final double angle = atan2(dy, dx);
    const double aLen = 6.0;
    const double aW = 3.0;
    final Path arr = Path()
      ..moveTo(to.dx, to.dy)
      ..lineTo(
        to.dx - aLen * cos(angle) + aW * sin(angle),
        to.dy - aLen * sin(angle) - aW * cos(angle),
      )
      ..lineTo(
        to.dx - aLen * cos(angle) - aW * sin(angle),
        to.dy - aLen * sin(angle) + aW * cos(angle),
      )
      ..close();
    canvas.drawPath(
      arr,
      Paint()
        ..color = c.withValues(alpha: 0.75)
        ..style = PaintingStyle.fill,
    );
  }

  // ── terminal labels & dots ─────────────────────────────────────────────────
  void _termLabels(Canvas canvas, Rect r, Offset dPt, Offset sPt, Offset gPt) {
    final String dLbl = isNmos ? 'D' : 'S';
    final String sLbl = isNmos ? 'S' : 'D';
    _text(canvas, dLbl, Offset(dPt.dx - 12, r.top - 2), _wire, 10, bold: true);
    _text(
      canvas,
      sLbl,
      Offset(sPt.dx - 12, r.bottom - 11),
      _wire,
      10,
      bold: true,
    );
    _text(canvas, 'G', Offset(gPt.dx + 3, gPt.dy + 3), _wire, 10, bold: true);
    _dot(canvas, dPt, _wire);
    _dot(canvas, sPt, _wire);
    _dot(canvas, gPt, _ctrl);
  }

  // ── high-frequency complete small-signal model ────────────────────────────
  /// Draws the complete MOS small-signal model (Razavi Fig. 2.39):
  ///   gm·Vgs VCCS ∥ ro  +  Cgd (G-D) + Cgs (G-S) + Cdb (D-B) + Csb (S-B)
  void _drawSmallSignalHF(Canvas canvas, Rect r, double cx, double gx) {
    // D is the upper rail for both devices; PMOS reverses only the source arrow.
    final dY = r.top + r.height * 0.30;
    final sY = r.top + r.height * 0.70;
    final gateX = r.left + r.width * 0.12;
    final gmX = r.left + r.width * 0.45;
    final roX = r.left + r.width * 0.68;
    final bulkCapX = r.left + r.width * 0.88;
    final midY = (dY + sY) / 2;
    const gap = 4.0;
    const plate = 7.0;
    const labelSize = 13.0;
    const capColor = Color(0xFF0D47A1);
    final wire = Paint()
      ..color = _wire
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke;
    final cap = Paint()
      ..color = capColor
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke;

    // The only G-D path is through Cgd, never a continuous wire.
    _horizCap(canvas, Offset(gateX, dY), Offset(gmX, dY), gap, plate, cap);
    canvas.drawLine(Offset(gmX, dY), Offset(bulkCapX, dY), wire);
    canvas.drawLine(Offset(gateX, sY), Offset(bulkCapX, sY), wire);
    _subscriptLabel(
      canvas,
      [('C', 'gd')],
      Offset((gateX + gmX) / 2 - 11, dY - 27),
      capColor,
      labelSize,
    );

    void verticalCap(double x, double from, double to, String label) {
      final middle = (from + to) / 2;
      canvas.drawLine(Offset(x, from), Offset(x, middle - gap), wire);
      canvas.drawLine(
        Offset(x - plate, middle - gap),
        Offset(x + plate, middle - gap),
        cap,
      );
      canvas.drawLine(
        Offset(x - plate, middle + gap),
        Offset(x + plate, middle + gap),
        cap,
      );
      canvas.drawLine(Offset(x, middle + gap), Offset(x, to), wire);
      _subscriptLabel(
        canvas,
        [('C', label)],
        Offset(x + plate + 4, middle - 8),
        capColor,
        labelSize,
      );
    }

    // Cgs: G-S. Cdb and Csb: D and S to the solver's AC reference.
    verticalCap(gateX, dY, sY, 'gs');
    final topGround = r.top + 12;
    final bottomGround = r.bottom - 12;
    verticalCap(bulkCapX, topGround, dY, 'db');
    verticalCap(bulkCapX, sY, bottomGround, 'sb');
    _drawGnd(canvas, Offset(bulkCapX, topGround), wire, up: true);
    _drawGnd(canvas, Offset(bulkCapX, bottomGround), wire);

    final gmRect = Rect.fromCenter(
      center: Offset(gmX, midY),
      width: 34,
      height: 48,
    );
    canvas.drawLine(Offset(gmX, dY), Offset(gmX, gmRect.top), wire);
    canvas.drawLine(Offset(gmX, gmRect.bottom), Offset(gmX, sY), wire);
    _vertVccs(canvas, gmRect, isNmos, _ssCol, showLabel: false);
    _subscriptLabel(
      canvas,
      [('g', 'm'), ('\u00b7', ''), ('v', isNmos ? 'gs' : 'sg')],
      Offset(gmRect.right + 5, midY - 8),
      _ssCol,
      labelSize,
    );

    final roRect = Rect.fromCenter(
      center: Offset(roX, midY),
      width: 24,
      height: 55,
    );
    canvas.drawLine(Offset(roX, dY), Offset(roX, roRect.top), wire);
    canvas.drawLine(Offset(roX, roRect.bottom), Offset(roX, sY), wire);
    _vertZigzag(canvas, roRect, _rCol);
    _subscriptLabel(
      canvas,
      [('r', 'o')],
      Offset(roRect.right + 5, midY - 8),
      _rCol,
      labelSize,
    );

    for (final point in [
      Offset(gateX, dY),
      Offset(gateX, sY),
      Offset(gmX, dY),
      Offset(gmX, sY),
      Offset(roX, dY),
      Offset(roX, sY),
      Offset(bulkCapX, dY),
      Offset(bulkCapX, sY),
    ]) {
      _dot(canvas, point, _wire);
    }
    _text(canvas, 'G', Offset(gateX - 5, dY - 19), _wire, 11, bold: true);
    _text(canvas, 'D', Offset(roX - 5, dY - 19), _wire, 11, bold: true);
    _text(canvas, 'S', Offset(roX - 5, sY + 5), _wire, 11, bold: true);
    _text(
      canvas,
      isNmos ? '+' : '-',
      Offset(gateX - 19, dY + 8),
      _ctrl,
      12,
      bold: true,
    );
    _text(
      canvas,
      isNmos ? '-' : '+',
      Offset(gateX - 19, sY - 22),
      _ctrl,
      12,
      bold: true,
    );
    _subscriptLabel(
      canvas,
      [('v', isNmos ? 'gs' : 'sg')],
      Offset(gateX - 40, midY - 8),
      _ctrl,
      labelSize,
    );
  }

  /// Horizontal capacitor symbol from [from] to [to] (same y).
  void _horizCap(
    Canvas canvas,
    Offset from,
    Offset to,
    double cpG,
    double cpL,
    Paint p,
  ) {
    final Offset mid = Offset((from.dx + to.dx) * 0.5, from.dy);
    canvas.drawLine(from, Offset(mid.dx - cpG, mid.dy), p);
    canvas.drawLine(
      Offset(mid.dx - cpG, mid.dy - cpL),
      Offset(mid.dx - cpG, mid.dy + cpL),
      p,
    );
    canvas.drawLine(
      Offset(mid.dx + cpG, mid.dy - cpL),
      Offset(mid.dx + cpG, mid.dy + cpL),
      p,
    );
    canvas.drawLine(Offset(mid.dx + cpG, mid.dy), to, p);
  }

  /// Three-bar earth / GND symbol at [pos].
  /// [up] true → bars extend toward smaller y (GND bus is above the wire end).
  void _drawGnd(Canvas canvas, Offset pos, Paint p, {bool up = false}) {
    const double w1 = 7.0, w2 = 4.5, w3 = 2.0;
    final double d = up ? -3.5 : 3.5;
    canvas.drawLine(
      Offset(pos.dx - w1, pos.dy),
      Offset(pos.dx + w1, pos.dy),
      p,
    );
    canvas.drawLine(
      Offset(pos.dx - w2, pos.dy + d),
      Offset(pos.dx + w2, pos.dy + d),
      p,
    );
    canvas.drawLine(
      Offset(pos.dx - w3, pos.dy + d * 2),
      Offset(pos.dx + w3, pos.dy + d * 2),
      p,
    );
  }

  // ── helpers ───────────────────────────────────────────────────────────────
  void _subscriptLabel(
    Canvas canvas,
    List<(String, String)> parts,
    Offset pos,
    Color color,
    double size,
  ) {
    var x = pos.dx;
    for (final (base, subscript) in parts) {
      for (final (text, fontSize, yOffset) in [
        (base, size, 0.0),
        (subscript, size * 0.72, size * 0.34),
      ]) {
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(
              color: color,
              fontSize: fontSize,
              fontFamily: 'monospace',
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        painter.paint(canvas, Offset(x, pos.dy + yOffset));
        x += painter.width;
      }
    }
  }

  void _dot(Canvas canvas, Offset pos, Color c) {
    canvas.drawCircle(
      pos,
      2.8,
      Paint()
        ..color = c
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
  }

  void _text(
    Canvas canvas,
    String text,
    Offset pos,
    Color c,
    double size, {
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: c,
          fontSize: size,
          fontWeight: bold ? FontWeight.bold : FontWeight.w500,
          fontFamily: 'monospace',
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(MosEquivPainter old) =>
      old.isNmos != isNmos || old.mode != mode || old.valueLabel != valueLabel;
}
