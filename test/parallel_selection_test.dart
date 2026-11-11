import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:test20_example/circuit_controller.dart';
import 'package:test20_example/circuit_node.dart';

import 'parallel_layout_test.dart' as layout;
import 'textbook_topology_test.dart' as topology;

CircuitNode named(CircuitController c, String name) => c.groups
    .expand(layout.layoutLeaves)
    .singleWhere((node) => node.name == name);

Offset endpoint(CircuitController c, CircuitNode node, bool right) {
  final rect = c.elementPositions[node.id]!['paintRect'] as Rect;
  return Offset(right ? rect.right : rect.left, rect.center.dy);
}

void expectPreserved(CircuitController c, Map<String, List<dynamic>> before) {
  final after = topology.connections(c);
  for (final entry in before.entries) {
    expect(
      after[entry.key],
      entry.value,
      reason: 'Existing element ${entry.key} must keep its connections',
    );
  }
  for (final group in c.groups) {
    topology.expectConnected(group);
  }
  expect(
    c.calcSteps.where((step) => step['title'] == 'AC MNA Solve Failed'),
    isEmpty,
  );
  final firstResult = topology.connections(c);
  topology.recalculate(c);
  expect(topology.connections(c), firstResult);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final reverse in [false, true]) {
    test(
      'Multiple series components use exact outer nodes (reverse=$reverse)',
      () {
        final c = layout.overlapExample();
        addTearDown(c.dispose);
        final point = c.emptyWirePointInfos.firstWhere((point) {
          final group = point['group'];
          final index = point['branchIndex'];
          return point['kind'] == 'parallel_branch' &&
              point['slot'] == 'left' &&
              group is CircuitNode &&
              index is int &&
              group.elements[index].elements.any((n) => n.name == 'G1');
        });
        final branch = (point['group'] as CircuitNode)
            .elements[point['branchIndex'] as int];
        c.insertComponentAtEmptyPointInfo(point, 'R');
        expect(branch.elements.length, 3);
        layout.paintLayout(c).dispose();
        final first = branch.elements[0];
        final second = branch.elements[1];
        final source = branch.elements[2];
        final old = topology.connections(c);
        final a = endpoint(c, first, false);
        final b = endpoint(c, second, true);
        c.toggleTapToAdd();
        expect(c.handleCanvasTapForParallel(reverse ? b : a), isNull);
        expect(c.parallelStartNode, reverse ? second.nodeB : first.nodeA);
        expect(c.handleCanvasTapForParallel(reverse ? a : b), isNull);
        final added = c.groups
            .expand(layout.layoutLeaves)
            .singleWhere((node) => !old.containsKey(node.id));
        expect([added.nodeA, added.nodeB], [first.nodeA, second.nodeB]);
        expect(branch.elements.length, 2);
        expect(branch.elements.last, same(source));
        expect(branch.elements.first.isParallel, isTrue);
        expect(c.parallelStartNode, isNull);
        expectPreserved(c, old);
      },
    );
  }

  test(
    'Different-height endpoints span the entire existing parallel network',
    () {
      final c = layout.overlapExample();
      addTearDown(c.dispose);
      layout.paintLayout(c).dispose();
      final r3 = named(c, 'R3');
      final r4 = named(c, 'R4');
      final old = topology.connections(c);
      c.toggleTapToAdd();
      expect(c.handleCanvasTapForParallel(endpoint(c, r3, false)), isNull);
      expect(c.handleCanvasTapForParallel(endpoint(c, r4, true)), isNull);
      final added = c.groups
          .expand(layout.layoutLeaves)
          .singleWhere((node) => !old.containsKey(node.id));
      expect([added.nodeA, added.nodeB], [r3.nodeA, r4.nodeB]);
      expectPreserved(c, old);
    },
  );

  test('Cross-branch endpoints create an exact MNA connection', () {
    final c = layout.overlapExample();
    addTearDown(c.dispose);
    // Give the R2 branch its own intermediate junction.
    final point = c.emptyWirePointInfos.firstWhere((p) {
      final group = p['group'];
      final index = p['branchIndex'];
      return p['kind'] == 'parallel_branch' &&
          p['slot'] == 'left' &&
          group is CircuitNode &&
          index is int &&
          group.elements[index].elements.any((n) => n.name == 'R2');
    });
    c.insertComponentAtEmptyPointInfo(point, 'R');
    layout.paintLayout(c).dispose();
    final r5 = named(c, 'R5');
    final r2 = named(c, 'R2');
    final old = topology.connections(c);
    c.toggleTapToAdd();
    expect(c.handleCanvasTapForParallel(endpoint(c, r5, true)), isNull);
    expect(c.handleCanvasTapForParallel(endpoint(c, r2, false)), isNull);
    final added = c.bridgeElements.single;
    expect([added['nodeA'], added['nodeB']], [r5.nodeB, r2.nodeA]);
    expectPreserved(c, old);
  });

  test('Ambiguous, empty and same-node clicks do not modify the topology', () {
    final c = layout.overlapExample();
    addTearDown(c.dispose);
    layout.paintLayout(c).dispose();
    final r3 = named(c, 'R3');
    final r5 = named(c, 'R5');
    final old = topology.connections(c);
    c.toggleTapToAdd();
    final rect = c.elementPositions[r3.id]!['paintRect'] as Rect;
    expect(c.handleCanvasTapForParallel(rect.center), isNotNull);
    expect(c.firstTap, isNull);
    expect(c.handleCanvasTapForParallel(endpoint(c, r3, false)), isNull);
    expect(c.handleCanvasTapForParallel(const Offset(790, 10)), isNotNull);
    expect(c.parallelStartNode, r3.nodeA);
    expect(c.handleCanvasTapForParallel(endpoint(c, r5, false)), isNotNull);
    expect(c.tapToAddMode, isTrue);
    expect(topology.connections(c), old);
    expect(c.handleCanvasTapForParallel(endpoint(c, r3, true)), isNull);
    expectPreserved(c, old);
  });

  test('Parallel selection stays on a multi-component return branch', () {
    final c = layout.overlapExample();
    addTearDown(c.dispose);
    for (int i = 0; i < 2; i++) {
      c.insertComponentAtEmptyPointInfo(
        c.emptyWirePointInfos.firstWhere(
          (point) => point['kind'] == 'bottom_bus',
        ),
        'R',
      );
    }
    layout.paintLayout(c).dispose();
    final bottom = c.groups
        .where((node) => node.extra['bottomWire'] == true)
        .expand(layout.layoutLeaves)
        .toList();
    final old = topology.connections(c);
    c.toggleTapToAdd();
    expect(
      c.handleCanvasTapForParallel(endpoint(c, bottom.first, false)),
      isNull,
    );
    expect(
      c.handleCanvasTapForParallel(endpoint(c, bottom.last, true)),
      isNull,
    );
    final added = c.groups
        .expand(layout.layoutLeaves)
        .singleWhere((node) => !old.containsKey(node.id));
    expect([added.nodeA, added.nodeB], [bottom.first.nodeA, bottom.last.nodeB]);
    final bottomGroups = c.groups.where(
      (node) => node.extra['bottomWire'] == true,
    );
    expect(bottomGroups.expand(layout.layoutLeaves).contains(added), isTrue);
    expectPreserved(c, old);
  });
}
