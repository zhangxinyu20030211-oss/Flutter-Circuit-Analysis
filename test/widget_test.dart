import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:test20_example/calculation_circuit_detail.dart';
import 'package:test20_example/circuit_controller.dart';
import 'package:test20_example/circuit_diagram_preview.dart';
import 'package:test20_example/paint.dart';

void main() {
  testWidgets('Detail keeps the complete diagram above scrolling steps', (
    tester,
  ) async {
    final controller = CircuitController();
    addTearDown(controller.dispose);
    controller.calcSteps.addAll(
      List.generate(30, (index) => {'title': 'Step $index', 'data': 'Result'}),
    );

    await tester.pumpWidget(
      MaterialApp(home: CalcStepsPage(controller: controller)),
    );
    final preview = find.byType(CircuitDiagramPreview);
    final list = find.byType(ListView);
    final diagramRect = tester.getRect(preview);
    final stepsRect = tester.getRect(list);
    expect(diagramRect.bottom, lessThan(stepsRect.top));

    final paint = find.descendant(
      of: preview,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint && widget.painter is RingCircuitPainter,
      ),
    );
    final canvasRect = tester.getRect(paint);
    expect(diagramRect.contains(canvasRect.topLeft), isTrue);
    expect(diagramRect.contains(canvasRect.bottomRight), isTrue);

    await tester.drag(list, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(tester.getRect(preview), diagramRect);
    final scrollable = tester.state<ScrollableState>(
      find.descendant(of: list, matching: find.byType(Scrollable)).first,
    );
    expect(scrollable.position.pixels, greaterThan(0));

    final viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer),
    );
    viewer.transformationController!.value = Matrix4.diagonal3Values(2, 2, 1);
    await tester.pump();
    await tester.tap(find.byTooltip('Fit to Screen'));
    await tester.pump();
    expect(viewer.transformationController!.value, Matrix4.identity());
    expect(tester.takeException(), isNull);
  });

  testWidgets('Detail fits a narrow screen and refreshes the circuit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = CircuitController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(home: CalcStepsPage(controller: controller)),
    );
    controller.loadPrettyInvertingOpAmpExample();
    await tester.pump();

    final paint = tester.widget<CustomPaint>(
      find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint && widget.painter is RingCircuitPainter,
      ),
    );
    final painter = paint.painter! as RingCircuitPainter;
    expect(painter.mnaOpAmps, isNotEmpty);
    expect(painter.terminals, isNotEmpty);
    expect(painter.controller.bridgeElements, isNotEmpty);
    expect(find.byType(ListView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Embedded calculation steps remain a scrollable list', (
    tester,
  ) async {
    final controller = CircuitController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CalcStepsPage(controller: controller, embedded: true),
        ),
      ),
    );
    expect(find.byType(CircuitDiagramPreview), findsNothing);
    expect(find.byType(ListView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
