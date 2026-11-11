import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:test20_example/circuit_controller.dart';
import 'package:test20_example/circuit_node.dart';
import 'package:test20_example/paint.dart';

import 'parallel_layout_test.dart' as fixture;

Future<void> expectMarkersOnWires(CircuitController controller) async {
  controller.updateEmptyWirePositions();
  final beforePaint = List<Offset>.from(controller.emptyWirePositions);
  // Inspect the rendered circuit without markers or node labels: every marker
  // must lie on a real horizontal wire, outside all component bodies.
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawColor(Colors.white, BlendMode.src);
  RingCircuitPainter(
    groups: controller.groups.map((node) => node.toMap()).toList(),
    showAllNodes: false,
    wires: controller.wires,
    mnaOpAmps: controller.mnaOpAmps,
    mnaMosfets: controller.mnaMosfets,
    terminals: controller.terminals,
    controller: controller,
    onPositions: controller.recordPositions,
  ).paint(canvas, controller.circuitDesignSize);
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    controller.circuitDesignSize.width.ceil(),
    controller.circuitDesignSize.height.ceil(),
  );
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  controller.updateEmptyWirePositions();
  expect(
    controller.emptyWirePositions,
    beforePaint,
    reason: 'Insert layout must not depend on positions from a previous paint',
  );
  final points = controller.emptyWirePointInfos;
  expect(points, isNotEmpty);
  for (int i = 0; i < points.length; i++) {
    final point = points[i]['pos'] as Offset;
    expect(controller.pickEmptyWirePointInfo(point), same(points[i]));
    for (int j = i + 1; j < points.length; j++) {
      expect(
        (point - (points[j]['pos'] as Offset)).distance,
        greaterThanOrEqualTo(16),
        reason: 'Insert markers must not overlap',
      );
    }
    for (final element in controller.elementPositions.values) {
      expect(
        (element['paintRect'] as Rect).inflate(8).contains(point),
        isFalse,
        reason: '${points[i]['kind']} at $point overlaps ${element['name']}',
      );
    }
    // Junction dots have a white outline that can cover a few wire pixels.
    // Check the horizontal run under the full marker, allowing that outline.
    int wirePixels = 0;
    for (int dx = -8; dx <= 8; dx++) {
      final x = point.dx.round() + dx;
      final y = point.dy.floor();
      final offset = (y * image.width + x) * 4;
      final rgb = [
        for (int channel = 0; channel < 3; channel++)
          bytes.getUint8(offset + channel),
      ];
      if (rgb.every((value) => value < 180)) wirePixels++;
    }
    expect(
      wirePixels,
      greaterThanOrEqualTo(8),
      reason: '${points[i]['kind']} at $point is off the rendered wire',
    );
  }
  image.dispose();
  picture.dispose();
}

void main() {
  final examples = <String, void Function(CircuitController)>{
    '2.3': (c) => c.example2(),
    '4.2': (c) => c.example4(),
    '5.3': (c) => c.example5(),
    '12.4': (c) => c.exampleFigure49Vab(),
    '13.4': (c) => c.exampleSeriesRParallelCLC(),
  };
  for (final entry in examples.entries) {
    testWidgets('Example ${entry.key} Insert markers follow rendered wires', (
      tester,
    ) async {
      final controller = CircuitController();
      addTearDown(controller.dispose);
      entry.value(controller);
      await tester.runAsync(() => expectMarkersOnWires(controller));
    });
  }

  testWidgets('Insert remains aligned after nested parallel and series edits', (
    tester,
  ) async {
    final controller = fixture.overlapExample();
    addTearDown(controller.dispose);
    for (int depth = 0; depth < 3; depth++) {
      await tester.runAsync(() => expectMarkersOnWires(controller));
      controller.makeSmallParallelAtElement(
        controller.groups.expand(fixture.layoutLeaves).last.id,
      );
    }
    final gap = controller.emptyWirePointInfos.firstWhere(
      (point) =>
          point['kind'] == 'series_gap' &&
          (point['group'] as CircuitNode).elements.any(
            (node) => node.name == 'G1',
          ),
    );
    final group = gap['group'] as CircuitNode;
    final index = gap['insertIndex'] as int;
    final previous = group.elements[index - 1];
    final next = group.elements[index];
    controller.insertComponentAtEmptyPointInfo(gap, 'R');
    expect(group.elements[index - 1], same(previous));
    expect(group.elements[index + 1], same(next));
    await tester.runAsync(() => expectMarkersOnWires(controller));
  });
}
