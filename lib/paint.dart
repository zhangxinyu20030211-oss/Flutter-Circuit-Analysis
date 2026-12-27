import 'display_number_format.dart';
// lib/paint.dart
import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'circuit_controller.dart';
import 'component_value_format.dart';
import 'mos_symbol.dart';
import 'circuit_tree_layout.dart';

class _Terminals {
  final Offset left;
  final Offset right;
  const _Terminals(this.left, this.right);
}

/// ===============================
/// RingCircuitPainter

/// ===============================
class RingCircuitPainter extends CustomPainter {
  final List<Map<String, dynamic>> groups;
  final List<Map<String, dynamic>> mnaOpAmps;
  final List<Map<String, dynamic>> mnaMosfets;
  final double? voltage;
  final double? current;
  final String sourceType;
  final List<Map<String, dynamic>> terminals;
  final CircuitController controller;

  final void Function(List<Map<String, dynamic>>)? onPositions;
  final String Function(String nodeName)? nodeLabelBuilder;
  final List<Offset> emptyWirePositions;
  final Offset? selectedInsertionPoint;
  final bool insertWireMode;
  final Map<String, List<Offset>> nodePositions;
  final List<Map<String, dynamic>> wireConnections;

  final double viewScale;
  final Offset viewOffset;
  final Size designSize;

  final void Function(Map<String, List<Offset>>)? onNodePositions;
  final String? highlightNode;

  final bool showAllNodes;
  final List<Map<String, dynamic>> wires;

  final Map<String, List<Offset>> _componentEndpoints = {};
  final String? highlightElement;
  RingCircuitPainter({
    required this.groups,
    this.voltage,
    this.current,
    this.sourceType = 'Voltage',
    this.onPositions,
    this.onNodePositions,
    this.highlightNode,
    required this.showAllNodes,
    this.nodePositions = const {},
    this.wireConnections = const [],
    this.emptyWirePositions = const [],
    this.selectedInsertionPoint,
    this.insertWireMode = false,
    this.viewScale = 1.0,
    this.viewOffset = Offset.zero,
    Size? designSize,
    this.highlightElement,
    required this.wires,
    required this.mnaOpAmps,
    required this.mnaMosfets,
    this.nodeLabelBuilder,
    required this.terminals,
    required this.controller,
  }) : designSize = designSize ?? controller.circuitDesignSize;

  static const double wireWidth = 2.0;
  static const double compW = 30;
  static const double compH = 14;

  static const double hitInflate = 10;

  final Map<String, List<Offset>> _nodePos = {};

  void _registerNode(
    String? name,
    Offset pos, {
    bool isComponentEndpoint = false,
  }) {
    if (name == null) return;
    final n = name.trim();
    if (n.isEmpty) return;

    final list = _nodePos.putIfAbsent(n, () => <Offset>[]);

    const double eps = 0.5;
    final exists = list.any((p) => (p - pos).distance <= eps);
    if (!exists) list.add(pos);

    if (isComponentEndpoint) {
      final endpointList = _componentEndpoints.putIfAbsent(n, () => <Offset>[]);
      if (!endpointList.any((p) => (p - pos).distance <= eps)) {
        endpointList.add(pos);
      }
    }
  }

  void _drawNodeDot(
    Canvas canvas,
    Offset p,
    double inv, {
    bool highlight = false,
    bool isComponentEndpoint = false,
  }) {
    final double r = 0.8 * inv;
    final Color fillColor = Colors.black;

    canvas.drawCircle(
      p,
      r,
      Paint()..color = highlight ? Colors.red : fillColor,
    );
    canvas.drawCircle(
      p,
      r + 0.8 * inv,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4 * inv,
    );
  }

  void _drawNodeLabel(
    Canvas canvas,
    String name,
    Offset p,
    double inv, {
    bool isComponentEndpoint = false,
  }) {
    final Color textColor = isComponentEndpoint ? Colors.blue : Colors.black87;
    final String label = nodeLabelBuilder?.call(name) ?? name;

    _drawText(
      canvas,
      label,
      p + Offset(5 * inv, -12 * inv),
      textColor,
      10,
      inv,
    );
  }

  void _renderAllNodes(Canvas canvas, double inv) {
    if (showAllNodes) {
      _componentEndpoints.forEach((name, positions) {
        final bool isHL = (highlightNode != null && name == highlightNode);
        for (final pos in positions) {
          _drawNodeDot(
            canvas,
            pos,
            inv,
            highlight: isHL,
            isComponentEndpoint: true,
          );
        }

        if (positions.isNotEmpty) {
          _drawNodeLabel(
            canvas,
            name,
            positions.first,
            inv,
            isComponentEndpoint: true,
          );
        }
      });

      _nodePos.forEach((name, positions) {
        if (_componentEndpoints.containsKey(name)) return;

        final bool isHL = (highlightNode != null && name == highlightNode);
        for (final pos in positions) {
          _drawCenterNode(canvas, pos, inv, highlight: isHL);
        }

        if (positions.isNotEmpty) {
          _drawNodeLabel(canvas, name, positions.first, inv);
        }
      });
    } else {
      final Map<String, List<Offset>> centerNodes = {};
      _nodePos.forEach((name, positions) {
        if (!_componentEndpoints.containsKey(name)) {
          centerNodes[name] = positions;
        }
      });

      centerNodes.forEach((name, positions) {
        final bool isHL = (highlightNode != null && name == highlightNode);
        if (positions.isNotEmpty) {
          final Offset pos = positions.first;
          _drawCenterNode(canvas, pos, inv, highlight: isHL);
        }

        if (positions.isNotEmpty) {
          _drawCenterNodeLabel(canvas, name, positions.first, inv);
        }
      });
    }
  }

  void _drawCenterNode(
    Canvas canvas,
    Offset p,
    double inv, {
    bool highlight = false,
  }) {
    final double r = (highlight ? 3.5 : 2.5) * inv;

    canvas.drawCircle(
      p,
      r,
      Paint()..color = highlight ? Colors.red : Colors.black,
    );

    canvas.drawCircle(
      p,
      r + 1.5 * inv,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 * inv,
    );
  }

