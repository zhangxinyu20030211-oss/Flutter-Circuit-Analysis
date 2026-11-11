import 'display_number_format.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import 'transient_simulation.dart';

/// Shared colour palette for transient waveform traces and the clickable legend.
/// Index is stable per-key across all filter views so colours never jump.
const List<Color> kWaveformPalette = [
  Color(0xFF1565C0), // blue
  Color(0xFFE65100), // deep-orange
  Color(0xFF2E7D32), // green
  Color(0xFF6A1B9A), // purple
  Color(0xFFC62828), // red
  Color(0xFF00695C), // teal
  Color(0xFF4E342E), // brown
  Color(0xFF283593), // indigo
];

class VinVoutPainter extends CustomPainter {
  final List<Map<String, dynamic>> data;

  VinVoutPainter(this.data);

  @override
  void paint(Canvas canvas, Size size) {
    if (data.length < 2) return;

    const padding = 34.0;
    final w = size.width - padding * 2;
    final h = size.height - padding * 2;

    final axisPaint = Paint()
      ..color = Colors.black
      ..strokeWidth = 1;

    final gridPaint = Paint()
      ..color = Colors.grey.withOpacity(0.25)
      ..strokeWidth = 0.7;

    final linePaint = Paint()
      ..color = Colors.orange
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;

    double minVin = (data.first['vin'] as num).toDouble();
    double maxVin = (data.first['vin'] as num).toDouble();
    double minVout = (data.first['vout'] as num).toDouble();
    double maxVout = (data.first['vout'] as num).toDouble();

    for (final d in data) {
      final vin = (d['vin'] as num).toDouble();
      final vout = (d['vout'] as num).toDouble();

      minVin = min(minVin, vin);
      maxVin = max(maxVin, vin);
      minVout = min(minVout, vout);
      maxVout = max(maxVout, vout);
    }

    if ((maxVin - minVin).abs() < 1e-9) {
      maxVin = minVin + 1;
    }
    if ((maxVout - minVout).abs() < 1e-9) {
      maxVout = minVout + 1;
    }

    Offset mapPoint(double vin, double vout) {
      final x = padding + (vin - minVin) / (maxVin - minVin) * w;
      final y = padding + h - (vout - minVout) / (maxVout - minVout) * h;
      return Offset(x, y);
    }

    for (int i = 0; i <= 5; i++) {
      final t = i / 5.0;

      final x = padding + t * w;
      final y = padding + h - t * h;

      canvas.drawLine(Offset(x, padding), Offset(x, padding + h), gridPaint);

      canvas.drawLine(Offset(padding, y), Offset(padding + w, y), gridPaint);

      final vinLabel = minVin + t * (maxVin - minVin);
      final voutLabel = minVout + t * (maxVout - minVout);

      _drawText(canvas, vinLabel.toDisplay(), Offset(x - 10, padding + h + 6));

      _drawText(canvas, voutLabel.toDisplay(), Offset(4, y - 6));
    }

    canvas.drawLine(
      Offset(padding, padding),
      Offset(padding, padding + h),
      axisPaint,
    );
    canvas.drawLine(
      Offset(padding, padding + h),
      Offset(padding + w, padding + h),
      axisPaint,
    );

    final path = Path();

    for (int i = 0; i < data.length; i++) {
      final vin = (data[i]['vin'] as num).toDouble();
      final vout = (data[i]['vout'] as num).toDouble();
      final p = mapPoint(vin, vout);

      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        final prevVin = (data[i - 1]['vin'] as num).toDouble();
        final prevVout = (data[i - 1]['vout'] as num).toDouble();
        final prev = mapPoint(prevVin, prevVout);

        final mid = Offset((prev.dx + p.dx) / 2, (prev.dy + p.dy) / 2);

        path.quadraticBezierTo(prev.dx, prev.dy, mid.dx, mid.dy);
      }
    }

    canvas.drawPath(path, linePaint);

    for (int i = 0; i < data.length; i++) {
      final vin = (data[i]['vin'] as num).toDouble();
      final vout = (data[i]['vout'] as num).toDouble();
      final region = (data[i]['region'] ?? '').toString();

      final p = mapPoint(vin, vout);

      final pointPaint = Paint()
        ..style = PaintingStyle.fill
        ..color = _regionColor(region);

      canvas.drawCircle(p, 3.2, pointPaint);
    }

