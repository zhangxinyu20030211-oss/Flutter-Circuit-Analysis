import 'package:flutter_test/flutter_test.dart';
import 'package:test20_example/circuit_controller.dart';
import 'package:test20_example/circuit_node.dart';
import 'package:test20_example/kcl_number_format.dart';

void main() {
  test('KCL formatting preserves small positive and negative conductances', () {
    expect(formatKclNumber(-0.001), '-0.001');
    expect(formatKclNumber(0.002), '0.002');
    expect(formatKclNumber(0.000001), r'1 \times 10^{-6}');
    expect(formatKclNumber(-0.000001), r'-1 \times 10^{-6}');
    expect(formatKclNumber(1e-12), r'1 \times 10^{-12}');
    expect(formatKclNumber(0), '0');
    expect(formatKclNumber(-0.0), '0');
    expect(formatKclNumber(10), '10');
  });

  test(
    'The edited textbook divider displays -0.001 Vleft + 0.002 Vmid = 0',
    () {
      final controller = CircuitController();
      addTearDown(controller.dispose);
      controller.example2();

      // Reproduce the added R5 before G1 and R6 after R2 in the screenshot.
      final sourceBranch = controller.emptyWirePointInfos.firstWhere((point) {
        final group = point['group'];
        final branch = point['branchIndex'];
        return point['kind'] == 'parallel_branch' &&
            point['slot'] == 'left' &&
            group is CircuitNode &&
            branch is int &&
            group.elements[branch].elements.any(
              (element) => element.name == 'G1',
            );
      });
      controller.insertComponentAtEmptyPointInfo(sourceBranch, 'R');
      final dividerBranch = controller.emptyWirePointInfos.firstWhere((point) {
        final group = point['group'];
        final branch = point['branchIndex'];
        return point['kind'] == 'parallel_branch' &&
            point['slot'] == 'right' &&
            group is CircuitNode &&
            branch is int &&
            group.elements[branch].elements.any(
              (element) => element.name == 'R2',
            );
      });
      final branch = (dividerBranch['group'] as CircuitNode)
          .elements[dividerBranch['branchIndex'] as int];
      controller.insertComponentAtEmptyPointInfo(dividerBranch, 'R');
      branch.elements.last.controller!.text = '1000';
      controller.calculate(
        vInput: 3,
        iInput: 0,
        freqInput: controller.frequency,
      );

      final midpoint = branch.elements.first.nodeB!;
      final step = controller.calcSteps.lastWhere(
        (step) => step['title'] == 'AC KCL Equations (line by line)',
      );
      final data = step['data'] as Map;
      final equations = (data['equations'] as List).cast<Map>();
      final equation = equations.singleWhere(
        (equation) => equation['node'] == midpoint,
      );
      final substituted = equation['substituted'] as String;
      expect(substituted, '-0.001·V(n2) + 0.002·V($midpoint) = 0');
      expect(
        controller.nodeVoltagesAC[midpoint]!.real,
        closeTo(controller.nodeVoltagesAC['n2']!.real / 2, 1e-8),
      );
    },
  );
}
