import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Draws a three-terminal MOS symbol with its body tied to the source.
/// The intrinsic diode is part of the symbol, not an additional netlist device.
void drawMosSymbol(
  Canvas canvas,
  Rect bounds, {
  required bool isNmos,
  bool sourceAtTop = false,
  bool gateAtCenter = true,
  Color color = Colors.indigo,
  double strokeWidth = 1.6,
  double fontSize = 9,
}) {
  final radius = math.min(bounds.width * 0.46, bounds.height * 0.34);
  final center = bounds.center;
  final direction = sourceAtTop ? -1.0 : 1.0;
  Offset point(double x, double y) =>
      center + Offset(x * radius, y * radius * direction);
  final stroke = Paint()
    ..color = color
    ..strokeWidth = strokeWidth
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final fill = Paint()
    ..color = color
    ..style = PaintingStyle.fill;

  void line(double x1, double y1, double x2, double y2) =>
      canvas.drawLine(point(x1, y1), point(x2, y2), stroke);
  void triangle(Offset tip, Offset a, Offset b, Paint paint) {
    canvas.drawPath(
      Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..close(),
      paint,
    );
  }

  canvas.drawCircle(center, radius, stroke);

  // Insulated gate electrode and the three separate channel segments.
  line(-0.62, -0.44, -0.62, 0.68);
  for (final segment in [(-0.49, -0.22), (-0.04, 0.25), (0.49, 0.73)]) {
    line(-0.49, segment.$1, -0.49, segment.$2);
  }

  final top = bounds.topCenter;
  final bottom = bounds.bottomCenter;
  final drain = sourceAtTop ? bottom : top;
  final source = sourceAtTop ? top : bottom;
  final gate = Offset(bounds.left, center.dy + 0.58 * radius * direction);
  final gateTerminal = gateAtCenter ? bounds.centerLeft : gate;
  canvas.drawLine(drain, point(0, -0.35), stroke);
  line(0, -0.35, -0.49, -0.35);
  canvas.drawLine(source, point(0, 0.12), stroke);
  line(0, 0.61, -0.49, 0.61);
  line(0, 0.12, -0.49, 0.12);

  // Keep the external gate anchor at the existing left-middle position.
  canvas.drawLine(gateTerminal, gate, stroke);
  canvas.drawLine(gate, point(-0.62, 0.58), stroke);

  // Body/source arrow: NMOS points left; PMOS points right.
  if (isNmos) {
    triangle(point(-0.49, 0.12), point(-0.28, 0.02), point(-0.28, 0.22), fill);
  } else {
    triangle(point(0, 0.12), point(-0.21, 0.02), point(-0.21, 0.22), fill);
  }

  // Body diode: NMOS S -> D, PMOS D -> S.
  line(0, -0.76, 0.38, -0.76);
  line(0, 0.75, 0.38, 0.75);
  final diodeTip = isNmos ? -0.12 : 0.12;
  line(0.38, -0.76, 0.38, -0.12);
  line(0.38, 0.12, 0.38, 0.75);
  triangle(
    point(0.38, diodeTip),
    point(0.25, -diodeTip),
    point(0.51, -diodeTip),
    fill,
  );
  line(0.23, diodeTip, 0.53, diodeTip);

  void label(String text, Offset position, {Color? textColor}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: textColor ?? color,
          fontSize: fontSize,
          fontFamily: 'monospace',
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, position);
  }

  // Conventional drain-current direction, as in the reference drawing.
  final currentFill = Paint()..color = Colors.lightBlue;
  final currentStroke = Paint()
    ..color = Colors.lightBlue
    ..strokeWidth = strokeWidth * 0.75;
  final currentEnd = isNmos ? 0.24 : -0.24;
  canvas.drawLine(
    point(0.68, -currentEnd),
    point(0.68, currentEnd),
    currentStroke,
  );
  triangle(
    point(0.68, currentEnd),
    point(0.62, currentEnd * 0.5),
    point(0.74, currentEnd * 0.5),
    currentFill,
  );
  label('I', point(0.76, -0.12), textColor: Colors.lightBlue);

  // Open terminal circles match the supplied symbol style.
  for (final terminal in [drain, source, gateTerminal]) {
    canvas.drawCircle(
      terminal,
      strokeWidth * 1.3,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(terminal, strokeWidth * 1.3, stroke);
  }
  label('D', drain + Offset(fontSize * 0.45, -fontSize * 0.6));
  label('S', source + Offset(fontSize * 0.45, -fontSize * 0.6));
  label('G', gateTerminal + Offset(-fontSize * 1.1, -fontSize * 1.3));
}
