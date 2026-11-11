import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:test20_example/circuit_controller.dart';
import 'package:test20_example/circuit_home_page.dart';
import 'package:test20_example/circuit_node.dart';
import 'package:test20_example/complex.dart';
import 'package:test20_example/paint.dart';

Iterable<CircuitNode> leaves(CircuitNode node) sync* {
  if (!node.isGroup) {
    yield node;
  } else {
    for (final child in node.elements) {
      yield* leaves(child);
    }
  }
}

void expectConnected(CircuitNode node) {
  if (!node.isGroup) return;
  String? previous = node.nodeL;
  for (final child in node.elements) {
    final left = child.isGroup ? child.nodeL : child.nodeA;
    final right = child.isGroup ? child.nodeR : child.nodeB;
    expect(
      left,
      node.isParallel ? node.nodeL : previous,
      reason:
          '${node.type} ${node.id} must connect to ${child.name ?? child.id}',
    );
    if (node.isParallel) expect(right, node.nodeR);
    previous = right;
    expectConnected(child);
  }
  if (node.isSeries) expect(previous, node.nodeR);
}

Map<String, List<dynamic>> connections(CircuitController controller) => {
  for (final element in controller.netlist)
    element['id'].toString(): [
      element['n1'],
      element['n2'],
      element['cn1'],
      element['cn2'],
    ],
};

Set<String> nodes(CircuitController controller) => {
  for (final element in controller.netlist)
    for (final key in ['n1', 'n2'])
      if (element[key] != null) element[key].toString(),
};

void recalculate(CircuitController controller) => controller.calculate(
  vInput: controller.vInputCached,
  iInput: controller.iInputCached,
  freqInput: controller.frequency,
);

void paintCircuit(CircuitController controller) {
  final recorder = ui.PictureRecorder();
  RingCircuitPainter(
    groups: controller.groups.map((node) => node.toMap()).toList(),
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
  ).paint(Canvas(recorder), CircuitController.designSize);
  recorder.endRecording().dispose();
}

