import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:test20_example/circuit_controller.dart';
import 'package:test20_example/circuit_home_page.dart';
import 'package:test20_example/complex.dart';
import 'package:test20_example/paint.dart';

void main() {
  testWidgets('NMOS CS capacitor can be edited through its context menu', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = CircuitController();
    addTearDown(controller.dispose);
    controller.loadNmosCommonSourceExample();
    await tester.pumpWidget(MaterialApp(home: CircuitHomePage(controller: controller)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'initial page');
    final cap = controller.bridgeElements.singleWhere((e) => e['name'] == 'Cload');
    final canvas = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is RingCircuitPainter).first;
    final painter = tester.widget<CustomPaint>(canvas).painter! as RingCircuitPainter;
    final info = controller.elementPositions[cap['id']]!;
    final point = tester.getTopLeft(canvas) + (info['paintRect'] as Rect).center * painter.viewScale + painter.viewOffset;
    final gesture = await tester.startGesture(point, kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'context menu');
    expect(find.text('Edit Component'), findsOneWidget);
    await tester.tap(find.text('Edit Component'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'editor');
    expect(find.text('Capacitor (C)'), findsOneWidget);
    final valueField = find.byWidgetPredicate((w) => w is TextField && (w.decoration?.labelText?.startsWith('Value (') ?? false));
    await tester.enterText(valueField, '2n');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(parseVal(cap['value'].toString()), closeTo(2e-9, 1e-18));
    expect(controller.loadedCircuitKind, 'nmos_cs_amp');
    expect(tester.takeException(), isNull);
  });
}
