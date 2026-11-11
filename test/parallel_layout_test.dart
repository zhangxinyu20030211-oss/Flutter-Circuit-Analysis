import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:test20_example/calculation_circuit_detail.dart';
import 'package:test20_example/circuit_controller.dart';
import 'package:test20_example/circuit_diagram_preview.dart';
import 'package:test20_example/circuit_node.dart';
import 'package:test20_example/paint.dart';

Iterable<CircuitNode> layoutLeaves(CircuitNode node) sync* {
  if (!node.isGroup) {
    yield node;
  } else {
    for (final child in node.elements) {
      yield* layoutLeaves(child);
    }
  }
}

CircuitController overlapExample() {
  final controller = CircuitController()..example2();
  final branchPoint = controller.emptyWirePointInfos.firstWhere((point) {
    final group = point['group'];
    final index = point['branchIndex'];
    return point['kind'] == 'parallel_branch' &&
        point['slot'] == 'left' &&
        group is CircuitNode &&
        index is int &&
        group.elements[index].elements.any((node) => node.name == 'G1');
  });
  controller.insertComponentAtEmptyPointInfo(branchPoint, 'R');
  final r2 = controller.groups
      .expand(layoutLeaves)
      .singleWhere((node) => node.name == 'R2');
  controller.newElementType = 'R';
  paintLayout(controller).dispose();
  final rect = controller.elementPositions[r2.id]!['paintRect'] as Rect;
  controller.toggleTapToAdd();
  controller.handleCanvasTapForParallel(Offset(rect.left, rect.center.dy));
  final result = controller.handleCanvasTapForParallel(
    Offset(rect.right, rect.center.dy),
  );
  if (result != null) throw StateError(result);
  return controller;
}

ui.Picture paintLayout(CircuitController controller) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(Colors.white, BlendMode.src);
  RingCircuitPainter(
    groups: controller.groups.map((node) => node.toMap()).toList(),
    showAllNodes: true,
    voltage: controller.voltageMag,
    current: controller.currentMag,
    sourceType: controller.sourceType,
    wires: controller.wires,
    wireConnections: controller.wireConnections,
    nodePositions: controller.nodePositions,
    mnaOpAmps: controller.mnaOpAmps,
    mnaMosfets: controller.mnaMosfets,
    terminals: controller.terminals,
    controller: controller,
    onPositions: controller.recordPositions,
    onNodePositions: controller.recordNodePositions,
  ).paint(canvas, controller.circuitDesignSize);
  return recorder.endRecording();
}

void expectClearComponents(CircuitController controller) {
  final leaves = controller.groups.expand(layoutLeaves).toList();
  final rects = <Rect>[];
  for (final leaf in leaves) {
    final rect = controller.elementPositions[leaf.id]!['paintRect'] as Rect;
    rects.add(
      Rect.fromLTRB(
        rect.left - 4,
        rect.top - 24,
        rect.right + 4,
        rect.bottom + 18,
      ),
    );
  }
  for (int i = 0; i < rects.length; i++) {
    for (int j = i + 1; j < rects.length; j++) {
      expect(
        rects[i].overlaps(rects[j]),
        isFalse,
        reason:
            '${leaves[i].name} and ${leaves[j].name} must leave room for their labels',
      );
    }
    expect(rects[i].top, greaterThanOrEqualTo(0));
    expect(
      rects[i].bottom,
      lessThanOrEqualTo(controller.circuitDesignSize.height),
    );
  }
}

void main() {
  testWidgets(
    'Nested parallel on the return wire leaves room below the top circuit',
    (tester) async {
      final controller = overlapExample();
      addTearDown(controller.dispose);
      controller.insertComponentAtEmptyPointInfo(
        controller.emptyWirePointInfos.firstWhere(
          (point) => point['kind'] == 'bottom_bus',
        ),
        'R',
      );
      for (int depth = 0; depth < 3; depth++) {
        final bottom = controller.groups.singleWhere(
          (group) => group.extra['bottomWire'] == true,
        );
        controller.makeSmallParallelAtElement(layoutLeaves(bottom).last.id);
        paintLayout(controller).dispose();
        expectClearComponents(controller);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Nested R2 parallel branch clears the R5/G1 branch and its labels',
    (tester) async {
      final controller = overlapExample();
      addTearDown(controller.dispose);
      paintLayout(controller).dispose();
      expectClearComponents(controller);

      controller.updateEmptyWirePositions();
      for (final point in controller.emptyWirePointInfos.where(
        (point) => point['kind'] == 'parallel_branch',
      )) {
        final group = point['group'] as CircuitNode;
        final branch = group.elements[point['branchIndex'] as int];
        final ys = layoutLeaves(branch)
            .map(
              (node) => controller.elementPositions[node.id]!['busY'] as double,
            )
            .toSet();
        if (ys.length == 1) {
          expect(
            (point['pos'] as Offset).dy,
            closeTo(ys.single, 1e-8),
            reason: 'Insert points must follow the painted branch',
          );
        }
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Repeated nested parallel expands the canvas and remains fitted in Detail',
    (tester) async {
      final controller = overlapExample();
      addTearDown(controller.dispose);
      for (int depth = 0; depth < 4; depth++) {
        final oldIds = controller.groups
            .expand(layoutLeaves)
            .map((node) => node.id)
            .toSet();
        final target = controller.groups.expand(layoutLeaves).last;
        controller.makeSmallParallelAtElement(target.id);
        expect(
          controller.groups
              .expand(layoutLeaves)
              .where((node) => !oldIds.contains(node.id))
              .length,
          1,
        );
        paintLayout(controller).dispose();
        expectClearComponents(controller);
      }
      expect(controller.circuitDesignSize.height, greaterThan(400));
      await tester.pumpWidget(
        MaterialApp(home: CalcStepsPage(controller: controller)),
      );
      final preview = find.byType(CircuitDiagramPreview);
      final diagram = find.descendant(
        of: preview,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is CustomPaint && widget.painter is RingCircuitPainter,
        ),
      );
      final previewRect = tester.getRect(preview);
      final diagramRect = tester.getRect(diagram);
      expect(previewRect.contains(diagramRect.topLeft), isTrue);
      expect(previewRect.contains(diagramRect.bottomRight), isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