void main() {
  final examples = <String, void Function(CircuitController)>{
    '2.3': (controller) => controller.example2(),
    '4.2': (controller) => controller.example4(),
    '5.3': (controller) => controller.example5(),
    '12.4': (controller) => controller.exampleFigure49Vab(),
    '13.4': (controller) => controller.exampleSeriesRParallelCLC(),
  };

  for (final example in examples.entries) {
    test('Textbook ${example.key} inserts a series element and a new node', () {
      final controller = CircuitController();
      addTearDown(controller.dispose);
      example.value(controller);
      expect(
        controller.nodeVoltagesAC['n0']?.real,
        closeTo(controller.vInputCached, 1e-6),
      );
      expect(controller.nodeVoltagesAC['n1']?.magnitude(), closeTo(0, 1e-9));
      for (final group in controller.groups) {
        expectConnected(group);
      }
      final originalNodes = nodes(controller);
      final originalLeaves = controller.groups
          .expand(leaves)
          .map((node) => node.id)
          .toSet();
      final controls = {
        for (final element in controller.netlist.where(
          (element) => element['type'] == 'VCCS',
        ))
          element['id']: [element['cn1'], element['cn2']],
      };
      final point = controller.emptyWirePointInfos.firstWhere(
        (point) => point['kind'] == 'series_gap',
      );
      controller.insertComponentAtEmptyPointInfo(point, 'R');
      expect(
        controller.calcSteps,
        isNotEmpty,
        reason: 'Insert must analyze the edited circuit immediately',
      );
      expect(nodes(controller).length, originalNodes.length + 1);
      expect(nodes(controller), containsAll(originalNodes));
      expect(
        controller.groups.expand(leaves).length,
        originalLeaves.length + 1,
      );
      for (final group in controller.groups) {
        expectConnected(group);
      }
      for (final control in controls.entries) {
        final element = controller.netlist.singleWhere(
          (element) => element['id'] == control.key,
        );
        expect([element['cn1'], element['cn2']], control.value);
      }
      final firstConnections = connections(controller);
      recalculate(controller);
      expect(
        connections(controller),
        firstConnections,
        reason: 'Recalculation must preserve physical node identities',
      );
      expect(
        controller.calcSteps.where(
          (step) => step['title'] == 'AC MNA Solve Failed',
        ),
        isEmpty,
      );
    });

    test(
      'Textbook ${example.key} supports parallel, then insert in the new branch',
      () {
        final controller = CircuitController();
        addTearDown(controller.dispose);
        example.value(controller);
        final target = controller.groups
            .expand(leaves)
            .firstWhere((node) => node.type == 'R');
        final oldLeft = target.nodeA;
        final oldRight = target.nodeB;
        final originalIds = controller.groups
            .expand(leaves)
            .map((node) => node.id)
            .toSet();
        controller.newElementType = 'R';
        expect(controller.makeSmallParallelAtElement(target.id), isTrue);
        final added = controller.groups
            .expand(leaves)
            .singleWhere((node) => !originalIds.contains(node.id));
        expect([added.nodeA, added.nodeB], [oldLeft, oldRight]);
        final branchPoint = controller.emptyWirePointInfos.firstWhere((point) {
          final group = point['group'];
          final index = point['branchIndex'];
          return point['kind'] == 'parallel_branch' &&
              group is CircuitNode &&
              index is int &&
              leaves(group.elements[index]).any((node) => node.id == added.id);
        });
        controller.insertComponentAtEmptyPointInfo(branchPoint, 'R');
        recalculate(controller);
        for (final group in controller.groups) {
          expectConnected(group);
        }
        expect(controller.groups.expand(leaves).length, originalIds.length + 2);
        expect(
          controller.calcSteps.where(
            (step) => step['title'] == 'AC MNA Solve Failed',
          ),
          isEmpty,
        );
      },
    );
  }

  test('Controlled-source orientation and bias match Textbook 2.3', () {
    final controller = CircuitController();
    addTearDown(controller.dispose);
    controller.example2();
    expect(controller.nodeVoltagesAC['n2']!.real, closeTo(66 / 41, 1e-6));
    expect(controller.nodeVoltagesAC['n3']!.real, closeTo(48 / 41, 1e-6));
    final source = controller.netlist.singleWhere(
      (element) => element['name'] == 'G1',
    );
    expect(
      [source['n1'], source['n2'], source['cn1'], source['cn2']],
      ['n3', 'n2', 'n2', 'n1'],
    );
  });

  test(
    'Cross-node branches are solved as a graph, with stable node references',
    () {
      final controller = CircuitController();
      addTearDown(controller.dispose);
      controller.exampleFigure49Vab();
      controller.addBridgeElement(
        nodeA: 'n2',
        nodeB: 'n3',
        type: 'R',
        name: 'Rbridge',
        value: '20k',
      );
      final omega = 2 * math.pi * controller.frequency;
      final yL = const Complex(1, 0) / Complex(0, omega * 0.15915);
      final yC = Complex(0, omega * 198.94e-9);
      const yBridge = Complex(1 / 20000, 0);
      const a = Complex(1 / 10000 + 1 / 40000 + 1 / 20000, 0);
      final d = yL + yC + yBridge;
      const b = Complex(-1 / 20000, 0);
      const inputA = Complex(100 / 10000, 0);
      final inputB = yL.scale(100);
      final determinant = a * d - b * b;
      final expectedA = (inputA * d - b * inputB) / determinant;
      final expectedB = (a * inputB - b * inputA) / determinant;
      expect(
        (controller.nodeVoltagesAC['n2']! - expectedA).magnitude(),
        lessThan(1e-6),
      );
      expect(
        (controller.nodeVoltagesAC['n3']! - expectedB).magnitude(),
        lessThan(1e-6),
      );
      final original = connections(controller);
      recalculate(controller);
      expect(connections(controller), original);
      expect(controller.bridgeElements.single['nodeA'], 'n2');
      expect(controller.bridgeElements.single['nodeB'], 'n3');
      expect(controller.totalImpedance, controller.totalImpedanceAC);
      expect(
        controller.calcSteps.where(
          (step) => step['title'].toString().startsWith('Equivalent Impedance'),
        ),
        isEmpty,
      );
    },
  );

  testWidgets('Painted Add Parallel selection can be followed by Insert', (
    tester,
  ) async {
    final controller = CircuitController();
    addTearDown(controller.dispose);
    controller.exampleSeriesRParallelCLC();
    paintCircuit(controller);
    final target = controller.groups
        .expand(leaves)
        .singleWhere((node) => node.name == 'R1');
    final info = controller.elementPositions[target.id]!;
    final rect = info['paintRect'] as Rect;
    final count = controller.groups.expand(leaves).length;
    controller.newElementType = 'R';
    controller.toggleTapToAdd();
    expect(
      controller.handleCanvasTapForParallel(Offset(rect.left, rect.center.dy)),
      isNull,
    );
    expect(
      controller.handleCanvasTapForParallel(Offset(rect.right, rect.center.dy)),
      isNull,
    );
    expect(controller.groups.expand(leaves).length, count + 1);
    for (final group in controller.groups) {
      expectConnected(group);
    }
    paintCircuit(controller);
    controller.toggleInsertWireMode();
    final point = controller.emptyWirePointInfos.firstWhere(
      (point) => point['kind'] == 'parallel_branch',
    );
    final picked = controller.pickEmptyWirePointInfo(point['pos'] as Offset);
    expect(picked, isNotNull);
    controller.insertComponentAtEmptyPointInfo(picked!, 'C');
    expect(controller.groups.expand(leaves).length, count + 2);
    expect(controller.nodeVoltagesAC, isNotEmpty);
    expect(tester.takeException(), isNull);
  });

  test('Insert on the return wire generates a separate corner node', () {
    final controller = CircuitController();
    addTearDown(controller.dispose);
    controller.exampleFigure49Vab();
    final originalCount = nodes(controller).length;
    final point = controller.emptyWirePointInfos.firstWhere(
      (point) => point['kind'] == 'bottom_bus',
    );
    controller.insertComponentAtEmptyPointInfo(point, 'R');
    expect(nodes(controller).length, originalCount + 1);
    final bottom = controller.groups.singleWhere(
      (group) => group.extra['bottomWire'] == true,
    );
    final top = controller.groups.singleWhere(
      (group) => group.extra['bottomWire'] != true,
    );
    expect(bottom.nodeL, 'n1');
    expect(bottom.nodeR, top.nodeR);
    expect(bottom.nodeR, isNot('n1'));
    for (final group in controller.groups) {
      expectConnected(group);
    }
    final original = connections(controller);
    recalculate(controller);
    expect(connections(controller), original);
  });

  testWidgets('Return-wire components can also be extended with Add Parallel', (
    tester,
  ) async {
    final controller = CircuitController();
    addTearDown(controller.dispose);
    controller.exampleFigure49Vab();
    controller.insertComponentAtEmptyPointInfo(
      controller.emptyWirePointInfos.firstWhere(
        (point) => point['kind'] == 'bottom_bus',
      ),
      'R',
    );
    final bottom = controller.groups.singleWhere(
      (group) => group.extra['bottomWire'] == true,
    );
    final resistor = leaves(bottom).single;
    paintCircuit(controller);
    final rect = controller.elementPositions[resistor.id]!['paintRect'] as Rect;
    controller.newElementType = 'R';
    controller.toggleTapToAdd();
    controller.handleCanvasTapForParallel(Offset(rect.left, rect.center.dy));
    expect(
      controller.handleCanvasTapForParallel(Offset(rect.right, rect.center.dy)),
      isNull,
    );
    expect(leaves(bottom).length, 2);
    expectConnected(bottom);
    expect(
      controller.calcSteps.where(
        (step) => step['title'] == 'AC MNA Solve Failed',
      ),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  test('A generated junction accepts a wire and survives further insertion', () {
    final controller = CircuitController();
    addTearDown(controller.dispose);
    controller.exampleFigure49Vab();
    final originalNodes = nodes(controller);
    controller.insertComponentAtEmptyPointInfo(
      controller.emptyWirePointInfos.firstWhere(
        (point) => point['kind'] == 'series_gap',
      ),
      'R',
    );
    final junction = nodes(controller).difference(originalNodes).single;
    controller.toggleAddWireMode();
    expect(controller.handleCanvasTapForWireByNode(junction), isNull);
    expect(controller.handleCanvasTapForWireByNode('n3'), isNull);
    expect(controller.wireConnections.single, {'n1': junction, 'n2': 'n3'});
    expect(controller.calcSteps, isNotEmpty);
    paintCircuit(controller);
    expect(
      controller.elementPositions,
      contains(controller.wires.single['id']),
      reason:
          'A wire to a generated node must be visible immediately after editing',
    );
    final point = controller.emptyWirePointInfos.firstWhere(
      (point) => point['kind'] == 'main_bus',
    );
    controller.insertComponentAtEmptyPointInfo(point, 'R');
    expect(nodes(controller), contains(junction));
    expect(controller.wireConnections.single, {'n1': junction, 'n2': 'n3'});
    paintCircuit(controller);
    expect(
      controller.elementPositions,
      contains(controller.wires.single['id']),
    );
    expect(
      controller.calcSteps.where(
        (step) => step['title'] == 'AC MNA Solve Failed',
      ),
      isEmpty,
    );
  });

  testWidgets(
    'Loading a textbook example keeps its source when recalculating in the UI',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = CircuitController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(home: CircuitHomePage(controller: controller)),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Textbook 12.4'));
      await tester.tap(find.text('Textbook 12.4'));
      await tester.pumpAndSettle();
      expect(controller.vInputCached, 100);
      expect(controller.editableTextbookTopology, isTrue);
      await tester.ensureVisible(find.text('Recalculate'));
      await tester.tap(find.text('Recalculate'));
      await tester.pumpAndSettle();
      expect(controller.vInputCached, 100);
      expect(controller.nodeVoltagesAC['n0']!.real, closeTo(100, 1e-6));
      expect(tester.takeException(), isNull);
    },
  );
}
