import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:test20_example/calculation_circuit_detail.dart';
import 'package:test20_example/circuit_controller.dart';
import 'package:test20_example/circuit_node.dart';
import 'package:test20_example/complex.dart';
import 'package:test20_example/component_value_format.dart';
import 'package:test20_example/display_number_format.dart';

void main() {
  test('Display rounding removes fractional zeros, never integer zeros', () {
    for (final entry in <double, String>{
      5: '5',
      10: '10',
      100000: '100000',
      1.1: '1.1',
      1.23456: '1.23',
      -12.346: '-12.35',
      0: '0',
      -0.0: '0',
      .00001: '1e-5',
      -.0012345: '-1.23e-3',
    }.entries) {
      expect(formatDisplayNumber(entry.key), entry.value);
    }
    expect(formatDisplayScientific(0), '0');
    expect(formatDisplayNumber(double.infinity), '∞');
  });

  test(
    'Matrix entries retain three significant digits and small coefficients',
    () {
      expect(formatMatrixNumber(.0011), r'1.1 \times 10^{-3}');
      expect(formatMatrixNumber(-.000012345), r'-1.23 \times 10^{-5}');
      expect(formatMatrixNumber(1e-18), r'1 \times 10^{-18}');
      expect(formatMatrixNumber(.012345), '0.0123');
      expect(formatMatrixNumber(12.345), '12.3');
      expect(formatMatrixNumber(0), '0');
      expect(formatMatrixNumber(-0.0), '0');
      expect(formatMatrixNumber(1), '1');
    },
  );

  test('Complex display omits zero terms without dropping nonzero parts', () {
    expect(const Complex(10, 0).toString(), '10');
    expect(const Complex(0, -.00001).toString(), '-j1e-5');
    expect(
      formatDisplayComplex(.0011, -.00001, matrix: true, latex: true),
      r'1.1 \times 10^{-3} - \mathrm{j}1 \times 10^{-5}',
    );
  });

  test(
    'Legacy labels retain names and turn scientific values into valid TeX',
    () {
      expect(
        formatDisplayText('Vd = 5.000000 V; Vs = 0.000000 V'),
        'Vd = 5 V; Vs = 0 V',
      );
      expect(
        formatDisplayText(
          'MN1 n12 R100 V_1 1.1000e-3 S = 1.100 mS',
          latex: true,
        ),
        r'MN1 n12 R100 V_1 1.1 \times 10^{-3} S = 1.1 mS',
      );
      expect(
        formatDisplayText('1 + j0.00001', latex: true),
        r'1 + j 1 \times 10^{-5}',
      );
      expect(
        formatDisplayText('0.0123', latex: true, scientificOnly: true),
        '0.0123',
      );
    },
  );

  test('Rounded component labels do not reduce editable input precision', () {
    expect(formatComponentLabel('12345.6789'), '12.35k');
    expect(formatComponentLabel('10'), '10');
    expect(formatComponentLabel('1.23456u'), '1.23u');
    expect(formatComponentValue('12345.6789'), '12.3456789k');
    expect(formatComponentValue('0.123456789'), '123.456789m');
  });

  test('Component values use SI prefixes and preserve the original digits', () {
    for (final entry in {
      '0.001': '1m',
      '0.000001': '1u',
      '1e-9': '1n',
      '1e-12': '1p',
      '0.00000456789': '4.56789u',
      '1.23u': '1.23u',
      '0.1u': '100n',
      '1000u': '1m',
      '-0.0022': '-2.2m',
      '4.7µ': '4.7u',
      '4.7μ': '4.7u',
      '4.7U': '4.7u',
      '1M': '1M',
      '1m': '1m',
      '0': '0',
    }.entries) {
      final formatted = formatComponentValue(entry.key);
      expect(formatted, entry.value);
      final original = parseVal(entry.key)!;
      expect(parseVal(formatted), closeTo(original, original.abs() * 1e-14));
    }
    expect(formatComponentLabel('0.00000456789'), '4.57u');
    expect(formatComponentLabel('0.001'), '1m');
  });

  testWidgets(
    'Component input compacts to micro after editing without rounding',
    (tester) async {
      final input = TextEditingController();
      addTearDown(input.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                CompactComponentInput(
                  controller: input,
                  child: TextField(
                    controller: input,
                    decoration: const InputDecoration(labelText: 'Value'),
                  ),
                ),
                const TextField(decoration: InputDecoration(labelText: 'Next')),
              ],
            ),
          ),
        ),
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Value'),
        '0.00000456789',
      );
      await tester.tap(find.widgetWithText(TextField, 'Next'));
      await tester.pump();
      expect(input.text, '4.56789u');
      expect(parseVal(input.text), closeTo(0.00000456789, 1e-18));
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'AC matrix snapshot retains raw complex admittances before rendering',
    () {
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
              controller: TextEditingController(text: '1234.56789'),
            ),
            CircuitNode(
              id: 'c',
              type: 'C',
              name: 'C1',
              controller: TextEditingController(text: '1n'),
            ),
          ],
        ),
      );
      c.calculate(vInput: 10, iInput: 0, freqInput: 1000);
      final data =
          c.calcSteps.lastWhere((s) => s['title'] == 'AC MNA Matrix')['data']
              as Map;
      final entries = (data['A'] as List)
          .expand((row) => row as List)
          .cast<Complex>();
      expect(
        entries.any((z) => (z.real - 1 / 1234.56789).abs() < 1e-14),
        isTrue,
      );
      expect(
        entries.any((z) => (z.imag - 2 * pi * 1000 * 1e-9).abs() < 1e-14),
        isTrue,
      );
    },
  );

  testWidgets('MOS values and complex MNA matrix render scientific notation', (
    tester,
  ) async {
    final c = CircuitController();
    addTearDown(c.dispose);
    c.calcSteps.addAll([
      {
        'title': 'MOS AC Gain Check',
        'data': {
          'gm (MN1)': '1.1000e-3 S = 1.100 mS',
          'gds (MN1)': '1.0000e-5 S',
          'Vd': '5.000000 V',
        },
      },
      {
        'title': 'AC MNA Matrix',
        'data': {
          'unknownOrder': ['n1', 'n2'],
          'A': [
            [const Complex(.0011, .00001), const Complex(-.0011, 0)],
            [const Complex(1, 0), const Complex(0, 0)],
          ],
          'b': [const Complex(0, 0), const Complex(5, 0)],
        },
      },
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CalcStepsPage(controller: c, embedded: true)),
      ),
    );
    final tile = find.textContaining('AC Small-Signal MNA Detail');
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    final math = tester.widgetList<Math>(find.byType(Math)).toList();
    expect(math, isNotEmpty);
    for (final widget in math) {
      expect(widget.parseError, isNull);
    }
    expect(tester.takeException(), isNull);
  });
}
