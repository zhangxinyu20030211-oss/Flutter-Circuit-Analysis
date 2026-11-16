import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:test20_example/circuit_controller.dart';
import 'package:test20_example/paint.dart';

ui.Picture paintExample(CircuitController controller) {
  final recorder = ui.PictureRecorder();
  RingCircuitPainter(
    groups: controller.groups.map((node) => node.toMap()).toList(),
    voltage: controller.voltageMag,
    current: controller.currentMag,
    sourceType: controller.sourceType,
    showAllNodes: true,
    wires: controller.wires,
    wireConnections: controller.wireConnections,
    nodePositions: controller.nodePositions,
    mnaOpAmps: controller.mnaOpAmps,
    mnaMosfets: controller.mnaMosfets,
    terminals: controller.terminals,
    controller: controller,
    onPositions: controller.recordPositions,
    onNodePositions: controller.recordNodePositions,
  ).paint(Canvas(recorder), controller.circuitDesignSize);
  return recorder.endRecording();
}

Future<List<int>> pixels(ui.Picture picture, Size size) async {
  try {
    final image = await picture.toImage(size.width.ceil(), size.height.ceil());
    try {
      return (await image.toByteData())!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // All examples exposed by the Example Circuits menu, plus the active-load
  // differential-pair preset. The unused legacy follower has an undefined n0
  // endpoint, a separate preset-data issue unrelated to repainting.
  final examples = <String, void Function(CircuitController)>{
    'Inverting amplifier': (c) => c.loadPrettyInvertingOpAmpExample(),
    'Non-inverting amplifier': (c) => c.loadPrettyNonInvertingOpAmpExample(),
    'Voltage follower': (c) => c.loadPrettyFollowerExample(),
    'Inverting summer': (c) => c.loadPrettyInvertingSummerExample(),
    'Difference amplifier': (c) => c.loadPrettyDifferenceAmpExample(),
    'CMOS inverter': (c) => c.loadCmosInverterExample(),
    'NMOS common source': (c) => c.loadNmosCommonSourceExample(),
    'NMOS source follower': (c) => c.loadNmosSourceFollowerExample(),
    'MOS differential pair': (c) => c.loadMosDifferentialPairExample(),
    'Textbook 2.3': (c) => c.example2(),
    'Textbook 4.2': (c) => c.example4(),
    'Textbook 5.3': (c) => c.example5(),
    'Textbook 12.4': (c) => c.exampleFigure49Vab(),
    'Textbook 13.4': (c) => c.exampleSeriesRParallelCLC(),
    'Active-load differential pair': (c) => c.loadActiveLoadDiffPairExample(),
  };

  for (final example in examples.entries) {
    test('${example.key} renders all wires on its first frame', () async {
      final controller = CircuitController();
      addTearDown(controller.dispose);
      example.value(controller);
      controller.nodePositions.clear();
      controller.elementPositions.clear();

      final first = await pixels(
        paintExample(controller),
        controller.circuitDesignSize,
      );
      for (final wire in controller.wires) {
        expect(
          controller.elementPositions[wire['id']],
          isNotNull,
          reason:
              '${wire['nodeA']} -> ${wire['nodeB']} must be drawn without a cached frame',
        );
      }

      // A repaint must not reveal extra wires or move an existing connection.
      final second = await pixels(
        paintExample(controller),
        controller.circuitDesignSize,
      );
      expect(first, orderedEquals(second));
    });
  }
}