    _drawLegend(canvas, Offset(padding, 6));

    _drawText(canvas, 'Vin', Offset(padding + w - 18, padding + h + 20));
    _drawText(canvas, 'Vout', Offset(4, padding - 18));
  }

  // QN/QP combined region colors (CMOS-VTC format: "QN:Off|QP:Lin" etc.)
  static const Map<String, Color> _cmosColors = {
    'QN:Off|QP:Lin': Color(0xFF9E9E9E), // gray   — output rail high
    'QN:Off|QP:Sat': Color(0xFF78909C), // blue-gray (edge case)
    'QN:Sat|QP:Lin': Color(0xFF1565C0), // blue   — NMOS active, output falling
    'QN:Sat|QP:Sat': Color(
      0xFFE65100,
    ), // orange — both sat, high-gain transition
    'QN:Lin|QP:Sat': Color(0xFF2E7D32), // green  — PMOS active, output low
    'QN:Lin|QP:Off': Color(0xFF6A1B9A), // purple — output rail low
  };

  Color _regionColor(String region) {
    // New QN/QP format
    if (region.startsWith('QN:')) return _cmosColors[region] ?? Colors.black;
    // Legacy single-region format
    if (region.contains('Cutoff')) return Colors.grey;
    if (region.contains('Linear')) return Colors.blue;
    if (region.contains('Saturation')) return Colors.red;
    return Colors.black;
  }

  void _drawLegend(Canvas canvas, Offset start) {
    // Detect format from first data point.
    final bool isCmos =
        data.isNotEmpty &&
        (data.first['region'] ?? '').toString().startsWith('QN:');
    if (isCmos) {
      // Row 1: Off/Lin, Sat/Lin, Sat/Sat
      _drawLegendItem(canvas, start, const Color(0xFF9E9E9E), 'QN:Off QP:Lin');
      _drawLegendItem(
        canvas,
        start + const Offset(82, 0),
        const Color(0xFF1565C0),
        'QN:Sat QP:Lin',
      );
      _drawLegendItem(
        canvas,
        start + const Offset(164, 0),
        const Color(0xFFE65100),
        'QN:Sat QP:Sat ★',
      );
      // Row 2: Lin/Sat, Lin/Off
      _drawLegendItem(
        canvas,
        start + const Offset(0, 13),
        const Color(0xFF2E7D32),
        'QN:Lin QP:Sat',
      );
      _drawLegendItem(
        canvas,
        start + const Offset(82, 13),
        const Color(0xFF6A1B9A),
        'QN:Lin QP:Off',
      );
    } else {
      _drawLegendItem(canvas, start, Colors.grey, 'Cutoff Region');
      _drawLegendItem(
        canvas,
        start + const Offset(68, 0),
        Colors.blue,
        'Linear Region',
      );
      _drawLegendItem(
        canvas,
        start + const Offset(136, 0),
        Colors.red,
        'Saturation Region',
      );
    }
  }

  void _drawLegendItem(Canvas canvas, Offset pos, Color color, String text) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    canvas.drawCircle(pos + const Offset(5, 6), 4, paint);
    _drawText(canvas, text, pos + const Offset(14, 0));
  }

  void _drawText(Canvas canvas, String text, Offset pos) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(fontSize: 10, color: Colors.black),
      ),
      textDirection: TextDirection.ltr,
    );

    tp.layout();
    tp.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(covariant VinVoutPainter oldDelegate) {
    return oldDelegate.data != data;
  }
}

/// Multi-trace time-domain waveform painter.
///
/// [waveforms]: node-name → list of (t, value) points.
/// GND (all-zero) traces are skipped automatically.
/// Up to 8 traces are drawn with a fixed color palette.
class TransientWavePainter extends CustomPainter {
  final Map<String, List<WavePoint>> waveforms;

  /// Keys whose curves should be hidden. Colour indices are based on
  /// position in [waveforms], not on visible-trace position, so that each
  /// key always gets the same colour regardless of which others are hidden.
  final Set<String> hiddenKeys;

