import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:test20_example/circuit_controller.dart';
import 'package:test20_example/circuit_node.dart';
import 'package:test20_example/complex.dart';

import 'parallel_layout_test.dart' as layout;
import 'parallel_selection_test.dart' as selection;
import 'textbook_topology_test.dart' as topology;

CircuitController screenshotCircuit() {
  final c = CircuitController();
  c.groups.clear();
  final components = [
    ('R', 'R1', '10'),
    ('C', 'C1', '0.00001'),
    ('L', 'L1', '0.01'),
    ('R', 'R2', '10'),
  ];
  for (final (type, name, value) in components) {
    c.groups.add(
      CircuitNode(
        id: 'group_$name',
        type: 'Series',
        elements: [
          CircuitNode(
            id: 'component_$name',
            type: type,
            name: name,
            controller: TextEditingController(text: value),
          ),
        ],
      ),
    );
  }
  c.calculate(vInput: 10, iInput: 0, freqInput: 50);
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final reverse in [false, true]) {
    test('Ordinary circuit n1 to n3 parallels R1 + C1, reverse=$reverse', () {
      final c = screenshotCircuit();
      addTearDown(c.dispose);
      expect(c.editableTextbookTopology, isFalse);
      final r1 = selection.named(c, 'R1');
      final capacitor = selection.named(c, 'C1');
      expect(
        [r1.nodeA, r1.nodeB, capacitor.nodeA, capacitor.nodeB],
        ['n1', 'n2', 'n2', 'n3'],
      );
      final original = topology.connections(c);
      layout.paintLayout(c).dispose();
      final a = selection.endpoint(c, r1, false);
      final b = selection.endpoint(c, capacitor, true);
      c.toggleTapToAdd();
      expect(c.handleCanvasTapForParallel(reverse ? b : a), isNull);
      expect(c.parallelStartNode, reverse ? 'n3' : 'n1');
      expect(c.handleCanvasTapForParallel(reverse ? a : b), isNull);
      final added = c.groups
          .expand(layout.layoutLeaves)
          .singleWhere((node) => !original.containsKey(node.id));
      expect([added.nodeA, added.nodeB], ['n1', 'n3']);
      expect(c.groups.first.isParallel, isTrue);
      expect(
        c.groups.first.elements.first.elements
            .expand(layout.layoutLeaves)
            .map((node) => node.name),
        ['R1', 'C1'],
      );
      expect(
        c.groups.skip(1).expand(layout.layoutLeaves).map((node) => node.name),
        ['L1', 'R2'],
      );
      selection.expectPreserved(c, original);
      expect(c.nodeVoltagesAC['n1']!.real, closeTo(10, 1e-8));
      expect(c.nodeVoltagesAC['n0']!.magnitude(), closeTo(0, 1e-8));

      final omega = 2 * math.pi * 50;
      final rc = Complex(10, -1 / (omega * 0.00001));
      final resistance = Complex(parseVal(added.controller!.text)!, 0);
      final expected =
          rc * resistance / (rc + resistance) + Complex(10, omega * .01);
      expect(c.totalImpedanceAC!.real, closeTo(expected.real, 1e-7));
      expect(c.totalImpedanceAC!.imag, closeTo(expected.imag, 1e-7));

      // Subsequent edits continue to use the same electrical node identities.
      final beforeSecond = topology.connections(c);
      layout.paintLayout(c).dispose();
      final inductor = selection.named(c, 'L1');
      final r2 = c.groups
          .expand(layout.layoutLeaves)
          .singleWhere((node) => node.id == 'component_R2');
      c.toggleTapToAdd();
      expect(
        c.handleCanvasTapForParallel(selection.endpoint(c, inductor, false)),
        isNull,
      );
      expect(
        c.handleCanvasTapForParallel(selection.endpoint(c, r2, true)),
        isNull,
      );
      final second = c.groups
          .expand(layout.layoutLeaves)
          .singleWhere((node) => !beforeSecond.containsKey(node.id));
      expect([second.nodeA, second.nodeB], ['n3', 'n0']);
      selection.expectPreserved(c, beforeSecond);

      c.example2();
      expect(c.editableTextbookTopology, isTrue);
      expect(c.nodeVoltagesAC['n0']!.real, closeTo(3, 1e-8));
      expect(c.nodeVoltagesAC['n1']!.magnitude(), closeTo(0, 1e-8));
    });
  }
}
