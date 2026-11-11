import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:test20_example/circuit_controller.dart';
import 'package:test20_example/circuit_home_page.dart';
import 'package:test20_example/complex.dart';
import 'package:test20_example/paint.dart';

void main() {
  test(
    'Changing amplifier resistance updates gain and preserves connections',
    () {
      final c = CircuitController();
      addTearDown(c.dispose);
      c.loadPrettyInvertingOpAmpExample();
      final resistor = c.bridgeElements.singleWhere((e) => e['name'] == 'Rf');
      final nodeA = resistor['nodeA'];
      final nodeB = resistor['nodeB'];
      final kind = c.loadedCircuitKind;
      expect(
        c.applyEditBridgeResistor(
          id: resistor['id'],
          name: 'Feedback',
          valueText: '5k',
        ),
        isTrue,
      );
      expect(resistor['name'], 'Feedback');
      expect(resistor['value'], '5k');
      expect(resistor['nodeA'], nodeA);
      expect(resistor['nodeB'], nodeB);
      expect(c.loadedCircuitKind, kind);
      expect(c.opAmpGain, closeTo(-5, .02));
      expect(
        c.netlist.singleWhere((e) => e['name'] == 'Feedback')['value'],
        '5k',
      );
      for (final value in ['0', '-1k', 'NaN', 'Infinity', 'bad']) {
        expect(
          c.applyEditBridgeResistor(
            id: resistor['id'],
            name: 'Changed',
            valueText: value,
          ),
          isFalse,
        );
        expect(resistor['value'], '5k');
        expect(resistor['name'], 'Feedback');
      }
      expect(
        c.applyEditBridgeResistor(id: 'missing', name: 'R', valueText: '1k'),
        isFalse,
      );
    },
  );

  testWidgets(
    'Amplifier resistor right-click edits actual value and Cancel leaves it unchanged',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = CircuitController();
      addTearDown(c.dispose);
      c.loadPrettyInvertingOpAmpExample();
      await tester.pumpWidget(
        MaterialApp(home: CircuitHomePage(controller: c)),
      );
      await tester.pumpAndSettle();

      final resistor = c.bridgeElements.singleWhere((e) => e['name'] == 'Rf');
      Future<void> openEditor() async {
        final canvas = find
            .byWidgetPredicate(
              (w) => w is CustomPaint && w.painter is RingCircuitPainter,
            )
            .first;
        final painter =
            tester.widget<CustomPaint>(canvas).painter! as RingCircuitPainter;
        final info = c.elementPositions[resistor['id']]!;
        final center = (info['paintRect'] as Rect).center;
        final point =
            tester.getTopLeft(canvas) +
            center * painter.viewScale +
            painter.viewOffset;
        final gesture = await tester.startGesture(
          point,
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await gesture.up();
        await tester.pumpAndSettle();
        expect(find.text('Edit Component'), findsOneWidget);
        await tester.tap(find.text('Edit Component'));
        await tester.pumpAndSettle();
      }

      final valueField = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.decoration?.labelText?.startsWith('Value (') ?? false),
      );
      await openEditor();
      expect(
        parseVal(tester.widget<TextField>(valueField).controller!.text),
        10000,
      );
      await tester.enterText(valueField, '5k');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(resistor['value'], '5k');
      expect(c.opAmpGain, closeTo(-5, .02));
      expect(tester.takeException(), isNull);

      await openEditor();
      expect(tester.widget<TextField>(valueField).controller!.text, '5k');
      await tester.enterText(valueField, '8k');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(resistor['value'], '5k');
      expect(c.opAmpGain, closeTo(-5, .02));
      expect(tester.takeException(), isNull);
    },
  );
}