  const TransientWavePainter({
    required this.waveforms,
    this.hiddenKeys = const {},
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Build traces list preserving original index for stable colour assignment.
    // Hidden keys and all-zero traces are both skipped, but the colour index
    // is based on position in waveforms so each key always keeps its colour.
    final allEntries = waveforms.entries.toList();
    final traces = <({int colorIdx, String key, List<WavePoint> pts})>[];
    for (int i = 0; i < allEntries.length && traces.length < 8; i++) {
      final e = allEntries[i];
      if (hiddenKeys.contains(e.key)) continue;
      if (!e.value.any((p) => p.value.abs() > 1e-9)) continue;
      traces.add((colorIdx: i, key: e.key, pts: e.value));
    }

    if (traces.isEmpty) {
      final msg = hiddenKeys.isNotEmpty
          ? 'All waveforms hidden'
          : 'No transient data';
      _text(canvas, msg, Offset(size.width / 2 - 55, size.height / 2 - 8));
      return;
    }

    const padL = 52.0;
    const padR = 12.0;
    const padT = 12.0;
    const padB = 28.0;

    final w = size.width - padL - padR;
    final h = size.height - padT - padB;
    if (w <= 0 || h <= 0) return;

    // Compute extents over all visible traces.
    double tMin = double.infinity;
    double tMax = double.negativeInfinity;
    double vMin = double.infinity;
    double vMax = double.negativeInfinity;

    for (final t in traces) {
      for (final p in t.pts) {
        if (p.t < tMin) tMin = p.t;
        if (p.t > tMax) tMax = p.t;
        if (p.value < vMin) vMin = p.value;
        if (p.value > vMax) vMax = p.value;
      }
    }

    if (!tMin.isFinite) return;
    if (tMax - tMin < 1e-15) tMax = tMin + 1e-6;
    if (vMax - vMin < 1e-9) {
      vMin -= 1;
      vMax += 1;
    }

    // 5 % vertical margin.
    final vSpan = vMax - vMin;
    vMin -= vSpan * 0.05;
    vMax += vSpan * 0.05;

    Offset toCanvas(double t, double v) => Offset(
      padL + (t - tMin) / (tMax - tMin) * w,
      padT + h - (v - vMin) / (vMax - vMin) * h,
    );

    // Grid.
    final gridPaint = Paint()
      ..color = Colors.grey.withValues(alpha: 0.22)
      ..strokeWidth = 0.7;

    const nGrid = 5;
    for (int i = 0; i <= nGrid; i++) {
      final ft = i / nGrid;
      final x = padL + ft * w;
      final y = padT + h - ft * h;
      canvas.drawLine(Offset(x, padT), Offset(x, padT + h), gridPaint);
      canvas.drawLine(Offset(padL, y), Offset(padL + w, y), gridPaint);

      _text(
        canvas,
        _fmtTime(tMin + ft * (tMax - tMin)),
        Offset(x - 14, padT + h + 5),
        size: 8.5,
      );
      _text(
        canvas,
        _fmtV(vMin + ft * (vMax - vMin)),
        Offset(2, y - 6),
        size: 8.5,
      );
    }

    // Axes.
    final axisPaint = Paint()
      ..color = Colors.black87
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(padL, padT), Offset(padL, padT + h), axisPaint);
    canvas.drawLine(
      Offset(padL, padT + h),
      Offset(padL + w, padT + h),
      axisPaint,
    );

    // Traces — colour keyed to original index in waveforms.
    for (final t in traces) {
      if (t.pts.length < 2) continue;

      final paint = Paint()
        ..color = kWaveformPalette[t.colorIdx % kWaveformPalette.length]
        ..strokeWidth = 1.8
        ..style = PaintingStyle.stroke;

      final path = Path();
      final first = toCanvas(t.pts[0].t, t.pts[0].value);
      path.moveTo(first.dx, first.dy);
      for (int i = 1; i < t.pts.length; i++) {
        final p = toCanvas(t.pts[i].t, t.pts[i].value);
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, paint);
    }

    // ── Unit detection ──────────────────────────────────────────────────
    bool isCurrentKey(String k) => k.startsWith('I(');
    final hasI = traces.any((t) => isCurrentKey(t.key));
    final hasV = traces.any((t) => !isCurrentKey(t.key));
    final yUnit = (hasI && hasV) ? 'V/A' : (hasI ? 'A' : 'V');

    // Axis labels.
    _text(canvas, 't', Offset(padL + w + 2, padT + h - 4), size: 10);
    _text(canvas, yUnit, Offset(2, padT - 2), size: 10);

    // Scale prefix based on the data range.
    final maxAbs = [vMin.abs(), vMax.abs()].reduce(max);
    String scalePrefix(double v) {
      if (v <= 0 || v >= 1) return '';
      if (v >= 1e-3) return 'm';
      if (v >= 1e-6) return 'μ';
      return 'n';
    }

    final prefix = scalePrefix(maxAbs);
    final scaleHint = hasI && !hasV && prefix.isNotEmpty ? '$prefix$yUnit' : '';

    // Scale badge (e.g. "[mA]") when all-current and a prefix applies.
    if (scaleHint.isNotEmpty) {
      final badgePaint = Paint()
        ..color = Colors.blueGrey.withValues(alpha: 0.12)
        ..style = PaintingStyle.fill;
      const bx = padL + 4.0;
      const by = padT + 3.0;
      const bw = 34.0;
      const bh = 14.0;
      canvas.drawRRect(
        RRect.fromLTRBR(bx, by, bx + bw, by + bh, const Radius.circular(3)),
        badgePaint,
      );
      _text(canvas, '[$scaleHint]', Offset(bx + 3, by + 1), size: 9);
    }
  }

