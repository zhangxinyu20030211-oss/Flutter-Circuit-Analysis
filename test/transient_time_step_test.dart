import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:test20_example/circuit_controller.dart';
import 'package:test20_example/circuit_node.dart';
import 'package:test20_example/transient_simulation.dart';

Map<String, dynamic> element(
  String type,
  String name,
  String a,
  String b,
  String value, {
  String ic = '0',
}) => {'type': type, 'name': name, 'n1': a, 'n2': b, 'value': value, 'ic': ic};

TransientSimulator rc({
  String ic = '0',
  double stop = 20e-6,
  Map<String, TransientSource> sources = const {},
}) => TransientSimulator(
  netlist: [
    element('VSRC', 'V1', 'n1', 'n0', '10'),
    element('R', 'R1', 'n1', 'n2', '1000'),
    element('C', 'C1', 'n2', 'n0', '1u', ic: ic),
  ],
  gndNode: 'n0',
  stopTime: stop,
  timeStep: 10e-6,
  sourceConfig: sources,
);

void main() {
  for (final scenario in [
    (name: 'exact stop', stop: 100e-6, lastK: 10),
    (name: 'fractional stop', stop: 92e-6, lastK: 9),
    (name: 'floating-point stop', stop: 100e-6 + 1e-18, lastK: 10),
  ]) {
    test('Calculation steps include the final k for ${scenario.name}', () {
      final c = CircuitController();
      addTearDown(c.dispose);
      c.groups.clear();
      c.groups.add(
        CircuitNode(
          id: 'rc',
          type: 'Series',
          elements: [
            CircuitNode(
              id: 'r',
              type: 'R',
              name: 'R1',
              controller: TextEditingController(text: '1000'),
            ),
            CircuitNode(
              id: 'c',
              type: 'C',
              name: 'C1',
              controller: TextEditingController(text: '1u'),
            ),
          ],
        ),
      );
      c.transientDt = 10e-6;
      c.transientTStop = scenario.stop;
      c.transientAmplitude = 10;
      c.runTransientFromCircuit();

      final wave = c.transientWaveforms['V(C1)']!;
      final steps = c.calcSteps
          .where((step) => step['title'] == 'Transient Time Step')
          .map((step) => step['data'] as Map)
          .toList();
      expect(wave.length, scenario.lastK + 1);
      expect(steps.map((step) => step['k']), [
        0,
        1,
        2,
        scenario.lastK ~/ 2,
        scenario.lastK,
      ]);
      expect(steps.last['totalSteps'], scenario.lastK);
      expect(steps.last['t'], wave.last.t);
      expect(steps.last['capAfter']['C1'], closeTo(wave.last.value, 1e-12));
    });
  }

  test('RLC preserves both initial states before its first coupled update', () {
    final sim = TransientSimulator(
      netlist: [
        element('VSRC', 'V1', 'n1', 'n0', '10'),
        element('R', 'R1', 'n1', 'n2', '1000'),
        element('L', 'L1', 'n2', 'n3', '1', ic: '2m'),
        element('C', 'C1', 'n3', 'n0', '1u', ic: '3'),
      ],
      gndNode: 'n0',
      stopTime: 10e-6,
      timeStep: 10e-6,
    );
    final wave = sim.run(captureStep: (_, _) => true);
    expect(sim.initializationWarning, isNull);
    expect(wave['n2']!.first.value, closeTo(8, 1e-12));
    expect(wave['n3']!.first.value, closeTo(3, 1e-12));
    final firstCurrent = .00207 / 1.0101;
    expect(
      sim.stepSnapshots[1].indCurrentAfter['L1'],
      closeTo(firstCurrent, 1e-12),
    );
    expect(wave['n3']![1].value, closeTo(3 + 10 * firstCurrent, 1e-12));
  });

  test('Underdetermined series inductors still start integration at dt', () {
    final sim = TransientSimulator(
      netlist: [
        element('VSRC', 'V1', 'n1', 'n0', '10'),
        element('R', 'R1', 'n1', 'n2', '1000'),
        element('L', 'L1', 'n2', 'n3', '1'),
        element('L', 'L2', 'n3', 'n0', '2'),
      ],
      gndNode: 'n0',
      stopTime: 20e-6,
      timeStep: 10e-6,
    );
    final wave = sim.run(captureStep: (_, _) => true);
    expect(sim.initializationWarning, isNotNull);
    expect(wave['n1']!.first.t, 10e-6);
    expect(sim.stepSnapshots.first.k, 1);
    expect(sim.stepSnapshots.first.indCurrentBefore.values, everyElement(0));
    expect(
      sim.stepSnapshots.first.indCurrentAfter['L1'],
      closeTo(.0001 / 3.01, 1e-12),
    );
  });

  test('RC starts at its IC and advances only at 10 us and 20 us', () {
    final sim = rc();
    final wave = sim.run(captureStep: (_, _) => true)['n2']!;
    expect(wave.length, 3);
    const expected = [0.0, 0.099009900990099, 0.197039505930791];
    for (int k = 0; k < wave.length; k++) {
      expect(wave[k].t, closeTo(k * 10e-6, 1e-15));
      expect(wave[k].value, closeTo(expected[k], 1e-12));
      final snapshot = sim.stepSnapshots[k];
      expect(snapshot.k, k);
      expect(snapshot.t, wave[k].t);
      expect(snapshot.capVoltageAfter['C1'], closeTo(expected[k], 1e-12));
      expect(snapshot.nodeVoltages['n2'], wave[k].value);
      expect(snapshot.isInitialState, k == 0);
    }
    expect(sim.stepSnapshots[0].detail.geqForC, isEmpty);
    expect(sim.stepSnapshots[1].capVoltageBefore['C1'], 0);
    expect(sim.stepSnapshots[1].detail.iHistForC['C1'], 0);
    final second = sim.stepSnapshots[2];
    expect(second.capVoltageBefore['C1'], closeTo(expected[1], 1e-12));
    expect(second.detail.iHistForC['C1'], closeTo(0.0099009900990099, 1e-12));
    final row = second.detail.unknownNames.indexOf('n2');
    final n1 = second.detail.unknownNames.indexOf('n1');
    expect(second.detail.A[row][n1], closeTo(-.001, 1e-12));
    expect(second.detail.A[row][row], closeTo(.101, 1e-12));
    expect(second.detail.b[row], closeTo(.0099009900990099, 1e-12));
    expect(sim.sourceCurrents['V1']!.first.value, closeTo(-.01, 1e-12));
  });

  test('Nonzero capacitor IC and repeated runs preserve the initial state', () {
    final sim = rc(ic: '2');
    for (int repeat = 0; repeat < 2; repeat++) {
      final wave = sim.run(captureStep: (_, _) => true)['n2']!;
      expect(wave[0].value, closeTo(2, 1e-12));
      expect(wave[1].value, closeTo(210 / 101, 1e-12));
      expect(sim.stepSnapshots.first.capVoltageAfter['C1'], 2);
      expect(sim.stepSnapshots[1].capVoltageBefore['C1'], 2);
    }
  });

  test('A zero-duration run contains only the initial sample', () {
    final sim = rc(ic: '2', stop: 0);
    final wave = sim.run(captureStep: (_, _) => true)['n2']!;
    expect(wave.single.t, 0);
    expect(wave.single.value, closeTo(2, 1e-12));
    expect(sim.stepSnapshots.single.isInitialState, isTrue);
  });

  test('Sources are evaluated at the timestamp of each sample', () {
    final sim = rc(
      sources: {
        'V1': const TransientSource(
          type: SourceWaveformType.ramp,
          amplitude: 10,
          rampStart: 0,
          rampEnd: 10,
          rampTime: 100e-6,
        ),
      },
    );
    final waves = sim.run(captureStep: (_, _) => true);
    expect(waves['n1']![0].value, 0);
    expect(waves['n1']![1].value, closeTo(1, 1e-12));
    expect(waves['n2']![1].value, closeTo(1 / 101, 1e-12));
    expect(sim.stepSnapshots[1].detail.sourceValues['V1'], closeTo(1, 1e-12));
  });

  test(
    'A capacitor between two non-ground nodes preserves voltage polarity',
    () {
      final sim = TransientSimulator(
        netlist: [
          element('VSRC', 'V1', 'n1', 'n0', '10'),
          element('R', 'R1', 'n1', 'n2', '1000'),
          element('R', 'R2', 'n3', 'n0', '1000'),
          element('C', 'C1', 'n2', 'n3', '1u', ic: '2'),
        ],
        gndNode: 'n0',
        stopTime: 10e-6,
        timeStep: 10e-6,
      );
      final wave = sim.run(captureStep: (_, _) => true);
      expect(wave['n2']![0].value, closeTo(6, 1e-12));
      expect(wave['n3']![0].value, closeTo(4, 1e-12));
      expect(
        wave['n2']![1].value - wave['n3']![1].value,
        closeTo(410 / 201, 1e-12),
      );
    },
  );

  test(
    'Parallel capacitors do not introduce duplicate initial constraints',
    () {
      final sim = rc();
      sim.netlist.add(element('C', 'C2', 'n2', 'n0', '2u'));
      final wave = sim.run()['n2']!;
      expect(wave[0].value, 0);
      expect(wave[1].value, closeTo(10 / 301, 1e-12));
    },
  );

  test('RL current IC is not advanced by the initial solve', () {
    final sim = TransientSimulator(
      netlist: [
        element('VSRC', 'V1', 'n1', 'n0', '10'),
        element('R', 'R1', 'n1', 'n2', '1000'),
        element('L', 'L1', 'n2', 'n0', '1', ic: '2m'),
      ],
      gndNode: 'n0',
      stopTime: 20e-6,
      timeStep: 10e-6,
    );
    sim.run(captureStep: (_, _) => true);
    expect(sim.stepSnapshots[0].indCurrentAfter['L1'], .002);
    expect(sim.stepSnapshots[0].nodeVoltages['n2'], closeTo(8, 1e-12));
    expect(sim.stepSnapshots[1].indCurrentBefore['L1'], .002);
    expect(
      sim.stepSnapshots[1].indCurrentAfter['L1'],
      closeTo(.0021 / 1.01, 1e-12),
    );
    expect(sim.sourceCurrents['V1']!.first.value, closeTo(-.002, 1e-12));
  });

  test(
    'Controller RL waveform and teaching snapshots use the same time step',
    () {
      final c = CircuitController();
      addTearDown(c.dispose);
      c.groups.clear();
      c.groups.add(
        CircuitNode(
          id: 'rl',
          type: 'Series',
          elements: [
            CircuitNode(
              id: 'r',
              type: 'R',
              name: 'R1',
              controller: TextEditingController(text: '1000'),
            ),
            CircuitNode(
              id: 'l',
              type: 'L',
              name: 'L1',
              icCurrent: '2m',
              controller: TextEditingController(text: '1'),
            ),
          ],
        ),
      );
      c.transientDt = 10e-6;
      c.transientTStop = 20e-6;
      c.transientAmplitude = 10;
      c.runTransientFromCircuit();
      final wave = c.transientWaveforms['I(L1)']!;
      expect(wave.first.t, 0);
      expect(wave.first.value, .002);
      expect(wave[1].value, closeTo(.0021 / 1.01, 1e-12));
      final steps = c.calcSteps
          .where((s) => s['title'] == 'Transient Time Step')
          .toList();
      expect(steps[0]['data']['isInitialState'], isTrue);
      expect(steps[1]['data']['k'], 1);
      expect(steps[1]['data']['t'], wave[1].t);
      expect(steps[1]['data']['indAfter']['L1'], closeTo(wave[1].value, 1e-12));
    },
  );
}
