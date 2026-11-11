import 'package:flutter/material.dart';

import 'circuit_controller.dart';
import 'paint.dart';

/// A fitted view of the circuit with its own zoom and pan state.
class CircuitDiagramPreview extends StatefulWidget {
  final CircuitController controller;

  const CircuitDiagramPreview({super.key, required this.controller});

  @override
  State<CircuitDiagramPreview> createState() => _CircuitDiagramPreviewState();
}

class _CircuitDiagramPreviewState extends State<CircuitDiagramPreview> {
  final TransformationController _transformation = TransformationController();

  @override
  void dispose() {
    _transformation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final design = controller.circuitDesignSize;

    return ColoredBox(
      color: Colors.white,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 16, right: 4),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Circuit Diagram',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: 'Fit to Screen',
                  onPressed: () => _transformation.value = Matrix4.identity(),
                  icon: const Icon(Icons.fit_screen),
                ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return InteractiveViewer(
                  transformationController: _transformation,
                  minScale: 1,
                  maxScale: 5,
                  child: SizedBox(
                    width: constraints.maxWidth,
                    height: constraints.maxHeight,
                    child: FittedBox(
                      fit: BoxFit.contain,
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: SizedBox(
                          width: design.width,
                          height: design.height,
                          child: AnimatedBuilder(
                            animation: controller,
                            builder: (context, _) => CustomPaint(
                              painter: RingCircuitPainter(
                                groups: controller.groups
                                    .map((group) => group.toMap())
                                    .toList(),
                                voltage: controller.voltageMag,
                                current: controller.currentMag,
                                sourceType: controller.sourceType,
                                showAllNodes: controller.showAllNodes,
                                nodePositions: controller.nodePositions,
                                wireConnections: controller.wireConnections,
                                wires: controller.wires,
                                mnaOpAmps: controller.mnaOpAmps,
                                mnaMosfets: controller.mnaMosfets,
                                terminals: controller.terminals,
                                nodeLabelBuilder: controller.shortPinName,
                                designSize: design,
                                controller: controller,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