  String _fmtTime(double t) {
    if (t == 0) return '0';
    final a = t.abs();
    if (a >= 1) return '${t.toDisplay()}s';
    if (a >= 1e-3) return '${(t * 1e3).toDisplay()}m';
    if (a >= 1e-6) return '${(t * 1e6).toDisplay()}μ';
    return '${(t * 1e9).toDisplay()}n';
  }

  String _fmtV(double v) {
    final a = v.abs();
    if (a == 0) return '0';
    if (a >= 1000) return '${(v / 1000).toDisplay()}k';
    if (a >= 1) return v.toDisplay();
    if (a >= 1e-3) return '${(v * 1000).toDisplay()}m';
    return v.toDisplayScientific();
  }

  void _text(Canvas canvas, String text, Offset pos, {double size = 10}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: size, color: Colors.black87),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(covariant TransientWavePainter old) =>
      old.waveforms != waveforms ||
      old.hiddenKeys.length != hiddenKeys.length ||
      old.hiddenKeys.any((k) => !hiddenKeys.contains(k));
}

/// Draws two vertically-stacked panels for the differential-pair Vid sweep:
///   Top panel    — ID1 (blue) and ID2 (red) in mA vs Vid
///   Bottom panel — VOUTP (blue), VOUTN (red), VOUT_diff (teal) in V vs Vid
class DiffPairSweepPainter extends CustomPainter {
  final List<Map<String, dynamic>> points;

  DiffPairSweepPainter(this.points);

  static const _pad = 38.0;
  static const _gap = 28.0; // gap between the two panels

  // ── colour constants ────────────────────────────────────────────────────────
  static const _blue = Color(0xFF1565C0);
  static const _red = Color(0xFFD32F2F);
  static const _teal = Color(0xFF00796B);
  static const _grid = Color(0x33000000);
  static const _axis = Colors.black;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;

    final valid = points.where((p) => p['valid'] == true).toList();
    if (valid.isEmpty) return;

    // X range
    double vidMin = (valid.first['vid'] as num).toDouble();
    double vidMax = vidMin;
    for (final p in valid) {
      final v = (p['vid'] as num).toDouble();
      vidMin = min(vidMin, v);
      vidMax = max(vidMax, v);
    }
    if ((vidMax - vidMin).abs() < 1e-9) vidMax = vidMin + 1;

    // Current range (mA)
    double idMin = 0, idMax = 0;
    for (final p in valid) {
      final a = (p['id1'] as num).toDouble() * 1e3;
      final b = (p['id2'] as num).toDouble() * 1e3;
      idMin = min(idMin, min(a, b));
      idMax = max(idMax, max(a, b));
    }
    if ((idMax - idMin).abs() < 1e-9) idMax = idMin + 1;

    // Voltage range (V) for drain voltages
    double vMin = double.infinity, vMax = double.negativeInfinity;
    for (final p in valid) {
      for (final key in ['voutp', 'voutn', 'voutDiff']) {
        final v = (p[key] as num?)?.toDouble();
        if (v == null) continue;
        vMin = min(vMin, v);
        vMax = max(vMax, v);
      }
    }
    if (!vMin.isFinite) {
      vMin = 0;
      vMax = 10;
    }
    if ((vMax - vMin).abs() < 1e-9) vMax = vMin + 1;
    // add 10% margin
    final vSpan = vMax - vMin;
    vMin -= vSpan * 0.08;
    vMax += vSpan * 0.08;