  void _drawCenterNodeLabel(Canvas canvas, String name, Offset p, double inv) {
    final label = nodeLabelBuilder?.call(name) ?? name;
    _drawText(
      canvas,
      label,
      p + Offset(5 * inv, -12 * inv),
      Colors.blue,
      9,
      inv,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    _nodePos.clear();
    _componentEndpoints.clear();

    canvas.save();
    canvas.translate(viewOffset.dx, viewOffset.dy);
    canvas.scale(viewScale);

    final double width = designSize.width;
    final double height = designSize.height;

    final double safeScale = (viewScale <= 0) ? 1.0 : viewScale;
    final double inv = (1.0 / safeScale).clamp(0.8, 1.6);

    final double wireWv = wireWidth * inv;
    final double compWv = compW;
    final double compHv = compH;

    final Paint wirePaint = Paint()
      ..color = Colors.black
      ..strokeWidth = wireWv
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final List<Map<String, dynamic>> elementPositions = [];

    final double cy = height / 2;
    // Source is drawn on the left vertical wire.
    const double srcX = 22.0;

    // Split groups into top-wire and bottom-wire lists.
    final List<Map<String, dynamic>> topGs = groups
        .where((g) => g['bottomWire'] != true)
        .toList();
    final List<Map<String, dynamic>> botGs = groups
        .where((g) => g['bottomWire'] == true)
        .toList();

    final bool drawMainCircuit = topGs.isNotEmpty || botGs.isNotEmpty;

    // Compute content width from top groups (bottom uses the same span).
    final List<double> preGroupWidths = topGs
        .map((g) => _estimateTopGroupWidth(g))
        .toList();
    final double preTotalWanted = preGroupWidths.fold(0.0, (a, b) => a + b);
    const double preTopGapBase = 24.0;
    final double preTotalGap = max(0, topGs.length - 1) * preTopGapBase;
    final double preNeeded = preTotalWanted + preTotalGap;

    // Bottom groups also contribute to the minimum usableW.
    final List<double> preBotWidths = botGs
        .map((g) => _estimateTopGroupWidth(g))
        .toList();
    final double preBotNeeded =
        preBotWidths.fold(0.0, (a, b) => a + b) +
        max(0, botGs.length - 1) * preTopGapBase;

    // usableW: snug to the wider of top/bottom content.
    final double usableW = (topGs.isEmpty && botGs.isEmpty)
        ? width * 0.8
        : (max(preNeeded, preBotNeeded) * 1.25 + 60.0).clamp(
            120.0,
            width * 0.8,
          );
    // rightBound: right edge of the loop, symmetric margin around content.
    const double loopMargin = 28.0;
    final double rightBound = (srcX + loopMargin + usableW + loopMargin).clamp(
      0.0,
      width,
    );
    // bottomY: proportional to horizontal span, but never clips parallel branches.
    double maxParDepth(List<Map<String, dynamic>> gs, {bool above = false}) {
      return gs.fold(
        0.0,
        (depth, node) => max(
          depth,
          above
              ? CircuitTreeLayout.bounds(node).above
              : CircuitTreeLayout.bounds(node).below,
        ),
      );
    }

    final double parDepth =
        maxParDepth(topGs) + maxParDepth(botGs, above: true);
    final double bottomY =
        cy + max(parDepth + 20.0, (usableW * 0.30).clamp(60.0, 140.0));

    if (drawMainCircuit) {
      final double srcMidY = (cy + bottomY) / 2;

      if (sourceType == 'Voltage') {
        final double srcR = 10 * inv;
        final Paint redP = Paint()
          ..color = Colors.red
          ..strokeWidth = max(1.2 * inv, wireWv * 0.8)
          ..style = PaintingStyle.stroke;

        // Draw voltage source rotated -90° so + faces up (toward circuit).
        canvas.save();
        canvas.translate(srcX, srcMidY);
        canvas.rotate(pi / 2);
        canvas.drawCircle(Offset.zero, srcR, redP);
        // + sign (left in source frame = up in world)
        canvas.drawLine(Offset(-6 * inv, 0), Offset(0, 0), redP);
        canvas.drawLine(
          Offset(-3 * inv, -3 * inv),
          Offset(-3 * inv, 3 * inv),
          redP,
        );
        // − sign (right in source frame = down in world)
        canvas.drawLine(Offset(2 * inv, 0), Offset(6 * inv, 0), redP);
        canvas.restore();

        _drawText(
          canvas,
          '${voltage?.toDisplay() ?? '?'} V',
          Offset(srcX + srcR + 4, srcMidY - 8),
          Colors.red,
          12,
          inv,
        );

        // Left wire split around source.
        canvas.drawLine(
          Offset(srcX, cy),
          Offset(srcX, srcMidY - srcR),
          wirePaint,
        );
        canvas.drawLine(
          Offset(srcX, srcMidY + srcR),
          Offset(srcX, bottomY),
          wirePaint,
        );
      } else {
        const double srcR = 20.0;
        final Paint redCircle = Paint()
          ..color = Colors.red
          ..style = PaintingStyle.stroke
          ..strokeWidth = wireWv;
        final Paint redLine = Paint()
          ..color = Colors.red
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0 * inv
          ..strokeCap = StrokeCap.round;

        canvas.save();
        canvas.translate(srcX, srcMidY);
        canvas.rotate(pi / 2);
        canvas.drawCircle(Offset.zero, srcR, redCircle);
        canvas.drawLine(const Offset(-9, 0), const Offset(9, 0), redLine);
        final Path arrow = Path()
          ..moveTo(-9, 0)
          ..lineTo(-3, -4)
          ..lineTo(-3, 4)
          ..close();
        canvas.drawPath(
          arrow,
          Paint()
            ..color = Colors.red
            ..style = PaintingStyle.fill,
        );
        canvas.restore();

        _drawText(
          canvas,
          '${current != null ? _engFmt(current!) : '?'} A',
          Offset(srcX + srcR + 4, srcMidY - 8),
          Colors.red,
          11,
          inv,
        );

        canvas.drawLine(
          Offset(srcX, cy),
          Offset(srcX, srcMidY - srcR),
          wirePaint,
        );
        canvas.drawLine(
          Offset(srcX, srcMidY + srcR),
          Offset(srcX, bottomY),
          wirePaint,
        );
      }

      // Right vertical wire always present.
      canvas.drawLine(
        Offset(rightBound, cy),
        Offset(rightBound, bottomY),
        wirePaint,
      );

      final double startX = srcX + loopMargin;

      // ── Top wire groups ────────────────────────────────────────────────
      if (topGs.isNotEmpty) {
        final double neededTotal = preNeeded;
        final double globalGroupScale = neededTotal > 0
            ? (usableW / neededTotal).clamp(0.75, 1.0)
            : 1.0;
        final List<double> actualGroupWidths = preGroupWidths
            .map((w) => w * globalGroupScale)
            .toList();
        final double topGap = preTopGapBase * globalGroupScale;
        final double usedW =
            actualGroupWidths.fold(0.0, (a, b) => a + b) +
            max(0, topGs.length - 1) * topGap;
        final double extraPerSlot =
            max(0.0, usableW - usedW) / (topGs.length + 1);

        final List<Map<String, double>> groupSlots = [];
        double cursorX = startX + extraPerSlot;
        for (int gi = 0; gi < topGs.length; gi++) {
          final double lx = cursorX;
          final double rx = cursorX + actualGroupWidths[gi];
          groupSlots.add({'leftX': lx, 'rightX': rx, 'centerX': (lx + rx) / 2});
          cursorX = rx + topGap + extraPerSlot;
        }

        for (int gi = 0; gi < topGs.length; gi++) {
          final double lx = groupSlots[gi]['leftX']!;
          final double rx = groupSlots[gi]['rightX']!;
          if (gi > 0) {
            canvas.drawLine(
              Offset(groupSlots[gi - 1]['rightX']!, cy),
              Offset(lx, cy),
              wirePaint,
            );
          }
          if (gi == 0)
            canvas.drawLine(Offset(srcX, cy), Offset(lx, cy), wirePaint);
          if (gi == topGs.length - 1)
            canvas.drawLine(Offset(rx, cy), Offset(rightBound, cy), wirePaint);
          _registerNode(topGs[gi]['nodeL'] as String?, Offset(lx, cy));
          _registerNode(topGs[gi]['nodeR'] as String?, Offset(rx, cy));
        }

        for (int gi = 0; gi < topGs.length; gi++) {
          _drawNode(
            canvas: canvas,
            node: topGs[gi],
            leftX: groupSlots[gi]['leftX']!,
            rightX: groupSlots[gi]['rightX']!,
            busY: cy,
            parentGroupIndex: gi,
            elementPositions: elementPositions,
            wirePaint: wirePaint,
            inv: inv,
            wireWv: wireWv,
            compWv: compWv,
            compHv: compHv,
          );
        }
      } else {
        canvas.drawLine(Offset(srcX, cy), Offset(rightBound, cy), wirePaint);
      }

      // ── Bottom wire groups ─────────────────────────────────────────────
      if (botGs.isEmpty) {
        canvas.drawLine(
          Offset(srcX, bottomY),
          Offset(rightBound, bottomY),
          wirePaint,
        );
      } else {
        final List<double> botWanted = botGs
            .map((g) => _estimateTopGroupWidth(g))
            .toList();
        final double botNeeded =
            botWanted.fold(0.0, (a, b) => a + b) +
            max(0, botGs.length - 1) * preTopGapBase;
        final double botScale = botNeeded > 0
            ? (usableW / botNeeded).clamp(0.75, 1.0)
            : 1.0;
        final List<double> botActual = botWanted
            .map((w) => w * botScale)
            .toList();
        final double botGap = preTopGapBase * botScale;
        final double botUsed =
            botActual.fold(0.0, (a, b) => a + b) +
            max(0, botGs.length - 1) * botGap;
        final double botExtra =
            max(0.0, usableW - botUsed) / (botGs.length + 1);

        final List<Map<String, double>> botSlots = [];
        double botCursor = startX + botExtra;
        for (int gi = 0; gi < botGs.length; gi++) {
          final double lx = botCursor;
          final double rx = botCursor + botActual[gi];
          botSlots.add({'leftX': lx, 'rightX': rx, 'centerX': (lx + rx) / 2});
          botCursor = rx + botGap + botExtra;
        }

        for (int gi = 0; gi < botGs.length; gi++) {
          final double lx = botSlots[gi]['leftX']!;
          final double rx = botSlots[gi]['rightX']!;
          if (gi == 0) {
            canvas.drawLine(
              Offset(srcX, bottomY),
              Offset(lx, bottomY),
              wirePaint,
            );
          } else {
            canvas.drawLine(
              Offset(botSlots[gi - 1]['rightX']!, bottomY),
              Offset(lx, bottomY),
              wirePaint,
            );
          }
          if (gi == botGs.length - 1) {
            canvas.drawLine(
              Offset(rx, bottomY),
              Offset(rightBound, bottomY),
              wirePaint,
            );
          }
          _registerNode(botGs[gi]['nodeL'] as String?, Offset(lx, bottomY));
          _registerNode(botGs[gi]['nodeR'] as String?, Offset(rx, bottomY));
        }

        for (int gi = 0; gi < botGs.length; gi++) {
          _drawNode(
            canvas: canvas,
            node: botGs[gi],
            leftX: botSlots[gi]['leftX']!,
            rightX: botSlots[gi]['rightX']!,
            busY: bottomY,
            parentGroupIndex: gi,
            elementPositions: elementPositions,
            wirePaint: wirePaint,
            inv: inv,
            wireWv: wireWv,
            compWv: compWv,
            compHv: compHv,
          );
        }
      }
    }

    _drawMnaOpAmps(canvas, elementPositions, wirePaint, inv);
    _drawMnaMosfets(canvas, elementPositions, wirePaint, inv);
    _drawTerminals(canvas, elementPositions, inv);

    // 先画 bridge，并注册 bridge chain 的内部节点，例如 n4
    _drawBridgeElements(canvas, inv, elementPositions);

    // All connections need this frame's component, terminal and bridge nodes.
    // Drawing earlier makes preset wires depend on a previous paint's cache,
    // leaving connections invisible until the user pans or otherwise repaints.
    _drawWires(canvas, wirePaint, elementPositions);

    // 再统一画所有节点
    _renderAllNodes(canvas, inv);

    // Insert targets remain visible above junction dots and their outlines.
    if (insertWireMode) {
      _drawEmptyWirePositions(canvas, inv, wireWv);
    }

    _drawConnectModeHighlights(canvas, inv);
    if (onPositions != null) {
      onPositions!(elementPositions);
    }

    if (onNodePositions != null) {
      final Map<String, List<Offset>> allNodes = Map.from(_nodePos);
      _componentEndpoints.forEach((name, positions) {
        allNodes[name] = positions;
      });
      onNodePositions!(allNodes);
    }

    canvas.restore();
  }

  void _drawBridgeElements(
    Canvas canvas,
    double inv,
    List<Map<String, dynamic>> elementPositions,
  ) {
    if (controller.bridgeElements.isEmpty) return;

    final bridgePaint = Paint()
      ..color = Colors.black
      ..strokeWidth = 2.0 * inv
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (int i = 0; i < controller.bridgeElements.length; i++) {
      final b = controller.bridgeElements[i];

      final aName = (b['nodeA'] ?? '').toString();
      final bName = (b['nodeB'] ?? '').toString();

      final Offset? savedPosA = b['posA'] is Offset
          ? b['posA'] as Offset
          : null;
      final Offset? savedPosB = b['posB'] is Offset
          ? b['posB'] as Offset
          : null;

      final posA = savedPosA ?? _nodePos[aName]?.firstOrNull;
      final posB = savedPosB ?? _nodePos[bName]?.firstOrNull;

      if (posA == null || posB == null) continue;

      final id = (b['id'] ?? '').toString();
      final name = (b['name'] ?? '?').toString();
      final type = (b['type'] ?? 'R').toString();
      final value = (b['value'] ?? '').toString();

      final dx = posB.dx - posA.dx;
      final dy = posB.dy - posA.dy;
      final len = sqrt(dx * dx + dy * dy);
      if (len < 1) continue;

      final direction = i.isEven ? 1.0 : -1.0;
      final bool longBridge = len > 180;
      final parallelIndex = controller.bridgeElements.take(i).where((other) {
        final otherA = (other['nodeA'] ?? '').toString();
        final otherB = (other['nodeB'] ?? '').toString();
        return (otherA == aName && otherB == bName) ||
            (otherA == bName && otherB == aName);
      }).length;
      final double offsetMag =
          ((longBridge ? 78.0 : 42.0) + parallelIndex * 36.0) * inv;

      final double bridgeY = posA.dy + offsetMag * direction;

      final Offset p0 = posA;
      final Offset p1 = Offset(posA.dx, bridgeY);
      final Offset p2 = Offset(posB.dx, bridgeY);
      final Offset p3 = posB;

      final double wireWv = wireWidth * inv;
      final Offset mid = Offset((posA.dx + posB.dx) / 2, bridgeY);

      final Rect hitRect = Rect.fromLTRB(
        min(p0.dx, p3.dx) - 18 * inv,
        min(min(p0.dy, p1.dy), min(p2.dy, p3.dy)) - 18 * inv,
        max(p0.dx, p3.dx) + 18 * inv,
        max(max(p0.dy, p1.dy), max(p2.dy, p3.dy)) + 18 * inv,
      );

      Rect paintRectForHit = hitRect;

      if (type == 'CHAIN') {
        final elems = (b['elements'] as List?) ?? [];
        final n = elems.length;

        // 两边竖线照常画
        canvas.drawLine(p0, p1, bridgePaint);
        canvas.drawLine(p2, p3, bridgePaint);

        if (n == 0) {
          canvas.drawLine(p1, p2, bridgePaint);

          _drawText(
            canvas,
            name,
            mid + Offset(-18 * inv, 8 * inv),
            Colors.teal,
            9,
            inv,
          );
        } else {
          final bool leftToRight = p1.dx <= p2.dx;

          final double leftX = min(p1.dx, p2.dx);
          final double rightX = max(p1.dx, p2.dx);
          final double span = rightX - leftX;

          // 给左右竖线留空间，避免元件贴到竖线
          final double sideClear = min(55.0 * inv, span * 0.22);

          final double elemAreaLeft = leftX + sideClear;
          final double elemAreaRight = rightX - sideClear;
          final double elemAreaSpan = elemAreaRight - elemAreaLeft;

          final List<Rect> elemRects = [];

          for (int j = 0; j < n; j++) {
            final double t = (j + 1.0) / (n + 1.0);
            final double x = elemAreaLeft + elemAreaSpan * t;
            final Offset pt = Offset(x, bridgeY);

            final e = elems[j] is Map
                ? Map<String, dynamic>.from(elems[j] as Map)
                : <String, dynamic>{};

            final eType = (e['type'] ?? 'R').toString();
            final eName = (e['name'] ?? '?').toString();
            final eVal = (e['value'] ?? '').toString();

            final Rect elemRect = _drawBridgeChainElemInline(
              canvas,
              inv,
              wireWv,
              pt,
              eType,
              eName,
              eVal,
            );

            elemRects.add(elemRect);
            final String eId = (e['id'] ?? '').toString();

            elementPositions.add({
              'id': eId,
              'element': {
                'id': eId,
                'type': eType,
                'name': eName,
                'value': eVal,
                'nodeA': e['n1'],
                'nodeB': e['n2'],

                // 关键：标记这是 bridge chain 里的单个元件
                'isBridge': true,
                'isBridgeChainElement': true,
                'bridgeId': id,
                'chainIndex': j,
                'parentBridgeName': name,
              },
              'name': eName,
              'type': eType,
              'isBridge': true,
              'isBridgeChainElement': true,
              'bridgeId': id,
              'chainIndex': j,
              'position': pt,
              'rect': elemRect.inflate(10 * inv),
              'paintRect': elemRect,
            });

            // 注册 bridge chain 的元件端点节点
            final String nLeft = (e['n1'] ?? '').toString();
            final String nRight = (e['n2'] ?? '').toString();

            final bool leftIsInternal =
                nLeft.isNotEmpty && nLeft != aName && nLeft != bName;

            final bool rightIsInternal =
                nRight.isNotEmpty && nRight != aName && nRight != bName;

            // 只注册 bridge 两端节点
            // 内部节点不要注册在元件端点，否则画面会很乱
            if (!leftIsInternal) {
              _registerNode(
                nLeft,
                Offset(elemRect.left, bridgeY),
                isComponentEndpoint: true,
              );
            }

            if (!rightIsInternal) {
              _registerNode(
                nRight,
                Offset(elemRect.right, bridgeY),
                isComponentEndpoint: true,
              );
            }
          }
          // 注册 bridge chain 的内部节点，例如 Rb1 和 Rb2 中间的 n3
          for (int j = 0; j < n - 1; j++) {
            final e1 = elems[j] is Map
                ? Map<String, dynamic>.from(elems[j] as Map)
                : <String, dynamic>{};

            final e2 = elems[j + 1] is Map
                ? Map<String, dynamic>.from(elems[j + 1] as Map)
                : <String, dynamic>{};

            final String midNode = (e1['n2'] ?? '').toString();
            final String nextLeftNode = (e2['n1'] ?? '').toString();

            if (midNode.isEmpty) continue;
            if (midNode != nextLeftNode) continue;

            final Rect r1 = elemRects[j];
            final Rect r2 = elemRects[j + 1];

            final Offset midPos = Offset((r1.right + r2.left) / 2.0, bridgeY);

            _registerNode(midNode, midPos, isComponentEndpoint: false);
          }
          final double gapPad = 3.0 * inv;

          if (elemRects.isNotEmpty) {
            if (leftToRight) {
              canvas.drawLine(
                p1,
                Offset(elemRects.first.left - gapPad, bridgeY),
                bridgePaint,
              );

              for (int j = 0; j < elemRects.length - 1; j++) {
                canvas.drawLine(
                  Offset(elemRects[j].right + gapPad, bridgeY),
                  Offset(elemRects[j + 1].left - gapPad, bridgeY),
                  bridgePaint,
                );
              }

              canvas.drawLine(
                Offset(elemRects.last.right + gapPad, bridgeY),
                p2,
                bridgePaint,
              );
            } else {
              canvas.drawLine(
                p1,
                Offset(elemRects.last.right + gapPad, bridgeY),
                bridgePaint,
              );

              for (int j = elemRects.length - 1; j > 0; j--) {
                canvas.drawLine(
                  Offset(elemRects[j].left - gapPad, bridgeY),
                  Offset(elemRects[j - 1].right + gapPad, bridgeY),
                  bridgePaint,
                );
              }

              canvas.drawLine(
                Offset(elemRects.first.left - gapPad, bridgeY),
                p2,
                bridgePaint,
              );
            }
          }
        }

        paintRectForHit = hitRect;
      } else {
        // ── Detect vertical bridge (nodeA and nodeB share the same x) ───────
        final bool isVertical =
            (posB.dx - posA.dx).abs() < 8.0 && (posB.dy - posA.dy).abs() > 20.0;

        if (isVertical) {
          // Draw element directly on the vertical line between posA and posB.
          // canvas.rotate(pi/2) maps component "left" → canvas top,
          // component "right" → canvas bottom.
          // For ISRC we XOR the reversed flag so the arrow points from A (top)
          // down toward B (bottom).
          final double midY = (posA.dy + posB.dy) / 2.0;
          final Offset midPt = Offset(posA.dx, midY);

          // Element size in component space (same values as _drawSingleBridgeElem).
          final bool isDiamond =
              type == 'VCCS' ||
              type == 'VCVS' ||
              type == 'CCCS' ||
              type == 'CCVS';
          final double elemW = (type == 'ISRC' || type == 'VSRC')
              ? 30.0 * inv
              : isDiamond
              ? 44.0 * inv
              : 34.0 * inv;
          final double elemH = (type == 'ISRC' || type == 'VSRC')
              ? 24.0 * inv
              : isDiamond
              ? 22.0 * inv
              : 14.0 * inv;

          // After rotate(pi/2), the element spans ±elemW/2 vertically in canvas.
          final double halfV = elemW / 2.0;
          final Offset topConn = Offset(posA.dx, midY - halfV);
          final Offset botConn = Offset(posA.dx, midY + halfV);

          // Wires above and below the element.
          canvas.drawLine(posA, topConn, bridgePaint);
          canvas.drawLine(botConn, posB, bridgePaint);

          // XOR the reversed flag: for ISRC the default (false) needs to become
          // true after the 90° rotation so the arrow points downward.
          final bool origReversed = b['reversed'] == true;
          final bool elemReversed = (type == 'ISRC')
              ? !origReversed
              : origReversed;

          canvas.save();
          canvas.translate(midPt.dx, midPt.dy);
          canvas.rotate(pi / 2);
          _drawComponent(
            canvas,
            Rect.fromCenter(center: Offset.zero, width: elemW, height: elemH),
            type,
            inv,
            wireWv,
            name,
            {...Map<String, dynamic>.from(b), 'reversed': elemReversed},
          );
          canvas.restore();

          // Label to the right of the element.
          final labelPos = midPt + Offset(elemH / 2 + 5 * inv, 4 * inv);
          if (b['currentLabel'] == 'tail' && type == 'ISRC') {
            _drawTailCurrentLabel(canvas, value, labelPos, inv);
          } else {
            _drawText(canvas, '$name  ${_formatCompValue(value)}', labelPos,
                Colors.teal, 8, inv);
          }

          // Register nodeA at top, nodeB at bottom.
          if (!_componentEndpoints.containsKey(aName)) {
            _registerNode(aName, topConn, isComponentEndpoint: true);
          }
          if (!_componentEndpoints.containsKey(bName)) {
            _registerNode(bName, botConn, isComponentEndpoint: true);
          }

          paintRectForHit = Rect.fromLTRB(
            midPt.dx - elemH / 2 - 4 * inv,
            min(posA.dy, posB.dy),
            midPt.dx + elemH / 2 + 4 * inv,
            max(posA.dy, posB.dy),
          );
        } else {
          // 单个 bridge：例如 Rb1 / Cb1 / Vb1 / Gb1
          final Rect elemRect = _drawSingleBridgeElem(
            canvas,
            inv,
            wireWv,
            mid,
            type,
            name,
            value,
            element: b,
          );
          // Only register bridge endpoint positions for nodes that are not
          // already pinned as component endpoints (terminals, op-amp pins).
          // If a terminal like VOUT is already registered at its true canvas
          // position, we must not overwrite it with the bridge-edge position,
          // because that would cause wires (e.g. OUT→VOUT) to route to the
          // bridge element rather than to the terminal dot.
          if (!_componentEndpoints.containsKey(aName)) {
            _registerNode(
              aName,
              Offset(elemRect.left, bridgeY),
              isComponentEndpoint: true,
            );
          }

          if (!_componentEndpoints.containsKey(bName)) {
            _registerNode(
              bName,
              Offset(elemRect.right, bridgeY),
              isComponentEndpoint: true,
            );
          }

          final double gapPad = 3.0 * inv;

          final Offset leftLead = Offset(elemRect.left - gapPad, bridgeY);
          final Offset rightLead = Offset(elemRect.right + gapPad, bridgeY);

          // 两边竖线
          canvas.drawLine(p0, p1, bridgePaint);
          canvas.drawLine(p2, p3, bridgePaint);

          // 横线中间留出元件位置
          if (p1.dx <= p2.dx) {
            canvas.drawLine(p1, leftLead, bridgePaint);
            canvas.drawLine(rightLead, p2, bridgePaint);
          } else {
            canvas.drawLine(p1, rightLead, bridgePaint);
            canvas.drawLine(leftLead, p2, bridgePaint);
          }

          paintRectForHit = elemRect.inflate(8 * inv);
        }
      }

      if (type != 'CHAIN') {
        elementPositions.add({
          'id': id,
          'element': {
            'type': type,
            'id': id,
            'name': name,
            'nodeA': b['nodeA'],
            'nodeB': b['nodeB'],
            'value': value,
            'parallel': b['parallel'] ?? false,
            'isBridge': true,
          },
          'name': name,
          'type': type,
          'isBridge': true,
          'position': mid,
          'rect': hitRect,
          'paintRect': paintRectForHit,
        });
      }
    }
  }

  Rect _drawBridgeChainElemInline(
    Canvas canvas,
    double inv,
    double wireWv,
    Offset center,
    String type,
    String name,
    String value,
  ) {
    double w;
    double h;

    if (type == 'VSRC' || type == 'ISRC') {
      w = 30.0 * inv;
      h = 24.0 * inv;
    } else if (type == 'C') {
      w = 28.0 * inv;
      h = 18.0 * inv;
    } else if (type == 'L') {
      w = 36.0 * inv;
      h = 16.0 * inv;
    } else if (type == 'VCCS' ||
        type == 'VCVS' ||
        type == 'CCCS' ||
        type == 'CCVS') {
      w = 44.0 * inv;
      h = 22.0 * inv;
    } else {
      w = 34.0 * inv;
      h = 14.0 * inv;
    }

    final Rect rect = Rect.fromCenter(center: center, width: w, height: h);

    _drawComponent(canvas, rect, type, inv, wireWv, name, {
      'type': type,
      'name': name,
      'value': value,
    });

    _drawText(
      canvas,
      '$name ${_formatCompValue(value)}',
      center + Offset(-18 * inv, h / 2 + 6 * inv),
      Colors.teal,
      8,
      inv,
    );

    return rect;
  }

  Rect _drawSingleBridgeElem(
    Canvas canvas,
    double inv,
    double wireWv,
    Offset center,
    String type,
    String name,
    String value, {
    Map<String, dynamic>? element,
  }) {
    double w;
    double h;

    if (type == 'VSRC' || type == 'ISRC') {
      w = 30.0 * inv;
      h = 24.0 * inv;
    } else if (type == 'VCCS' ||
        type == 'VCVS' ||
        type == 'CCCS' ||
        type == 'CCVS') {
      w = 44.0 * inv;
      h = 22.0 * inv;
    } else {
      w = 34.0 * inv;
      h = 14.0 * inv;
    }

    final Rect rect = Rect.fromCenter(center: center, width: w, height: h);

    _drawComponent(canvas, rect, type, inv, wireWv, name, {
      ...?element,
      'type': type,
      'name': name,
      'value': value,
    });

    final labelPos = center + Offset(-20 * inv, h / 2 + 6 * inv);
    if (element?['currentLabel'] == 'tail' && type == 'ISRC') {
      _drawTailCurrentLabel(canvas, value, labelPos, inv);
    } else {
      _drawText(canvas, '$name  ${_formatCompValue(value)}', labelPos,
          Colors.teal, 8, inv);
    }

    return rect;
  }

  void _drawConnectModeHighlights(Canvas canvas, double inv) {
    if (!controller.connectModeActive) return;

    void hl(String? nodeName, Color color) {
      if (nodeName == null) return;
      final positions = _nodePos[nodeName];
      if (positions == null || positions.isEmpty) return;
      for (final p in positions) {
        canvas.drawCircle(
          p,
          6 * inv,
          Paint()..color = color.withValues(alpha: 0.3),
        );
        canvas.drawCircle(
          p,
          6 * inv,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0 * inv,
        );
      }
    }

    hl(controller.connectNodeA, Colors.green);
    hl(controller.connectNodeB, Colors.orange);
  }

  _Terminals _drawNode({
    required Canvas canvas,
    required Map<String, dynamic> node,
    required double leftX,
    required double rightX,
    required double busY,
    required int parentGroupIndex,
    required List<Map<String, dynamic>> elementPositions,
    required Paint wirePaint,
    required double inv,
    required double wireWv,
    required double compWv,
    required double compHv,
    Map<String, dynamic>? parentGroup,
    int? branchIndex,
  }) {
    final t = (node['type'] ?? 'R').toString();

    if (t == 'Series') {
      return _drawSeriesNode(
        canvas: canvas,
        node: node,
        leftX: leftX,
        rightX: rightX,
        busY: busY,
        parentGroupIndex: parentGroupIndex,
        elementPositions: elementPositions,
        wirePaint: wirePaint,
        inv: inv,
        wireWv: wireWv,
        compWv: compWv,
        compHv: compHv,
        parentGroup: parentGroup ?? node,
        branchIndex: branchIndex,
      );
    }

    if (t == 'Parallel') {
      return _drawParallelNode(
        canvas: canvas,
        node: node,
        leftX: leftX,
        rightX: rightX,
        busY: busY,
        parentGroupIndex: parentGroupIndex,
        elementPositions: elementPositions,
        wirePaint: wirePaint,
        inv: inv,
        wireWv: wireWv,
        compWv: compWv,
        compHv: compHv,
        parentGroup: parentGroup ?? node,
        branchIndex: branchIndex,
      );
    }

    return _drawLeafElement(
      canvas: canvas,
      element: node,
      leftX: leftX,
      rightX: rightX,
      busY: busY,
      parentGroupIndex: parentGroupIndex,
      elementPositions: elementPositions,
      wirePaint: wirePaint,
      inv: inv,
      wireWv: wireWv,
      compWv: compWv,
      compHv: compHv,
      parentGroup: parentGroup,
      branchIndex: branchIndex,
    );
  }

  double _estimateNodeMinWidth(Map<String, dynamic> node) =>
      CircuitTreeLayout.minWidth(node);
  double _estimateTopGroupWidth(Map<String, dynamic> group) {
    final double w = _estimateNodeMinWidth(group);

    return w + 40.0;
  }

  // =========================

  // =========================
  _Terminals _drawSeriesNode({
    required Canvas canvas,
    required Map<String, dynamic> node,
    required double leftX,
    required double rightX,
    required double busY,
    required int parentGroupIndex,
    required List<Map<String, dynamic>> elementPositions,
    required Paint wirePaint,
    required double inv,
    required double wireWv,
    required double compWv,
    required double compHv,
    Map<String, dynamic>? parentGroup,
    int? branchIndex,
  }) {
    final List children = (node['elements'] ?? []) as List;
    if (children.isEmpty) {
      canvas.drawLine(Offset(leftX, busY), Offset(rightX, busY), wirePaint);
      return _Terminals(Offset(leftX, busY), Offset(rightX, busY));
    }

    final int n = children.length;
    final slots = CircuitTreeLayout.seriesSlots(node, leftX, rightX);
    _Terminals? firstT;
    _Terminals? prevT;
    for (int i = 0; i < n; i++) {
      final child = children[i];
      if (child is! Map<String, dynamic>) continue;

      final double innerL = slots[i].left;
      final double innerR = slots[i].right;
      final tChild = _drawNode(
        canvas: canvas,
        node: child,
        leftX: innerL,
        rightX: innerR,
        busY: busY,
        parentGroupIndex: parentGroupIndex,
        elementPositions: elementPositions,
        wirePaint: wirePaint,
        inv: inv,
        wireWv: wireWv,
        compWv: compWv,
        compHv: compHv,
        parentGroup: parentGroup,
        branchIndex: branchIndex,
      );

      firstT ??= tChild;

      if (prevT != null) {
        if (prevT.right.dx < tChild.left.dx) {
          canvas.drawLine(prevT.right, tChild.left, wirePaint);
        }

        final prevChild = children[i - 1];
        if (prevChild is Map<String, dynamic>) {
          final String? midNode = prevChild['nodeB'] as String?;
          if (midNode != null) {
            final Offset midPoint = Offset(
              (prevT.right.dx + tChild.left.dx) / 2,
              (prevT.right.dy + tChild.left.dy) / 2,
            );
            _registerNode(midNode, midPoint);
          }
        }
      }

      prevT = tChild;
    }

    if (firstT == null || prevT == null) {
      canvas.drawLine(Offset(leftX, busY), Offset(rightX, busY), wirePaint);
      return _Terminals(Offset(leftX, busY), Offset(rightX, busY));
    }

    if (leftX < firstT.left.dx) {
      canvas.drawLine(Offset(leftX, busY), firstT.left, wirePaint);
    }
    if (rightX > prevT.right.dx) {
      canvas.drawLine(prevT.right, Offset(rightX, busY), wirePaint);
    }

    return _Terminals(
      Offset(min(leftX, firstT.left.dx), busY),
      Offset(max(rightX, prevT.right.dx), busY),
    );
  }

  // =========================

  // =========================
  _Terminals _drawParallelNode({
    required Canvas canvas,
    required Map<String, dynamic> node,
    required double leftX,
    required double rightX,
    required double busY,
    required int parentGroupIndex,
    required List<Map<String, dynamic>> elementPositions,
    required Paint wirePaint,
    required double inv,
    required double wireWv,
    required double compWv,
    required double compHv,
    Map<String, dynamic>? parentGroup,
    int? branchIndex,
  }) {
    final List branches = (node['elements'] ?? []) as List;
    if (branches.isEmpty) {
      canvas.drawLine(Offset(leftX, busY), Offset(rightX, busY), wirePaint);
      return _Terminals(Offset(leftX, busY), Offset(rightX, busY));
    }

    final int n = branches.length;

    final ys = CircuitTreeLayout.parallelOffsets(
      node,
    ).map((offset) => busY + offset).toList();

    final double postTop = ys.reduce(min);
    final double postBottom = ys.reduce(max);

    final String? nL = node['nodeL'] as String?;
    final String? nR = node['nodeR'] as String?;

    _registerNode(nL, Offset(leftX, busY));
    _registerNode(nR, Offset(rightX, busY));

    canvas.drawLine(
      Offset(leftX, postTop),
      Offset(leftX, postBottom),
      wirePaint,
    );
    canvas.drawLine(
      Offset(rightX, postTop),
      Offset(rightX, postBottom),
      wirePaint,
    );

    canvas.drawLine(Offset(leftX, busY), Offset(leftX, postTop), wirePaint);
    canvas.drawLine(Offset(leftX, busY), Offset(leftX, postBottom), wirePaint);
    canvas.drawLine(Offset(rightX, busY), Offset(rightX, postTop), wirePaint);
    canvas.drawLine(
      Offset(rightX, busY),
      Offset(rightX, postBottom),
      wirePaint,
    );

    const double padX = CircuitTreeLayout.parallelPadding;

    for (int bi = 0; bi < n; bi++) {
      final br = branches[bi];
      if (br is! Map<String, dynamic>) continue;

      final double y = ys[bi];

      final tBranch = _drawNode(
        canvas: canvas,
        node: br,
        leftX: leftX + padX,
        rightX: rightX - padX,
        busY: y,
        parentGroupIndex: parentGroupIndex,
        elementPositions: elementPositions,
        wirePaint: wirePaint,
        inv: inv,
        wireWv: wireWv,
        compWv: compWv,
        compHv: compHv,
        parentGroup: parentGroup,
        branchIndex: bi,
      );

      if (leftX < tBranch.left.dx) {
        canvas.drawLine(Offset(leftX, y), tBranch.left, wirePaint);
      }
      if (rightX > tBranch.right.dx) {
        canvas.drawLine(tBranch.right, Offset(rightX, y), wirePaint);
      }
    }

    return _Terminals(Offset(leftX, busY), Offset(rightX, busY));
  }

  // =========================

  // =========================
  _Terminals _getElementTerminals(Rect rect, String type) {
    final double cy = rect.center.dy;

    switch (type) {
      case 'R':
      case 'L':
      case 'C':
      case 'WIRE':
        return _Terminals(Offset(rect.left, cy), Offset(rect.right, cy));

      case 'VSRC':
      case 'ISRC':
        final double r = min(rect.width, rect.height) * 0.52;
        return _Terminals(
          Offset(rect.center.dx - r, cy),
          Offset(rect.center.dx + r, cy),
        );

      case 'OPAMP':
        final double padX = rect.width * 0.12;
        final double pinGap = rect.width * 0.02;
        final double pinLen = rect.width * 0.15;
        final double outLen = rect.width * 0.18;

        final double leftPinX = (rect.left - pinGap) - pinLen;
        final double rightPinX = (rect.right - padX) + outLen;

        return _Terminals(Offset(leftPinX, cy), Offset(rightPinX, cy));

      default:
        return _Terminals(Offset(rect.left, cy), Offset(rect.right, cy));
    }
  }

  _Terminals _drawLeafElement({
    required Canvas canvas,
    required Map<String, dynamic> element,
    required double leftX,
    required double rightX,
    required double busY,
    required int parentGroupIndex,
    required List<Map<String, dynamic>> elementPositions,
    required Paint wirePaint,
    required double inv,
    required double wireWv,
    required double compWv,
    required double compHv,
    Map<String, dynamic>? parentGroup,
    int? branchIndex,
  }) {
    final String type = (element['type'] as String?) ?? 'R';
    final String name = (element['name'] as String?) ?? type;
    final String? id = element['id'] as String?;

    if (type == 'WIRE') {
      canvas.drawLine(Offset(leftX, busY), Offset(rightX, busY), wirePaint);

      final Rect hitRect = Rect.fromPoints(
        Offset(min(leftX, rightX), busY - hitInflate),
        Offset(max(leftX, rightX), busY + hitInflate),
      );

      elementPositions.add({
        'id': id,
        'element': element,
        'name': name,
        'position': Offset((leftX + rightX) / 2, busY),
        'rect': hitRect,
        'paintRect': hitRect,
        'groupIndex': parentGroupIndex,
        'group': parentGroup,
        'branchIndex': branchIndex,
        'busY': busY,
      });

      return _Terminals(Offset(leftX, busY), Offset(rightX, busY));
    }

    final double cx = (leftX + rightX) / 2;
    final double availW = max(0.0, rightX - leftX);
    final bool isDiamondElem =
        type == 'VCCS' || type == 'VCVS' || type == 'CCCS' || type == 'CCVS';
    final double drawW = min(isDiamondElem ? 44.0 : compWv, availW);
    final double drawH = isDiamondElem ? 22.0 : compHv;

    final Rect paintRect = Rect.fromCenter(
      center: Offset(cx, busY),
      width: drawW,
      height: drawH,
    );
    final Rect hitRect = paintRect.inflate(hitInflate);

    final _Terminals realT = _getElementTerminals(paintRect, type);
    if (leftX < realT.left.dx) {
      canvas.drawLine(Offset(leftX, busY), realT.left, wirePaint);
    }
    if (rightX > realT.right.dx) {
      canvas.drawLine(realT.right, Offset(rightX, busY), wirePaint);
    }

    if (showAllNodes) {
      final String? nodeA = element['nodeA'] as String?;
      final String? nodeB = element['nodeB'] as String?;

      if (nodeA != null) {
        _registerNode(nodeA, realT.left, isComponentEndpoint: true);
      }
      if (nodeB != null) {
        _registerNode(nodeB, realT.right, isComponentEndpoint: true);
      }
    }

    elementPositions.add({
      'id': id,
      'element': element,
      'name': name,
      'position': Offset(cx, busY),
      'rect': hitRect,
      'paintRect': paintRect,
      'groupIndex': parentGroupIndex,
      'group': parentGroup,
      'branchIndex': branchIndex,
      'busY': busY,
    });

    _drawComponent(canvas, paintRect, type, inv, wireWv, name, element);

    _drawNameAbove(
      canvas,
      name,
      isDiamondElem ? paintRect.translate(0, -6) : paintRect,
      Colors.black,
      11,
      inv,
    );

    final ctrl = element['controller'];
    final String rawVal = (ctrl is TextEditingController)
        ? ctrl.text
        : (element['value'] as String?) ?? '';
    final String fmtVal = _formatCompValue(rawVal);
    if (fmtVal.isNotEmpty) {
      _drawText(
        canvas,
        fmtVal,
        Offset(paintRect.center.dx - 10 * inv, paintRect.bottom + 3 * inv),
        Colors.black54,
        9,
        inv,
      );
    }

    return _Terminals(
      Offset(min(leftX, realT.left.dx), busY),
      Offset(max(rightX, realT.right.dx), busY),
    );
  }

  // =========================

  // =========================
  void _drawEmptyWirePositions(Canvas canvas, double inv, double wireWv) {
    final insertPaint = Paint()
      ..color = Colors.blue.withOpacity(0.7)
      ..style = PaintingStyle.fill;
    final selectedPaint = Paint()
      ..color = Colors.orange.withOpacity(0.9)
      ..style = PaintingStyle.fill;
    final borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(2.0, wireWv);

    for (var position in emptyWirePositions) {
      final bool isSelected = selectedInsertionPoint == position;
      final double rCore = (isSelected ? 8 : 6);
      final double rBorder = (isSelected ? 10 : 8);

      canvas.drawCircle(
        position,
        rCore,
        isSelected ? selectedPaint : insertPaint,
      );
      canvas.drawCircle(position, rBorder, borderPaint);
      _drawPlusIcon(canvas, position, rBorder, inv, wireWv);
    }
  }

  void _drawPlusIcon(
    Canvas canvas,
    Offset center,
    double size,
    double inv,
    double wireWv,
  ) {
    final iconPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = max(2.0 * inv, wireWv)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(center.dx - size / 3, center.dy),
      Offset(center.dx + size / 3, center.dy),
      iconPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - size / 3),
      Offset(center.dx, center.dy + size / 3),
      iconPaint,
    );
  }

  // =========================

  // =========================
  void _drawComponent(
    Canvas canvas,
    Rect rect,
    String type,
    double inv,
    double wireWv,
    String? elementName,
    Map<String, dynamic>? element,
  ) {
    final bool isHL =
        (highlightElement != null && elementName == highlightElement);

    final bool reversed = element?['reversed'] == true;

    switch (type) {
      case 'WIRE':
        return;
      case 'R':
        _drawResistor(canvas, rect, inv, wireWv, isHL);
        break;
      case 'L':
        _drawInductor(canvas, rect, inv, wireWv, isHL);
        break;
      case 'C':
        _drawCapacitor(canvas, rect, inv, wireWv, isHL);
        break;
      case 'VSRC':
        _drawVoltageSource(canvas, rect, inv, wireWv, isHL, reversed: reversed);
        break;
      case 'ISRC':
        _drawCurrentSource(
          canvas,
          rect,
          inv,
          wireWv,
          isHL,
          reversed: reversed,
          color: element?['symbolColor'] == 'green'
              ? Colors.green
              : Colors.red,
        );
        break;
      case 'VCCS':
        _drawVccs(canvas, rect, inv, wireWv, isHL, reversed: reversed);
        break;
      case 'VCVS':
        _drawVcvs(canvas, rect, inv, wireWv, isHL, reversed: reversed);
        break;
      case 'CCCS':
        _drawCccs(canvas, rect, inv, wireWv, isHL, reversed: reversed);
        break;
      case 'CCVS':
        _drawCcvs(canvas, rect, inv, wireWv, isHL, reversed: reversed);
        break;
      case 'NMOS':
        _drawNmos(canvas, rect, inv, wireWv, isHL);
        break;
      case 'PMOS':
        _drawPmos(canvas, rect, inv, wireWv, isHL);
        break;
      default:
        _drawResistor(canvas, rect, inv, wireWv, isHL);
    }
  }

  void _drawWires(
    Canvas canvas,
    Paint wirePaint,
    List<Map<String, dynamic>> elementPositions,
  ) {
    const double feedbackLift = 42.0;

    const double inputLeftBase = 26.0;

    const double inputLeftExtra = 18.0;
    const double inputBendExtra = 18.0;

    const double bendGap = 14.0;

    const double nearDxThreshold = 6.0;

    for (final w in wireConnections) {
      final String? n1 = w['n1'];
      final String? n2 = w['n2'];

      final pts1 = _nodePos[n1] ?? nodePositions[n1];
      final pts2 = _nodePos[n2] ?? nodePositions[n2];
      if (pts1 == null || pts1.isEmpty || pts2 == null || pts2.isEmpty) {
        continue;
      }

      Offset p1 = pts1.first;
      Offset p2 = pts2.first;

      final bestP1 = _bestNodePoint(n1, p2);
      if (bestP1 != null) p1 = bestP1;

      final bestP2 = _bestNodePoint(n2, p1);
      if (bestP2 != null) p2 = bestP2;

      Path path;
      Offset clickPos;

      // =========================

      // =========================
      if (_isFeedbackWire(n1, n2)) {
        final bool n1IsOut = _isOpAmpOutputPin(n1);
        final Offset outP = n1IsOut ? p1 : p2;
        final Offset inP = n1IsOut ? p2 : p1;

        final bool goDown = outP.dy <= inP.dy;

        final double feedbackY = goDown
            ? max(outP.dy, inP.dy) + feedbackLift
            : min(outP.dy, inP.dy) - feedbackLift;

        path = Path()
          ..moveTo(inP.dx, inP.dy)
          ..lineTo(inP.dx, feedbackY)
          ..lineTo(outP.dx, feedbackY)
          ..lineTo(outP.dx, outP.dy);

        clickPos = Offset((inP.dx + outP.dx) / 2, feedbackY);
      }
      // =========================
      // =========================
      else if (_isOpAmpInputPin(n1) || _isOpAmpInputPin(n2)) {
        final bool n1IsInput = _isOpAmpInputPin(n1);
        final String? pinNode = n1IsInput ? n1 : n2;
        final Offset pinP = n1IsInput ? p1 : p2;
        final Offset otherP = n1IsInput ? p2 : p1;

        final bool isINN = pinNode?.endsWith('_INN') ?? false;

        final double firstLeftX = pinP.dx - inputLeftBase;

        if (pinP.dx > otherP.dx + nearDxThreshold) {
          path = Path()
            ..moveTo(pinP.dx, pinP.dy)
            ..lineTo(otherP.dx, pinP.dy)
            ..lineTo(otherP.dx, otherP.dy);

          clickPos = Offset(otherP.dx, pinP.dy);
        } else {
          double extraLeft = 0.0;
          double extraBend = 0.0;

          if (isINN) {
            extraLeft = inputLeftExtra;
            extraBend = inputBendExtra + 12.0;
          }

          final double secondLeftX = firstLeftX - extraLeft;

          final double trunkY = otherP.dy;

          final double bendY = (pinP.dy < trunkY)
              ? (trunkY - bendGap - extraBend)
              : (trunkY + bendGap + extraBend);

          path = Path()
            ..moveTo(pinP.dx, pinP.dy)
            ..lineTo(secondLeftX, pinP.dy)
            ..lineTo(secondLeftX, bendY)
            ..lineTo(otherP.dx, bendY)
            ..lineTo(otherP.dx, otherP.dy);

          clickPos = Offset(secondLeftX, bendY);
        }
      }
      // =========================
      else if (_isOpAmpOutputPin(n1) || _isOpAmpOutputPin(n2)) {
        final bool n1IsOutput = _isOpAmpOutputPin(n1);
        final Offset pinP = n1IsOutput ? p1 : p2;
        final Offset otherP = n1IsOutput ? p2 : p1;

        const double outputRightBase = 26.0;
        const double outputRightExtra = 18.0;

        if (pinP.dx < otherP.dx - nearDxThreshold) {
          path = Path()
            ..moveTo(pinP.dx, pinP.dy)
            ..lineTo(otherP.dx, pinP.dy)
            ..lineTo(otherP.dx, otherP.dy);

          clickPos = Offset(otherP.dx, pinP.dy);
        } else {
          final double rightX = pinP.dx + outputRightBase + outputRightExtra;

          final double midY = max(pinP.dy, otherP.dy) + 18.0;

          path = Path()
            ..moveTo(pinP.dx, pinP.dy)
            ..lineTo(rightX, pinP.dy)
            ..lineTo(rightX, midY)
            ..lineTo(otherP.dx, midY)
            ..lineTo(otherP.dx, otherP.dy);

          clickPos = Offset(rightX, midY);
        }
      }
      // =========================
      // =========================
      else {
        if ((p1.dx - p2.dx).abs() < nearDxThreshold) {
          path = Path()
            ..moveTo(p1.dx, p1.dy)
            ..lineTo(p1.dx, p2.dy)
            ..lineTo(p2.dx, p2.dy);

          clickPos = Offset(p1.dx, (p1.dy + p2.dy) / 2);
        } else {
          path = Path()
            ..moveTo(p1.dx, p1.dy)
            ..lineTo(p2.dx, p1.dy)
            ..lineTo(p2.dx, p2.dy);

          clickPos = Offset(p2.dx, p1.dy);
        }
      }

      canvas.drawPath(path, wirePaint);

      final Rect hitRect = path.getBounds().inflate(hitInflate);

      Map<String, dynamic>? wireObj;
      for (final ww in wires) {
        final a = ww['nodeA'];
        final b = ww['nodeB'];
        if ((a == n1 && b == n2) || (a == n2 && b == n1)) {
          wireObj = ww;
          break;
        }
      }

      if (wireObj != null) {
        elementPositions.add({
          'id': wireObj['id'],
          'element': wireObj,
          'name': wireObj['name'] ?? 'Wire',
          'type': 'WIRE',
          'position': clickPos,
          'rect': hitRect,
          'paintRect': hitRect,
        });
      }
    }
  }

  Offset? _bestNodePoint(String? nodeName, Offset target) {
    final pts = _nodePos[nodeName] ?? nodePositions[nodeName];
    if (pts == null || pts.isEmpty) return null;

    Offset best = pts.first;
    double bestScore = double.infinity;

    for (final p in pts) {
      final dx = (p.dx - target.dx).abs();
      final dy = (p.dy - target.dy).abs();

      final score = dx + dy;

      if (score < bestScore) {
        best = p;
        bestScore = score;
      }
    }

    return best;
  }

  bool _isOpAmpInputPin(String? n) {
    if (n == null) return false;
    return n.endsWith('_INP') || n.endsWith('_INN');
  }

  bool _isOpAmpOutputPin(String? n) {
    if (n == null) return false;
    return n.endsWith('_OUT');
  }

  bool _isFeedbackWire(String? a, String? b) {
    if (a == null || b == null) return false;

    final aOut = _isOpAmpOutputPin(a);
    final bOut = _isOpAmpOutputPin(b);
    final aIn = _isOpAmpInputPin(a);
    final bIn = _isOpAmpInputPin(b);

    return (aOut && bIn) || (bOut && aIn);
  }

  void _drawResistor(
    Canvas canvas,
    Rect rect,
    double inv,
    double wireWv,
    bool isHL,
  ) {
    final Paint p = Paint()
      ..color = isHL ? Colors.red : Colors.green
      ..strokeWidth = max(2.0 * inv, wireWv)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final Path path = Path();
    final double midY = rect.center.dy;
    final double zigH = rect.height / 2;
    final double segW = rect.width / 6;

    path.moveTo(rect.left, midY);
    path.lineTo(rect.left + 1 * segW, midY - zigH);
    path.lineTo(rect.left + 2 * segW, midY + zigH);
    path.lineTo(rect.left + 3 * segW, midY - zigH);
    path.lineTo(rect.left + 4 * segW, midY + zigH);
    path.lineTo(rect.left + 5 * segW, midY - zigH);
    path.lineTo(rect.right, midY);

    canvas.drawPath(path, p);
  }

  void _drawInductor(
    Canvas canvas,
    Rect rect,
    double inv,
    double wireWv,
    bool isHL,
  ) {
    final Paint p = Paint()
      ..color = isHL ? Colors.red : Colors.deepPurple
      ..strokeWidth = max(2.0 * inv, wireWv)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final double midY = rect.center.dy;
    final int n = 4;
    final double pitch = rect.width / n;
    final double r = pitch / 2; // each arc fits its own slot — no overlap

    double x = rect.left;
    for (int i = 0; i < n; i++) {
      final Rect arcRect = Rect.fromCircle(
        center: Offset(x + pitch / 2, midY),
        radius: r,
      );
      canvas.drawArc(arcRect, pi, pi, false, p);
      x += pitch;
    }
  }

  void _drawCapacitor(
    Canvas canvas,
    Rect rect,
    double inv,
    double wireWv,
    bool isHL,
  ) {
    final Paint p = Paint()
      ..color = isHL ? Colors.red : Colors.blue
      ..strokeWidth = max(2.0 * inv, wireWv)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final double midY = rect.center.dy;
    final double plateGap = rect.width * 0.18;
    final double plateH = rect.height;

    final double cx = rect.center.dx;
    final double leftPlateX = cx - plateGap / 2;
    final double rightPlateX = cx + plateGap / 2;

    canvas.drawLine(
      Offset(leftPlateX, midY - plateH / 2),
      Offset(leftPlateX, midY + plateH / 2),
      p,
    );
    canvas.drawLine(
      Offset(rightPlateX, midY - plateH / 2),
      Offset(rightPlateX, midY + plateH / 2),
      p,
    );
  }

  void _drawVoltageSource(
    Canvas canvas,
    Rect rect,
    double inv,
    double wireWv,
    bool isHL, {
    bool reversed = false,
  }) {
    final Paint p = Paint()
      ..color = isHL ? Colors.redAccent : Colors.red
      ..strokeWidth = max(1.8 * inv, wireWv * 0.9)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    final Offset c = rect.center;

    final double r = min(rect.width, rect.height) * 0.48;

    canvas.drawCircle(c, r, p);

    final Offset leftCenter = Offset(c.dx - r * 0.45, c.dy);
    final Offset rightCenter = Offset(c.dx + r * 0.45, c.dy);

    final Offset plusPos = reversed ? rightCenter : leftCenter;
    final Offset minusPos = reversed ? leftCenter : rightCenter;

    final double signHalf = r * 0.22;

    p.strokeWidth = max(1.5 * inv, wireWv * 0.7);

    canvas.drawLine(
      Offset(plusPos.dx - signHalf, plusPos.dy),
      Offset(plusPos.dx + signHalf, plusPos.dy),
      p,
    );

    canvas.drawLine(
      Offset(plusPos.dx, plusPos.dy - signHalf),
      Offset(plusPos.dx, plusPos.dy + signHalf),
      p,
    );

    canvas.drawLine(
      Offset(minusPos.dx - signHalf, minusPos.dy),
      Offset(minusPos.dx + signHalf, minusPos.dy),
      p,
    );
  }

  void _drawCurrentSource(
    Canvas canvas,
    Rect rect,
    double inv,
    double wireWv,
    bool isHL, {
    bool reversed = false,
    Color color = Colors.red,
  }) {
    final Paint p = Paint()
      ..color = color
      ..strokeWidth = max(2.5 * inv, 1.2)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    final Paint fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final Offset c = rect.center;

    final double r = min(rect.width, rect.height) * 0.48;

    canvas.drawCircle(c, r, p);

    final Offset left = Offset(c.dx - r * 0.35, c.dy);
    final Offset right = Offset(c.dx + r * 0.35, c.dy);

    final double totalLen = (right.dx - left.dx).abs();

    final double arrowLen = min(7 * inv, totalLen * 0.35);
    final double arrowW = max(5 * inv, 2.0);

    if (!reversed) {
      final double minGap = 2 * inv;
      final double shaftX = min(right.dx - minGap, left.dx + arrowLen);

      final Offset shaftEnd = Offset(shaftX, left.dy);
      canvas.drawLine(right, shaftEnd, p);

      final Path arrow = Path()
        ..moveTo(left.dx, left.dy)
        ..lineTo(left.dx + arrowLen, left.dy - arrowW)
        ..lineTo(left.dx + arrowLen, left.dy + arrowW)
        ..close();

      canvas.drawPath(arrow, fill);
    } else {
      final double minGap = 2 * inv;
      final double shaftX = max(left.dx + minGap, right.dx - arrowLen);

      final Offset shaftEnd = Offset(shaftX, right.dy);
      canvas.drawLine(left, shaftEnd, p);

      final Path arrow = Path()
        ..moveTo(right.dx, right.dy)
        ..lineTo(right.dx - arrowLen, right.dy - arrowW)
        ..lineTo(right.dx - arrowLen, right.dy + arrowW)
        ..close();

      canvas.drawPath(arrow, fill);
    }
  }

  void _drawVccs(
    Canvas canvas,
    Rect rect,
    double inv,
    double wireWv,
    bool isHL, {
    bool reversed = false,
  }) {
    final Paint p = Paint()
      ..color = isHL ? Colors.red : Colors.teal
      ..strokeWidth = max(2.0 * inv, wireWv)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    final Paint fill = Paint()
      ..color = p.color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final Offset c = rect.center;
    final double rx = rect.width * 0.5;
    final double ry = rect.height * 0.45;

    _drawDiamond(canvas, c, rx, ry, p);

    final Offset left = Offset(c.dx - rx * 0.75, c.dy);
    final Offset right = Offset(c.dx + rx * 0.75, c.dy);

    canvas.drawLine(left, right, p);

    if (!reversed) {
      final Path arrow = Path()
        ..moveTo(right.dx, right.dy)
        ..lineTo(right.dx - 6 * inv, right.dy - 4 * inv)
        ..lineTo(right.dx - 6 * inv, right.dy + 4 * inv)
        ..close();
      canvas.drawPath(arrow, fill);
    } else {
      final Path arrow = Path()
        ..moveTo(left.dx, left.dy)
        ..lineTo(left.dx + 6 * inv, left.dy - 4 * inv)
        ..lineTo(left.dx + 6 * inv, left.dy + 4 * inv)
        ..close();
      canvas.drawPath(arrow, fill);
    }

    _drawText(
      canvas,
      'gm',
      Offset(c.dx - 8 * inv, c.dy - ry - 14 * inv),
      p.color,
      10,
      inv,
    );
  }

  void _drawCccs(
    Canvas canvas,
    Rect rect,
    double inv,
    double wireWv,
    bool isHL, {
    bool reversed = false,
  }) {
    final Paint p = Paint()
      ..color = isHL ? Colors.red : Colors.teal
      ..strokeWidth = max(2.0 * inv, wireWv)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    final Paint fill = Paint()
      ..color = p.color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final Offset c = rect.center;
    final double rx = rect.width * 0.5;
    final double ry = rect.height * 0.45;

    _drawDiamond(canvas, c, rx, ry, p);

    final Offset left = Offset(c.dx - rx * 0.75, c.dy);
    final Offset right = Offset(c.dx + rx * 0.75, c.dy);

    canvas.drawLine(left, right, p);

    if (!reversed) {
      final Path arrow = Path()
        ..moveTo(right.dx, right.dy)
        ..lineTo(right.dx - 6 * inv, right.dy - 4 * inv)
        ..lineTo(right.dx - 6 * inv, right.dy + 4 * inv)
        ..close();
      canvas.drawPath(arrow, fill);
    } else {
      final Path arrow = Path()
        ..moveTo(left.dx, left.dy)
        ..lineTo(left.dx + 6 * inv, left.dy - 4 * inv)
        ..lineTo(left.dx + 6 * inv, left.dy + 4 * inv)
        ..close();
      canvas.drawPath(arrow, fill);
    }

    _drawText(
      canvas,
      'βI',
      Offset(c.dx - 10 * inv, c.dy - ry - 14 * inv),
      p.color,
      10,
      inv,
    );
  }

  void _drawVcvs(
    Canvas canvas,
    Rect rect,
    double inv,
    double wireWv,
    bool isHL, {
    bool reversed = false,
  }) {
    final Paint p = Paint()
      ..color = isHL ? Colors.red : Colors.teal
      ..strokeWidth = max(2.0 * inv, wireWv)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    final Offset c = rect.center;
    final double rx = rect.width * 0.5;
    final double ry = rect.height * 0.45;

    _drawDiamond(canvas, c, rx, ry, p);
    _drawPlusMinus(canvas, c, rx, inv, p, reversed: reversed);

    _drawText(
      canvas,
      'μ',
      Offset(c.dx - 5 * inv, c.dy - ry - 14 * inv),
      p.color,
      10,
      inv,
    );
  }

  void _drawCcvs(
    Canvas canvas,
    Rect rect,
    double inv,
    double wireWv,
    bool isHL, {
    bool reversed = false,
  }) {
    final Paint p = Paint()
      ..color = isHL ? Colors.red : Colors.teal
      ..strokeWidth = max(2.0 * inv, wireWv)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    final Offset c = rect.center;
    final double rx = rect.width * 0.5;
    final double ry = rect.height * 0.45;

    _drawDiamond(canvas, c, rx, ry, p);
    _drawPlusMinus(canvas, c, rx, inv, p, reversed: reversed);

    _drawText(
      canvas,
      'rm',
      Offset(c.dx - 8 * inv, c.dy - ry - 14 * inv),
      p.color,
      10,
      inv,
    );
  }

  void _drawPlusMinus(
    Canvas canvas,
    Offset c,
    double rx,
    double inv,
    Paint p, {
    bool reversed = false,
  }) {
    final double offsetX = rx * 0.55;
    final double armLen = 5 * inv;

    final double plusX = reversed ? -offsetX : offsetX;
    final double minusX = reversed ? offsetX : -offsetX;

    // -
    canvas.drawLine(
      Offset(c.dx + minusX - armLen, c.dy),
      Offset(c.dx + minusX + armLen, c.dy),
      p,
    );

    // +
    canvas.drawLine(
      Offset(c.dx + plusX, c.dy - armLen),
      Offset(c.dx + plusX, c.dy + armLen),
      p,
    );
    canvas.drawLine(
      Offset(c.dx + plusX - armLen, c.dy),
      Offset(c.dx + plusX + armLen, c.dy),
      p,
    );
  }

  void _drawDiamond(Canvas canvas, Offset c, double rx, double ry, Paint p) {
    final Path diamond = Path()
      ..moveTo(c.dx, c.dy - ry)
      ..lineTo(c.dx + rx, c.dy)
      ..lineTo(c.dx, c.dy + ry)
      ..lineTo(c.dx - rx, c.dy)
      ..close();
    canvas.drawPath(diamond, p);
  }

  void _drawMnaOpAmps(
    Canvas canvas,
    List<Map<String, dynamic>> elementPositions,
    Paint wirePaint,
    double inv,
  ) {
    for (final op in mnaOpAmps) {
      final Offset pos = (op['position'] as Offset?) ?? const Offset(400, 200);
      final String id = (op['id'] ?? '').toString();
      final String name = (op['name'] ?? 'OPAMP').toString();
      final Map<String, dynamic> pinNodes = Map<String, dynamic>.from(
        op['pinNodes'] ?? {},
      );

      final String? np = pinNodes['INP']?.toString();
      final String? nn = pinNodes['INN']?.toString();
      final String? no = pinNodes['OUT']?.toString();

      final double bodyW = 56.0 * inv;
      final double bodyH = 72.0 * inv;
      final double pinLen = 18.0 * inv;
      final double hitR = 8.0 * inv;

      final double cx = pos.dx;
      final double cy = pos.dy;

      final Offset topLeft = Offset(cx - bodyW / 2, cy - bodyH / 2);
      final Offset bottomLeft = Offset(cx - bodyW / 2, cy + bodyH / 2);
      final Offset tip = Offset(cx + bodyW / 2, cy);

      final Path tri = Path()
        ..moveTo(topLeft.dx, topLeft.dy)
        ..lineTo(bottomLeft.dx, bottomLeft.dy)
        ..lineTo(tip.dx, tip.dy)
        ..close();

      final Paint bodyPaint = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.fill;

      final Paint bodyStroke = Paint()
        ..color = Colors.black
        ..strokeWidth = max(1.2, 1.6 * inv)
        ..style = PaintingStyle.stroke;

      canvas.drawPath(tri, bodyPaint);
      canvas.drawPath(tri, bodyStroke);

      final Offset inpPos = Offset(cx - bodyW / 2 - pinLen, cy - bodyH * 0.22);
      final Offset innPos = Offset(cx - bodyW / 2 - pinLen, cy + bodyH * 0.22);
      final Offset outPos = Offset(cx + bodyW / 2 + pinLen, cy);

      final Offset inpBody = Offset(cx - bodyW / 2, cy - bodyH * 0.22);
      final Offset innBody = Offset(cx - bodyW / 2, cy + bodyH * 0.22);
      final Offset outBody = Offset(cx + bodyW / 2, cy);

      canvas.drawLine(inpPos, inpBody, wirePaint);
      canvas.drawLine(innPos, innBody, wirePaint);
      canvas.drawLine(outBody, outPos, wirePaint);

      _drawTinyText(
        canvas,
        '+',
        Offset(inpBody.dx + 6 * inv, inpBody.dy - 8 * inv),
        10 * inv,
      );
      _drawTinyText(
        canvas,
        '-',
        Offset(innBody.dx + 6 * inv, innBody.dy - 8 * inv),
        10 * inv,
      );

      _drawTinyText(
        canvas,
        name,
        Offset(cx - 10 * inv, cy - 8 * inv),
        10 * inv,
        bold: true,
      );

      _registerNode(np, inpPos);
      _registerNode(nn, innPos);
      _registerNode(no, outPos);

      final Rect bodyRect = Rect.fromCenter(
        center: pos,
        width: bodyW,
        height: bodyH,
      ).inflate(hitInflate);

      elementPositions.add({
        'id': id,
        'element': op,
        'name': name,
        'type': 'OPAMP',
        'position': pos,
        'rect': bodyRect,
        'paintRect': bodyRect,
      });

      void addPinHit(String? pinName, Offset p, String pinLabel) {
        if (pinName == null) return;
        final rect = Rect.fromCircle(
          center: p,
          radius: hitR,
        ).inflate(hitInflate);

        elementPositions.add({
          'id': '${id}_$pinLabel',
          'element': {
            'type': 'OPAMP_PIN',
            'parentId': id,
            'parent': op,
            'pin': pinLabel,
            'nodeName': pinName,
          },
          'name': '$name:$pinLabel',
          'type': 'OPAMP_PIN',
          'position': p,
          'rect': rect,
          'paintRect': rect,
        });
      }

      addPinHit(np, inpPos, 'INP');
      addPinHit(nn, innPos, 'INN');
      addPinHit(no, outPos, 'OUT');
    }
  }

  void _drawMnaMosfets(
    Canvas canvas,
    List<Map<String, dynamic>> elementPositions,
    Paint wirePaint,
    double inv,
  ) {
    for (final mos in mnaMosfets) {
      final Offset pos = (mos['position'] as Offset?) ?? const Offset(420, 200);
      final String id = (mos['id'] ?? '').toString();
      final String type = (mos['type'] ?? 'NMOS').toString();
      final String name = (mos['name'] ?? type).toString();

      final Map<String, dynamic> pinNodes = Map<String, dynamic>.from(
        mos['pinNodes'] ?? {},
      );

      final String? nd = pinNodes['D']?.toString();
      final String? ng = pinNodes['G']?.toString();
      final String? ns = pinNodes['S']?.toString();

      final double bodyW = 52.0 * inv;
      final double bodyH = 72.0 * inv;
      final double pinLen = 18.0 * inv;
      final double hitR = 8.0 * inv;

      final Rect rect = Rect.fromCenter(
        center: pos,
        width: bodyW,
        height: bodyH,
      );

      final bool isHL = highlightElement != null && highlightElement == name;

      if (type == 'PMOS') {
        _drawPmos(canvas, rect, inv, wireWidth * inv, isHL);
      } else {
        _drawNmos(canvas, rect, inv, wireWidth * inv, isHL);
      }

      late final Offset dPos;
      late final Offset dBody;
      late final Offset sPos;
      late final Offset sBody;

      if (type == 'PMOS') {
        sPos = Offset(rect.center.dx, rect.top - pinLen);
        sBody = Offset(rect.center.dx, rect.top);

        dPos = Offset(rect.center.dx, rect.bottom + pinLen);
        dBody = Offset(rect.center.dx, rect.bottom);
      } else {
        dPos = Offset(rect.center.dx, rect.top - pinLen);
        dBody = Offset(rect.center.dx, rect.top);

        sPos = Offset(rect.center.dx, rect.bottom + pinLen);
        sBody = Offset(rect.center.dx, rect.bottom);
      }

      final Offset gPos = Offset(rect.left - pinLen, rect.center.dy);
      final Offset gBody = Offset(rect.left, rect.center.dy);

      canvas.drawLine(dPos, dBody, wirePaint);
      canvas.drawLine(sBody, sPos, wirePaint);
      canvas.drawLine(gPos, gBody, wirePaint);

      _drawTinyText(
        canvas,
        name,
        Offset(rect.right + 4 * inv, rect.top + 4 * inv),
        10 * inv,
        bold: true,
      );

      _registerNode(nd, dPos, isComponentEndpoint: true);
      _registerNode(ng, gPos, isComponentEndpoint: true);
      _registerNode(ns, sPos, isComponentEndpoint: true);
      final dTextOffset = type == 'PMOS'
          ? Offset(4 * inv, 2 * inv)
          : Offset(4 * inv, -10 * inv);

      final sTextOffset = type == 'PMOS'
          ? Offset(4 * inv, -10 * inv)
          : Offset(4 * inv, 2 * inv);

      if (nd != null) {
        _drawTinyText(
          canvas,
          controller.prettySolveName(nd),
          dPos + dTextOffset,
          9 * inv,
        );
      }

      if (ns != null) {
        _drawTinyText(
          canvas,
          controller.prettySolveName(ns),
          sPos + sTextOffset,
          9 * inv,
        );
      }

      final Rect bodyRect = rect.inflate(hitInflate);

      elementPositions.add({
        'id': id,
        'element': mos,
        'name': name,
        'type': type,
        'position': pos,
        'rect': bodyRect,
        'paintRect': bodyRect,
      });

      void addPinHit(String? nodeName, Offset p, String pinLabel) {
        if (nodeName == null || nodeName.isEmpty) return;

        elementPositions.add({
          'id': '${id}_$pinLabel',
          'element': {
            'type': 'MOS_PIN',
            'parentId': id,
            'parent': mos,
            'pin': pinLabel,
            'nodeName': nodeName,
          },
          'name': '$name:$pinLabel',
          'type': 'MOS_PIN',
          'position': p,
          'rect': Rect.fromCircle(center: p, radius: hitR).inflate(hitInflate),
          'paintRect': Rect.fromCircle(center: p, radius: hitR),
        });
      }

      addPinHit(nd, dPos, 'D');
      addPinHit(ng, gPos, 'G');
      addPinHit(ns, sPos, 'S');
    }
  }

  void _drawTerminals(
    Canvas canvas,
    List<Map<String, dynamic>> elementPositions,
    double inv,
  ) {
    for (final t in terminals) {
      final Offset pos = (t['position'] as Offset?) ?? const Offset(100, 100);
      final String id = (t['id'] ?? '').toString();
      final String name = (t['name'] ?? 'T').toString();
      final String node = (t['node'] ?? name).toString();

      final Paint p = Paint()
        ..color = Colors.orange
        ..style = PaintingStyle.fill;

      canvas.drawCircle(pos, 5 * inv, p);

      _drawText(
        canvas,
        name,
        pos + Offset(8 * inv, -8 * inv),
        Colors.orange,
        11,
        inv,
      );

      _registerNode(node, pos, isComponentEndpoint: true);

      final rect = Rect.fromCircle(
        center: pos,
        radius: 10 * inv,
      ).inflate(hitInflate);

      elementPositions.add({
        'id': id,
        'element': {
          'type': 'TERMINAL',
          'id': id,
          'name': name,
          'nodeName': node,
          'fixedVoltage': t['fixedVoltage'],
          'acAmplitude': t['acAmplitude'],
        },
        'name': name,
        'type': 'TERMINAL',
        'isTerminal': true,
        'position': pos,
        'rect': rect,
        'paintRect': rect,
      });
    }
  }

  void _drawNmos(
    Canvas canvas,
    Rect rect,
    double inv,
    double wireWv,
    bool isHL,
  ) {
    drawMosSymbol(
      canvas,
      rect,
      isNmos: true,
      color: isHL ? Colors.red : Colors.indigo,
      strokeWidth: max(1.2 * inv, wireWv * 0.75),
      fontSize: 9 * inv,
    );
  }

  void _drawPmos(
    Canvas canvas,
    Rect rect,
    double inv,
    double wireWv,
    bool isHL,
  ) {
    drawMosSymbol(
      canvas,
      rect,
      isNmos: false,
      sourceAtTop: true,
      color: isHL ? Colors.red : Colors.indigo,
      strokeWidth: max(1.2 * inv, wireWv * 0.75),
      fontSize: 9 * inv,
    );
  }

  void _drawTinyText(
    Canvas canvas,
    String text,
    Offset pos,
    double fontSize, {
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: Colors.black,
          fontSize: fontSize,
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    tp.paint(canvas, pos);
  }

  void _drawNameAbove(
    Canvas canvas,
    String name,
    Rect rect,
    Color color,
    double size,
    double inv,
  ) {
    if (name.isEmpty) return;

    final bool isOpAmp = name.startsWith('U');

    final tp = TextPainter(
      text: TextSpan(
        text: name,
        style: TextStyle(
          color: isOpAmp ? Colors.orange : color,
          fontSize: max(size * inv, 8.0),
          fontWeight: isOpAmp ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    tp.paint(
      canvas,
      Offset(rect.center.dx - tp.width / 2, rect.top - tp.height - 2),
    );
  }

  // Format a raw numeric value string with SI prefix (k / M) when appropriate.
  // Non-numeric strings are returned unchanged.
  String _formatCompValue(String raw) {
    return formatComponentLabel(raw);
  }

  String _engFmt(double v) {
    if (v == 0) return '0';
    final double abs = v.abs();
    const prefixes = [
      [1e9, 'G'],
      [1e6, 'M'],
      [1e3, 'k'],
      [1.0, ''],
      [1e-3, 'm'],
      [1e-6, 'μ'],
      [1e-9, 'n'],
      [1e-12, 'p'],
    ];
    for (final row in prefixes) {
      final double scale = row[0] as double;
      final String pfx = row[1] as String;
      if (abs >= scale * 0.999) {
        final String s = (v / scale).toDisplay();
        return '$s$pfx';
      }
    }
    return v.toDisplay();
  }

  void _drawTailCurrentLabel(Canvas canvas, String raw, Offset pos, double inv) {
    final formatted = _formatCompValue(raw);
    final match = RegExp(
      r'^([+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?)([GMkmunp]?)$',
    ).firstMatch(formatted);
    final number = match?.group(1) ?? formatted;
    final prefix = (match?.group(2) ?? '').replaceAll('u', '\u03bc');
    var x = pos.dx;
    void part(String text, double size, double y, {bool italic = false}) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: Colors.teal,
            fontSize: size * inv,
            fontStyle: italic ? FontStyle.italic : FontStyle.normal,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(canvas, Offset(x, pos.dy + y * inv));
      x += painter.width;
    }

    part('I', 10, 0, italic: true);
    part('tail', 7, 4);
    part(' = $number ${prefix}A', 10, 0);
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset pos,
    Color color,
    double size,
    double inv,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: size * inv),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(covariant RingCircuitPainter old) {
    return old.groups != groups ||
        old.voltage != voltage ||
        old.current != current ||
        old.sourceType != sourceType ||
        old.insertWireMode != insertWireMode ||
        old.selectedInsertionPoint != selectedInsertionPoint ||
        old.emptyWirePositions != emptyWirePositions ||
        old.showAllNodes != showAllNodes ||
        old.viewScale != viewScale ||
        old.viewOffset != viewOffset ||
        old.designSize != designSize ||
        old.onNodePositions != onNodePositions ||
        old.controller.connectModeActive != controller.connectModeActive ||
        old.controller.connectNodeA != controller.connectNodeA ||
        old.controller.connectNodeB != controller.connectNodeB ||
        old.controller.bridgeElements.length !=
            controller.bridgeElements.length;
  }
}
