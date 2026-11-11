import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:test20_example/circuit_controller.dart';
import 'package:test20_example/paint.dart';

Map<String, dynamic> analysis(CircuitController controller) =>
    controller.calcSteps.lastWhere(
          (step) => step['title'] == 'Op Amp Analysis (U1)',
        )['data']
        as Map<String, dynamic>;

void recalculate(CircuitController controller) => controller.calculate(
  vInput: controller.vInputCached,
  iInput: controller.iInputCached,
  freqInput: controller.frequency,
);

void main() {
  test('Adding and deleting feedback resistors updates analysis', () {
    final controller = CircuitController();
    addTearDown(controller.dispose);
    controller.loadPrettyInvertingOpAmpExample();
    expect(controller.opAmpGain, closeTo(-10, 0.02));

    controller.addBridgeElement(
      nodeA: 'VOUT',
      nodeB: 'NMINUS',
      type: 'R',
      name: 'RfExtra',
      value: '10k',
    );
    expect(controller.opAmpGain, isNull, reason: 'Old results must be cleared');
    recalculate(controller);
    expect(controller.opAmpGain, closeTo(-5, 0.02));
    expect(analysis(controller)['Numeric Substitution'], endsWith('= -5'));
    expect(analysis(controller)['Rf'], contains('RfExtra'));

    final extra = controller.bridgeElements.singleWhere(
      (element) => element['name'] == 'RfExtra',
    );
    expect(
      controller.deleteElementByRef({'element': extra, 'isBridge': true}),
      isTrue,
    );
    expect(controller.opAmpGain, closeTo(-10, 0.02));
    expect(analysis(controller)['Rf'], isNot(contains('RfExtra')));

    final feedback = controller.bridgeElements.singleWhere(
      (element) => element['name'] == 'Rf',
    );
    controller.deleteElementByRef({'element': feedback, 'isBridge': true});
    expect(analysis(controller)['Structure Recognition'], 'Unknown structure');
    expect(analysis(controller)['Theoretical Formula'], 'Unknown Type');
    expect(controller.opAmpWarning, isNotEmpty);
  });

  test('Parallel input resistors remain a single-input amplifier', () {
    final controller = CircuitController();
    addTearDown(controller.dispose);
    controller.loadPrettyInvertingOpAmpExample();
    controller.addBridgeElement(
      nodeA: 'VIN',
      nodeB: 'NMINUS',
      type: 'R',
      name: 'RinExtra',
      value: '1k',
    );
    // Keep the output within the +/-15 V rails.
    controller.setTerminalVoltage('VIN', 0.2);
    recalculate(controller);
    expect(
      analysis(controller)['Structure Recognition'],
      'Inverting input structure',
    );
    expect(analysis(controller)['Numeric Substitution'], endsWith('= -20'));
    expect(controller.opAmpGain, closeTo(-20, 0.05));
  });

  test('Recalculate uses the actual terminal voltage for amplifier gain', () {
    final controller = CircuitController();
    addTearDown(controller.dispose);
    controller.loadPrettyInvertingOpAmpExample();
    controller.calculate(vInput: 10, iInput: 0, freqInput: 1000);
    expect(controller.opAmpGain, closeTo(-10, 0.02));
  });

  test('Separate input nodes still identify a summing amplifier', () {
    final controller = CircuitController();
    addTearDown(controller.dispose);
    controller.loadPrettyInvertingSummerExample();
    expect(analysis(controller)['Structure Recognition'], 'Inverting Summer');
    expect(controller.opAmpGain, isNull);
  });

  testWidgets('Parallel feedback resistors occupy distinct drawing lanes', (
    tester,
  ) async {
    final controller = CircuitController();
    addTearDown(controller.dispose);
    controller.loadPrettyInvertingOpAmpExample();
    controller.addBridgeElement(
      nodeA: 'VOUT',
      nodeB: 'NMINUS',
      type: 'R',
      name: 'RfExtra',
      value: '10k',
    );
    List<Map<String, dynamic>> positions = [];
    await tester.pumpWidget(
      MaterialApp(
        home: CustomPaint(
          painter: RingCircuitPainter(
            groups: const [],
            showAllNodes: false,
            wires: controller.wires,
            mnaOpAmps: controller.mnaOpAmps,
            mnaMosfets: controller.mnaMosfets,
            terminals: controller.terminals,
            controller: controller,
            onPositions: (value) => positions = value,
          ),
          child: const SizedBox(width: 800, height: 400),
        ),
      ),
    );
    final original = positions.singleWhere(
      (element) => element['name'] == 'Rf',
    );
    final added = positions.singleWhere(
      (element) => element['name'] == 'RfExtra',
    );
    expect(
      (original['rect'] as Rect).center.dy,
      isNot((added['rect'] as Rect).center.dy),
    );
    expect(tester.takeException(), isNull);
  });
}