    final double totalH = size.height;
    final double panelH = (totalH - _pad - _gap - _pad) / 2;
    final double w = size.width - _pad * 2;

    // ── helpers ───────────────────────────────────────────────────────────────
    final gridP = Paint()
      ..color = _grid
      ..strokeWidth = 0.7;
    final axisP = Paint()
      ..color = _axis
      ..strokeWidth = 1.0;

    void drawGrid(double top, double minV, double maxV, String yLabel) {
      // grid lines and labels
      for (int i = 0; i <= 4; i++) {
        final t = i / 4.0;
        final gx = _pad + t * w;
        final gy = top + panelH - t * panelH;
        canvas.drawLine(Offset(gx, top), Offset(gx, top + panelH), gridP);
        canvas.drawLine(Offset(_pad, gy), Offset(_pad + w, gy), gridP);

        // X label (Vid)
        final vidLbl = vidMin + t * (vidMax - vidMin);
        _txt(canvas, vidLbl.toDisplay(), Offset(gx - 12, top + panelH + 4));
        // Y label
        final yLbl = minV + t * (maxV - minV);
        _txt(canvas, yLbl.toDisplay(), Offset(0, gy - 6));
      }
      // axes
      canvas.drawLine(Offset(_pad, top), Offset(_pad, top + panelH), axisP);
      canvas.drawLine(
        Offset(_pad, top + panelH),
        Offset(_pad + w, top + panelH),
        axisP,
      );
      // Vid = 0 vertical line
      if (vidMin < 0 && vidMax > 0) {
        final x0 = _pad + (0 - vidMin) / (vidMax - vidMin) * w;
        canvas.drawLine(
          Offset(x0, top),
          Offset(x0, top + panelH),
          Paint()
            ..color = Colors.black26
            ..strokeWidth = 0.8,
        );
      }
      // Y-axis label
      _txt(canvas, yLabel, Offset(2, top - 14));
    }

    Offset pt(double vid, double val, double top, double minV, double maxV) {
      final x = _pad + (vid - vidMin) / (vidMax - vidMin) * w;
      final y = top + panelH - (val - minV) / (maxV - minV) * panelH;
      return Offset(x, y);
    }

    void drawCurve(
      List<Map<String, dynamic>> pts,
      String key,
      Color color,
      double top,
      double minV,
      double maxV, {
      double scale = 1.0,
    }) {
      final paint = Paint()
        ..color = color
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;
      final path = Path();
      bool started = false;
      for (final p in pts) {
        if (p['valid'] != true) continue;
        final vidV = (p['vid'] as num).toDouble();
        final val = ((p[key] as num?)?.toDouble() ?? 0) * scale;
        final o = pt(vidV, val, top, minV, maxV);
        if (!started) {
          path.moveTo(o.dx, o.dy);
          started = true;
        } else {
          path.lineTo(o.dx, o.dy);
        }
      }
      canvas.drawPath(path, paint);
    }

    // ── Top panel: currents ───────────────────────────────────────────────────
    final double topPanel = _pad;
    drawGrid(topPanel, idMin, idMax, 'ID (mA)');
    drawCurve(valid, 'id1', _blue, topPanel, idMin, idMax, scale: 1e3);
    drawCurve(valid, 'id2', _red, topPanel, idMin, idMax, scale: 1e3);

    // legend top panel
    _legend(canvas, Offset(_pad + 6, topPanel + 6), [
      ('ID1', _blue),
      ('ID2', _red),
    ]);

    // ── Bottom panel: voltages ────────────────────────────────────────────────
    final double botPanel = _pad + panelH + _gap;
    drawGrid(botPanel, vMin, vMax, 'V (V)');
    drawCurve(valid, 'voutp', _blue, botPanel, vMin, vMax);
    drawCurve(valid, 'voutn', _red, botPanel, vMin, vMax);
    drawCurve(valid, 'voutDiff', _teal, botPanel, vMin, vMax);

    // Vid x-axis label bottom
    _txt(canvas, 'Vid (V)', Offset(_pad + w / 2 - 18, botPanel + panelH + 18));

