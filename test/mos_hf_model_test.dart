import 'package:flutter_test/flutter_test.dart';
import 'package:test20_example/circuit_controller.dart';

void main() {
  test('CMOS AC model reports both NMOS and PMOS, including cutoff', () {
    final controller = CircuitController();
    addTearDown(controller.dispose);
    controller.loadCmosInverterExample();
    final vin = controller.terminals.firstWhere((t) => t['name'] == 'VIN');
    vin['fixedVoltage'] = 0.0;
    controller.calculate(vInput: 0, iInput: 0, freqInput: 1000);
    final steps = controller.calcSteps.where((step) =>
        (step['title'] as String).startsWith('MOS High-Frequency Small-Signal Model'));
    final models = {for (final step in steps) (step['data'] as Map)['device_type']: step['data'] as Map};
    expect(models.keys, containsAll(['NMOS', 'PMOS']));
    expect(models['NMOS']!['is_nmos'], isTrue);
    expect(models['PMOS']!['is_nmos'], isFalse);
    expect(models.values.any((model) => model['mos_state'] == 'OFF'), isTrue);
  });
}
