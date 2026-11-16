import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:test20_example/calculation_circuit_detail.dart';
import 'package:test20_example/circuit_controller.dart';
import 'package:test20_example/complex.dart';

Map<String, dynamic> analysis(CircuitController c) =>
    c.calcSteps.lastWhere((s) => s['title'] == 'Op Amp Analysis (U1)')['data']
        as Map<String, dynamic>;

void main() {
  final examples = <String, (void Function(CircuitController), double)>{
    'inverting': ((c) => c.loadPrettyInvertingOpAmpExample(), 0),
    'non-inverting': ((c) => c.loadPrettyNonInvertingOpAmpExample(), 1),
    'follower': ((c) => c.loadPrettyFollowerExample(), 1),
    'summer': ((c) => c.loadPrettyInvertingSummerExample(), 0),
    'difference': ((c) => c.loadPrettyDifferenceAmpExample(), 1),
  };

  for (final example in examples.entries) {
    test(
      '${example.key} explains both inputs and retains finite-gain error',
      () {
        final c = CircuitController();
        addTearDown(c.dispose);
        example.value.$1(c);
        final data = analysis(c)['Input Voltage Analysis'] as Map;
        final plus = data['plus'] as Complex;
        final minus = data['minus'] as Complex;
        final difference = data['difference'] as Complex;
        expect(plus.real, closeTo(example.value.$2, 1e-8));
        expect(difference.real, closeTo(plus.real - minus.real, 1e-12));
        expect(difference.imag, closeTo(plus.imag - minus.imag, 1e-12));
        expect(difference.magnitude(), greaterThan(0));
        expect(data['steps'].join(' '), contains('V− ='));
        expect(data['steps'].join(' '), contains('V+ ='));
        for (final pin in ['Plus', 'Minus']) {
          final derived = data['derived$pin'] as Complex;
          final solved = pin == 'Plus' ? plus : minus;
          expect(derived.real, closeTo(solved.real, 1e-8));
          expect(derived.imag, closeTo(solved.imag, 1e-8));
        }
        final steps = data['steps'] as List;
        for (final step in steps) {
          final latex = step['latexEquations'] as List;
          expect(latex.length, (step['equations'] as List).length);
          for (final equation in latex) {
            expect(
              Math.tex(equation as String).parseError,
              isNull,
              reason: equation,
            );
          }
        }
        expect(steps.first['title'], 'Set the current convention');
        expect(steps.last['title'], 'Calculate the input difference');
        if (example.key != 'follower') {
          final titles = steps.map((s) => s['title']).toList();
          expect(
            titles.indexOf('Apply KCL at V−'),
            lessThan(titles.indexOf('Collect terms and isolate V−')),
          );
          expect(
            titles.indexOf('Collect terms and isolate V−'),
            lessThan(titles.indexOf('Substitute values and calculate V−')),
          );
        }
      },
    );
  }

  test(
    'Input analysis updates after a resistor edit and respects saturation',
    () {
      final c = CircuitController()..loadPrettyInvertingOpAmpExample();
      addTearDown(c.dispose);
      final oldMinus =
          (analysis(c)['Input Voltage Analysis'] as Map)['minus'] as Complex;
      final rf = c.bridgeElements.singleWhere((r) => r['name'] == 'Rf');
      expect(
        c.applyEditBridgeResistor(id: rf['id'], name: 'Rf', valueText: '100k'),
        isTrue,
      );
      final data = analysis(c);
      final inputs = data['Input Voltage Analysis'] as Map;
      expect(inputs['saturated'], isTrue);
      expect(
        (inputs['minus'] as Complex).real,
        isNot(closeTo(oldMinus.real, 1e-6)),
      );
      expect(data['State'], contains('does not apply'));
      expect(data['Virtual Short Error |V+ - V-|'], isNot('Unsolved'));
      expect((inputs['steps'] as List).join(' '), contains('100000'));
      expect(
        (inputs['steps'] as List).join(' '),
        isNot(contains('Ideal estimate:')),
      );
      expect(
        (inputs['derivedMinus'] as Complex).real,
        closeTo((inputs['minus'] as Complex).real, 1e-8),
      );
    },
  );

  test(
    'Complex input error includes phase and missing solutions stay unsolved',
    () {
      final c = CircuitController()..loadPrettyFollowerExample();
      addTearDown(c.dispose);
      // Replace every alias so this also exercises the node-union lookup.
      c.nodeVoltagesAC.updateAll((node, value) => const Complex(0, 0));
      final pins = c.mnaOpAmps.single['pinNodes'] as Map;
      final plusAliases = <String>{pins['INP'] as String, 'VIN'};
      for (final key in plusAliases) {
        c.nodeVoltagesAC[key] = const Complex(0, 1);
      }
      c.analyzeOpAmp();
      final inputs = analysis(c)['Input Voltage Analysis'] as Map;
      expect((inputs['difference'] as Complex).magnitude(), closeTo(1, 1e-9));
      expect(analysis(c)['State'], contains('Large input difference'));

      c.nodeVoltagesAC.clear();
      c.nodeVoltages.clear();
      c.analyzeOpAmp();
      final missing = analysis(c)['Input Voltage Analysis'] as Map;
      expect(missing['plus'], isNull);
      expect(missing['minus'], isNull);
      expect(missing['difference'], isNull);
    },
  );

  test('Divider derivation uses edited resistor names and numeric values', () {
    final c = CircuitController()..loadPrettyDifferenceAmpExample();
    addTearDown(c.dispose);
    final r3 = c.bridgeElements.singleWhere((r) => r['name'] == 'R3');
    expect(
      c.applyEditBridgeResistor(
        id: r3['id'],
        name: 'Rground',
        valueText: '20k',
      ),
      isTrue,
    );
    final inputs = analysis(c)['Input Voltage Analysis'] as Map;
    final steps = inputs['steps'] as List;
    expect((inputs['derivedPlus'] as Complex).real, closeTo(4 / 3, 1e-9));
    expect((inputs['plus'] as Complex).real, closeTo(4 / 3, 1e-9));
    final kcl = steps.singleWhere((s) => s['title'] == 'Apply KCL at V+');
    expect(kcl['equations'].join(' '), contains('/Rground'));
    final substitution = steps.singleWhere(
      (s) => s['title'] == 'Substitute values and calculate V+',
    );
    expect(substitution['equations'].join(' '), contains('20000'));
  });

  testWidgets(
    'Calculation steps show input derivation and differential voltage',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = CircuitController()..loadPrettyDifferenceAmpExample();
      addTearDown(c.dispose);
      final step = c.calcSteps.lastWhere(
        (s) => s['title'] == 'Op Amp Analysis (U1)',
      );
      c.calcSteps
        ..clear()
        ..add(step);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CalcStepsPage(controller: c, embedded: true)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Input Voltage Analysis (V+ / V−):'), findsOneWidget);
      expect(find.text('Step 1 · Set the current convention'), findsOneWidget);
      expect(
        find.textContaining('Collect terms and isolate V+'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Substitute values and calculate V−'),
        findsOneWidget,
      );
      expect(
        find.text('(V+ − V(VIN2))/R2 + (V+ − V(GND_P))/R3 = 0'),
        findsNothing,
      );
      expect(find.byType(Math), findsWidgets);
      expect(
        find.byType(SelectableText),
        findsNothing,
        reason: 'Every LaTeX equation must render without the error fallback',
      );
      expect(find.text('Vd = V+ − V−'), findsOneWidget);
      expect(find.text('|V+ − V−|'), findsOneWidget);
      await tester.ensureVisible(
        find.textContaining('· Calculate the input difference'),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