    // legend bottom panel
    _legend(canvas, Offset(_pad + 6, botPanel + 6), [
      ('VOUTP', _blue),
      ('VOUTN', _red),
      ('VOUT_diff', _teal),
    ]);
  }

  void _txt(Canvas canvas, String text, Offset offset) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(color: Colors.black87, fontSize: 9.5),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, offset);
  }

  void _legend(Canvas canvas, Offset origin, List<(String, Color)> entries) {
    double x = origin.dx;
    for (final (label, color) in entries) {
      final p = Paint()
        ..color = color
        ..strokeWidth = 2.0;
      canvas.drawLine(
        Offset(x, origin.dy + 5),
        Offset(x + 16, origin.dy + 5),
        p,
      );
      _txt(canvas, label, Offset(x + 18, origin.dy));
      x += 18 + label.length * 5.8 + 10;
    }
  }

  @override
  bool shouldRepaint(covariant DiffPairSweepPainter old) =>
      old.points != points;
}

/// Draws the Vcm Range sweep chart.
/// X axis: Vcm (V).  Two stacked panels:
///   Top    — VGS, VDS, VOV in V  (shows when VDS ≥ VOV: saturation margin)
///   Bottom — ID (mA)  +  VOUTP (V, secondary teal line)
/// A green band marks the valid common-mode range (both transistors SAT).
class DiffPairVcmRangePainter extends CustomPainter {
  final List<Map<String, dynamic>> points;

  DiffPairVcmRangePainter(this.points);

  static const _pad = 40.0;
  static const _gap = 26.0;
  static const _blue = Color(0xFF1565C0);
  static const _orange = Color(0xFFE65100);
  static const _teal = Color(0xFF00796B);
  static const _green = Color(0xFF2E7D32);
  static const _grid = Color(0x33000000);
  static const _axis = Colors.black;

