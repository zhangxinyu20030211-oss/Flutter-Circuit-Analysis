import 'package:flutter_test/flutter_test.dart';
import 'package:test20_example/circuit_controller.dart';
import 'package:test20_example/complex.dart';

void main() {
  test('NMOS CS load is visible and used by transient and AC sweep', () {
    final controller = CircuitController();
    addTearDown(controller.dispose);
    controller.loadNmosCommonSourceExample();
    final load = controller.bridgeElements.singleWhere((e) => e['name'] == 'Cload');
    expect(load['type'], 'C');
    expect(load['nodeA'], 'OUT');
    expect(load['nodeB'], 'GND');
    expect(parseVal(load['value'].toString()), closeTo(1e-9, 1e-18));
    controller.runAcSweep(cload: 1e-9);
    expect(controller.acSweepData, hasLength(200));
    expect(controller.acSweepData.first['gainDb'], greaterThan(0));
    expect(controller.acSweepData.last['gainDb'], lessThan(controller.acSweepData.first['gainDb']));

    expect(controller.applyEditBridgeResistor(
      id: load['id'].toString(), name: 'CL', valueText: '1u',
    ), isTrue);
    controller.runMosTransient();
    final transient = controller.calcSteps.lastWhere((s) => s['title'] == 'NMOS RD Transient');
    expect((transient['data'] as Map)['cload'], closeTo(1e-6, 1e-15));

    controller.runAcSweep(cload: 2e-9);
    expect(controller.acSweepData, hasLength(200));
    expect(controller.bridgeElements.where((e) => e['type'] == 'C'), hasLength(1));
    expect(parseVal(load['value'].toString()), closeTo(2e-9, 1e-18));
    final sweep = controller.calcSteps.lastWhere((s) => s['title'] == 'NMOS AC Sweep');
    expect((sweep['data'] as Map)['cload'], closeTo(2e-9, 1e-18));
  });
}