  @override
  void paint(Canvas canvas, Size size) {
    final valid = points.where((p) => p['valid'] == true).toList();
    if (valid.length < 2) return;

    // X range
    double xMin = (valid.first['vcm'] as num).toDouble();
    double xMax = (valid.last['vcm'] as num).toDouble();
    if ((xMax - xMin).abs() < 1e-9) xMax = xMin + 1;

    final double totalH = size.height;
    final double panelH = (totalH - _pad - _gap - _pad) / 2;
    final double w = size.width - _pad * 2;

    final gridP = Paint()
      ..color = _grid
      ..strokeWidth = 0.7;
    final axisP = Paint()
      ..color = _axis
      ..strokeWidth = 1.0;

    // ── SAT band (shade valid Vcm range) ─────────────────────────────────────
    void drawSatBand(double top) {
      double? lo, hi;
      for (final p in points) {
        final vcm = (p['vcm'] as num).toDouble();
        if (p['satOk'] == true) {
          lo ??= vcm;
          hi = vcm;
        }
      }
      if (lo == null || hi == null) return;
      final x0 = _pad + (lo - xMin) / (xMax - xMin) * w;
      final x1 = _pad + (hi - xMin) / (xMax - xMin) * w;
      canvas.drawRect(
        Rect.fromLTWH(x0, top, x1 - x0, panelH),
        Paint()..color = const Color(0x1A2E7D32),
      );
    }

    // ── Grid + axes ───────────────────────────────────────────────────────────
    void drawGrid(double top, double yMin, double yMax, String yLabel) {
      drawSatBand(top);
      for (int i = 0; i <= 4; i++) {
        final t = i / 4.0;
        final gx = _pad + t * w;
        final gy = top + panelH - t * panelH;
        canvas.drawLine(Offset(gx, top), Offset(gx, top + panelH), gridP);
        canvas.drawLine(Offset(_pad, gy), Offset(_pad + w, gy), gridP);
        final xLbl = xMin + t * (xMax - xMin);
        final yLbl = yMin + t * (yMax - yMin);
        _txt(canvas, xLbl.toDisplay(), Offset(gx - 10, top + panelH + 4));
        _txt(canvas, yLbl.toDisplay(), Offset(2, gy - 6));
      }
      canvas.drawLine(Offset(_pad, top), Offset(_pad, top + panelH), axisP);
      canvas.drawLine(
        Offset(_pad, top + panelH),
        Offset(_pad + w, top + panelH),
        axisP,
      );
      _txt(canvas, yLabel, Offset(2, top - 14));
    }

    Offset pt(double vcm, double val, double top, double yMin, double yMax) {
      final x = _pad + (vcm - xMin) / (xMax - xMin) * w;
      final y = top + panelH - (val - yMin) / (yMax - yMin) * panelH;
      return Offset(x, y);
    }

    void drawCurve(
      String key,
      Color color,
      double top,
      double yMin,
      double yMax, {
      double scale = 1.0,
      bool skipInvalid = true,
    }) {
      final paint = Paint()
        ..color = color
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;
      final path = Path();
      bool started = false;
      for (final p in points) {
        if (skipInvalid && p['valid'] != true) {
          started = false;
          continue;
        }
        final vcm = (p['vcm'] as num).toDouble();
        final rawVal = (p[key] as num?)?.toDouble();
        if (rawVal == null) {
          started = false;
          continue;
        }
        final val = rawVal * scale;
        if (!val.isFinite) {
          started = false;
          continue;
        }
        final o = pt(vcm, val.clamp(yMin - 1, yMax + 1), top, yMin, yMax);
        if (!started) {
          path.moveTo(o.dx, o.dy);
          started = true;
        } else {
          path.lineTo(o.dx, o.dy);
        }
      }
      canvas.drawPath(path, paint);
    }

    // ── Top panel: VGS, VDS, VOV ─────────────────────────────────────────────
    double vgsMin = double.infinity, vgsMax = double.negativeInfinity;
    for (final p in valid) {
      for (final key in ['vgs', 'vds', 'vov']) {
        final v = (p[key] as num?)?.toDouble() ?? 0;
        vgsMin = min(vgsMin, v);
        vgsMax = max(vgsMax, v);
      }
    }
    if (!vgsMin.isFinite) {
      vgsMin = 0;
      vgsMax = 5;
    }
    final vSpan = (vgsMax - vgsMin).abs();
    vgsMin -= vSpan * 0.08;
    vgsMax += vSpan * 0.08;

    final double topPanel = _pad;
    drawGrid(topPanel, vgsMin, vgsMax, 'V (V)');
    drawCurve('vgs', _blue, topPanel, vgsMin, vgsMax);
    drawCurve('vds', _orange, topPanel, vgsMin, vgsMax);
    drawCurve('vov', _teal, topPanel, vgsMin, vgsMax);
    _legend(canvas, Offset(_pad + 4, topPanel + 5), [
      ('VGS', _blue),
      ('VDS', _orange),
      ('VOV', _teal),
    ]);

    // ── Bottom panel: ID (mA) ─────────────────────────────────────────────────
    double idMin = 0, idMax = 0;
    for (final p in valid) {
      final v = ((p['id'] as num?)?.toDouble() ?? 0) * 1e3;
      idMax = max(idMax, v);
    }
    idMax *= 1.12;
    if (idMax < 0.01) idMax = 1.0;

    final double botPanel = _pad + panelH + _gap;
    drawGrid(botPanel, idMin, idMax, 'ID (mA)');
    drawCurve('id', _green, botPanel, idMin, idMax, scale: 1e3);
    _legend(canvas, Offset(_pad + 4, botPanel + 5), [('ID', _green)]);

    // X-axis label
    _txt(canvas, 'Vcm (V)', Offset(_pad + w / 2 - 20, botPanel + panelH + 18));

    // SAT range annotation
    double? lo, hi;
    for (final p in points) {
      final vcm = (p['vcm'] as num).toDouble();
      if (p['satOk'] == true) {
        lo ??= vcm;
        hi = vcm;
      }
    }
    if (lo != null && hi != null) {
      _txt(
        canvas,
        'SAT: ${lo.toDisplay()} – ${hi.toDisplay()} V',
        Offset(_pad + 4, botPanel + panelH + 18),
      );
    }
  }

  void _txt(Canvas canvas, String text, Offset offset) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(color: Colors.black87, fontSize: 9.5),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, offset);
  }

  void _legend(Canvas canvas, Offset origin, List<(String, Color)> entries) {
    double x = origin.dx;
    for (final (label, color) in entries) {
      final p = Paint()
        ..color = color
        ..strokeWidth = 2.0;
      canvas.drawLine(
        Offset(x, origin.dy + 5),
        Offset(x + 14, origin.dy + 5),
        p,
      );
      _txt(canvas, label, Offset(x + 16, origin.dy));
      x += 16 + label.length * 5.8 + 8;
    }
  }

  @override
  bool shouldRepaint(covariant DiffPairVcmRangePainter old) =>
      old.points != points;
}
