import 'display_number_format.dart';
import 'package:flutter/material.dart';
import 'complex.dart';
import 'circuit_controller.dart';
import 'circuit_diagram_preview.dart';
import 'kcl_number_format.dart';
import 'transient_simulation.dart';
import 'vin_vout_painter.dart';
import 'mos_equiv_painter.dart';
import 'cmos_transient_painter.dart';
import 'bode_painter.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'dart:ui';
import 'dart:math';

class CalcStepsPage extends StatelessWidget {
  final CircuitController controller;
  final bool embedded;
  const CalcStepsPage({
    super.key,
    required this.controller,
    this.embedded = false,
  });

  @override
  Widget build(BuildContext context) {
    if (embedded) return _buildContent(context);

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final steps = controller.calcSteps;
    bool isMosStep(String title) {
      return title.startsWith('MOS Calculation Process') ||
          title.startsWith('MOS Pass 1') ||
          title.startsWith('MOS Pass 2');
    }

    bool isCurveStep(String title) {
      return title.contains('Vin-Vout');
    }

    final List<Map<String, dynamic>> mosSteps = [];
    final List<Map<String, dynamic>> curveSteps = [];

    bool isTransientStep(String title) {
      return title.startsWith('Transient ') ||
          title == 'Transient Time Step' ||
          title == 'CMOS Transient' ||
          title == 'CMOS Capacitive Load Transient' ||
          title == 'CMOS Timing Metrics' ||
          title == 'NMOS CS Amp: 电路与模型' ||
          title == 'NMOS CS Amp: KCL & 离散化' ||
          title == 'NMOS RD Transient' ||
          title == 'NMOS NR Diagnostics' ||
          title == 'Source Follower Transient' ||
          title == 'Source Follower Transient Metrics' ||
          title == 'MOS Diff Pair Transient' ||
          title == 'MOS Diff Pair Transient Metrics' ||
          title == 'Op Amp Transient' ||
          title == 'Op Amp Transient Source' ||
          title == 'RC时域公式演示完成';
    }

    bool isBasicImpedanceStep(String title) {
      return title.startsWith('Equivalent Impedance (Series)') ||
          title.startsWith('Equivalent Impedance (Parallel)') ||
          title.startsWith('Equivalent Impedance: Parallel');
    }

    bool isAcStep(String title) {
      return title == 'NMOS AC Sweep' || title == 'Source Follower Gain Check';
    }

    // AC small-signal MNA detail — collapsed by default
    bool isAcDetailStep(String title) {
      return title == 'AC Network Build Complete' ||
          title.startsWith('AC Network Build') ||
          title == 'AC KCL Equations (line by line)' ||
          title == 'AC MNA Matrix' ||
          title == 'AC MNA Solve Failed' ||
          title == 'AC Node Voltage Solution' ||
          title == 'AC Branch Current' ||
          title == 'AC Main Source Recognition' ||
          title == 'AC Total Current Calculation Failed' ||
          title == 'AC Total Impedance Calculation Failed' ||
          title == 'AC Total Result' ||
          title == 'MOS Second Solve' ||
          title == 'Op-Amp Rail Saturation';
    }

    bool isDcStep(String title) {
      return title.startsWith('DC Equivalent') ||
          title.startsWith('DC Equivalent Netlist') ||
          title.startsWith('KCL Node Set') ||
          title.startsWith('KCL Equations') ||
          title.startsWith('KCL Matrix') ||
          title.startsWith('KCL Node Voltage Solution') ||
          title.startsWith('KCL Branch Current') ||
          title.startsWith('KCL Solve Failed') ||
          title.startsWith('Add Current Source to KCL') ||
          title.startsWith('Add Extra Current Source to KCL') ||
          title.startsWith('MNA Matrix') ||
          title.startsWith('MNA Node Voltage Solution') ||
          title.startsWith('MNA Branch Current') ||
          title.startsWith('MNA Solve Failed');
    }

    final List<Map<String, dynamic>> acSteps = [];
    final List<Map<String, dynamic>> acDetailSteps = [];
    final List<Map<String, dynamic>> basicSteps = [];
    final List<Map<String, dynamic>> transientSteps = [];
    final List<Map<String, dynamic>> normalSteps = [];
    for (final step in steps) {
      final title = (step['title'] ?? '').toString();

      // Steps computed internally but not shown in the UI panel.
      if (title == 'NMOS RD Timing Metrics') continue;
      if (title == 'MOS Differential Pair Gain Check') continue;

      if (isTransientStep(title)) {
        transientSteps.add(step);
      } else if (isAcStep(title)) {
        acSteps.add(step);
      } else if (isAcDetailStep(title)) {
        acDetailSteps.add(step);
      } else if (isDcStep(title)) {
        continue;
      } else if (isMosStep(title)) {
        mosSteps.add(step);
      } else if (isCurveStep(title)) {
        curveSteps.add(step);
      } else if (isBasicImpedanceStep(title)) {
        basicSteps.add(step);
      } else {
        normalSteps.add(step);
      }
    }

    const int mosVisibleMax = 6;
    final List<Map<String, dynamic>> visibleMosSteps =
        mosSteps.length > mosVisibleMax
        ? mosSteps.sublist(mosSteps.length - mosVisibleMax)
        : mosSteps;

    final content = ListView(
      shrinkWrap: false,
      physics: const ClampingScrollPhysics(),
      children: [
        ...normalSteps.map((step) {
          final title = (step['title'] ?? '').toString();
          final data = step['data'];

          return Card(
            margin: const EdgeInsets.all(8),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _beautifyTitle(title),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildStepBody(title, data),
                ],
              ),
            ),
          );
        }),

        if (mosSteps.isNotEmpty)
          Card(
            margin: const EdgeInsets.all(8),
            color: Colors.white,
            child: ExpansionTile(
              initiallyExpanded: false,
              tilePadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 4,
              ),
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              title: Text(
                mosSteps.length > visibleMosSteps.length
                    ? 'MOSFET Operating Region and Current Calculation  (latest ${visibleMosSteps.length}/${mosSteps.length})'
                    : 'MOSFET Operating Region and Current Calculation',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: visibleMosSteps.map((step) {
                    final title = (step['title'] ?? '').toString();
                    final data = step['data'];

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: _stepDecoration(),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _beautifyTitle(title),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _buildStepBody(title, data),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),

        if (curveSteps.isNotEmpty)
          Card(
            margin: const EdgeInsets.all(8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: curveSteps.map((step) {
                  final data = step['data'];
                  return _buildStepBody('Vin-Vout Curve', data);
                }).toList(),
              ),
            ),
          ),

        if (transientSteps.isNotEmpty)
          Card(
            margin: const EdgeInsets.all(8),
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Transient Simulation Process',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  ...transientSteps.map((step) {
                    final title = (step['title'] ?? '').toString();
                    final data = step['data'];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: _stepDecoration(),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 8),
                            title.startsWith('Transient ')
                                ? _buildTransientStepBody(title, data)
                                : _buildStepBody(title, data),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),

        if (acSteps.isNotEmpty)
          Card(
            margin: const EdgeInsets.all(8),
            color: Colors.white,
            child: ExpansionTile(
              initiallyExpanded: true,
              tilePadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 4,
              ),
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              title: const Text(
                'AC Nodal Analysis / MNA Process',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: acSteps.map((step) {
                    final title = (step['title'] ?? '').toString();
                    final data = step['data'];

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        color: Colors.grey.withOpacity(0.06),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _beautifyTitle(title),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _buildStepBody(title, data),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),

        if (acDetailSteps.isNotEmpty)
          Card(
            margin: const EdgeInsets.all(8),
            color: const Color(0xFFF3F6FB),
            child: ExpansionTile(
              initiallyExpanded: false,
              tilePadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 4,
              ),
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              title: Row(
                children: [
                  const Icon(
                    Icons.functions,
                    size: 18,
                    color: Color(0xFF1565C0),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'AC Small-Signal MNA Detail  (${acDetailSteps.length} steps)',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: Color(0xFF1565C0),
                      ),
                    ),
                  ),
                ],
              ),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: acDetailSteps.map((step) {
                    final title = (step['title'] ?? '').toString();
                    final data = step['data'];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: const Color(0xFF90CAF9),
                            width: 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _beautifyTitle(title),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: Color(0xFF1565C0),
                              ),
                            ),
                            const SizedBox(height: 8),
                            _buildStepBody(title, data),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),

        if (basicSteps.isNotEmpty)
          Card(
            margin: const EdgeInsets.all(8),
            child: ExpansionTile(
              tilePadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 4,
              ),
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              initiallyExpanded: false,
              title: const Text(
                'Basic Series/Parallel Equivalent Impedance Process',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: basicSteps.map((step) {
                    final title = (step['title'] ?? '').toString();
                    final data = step['data'];

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: _stepDecoration(),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _beautifyTitle(title),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _buildStepBody(title, data),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
      ],
    );

    if (embedded) {
      return content;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Calculation Steps')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 2,
            child: CircuitDiagramPreview(controller: controller),
          ),
          const Divider(height: 1),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              'Calculation Steps',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
          Expanded(flex: 3, child: content),
        ],
      ),
    );
  }

  static const Color _stepCardBg = Color(0xFFF8FAFC);
  static const Color _stepCardBorder = Color(0xFFE2E8F0);
  static const Color _sectionCardBorder = Color(0xFFE4E7EC);

  BoxDecoration _stepDecoration() {
    return BoxDecoration(
      color: _stepCardBg,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: _stepCardBorder),
    );
  }

  BoxDecoration _sectionDecoration() {
    return BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: _sectionCardBorder),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(0.03),
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
      ],
    );
  }

  String _beautifyTitle(String t) {
    return t;
  }

  String _prettyNodeName(dynamic raw) {
    if (raw == null) return 'null';
    final s = raw.toString();
    if (s == 'gnd') return 'GND';
    return s;
  }

  String _prettyUnknownName(dynamic raw) {
    final s = raw?.toString() ?? '';
    if (s.isEmpty) return s;

    if (s.startsWith('I(') && s.endsWith(')')) {
      return s;
    }

    // ===== Iwire(...) =====
    if (s.startsWith('Iwire(') && s.endsWith(')')) {
      final inner = s.substring(6, s.length - 1);
      final dashIdx = inner.indexOf('-');

      if (dashIdx > 0) {
        final left = inner.substring(0, dashIdx).trim();
        final right = inner.substring(dashIdx + 1).trim();

        return 'Iwire(${_prettyNodeName(left)}-${_prettyNodeName(right)})';
      }
      return s;
    }

    // ===== WireEq(...) =====
    if (s.startsWith('WireEq(') && s.endsWith(')')) {
      final inner = s.substring(7, s.length - 1);
      final eqIdx = inner.indexOf('=');

      if (eqIdx > 0) {
        final left = inner.substring(0, eqIdx).trim();
        final right = inner.substring(eqIdx + 1).trim();

        return 'WireEq(${_prettyNodeName(left)}=${_prettyNodeName(right)})';
      }
      return s;
    }

    return _prettyNodeName(s);
  }

  dynamic _prettyAnyNodeAware(dynamic data) {
    if (data is List) {
      return data.map(_prettyAnyNodeAware).toList();
    }
    if (data is Map) {
      return data.map((k, v) => MapEntry(k.toString(), _prettyAnyNodeAware(v)));
    }
    if (data is String) {
      return _prettyUnknownName(data);
    }
    return data;
  }

  Complex _evalExpr(String expr, Map<String, Complex> map) {
    final terms = expr.split('+');
    Complex sum = const Complex(0, 0);

    for (var t in terms) {
      t = t.trim();
      bool neg = false;
      if (t.startsWith('-')) {
        neg = true;
        t = t.substring(1).trim();
      }
      final v = map[t] ?? const Complex(0, 0);
      sum = neg ? sum - v : sum + v;
    }
    return sum;
  }

  Widget _buildStepBody(String title, dynamic data) {
    if (title == 'NMOS CS Amplifier Summary' && data is Map) {
      return _buildNmosCsSummaryBody(Map<String, dynamic>.from(data));
    }
    if (title == 'Input' && data is Map) {
      return _kvBlock({
        'Types of Motivation': data['sourceType'],
        'Input Voltage V': data['vInput'],
        'Input Current I': data['iInput'],
        'Frequency f': data['frequency'],
        'Angle Frequency ω': data['omega'],
      });
    }
    if ((title.startsWith('MOS Calculation Process') ||
            title.startsWith('MOS Pass 2')) &&
        data is Map) {
      return _mosStepBody(data);
    }
    if (title.startsWith('MOS Pass 1') && data is Map) {
      return _mosPass1Body(Map<String, dynamic>.from(data));
    }
    if (title.startsWith('MOS High-Frequency Small-Signal Model') &&
        data is Map) {
      return _mosHfModelBody(Map<String, dynamic>.from(data));
    }
    if (title == 'DC Equivalent Simplification (WIRE/L Short + C Open)' &&
        data is Map) {
      final dcElements = (data['dcElements'] is List)
          ? List.from(data['dcElements'])
          : const [];
      final wireConnections = data['wireConnections'];
      final wireRemapped = data['wireRemapped'];
      final nodeAlias = data['nodeAlias'];
      final nodeClusters = data['nodeClusters'];

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _kvBlock({
            'nStart': data['nStart'],
            'nEnd(GND)': data['nEnd(GND)'],
            'Note': data['note'],
          }),
          const SizedBox(height: 10),

          if (wireConnections != null) ...[
            const Text(
              'Wires (Original): ',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            _prettyAny(wireConnections),
            const SizedBox(height: 10),
          ],

          if (wireRemapped != null) ...[
            const Text(
              'Wires (After Node Merge): ',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            _prettyAny(wireRemapped),
            const SizedBox(height: 10),
          ],

          if (nodeAlias != null) ...[
            const Text(
              'Node Alias Map: ',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            _prettyAny(nodeAlias),
            const SizedBox(height: 10),
          ],

          if (nodeClusters != null) ...[
            const Text(
              'Node Merge Clusters: ',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            _prettyAny(nodeClusters),
            const SizedBox(height: 10),
          ],

          const Text(
            'DC Equivalent Elements: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          if (dcElements.isNotEmpty)
            ...dcElements.map((e) => _elementLine(e)).toList()
          else
            _mono(' (No elements)'),
        ],
      );
    }
    if (title == 'WIRE Remap Complete' && data is Map) {
      final wires2 = data['wireConnections(afterRemap)'];

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Wires after remap: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),

          _prettyAny(_prettyAnyNodeAware(wires2)),

          const SizedBox(height: 10),

          if (data['note'] != null) Text('Note: ${data['note']}'),
        ],
      );
    }

    if (title.startsWith('DC Equivalent') && data is Map) {
      final elems = (data['dcElements'] is List)
          ? List.from(data['dcElements'])
          : const [];
      final clusters = data['nodeClusters'];
      final wires = data['wireConnections'];
      final wires2 = data['wireRemapped'];

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _kvBlock({
            'nStart': data['nStart'],
            'GND': data['nEnd(GND)'] ?? data['nEnd'] ?? data['GND'],
            'Note': data['note'],
          }),
          const SizedBox(height: 10),

          if (wires != null) ...[
            const Text(
              'User-drawn wires (original): ',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            _prettyAny(_prettyAnyNodeAware(wires)),
            const SizedBox(height: 10),
          ],

          if (wires2 != null) ...[
            const Text(
              'Wires after remap (merged-node result): ',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            _prettyAny(_prettyAnyNodeAware(wires2)),
            const SizedBox(height: 10),
          ],

          if (clusters != null) ...[
            const Text(
              'Node Merge Clusters (rep -> nodes): ',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            _prettyAny(_prettyAnyNodeAware(clusters)),
            const SizedBox(height: 10),
          ],

          if (elems.isNotEmpty) ...[
            const Text(
              'Equivalent components: ',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            ...elems.map((e) => _elementLine(e)).toList(),
          ] else
            _mono(' (No elements)'),
        ],
      );
    }

    if (title == 'AC KCL Equations (line by line)' &&
        data is Map &&
        data['equations'] is List) {
      final eqs = List<Map<String, dynamic>>.from(data['equations'] as List);
      final List<String> unknownOrder =
          (data['unknownOrder'] as List?)?.map((e) => e.toString()).toList() ??
          const [];

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Write AC KCL for each unknown node: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),

          if (unknownOrder.isNotEmpty) ...[
            const Text(
              'Matrix Unknown Order: ',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            _prettyAny(unknownOrder.map(_prettyUnknownName).toList()),
            const SizedBox(height: 10),
          ],

          ...eqs.map((e) {
            final node = e['node'];
            final rowIndex = e['rowIndex'];
            final kcl = e['kcl'];
            final defs = (e['definitions'] is List)
                ? List.from(e['definitions'])
                : const [];
            final constraints = (e['constraints'] is List)
                ? List.from(e['constraints'])
                : const [];
            final Map<String, List<String>>? matrixMap =
                (e['matrixMap'] as Map?)?.map(
                  (k, v) => MapEntry(
                    k.toString(),
                    v is List
                        ? v.map((x) => x.toString()).toList()
                        : [v.toString()],
                  ),
                );

            final valueMapRaw = e['valueMap'];
            Map<String, Complex>? valueMap;
            if (valueMapRaw is Map<String, Complex>) {
              valueMap = valueMapRaw;
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: _stepDecoration(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Node ${_prettyNodeName(node)} (matrix row $rowIndex)',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'KCL Equation (symbolic):',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    _latexBlock(_kclToLatex(kcl.toString())),
                    const SizedBox(height: 6),
                    if (e['substituted'] != null) ...[
                      const Text(
                        'KCL Equation (values substituted):',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      _latexBlock(_kclToLatex(e['substituted'].toString())),
                      const SizedBox(height: 6),
                    ],

                    if (defs.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      const Text(
                        'Where: ',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      ...defs.map(
                        (d) => Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: _stepDecoration(),
                          child: _latexLine(_definitionToLatex(d.toString())),
                        ),
                      ),
                    ],

                    if (matrixMap != null &&
                        matrixMap.isNotEmpty &&
                        unknownOrder.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'Corresponding Matrix Stamping: ',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      ...unknownOrder.map((colName) {
                        final terms = matrixMap[colName];
                        if (terms == null || terms.isEmpty) {
                          return const SizedBox.shrink();
                        }

                        final colIndex = unknownOrder.indexOf(colName);

                        final expr = terms.join(' + ');
                        final value = (valueMap != null)
                            ? _evalExpr(expr, valueMap)
                            : null;

                        return _matrixFillRow(
                          rowIndex: rowIndex is int
                              ? rowIndex
                              : int.tryParse(rowIndex.toString()) ?? 0,
                          colIndex: colIndex,
                          colName: colName,
                          terms: terms,
                          value: value,
                        );
                      }).toList(),
                    ],

                    if (constraints.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'Additional Constraint: ',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),

                      ...constraints.map((c) {
                        final title = (c['title'] ?? '').toString();
                        final equation = (c['equation'] ?? '').toString();
                        final defs2 = (c['definitions'] is List)
                            ? List.from(c['definitions'])
                            : const [];
                        final matrixMap2 = (c['matrixMap'] as Map?)?.map(
                          (k, v) => MapEntry(
                            k.toString(),
                            v is List
                                ? v.map((x) => x.toString()).toList()
                                : [v.toString()],
                          ),
                        );

                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(8),
                          decoration: _stepDecoration(),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),

                              const Text(
                                'Constraint Equation: ',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 4),
                              _latexBlock(_kclToLatex(equation)),
                              const SizedBox(height: 6),

                              if (defs2.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                const Text(
                                  'Where: ',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 4),
                                ...defs2.map(
                                  (d) => Container(
                                    width: double.infinity,
                                    margin: const EdgeInsets.only(bottom: 6),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    decoration: _stepDecoration(),
                                    child: _latexLine(
                                      _definitionToLatex(d.toString()),
                                    ),
                                  ),
                                ),
                              ],

                              if (matrixMap2 != null &&
                                  matrixMap2.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                const Text('Corresponding Matrix Stamping: '),
                                ...matrixMap2.entries.map((entry) {
                                  final nodeName = entry.key;
                                  final vals = entry.value;

                                  return Container(
                                    width: double.infinity,
                                    margin: const EdgeInsets.only(bottom: 6),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    decoration: _stepDecoration(),
                                    child: _latexLine(
                                      _latexUnknown(
                                            _prettyUnknownName(nodeName),
                                          ) +
                                          r':\quad ' +
                                          _matrixTermsToLatex(vals),
                                    ),
                                  );
                                }),
                              ],
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
            );
          }).toList(),
        ],
      );
    }
    if (title == 'AC Network Build Complete' && data is Map) {
      final elements = (data['elements'] is List)
          ? List.from(data['elements'])
          : const [];

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _kvBlock({
            'nStart': data['nStart'],
            'nEnd(GND)': data['nEnd(GND)'],
            'Note': data['note'],
          }),
          const SizedBox(height: 10),
          const Text(
            'AC Element Impedance Formula: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          _latexBlock(_basicFormulaToLatex('rlc_impedance')),
          const SizedBox(height: 10),
          const Text(
            'Network Elements: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          if (elements.isNotEmpty)
            ...elements.map((e) => _elementLine(e)).toList()
          else
            _mono(' (No elements)'),
        ],
      );
    }
    if ((title == 'AC MNA Matrix' || title == 'MNA Matrix') && data is Map) {
      final unknowns = (data['unknownOrder'] as List? ?? const [])
          .map((e) => _prettyUnknownName(e))
          .toList();

      final A = data['A'];
      final b = data['b'];

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Standard MNA Matrix Form: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),

          _latexBlock(r'\mathbf{A}\mathbf{x}=\mathbf{b}'),

          const SizedBox(height: 12),

          const Text(
            'Unknown vector x: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),

          _latexBlock(r'\mathbf{x}=' + _latexUnknownColumnVector(unknowns)),

          const SizedBox(height: 12),

          const Text(
            'MNA Equation After Substitution: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),

          _latexBlock(
            _latexMatrix(A) +
                r'\cdot' +
                _latexUnknownColumnVector(unknowns) +
                '=' +
                _latexColumnVector(b),
          ),

          const SizedBox(height: 12),

          const Text(
            'Meaning: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),

          _kvBlock({
            'A':
                'Coefficient matrix built from admittances and voltage-source constraints',
            'x':
                'Unknown vector, including unknown node voltages and voltage-source/controlled-source currents',
            'b':
                'Right-hand excitation vector from independent current sources and voltage-source constraints',
          }),
        ],
      );
    }
    if (title == 'Vin-Vout Curve' && data is Map && data['curve'] is List) {
      final curve = List<Map<String, dynamic>>.from(data['curve']);

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Vin -> Vout Curve',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 220,
            width: double.infinity,
            child: CustomPaint(painter: VinVoutPainter(curve)),
          ),
        ],
      );
    }

    if (title == 'DC Equivalent Netlist (for KCL)' && data is Map) {
      final known = data['known'];
      final elements = data['elements'];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Known Conditions: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          _prettyAny(known),
          const SizedBox(height: 10),
          const Text(
            'Branches in KCL (R only; C removed; L merged as nodes): ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          _prettyAny(elements),
          if (data['note'] != null) ...[
            const SizedBox(height: 10),
            const Text(
              'Remarks: ',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(data['note'].toString()),
          ],
        ],
      );
    }

    if (title == 'KCL Node Set' && data is Map) {
      return _kvBlock({
        'nStart': data['nStart'],
        'GND': data['GND'],
        'UnknownNode unknown': data['unknown'],
        'Total Node Count': data['nodeCount'],
      });
    }

    if (title == 'KCL Equations (line by line)' &&
        data is Map &&
        data['equations'] is List) {
      final raw = data['equations'] as List;
      final eqs = raw.whereType<Map<String, dynamic>>().toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Write KCL for each unknown node: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          ...eqs.map((e) => _equationBlock(e)).toList(),
        ],
      );
    }

    if (title.startsWith('KCL Matrix') && data is Map) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (data['unknownOrder'] != null)
            _kvBlock({'Unknown Order': data['unknownOrder']}),
          const SizedBox(height: 8),
          const Text(
            'A Matrix: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          _matrixBlock(data['A']),
          const SizedBox(height: 10),
          const Text(
            'b Vector: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          _vectorBlock(data['b']),
        ],
      );
    }
    final mapData = data is Map ? Map<String, dynamic>.from(data) : null;

    if (title.startsWith('Op Amp Analysis (') && mapData != null) {
      return _buildCompactOpAmpAnalysisBody(mapData);
    }

    if (title == 'AC Node Voltage Solution' && data is Map) {
      final Map<String, dynamic> nv = {};

      controller.nodeVoltagesAC.forEach((k, v) {
        nv[k.toString()] = _phasorEngLatex(v, unit: r'\mathrm{V}');
      });

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Solved AC node phasor voltages: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          _mapAsLines(nv, prefix: 'V', unit: ''),
        ],
      );
    }

    if (title.startsWith('KCL Branch Current') && data is Map) {
      final bc = data['branchCurrents'];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Branch currents (direction follows netlist n0->n1): ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          _mapAsLines(bc, prefix: 'I', unit: r'\mathrm{A}'),
          if (data['note'] != null) ...[
            const SizedBox(height: 10),
            const Text(
              'Remarks: ',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(data['note'].toString()),
          ],
        ],
      );
    }
    if (title == 'AC Total Result') {
      final z = controller.totalImpedanceAC;
      final v = controller.V_totalAC;
      final i = controller.I_totalAC;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _resultRow(
            label: 'Total Impedance',
            latex: r'Z_{\mathrm{total}}=' + _phasorEngLatex(z, unit: r'\Omega'),
          ),
          _resultRow(
            label: 'Total Voltage',
            latex:
                r'V_{\mathrm{total}}=' +
                _phasorEngLatex(v, unit: r'\mathrm{V}'),
          ),
          _resultRow(
            label: 'Total Current',
            latex:
                r'I_{\mathrm{total}}=' +
                _phasorEngLatex(i, unit: r'\mathrm{A}'),
          ),
        ],
      );
    }

    if (title == 'AC Branch Current' && data is Map) {
      final Map<String, dynamic> bc = {};

      controller.branchCurrentsAC.forEach((k, v) {
        bc[k.toString()] = _complexPolarEngLatex(v);
      });

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Branch AC phasor currents (direction follows netlist n0->n1): ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          _mapAsLines(bc, prefix: 'I', unit: r'\mathrm{A}'),
        ],
      );
    }
    if (title == 'Equivalent Impedance (Series)' && data is Map) {
      final between = data['between'];
      final elements = (data['elements'] is List)
          ? List.from(data['elements'])
          : const [];
      final zList = (data['Z_list'] is List)
          ? List.from(data['Z_list'])
          : const [];
      final zEq = data['Z_eq'];
      final formula = data['formula'];

      return _sectionCard(
        title: 'Series Equivalent',
        children: [
          _valueBox('Node Range', between),
          _valueBox('Series Elements', elements.join(' + ')),
          const Text(
            'Equivalent Formula: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          _latexBlock(_basicFormulaToLatex('series_impedance')),
          const SizedBox(height: 8),
          _valueBox('Circuit Structure', formula),
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFBFDBFE)),
            ),
            child: Text(
              'Equivalent Impedance: $zEq',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 15,
                color: Color(0xFF1D4ED8),
              ),
            ),
          ),
          if (zList.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              'Element Impedances',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            ...List.generate(zList.length, (i) {
              final name = i < elements.length
                  ? elements[i].toString()
                  : 'Z${i + 1}';
              return _valueBox(name, zList[i]);
            }),
          ],
        ],
      );
    }

    if ((title == 'Equivalent Impedance (Parallel)' ||
            title.startsWith('Equivalent Impedance: Parallel')) &&
        data is Map) {
      final between = data['between'];
      final branches = (data['branches'] is List)
          ? List.from(data['branches'])
          : ((data['elements'] is List)
                ? List.from(data['elements'])
                : const []);
      final zList = (data['Z_list'] is List)
          ? List.from(data['Z_list'])
          : const [];
      final zEq = data['Z_eq'];
      final formula = data['formula'];

      return _sectionCard(
        title: 'Parallel Equivalent',
        children: [
          _valueBox('Node Range', between),
          _valueBox('Parallel Branches', branches.join(' ∥ ')),
          const Text(
            'Equivalent Formula: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          _latexBlock(_basicFormulaToLatex('parallel_impedance')),
          const SizedBox(height: 8),
          _valueBox('Circuit Structure', formula),
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFECFDF3),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFA7F3D0)),
            ),
            child: Text(
              'Equivalent Impedance: $zEq',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 15,
                color: Color(0xFF047857),
              ),
            ),
          ),
          if (zList.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              'Branch Impedances',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            ...List.generate(zList.length, (i) {
              final name = i < branches.length
                  ? branches[i].toString()
                  : 'Branch${i + 1}';
              return _valueBox(name, zList[i]);
            }),
          ],
        ],
      );
    }

    if (title == 'MOS AC Gain Check' && data is Map) {
      return _buildMosGainCheckBody(Map<String, dynamic>.from(data));
    }

    if ((title == 'CMOS Transient' ||
            title == 'CMOS Capacitive Load Transient') &&
        data is Map) {
      return _buildCmosTransientBody(Map<String, dynamic>.from(data));
    }

    if (title == 'CMOS Timing Metrics' && data is Map) {
      return _buildTimingMetricsCard(Map<String, dynamic>.from(data));
    }

    if (title == 'NMOS CS Amp: 电路与模型' && data is Map) {
      return _buildNmosCsAmpCircuitAndModel(Map<String, dynamic>.from(data));
    }

    if ((title == 'NMOS CS Amp: KCL & 离散化' || title == 'NMOS NR Diagnostics') &&
        data is Map) {
      return _buildNrDiagnosticsCard(Map<String, dynamic>.from(data));
    }

    if (title == 'NMOS RD Transient' && data is Map) {
      return _buildNmosRdTransientBody(Map<String, dynamic>.from(data));
    }

    if (title == 'NMOS RD Timing Metrics' && data is Map) {
      return _buildTimingMetricsCard(Map<String, dynamic>.from(data));
    }

    if (title == 'CMOS VTC' && data is Map) {
      return _buildCmosVtcBody(Map<String, dynamic>.from(data));
    }

    if (title == 'NMOS AC Sweep' && data is Map) {
      return _buildAcSweepBody(Map<String, dynamic>.from(data));
    }

    if (title == 'Source Follower Gain Check' && data is Map) {
      return _buildSourceFollowerGainCheckBody(Map<String, dynamic>.from(data));
    }

    if (title == 'Source Follower Transient' && data is Map) {
      return _buildSourceFollowerTransientBody(Map<String, dynamic>.from(data));
    }

    if (title == 'Source Follower Transient Metrics' && data is Map) {
      return _buildSourceFollowerTransientMetricsBody(
        Map<String, dynamic>.from(data),
      );
    }

    if (title == 'MOS Diff Pair Transient' && data is Map) {
      return _buildMosDiffPairTransientBody(Map<String, dynamic>.from(data));
    }

    if (title == 'MOS Diff Pair Transient Metrics' && data is Map) {
      return _buildMosDiffPairTransientMetricsBody(
        Map<String, dynamic>.from(data),
      );
    }

    if (title == 'MOS Differential Pair DC Check' && data is Map) {
      return _buildMosDiffPairDcCheckBody(Map<String, dynamic>.from(data));
    }

    if (title == 'MOS Differential Pair Vid Sweep' && data is Map) {
      return _buildMosDiffPairVidSweepBody(Map<String, dynamic>.from(data));
    }

    if (title == 'MOS Differential Pair Gain Check' && data is Map) {
      return _buildMosDiffPairGainCheckBody(Map<String, dynamic>.from(data));
    }

    if ((title == 'Op Amp Transient' || title == 'Op Amp Transient Source') &&
        data is Map) {
      return _buildOpAmpTransientBody(Map<String, dynamic>.from(data));
    }

    if (title == 'MOS Differential Pair Vcm Range' && data is Map) {
      return _buildMosDiffPairVcmRangeBody(Map<String, dynamic>.from(data));
    }

    if (title == 'MOS Differential Pair CMRR Check' && data is Map) {
      return _buildMosDiffPairCmrrCheckBody(Map<String, dynamic>.from(data));
    }

    if (title == 'MOS Differential Pair Full Validation' && data is Map) {
      return _buildMosDiffPairFullValidationBody(
        Map<String, dynamic>.from(data),
      );
    }

    if (title == 'Active-Load Differential Pair Loaded' && data is Map) {
      return _buildActiveLoadDiffPairLoadedBody(
        Map<String, dynamic>.from(data),
      );
    }

    if (title == 'Active-Load Differential Pair DC Check' && data is Map) {
      return _buildActiveLoadDiffPairDcCheckBody(
        Map<String, dynamic>.from(data),
      );
    }

    if (title == 'Active-Load Differential Pair Gain Check' && data is Map) {
      return _buildActiveLoadDiffPairGainCheckBody(
        Map<String, dynamic>.from(data),
      );
    }

    if (title == 'Active-Load Output Swing Check' && data is Map) {
      return _buildActiveLoadOutputSwingCheckBody(
        Map<String, dynamic>.from(data),
      );
    }

    if (title == 'Active-Load Differential Pair Full Validation' &&
        data is Map) {
      return _buildActiveLoadFullValidationBody(
        Map<String, dynamic>.from(data),
      );
    }

    return _prettyAny(data);
  }

  Widget _buildCompactOpAmpAnalysisBody(Map<String, dynamic> data) {
    final structure = (data['Structure Recognition'] ?? '').toString();

    final recognitionBasis = data['Recognition Basis'];
    final formula = data['Theoretical Formula']?.toString();
    final substitution = data['Numeric Substitution']?.toString();
    final state = data['State']?.toString();
    final inputAnalysis = data['Input Voltage Analysis'];

    final pinVoltages = Map<String, dynamic>.fromEntries(
      data.entries.where((e) {
        final k = e.key.toString();
        return k.startsWith('V+') || k.startsWith('V-') || k.startsWith('Vout');
      }),
    );

    // Use clean teaching text per known topology instead of verbose raw strings.
    final List<String> basisLines = switch (structure) {
      'Inverting Summer' => [
        'V+ is connected to GND (virtual ground at summing node)',
        'V− is the summing node: connected to each Vin through Ri, and to Vout through Rf',
        'By KCL: Vout = −Rf × (V1/R1 + V2/R2 + …)',
      ],
      'Inverting input structure' => [
        'V+ is connected to GND',
        'Vin connects to V− through Rin (input resistor)',
        'Vout connects back to V− through Rf (feedback)',
        'KCL at V−: Vin/Rin + Vout/Rf = 0  →  Av = −Rf/Rin',
      ],
      'Non-inverting input structure' => [
        'Vin connects directly to V+',
        'V− is set by the Rf/Rg feedback divider',
        'Virtual short: V− = V+ = Vin',
        'KVL: Vin = Vout × Rg/(Rf+Rg)  →  Av = 1 + Rf/Rg',
      ],
      'Voltage Follower' => [
        'Vin connects directly to V+',
        'Vout is fed back directly to V− (no resistors)',
        'Virtual short forces Vout = V+ = Vin  →  Av = 1',
      ],
      'Difference Amplifier' => [
        'Vin1 connects to V− through R1; Rf feeds back from Vout to V−',
        'Vin2 connects to V+ through R2; R3 divides V+ to GND',
        'V+ = Vin2 × R3/(R2+R3)',
        'Vout = (1+Rf/R1)×V+ − (Rf/R1)×Vin1',
      ],
      _ =>
        (recognitionBasis is List)
            ? recognitionBasis
                  .map((e) => e.toString())
                  // drop internal "Therefore identified as …" lines
                  .where(
                    (s) =>
                        !s.startsWith('Therefore') &&
                        !s.startsWith('V+ =') &&
                        !s.startsWith('V- =') &&
                        !s.startsWith('Vout ='),
                  )
                  .toList()
            : [],
    };

    final String cleanFormula = formula ?? '';
    final String cleanSubstitution = substitution ?? '';

    final bool unknown = structure.toLowerCase().contains('unknown');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (basisLines.isNotEmpty && !unknown) ...[
          const Text(
            'Recognition Basis:',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 6),
          ...basisLines.map(
            (s) => Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text('• $s', style: const TextStyle(fontSize: 13)),
            ),
          ),
          const SizedBox(height: 12),
        ],

        if (!unknown && cleanFormula.isNotEmpty) ...[
          const Text(
            'Formula:',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 6),
          _latexBlock(_opAmpFormulaToLatex(cleanFormula)),
          const SizedBox(height: 12),
        ],

        if (!unknown && cleanSubstitution.isNotEmpty) ...[
          const Text(
            'Substitution:',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 6),
          _latexBlock(_opAmpSubstitutionToLatex(cleanSubstitution)),
          const SizedBox(height: 12),
        ],

        if (inputAnalysis is Map) ...[
          const Text(
            'Input Voltage Analysis (V+ / V−):',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 6),
          ..._buildOpAmpInputDerivation(inputAnalysis['steps']),
          _kvBlock({
            'V+ (${inputAnalysis['plusNode']})': inputAnalysis['plus'] == null
                ? 'Unsolved'
                : '${inputAnalysis['plus']} V',
            'V− (${inputAnalysis['minusNode']})': inputAnalysis['minus'] == null
                ? 'Unsolved'
                : '${inputAnalysis['minus']} V',
            'Vd = V+ − V−': inputAnalysis['difference'] == null
                ? 'Unsolved'
                : '${inputAnalysis['difference']} V',
            '|V+ − V−|': inputAnalysis['difference'] is Complex
                ? '${(inputAnalysis['difference'] as Complex).magnitude().toDisplay()} V'
                : 'Unsolved',
          }),
          if (inputAnalysis['saturated'] == true)
            const Text(
              'Output saturated: do not assume V+ ≈ V−. The values above are the solved input voltages.',
              style: TextStyle(fontSize: 13, color: Colors.deepOrange),
            ),
          const SizedBox(height: 12),
        ],

        if (pinVoltages.isNotEmpty) ...[
          const Text(
            'Pin Voltages:',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 6),
          ...pinVoltages.entries.map((e) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${e.key}: ${e.value}',
                style: const TextStyle(fontSize: 13),
              ),
            );
          }),
          const SizedBox(height: 12),
        ],

        if (state != null && state.isNotEmpty) ...[
          const Text(
            'State:',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 6),
          Text(state, style: const TextStyle(fontSize: 13)),
        ],

        if (unknown) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFCD34D)),
            ),
            child: const Text(
              'This op-amp circuit is solved, but the teaching recognizer did not match it to a known topology yet.',
              style: TextStyle(
                fontSize: 13,
                color: Color(0xFF92400E),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildOpAmpInputDerivation(dynamic rawSteps) {
    final steps = rawSteps is List ? rawSteps : const [];
    return [
      for (int index = 0; index < steps.length; index++)
        if (steps[index] is Map)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: _stepDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Step ${index + 1} · ${steps[index]['title']}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${steps[index]['explanation']}',
                  style: const TextStyle(fontSize: 13),
                ),
                for (final equation
                    in (steps[index]['latexEquations'] as List? ?? []))
                  Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: _latexBlock('$equation', minWidth: 0),
                  ),
              ],
            ),
          )
        else
          Text('${steps[index]}'),
    ];
  }

  Widget _buildMosGainCheckBody(Map<String, dynamic> data) {
    final gc = data['_gainCheck'] as Map<String, dynamic>?;
    final kvData = Map<String, dynamic>.from(data)..remove('_gainCheck');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (gc != null) _buildGainCheckCard(gc),
        if (kvData.isNotEmpty) ...[
          const SizedBox(height: 12),
          _kvBlock(kvData),
        ],
      ],
    );
  }

  Widget _buildGainCheckCard(Map<String, dynamic> gc) {
    final double measured = (gc['measuredGain'] as num?)?.toDouble() ?? 0;
    final double estimated = (gc['estimatedGain'] as num?)?.toDouble() ?? 0;
    final double errorPct =
        (gc['errorPercent'] as num?)?.toDouble() ?? double.nan;
    final String passWarn = (gc['passWarn'] ?? 'WARN').toString();
    final bool isPass = passWarn == 'PASS';
    final bool inverting = gc['inverting'] == true;
    final String? formulaLabel = gc['formulaLabel']?.toString();
    final Color statusColor = isPass
        ? const Color(0xFF22C55E)
        : const Color(0xFFF59E0B);

    final String measuredStr =
        '${measured.toDisplay()} V/V${inverting ? '  (inv.)' : ''}';
    final String estimatedStr =
        '${estimated.toDisplay()} V/V${inverting ? '  (inv.)' : ''}';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: _stepDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (formulaLabel != null) ...[
            Text(
              'Av_est ≈ $formulaLabel',
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFF6B7280),
                fontStyle: FontStyle.italic,
              ),
            ),
            const SizedBox(height: 8),
          ],
          _gainCheckRow('Measured |Av|', measuredStr),
          _gainCheckRow('Estimated |Av|', estimatedStr),
          _gainCheckRow(
            'Error',
            errorPct.isNaN ? 'N/A' : '${errorPct.toDisplay()} %',
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
              decoration: BoxDecoration(
                color: statusColor,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                passWarn,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _gainCheckRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          Text(value, style: const TextStyle(fontSize: 14)),
        ],
      ),
    );
  }

  Widget _buildSourceFollowerGainCheckBody(Map<String, dynamic> data) {
    String fmtV(dynamic x) {
      final v = (x as num?)?.toDouble();
      if (v == null) return '—';
      return '${v.toDisplay()} V';
    }

    String fmtA(dynamic x) {
      final v = (x as num?)?.toDouble();
      if (v == null) return '—';
      if (v.abs() >= 1e-3) return '${(v * 1e3).toDisplay()} mA';
      return '${v.toDisplayScientific()} A';
    }

    String fmtS(dynamic x) {
      final v = (x as num?)?.toDouble();
      if (v == null) return '—';
      if (v.abs() >= 1e-3) return '${(v * 1e3).toDisplay()} mS';
      return '${v.toDisplayScientific()} S';
    }

    String fmtOhm(dynamic x) {
      final v = (x as num?)?.toDouble();
      if (v == null) return '—';
      if (!v.isFinite) return '∞ Ω';
      if (v >= 1e3) return '${(v / 1e3).toDisplay()} kΩ';
      return '${v.toDisplay()} Ω';
    }

    String fmtGain(dynamic x) {
      final v = (x as num?)?.toDouble();
      if (v == null) return '—';
      return '${v.toDisplay()} V/V';
    }

    final bool pass = data['PASS'] == true;
    final String region = data['Region']?.toString() ?? '—';

    Widget row(String label, String value, {Color? color}) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: _stepDecoration(),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: color ?? const Color(0xFF111827),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row('Circuit', data['Circuit']?.toString() ?? 'NMOS Source Follower'),
        row('Equation', data['Equation']?.toString() ?? '—'),
        row('VDD', fmtV(data['VDD'])),
        row('VG / VIN DC', fmtV(data['VG / VIN DC'])),
        row('RS', fmtOhm(data['RS'])),
        row('Solved VOUT DC (VS)', fmtV(data['Solved VS / VOUT DC'])),
        row('VGS', fmtV(data['VGS'])),
        row('VDS', fmtV(data['VDS'])),
        row('VOV', fmtV(data['VOV'])),
        row('ID', fmtA(data['ID'])),
        row(
          'Region',
          region,
          color: region == 'Saturation'
              ? const Color(0xFF16A34A)
              : const Color(0xFFEF4444),
        ),
        row('gm', fmtS(data['gm'])),
        row('ro', fmtOhm(data['ro'])),
        row('RS ∥ ro', fmtOhm(data['RS || ro'])),
        row('Estimated Av', fmtGain(data['Estimated Av'])),
        row(
          'Estimated gain dB',
          data['Estimated gain dB'] is num
              ? '${(data['Estimated gain dB'] as num).toDouble().toDisplay()} dB'
              : '—',
        ),
        row('Phase', data['Phase expectation']?.toString() ?? '≈ 0°'),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: pass ? const Color(0xFFF0FDF4) : const Color(0xFFFFFBEB),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: pass ? const Color(0xFF86EFAC) : const Color(0xFFFCD34D),
            ),
          ),
          child: Text(
            pass
                ? 'PASS: NMOS is in saturation and Av is between 0 and 1.'
                : 'WARN: Check bias (VIN DC), RS, or MOS parameters.',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: pass ? const Color(0xFF16A34A) : const Color(0xFFD97706),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF0F9FF),
            border: Border.all(color: const Color(0xFFBAE6FD)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Theory: Source follower (common-drain). Input at Gate, output at Source.',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: Color(0xFF0C4A6E),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'DC biasing (quadratic solve):',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0C4A6E),
                ),
              ),
              _latexBlock(r'\frac{V_S}{R_S} = \frac{k}{2}\,V_{OV}^2'),
              const SizedBox(height: 4),
              const Text(
                'AC small-signal voltage gain:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0C4A6E),
                ),
              ),
              _latexBlock(
                r'A_v = \frac{g_m(R_S \parallel r_o)}{1 + g_m(R_S \parallel r_o)} \;\to\; 1 \quad (g_m R_S \to \infty)',
              ),
              const SizedBox(height: 4),
              const Text(
                'Phase ≈ 0° (non-inverting).  Output impedance ≈ 1/gm.',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: Color(0xFF0C4A6E),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSourceFollowerTransientBody(Map<String, dynamic> data) {
    final List<Map<String, double>> waveform = _mergeTransientWaveform();
    final double vdd = (data['vdd'] as num?)?.toDouble() ?? 10.0;
    final double freq = (data['freq'] as num?)?.toDouble() ?? 1000.0;
    final double vinDc = (data['vinDc'] as num?)?.toDouble() ?? 5.0;
    final double vinAc = (data['vinAc'] as num?)?.toDouble() ?? 0.5;
    final int cycles = (data['cycles'] as num?)?.toInt() ?? 3;
    final double rs = (data['rs'] as num?)?.toDouble() ?? 10000.0;
    final double? gmDc = (data['gmDc'] as num?)?.toDouble();
    final double? avFormula = (data['avFormula'] as num?)?.toDouble();
    final double? avgGain = (data['avgGain'] as num?)?.toDouble();
    final double? maxShift = (data['maxShift'] as num?)?.toDouble();
    final double? vgsDc = (data['vgsDc'] as num?)?.toDouble();

    String fmtOhm(double r) {
      if (r >= 1e3) return '${(r / 1e3).toDisplay()} kΩ';
      return '${r.toDisplay()} Ω';
    }

    String fmtSI(double v) {
      final a = v.abs();
      if (a >= 1) return v.toDisplay();
      if (a >= 1e-3) return '${(v * 1e3).toDisplay()} m';
      if (a >= 1e-6) return '${(v * 1e6).toDisplay()} µ';
      return v.toDisplayScientific();
    }

    const Color headColor = Color(0xFF075985);
    const Color boxBg = Color(0xFFEFF6FF);
    const Color boxBorder = Color(0xFF93C5FD);

    Widget sectionTitle(String numbered) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        numbered,
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 13,
          color: headColor,
        ),
      ),
    );

    Widget bodyText(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text(t, style: const TextStyle(fontSize: 12, height: 1.5)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Simulation parameters ────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: _stepDecoration(),
          child: Wrap(
            spacing: 24,
            runSpacing: 4,
            children: [
              _paramChip('Input', 'sine @ ${freq.toDisplay()} Hz'),
              _paramChip('VIN DC', '${vinDc.toDisplay()} V'),
              _paramChip('VIN AC', '±${vinAc.toDisplay()} V'),
              _paramChip('Cycles', '$cycles'),
              _paramChip('VDD', '${vdd.toDisplay()} V'),
              _paramChip('RS', fmtOhm(rs)),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // ── 5-block teaching panel ───────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: boxBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: boxBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Teaching Model',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: headColor,
                ),
              ),
              const Divider(height: 16, color: boxBorder),

              // 1. Circuit Role
              sectionTitle('1.  Circuit Role'),
              bodyText(
                'Source follower (common-drain buffer): the gate is the input '
                'and the source is the output.',
              ),
              bodyText(
                'When Vin rises, VGS increases → ID increases → RS voltage rises '
                '→ VS rises. So Vout follows Vin in phase.',
              ),
              const SizedBox(height: 10),

              // 2. DC Level Shift
              sectionTitle('2.  DC Level Shift'),
              bodyText('The source must stay one VGS below the gate:'),
              _latexBlock(
                r'V_{out}=V_S,\qquad V_{GS}=V_G-V_S'
                r'\;\Rightarrow\;'
                r'V_{out}\approx V_{in}-V_{GS}',
              ),
              if (vgsDc != null)
                bodyText(
                  'DC bias: VGS ≈ ${vgsDc.toDisplay()} V  '
                  '→  VS(DC) ≈ ${(vinDc - vgsDc).toDisplay()} V',
                ),
              const SizedBox(height: 10),

              // 3. Quasi-static equation
              sectionTitle('3.  Quasi-static Equation at Each Time Point'),
              _latexBlock(
                r'\frac{V_S(t)}{R_S}'
                r'=I_D\!\left(V_{in}(t)-V_S(t),\;V_{DD}-V_S(t)\right)',
              ),
              bodyText(
                'At every sample the simulator solves this nonlinear '
                'equation for VS(t) by bisection, giving the Vout(t) waveform.',
              ),
              const SizedBox(height: 10),

              // 4. Small-signal gain
              sectionTitle('4.  Small-Signal Gain'),
              _latexBlock(
                r'A_v\approx\frac{g_m R_S}{1+g_m R_S}'
                r'\quad(<1\text{ because }g_m\text{ is finite})',
              ),
              if (gmDc != null && gmDc > 0) ...[
                bodyText('gm at bias point: ${fmtSI(gmDc)} A/V'),
                if (avFormula != null && avFormula.isFinite)
                  bodyText(
                    'Formula prediction: Av ≈ ${avFormula.toDisplay()} V/V',
                  ),
              ],
              const SizedBox(height: 10),

              // 5. Transient verification
              sectionTitle('5.  Transient Verification'),
              _latexBlock(
                r'A_{v,\mathrm{meas}}'
                r'=\frac{\Delta V_{out}}{\Delta V_{in}}'
                r',\quad 0<A_v<1'
                r',\quad \Delta V_{\mathrm{shift}}\approx V_{GS}',
              ),
              if (avgGain != null && avgGain.isFinite)
                bodyText(
                  'Measured Av = ${avgGain.toDisplay()} V/V'
                  '${(avFormula != null && avFormula.isFinite) ? '  (formula: ${avFormula.toDisplay()})' : ''}',
                ),
              if (maxShift != null)
                bodyText(
                  'Max |Vin − Vout| = ${maxShift.toDisplay()} V'
                  '${vgsDc != null ? '  ≈ VGS (${vgsDc.toDisplay()} V)' : ''}',
                ),
              const SizedBox(height: 4),
              const Text(
                'Vin and Vout are in phase, gain is between 0 and 1, '
                'and Vout is shifted below Vin by approximately VGS.',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF166534),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // ── Waveform chart ───────────────────────────────────────────────────
        LayoutBuilder(
          builder: (context, constraints) {
            final double w = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 600.0;
            return SizedBox(
              width: w,
              height: 280,
              child: CustomPaint(
                size: Size(w, 280),
                painter: CmosTransientPainter(waveform: waveform, vdd: vdd),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildSourceFollowerTransientMetricsBody(Map<String, dynamic> data) {
    final double? avgGain = (data['avgSmallSignalGain'] as num?)?.toDouble();
    final double? maxShift = (data['maxVinMinusVout'] as num?)?.toDouble();
    final bool pass = data['pass'] == true;

    Widget row(String label, String value, {Color? color}) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: _stepDecoration(),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: color ?? const Color(0xFF111827),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Formula summary ──────────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFEFF6FF),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF93C5FD)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Verification formulae',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: Color(0xFF075985),
                ),
              ),
              const SizedBox(height: 4),
              _latexBlock(
                r'A_{v,\mathrm{meas}}'
                r'=\frac{\Delta V_{out}}{\Delta V_{in}}'
                r',\quad 0<A_v<1',
              ),
              _latexBlock(
                r'\Delta V_{\mathrm{shift}}'
                r'=\max|V_{in}-V_{out}|'
                r'\approx V_{GS}',
              ),
            ],
          ),
        ),

        // ── Numeric rows ─────────────────────────────────────────────────────
        row(
          'Average transient gain dVout/dVin',
          (avgGain == null || !avgGain.isFinite)
              ? '—'
              : '${avgGain.toDisplay()} V/V',
        ),
        row(
          'Expected gain range',
          data['expectedGainRange']?.toString() ?? '0 < Av < 1',
        ),
        row(
          'Phase expectation',
          data['phaseExpectation']?.toString() ??
              'Vin and Vout move in the same direction',
        ),
        row(
          'Max |Vin − Vout| shift  (≈ VGS)',
          maxShift == null ? '—' : '${maxShift.toDisplay()} V',
        ),
        const SizedBox(height: 4),

        // ── Pass / warn badge ────────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: pass ? const Color(0xFFF0FDF4) : const Color(0xFFFFFBEB),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: pass ? const Color(0xFF86EFAC) : const Color(0xFFFCD34D),
            ),
          ),
          child: Text(
            pass
                ? 'PASS: Vout follows Vin in phase with gain satisfying 0 < Av < 1, '
                      'and the DC level shift matches the expected VGS offset.'
                : 'WARN: Transient gain is outside expected follower range (0–1). '
                      'Check bias point or RS value.',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: pass ? const Color(0xFF16A34A) : const Color(0xFFD97706),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMosDiffPairDcCheckBody(Map<String, dynamic> data) {
    if (data.containsKey('error')) {
      return Text(
        'Error: ${data['error']}',
        style: const TextStyle(color: Colors.red),
      );
    }

    String fmtV(dynamic x) {
      final v = (x as num?)?.toDouble();
      if (v == null) return '—';
      return '${v.toDisplay()} V';
    }

    String fmtA(dynamic x) {
      final v = (x as num?)?.toDouble();
      if (v == null) return '—';
      if (v.abs() >= 1e-3) return '${(v * 1e3).toDisplay()} mA';
      if (v.abs() >= 1e-6) return '${(v * 1e6).toDisplay()} µA';
      return '${v.toDisplayScientific()} A';
    }

    String fmtOhm(dynamic x) {
      final v = (x as num?)?.toDouble();
      if (v == null) return '—';
      if (v >= 1e3) return '${(v / 1e3).toDisplay()} kΩ';
      return '${v.toDisplay()} Ω';
    }

    Widget row(String label, String value, {Color? color}) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: _stepDecoration(),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: color ?? const Color(0xFF111827),
              ),
            ),
          ],
        ),
      );
    }

    Widget sectionHeader(String text) {
      return Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 4),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: Color(0xFF6B7280),
            letterSpacing: 0.5,
          ),
        ),
      );
    }

    final String region1 = data['region1']?.toString() ?? '—';
    final String region2 = data['region2']?.toString() ?? '—';
    final bool pass = data['pass'] == true;

    Color regionColor(String r) {
      if (r == 'SAT') return const Color(0xFF16A34A);
      if (r == 'TRIODE') return const Color(0xFFEF4444);
      return const Color(0xFFD97706); // Cutoff → orange/amber
    }

    String warnMessage() {
      if (region1 == 'Cutoff' || region2 == 'Cutoff') {
        return 'WARN: At least one transistor is in Cutoff (VOV ≤ 0). '
            'VGS < Vth — no drain current can flow. '
            'Increase VINP/VINN or reduce Vth/VS.';
      }
      if (region1 == 'TRIODE' || region2 == 'TRIODE') {
        return 'WARN: At least one transistor is in TRIODE (VDS < VOV). '
            'Reduce RD or Itail so the drain voltage stays above VS + VOV.';
      }
      return 'WARN: Current split check failed — ID1 + ID2 ≠ Itail within 5 %. '
          'Check Itail, RD, or MOS k parameter.';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        sectionHeader('BIAS INPUTS'),
        row('VDD', fmtV(data['VDD'])),
        row('VINP (DC)', fmtV(data['VINP'])),
        row('VINN (DC)', fmtV(data['VINN'])),
        row('Itail', fmtA(data['Itail'])),
        row('RD (= RD1 = RD2)', fmtOhm(data['RD'])),

        sectionHeader('MOS PARAMETERS'),
        row('Vth', fmtV(data['Vth'])),
        row(
          'k (= µn·Cox·W/L)',
          '${((data['k'] as num?)?.toDouble() ?? 0).toDisplayScientific()} A/V²',
        ),
        row(
          'λ (channel-length mod.)',
          '${((data['lambda'] as num?)?.toDouble() ?? 0).toDisplay()} V⁻¹',
        ),

        sectionHeader('SOLVED DC OPERATING POINT'),
        row('VS (common-source tail)', fmtV(data['VS'])),
        row('VGS1 = VINP − VS', fmtV(data['VGS1'])),
        row('VGS2 = VINN − VS', fmtV(data['VGS2'])),
        row('VOV1 = VGS1 − Vth', fmtV(data['VOV1'])),
        row('VOV2 = VGS2 − Vth', fmtV(data['VOV2'])),

        sectionHeader('DRAIN VOLTAGES & CURRENTS'),
        row('VOUTP', fmtV(data['VOUTP'])),
        row('VOUTN', fmtV(data['VOUTN'])),
        row('VDS1 = VOUTP − VS', fmtV(data['VDS1'])),
        row('VDS2 = VOUTN − VS', fmtV(data['VDS2'])),
        row('ID1', fmtA(data['ID1'])),
        row('ID2', fmtA(data['ID2'])),
        row('VOUT_diff = VOUTP − VOUTN', fmtV(data['VOUT_diff'])),

        sectionHeader('REGION CHECK'),
        row('M1 region', region1, color: regionColor(region1)),
        row('M2 region', region2, color: regionColor(region2)),

        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: pass ? const Color(0xFFF0FDF4) : const Color(0xFFFFFBEB),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: pass ? const Color(0xFF86EFAC) : const Color(0xFFFCD34D),
            ),
          ),
          child: Text(
            pass
                ? 'PASS: Both M1 and M2 are in saturation and ID1 + ID2 ≈ Itail.'
                : warnMessage(),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: pass ? const Color(0xFF16A34A) : const Color(0xFFD97706),
            ),
          ),
        ),

        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF0F9FF),
            border: Border.all(color: const Color(0xFFBAE6FD)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Text(
            'Theory: First-pass DC current split using the ideal saturation model: '
            'ID = (k/2)·VOV². '
            'Bisection finds VS where ID1 + ID2 = Itail. '
            'When VINP = VINN the pair is balanced: ID1 = ID2 = Itail/2. '
            'Region: Cutoff when VOV ≤ 0; SAT when VDS ≥ VOV; TRIODE otherwise. '
            'λ is shown for reference and reserved for small-signal ro and AC gain estimation.',
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: Color(0xFF0C4A6E),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMosDiffPairVidSweepBody(Map<String, dynamic> data) {
    if (data.containsKey('error')) {
      return Text(
        'Error: ${data['error']}',
        style: const TextStyle(color: Colors.red),
      );
    }

    final List<dynamic> rawCurve = (data['curve'] as List<dynamic>?) ?? [];
    final points = rawCurve.whereType<Map<String, dynamic>>().toList();

    final double vcm = (data['vcm'] as num?)?.toDouble() ?? 2.5;
    final double vdd = (data['vdd'] as num?)?.toDouble() ?? 10.0;
    final double itail = (data['itail'] as num?)?.toDouble() ?? 0.0005;
    final double rd1 = (data['rd1'] as num?)?.toDouble() ?? 10000.0;
    final double rd2 = (data['rd2'] as num?)?.toDouble() ?? 10000.0;

    String fmtA(double v) {
      if (v.abs() >= 1e-3) return '${(v * 1e3).toDisplay()} mA';
      if (v.abs() >= 1e-6) return '${(v * 1e6).toDisplay()} µA';
      return '${v.toDisplayScientific()} A';
    }

    String fmtV(double v) => '${v.toDisplay()} V';
    String fmtOhm(double v) =>
        v >= 1e3 ? '${(v / 1e3).toDisplay()} kΩ' : '${v.toDisplay()} Ω';

    Widget paramRow(String label, String value) => Container(
      margin: const EdgeInsets.only(bottom: 5),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: _stepDecoration(),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          Text(value, style: const TextStyle(fontSize: 13)),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Parameter summary ──────────────────────────────────────────────
        const Padding(
          padding: EdgeInsets.only(bottom: 4),
          child: Text(
            'CIRCUIT PARAMETERS',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Color(0xFF6B7280),
              letterSpacing: 0.5,
            ),
          ),
        ),
        paramRow('Vcm (common-mode)', fmtV(vcm)),
        paramRow('VDD', fmtV(vdd)),
        paramRow('Itail', fmtA(itail)),
        paramRow('RD1', fmtOhm(rd1)),
        paramRow('RD2', fmtOhm(rd2)),
        paramRow('Points swept', '${points.length}'),

        const SizedBox(height: 12),

        // ── Chart ─────────────────────────────────────────────────────────
        if (points.length >= 2) ...[
          const Text(
            'ID1, ID2  vs  Vid  (top)       VOUTP, VOUTN, VOUT_diff  vs  Vid  (bottom)',
            style: TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            height: 440,
            child: CustomPaint(painter: DiffPairSweepPainter(points)),
          ),
        ],

        const SizedBox(height: 10),

        // ── Theory box ────────────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF0F9FF),
            border: Border.all(color: const Color(0xFFBAE6FD)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Text(
            'VINP = Vcm + Vid/2,  VINN = Vcm − Vid/2.\n'
            'The tail current source fixes ID1 + ID2 = Itail regardless of Vid.\n'
            'Vid > 0 → M1 takes more current, VOUTP falls, VOUTN rises → VOUT_diff < 0.\n'
            'Vid < 0 → M2 takes more current, VOUTN falls, VOUTP rises → VOUT_diff > 0.\n'
            'At Vid = 0: ID1 = ID2 = Itail/2,  VOUT_diff = 0.',
            style: TextStyle(
              fontSize: 12,
              height: 1.55,
              color: Color(0xFF0C4A6E),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMosDiffPairGainCheckBody(Map<String, dynamic> data) {
    if (data.containsKey('error')) {
      return Text(
        'Error: ${data['error']}',
        style: const TextStyle(color: Colors.red),
      );
    }

    final bool pass = data['pass'] == true;
    final double? measuredAvd = (data['measuredAvd'] as num?)?.toDouble();
    final double? estimatedAvd = (data['estimatedAvd'] as num?)?.toDouble();
    final double? errorPct = (data['errorPercent'] as num?)?.toDouble();
    final double? gm = (data['gm'] as num?)?.toDouble();
    final double? vov = (data['VOV'] as num?)?.toDouble();
    final double? idQ = (data['IDQ'] as num?)?.toDouble();
    final double? rd = (data['RD'] as num?)?.toDouble();
    final double? vidL = (data['vidL'] as num?)?.toDouble();
    final double? vidR = (data['vidR'] as num?)?.toDouble();
    final double? vdiffL = (data['vdiffL'] as num?)?.toDouble();
    final double? vdiffR = (data['vdiffR'] as num?)?.toDouble();

    String fmtGain(double? v) =>
        v == null || !v.isFinite ? '—' : '${v.toDisplay()} V/V';
    String fmtA(double? v) {
      if (v == null || !v.isFinite) return '—';
      if (v.abs() >= 1e-3) return '${(v * 1e3).toDisplay()} mA';
      if (v.abs() >= 1e-6) return '${(v * 1e6).toDisplay()} µA';
      return '${v.toDisplayScientific()} A';
    }

    String fmtS(double? v) {
      if (v == null || !v.isFinite) return '—';
      return '${(v * 1e3).toDisplay()} mS';
    }

    String fmtV(double? v) =>
        v == null || !v.isFinite ? '—' : '${v.toDisplay()} V';
    String fmtOhm(double? v) {
      if (v == null || !v.isFinite) return '—';
      return v >= 1e3 ? '${(v / 1e3).toDisplay()} kΩ' : '${v.toDisplay()} Ω';
    }

    Widget row(String label, String value, {Color? color}) => Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: _stepDecoration(),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: color ?? const Color(0xFF111827),
            ),
          ),
        ],
      ),
    );

    Widget sectionHeader(String text) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: Color(0xFF6B7280),
          letterSpacing: 0.5,
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        sectionHeader('SLOPE MEASUREMENT  (central difference around Vid = 0)'),
        row('Left  Vid', fmtV(vidL)),
        row('Left  VOUT_diff', fmtV(vdiffL)),
        row('Right Vid', fmtV(vidR)),
        row('Right VOUT_diff', fmtV(vdiffR)),
        row(
          'Measured Avd = ΔVout_diff / ΔVid',
          fmtGain(measuredAvd),
          color: const Color(0xFF1565C0),
        ),

        sectionHeader('QUIESCENT SMALL-SIGNAL PARAMETERS  (at Vid = 0)'),
        row('IDQ = (ID1 + ID2) / 2', fmtA(idQ)),
        row('VOV = √(2·IDQ / k)', fmtV(vov)),
        row('gm = √(2·k·IDQ)', fmtS(gm)),
        row('RD', fmtOhm(rd)),
        row(
          'Estimated Avd = −gm·RD',
          fmtGain(estimatedAvd),
          color: const Color(0xFF6A1B9A),
        ),

        sectionHeader('ACCURACY'),
        row(
          'Error',
          (errorPct == null || !errorPct.isFinite)
              ? '—'
              : '${errorPct.toDisplay()} %',
          color: (errorPct != null && errorPct.isFinite && errorPct < 10.0)
              ? const Color(0xFF16A34A)
              : const Color(0xFFD97706),
        ),

        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: pass ? const Color(0xFFF0FDF4) : const Color(0xFFFFFBEB),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: pass ? const Color(0xFF86EFAC) : const Color(0xFFFCD34D),
            ),
          ),
          child: Text(
            pass
                ? 'PASS: Measured Avd matches −gm·RD within 10 %.'
                : 'WARN: Discrepancy > 10 %. Check Vid step size or bias symmetry.',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: pass ? const Color(0xFF16A34A) : const Color(0xFFD97706),
            ),
          ),
        ),

        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF0F9FF),
            border: Border.all(color: const Color(0xFFBAE6FD)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Text(
            'Theory: At the balanced operating point (Vid = 0, ID1 = ID2 = Itail/2),\n'
            '  gm = √(2·k·IDQ)   (square-law saturation model)\n'
            '  Avd = ΔVOUT_diff / ΔVid ≈ −gm·RD\n'
            'The negative sign: VOUTP falls when VINP rises.\n'
            'Slope is measured by central difference using the two Vid sweep points nearest to Vid = 0.',
            style: TextStyle(
              fontSize: 12,
              height: 1.55,
              color: Color(0xFF0C4A6E),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMosDiffPairVcmRangeBody(Map<String, dynamic> data) {
    if (data.containsKey('error')) {
      return Text(
        'Error: ${data['error']}',
        style: const TextStyle(color: Colors.red),
      );
    }

    final List<dynamic> rawCurve = (data['curve'] as List<dynamic>?) ?? [];
    final points = rawCurve.whereType<Map<String, dynamic>>().toList();

    final double? vcmLow = (data['vcmLow'] as num?)?.toDouble();
    final double? vcmHigh = (data['vcmHigh'] as num?)?.toDouble();
    final double vdd = (data['vdd'] as num?)?.toDouble() ?? 10.0;
    final double itail = (data['itail'] as num?)?.toDouble() ?? 0.0005;
    final double rd1 = (data['rd1'] as num?)?.toDouble() ?? 10000.0;
    final double vth = (data['vth'] as num?)?.toDouble() ?? 1.0;

    String fmtV(double? v) =>
        v == null || !v.isFinite ? '—' : '${v.toDisplay()} V';
    String fmtA(double v) {
      if (v.abs() >= 1e-3) return '${(v * 1e3).toDisplay()} mA';
      if (v.abs() >= 1e-6) return '${(v * 1e6).toDisplay()} µA';
      return '${v.toDisplayScientific()} A';
    }

    String fmtOhm(double v) =>
        v >= 1e3 ? '${(v / 1e3).toDisplay()} kΩ' : '${v.toDisplay()} Ω';

    Widget paramRow(String label, String value) => Container(
      margin: const EdgeInsets.only(bottom: 5),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: _stepDecoration(),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          Text(value, style: const TextStyle(fontSize: 13)),
        ],
      ),
    );

    final bool hasRange = vcmLow != null && vcmHigh != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Circuit parameters ────────────────────────────────────────────
        const Padding(
          padding: EdgeInsets.only(bottom: 4),
          child: Text(
            'CIRCUIT PARAMETERS',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Color(0xFF6B7280),
              letterSpacing: 0.5,
            ),
          ),
        ),
        paramRow('VDD', fmtV(vdd)),
        paramRow('Itail', fmtA(itail)),
        paramRow('RD', fmtOhm(rd1)),
        paramRow('Vth', fmtV(vth)),
        paramRow('Points swept', '${points.length}'),

        const SizedBox(height: 10),

        // ── Valid range banner ────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: hasRange ? const Color(0xFFF0FDF4) : const Color(0xFFFFFBEB),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: hasRange
                  ? const Color(0xFF86EFAC)
                  : const Color(0xFFFCD34D),
            ),
          ),
          child: Text(
            hasRange
                ? 'Valid common-mode input range (both SAT):\n'
                      '  Vcm_min ≈ ${vcmLow.toDisplay()} V\n'
                      '  Vcm_max ≈ ${vcmHigh.toDisplay()} V\n'
                      '  Range ≈ ${(vcmHigh - vcmLow).toDisplay()} V'
                : 'No valid SAT operating point found in the swept range.',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              height: 1.5,
              color: hasRange
                  ? const Color(0xFF16A34A)
                  : const Color(0xFFD97706),
            ),
          ),
        ),

        const SizedBox(height: 10),

        // ── Chart ─────────────────────────────────────────────────────────
        if (points.length >= 2) ...[
          const Text(
            'Top: VGS (blue), VDS (orange), VOV (teal)  |  '
            'Bottom: ID (green, mA)   ·   green band = SAT region',
            style: TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            height: 420,
            child: CustomPaint(painter: DiffPairVcmRangePainter(points)),
          ),
        ],

        const SizedBox(height: 10),

        // ── Theory ───────────────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF0F9FF),
            border: Border.all(color: const Color(0xFFBAE6FD)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Text(
            'Vcm Range: sweeps VINP = VINN = Vcm with Vid = 0.\n'
            'Low-end limit: Vcm must exceed Vth + VOV so both transistors turn on.\n'
            '  → Vcm_min ≈ VS_min + Vth + VOV\n'
            'High-end limit: drain voltage VOUT = VDD − ID·RD must stay above VS + VOV.\n'
            '  → Vcm_max limited by VDS ≥ VOV (saturation condition).\n'
            'The green shaded band on the chart marks the valid SAT region.',
            style: TextStyle(
              fontSize: 12,
              height: 1.6,
              color: Color(0xFF0C4A6E),
            ),
          ),
        ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // MOS Differential Pair – CMRR Check renderer
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildMosDiffPairCmrrCheckBody(Map<String, dynamic> data) {
    if (data.containsKey('error')) {
      return Text(
        'Error: ${data['error']}',
        style: const TextStyle(color: Colors.red),
      );
    }

    String fmtV(double? v) =>
        v == null || !v.isFinite ? '—' : '${v.toDisplay()} V';
    String fmtA(double? v) {
      if (v == null || !v.isFinite) return '—';
      final mA = v * 1e3;
      return '${mA.toDisplay()} mA';
    }

    String fmtR(double? v) {
      if (v == null || !v.isFinite) return '—';
      if (v >= 1e6) return '${(v / 1e6).toDisplay()} MΩ';
      if (v >= 1e3) return '${(v / 1e3).toDisplay()} kΩ';
      return '${v.toDisplay()} Ω';
    }

    String fmtG(double? v) =>
        v == null || !v.isFinite ? '—' : '${v.toDisplay()} V/V';
    String fmtGm(double? v) {
      if (v == null || !v.isFinite) return '—';
      return '${(v * 1e3).toDisplay()} mS';
    }

    String fmtDb(double? v) =>
        v == null || !v.isFinite ? '∞ dB (ideal)' : '${v.toDisplay()} dB';

    final double itail = (data['itail'] as num?)?.toDouble() ?? 0;
    final double idq = (data['idq'] as num?)?.toDouble() ?? 0;
    final double k = (data['k'] as num?)?.toDouble() ?? 0;
    final double vov = (data['vov'] as num?)?.toDouble() ?? double.nan;
    final double gm = (data['gm'] as num?)?.toDouble() ?? double.nan;
    final double rd = (data['rd'] as num?)?.toDouble() ?? 0;
    final double rtail = (data['rtail'] as num?)?.toDouble() ?? 0;
    final double avd = (data['avd'] as num?)?.toDouble() ?? double.nan;
    final double acm = (data['acm'] as num?)?.toDouble() ?? double.nan;
    final double cmrr = (data['cmrr'] as num?)?.toDouble() ?? double.infinity;
    final double cmrrDb =
        (data['cmrrDb'] as num?)?.toDouble() ?? double.infinity;
    final String quality = (data['quality'] ?? '').toString();
    final List<dynamic> theory = (data['theory'] as List<dynamic>?) ?? [];

    Color qualityColor;
    if (quality.contains('Ideal') || quality == 'Excellent') {
      qualityColor = const Color(0xFF1B5E20);
    } else if (quality == 'Good') {
      qualityColor = const Color(0xFF2E7D32);
    } else if (quality == 'Moderate') {
      qualityColor = const Color(0xFFE65100);
    } else {
      qualityColor = const Color(0xFFB71C1C);
    }

    Widget row(String label, String value, {Color? valueColor}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 260,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: Color(0xFF37474F)),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: valueColor ?? const Color(0xFF0D47A1),
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Parameter card ────────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFECEFF1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Circuit Parameters',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF263238),
                ),
              ),
              const SizedBox(height: 8),
              row('Tail current Itail', fmtA(itail)),
              row('Quiescent drain current IDQ = Itail/2', fmtA(idq)),
              row(
                'Transconductance parameter k',
                '${(k * 1e3).toDisplay()} mA/V²',
              ),
              row('Overdrive voltage VOV = √(2·IDQ/k)', fmtV(vov)),
              row('Transconductance gm = √(2·k·IDQ)', fmtGm(gm)),
              row('Drain resistor RD', fmtR(rd)),
              row('Tail impedance Rtail', fmtR(rtail)),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── Gain results ──────────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFE3F2FD),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Gain Estimates',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF0D47A1),
                ),
              ),
              const SizedBox(height: 8),
              row('Differential gain  Avd ≈ −gm·RD', fmtG(avd)),
              row(
                'Common-mode gain   Acm ≈ −RD/(2·Rtail)',
                acm.isFinite ? fmtG(acm) : '≈ 0 (ideal)',
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── CMRR banner ───────────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
          decoration: BoxDecoration(
            color: qualityColor.withValues(alpha: 0.12),
            border: Border.all(color: qualityColor, width: 1.5),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.assessment, color: qualityColor, size: 18),
                  const SizedBox(width: 6),
                  Text(
                    'CMRR Result',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: qualityColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              row(
                'CMRR = |Avd / Acm|',
                cmrr.isFinite ? cmrr.toDisplay() : '∞',
                valueColor: qualityColor,
              ),
              row(
                'CMRR_dB = 20·log₁₀(CMRR)',
                fmtDb(cmrrDb),
                valueColor: qualityColor,
              ),
              row('Quality', quality, valueColor: qualityColor),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── Theory ────────────────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFE8F5E9),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Theory',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF1B5E20),
                ),
              ),
              const SizedBox(height: 6),
              ...theory.map(
                (t) => Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '• ',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF2E7D32),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          t.toString(),
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.5,
                            color: Color(0xFF1B5E20),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // MOS Differential Pair – Full Validation summary renderer
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildMosDiffPairFullValidationBody(Map<String, dynamic> data) {
    if (data.containsKey('error')) {
      return Text(
        'Error: ${data['error']}',
        style: const TextStyle(color: Colors.red),
      );
    }

    final String status = (data['status'] ?? '').toString();
    final List<dynamic> included = (data['included'] as List<dynamic>?) ?? [];
    final String flow = (data['teachingFlow'] ?? '').toString();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Status banner ─────────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
          decoration: BoxDecoration(
            color: const Color(0xFFE8F5E9),
            border: Border.all(color: const Color(0xFF2E7D32), width: 1.5),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.check_circle,
                color: Color(0xFF2E7D32),
                size: 22,
              ),
              const SizedBox(width: 8),
              Text(
                status.isEmpty ? 'Full Validation Complete' : status,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1B5E20),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── Included checks ───────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFECEFF1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Checks Performed',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF263238),
                ),
              ),
              const SizedBox(height: 8),
              ...included.asMap().entries.map(
                (e) => Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${e.key + 1}.  ',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0D47A1),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          e.value.toString(),
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: Color(0xFF37474F),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── Teaching flow ─────────────────────────────────────────────────
        if (flow.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF3E5F5),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Teaching Flow',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: Color(0xFF4A148C),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  flow,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.6,
                    color: Color(0xFF4A148C),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        const Text(
          'Scroll up to review each individual step result.',
          style: TextStyle(fontSize: 12, color: Color(0xFF78909C)),
        ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Active-Load Differential Pair – circuit loaded renderer
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildActiveLoadDiffPairLoadedBody(Map<String, dynamic> data) {
    final String circuit = (data['circuit'] ?? '').toString();
    final String inputPair = (data['inputPair'] ?? '').toString();
    final String activeLoad = (data['activLoad'] ?? '').toString();
    final String tail = (data['tailCurrent'] ?? '').toString();
    final List<dynamic> nodes = (data['nodes'] as List<dynamic>?) ?? [];
    final List<dynamic> keyIdea = (data['keyIdea'] as List<dynamic>?) ?? [];
    final String nextStep = (data['nextStep'] ?? '').toString();

    Widget kv(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 160,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: Color(0xFF37474F)),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0D47A1),
              ),
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Header banner ─────────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
          decoration: BoxDecoration(
            color: const Color(0xFFE8F5E9),
            border: Border.all(color: const Color(0xFF2E7D32), width: 1.5),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.electric_bolt,
                color: Color(0xFF2E7D32),
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  circuit,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1B5E20),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── Device summary ────────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFECEFF1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Devices',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF263238),
                ),
              ),
              const SizedBox(height: 8),
              kv('Input pair', inputPair),
              kv('Active load', activeLoad),
              kv('Tail current', tail),
              const SizedBox(height: 6),
              const Text(
                'Key nodes:',
                style: TextStyle(fontSize: 12, color: Color(0xFF546E7A)),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: nodes
                    .map(
                      (n) => Chip(
                        label: Text(
                          n.toString(),
                          style: const TextStyle(fontSize: 11),
                        ),
                        backgroundColor: const Color(0xFFB0BEC5),
                        padding: EdgeInsets.zero,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── Topology diagram (ASCII) ──────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF263238),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Text(
            '          VDD\n'
            '           │\n'
            '    ┌──────┴──────┐\n'
            '   MP1           MP2\n'
            ' (diode)       (mirror)\n'
            '    │              │\n'
            '  NLEFT           OUT  ← single-ended output\n'
            '    ├── gate ─────┤  (MP1.G = MP2.G = NLEFT)\n'
            '    │              │\n'
            '   M1             M2\n'
            '  VINP           VINN\n'
            '    └──────┬──────┘\n'
            '         NTAIL\n'
            '           │\n'
            '         Itail\n'
            '           │\n'
            '          GND',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              height: 1.4,
              color: Color(0xFF80CBC4),
            ),
          ),
        ),
        const SizedBox(height: 12),

        // ── Key ideas ─────────────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF3E5F5),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Key ideas',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF4A148C),
                ),
              ),
              const SizedBox(height: 6),
              ...keyIdea.asMap().entries.map(
                (e) => Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${e.key + 1}.  ',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF6A1B9A),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          e.value.toString(),
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: Color(0xFF4A148C),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Next step hint ────────────────────────────────────────────────
        if (nextStep.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFE3F2FD),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.arrow_forward,
                  color: Color(0xFF1565C0),
                  size: 16,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    nextStep,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: Color(0xFF0D47A1),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Active-Load Differential Pair – DC Check renderer
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildActiveLoadDiffPairDcCheckBody(Map<String, dynamic> data) {
    if (data.containsKey('error')) {
      return Text(
        'Error: ${data['error']}',
        style: const TextStyle(color: Colors.red),
      );
    }

    // ── formatters ─────────────────────────────────────────────────────────
    String fmtV(double? v) =>
        v == null || !v.isFinite ? '—' : '${v.toDisplay()} V';
    String fmtA(double? v) {
      if (v == null || !v.isFinite) return '—';
      return '${(v * 1e6).toDisplay()} µA';
    }

    String fmtR(double? v) {
      if (v == null || !v.isFinite) return '∞ Ω';
      if (v >= 1e6) return '${(v / 1e6).toDisplay()} MΩ';
      if (v >= 1e3) return '${(v / 1e3).toDisplay()} kΩ';
      return '${v.toDisplay()} Ω';
    }

    String fmtK(double? v) =>
        v == null ? '—' : '${(v * 1e3).toDisplay()} mA/V²';

    Color regionColor(String r) {
      if (r == 'SAT') return const Color(0xFF2E7D32);
      if (r == 'TRIODE') return const Color(0xFFB71C1C);
      return const Color(0xFFE65100);
    }

    // ── unpack ─────────────────────────────────────────────────────────────
    final double vdd = (data['vdd'] as num?)?.toDouble() ?? 10.0;
    final double vinp = (data['vinp'] as num?)?.toDouble() ?? 2.5;
    final double itail = (data['itail'] as num?)?.toDouble() ?? 0;
    final double idq = (data['idq'] as num?)?.toDouble() ?? 0;
    final double kn = (data['kn'] as num?)?.toDouble() ?? 0;
    final double vthn = (data['vthn'] as num?)?.toDouble() ?? 0;
    final double laN = (data['lambdaN'] as num?)?.toDouble() ?? 0;
    final double vovn = (data['vovn'] as num?)?.toDouble() ?? double.nan;
    final double vgsn = (data['vgsn'] as num?)?.toDouble() ?? double.nan;
    final double vs = (data['vs'] as num?)?.toDouble() ?? double.nan;
    final double kp = (data['kp'] as num?)?.toDouble() ?? 0;
    final double vthp = (data['vthp'] as num?)?.toDouble() ?? 0;
    final double laP = (data['lambdaP'] as num?)?.toDouble() ?? 0;
    final double vovp = (data['vovp'] as num?)?.toDouble() ?? double.nan;
    final double vsgp = (data['vsgp'] as num?)?.toDouble() ?? double.nan;
    final double nleft = (data['nleft'] as num?)?.toDouble() ?? double.nan;
    final double voutMin = (data['voutMin'] as num?)?.toDouble() ?? double.nan;
    final double voutMax = (data['voutMax'] as num?)?.toDouble() ?? double.nan;
    final double voutNom = (data['voutNom'] as num?)?.toDouble() ?? double.nan;
    final double ron = (data['ron'] as num?)?.toDouble() ?? double.infinity;
    final double rop = (data['rop'] as num?)?.toDouble() ?? double.infinity;
    final double rout = (data['rout'] as num?)?.toDouble() ?? double.infinity;
    final String m1R = (data['m1Region'] ?? '').toString();
    final String m2R = (data['m2Region'] ?? '').toString();
    final String mp1R = (data['mp1Region'] ?? '').toString();
    final String mp2R = (data['mp2Region'] ?? '').toString();
    final bool valid = data['validRange'] == true;
    final bool pass = data['pass'] == true;
    final List<dynamic> teaching = (data['teaching'] as List<dynamic>?) ?? [];

    Widget row(String label, String value, {Color? vc}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 280,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF37474F)),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: vc ?? const Color(0xFF0D47A1),
            ),
          ),
        ],
      ),
    );

    Widget regionChip(String label, String r) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label: ',
          style: const TextStyle(fontSize: 12, color: Color(0xFF546E7A)),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: regionColor(r).withValues(alpha: 0.15),
            border: Border.all(color: regionColor(r)),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            r,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: regionColor(r),
            ),
          ),
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── PASS / FAIL banner ────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
          decoration: BoxDecoration(
            color: pass ? const Color(0xFFE8F5E9) : const Color(0xFFFFEBEE),
            border: Border.all(
              color: pass ? const Color(0xFF2E7D32) : const Color(0xFFB71C1C),
              width: 1.5,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                pass ? Icons.check_circle : Icons.warning,
                color: pass ? const Color(0xFF2E7D32) : const Color(0xFFB71C1C),
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                pass
                    ? 'PASS — All devices in saturation, valid output range confirmed'
                    : 'WARN — Check device regions or output range',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: pass
                      ? const Color(0xFF1B5E20)
                      : const Color(0xFFB71C1C),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── NMOS input pair ───────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFECEFF1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'NMOS Input Pair  (M1 / M2)',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF263238),
                ),
              ),
              const SizedBox(height: 8),
              row('VDD', fmtV(vdd)),
              row('VINP = VINN (balanced)', fmtV(vinp)),
              row('Itail', fmtA(itail)),
              row('IDQ = Itail / 2', fmtA(idq)),
              row('kn', fmtK(kn)),
              row('Vth_n', fmtV(vthn)),
              row('λn (channel-length mod.)', laN.toDisplay()),
              row('VOVn = √(2·IDQ/kn)', fmtV(vovn)),
              row('VGSn = Vthn + VOVn', fmtV(vgsn)),
              row('VS = VINP − VGSn  (NTAIL)', fmtV(vs)),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── PMOS active load ──────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFE8EAF6),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'PMOS Current-Mirror Active Load  (MP1 diode / MP2 mirror)',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF1A237E),
                ),
              ),
              const SizedBox(height: 8),
              row('kp', fmtK(kp)),
              row('|Vth_p|', fmtV(vthp)),
              row('λp', laP.toDisplay()),
              row('VOVp = √(2·IDQ/kp)', fmtV(vovp)),
              row('VSGp = |Vthp| + VOVp', fmtV(vsgp)),
              row('NLEFT = VDD − VSGp  (mirror gate)', fmtV(nleft)),
              const SizedBox(height: 4),
              const Text(
                'MP1 diode-connected: VGS_P = VDS_P → always SAT',
                style: TextStyle(
                  fontSize: 12,
                  color: Color(0xFF283593),
                  height: 1.4,
                ),
              ),
              const Text(
                'MP2 mirrors MP1: same VGS → IMP2 ≈ IDQ',
                style: TextStyle(
                  fontSize: 12,
                  color: Color(0xFF283593),
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Output range ──────────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: valid ? const Color(0xFFE8F5E9) : const Color(0xFFFFEBEE),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Output Range (OUT node)',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: valid
                      ? const Color(0xFF1B5E20)
                      : const Color(0xFFB71C1C),
                ),
              ),
              const SizedBox(height: 8),
              row('VOUT_min  (M2 sat: VDS2 ≥ VOVn)', fmtV(voutMin)),
              row('VOUT_max  (MP2 sat: VSD ≥ VOVp)', fmtV(voutMax)),
              row('Nominal VOUT  (midpoint, high-Z node)', fmtV(voutNom)),
              const SizedBox(height: 4),
              Text(
                valid
                    ? 'Valid range: ${fmtV(voutMin)} ≤ VOUT ≤ ${fmtV(voutMax)}'
                    : 'No valid output range — circuit cannot bias properly',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: valid
                      ? const Color(0xFF2E7D32)
                      : const Color(0xFFB71C1C),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Output resistance ─────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFE3F2FD),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Output Resistance',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF0D47A1),
                ),
              ),
              const SizedBox(height: 8),
              row('ro_n = 1/(λn·IDQ)', fmtR(ron)),
              row('ro_p = 1/(λp·IDQ)', fmtR(rop)),
              row('Rout = ro_n ∥ ro_p', fmtR(rout)),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Region check ──────────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF5F5F5),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Region Check',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF263238),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  regionChip('M1', m1R),
                  regionChip('M2', m2R),
                  regionChip('MP1', mp1R),
                  regionChip('MP2', mp2R),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Teaching notes ────────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF8E1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Teaching Notes',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF4E342E),
                ),
              ),
              const SizedBox(height: 6),
              ...teaching.map(
                (t) => Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '• ',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF6D4C41),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          t.toString(),
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.5,
                            color: Color(0xFF4E342E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Active-Load Differential Pair – Gain Check renderer
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildActiveLoadDiffPairGainCheckBody(Map<String, dynamic> data) {
    if (data.containsKey('error')) {
      return Text(
        'Error: ${data['error']}',
        style: const TextStyle(color: Colors.red),
      );
    }

    String fmtA(double? v) {
      if (v == null || !v.isFinite) return '—';
      return '${(v * 1e6).toDisplay()} µA';
    }

    String fmtV(double? v) =>
        v == null || !v.isFinite ? '—' : '${v.toDisplay()} V';
    String fmtGm(double? v) {
      if (v == null || !v.isFinite) return '—';
      return '${(v * 1e3).toDisplay()} mS';
    }

    String fmtR(double? v) {
      if (v == null || !v.isFinite) return '∞ Ω';
      if (v >= 1e6) return '${(v / 1e6).toDisplay()} MΩ';
      if (v >= 1e3) return '${(v / 1e3).toDisplay()} kΩ';
      return '${v.toDisplay()} Ω';
    }

    String fmtGain(double? v) =>
        v == null || !v.isFinite ? '—' : '${v.toDisplay()} V/V';

    final double idq = (data['idq'] as num?)?.toDouble() ?? 0;
    final double kn = (data['kn'] as num?)?.toDouble() ?? 0;
    final double vov = (data['vov'] as num?)?.toDouble() ?? double.nan;
    final double gm = (data['gm'] as num?)?.toDouble() ?? double.nan;
    final double lambdaN = (data['lambdaN'] as num?)?.toDouble() ?? 0;
    final double lambdaP = (data['lambdaP'] as num?)?.toDouble() ?? 0;
    final double ron = (data['ron'] as num?)?.toDouble() ?? double.infinity;
    final double rop = (data['rop'] as num?)?.toDouble() ?? double.infinity;
    final double rout = (data['rout'] as num?)?.toDouble() ?? double.infinity;
    final double rdRef = (data['rdRef'] as num?)?.toDouble() ?? 10000;
    final double avRd = (data['avRd'] as num?)?.toDouble() ?? double.nan;
    final double avActive =
        (data['avActive'] as num?)?.toDouble() ?? double.nan;
    final double ratio = (data['gainRatio'] as num?)?.toDouble() ?? double.nan;
    final bool pass = data['pass'] == true;
    final List<dynamic> teaching = (data['teaching'] as List<dynamic>?) ?? [];

    Widget row(String label, String value, {Color? vc, double w = 290}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2.5),
          child: Row(
            children: [
              SizedBox(
                width: w,
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF37474F),
                  ),
                ),
              ),
              Text(
                value,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: vc ?? const Color(0xFF0D47A1),
                ),
              ),
            ],
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── PASS banner ───────────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
          decoration: BoxDecoration(
            color: pass ? const Color(0xFFE8F5E9) : const Color(0xFFFFEBEE),
            border: Border.all(
              color: pass ? const Color(0xFF2E7D32) : const Color(0xFFB71C1C),
              width: 1.5,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                pass ? Icons.check_circle : Icons.warning,
                color: pass ? const Color(0xFF2E7D32) : const Color(0xFFB71C1C),
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                pass
                    ? 'PASS — Active-load gain exceeds resistor-load gain'
                    : 'WARN — Check parameters',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: pass
                      ? const Color(0xFF1B5E20)
                      : const Color(0xFFB71C1C),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── Quiescent point ───────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFECEFF1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Quiescent Operating Point',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF263238),
                ),
              ),
              const SizedBox(height: 8),
              row('IDQ = Itail / 2', fmtA(idq)),
              row('kn', '${(kn * 1e3).toDisplay()} mA/V²'),
              row('VOVn = √(2·IDQ/kn)', fmtV(vov)),
              row('gm = √(2·kn·IDQ)', fmtGm(gm)),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Output resistance ─────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFE8EAF6),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Output Resistance',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF1A237E),
                ),
              ),
              const SizedBox(height: 8),
              row('λn', lambdaN.toDisplay()),
              row('λp', lambdaP.toDisplay()),
              row('ro_n = 1 / (λn · IDQ)', fmtR(ron)),
              row('ro_p = 1 / (λp · IDQ)', fmtR(rop)),
              row('Rout = ro_n ∥ ro_p', fmtR(rout)),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Gain comparison ───────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFE3F2FD),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Gain Comparison',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF0D47A1),
                ),
              ),
              const SizedBox(height: 8),
              row(
                'Reference RD (resistor load)',
                fmtR(rdRef),
                vc: const Color(0xFF546E7A),
              ),
              row(
                'Resistor-load   Av ≈ −gm · RD',
                fmtGain(avRd),
                vc: const Color(0xFF546E7A),
              ),
              const Divider(height: 14),
              row(
                'Active-load     Av ≈ −gm · Rout',
                fmtGain(avActive),
                vc: const Color(0xFF0D47A1),
              ),
              if (ratio.isFinite)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      const SizedBox(width: 290),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFF0D47A1,
                          ).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFF0D47A1)),
                        ),
                        child: Text(
                          '${ratio.toDisplay()}× improvement',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0D47A1),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Teaching notes ────────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF8E1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Teaching Notes',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF4E342E),
                ),
              ),
              const SizedBox(height: 6),
              ...teaching.map(
                (t) => Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '• ',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF6D4C41),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          t.toString(),
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.5,
                            color: Color(0xFF4E342E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Active-Load Output Swing Check renderer
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildActiveLoadOutputSwingCheckBody(Map<String, dynamic> data) {
    if (data.containsKey('error')) {
      return Text(
        'Error: ${data['error']}',
        style: const TextStyle(color: Colors.red),
      );
    }

    String fmtV(double? v) =>
        v == null || !v.isFinite ? '—' : '${v.toDisplay()} V';
    String fmtA(double? v) {
      if (v == null || !v.isFinite) return '—';
      return '${(v * 1e6).toDisplay()} µA';
    }

    final double vdd = (data['vdd'] as num?)?.toDouble() ?? 10.0;
    final double itail = (data['itail'] as num?)?.toDouble() ?? 0;
    final double idq = (data['idq'] as num?)?.toDouble() ?? 0;
    final double vthn = (data['vthn'] as num?)?.toDouble() ?? 0;
    final double vovn = (data['vovn'] as num?)?.toDouble() ?? double.nan;
    final double vgsn = (data['vgsn'] as num?)?.toDouble() ?? double.nan;
    final double vs = (data['vs'] as num?)?.toDouble() ?? double.nan;
    final double vthp = (data['vthp'] as num?)?.toDouble() ?? 0;
    final double vovp = (data['vovp'] as num?)?.toDouble() ?? double.nan;
    final double voutMin = (data['voutMin'] as num?)?.toDouble() ?? double.nan;
    final double voutMax = (data['voutMax'] as num?)?.toDouble() ?? double.nan;
    final double swingRange =
        (data['swingRange'] as num?)?.toDouble() ?? double.nan;
    final double voutMid = (data['voutMid'] as num?)?.toDouble() ?? double.nan;
    final bool valid = data['valid'] == true;
    final List<dynamic> teaching = (data['teaching'] as List<dynamic>?) ?? [];

    Widget row(String label, String value, {Color? vc, double w = 300}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2.5),
          child: Row(
            children: [
              SizedBox(
                width: w,
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF37474F),
                  ),
                ),
              ),
              Text(
                value,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: vc ?? const Color(0xFF0D47A1),
                ),
              ),
            ],
          ),
        );

    // ── swing bar painter ────────────────────────────────────────────────
    Widget swingBar() {
      if (!valid) return const SizedBox.shrink();
      return LayoutBuilder(
        builder: (ctx, bc) {
          final double w = bc.maxWidth;
          final double lo = voutMin / vdd; // fraction of VDD
          final double hi = voutMax / vdd;
          final double mid = voutMid / vdd;
          return SizedBox(
            height: 48,
            child: CustomPaint(
              size: Size(w, 48),
              painter: _SwingBarPainter(lo: lo, hi: hi, mid: mid),
            ),
          );
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── PASS banner ───────────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
          decoration: BoxDecoration(
            color: valid ? const Color(0xFFE8F5E9) : const Color(0xFFFFEBEE),
            border: Border.all(
              color: valid ? const Color(0xFF2E7D32) : const Color(0xFFB71C1C),
              width: 1.5,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                valid ? Icons.check_circle : Icons.warning,
                color: valid
                    ? const Color(0xFF2E7D32)
                    : const Color(0xFFB71C1C),
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                valid
                    ? 'PASS — Valid output swing range confirmed'
                    : 'WARN — No valid output swing range',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: valid
                      ? const Color(0xFF1B5E20)
                      : const Color(0xFFB71C1C),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── Bias parameters ───────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFECEFF1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Bias Parameters',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF263238),
                ),
              ),
              const SizedBox(height: 8),
              row('VDD', fmtV(vdd)),
              row('Itail', fmtA(itail)),
              row('IDQ = Itail / 2', fmtA(idq)),
              row('Vth_n', fmtV(vthn)),
              row('VOVn = √(2·IDQ/kn)', fmtV(vovn)),
              row('VGSn = Vthn + VOVn', fmtV(vgsn)),
              row('VS (NTAIL) = VINP − VGSn', fmtV(vs)),
              row('|Vth_p|', fmtV(vthp)),
              row('VOVp = √(2·IDQ/kp)', fmtV(vovp)),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Swing range ───────────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: valid ? const Color(0xFFE8F5E9) : const Color(0xFFFFEBEE),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Output Swing Range',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: valid
                      ? const Color(0xFF1B5E20)
                      : const Color(0xFFB71C1C),
                ),
              ),
              const SizedBox(height: 8),
              row(
                'VOUT_min = VS + VOVn   (M2 sat limit)',
                fmtV(voutMin),
                vc: const Color(0xFFB71C1C),
              ),
              row(
                'VOUT_max = VDD − VOVp  (MP2 sat limit)',
                fmtV(voutMax),
                vc: const Color(0xFF1565C0),
              ),
              row(
                'Swing range  = VOUT_max − VOUT_min',
                swingRange.isFinite ? '${swingRange.toDisplay()} V' : '—',
                vc: const Color(0xFF2E7D32),
              ),
              row(
                'Recommended bias point  (midpoint)',
                fmtV(voutMid),
                vc: const Color(0xFF6A1B9A),
              ),
              const SizedBox(height: 10),
              // visual bar
              swingBar(),
              const SizedBox(height: 6),
              Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    color: const Color(0xFFB71C1C).withValues(alpha: 0.7),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    'VOUT_min',
                    style: TextStyle(fontSize: 11, color: Color(0xFF37474F)),
                  ),
                  const SizedBox(width: 16),
                  Container(
                    width: 12,
                    height: 12,
                    color: const Color(0xFF43A047),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    'Valid swing',
                    style: TextStyle(fontSize: 11, color: Color(0xFF37474F)),
                  ),
                  const SizedBox(width: 16),
                  Container(
                    width: 12,
                    height: 12,
                    color: const Color(0xFF1565C0).withValues(alpha: 0.7),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    'VOUT_max',
                    style: TextStyle(fontSize: 11, color: Color(0xFF37474F)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Saturation conditions ─────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFE3F2FD),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Saturation Conditions',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF0D47A1),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'M2 (NMOS) stays in SAT when:\n'
                '   VDS2 ≥ VOVn   →   VOUT − VS ≥ VOVn   →   VOUT ≥ VS + VOVn\n\n'
                'MP2 (PMOS) stays in SAT when:\n'
                '   VSD_P2 ≥ VOVp   →   VDD − VOUT ≥ VOVp   →   VOUT ≤ VDD − VOVp\n\n'
                'When either transistor leaves saturation, Rout drops dramatically\n'
                'and the gain formula Av ≈ −gm · Rout is no longer valid.',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.6,
                  color: Color(0xFF0D47A1),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Teaching notes ────────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF8E1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Teaching Notes',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF4E342E),
                ),
              ),
              const SizedBox(height: 6),
              ...teaching.map(
                (t) => Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '• ',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF6D4C41),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          t.toString(),
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.5,
                            color: Color(0xFF4E342E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Active-Load Differential Pair – Full Validation summary renderer
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildActiveLoadFullValidationBody(Map<String, dynamic> data) {
    if (data.containsKey('error')) {
      return Text(
        'Error: ${data['error']}',
        style: const TextStyle(color: Colors.red),
      );
    }

    final String status = (data['status'] ?? '').toString();
    final String conclusion = (data['conclusion'] ?? '').toString();
    final String flow = (data['teachingFlow'] ?? '').toString();
    final List<dynamic> included = (data['included'] as List<dynamic>?) ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Status banner ─────────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
          decoration: BoxDecoration(
            color: const Color(0xFFE8F5E9),
            border: Border.all(color: const Color(0xFF2E7D32), width: 1.5),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.check_circle,
                color: Color(0xFF2E7D32),
                size: 22,
              ),
              const SizedBox(width: 8),
              Text(
                status.isEmpty
                    ? 'Active-Load Full Validation Complete'
                    : status,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1B5E20),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── Checks performed ──────────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFECEFF1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Checks Performed',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF263238),
                ),
              ),
              const SizedBox(height: 8),
              ...included.asMap().entries.map(
                (e) => Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${e.key + 1}.  ',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF00695C),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          e.value.toString(),
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: Color(0xFF37474F),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── Conclusion ────────────────────────────────────────────────────
        if (conclusion.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFE3F2FD),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Conclusion',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: Color(0xFF0D47A1),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  conclusion,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.6,
                    color: Color(0xFF0D47A1),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),

        // ── Teaching flow ─────────────────────────────────────────────────
        if (flow.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF3E5F5),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Teaching Flow',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: Color(0xFF4A148C),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  flow,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.6,
                    color: Color(0xFF4A148C),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        const Text(
          'Scroll up to review each individual step result.',
          style: TextStyle(fontSize: 12, color: Color(0xFF78909C)),
        ),
      ],
    );
  }

  List<Map<String, double>> _mergeTransientWaveform() {
    final vinPts = controller.transientWaveforms['Vin'] ?? <WavePoint>[];
    final voutPts = controller.transientWaveforms['Vout'] ?? <WavePoint>[];
    final len = min(vinPts.length, voutPts.length);
    return List.generate(
      len,
      (i) => {
        't': vinPts[i].t,
        'vin': vinPts[i].value,
        'vout': voutPts[i].value,
      },
    );
  }

  List<Map<String, double>> _mergeDiffPairWaveform() {
    final vinpPts = controller.transientWaveforms['Vinp'] ?? <WavePoint>[];
    final vinnPts = controller.transientWaveforms['Vinn'] ?? <WavePoint>[];
    final vout1Pts = controller.transientWaveforms['Vout1'] ?? <WavePoint>[];
    final vout2Pts = controller.transientWaveforms['Vout2'] ?? <WavePoint>[];
    final len = [
      vinpPts.length,
      vinnPts.length,
      vout1Pts.length,
      vout2Pts.length,
    ].reduce(min);
    return List.generate(
      len,
      (i) => {
        't': vinpPts[i].t,
        'vinp': vinpPts[i].value,
        'vinn': vinnPts[i].value,
        'vout1': vout1Pts[i].value,
        'vout2': vout2Pts[i].value,
      },
    );
  }

  // ─── MOS Differential Pair Transient teaching panel ──────────────────────

  Widget _buildMosDiffPairTransientBody(Map<String, dynamic> data) {
    if (data.containsKey('error')) {
      return Text(
        'Error: ${data['error']}',
        style: const TextStyle(color: Colors.red),
      );
    }

    final List<Map<String, double>> waveform = _mergeDiffPairWaveform();
    final double vdd = (data['vdd'] as num?)?.toDouble() ?? 10.0;
    final double freq = (data['freq'] as num?)?.toDouble() ?? 1000.0;
    final double vinpDc = (data['vinpDc'] as num?)?.toDouble() ?? 2.5;
    final double vinnDc = (data['vinnDc'] as num?)?.toDouble() ?? 2.5;
    final double vinpAc = (data['vinpAc'] as num?)?.toDouble() ?? 0.5;
    final int cycles = (data['cycles'] as num?)?.toInt() ?? 3;
    final double rd1 = (data['rd1'] as num?)?.toDouble() ?? 10000.0;
    final double itail = (data['itail'] as num?)?.toDouble() ?? 0.0005;
    final double? gmDc = (data['gmDc'] as num?)?.toDouble();
    final double? avFormula = (data['avFormula'] as num?)?.toDouble();
    final double? avgGain = (data['avgGain'] as num?)?.toDouble();
    final double? vgs1Dc = (data['vgs1Dc'] as num?)?.toDouble();
    final double? vsDc = (data['vsDc'] as num?)?.toDouble();

    String fmtOhm(double r) {
      if (r >= 1e3) return '${(r / 1e3).toDisplay()} kΩ';
      return '${r.toDisplay()} Ω';
    }

    String fmtSI(double v) {
      final a = v.abs();
      if (a >= 1) return v.toDisplay();
      if (a >= 1e-3) return '${(v * 1e3).toDisplay()} m';
      if (a >= 1e-6) return '${(v * 1e6).toDisplay()} µ';
      return v.toDisplayScientific();
    }

    const Color headColor = Color(0xFF065F46);
    const Color boxBg = Color(0xFFECFDF5);
    const Color boxBorder = Color(0xFF6EE7B7);

    Widget sectionTitle(String numbered) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        numbered,
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 13,
          color: headColor,
        ),
      ),
    );

    Widget bodyText(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text(t, style: const TextStyle(fontSize: 12, height: 1.5)),
    );

    // Inline LaTeX line with body-text-style vertical padding
    Widget latexLine(String latex) => Padding(
      padding: const EdgeInsets.only(bottom: 4, top: 1),
      child: _latexLine(latex),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Simulation parameters ──────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: _stepDecoration(),
          child: Wrap(
            spacing: 24,
            runSpacing: 4,
            children: [
              _paramChip('VINP DC', '${vinpDc.toDisplay()} V'),
              _paramChip('VINN DC', '${vinnDc.toDisplay()} V'),
              _paramChip('VINP AC', '±${vinpAc.toDisplay()} V'),
              _paramChip('Freq', '${freq.toDisplay()} Hz'),
              _paramChip('Cycles', '$cycles'),
              _paramChip('VDD', '${vdd.toDisplay()} V'),
              _paramChip('RD', fmtOhm(rd1)),
              _paramChip('Itail', '${(itail * 1e3).toDisplay()} mA'),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // ── 6-block teaching panel ─────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: boxBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: boxBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Teaching Model',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: headColor,
                ),
              ),
              const Divider(height: 16, color: boxBorder),

              // 1. Circuit Role
              sectionTitle('1.  Circuit Role'),
              bodyText(
                'M1 (driven by VINP) and M2 (driven by VINN) share '
                'a tail current source.',
              ),
              latexLine(r'I_{tail} = I_{D1} + I_{D2}'),
              bodyText('When VINP rises, M1 draws more current:'),
              latexLine(
                r'I_{D1}\uparrow,\;I_{D2}\downarrow'
                r'\;\Rightarrow\;'
                r'V_{out1}=V_{DD}-I_{D1}R_D\;\text{falls (inv.)},'
                r'\;V_{out2}\;\text{rises}',
              ),
              const SizedBox(height: 10),

              // 2. Current Steering
              sectionTitle('2.  Current Steering — KCL Constraint'),
              _latexBlock(
                r'I_{D1}(V_S) + I_{D2}(V_S) = I_{tail}'
                r'\quad\Rightarrow\quad'
                r'V_S \text{ solved by bisection at each }t',
              ),
              bodyText(
                'Any increase in M1 current must come at the expense of M2.',
              ),
              if (vsDc != null)
                latexLine(
                  r'V_S \approx '
                  '${vsDc.toDisplay()}'
                  r'\;\mathrm{V}\;\text{(DC bias, common-source node)}',
                ),
              const SizedBox(height: 10),

              // 3. Output Voltages
              sectionTitle('3.  Output Voltages at Each Time Point'),
              _latexBlock(
                r'V_{out1}(t) = V_{DD} - I_{D1}(t)\cdot R_D'
                r',\quad'
                r'V_{out2}(t) = V_{DD} - I_{D2}(t)\cdot R_D',
              ),
              if (vgs1Dc != null)
                latexLine(
                  r'V_{GS1} \approx '
                  '${vgs1Dc.toDisplay()}'
                  r'\;\mathrm{V}'
                  '${vsDc != null ? r',\quad V_{out1,\mathrm{DC}} \approx ' + (vdd - itail / 2 * rd1).toDisplay() + r'\;\mathrm{V}' : ''}',
                ),
              const SizedBox(height: 10),

              // 4. Small-Signal Differential Gain
              sectionTitle('4.  Small-Signal Differential Gain'),
              _latexBlock(
                r'A_v = \frac{d(V_{out1}-V_{out2})}{dV_{inp}}'
                r'\approx -g_m R_D',
              ),
              if (gmDc != null && gmDc > 0) ...[
                latexLine(r'g_m = \text{' + fmtSI(gmDc) + r'}\;\mathrm{A/V}'),
                if (avFormula != null && avFormula.isFinite)
                  latexLine(
                    r'A_v \approx '
                    '${avFormula.toDisplay()}'
                    r'\;\mathrm{V/V}',
                  ),
              ],
              const SizedBox(height: 10),

              // 5. Quasi-static simulation method
              sectionTitle('5.  Quasi-static Simulation Method'),
              bodyText(
                'At every sample point the simulator bisects '
                r'V_S'
                ' to satisfy the KCL constraint, then reads off '
                r'V_{out1}'
                ' and '
                r'V_{out2}'
                '. Each time step is an independent DC operating point.',
              ),
              const SizedBox(height: 10),

              // 6. Transient Verification
              sectionTitle('6.  Transient Verification'),
              _latexBlock(
                r'A_{v,\mathrm{meas}}'
                r'=\frac{\Delta(V_{out1}-V_{out2})}{\Delta V_{inp}}'
                r'\approx -g_m R_D',
              ),
              if (avgGain != null && avgGain.isFinite)
                latexLine(
                  r'A_{v,\mathrm{meas}} = '
                  '${avgGain.toDisplay()}'
                  r'\;\mathrm{V/V}'
                  '${(avFormula != null && avFormula.isFinite) ? r'\quad\bigl(\text{formula: }' + avFormula.toDisplay() + r'\;\mathrm{V/V}\bigr)' : ''}',
                ),
              const SizedBox(height: 4),
              latexLine(
                r'V_{out1}:\;180°\text{ vs }V_{inp}'
                r',\quad'
                r'V_{out2}:\;0°\text{ vs }V_{inp}'
                r',\quad'
                r'|A_v| \approx g_m R_D',
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // ── Waveform chart (4 traces) ──────────────────────────────────────
        LayoutBuilder(
          builder: (context, constraints) {
            final double w = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 600.0;
            return SizedBox(
              width: w,
              height: 300,
              child: CustomPaint(
                size: Size(w, 300),
                painter: DiffPairTransientPainter(waveform: waveform, vdd: vdd),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildMosDiffPairTransientMetricsBody(Map<String, dynamic> data) {
    final double? avgGain = (data['avgDiffGain'] as num?)?.toDouble();
    final double? avFormula = (data['avFormula'] as num?)?.toDouble();
    final double? gmDc = (data['gmDc'] as num?)?.toDouble();
    final bool pass = data['pass'] == true;

    String fmtSI(double v) {
      final a = v.abs();
      if (a >= 1) return v.toDisplay();
      if (a >= 1e-3) return '${(v * 1e3).toDisplay()} m';
      if (a >= 1e-6) return '${(v * 1e6).toDisplay()} µ';
      return v.toDisplayScientific();
    }

    // Row with plain-text label and LaTeX-rendered value
    Widget row(String labelLatex, String valueLatex, {Color? valueColor}) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: _stepDecoration(),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: _latexLine(labelLatex)),
            const SizedBox(width: 8),
            Math.tex(
              valueLatex,
              textStyle: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: valueColor ?? Colors.black87,
              ),
              mathStyle: MathStyle.text,
              onErrorFallback: (_) => Text(
                valueLatex,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: valueColor ?? Colors.black87,
                ),
              ),
            ),
          ],
        ),
      );
    }

    const Color headColor = Color(0xFF065F46);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Formula summary box
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFECFDF5),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF6EE7B7)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Verification Formulae',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: headColor,
                ),
              ),
              const SizedBox(height: 6),
              _latexBlock(
                r'A_{v,\mathrm{meas}}'
                r'=\frac{\Delta(V_{out1}-V_{out2})}{\Delta V_{inp}}'
                r'\approx -g_m R_D',
              ),
            ],
          ),
        ),

        row(
          r'A_{v,\mathrm{meas}}\;\text{(measured differential gain)}',
          avgGain != null && avgGain.isFinite
              ? '${avgGain.toDisplay()}'
                    r'\;\mathrm{V/V}'
              : r'\text{—}',
          valueColor: (avgGain != null && avgGain.isFinite && avgGain < -0.5)
              ? const Color(0xFF166534)
              : Colors.red,
        ),
        if (avFormula != null && avFormula.isFinite)
          row(
            r'-g_m R_D\;\text{(formula prediction)}',
            '${avFormula.toDisplay()}'
                r'\;\mathrm{V/V}',
          ),
        if (gmDc != null && gmDc > 0)
          row(
            r'g_m\;\text{at DC bias}',
            r'\text{' + fmtSI(gmDc) + r'}\;\mathrm{A/V}',
          ),
        row(r'\text{Expected sign}', r'\text{Negative (inverting output)}'),
        row(r'\text{Phase:}\;V_{out1}\;\text{vs}\;V_{inp}', r'180°'),
        row(r'\text{Phase:}\;V_{out2}\;\text{vs}\;V_{inp}', r'0°'),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: pass ? const Color(0xFFDCFCE7) : const Color(0xFFFEF2F2),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: pass ? const Color(0xFF86EFAC) : const Color(0xFFFCA5A5),
            ),
          ),
          child: Text(
            pass
                ? 'PASS — Negative differential gain confirms inverting '
                      'operation. M1 and M2 are correctly steering tail current.'
                : 'WARN — Gain is not sufficiently negative. '
                      'Check that VINP AC amplitude drives the pair out of '
                      'balance, and that both transistors remain in saturation.',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: pass ? const Color(0xFF166534) : const Color(0xFF991B1B),
            ),
          ),
        ),
      ],
    );
  }

  // ── Op-amp preset quasi-static transient ────────────────────────────────
  Widget _buildOpAmpTransientBody(Map<String, dynamic> data) {
    final List<Map<String, double>> waveform = _mergeTransientWaveform();
    final double gain = (data['gain'] as num?)?.toDouble() ?? 1.0;
    final double vpos = (data['vpos'] as num?)?.toDouble() ?? 15.0;
    final double vneg = (data['vneg'] as num?)?.toDouble() ?? -15.0;
    final double freq = (data['freq'] as num?)?.toDouble() ?? 1000.0;
    final int cycles = (data['cycles'] as num?)?.toInt() ?? 3;
    final String waveform_ = (data['waveform'] ?? 'dc').toString();
    final double? amp = (data['amplitude'] as num?)?.toDouble();
    final double? offset = (data['offset'] as num?)?.toDouble();

    const Color headColor = Color(0xFF1D4ED8);
    const Color boxBg = Color(0xFFEFF6FF);
    const Color boxBorder = Color(0xFF93C5FD);

    Widget bodyText(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text(t, style: const TextStyle(fontSize: 12, height: 1.5)),
    );

    // Build waveform description string
    String vinDesc;
    if (waveform_ == 'dc') {
      vinDesc = 'DC ${offset?.toDisplay() ?? '?'} V';
    } else {
      final offStr = offset != null ? ' + ${offset.toDisplay()} V' : '';
      vinDesc =
          '$waveform_  ±${amp?.toDisplay() ?? '?'} V  '
          '@ ${freq.toDisplay()} Hz$offStr';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Parameter chips ────────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: _stepDecoration(),
          child: Wrap(
            spacing: 24,
            runSpacing: 4,
            children: [
              _paramChip('VIN', vinDesc),
              _paramChip('Av', gain.toDisplay()),
              _paramChip('Cycles', '$cycles'),
              _paramChip(
                'Rails',
                '${vneg.toDisplay()} / ${vpos.toDisplay()} V',
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // ── Teaching box ───────────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: boxBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: boxBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Op-Amp Quasi-Static Transient',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: headColor,
                ),
              ),
              const SizedBox(height: 6),
              bodyText(
                'For a purely-resistive op-amp network, output follows '
                'input instantaneously:',
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: _latexLine(r'V_{out}(t) = A_v \cdot V_{in}(t)'),
              ),
              bodyText(
                'Av = ${gain.toDisplay()}  '
                '(from DC analysis)',
              ),
              bodyText(
                'Output is clamped to rail voltages: '
                '[${vneg.toDisplay()} V, ${vpos.toDisplay()} V]',
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Waveform chart ─────────────────────────────────────────────────
        if (waveform.isNotEmpty)
          SizedBox(
            height: 200,
            child: CustomPaint(
              painter: TransientWavePainter(
                waveforms: {
                  'Vin': waveform
                      .map((p) => WavePoint(t: p['t']!, value: p['vin'] ?? 0.0))
                      .toList(),
                  'Vout': waveform
                      .map(
                        (p) => WavePoint(t: p['t']!, value: p['vout'] ?? 0.0),
                      )
                      .toList(),
                },
              ),
            ),
          )
        else
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text(
              'No waveform data — run transient first.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
      ],
    );
  }

  Widget _buildCmosTransientBody(Map<String, dynamic> data) {
    if (data.containsKey('error')) {
      return Text(
        'Error: ${data['error']}',
        style: const TextStyle(color: Colors.red),
      );
    }

    final List<Map<String, double>> waveform = _mergeTransientWaveform();
    final double vdd = (data['vdd'] as num?)?.toDouble() ?? 5.0;
    final double freq = (data['freq'] as num?)?.toDouble() ?? 1000.0;
    final int cycles = (data['cycles'] as num?)?.toInt() ?? 3;
    final String shape = (data['inputShape'] ?? 'square').toString();

    final double kN = (data['kN'] as num?)?.toDouble() ?? 0;
    final double vthN = (data['vthN'] as num?)?.toDouble() ?? 0;
    final double lN = (data['lambdaN'] as num?)?.toDouble() ?? 0;
    final double kP = (data['kP'] as num?)?.toDouble() ?? 0;
    final double vthP = (data['vthP'] as num?)?.toDouble() ?? 0;
    final double lP = (data['lambdaP'] as num?)?.toDouble() ?? 0;
    final double? cload = (data['cload'] as num?)?.toDouble();
    final double? dt = (data['dt'] as num?)?.toDouble();

    String fmtCap(double c) {
      if (c >= 1e-6) return '${(c * 1e6).toDisplay()} μF';
      if (c >= 1e-9) return '${(c * 1e9).toDisplay()} nF';
      return '${(c * 1e12).toDisplay()} pF';
    }

    String fmtTime(double t) {
      if (t >= 1e-3) return '${(t * 1e3).toDisplay()} ms';
      if (t >= 1e-6) return '${(t * 1e6).toDisplay()} μs';
      return '${(t * 1e9).toDisplay()} ns';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Equation card (capacitive transient only) ──────────────────
        if (cload != null) ...[
          _buildCapLoadEquationCard(
            cload: cload,
            dt: dt,
            freq: freq,
            shape: shape,
            vdd: vdd,
            fmtCap: fmtCap,
            fmtTime: fmtTime,
          ),
          const SizedBox(height: 8),
        ],
        // ── Parameter summary row ──────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: _stepDecoration(),
          child: Wrap(
            spacing: 24,
            runSpacing: 4,
            children: [
              _paramChip('Input', '$shape @ ${freq.toDisplay()} Hz'),
              _paramChip('Cycles', '$cycles'),
              _paramChip('VDD', '${vdd.toDisplay()} V'),
              if (cload != null) _paramChip('Cload', fmtCap(cload)),
              if (dt != null) _paramChip('Δt', fmtTime(dt)),
              _paramChip(
                'NMOS',
                'k=${kN.toDisplayScientific()}, Vth=${vthN.toDisplay()}, λ=${lN.toDisplay()}',
              ),
              _paramChip(
                'PMOS',
                'k=${kP.toDisplayScientific()}, Vth=${vthP.toDisplay()}, λ=${lP.toDisplay()}',
              ),
            ],
          ),
        ),
        // ── Waveform plot ──────────────────────────────────────────────
        LayoutBuilder(
          builder: (context, constraints) {
            final double w = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 600.0;
            return Container(
              width: double.infinity,
              height: 280,
              padding: const EdgeInsets.only(top: 4),
              child: CustomPaint(
                size: Size(w, 280),
                painter: CmosTransientPainter(waveform: waveform, vdd: vdd),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildCapLoadEquationCard({
    required double cload,
    required double? dt,
    required double freq,
    required String shape,
    required double vdd,
    required String Function(double) fmtCap,
    required String Function(double) fmtTime,
  }) {
    Widget paramRow(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              '$label:',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            value,
            style: const TextStyle(fontSize: 13, color: Color(0xFF374151)),
          ),
        ],
      ),
    );

    Widget behaviorRow({
      required String vin,
      required String state,
      required String result,
      required bool discharge,
    }) {
      final Color accent = discharge
          ? const Color(0xFFEF4444)
          : const Color(0xFF22C55E);
      final Color bg = discharge
          ? const Color(0xFFFEF2F2)
          : const Color(0xFFF0FDF4);
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                vin,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              state,
              style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
            ),
            const SizedBox(width: 6),
            const Text(
              '→',
              style: TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
            ),
            const SizedBox(width: 6),
            Text(
              result,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: accent,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: _stepDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Governing equation ──────────────────────────────────────
          const Text(
            'Governing Equation',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const SizedBox(height: 8),
          _latexBlock(r'C_{load}\,\dfrac{dV_{out}}{dt} = I_p - I_n'),
          const SizedBox(height: 10),
          // ── Backward Euler + Newton-Raphson ────────────────
          const Text(
            'Backward Euler Discretisation',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const SizedBox(height: 6),

          _latexBlock(r'G_{eq}=\dfrac{C_{load}}{\Delta t}'),

          _latexBlock(r'I_C[k]=G_{eq}\bigl(V_{out}[k]-V_{out}[k-1]\bigr)'),

          const SizedBox(height: 10),

          const Text(
            'Nonlinear Residual Equation',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),

          _latexBlock(r'F(V)=I_P(V)-I_N(V)-G_{eq}(V-V_{out}[k-1])=0'),

          const SizedBox(height: 10),

          const Text(
            'Newton-Raphson Iteration',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),

          _latexBlock(r"F'(V)=-g_{ds,P}-g_{ds,N}-G_{eq}"),

          _latexBlock(
            r'V^{(j+1)}=V^{(j)}-\dfrac{F(V^{(j)})}{F^{\prime}(V^{(j)})}',
          ),
          const SizedBox(height: 14),

          // ── Current parameters ────────────────────────────────────────
          const Text(
            'Current Parameters',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const SizedBox(height: 6),
          paramRow('Cload', fmtCap(cload)),
          if (dt != null) paramRow('Δt', fmtTime(dt)),
          paramRow('Input', '$shape @ ${freq.toDisplay()} Hz'),
          paramRow('VDD', '${vdd.toDisplay()} V'),
          const SizedBox(height: 14),

          // ── Expected behavior ─────────────────────────────────────────
          const Text(
            'Expected Behavior',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const SizedBox(height: 8),
          behaviorRow(
            vin: 'Vin high',
            state: 'NMOS ON, PMOS OFF  →  discharge',
            result: 'Vout ↓',
            discharge: true,
          ),
          behaviorRow(
            vin: 'Vin low ',
            state: 'PMOS ON, NMOS OFF  →  charge',
            result: 'Vout ↑',
            discharge: false,
          ),
        ],
      ),
    );
  }

  // ── NMOS AC Sweep (Bode plot) ─────────────────────────────────────────────
  Widget _buildAcSweepBody(Map<String, dynamic> data) {
    if (data['error'] != null) {
      return Text('AC sweep failed: ${data['error']}');
    }
    final List<Map<String, dynamic>> sweepData =
        (data['sweepData'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
    final double? lowFreqGainDb = (data['lowFreqGainDb'] as num?)?.toDouble();
    final double? f3dB = (data['f3dB'] as num?)?.toDouble();
    final double cload = (data['cload'] as num?)?.toDouble() ?? 10e-12;
    final double fMin = (data['fMin'] as num?)?.toDouble() ?? 10.0;
    final double fMax = (data['fMax'] as num?)?.toDouble() ?? 10e6;
    final String circuitKind = (data['circuitKind'] ?? 'nmos_cs_amp')
        .toString();
    final bool isSourceFollower = circuitKind == 'nmos_source_follower';

    String fmtF(double f) {
      if (f >= 1e6) return '${(f / 1e6).toDisplay()} MHz';
      if (f >= 1e3) return '${(f / 1e3).toDisplay()} kHz';
      return '${f.toDisplay()} Hz';
    }

    String fmtCap(double c) {
      if (c >= 1e-6) return '${(c * 1e6).toDisplay()} μF';
      if (c >= 1e-9) return '${(c * 1e9).toDisplay()} nF';
      return '${(c * 1e12).toDisplay()} pF';
    }

    Widget metricBox(String label, String value, {Color? color}) => Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        border: Border.all(color: const Color(0xFFE5E7EB)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: color ?? const Color(0xFF1D4ED8),
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Parameter row ────────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: _stepDecoration(),
          child: Wrap(
            spacing: 24,
            runSpacing: 4,
            children: [
              _paramChip('Sweep', '${fmtF(fMin)} → ${fmtF(fMax)}'),
              _paramChip('Points', '${sweepData.length}'),
              _paramChip('Cload (added)', fmtCap(cload)),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Bode plot ────────────────────────────────────────────────────
        if (sweepData.isEmpty)
          const Text(
            'No valid AC sweep points. Check the input source and circuit connections.',
          )
        else
          LayoutBuilder(
          builder: (context, constraints) {
            final double w = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 600.0;
            return SizedBox(
              width: w,
              height: 360,
              child: CustomPaint(
                size: Size(w, 360),
                painter: BodePainter(
                  data: sweepData,
                  f3dB: f3dB,
                  fMin: fMin,
                  fMax: fMax,
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 10),

        // ── Extracted metrics ────────────────────────────────────────────
        const Text(
          'Extracted Metrics',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
        const SizedBox(height: 6),
        metricBox(
          'Low-frequency gain',
          lowFreqGainDb != null ? '${lowFreqGainDb.toDisplay()} dB' : 'N/A',
          color: const Color(0xFF1565C0),
        ),
        metricBox(
          '−3 dB bandwidth',
          f3dB != null ? fmtF(f3dB) : 'not found in range',
          color: const Color(0xFFEF4444),
        ),

        // ── Theory note ──────────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF0F9FF),
            border: Border.all(color: const Color(0xFFBAE6FD)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Theory',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: Color(0xFF0369A1),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isSourceFollower
                    ? 'Source follower (common-drain): output at Source node. '
                          'Low-frequency gain is positive and slightly < 1. '
                          'Cload at OUT→GND creates an output pole; output impedance ≈ 1/gm.'
                    : 'Cload is added at OUT→GND to model parasitic output capacitance '
                          '(Cgd + board parasitics). Without it the ideal CS amp has no poles '
                          'and infinite bandwidth.',
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF0C4A6E),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isSourceFollower
                    ? 'f₋₃dB  ≈  1 / (2π · Rout · Cload),   Rout ≈ 1/gm'
                    : 'f₋₃dB  ≈  1 / (2π · RD · Cload)',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFamily: 'monospace',
                  color: Color(0xFF0369A1),
                ),
              ),
              if (f3dB != null) ...[
                const SizedBox(height: 4),
                Text(
                  'Measured: ${fmtF(f3dB)}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF0C4A6E),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ── CMOS Voltage-Transfer Characteristic ─────────────────────────────────
  Widget _buildCmosVtcBody(Map<String, dynamic> data) {
    final List<Map<String, dynamic>> curve = (data['curve'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final double vdd = (data['vdd'] as num?)?.toDouble() ?? 10.0;
    final double? vm = (data['vm'] as num?)?.toDouble();
    final double voh =
        (data['voh'] as num?)?.toDouble() ??
        (data['vout0'] as num?)?.toDouble() ??
        vdd;
    final double vol =
        (data['vol'] as num?)?.toDouble() ??
        (data['voutDD'] as num?)?.toDouble() ??
        0.0;
    final double? vil = (data['vil'] as num?)?.toDouble();
    final double? vih = (data['vih'] as num?)?.toDouble();
    final double? nmh = (data['nmh'] as num?)?.toDouble();
    final double? nml = (data['nml'] as num?)?.toDouble();
    final double maxGain = (data['maxGain'] as num?)?.toDouble() ?? 0.0;

    String fmtV(double v) => '${v.toDisplay()} V';

    // ── Helper: PASS/FAIL row ──────────────────────────────────────────
    Widget expectRow(
      String label,
      String measured,
      String expected,
      bool pass,
    ) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 42,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: pass ? const Color(0xFF22C55E) : const Color(0xFFEF4444),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                pass ? 'PASS' : 'FAIL',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: RichText(
                text: TextSpan(
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF374151),
                  ),
                  children: [
                    TextSpan(
                      text: '$label: ',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    TextSpan(text: 'measured $measured  '),
                    TextSpan(
                      text: '(expected $expected)',
                      style: const TextStyle(color: Color(0xFF6B7280)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    // ── Helper: plain info row ─────────────────────────────────────────
    Widget infoRow(String label, String value, {String? note}) => Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 160,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: Color(0xFF6B7280)),
            ),
          ),
          Expanded(
            child: Text(
              note != null ? '$value   $note' : value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF111827),
              ),
            ),
          ),
        ],
      ),
    );

    final bool passLow = voh >= 0.9 * vdd;
    final bool passHigh = vol <= 0.1 * vdd;
    final bool passFast = maxGain >= 5.0;

    String fmtNm(double? v) => v != null ? fmtV(v) : '—';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── VTC curve ─────────────────────────────────────────────────
        SizedBox(
          height: 260,
          width: double.infinity,
          child: CustomPaint(painter: VinVoutPainter(curve)),
        ),
        const SizedBox(height: 10),

        // ── Measured values ────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Measured Values',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              const SizedBox(height: 6),
              infoRow('VOH  (Vout @ Vin = 0 V)', fmtV(voh)),
              infoRow('VOL  (Vout @ Vin = VDD)', fmtV(vol)),
              infoRow(
                'VM   (switching threshold)',
                vm != null ? fmtV(vm) : 'not detected',
                note: vm != null
                    ? '(≈ ${fmtV(vdd / 2)} expected for symmetric)'
                    : null,
              ),
              infoRow('Max |ΔVout/ΔVin|', '${maxGain.toDisplay()} V/V'),
              const Divider(height: 14),
              infoRow(
                'VIL  (max input for LOW)',
                vil != null ? fmtV(vil) : '—',
              ),
              infoRow(
                'VIH  (min input for HIGH)',
                vih != null ? fmtV(vih) : '—',
              ),
              infoRow(
                'NML  = VIL − VOL',
                fmtNm(nml),
                note: nml != null ? '(low-side noise margin)' : null,
              ),
              infoRow(
                'NMH  = VOH − VIH',
                fmtNm(nmh),
                note: nmh != null ? '(high-side noise margin)' : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Textbook expectations ──────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Textbook Expectations',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              const SizedBox(height: 8),
              expectRow(
                'Vin = 0 V  →  Vout ≈ VDD',
                fmtV(voh),
                '≥ ${fmtV(0.9 * vdd)}',
                passLow,
              ),
              expectRow(
                'Vin = VDD  →  Vout ≈ 0 V',
                fmtV(vol),
                '≤ ${fmtV(0.1 * vdd)}',
                passHigh,
              ),
              expectRow(
                'Fast transition in middle',
                '|gain| = ${maxGain.toDisplay()} V/V',
                '> 5 V/V',
                passFast,
              ),
              const SizedBox(height: 4),
              const Text(
                'Region ★ (QN:Sat QP:Sat) = both transistors in saturation simultaneously. '
                'This is the high-gain transition region where the output inverts sharply.',
                style: TextStyle(
                  fontSize: 12,
                  color: Color(0xFF6B7280),
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── NMOS CS Amp: 电路与模型 ─────────────────────────────────────────────
  Widget _buildNmosCsAmpCircuitAndModel(Map<String, dynamic> data) {
    final double vdd = (data['vdd'] as num?)?.toDouble() ?? 10.0;
    final double rd = (data['rd'] as num?)?.toDouble() ?? 10000.0;
    final double cload = (data['cload'] as num?)?.toDouble() ?? 1e-9;
    final double freq = (data['freq'] as num?)?.toDouble() ?? 1000.0;
    final int cycles = (data['cycles'] as num?)?.toInt() ?? 3;
    final double dt = (data['dt'] as num?)?.toDouble() ?? 0.0;
    final double geq = (data['geq'] as num?)?.toDouble() ?? 0.0;
    final double kN = (data['kN'] as num?)?.toDouble() ?? 0.001;
    final double vthN = (data['vthN'] as num?)?.toDouble() ?? 1.0;
    final double lambdaN = (data['lambdaN'] as num?)?.toDouble() ?? 0.02;

    String fmtR(double r) =>
        r >= 1000 ? '${(r / 1000).toDisplay()} kΩ' : '${r.toDisplay()} Ω';
    String fmtCap(double c) {
      if (c >= 1e-6) return '${(c * 1e6).toDisplay()} μF';
      if (c >= 1e-9) return '${(c * 1e9).toDisplay()} nF';
      return '${(c * 1e12).toDisplay()} pF';
    }

    String fmtTime(double t) {
      if (t >= 1e-3) return '${(t * 1e3).toDisplay()} ms';
      if (t >= 1e-6) return '${(t * 1e6).toDisplay()} μs';
      return '${(t * 1e9).toDisplay()} ns';
    }

    Widget sectionLabel(String text) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Text(
        text,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 1. Circuit topology ──────────────────────────────────────────

        // ── 2. Circuit parameters ────────────────────────────────────────
        sectionLabel('1. 电路参数  Circuit Parameters'),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: _stepDecoration(),
          child: Wrap(
            spacing: 20,
            runSpacing: 6,
            children: [
              _paramChip('VDD', '${vdd.toDisplay()} V'),
              _paramChip('RD', fmtR(rd)),
              _paramChip('Cload', fmtCap(cload)),
              _paramChip('freq', '${freq.toDisplay()} Hz'),
              _paramChip('cycles', '$cycles'),
              _paramChip('Vth', '${vthN.toDisplay()} V'),
              _paramChip('k', kN.toDisplayScientific()),
              _paramChip('λ', lambdaN.toDisplay()),
            ],
          ),
        ),

        // ── 3. NMOS I-V model (3 regions) ────────────────────────────────
        sectionLabel('2. NMOS I-V 模型  (三工作区 / Three Regions)'),
        _latexBlock(
          r'\text{截止 Cutoff:}\quad V_{GS}<V_{th}'
          r'\implies I_D=0',
        ),
        _latexBlock(
          r'\text{线性 Triode:}\quad V_{GS}\!\geq\!V_{th},\;V_{DS}<V_{OV}'
          r'\implies I_D=k\!\left(V_{OV}V_{DS}-\tfrac{1}{2}V_{DS}^2\right)(1+\lambda V_{DS})',
        ),
        _latexBlock(
          r'\text{饱和 Saturation:}\quad V_{DS}\!\geq\!V_{OV}'
          r'\implies I_D=\tfrac{k}{2}V_{OV}^2(1+\lambda V_{DS})',
        ),
        const SizedBox(height: 2),
        _latexBlock(
          r'V_{OV}=V_{GS}-V_{th},\quad '
          r'g_m=kV_{OV}(1+\lambda V_{DS}),\quad '
          r'g_{ds}\approx\frac{k}{2}\lambda V_{OV}^{2}',
        ),

        // ── 4. Backward-Euler companion model for Cload ──────────────────
        sectionLabel('3. 后向欧拉伴随模型  Backward-Euler Companion (Cload)'),
        _latexBlock(
          r'G_{eq}=\dfrac{C_{load}}{\Delta t},\quad I_C[k]=G_{eq}\bigl(V_C[k]-V_C[k-1]\bigr)',
        ),
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 4),
          child: Text(
            'Geq = ${fmtCap(cload)} / ${fmtTime(dt)} = ${geq.toDisplayScientific()} S',
            style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
          ),
        ),

        // ── 5. Initial condition ─────────────────────────────────────────
        sectionLabel('4. 初始条件  Initial Condition  (t = 0)'),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFF0F9FF),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFBAE6FD)),
          ),
          child: Text(
            'Vin = 0 V  →  MN1 截止 (OFF)  →  Vout = VDD = ${vdd.toDisplay()} V\n'
            '输入方波: 0 ↔ ${vdd.toDisplay()} V,  f = ${freq.toDisplay()} Hz,  $cycles 周期',
            style: const TextStyle(
              fontSize: 13,
              height: 1.6,
              color: Color(0xFF0C4A6E),
            ),
          ),
        ),
      ],
    );
  }

  // ── NMOS RD transient waveform card ──────────────────────────────────────
  Widget _buildNmosRdTransientBody(Map<String, dynamic> data) {
    if (data.containsKey('error')) {
      return Text(
        'Error: ${data['error']}',
        style: const TextStyle(color: Colors.red),
      );
    }

    final List<Map<String, double>> waveform = _mergeTransientWaveform();
    final double vdd = (data['vdd'] as num?)?.toDouble() ?? 10.0;
    final double rd = (data['rd'] as num?)?.toDouble() ?? 10000.0;
    final double cload = (data['cload'] as num?)?.toDouble() ?? 1e-9;
    final double dt = (data['dt'] as num?)?.toDouble() ?? 0.0;
    final double freq = (data['freq'] as num?)?.toDouble() ?? 1000.0;
    final int cycles = (data['cycles'] as num?)?.toInt() ?? 3;
    final double kN = (data['kN'] as num?)?.toDouble() ?? 0.0;
    final double vthN = (data['vthN'] as num?)?.toDouble() ?? 0.0;
    final double lN = (data['lambdaN'] as num?)?.toDouble() ?? 0.0;

    String fmtR(double r) =>
        r >= 1000 ? '${(r / 1000).toDisplay()} kΩ' : '${r.toDisplay()} Ω';
    String fmtCap(double c) {
      if (c >= 1e-6) return '${(c * 1e6).toDisplay()} μF';
      if (c >= 1e-9) return '${(c * 1e9).toDisplay()} nF';
      return '${(c * 1e12).toDisplay()} pF';
    }

    String fmtTime(double t) {
      if (t >= 1e-3) return '${(t * 1e3).toDisplay()} ms';
      if (t >= 1e-6) return '${(t * 1e6).toDisplay()} μs';
      return '${(t * 1e9).toDisplay()} ns';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: _stepDecoration(),
          child: Wrap(
            spacing: 24,
            runSpacing: 4,
            children: [
              _paramChip('Input', 'square @ ${freq.toDisplay()} Hz'),
              _paramChip('Cycles', '$cycles'),
              _paramChip('VDD', '${vdd.toDisplay()} V'),
              _paramChip('RD', fmtR(rd)),
              _paramChip('Cload', fmtCap(cload)),
              _paramChip('Δt', fmtTime(dt)),
              _paramChip(
                'NMOS',
                'k=${kN.toDisplayScientific()}, Vth=${vthN.toDisplay()} V, λ=${lN.toDisplay()}',
              ),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final double w = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 600.0;
            return Container(
              width: double.infinity,
              height: 280,
              padding: const EdgeInsets.only(top: 4),
              child: CustomPaint(
                size: Size(w, 280),
                painter: CmosTransientPainter(waveform: waveform, vdd: vdd),
              ),
            );
          },
        ),
      ],
    );
  }

  // ── NMOS NR diagnostics card ──────────────────────────────────────────────
  Widget _buildNrDiagnosticsCard(Map<String, dynamic> data) {
    final double rd = (data['rd'] as num?)?.toDouble() ?? 10000.0;
    final double cload = (data['cload'] as num?)?.toDouble() ?? 1e-9;
    final double dt = (data['dt'] as num?)?.toDouble() ?? 0.0;
    final double freq = (data['freq'] as num?)?.toDouble() ?? 1000.0;
    final double kN = (data['kN'] as num?)?.toDouble() ?? 0.0;
    final double vthN = (data['vthN'] as num?)?.toDouble() ?? 0.0;
    final double lN = (data['lambdaN'] as num?)?.toDouble() ?? 0.0;
    final int maxNrIter = (data['maxNrIter'] as num?)?.toInt() ?? 20;
    final double nrTol = (data['nrTol'] as num?)?.toDouble() ?? 1e-9;
    final int totalSteps = (data['totalSteps'] as num?)?.toInt() ?? 0;
    final int nrItersTotal = (data['nrItersTotal'] as num?)?.toInt() ?? 0;
    final double nrItersAvg = (data['nrItersAvg'] as num?)?.toDouble() ?? 0.0;
    final int nrItersMax = (data['nrItersMax'] as num?)?.toInt() ?? 0;
    final int nrConvergeFails = (data['nrConvergeFails'] as num?)?.toInt() ?? 0;
    final double nrMaxResidual =
        (data['nrMaxResidual'] as num?)?.toDouble() ?? 0.0;

    String fmtR(double r) =>
        r >= 1000 ? '${(r / 1000).toDisplay()} kΩ' : '${r.toDisplay()} Ω';
    String fmtCap(double c) {
      if (c >= 1e-9) return '${(c * 1e9).toDisplay()} nF';
      return '${(c * 1e12).toDisplay()} pF';
    }

    String fmtTime(double t) {
      if (t >= 1e-6) return '${(t * 1e6).toDisplay()} μs';
      return '${(t * 1e9).toDisplay()} ns';
    }

    Widget sectionLabel(String text) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Text(
        text,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      ),
    );

    Widget statRow(String label, String value, {bool warn = false}) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 13, color: Color(0xFF6B7280)),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: warn ? const Color(0xFFDC2626) : const Color(0xFF111827),
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Section 1: Governing equations ────────────────────────────────
        sectionLabel('KCL at Vout (continuous time)'),
        _latexBlock(
          r'\frac{V_{DD}-V_{out}}{R_D} = I_d(V_{in},\,V_{out}) + C_{load}\,\frac{dV_{out}}{dt}',
        ),

        sectionLabel('Backward Euler discretisation'),
        _latexBlock(r'G_{eq} = \dfrac{C_{load}}{\Delta t}'),
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            '= ${fmtCap(cload)} / ${fmtTime(dt)} = ${(cload / dt).toDisplayScientific()} S',
            style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
          ),
        ),
        _latexBlock(
          r'C_{load}\,\dfrac{dV_{out}}{dt} \approx G_{eq}\bigl(V_{out}[k{+}1] - V_{out}[k]\bigr)',
        ),

        sectionLabel('KCL residual function'),
        _latexBlock(
          r'f(V_{out}) = \dfrac{V_{DD}-V_{out}}{R_D} - I_d(V_{in},V_{out}) - G_{eq}(V_{out}-V_{out}^{\mathrm{old}}) = 0',
        ),

        sectionLabel('Newton-Raphson update'),
        _latexBlock(r"f'(V_{out}) = -\dfrac{1}{R_D} - g_{ds} - G_{eq}"),
        _latexBlock(
          r"V_{out}^{\mathrm{next}} = V_{out}^{\mathrm{guess}} - \dfrac{f(V_{out}^{\mathrm{guess}})}{f'(V_{out}^{\mathrm{guess}})}",
        ),

        // ── Section 2: Current parameters ─────────────────────────────────
        sectionLabel('Current Parameters'),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Wrap(
            spacing: 20,
            runSpacing: 4,
            children: [
              _paramChip('RD', fmtR(rd)),
              _paramChip('Cload', fmtCap(cload)),
              _paramChip('Geq', '${(cload / dt).toDisplayScientific()} S'),
              _paramChip('Δt', fmtTime(dt)),
              _paramChip('f_in', '${freq.toDisplay()} Hz'),
              _paramChip('kN', kN.toDisplayScientific()),
              _paramChip('Vth', '${vthN.toDisplay()} V'),
              _paramChip('λ', lN.toDisplay()),
              _paramChip('NR tol', nrTol.toDisplayScientific()),
              _paramChip('NR max', '$maxNrIter iters'),
            ],
          ),
        ),

        // ── Section 3: NR statistics ───────────────────────────────────────
        sectionLabel('Newton-Raphson Statistics'),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: _stepDecoration(),
          child: Column(
            children: [
              statRow('Total time steps', '$totalSteps'),
              statRow('Total NR iterations', '$nrItersTotal'),
              statRow('Avg iterations / step', nrItersAvg.toDisplay()),
              statRow(
                'Max iterations in one step',
                '$nrItersMax',
                warn: nrItersMax >= maxNrIter,
              ),
              statRow(
                'Non-converged steps',
                '$nrConvergeFails',
                warn: nrConvergeFails > 0,
              ),
              statRow(
                'Max residual at convergence',
                nrMaxResidual.toDisplayScientific(),
                warn: nrMaxResidual > 1e-6,
              ),
            ],
          ),
        ),

        // ── Convergence verdict ───────────────────────────────────────────
        const SizedBox(height: 4),
        Builder(
          builder: (_) {
            final bool pass = nrConvergeFails == 0 && nrMaxResidual < 1e-6;
            final String badge = pass ? 'PASS' : 'WARN';
            final String detail = pass
                ? 'Newton-Raphson converged for all $totalSteps time steps.'
                : (nrConvergeFails > 0
                      ? '$nrConvergeFails step(s) did not converge within $maxNrIter iterations; '
                            'try a smaller Δt or tighter model.'
                      : 'Max residual ${nrMaxResidual.toDisplayScientific()} exceeds 1e-6; '
                            'solution may be inaccurate.');
            final Color bg = pass
                ? const Color(0xFFF0FDF4)
                : const Color(0xFFFFFBEB);
            final Color border = pass
                ? const Color(0xFF86EFAC)
                : const Color(0xFFFCD34D);
            final Color badgeColor = pass
                ? const Color(0xFF22C55E)
                : const Color(0xFFF59E0B);
            return Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: bg,
                border: Border.all(color: border),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColor,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      detail,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF374151),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildTimingMetricsCard(Map<String, dynamic> data) {
    final double vdd = (data['vdd'] as num?)?.toDouble() ?? 0;
    final double v10 = (data['v10'] as num?)?.toDouble() ?? (vdd * 0.1);
    final double v50 = (data['v50'] as num?)?.toDouble() ?? (vdd * 0.5);
    final double v90 = (data['v90'] as num?)?.toDouble() ?? (vdd * 0.9);
    final double? fallTime = (data['fallTime'] as num?)?.toDouble();
    final double? riseTime = (data['riseTime'] as num?)?.toDouble();
    final double? tPHL = (data['tPHL'] as num?)?.toDouble();
    final double? tPLH = (data['tPLH'] as num?)?.toDouble();
    final String symmetryStatus = (data['symmetryStatus'] as String?) ?? 'N/A';
    final String symmetryDetail = (data['symmetryDetail'] as String?) ?? '';

    String fmtT(double? t) {
      if (t == null) return 'N/A';
      if (t < 0) return '${fmtT(-t)} (neg — check waveform)';
      if (t >= 1e-3) return '${(t * 1e3).toDisplay()} ms';
      if (t >= 1e-6) return '${(t * 1e6).toDisplay()} μs';
      if (t >= 1e-9) return '${(t * 1e9).toDisplay()} ns';
      return '${(t * 1e12).toDisplay()} ps';
    }

    String fmtV(double v) => '${v.toDisplay()} V';

    Widget threshRow(String label, double v) => Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: Color(0xFF6B7280)),
            ),
          ),
          Text(
            fmtV(v),
            style: const TextStyle(fontSize: 13, color: Color(0xFF374151)),
          ),
        ],
      ),
    );

    Widget metricRow(String label, double? value, {Color? color}) {
      final bool hasValue = value != null;
      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: hasValue ? const Color(0xFFF9FAFB) : const Color(0xFFFEF2F2),
          border: Border.all(
            color: hasValue ? const Color(0xFFE5E7EB) : const Color(0xFFFCA5A5),
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
            Text(
              fmtT(value),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: hasValue
                    ? (color ?? const Color(0xFF1D4ED8))
                    : Colors.red,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Threshold legend ─────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'VDD = ${fmtV(vdd)}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 6),
              threshRow('90% threshold =', v90),
              threshRow('50% threshold =', v50),
              threshRow('10% threshold =', v10),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Propagation delays ───────────────────────────────────────────
        const Text(
          'Propagation Delay',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
        const SizedBox(height: 6),
        metricRow(
          'tPHL  (Vin ↑ → Vout 50% ↓)',
          tPHL,
          color: const Color(0xFFEF4444),
        ),
        metricRow(
          'tPLH  (Vin ↓ → Vout 50% ↑)',
          tPLH,
          color: const Color(0xFF22C55E),
        ),

        // ── Transition times ─────────────────────────────────────────────
        const Text(
          'Transition Times (10% ↔ 90%)',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
        const SizedBox(height: 6),
        metricRow(
          'Fall time  (90% → 10%)',
          fallTime,
          color: const Color(0xFFEF4444),
        ),
        metricRow(
          'Rise time  (10% → 90%)',
          riseTime,
          color: const Color(0xFF22C55E),
        ),

        // ── Symmetry verdict ─────────────────────────────────────────────
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: symmetryStatus == 'PASS'
                ? const Color(0xFFF0FDF4)
                : symmetryStatus == 'WARN'
                ? const Color(0xFFFFFBEB)
                : const Color(0xFFF9FAFB),
            border: Border.all(
              color: symmetryStatus == 'PASS'
                  ? const Color(0xFF86EFAC)
                  : symmetryStatus == 'WARN'
                  ? const Color(0xFFFCD34D)
                  : const Color(0xFFE5E7EB),
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: symmetryStatus == 'PASS'
                      ? const Color(0xFF22C55E)
                      : symmetryStatus == 'WARN'
                      ? const Color(0xFFF59E0B)
                      : const Color(0xFF9CA3AF),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  symmetryStatus,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  symmetryDetail,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF374151),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _paramChip(String label, String value) {
    return RichText(
      text: TextSpan(
        style: const TextStyle(fontSize: 13, color: Colors.black87),
        children: [
          TextSpan(
            text: '$label: ',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          TextSpan(text: value),
        ],
      ),
    );
  }

  Widget _mosStepBody(Map data) {
    final type = data['Device Type']?.toString() ?? 'MOS';
    final workRegion = data['Operating Region']?.toString() ?? 'Unknown';
    final switchState = data['Switch State']?.toString() ?? 'Unknown';

    final bool isNmos = type == 'NMOS';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '1. Device and Pins',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        _kvBlock({
          'Device Type': type,
          'D Pin': data['D Node'],
          'G Pin': data['G Node'],
          'S Pin': data['S Node'],
        }),

        const SizedBox(height: 12),

        const Text(
          '2. Node Voltages',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        _kvBlock({'Vd': data['Vd'], 'Vg': data['Vg'], 'Vs': data['Vs']}),

        const SizedBox(height: 12),

        const Text(
          '3. Control and Overdrive Voltages',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),

        _latexBlock(
          isNmos
              ? r'V_{GS}=V_G-V_S,\quad V_{DS}=V_D-V_S'
              : r'V_{SG}=V_S-V_G,\quad V_{SD}=V_S-V_D',
        ),

        const SizedBox(height: 6),
        _valueBox('Control Voltage', data['Control Voltage']),
        _valueBox('Drain-Source Voltage', data['Drain-Source Voltage']),
        _valueBox('Threshold Voltage Vth', data['Vth']),
        _valueBox('Overdrive Voltage Vov', data['Vov']),

        const SizedBox(height: 12),

        const Text(
          '4. Operating Region Decision',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),

        _latexBlock(
          isNmos
              ? r'\begin{cases}'
                    r'V_{GS}<V_{th} & \text{Cutoff Region}\\'
                    r'V_{GS}\ge V_{th},\ |V_{DS}|<V_{OV} & \text{Linear Region}\\'
                    r'V_{GS}\ge V_{th},\ |V_{DS}|\ge V_{OV} & \text{Saturation Region}'
                    r'\end{cases}'
              : r'\begin{cases}'
                    r'V_{SG}<|V_{th}| & \text{Cutoff Region}\\'
                    r'V_{SG}\ge |V_{th}|,\ |V_{SD}|<V_{OV} & \text{Linear Region}\\'
                    r'V_{SG}\ge |V_{th}|,\ |V_{SD}|\ge V_{OV} & \text{Saturation Region}'
                    r'\end{cases}',
        ),

        const SizedBox(height: 6),
        _valueBox('Decision Process', data['State Decision']),

        const SizedBox(height: 8),
        _mosResultBadge(region: workRegion, state: switchState),

        const SizedBox(height: 12),

        const Text(
          '5. Current Model and Small-Signal Parameters',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),

        _latexBlock(
          _mosIdsFormulaToLatex(data['Ids Formula']?.toString() ?? ''),
        ),

        const SizedBox(height: 6),
        _valueBox('Ids Substitution', data['Ids Substitution']),
        _valueBox(
          'Small-Signal Transconductance gm',
          data['Small-Signal Transconductance gm'],
        ),
        _valueBox(
          'Small-Signal Output Resistance ro',
          data['Small-Signal Output Resistance ro'],
        ),

        const SizedBox(height: 16),

        const Text(
          '6. Equivalent Circuit Used for MNA',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        _mosEquivCircuitWidget(Map<String, dynamic>.from(data)),

        if (data['MNA Small-Signal Stamp'] != null) ...[
          const SizedBox(height: 16),
          const Text(
            '7. MNA Matrix Stamp',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F8E9),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFA5D6A7)),
            ),
            child: Text(
              data['MNA Small-Signal Stamp'].toString(),
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 11.5,
                height: 1.55,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _mosEquivCircuitWidget(Map<String, dynamic> data) {
    final String type = data['Device Type']?.toString() ?? 'NMOS';
    final bool isNmos = type == 'NMOS';
    final String state = data['Switch State']?.toString() ?? 'OFF';
    final bool ssStamp = data['Small-Signal Stamped']?.toString() == 'Yes';
    final String rUsed =
        data['Equivalent Resistance Rds_eq']?.toString() ?? '—';
    final String region = data['Operating Region']?.toString() ?? '';

    final double? vovNum = double.tryParse(data['Vov_num']?.toString() ?? '');
    final double? vdsNum = double.tryParse(data['Vds_num']?.toString() ?? '');

    // ── resolve mode ────────────────────────────────────────────────────────
    late final MosEquivMode mode;
    late final String description;
    late final Color borderColor;

    if (state == 'OFF') {
      mode = MosEquivMode.cutoff;
      description =
          r'\text{Cutoff: D–S open circuit }(\approx 1\,\text{T}\Omega\text{ in MNA})';
      borderColor = Colors.red.shade300;
    } else if (ssStamp) {
      mode = MosEquivMode.smallSignal;
      description = isNmos
          ? r'\text{AC small-signal: }g_m v_{gs}\text{ VCCS} \parallel r_o'
          : r'\text{AC small-signal: }g_m v_{sg}\text{ VCCS} \parallel r_o';
      borderColor = Colors.green.shade400;
    } else if (region == 'Linear Region') {
      final bool deepTriode =
          vovNum != null &&
          vdsNum != null &&
          vovNum > 1e-9 &&
          vdsNum < 0.4 * vovNum;
      mode = deepTriode ? MosEquivMode.deepTriode : MosEquivMode.triode;
      description = deepTriode
          ? (isNmos
                ? r'\text{Deep Triode }(V_{DS}\ll 2V_{OV}):\;R_{on}\approx\frac{1}{kV_{OV}}'
                : r'\text{Deep Triode }(V_{SD}\ll 2V_{OV}):\;R_{on}\approx\frac{1}{kV_{OV}}')
          : r'\text{Triode / Linear: gate-controlled resistor}\;R_{ds}=\frac{1}{g_{ds}}';
      borderColor = deepTriode
          ? Colors.deepOrange.shade300
          : Colors.orange.shade400;
    } else if (region == 'Saturation Region') {
      mode = MosEquivMode.saturation;
      description =
          r'\text{Saturation: gate-controlled current source}\;I_D=\frac{1}{2}kV_{OV}^2';
      borderColor = Colors.green.shade400;
    } else {
      // fallback: switch-model resistor (no region info available)
      mode = MosEquivMode.triode;
      description =
          r'\text{DC model: MOS approximated as D–S equivalent resistor}';
      borderColor = Colors.orange.shade300;
    }

    // ── value label shown inside the diagram ─────────────────────────────────
    final String valLabel = switch (mode) {
      MosEquivMode.triode || MosEquivMode.deepTriode => rUsed,
      _ => '',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _latexLine(description),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: borderColor, width: 1.4),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: CustomPaint(
              size: const Size(double.infinity, 130),
              painter: MosEquivPainter(
                isNmos: isNmos,
                mode: mode,
                valueLabel: valLabel,
              ),
            ),
          ),
        ),
        // formula footnote
        const SizedBox(height: 4),
        _mosEquivFormula(mode, isNmos),
      ],
    );
  }

  /// Formula caption beneath the equivalent circuit diagram — rendered as LaTeX.
  Widget _mosEquivFormula(MosEquivMode mode, bool isNmos) {
    final String latex = switch (mode) {
      MosEquivMode.cutoff =>
        isNmos
            ? r'V_{GS} < V_{th} \Rightarrow I_D = 0, \quad \text{D–S open}'
            : r'V_{SG} < V_{th} \Rightarrow I_D = 0, \quad \text{S–D open}',
      MosEquivMode.triode =>
        isNmos
            ? r'I_D = k\left(V_{OV}V_{DS}-\frac{1}{2}V_{DS}^2\right)(1+\lambda V_{DS}),'
                  r'\quad R_{ds}=\frac{1}{k(V_{OV}-V_{DS})}'
            : r'I_D = k\left(V_{OV}V_{SD}-\frac{1}{2}V_{SD}^2\right)(1+\lambda V_{SD}),'
                  r'\quad R_{ds}=\frac{1}{k(V_{OV}-V_{SD})}',
      MosEquivMode.deepTriode =>
        isNmos
            ? r'I_D \approx k\,V_{OV}V_{DS},\quad R_{on}\approx\frac{1}{k\,V_{OV}}'
                  r'\quad [V_{GS}\text{-controlled}]'
            : r'I_D \approx k\,V_{OV}V_{SD},\quad R_{on}\approx\frac{1}{k\,V_{OV}}'
                  r'\quad [V_{SG}\text{-controlled}]',
      MosEquivMode.saturation =>
        isNmos
            ? r'I_D = \frac{1}{2}k\,V_{OV}^2(1+\lambda V_{DS})'
                  r'\quad [V_{GS}\text{-controlled current source}]'
            : r'I_D = \frac{1}{2}k\,V_{OV}^2(1+\lambda V_{SD})'
                  r'\quad [V_{SG}\text{-controlled current source}]',
      MosEquivMode.smallSignal =>
        isNmos
            ? r'i_d = g_m v_{gs} + \frac{v_{ds}}{r_o}'
            : r'i_d = g_m v_{sg} + \frac{v_{sd}}{r_o}',
      MosEquivMode.smallSignalHF =>
        isNmos
            ? r'i_d = g_m v_{gs} + \frac{v_{ds}}{r_o}'
                  r'\;+\; C_{gd}(G\text{-}D),\;C_{gs}(G\text{-}S),'
                  r'\;C_{db}(D\text{-}B),\;C_{sb}(S\text{-}B)'
            : r'i_d = g_m v_{sg} + \frac{v_{sd}}{r_o}'
                  r'\;+\; C_{gd}(G\text{-}D),\;C_{gs}(G\text{-}S),'
                  r'\;C_{db}(D\text{-}B),\;C_{sb}(S\text{-}B)',
    };
    return _latexBlock(latex);
  }

  /// Compact summary for the first (DC operating-point estimate) pass.
  Widget _mosPass1Body(Map<String, dynamic> data) {
    Widget row(String k, String? v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              k,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.black54,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              v ?? '—',
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            ),
          ),
        ],
      ),
    );

    final region = data['Operating Region (estimate)']?.toString() ?? '';
    final Color regionColor = switch (region) {
      'Saturation Region' => const Color(0xFF2E7D32),
      'Linear Region' => const Color(0xFFE65100),
      _ => Colors.black54,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Purpose banner
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFF3F6FB),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFF90CAF9)),
          ),
          child: Text(
            data['Purpose']?.toString() ?? '',
            style: const TextStyle(fontSize: 12, height: 1.4),
          ),
        ),
        const SizedBox(height: 8),

        // Node & voltage table
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.grey.shade50,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Colors.black12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              row('Temporary Model', data['Temporary Model']?.toString()),
              const Divider(height: 10),
              row('D Node', data['D Node']?.toString()),
              row('G Node', data['G Node']?.toString()),
              row('S Node', data['S Node']?.toString()),
              const Divider(height: 10),
              row('Vd', data['Vd']?.toString()),
              row('Vg', data['Vg']?.toString()),
              row('Vs', data['Vs']?.toString()),
              row('VGS', data['VGS']?.toString()),
              row('VDS', data['VDS']?.toString()),
              if (region.isNotEmpty) ...[
                const Divider(height: 10),
                Row(
                  children: [
                    const Text(
                      'Region (estimate) ',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                    Text(
                      region,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: regionColor,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 6),

        // "Next" hint
        if (data['Next'] != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.arrow_forward,
                size: 14,
                color: Color(0xFF1565C0),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  data['Next'].toString(),
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF1565C0),
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            ],
          ),

        const SizedBox(height: 12),
        const Text(
          'Equivalent Circuit (Pass 1)',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
        ),
        const SizedBox(height: 6),
        _mosEquivCircuitWidget({
          'Device Type': data['Device Type'] ?? 'NMOS',
          'Switch State': data['Switch State'] ?? 'ON',
          'Small-Signal Stamped': 'No',
          'Equivalent Resistance Rds_eq': data['Equivalent Resistance Rds_eq'],
          'Operating Region': data['Operating Region (estimate)'],
          'Vov_num': data['Vov_num'],
          'Vds_num': data['Vds_num'],
        }),
      ],
    );
  }

  /// Body for the 'MOS High-Frequency Small-Signal Model' educational step.
  Widget _mosHfModelBody(Map<String, dynamic> data) {
    final bool isNmos = data['is_nmos'] == true;

    // raw doubles from step data
    final double gmVal = (data['gm_val'] as num?)?.toDouble() ?? 0.0;
    final double gdsVal = (data['gds_val'] as num?)?.toDouble() ?? 0.0;
    final double roVal =
        (data['ro_val'] as num?)?.toDouble() ?? double.infinity;
    final double omegaVal = (data['omega_val'] as num?)?.toDouble() ?? 0.0;
    final double cgsVal = (data['cgs_val'] as num?)?.toDouble() ?? 0.0;
    final double cgdVal = (data['cgd_val'] as num?)?.toDouble() ?? 0.0;
    final double cdbVal = (data['cdb_val'] as num?)?.toDouble() ?? 0.0;
    final double csbVal = (data['csb_val'] as num?)?.toDouble() ?? 0.0;
    final String ngLbl = data['ng_label']?.toString() ?? 'G';
    final String ndLbl = data['nd_label']?.toString() ?? 'D';
    final String nsLbl = data['ns_label']?.toString() ?? 'S';
    final String gndLbl = data['gnd_label']?.toString() ?? '0';

    Widget section(String title) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── diagram ──────────────────────────────────────────────────────
        section(
          '${isNmos ? 'NMOS' : 'PMOS'} High-Frequency Small-Signal Model',
        ),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF1565C0), width: 1.4),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: CustomPaint(
                  size: Size(max(680.0, constraints.maxWidth), 260),
                  painter: MosEquivPainter(
                    isNmos: isNmos,
                    mode: MosEquivMode.smallSignalHF,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Simplified high-frequency small-signal model used by the implemented AC solver. '
          'Body effect is neglected, and the bulk-related capacitances are referenced to AC ground.',
        ),
        const SizedBox(height: 6),
        _latexBlock(
          isNmos
              ? r'i_d = g_m v_{gs} + \frac{v_{ds}}{r_o}\quad(\text{core, D to S})'
              : r'i_{s\to d} = g_m v_{sg} + \frac{v_{sd}}{r_o}\quad(\text{core, S to D})',
        ),

        if (data['mos_state'] == 'OFF')
          const Text('Cutoff: conceptual model shown; the AC solver uses a large D–S resistance and does not stamp these parasitic capacitors.'),

        // ── small-signal parameters ───────────────────────────────────────
        section('Small-Signal Parameters (from DC bias)'),
        _latexBlock(r'g_m = ' + _engLatex(gmVal) + r'\,\mathrm{S}'),
        const SizedBox(height: 6),
        _latexBlock(r'g_{ds} = ' + _engLatex(gdsVal) + r'\,\mathrm{S}'),
        const SizedBox(height: 6),
        _latexBlock(
          roVal.isInfinite
              ? r'r_o = \infty\;\Omega'
              : r'r_o = ' + _engLatex(roVal) + r'\,\Omega',
        ),

        // ── parasitic capacitances ────────────────────────────────────────
        section('Parasitic Capacitances'),
        _latexBlock(_capLatex('gs', 'G', 'S', cgsVal, omegaVal)),
        const SizedBox(height: 6),
        _latexBlock(_capLatex('gd', 'G', 'D', cgdVal, omegaVal)),
        const SizedBox(height: 6),
        _latexBlock(_capLatex('db', 'D', r'\mathrm{AC\ ground}', cdbVal, omegaVal)),
        const SizedBox(height: 6),
        _latexBlock(_capLatex('sb', 'S', r'\mathrm{AC\ ground}', csbVal, omegaVal)),

        // ── model description (prose, plain text) ─────────────────────────
        section('Model Components'),
        if (data['lf_model_text'] != null)
          _plainBox(
            data['mos_state'] == 'OFF'
                ? 'Low-Frequency Core (conceptual)'
                : 'Low-Frequency Core (already stamped)',
            data['lf_model_text'].toString(),
          ),
        const SizedBox(height: 6),
        if (data['hf_additions_text'] != null)
          _plainBox(
            'High-Frequency Additions (Razavi Fig. 2.39)',
            data['hf_additions_text'].toString(),
          ),

        // ── MNA cap stamps ────────────────────────────────────────────────
        if (cgsVal > 0 || cgdVal > 0 || cdbVal > 0 || csbVal > 0) ...[
          section('MNA Capacitor Stamps  (Y = jωC stamped into A matrix)'),
          if (cgsVal > 0) ...[
            _latexBlock(
              _capMnaStampLatex('gs', ngLbl, nsLbl, cgsVal, omegaVal),
            ),
            const SizedBox(height: 6),
          ],
          if (cgdVal > 0) ...[
            _latexBlock(
              _capMnaStampLatex('gd', ngLbl, ndLbl, cgdVal, omegaVal),
            ),
            const SizedBox(height: 6),
          ],
          if (cdbVal > 0) ...[
            _latexBlock(
              _capMnaStampLatex('db', ndLbl, gndLbl, cdbVal, omegaVal),
            ),
            const SizedBox(height: 6),
          ],
          if (csbVal > 0) ...[
            _latexBlock(
              _capMnaStampLatex('sb', nsLbl, gndLbl, csbVal, omegaVal),
            ),
            const SizedBox(height: 6),
          ],
        ],
      ],
    );
  }

  Widget _mosResultBadge({required String region, required String state}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: _stepDecoration(),
      child: Row(
        children: [
          const Icon(Icons.info_outline, size: 18, color: Colors.black54),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Final Decision: $region, $state',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _mosIdsFormulaToLatex(String formula) {
    final f = formula.trim();

    if (f.contains('Cutoff Region')) {
      return r'I_D \approx 0';
    }

    if (f.contains('Linear Region')) {
      return r'I_D = k\left(V_{OV}V_{DS}-\frac{1}{2}V_{DS}^{2}\right)';
    }

    if (f.contains('Saturation Region')) {
      return r'I_D = \frac{1}{2}kV_{OV}^{2}';
    }

    return r'I_D';
  }

  String _engLatex(double x, {int frac = 3}) {
    if (x.abs() < 1e-15) return '0';

    final absX = x.abs();
    double v = x;
    String prefix = '';

    if (absX >= 1e9) {
      v = x / 1e9;
      prefix = r'\mathrm{G}';
    } else if (absX >= 1e6) {
      v = x / 1e6;
      prefix = r'\mathrm{M}';
    } else if (absX >= 1e3) {
      v = x / 1e3;
      prefix = r'\mathrm{k}';
    } else if (absX >= 1) {
      v = x;
      prefix = '';
    } else if (absX >= 1e-3) {
      v = x * 1e3;
      prefix = r'\mathrm{m}';
    } else if (absX >= 1e-6) {
      v = x * 1e6;
      prefix = r'\mu';
    } else if (absX >= 1e-9) {
      v = x * 1e9;
      prefix = r'\mathrm{n}';
    } else if (absX >= 1e-12) {
      v = x * 1e12;
      prefix = r'\mathrm{p}';
    } else if (absX >= 1e-15) {
      v = x * 1e15;
      prefix = r'\mathrm{f}';
    } else {
      return x.toDisplayScientific();
    }

    final s = v.toDisplay();
    return '$s$prefix';
  }

  String _phasorEngLatex(Complex? z, {String unit = '', int frac = 3}) {
    if (z == null) return '?';

    final mag = z.magnitude();
    final unitText = unit.isEmpty ? '' : r'\,' + unit;

    if (mag.abs() < 1e-15) {
      return '0$unitText';
    }

    final angleDeg = atan2(z.imag, z.real) * 180 / pi;

    return '${_engLatex(mag, frac: frac)}'
        r'\angle '
        '${angleDeg.toDisplay()}'
        r'^\circ'
        '$unitText';
  }

  String _complexPolarEngLatex(Complex z, {int frac = 3}) {
    final mag = z.magnitude();
    final angleDeg = atan2(z.imag, z.real) * 180 / pi;

    return '${_engLatex(mag, frac: frac)}'
        r'\angle '
        '${angleDeg.toDisplay()}'
        r'^\circ';
  }

  String? _extractElementName(String term) {
    term = term.replaceAll('-', '').trim();

    if (term.startsWith('G_') || term.startsWith('Y_')) {
      return term.substring(2);
    }

    // 1/name  or  1/(jω·name)
    final slashM = RegExp(
      r'^1/(?:\(j\S·)?([A-Za-z][A-Za-z0-9_]*)',
    ).firstMatch(term);
    if (slashM != null) return slashM.group(1);

    // jω·name
    final jwM = RegExp(r'^j\S·([A-Za-z][A-Za-z0-9_]*)').firstMatch(term);
    if (jwM != null) return jwM.group(1);

    return null;
  }

  Widget _sectionCard({required String title, required List<Widget> children}) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: _sectionDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _valueBox(String label, dynamic value) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: _stepDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label: ',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(height: 4),
          _latexLine(_valueToLatex(value)),
        ],
      ),
    );
  }

  Widget _matrixFillRow({
    required int rowIndex,
    required int colIndex,
    required String colName,
    required List<String> terms,
    Complex? value,
  }) {
    final latexTerms = _matrixTermsToLatex(terms);
    final unknownLatex = _latexUnknown(_prettyUnknownName(colName));

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: _stepDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _latexLine(
            r'A_{' +
                rowIndex.toString() +
                ',' +
                colIndex.toString() +
                r'} \mathrel{+}= ' +
                latexTerms +
                r'\quad \rightarrow\quad ' +
                unknownLatex,
          ),

          if (value != null) ...[
            const SizedBox(height: 6),
            _latexLine('A_{$rowIndex,$colIndex}=${_complexKclToLatex(value)}'),
          ],

          const SizedBox(height: 8),

          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: terms.map((term) {
              final bool isSelected = controller.selectedMatrixTerm == term;

              return InkWell(
                onTap: () {
                  final name = _extractElementName(term);
                  if (name != null) {
                    controller.highlightElementByName(name, term: term);
                  }
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? Colors.blue.withOpacity(0.18)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isSelected ? Colors.blue : const Color(0xFFE2E8F0),
                      width: isSelected ? 1.4 : 1.0,
                    ),
                  ),
                  child: _latexLine(_matrixTermToLatex(term)),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _resultRow({
    required String label,
    required String latex,
    String? note,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: _stepDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: Colors.black87,
            ),
          ),
          if (note != null) ...[
            const SizedBox(height: 2),
            Text(
              note,
              style: const TextStyle(fontSize: 11, color: Colors.black54),
            ),
          ],
          const SizedBox(height: 6),
          _latexLine(latex),
        ],
      ),
    );
  }

  // ── NMOS CS Amplifier Summary ─────────────────────────────────────────────

  String _fmtSI(double v) {
    if (v.isNaN || v.isInfinite) return '—';
    final a = v.abs();
    if (a == 0) return '0';
    if (a >= 1e9) return '${(v / 1e9).toDisplay()} G';
    if (a >= 1e6) return '${(v / 1e6).toDisplay()} M';
    if (a >= 1e3) return '${(v / 1e3).toDisplay()} k';
    if (a >= 1) return v.toDisplay();
    if (a >= 1e-3) return '${(v * 1e3).toDisplay()} m';
    if (a >= 1e-6) return '${(v * 1e6).toDisplay()} μ';
    if (a >= 1e-9) return '${(v * 1e9).toDisplay()} n';
    return v.toDisplayScientific();
  }

  Widget _summaryRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: Colors.black54),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: valueColor ?? Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _summarySection(String heading, List<Widget> rows) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 4),
          child: Text(
            heading,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Colors.blueGrey,
              letterSpacing: 0.6,
            ),
          ),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.grey.shade50,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: rows,
          ),
        ),
      ],
    );
  }

  Widget _buildNmosCsSummaryBody(Map<String, dynamic> d) {
    double g(String k, [double fb = 0]) =>
        (d[k] is num) ? (d[k] as num).toDouble() : fb;

    final vdd = g('VDD', 10);
    final vin = g('VIN', 2);
    final vd = g('VD', 5);
    final vgs = g('VGS');
    final vds = g('VDS');
    final vov = g('VOV');
    final vth = g('Vth', 1);
    final gm = g('gm');
    final ro = g('ro', 1e12);
    final rd = g('RD', 1e4);
    final avApprox = g('Av_approx');
    final region = (d['region'] ?? 'Unknown').toString();

    final Color regionColor = switch (region) {
      'Saturation' => Colors.green.shade700,
      'Linear' => Colors.orange.shade700,
      _ => Colors.red.shade700,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Region banner ──────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: regionColor.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: regionColor.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Icon(
                region == 'Saturation'
                    ? Icons.check_circle_outline
                    : Icons.warning_amber_outlined,
                color: regionColor,
                size: 18,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Operating Region: $region',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: regionColor,
                  ),
                ),
              ),
            ],
          ),
        ),

        // ── DC Bias ────────────────────────────────────────────────────
        _summarySection('DC BIAS', [
          _summaryRow('VDD', '${_fmtSI(vdd)} V'),
          _summaryRow('VIN (= VG)', '${_fmtSI(vin)} V'),
          _summaryRow('VD (OUT)', '${_fmtSI(vd)} V'),
          _summaryRow('VS', '0 V'),
        ]),

        // ── MOS Parameters ────────────────────────────────────────────
        _summarySection('MOS PARAMETERS', [
          _summaryRow('Vth', '${_fmtSI(vth)} V'),
          _summaryRow('VGS', '${_fmtSI(vgs)} V'),
          _summaryRow('VOV = VGS − Vth', '${_fmtSI(vov)} V'),
          _summaryRow('VDS', '${_fmtSI(vds)} V'),
        ]),

        // ── Small-Signal ──────────────────────────────────────────────
        _summarySection('SMALL-SIGNAL PARAMETERS', [
          _summaryRow(
            'gm',
            gm > 0 ? '${_fmtSI(gm)}S' : '— (recalculate first)',
            valueColor: gm > 0 ? Colors.blue.shade700 : Colors.grey,
          ),
          _summaryRow('ro', ro < 1e11 ? '${_fmtSI(ro)}Ω' : '∞  (λ ≈ 0)'),
          _summaryRow('RD', '${_fmtSI(rd)}Ω'),
        ]),

        // ── Gain ──────────────────────────────────────────────────────
        _summarySection('AC GAIN', [
          _summaryRow('Formula', 'Av ≈ −gm × (RD ∥ ro)'),
          _summaryRow(
            'Av',
            avApprox.isNaN || avApprox == 0
                ? '— (recalculate first)'
                : '${avApprox.toDisplay()} V/V',
            valueColor: avApprox.isNaN || avApprox == 0
                ? Colors.grey
                : Colors.deepOrange.shade700,
          ),
        ]),
      ],
    );
  }

  Widget _kvBlock(Map<String, dynamic> kv) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: kv.entries.map((e) {
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${e.key}',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 4),
              _latexLine(_valueToLatex(e.value)),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _equationBlock(dynamic e) {
    if (e is String) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: _latexBlock(_kclToLatex(e)),
      );
    }

    if (e is Map) {
      final node = e['node'];
      final kcl = e['kcl'];
      final linear = e['linear'];

      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (node != null) ...[
                Text(
                  'Node ${_prettyNodeName(node)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
              ],

              if (kcl != null) ...[
                const Text(
                  'KCL Equation: ',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                _latexBlock(_kclToLatex(kcl.toString())),
                const SizedBox(height: 6),
              ],

              if (linear != null) ...[
                const SizedBox(height: 8),
                const Text(
                  'Linearized Result: ',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                _latexBlock(_kclToLatex(linear.toString())),
                const SizedBox(height: 6),
              ],
            ],
          ),
        ),
      );
    }

    return _latexLine(_valueToLatex(e.toString()));
  }

  Widget _elementLine(dynamic e) {
    if (e is! Map) return _latexLine(_valueToLatex(e.toString()));

    final m = Map<String, dynamic>.from(e);
    final name = (m['name'] ?? '').toString();
    final type = (m['type'] ?? '').toString();

    String nodeLatex(String x) {
      if (x.trim().isEmpty) return r'\mathrm{?}';
      if (x == 'gnd') return r'\mathrm{GND}';
      return r'\mathrm{' + x.replaceAll('_', r'\_') + r'}';
    }

    String nameLatex(String x) {
      if (x.trim().isEmpty) return r'\mathrm{?}';
      return r'\mathrm{' + x.replaceAll('_', r'\_') + r'}';
    }

    // ===== VCCS =====
    if (type == 'VCCS') {
      final outP = (m['out+'] ?? '').toString();
      final outN = (m['out-'] ?? '').toString();
      final ctrlP = (m['ctrl+'] ?? '').toString();
      final ctrlN = (m['ctrl-'] ?? '').toString();
      final gm = (m['gm'] ?? '').toString();

      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: _latexLine(
          nameLatex(name) +
              r'\;(\mathrm{VCCS}):\quad ' +
              r'I_{out}=' +
              _valueToLatex(gm) +
              r'\left(V_{' +
              ctrlP.replaceAll('_', r'\_') +
              r'}-V_{' +
              ctrlN.replaceAll('_', r'\_') +
              r'}\right),\quad ' +
              nodeLatex(outP) +
              r'\rightarrow' +
              nodeLatex(outN),
        ),
      );
    }

    // ===== VCVS =====
    if (type == 'VCVS') {
      final outP = (m['out+'] ?? '').toString();
      final outN = (m['out-'] ?? '').toString();
      final ctrlP = (m['ctrl+'] ?? '').toString();
      final ctrlN = (m['ctrl-'] ?? '').toString();
      final mu = (m['mu'] ?? m['gain'] ?? m['value'] ?? '').toString();

      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: _latexLine(
          nameLatex(name) +
              r'\;(\mathrm{VCVS}):\quad ' +
              r'V_{\mathrm{' +
              outP.replaceAll('_', r'\_') +
              r'}-\mathrm{' +
              outN.replaceAll('_', r'\_') +
              r'}}=' +
              _valueToLatex(mu) +
              r'\left(V_{' +
              ctrlP.replaceAll('_', r'\_') +
              r'}-V_{' +
              ctrlN.replaceAll('_', r'\_') +
              r'}\right),\quad ' +
              nodeLatex(outP) +
              r'\rightarrow' +
              nodeLatex(outN),
        ),
      );
    }

    // ===== OPAMP =====
    if (type == 'OPAMP') {
      final np = (m['np'] ?? '').toString();
      final nn = (m['nn'] ?? '').toString();
      final no = (m['no'] ?? '').toString();
      final gain = (m['gain'] ?? '').toString();

      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: _latexLine(
          nameLatex(name) +
              r'\;(\mathrm{OPAMP}):\quad ' +
              r'V_{out}=A\left(V_+-V_-\right),\quad A=' +
              _valueToLatex(gain) +
              r',\quad V_+=' +
              nodeLatex(np) +
              r',\quad V_-=' +
              nodeLatex(nn) +
              r',\quad V_{out}=' +
              nodeLatex(no),
        ),
      );
    }

    final n1 = (m['n1'] ?? m['nodeA'] ?? '').toString();
    final n2 = (m['n2'] ?? m['nodeB'] ?? '').toString();
    final value = (m['value'] ?? '').toString();

    String formula;

    if (type == 'R') {
      formula =
          nameLatex(name) +
          r':\quad R=' +
          _valueToLatex(value) +
          r'\Omega,\quad ' +
          nodeLatex(n1) +
          r'\leftrightarrow ' +
          nodeLatex(n2);
    } else if (type == 'L') {
      formula =
          nameLatex(name) +
          r':\quad L=' +
          _valueToLatex(value) +
          r'\mathrm{H},\quad Z_L=j\omega L,\quad ' +
          nodeLatex(n1) +
          r'\leftrightarrow ' +
          nodeLatex(n2);
    } else if (type == 'C') {
      formula =
          nameLatex(name) +
          r':\quad C=' +
          _valueToLatex(value) +
          r'\mathrm{F},\quad Z_C=\frac{1}{j\omega C},\quad ' +
          nodeLatex(n1) +
          r'\leftrightarrow ' +
          nodeLatex(n2);
    } else if (type == 'VSRC') {
      formula =
          nameLatex(name) +
          r':\quad V_s=' +
          _valueToLatex(value) +
          r'\mathrm{V},\quad ' +
          nodeLatex(n1) +
          r'\rightarrow ' +
          nodeLatex(n2);
    } else if (type == 'ISRC') {
      formula =
          nameLatex(name) +
          r':\quad I_s=' +
          _valueToLatex(value) +
          r'\mathrm{A},\quad ' +
          nodeLatex(n1) +
          r'\rightarrow ' +
          nodeLatex(n2);
    } else {
      formula =
          nameLatex(name) +
          r'\;(\mathrm{' +
          type.replaceAll('_', r'\_') +
          r'}):\quad ' +
          nodeLatex(n1) +
          r'\leftrightarrow ' +
          nodeLatex(n2) +
          r',\quad value=' +
          _valueToLatex(value);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: _latexLine(formula),
    );
  }

  String _latexUnknownColumnVector(List unknowns) {
    if (unknowns.isEmpty) {
      return r'\begin{bmatrix}\end{bmatrix}';
    }

    final rows = unknowns.map(_latexUnknown).join(r' \\ ');

    return r'\begin{bmatrix}' + rows + r'\end{bmatrix}';
  }

  String _latexUnknown(dynamic x) {
    if (x == null) return '';

    final s = x.toString();

    if (s.startsWith('I(') && s.endsWith(')')) {
      final inner = s.substring(2, s.length - 1).replaceAll('_', r'\_');
      return r'I_{\mathrm{' + inner + r'}}';
    }

    if (s.startsWith('Iwire(') && s.endsWith(')')) {
      final inner = s.substring(6, s.length - 1).replaceAll('_', r'\_');
      return r'I_{\mathrm{wire},' + inner + r'}';
    }

    final safe = s.replaceAll('_', r'\_');
    return r'V_{\mathrm{' + safe + r'}}';
  }

  String _opAmpFormulaToLatex(String formula) {
    final f = formula.trim();

    if (f == 'Av = 1') {
      return r'A_v = 1,\quad V_{out}=V_{in}';
    }

    if (f == 'Av = 1 + Rf / Rg') {
      return r'A_v = 1 + \frac{R_f}{R_g},\quad V_{out}=\left(1+\frac{R_f}{R_g}\right)V_{in}';
    }

    if (f == 'Av = -Rf / Rin') {
      return r'A_v = -\frac{R_f}{R_{in}},\quad V_{out}=-\frac{R_f}{R_{in}}V_{in}';
    }

    if (f.contains('Av ≈ 1')) {
      return r'A_v \approx 1,\quad V_{out}\approx V_{in}';
    }

    if (f == 'Vout = -Rf × (V1/R1 + V2/R2 + ...)') {
      return r'V_{out}=-R_f\!\left(\frac{V_1}{R_1}+\frac{V_2}{R_2}+\cdots\right)';
    }

    if (f.startsWith('Vout = (R3/(R2+R3))')) {
      return r'V_{out}=\frac{R_3}{R_2+R_3}\!\left(1+\frac{R_f}{R_1}\right)V_2-\frac{R_f}{R_1}\,V_1';
    }

    return r'\mathrm{' + f.replaceAll('_', r'\_') + r'}';
  }

  String _opAmpSubstitutionToLatex(String text) {
    final s = text.trim();

    final invMatch = RegExp(
      r'Rf=.*?=([0-9.]+)\s*Ω,\s*Rin=.*?=([0-9.]+)\s*Ω,\s*Av\s*=\s*-([0-9.]+)\s*/\s*([0-9.]+)\s*=\s*([-0-9.]+)',
    ).firstMatch(s);

    if (invMatch != null) {
      final rf = invMatch.group(1)!;
      final rin = invMatch.group(2)!;
      final av = invMatch.group(5)!;

      return r'A_v=-\frac{R_f}{R_{in}}=-\frac{' + rf + r'}{' + rin + r'}=' + av;
    }

    final nonInvMatch = RegExp(
      r'Rf=.*?=([0-9.]+)\s*Ω,\s*Rg=.*?=([0-9.]+)\s*Ω,\s*Av\s*=\s*1\s*\+\s*([0-9.]+)\s*/\s*([0-9.]+)\s*=\s*([-0-9.]+)',
    ).firstMatch(s);

    if (nonInvMatch != null) {
      final rf = nonInvMatch.group(1)!;
      final rg = nonInvMatch.group(2)!;
      final av = nonInvMatch.group(5)!;

      return r'A_v=1+\frac{R_f}{R_g}=1+\frac{' + rf + r'}{' + rg + r'}=' + av;
    }

    if (s.contains('theoretical gain fixed at 1')) {
      return r'A_v=1';
    }

    // Inverting Summer: 'Rf=10000 Ω; Vout = −Rf × [(v V / r Ω) + ...] = result V'
    final summerRfMatch = RegExp(r'^Rf=([0-9.]+)\s*Ω;').firstMatch(s);
    if (summerRfMatch != null && s.contains('× [') && s.contains('] =')) {
      final rf = summerRfMatch.group(1)!;
      final bracketMatch = RegExp(
        r'\[(.*?)\]\s*=\s*([-0-9.]+)\s*V',
      ).firstMatch(s);
      if (bracketMatch != null) {
        final termsStr = bracketMatch.group(1)!;
        final result = bracketMatch.group(2)!;
        final termRegex = RegExp(r'\(([0-9.]+)\s*V\s*/\s*([0-9.]+)\s*Ω\)');
        final termLatex = termRegex
            .allMatches(termsStr)
            .map((m) => r'\frac{' + m.group(1)! + r'}{' + m.group(2)! + r'}')
            .join('+');
        if (termLatex.isNotEmpty) {
          return r'V_{out}=-' +
              rf +
              r'\!\left(' +
              termLatex +
              r'\right)=' +
              result +
              r'\,\mathrm{V}';
        }
      }
    }

    // Difference Amplifier: '...V1=v1 V, V2=v2 V; Vout = vout V'
    // also extract the four resistor values in order: r1, rf, r2, r3
    final diffVMatch = RegExp(
      r'V1=([-0-9.]+)\s*V,\s*V2=([-0-9.]+)\s*V;\s*Vout\s*=\s*([-0-9.]+)\s*V',
    ).firstMatch(s);
    if (diffVMatch != null) {
      final v1 = diffVMatch.group(1)!;
      final v2 = diffVMatch.group(2)!;
      final vout = diffVMatch.group(3)!;

      // Extract the four resistor values appearing before the first ';'
      final resistorBlock = s.split(';').first;
      final rVals = RegExp(
        r'=([0-9.]+)\s*Ω',
      ).allMatches(resistorBlock).map((m) => m.group(1)!).toList();

      if (rVals.length >= 4) {
        final r1 = rVals[0]; // R1 (V1 ↔ V-)
        final rf = rVals[1]; // Rf (Vout ↔ V-)
        final r2 = rVals[2]; // R2 (V2 ↔ V+)
        final r3 = rVals[3]; // R3 (V+ ↔ GND)
        return r'V_{out}=\frac{' +
            r3 +
            r'}{' +
            r2 +
            r'+' +
            r3 +
            r'}\!\left(1+\frac{' +
            rf +
            r'}{' +
            r1 +
            r'}\right)' +
            v2 +
            r'-\frac{' +
            rf +
            r'}{' +
            r1 +
            r'}' +
            v1 +
            r'=' +
            vout +
            r'\,\mathrm{V}';
      }

      // Fallback: just show V1, V2, Vout
      return r'V_1=' +
          v1 +
          r'\,\mathrm{V},\;V_2=' +
          v2 +
          r'\,\mathrm{V}\;\Rightarrow\;V_{out}=' +
          vout +
          r'\,\mathrm{V}';
    }

    return '';
  }

  String _basicFormulaToLatex(String key) {
    switch (key) {
      case 'series_impedance':
        return r'Z_{\mathrm{eq}} = Z_1 + Z_2 + \cdots + Z_n';

      case 'parallel_impedance':
        return r'\frac{1}{Z_{\mathrm{eq}}}=\frac{1}{Z_1}+\frac{1}{Z_2}+\cdots+\frac{1}{Z_n}';

      case 'rlc_impedance':
        return r'Z_R=R,\quad Z_L=j\omega L,\quad Z_C=\frac{1}{j\omega C}';

      default:
        return r'';
    }
  }

  Widget _latexBlock(String latex, {double minWidth = 700}) {
    // Matrix entries already use significant figures, not fixed decimals.
    if (!latex.contains(r'\begin{bmatrix}')) {
      latex = formatDisplayText(latex, latex: true, scientificOnly: true);
    }
    final scrollController = ScrollController();

    return Builder(
      builder: (context) {
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(
            dragDevices: {
              PointerDeviceKind.touch,
              PointerDeviceKind.mouse,
              PointerDeviceKind.trackpad,
              PointerDeviceKind.stylus,
            },
          ),
          child: Scrollbar(
            controller: scrollController,
            thumbVisibility: true,
            interactive: true,
            child: SingleChildScrollView(
              controller: scrollController,
              scrollDirection: Axis.horizontal,
              physics: const ClampingScrollPhysics(),
              child: Container(
                constraints: BoxConstraints(minWidth: minWidth),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Math.tex(
                  latex,
                  textStyle: const TextStyle(fontSize: 15),
                  mathStyle: MathStyle.display,
                  onErrorFallback: (FlutterMathException e) {
                    return SelectableText(
                      latex,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _latexLine(String latex) {
    if (latex.trim().isEmpty) return const SizedBox.shrink();
    latex = formatDisplayText(latex, latex: true, scientificOnly: true);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Math.tex(
        latex,
        textStyle: const TextStyle(fontSize: 15),
        mathStyle: MathStyle.text,
        onErrorFallback: (FlutterMathException e) {
          return SelectableText(
            latex,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          );
        },
      ),
    );
  }

  String _latexMatrix(dynamic A) {
    if (A is! List) return _latexScalar(A);

    final rows = A
        .map((row) {
          final r = row is List ? row : [row];
          return r.map(_latexScalar).join(' & ');
        })
        .join(r' \\ ');

    return r'\begin{bmatrix}' + rows + r'\end{bmatrix}';
  }

  String _latexColumnVector(dynamic v) {
    if (v is! List) return _latexScalar(v);

    final rows = v.map(_latexScalar).join(r' \\ ');

    return r'\begin{bmatrix}' + rows + r'\end{bmatrix}';
  }

  String _latexScalar(dynamic x) {
    if (x == null) return '0';
    if (x is Complex) {
      return formatDisplayComplex(x.real, x.imag, matrix: true, latex: true);
    }
    if (x is num) return formatMatrixNumber(x);
    final number = double.tryParse(x.toString());
    if (number != null) return formatMatrixNumber(number);

    var s = x.toString();

    if (s == 'Infinity' || s == '∞') return r'\infty';
    if (s == '-Infinity' || s == '-∞') return r'-\infty';
    if (s == 'NaN') return r'\mathrm{NaN}';

    s = s.replaceAll('j', r'\mathrm{j}');
    s = s.replaceAll('_', r'\_');

    if (s.startsWith('I(') && s.endsWith(')')) {
      final inner = s.substring(2, s.length - 1).replaceAll('_', r'\_');
      return r'I_{\mathrm{' + inner + r'}}';
    }

    if (s.startsWith('Iwire(') && s.endsWith(')')) {
      final inner = s.substring(6, s.length - 1).replaceAll('_', r'\_');
      return r'I_{\mathrm{wire},' + inner + r'}';
    }

    return s;
  }

  String _valueToLatex(dynamic v) {
    if (v == null) return r'\mathrm{null}';

    final s = formatDisplayText(v.toString().trim(), latex: true);

    if (s.isEmpty) return '';

    var out = s;
    // ── Text aliases MUST come before LaTeX symbol expansions ──────────────
    // (e.g. 'ro' → 'r_o' must happen before '≈' → '\approx', otherwise
    //  '\approx' gets corrupted to '\appr_ox' because 'ro' appears inside it)
    out = out.replaceAll('gds', r'g_{ds}');
    out = out.replaceAll('Cgs', r'C_{gs}');
    out = out.replaceAll('Cgd', r'C_{gd}');
    out = out.replaceAll('Cdb', r'C_{db}');
    out = out.replaceAll('Csb', r'C_{sb}');
    out = out.replaceAll('gm', r'g_m');
    out = out.replaceAll('ro', r'r_o');
    out = out.replaceAll('Vout', r'V_{out}');
    out = out.replaceAll('Vin', r'V_{in}');
    out = out.replaceAll('Vth', r'V_{th}');
    out = out.replaceAll('Vov', r'V_{OV}');
    out = out.replaceAll('Vgs', r'V_{GS}');
    out = out.replaceAll('Vds', r'V_{DS}');
    out = out.replaceAll('Vsg', r'V_{SG}');
    out = out.replaceAll('Vsd', r'V_{SD}');
    out = out.replaceAll('Rf', r'R_f');
    out = out.replaceAll('Rg', r'R_g');
    out = out.replaceAll('Rin', r'R_{in}');
    out = out.replaceAll('Av', r'A_v');
    // ── LaTeX symbol expansions ─────────────────────────────────────────────
    out = out.replaceAll('Ω', r'\Omega');
    out = out.replaceAll('≈', r'\approx');
    out = out.replaceAll('×', r'\times');
    out = out.replaceAll('∞', r'\infty');
    out = out.replaceAll('j', r'\mathrm{j}');

    out = out.replaceAllMapped(RegExp(r'\b(n\d+)\b'), (m) {
      return r'\mathrm{' + m.group(1)! + r'}';
    });

    out = out.replaceAllMapped(RegExp(r'\b(VIN|VOUT|OUT|GND|VDD)\b'), (m) {
      return r'\mathrm{' + m.group(1)! + r'}';
    });

    return out;
  }

  /// LaTeX line for one parasitic cap: value + admittance at ω.
  String _capLatex(String sub, String n1, String n2, double cap, double omega) {
    if (cap <= 0) {
      return r'C_{' +
          sub +
          r'}\;(' +
          n1 +
          r'\text{-}' +
          n2 +
          r') = \text{not set (omitted)}';
    }
    final y = omega * cap;
    return r'C_{' +
        sub +
        r'}\;(' +
        n1 +
        r'\text{-}' +
        n2 +
        r') = ' +
        _engLatex(cap) +
        r'\,\mathrm{F}' +
        r'\;\Rightarrow\; Y = j\omega C_{' +
        sub +
        r'} = j\cdot' +
        _engLatex(y) +
        r'\,\mathrm{S}';
  }

  /// LaTeX line for the MNA admittance stamp of one parasitic cap.
  String _capMnaStampLatex(
    String sub,
    String na,
    String nb,
    double cap,
    double omega,
  ) {
    final y = omega * cap;
    return r'C_{' +
        sub +
        r'} = ' +
        _engLatex(cap) +
        r'\,\mathrm{F}' +
        r'\;\bigl(' +
        na +
        r'\text{-}' +
        nb +
        r'\bigr)' +
        r':\quad Y = j\omega C_{' +
        sub +
        r'} = j\cdot' +
        _engLatex(y) +
        r'\,\mathrm{S}' +
        r'\quad\Rightarrow\quad' +
        r'A_{' +
        na +
        r',' +
        na +
        r'}\mathrel{+}=jY,\;' +
        r'A_{' +
        nb +
        r',' +
        nb +
        r'}\mathrel{+}=jY,\;' +
        r'A_{' +
        na +
        r',' +
        nb +
        r'}\mathrel{-}=jY,\;' +
        r'A_{' +
        nb +
        r',' +
        na +
        r'}\mathrel{-}=jY';
  }

  /// Plain-text box (no LaTeX) — for prose descriptions with bullet points / newlines.
  Widget _plainBox(String label, String text) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: _stepDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(height: 4),
          SelectableText(
            text,
            style: const TextStyle(fontSize: 13, height: 1.5),
          ),
        ],
      ),
    );
  }

  String _measureLabelToLatex(String label) {
    final s = label.trim();

    // V(n0) -> V_{\mathrm{n0}}
    final vMatch = RegExp(r'^V\((.+)\)$').firstMatch(s);
    if (vMatch != null) {
      final node = vMatch.group(1)!.replaceAll('_', r'\_');
      return r'V_{\mathrm{' + node + r'}}';
    }

    // I(R1) -> I_{\mathrm{R1}}
    final iMatch = RegExp(r'^I\((.+)\)$').firstMatch(s);
    if (iMatch != null) {
      final branch = iMatch.group(1)!.replaceAll('_', r'\_');
      return r'I_{\mathrm{' + branch + r'}}';
    }

    return r'\mathrm{' + s.replaceAll('_', r'\_') + r'}';
  }

  String _matrixTermToLatex(String term) {
    var s = term.trim();

    s = s.replaceAll('*', r'\cdot ');

    String componentLatex(String x) {
      final m = RegExp(r'^([RCL])([0-9]+)$').firstMatch(x);
      if (m != null) {
        return '${m.group(1)}_{${m.group(2)}}';
      }
      return r'\mathrm{' + x.replaceAll('_', r'\_') + r'}';
    }

    // -1/R1 -> -\frac{1}{R_1}
    // +1/R1 -> +\frac{1}{R_1}
    // 1/R1  -> \frac{1}{R_1}
    s = s.replaceAllMapped(
      RegExp(r'(?<![A-Za-z0-9_])([+-]?)\s*1\s*/\s*([RCL][0-9]+)\b'),
      (m) {
        final sign = m.group(1) ?? '';
        final comp = componentLatex(m.group(2)!);
        return sign + r'\frac{1}{' + comp + r'}';
      },
    );

    // -1/500 -> -\frac{1}{500}
    // 1/500  -> \frac{1}{500}
    s = s.replaceAllMapped(
      RegExp(r'(?<![A-Za-z0-9_])([+-]?)\s*([0-9.]+)\s*/\s*([0-9.]+)'),
      (m) {
        final sign = m.group(1) ?? '';
        return sign + r'\frac{' + m.group(2)! + r'}{' + m.group(3)! + r'}';
      },
    );

    // -Y_R1 / Y_R1
    s = s.replaceAllMapped(
      RegExp(r'(?<![A-Za-z0-9_])([+-]?)Y_([A-Za-z0-9_]+)'),
      (m) {
        final sign = m.group(1) ?? '';
        final name = m.group(2)!.replaceAll('_', r'\_');
        return sign + r'Y_{\mathrm{' + name + r'}}';
      },
    );

    // -G_G1 / G_G1
    s = s.replaceAllMapped(
      RegExp(r'(?<![A-Za-z0-9_])([+-]?)G_([A-Za-z0-9_]+)'),
      (m) {
        final sign = m.group(1) ?? '';
        final name = m.group(2)!.replaceAll('_', r'\_');
        return sign + r'G_{\mathrm{' + name + r'}}';
      },
    );

    return s;
  }

  String _matrixTermsToLatex(List<String> terms) {
    if (terms.isEmpty) return '0';

    var out = '';
    for (final raw in terms) {
      final t = _matrixTermToLatex(raw);
      if (out.isEmpty) {
        out = t;
      } else {
        if (t.trim().startsWith('-')) {
          out += t;
        } else {
          out += '+' + t;
        }
      }
    }
    return out;
  }

  String _definitionToLatex(String expr) {
    var s = expr.trim();

    s = s.replaceAll('*', r'\cdot ');
    s = s.replaceAll('==', '=');

    String componentLatex(String x) {
      final m = RegExp(r'^([RCL])([0-9]+)$').firstMatch(x);
      if (m != null) {
        return '${m.group(1)}_{${m.group(2)}}';
      }
      return r'\mathrm{' + x.replaceAll('_', r'\_') + r'}';
    }

    // Y_R1 -> Y_{\mathrm{R1}}
    s = s.replaceAllMapped(RegExp(r'\bY_([A-Za-z0-9_]+)\b'), (m) {
      final name = m.group(1)!.replaceAll('_', r'\_');
      return r'Y_{\mathrm{' + name + r'}}';
    });

    // G_G1 -> G_{\mathrm{G1}}
    s = s.replaceAllMapped(RegExp(r'\bG_([A-Za-z0-9_]+)\b'), (m) {
      final name = m.group(1)!.replaceAll('_', r'\_');
      return r'G_{\mathrm{' + name + r'}}';
    });

    // 1/R1 -> \frac{1}{R_1}
    s = s.replaceAllMapped(
      RegExp(r'(?<![A-Za-z0-9_])1\s*/\s*([RCL][0-9]+)\b'),
      (m) {
        return r'\frac{1}{' + componentLatex(m.group(1)!) + r'}';
      },
    );

    // 1/500 -> \frac{1}{500}
    s = s.replaceAllMapped(
      RegExp(r'(?<![A-Za-z0-9_])([0-9.]+)\s*/\s*([0-9.]+)'),
      (m) {
        return r'\frac{' + m.group(1)! + r'}{' + m.group(2)! + r'}';
      },
    );

    // jωC 相关
    s = s.replaceAll('jω', r'j\omega');
    s = s.replaceAll('jw', r'j\omega');
    s = s.replaceAll('omega', r'\omega');

    s = s.replaceAll('Ω', r'\Omega');
    s = s.replaceAll('S', r'\mathrm{S}');

    return s;
  }

  String _kclToLatex(String expr) {
    var s = expr.trim();

    s = s.replaceAll('*', r'\cdot ');
    s = s.replaceAll('==', '=');

    // (numerator)/(denominator) or (numerator)/token → \frac{num}{den}
    // Applied before V/I substitution so inner parens are still plain ASCII.
    s = s.replaceAllMapped(
      RegExp(r'\(([^()]*(?:\([^()]*\)[^()]*)*)\)/(?:\(([^()]*)\)|([^\s+=]+))'),
      (m) {
        final num = m.group(1)!;
        final den = m.group(2) ?? m.group(3) ?? '';
        return '\\frac{$num}{$den}';
      },
    );

    // V(n0) -> V_{\mathrm{n0}}
    s = s.replaceAllMapped(RegExp(r'V\(([^)]+)\)'), (m) {
      final node = m.group(1)!.replaceAll('_', r'\_');
      return r'V_{\mathrm{' + node + r'}}';
    });

    // I(VMAIN) -> I_{\mathrm{VMAIN}}
    s = s.replaceAllMapped(RegExp(r'I\(([^)]+)\)'), (m) {
      final name = m.group(1)!.replaceAll('_', r'\_');
      return r'I_{\mathrm{' + name + r'}}';
    });

    // Y_R1 -> Y_{\mathrm{R1}}
    s = s.replaceAllMapped(RegExp(r'\bY_([A-Za-z0-9_]+)\b'), (m) {
      final name = m.group(1)!.replaceAll('_', r'\_');
      return r'Y_{\mathrm{' + name + r'}}';
    });

    // G_R1 -> G_{\mathrm{R1}}
    s = s.replaceAllMapped(RegExp(r'\bG_([A-Za-z0-9_]+)\b'), (m) {
      final name = m.group(1)!.replaceAll('_', r'\_');
      return r'G_{\mathrm{' + name + r'}}';
    });

    s = s.replaceAll('ω', r'\omega ');
    s = s.replaceAll('·', r'\cdot ');

    s = s.replaceAll('(', r'\left(');
    s = s.replaceAll(')', r'\right)');

    return s;
  }

  Widget _matrixBlock(dynamic A) {
    if (A is! List) return _mono(_simple(A));

    final rows = A.map((r) => r is List ? r : [r]).toList();

    final formattedRows = rows
        .map((r) {
          final cells = r.map((x) => _simple(x).padRight(18)).join('  ');
          return '[$cells]';
        })
        .join('\n');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Scroll horizontally to view the full matrix',
          style: TextStyle(fontSize: 11, color: Colors.black54),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.grey.withOpacity(0.06),
              borderRadius: BorderRadius.circular(8),
            ),
            child: SelectableText(
              formattedRows,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _vectorBlock(dynamic b) {
    if (b is! List) return _mono(_simple(b));
    final lines = b.map((x) => _simple(x)).join('\n');

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.grey.withOpacity(0.06),
          borderRadius: BorderRadius.circular(8),
        ),
        child: SelectableText(
          lines,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
        ),
      ),
    );
  }

  String _formatMeasuredLabel(String key, {String prefix = ''}) {
    final k = key.trim();

    final alreadyWrapped = RegExp(r'^[A-Za-z]+\(.+\)$').hasMatch(k);
    if (alreadyWrapped) return k;

    if (prefix.isEmpty) return k;

    return '$prefix($k)';
  }

  Widget _mapAsLines(dynamic m, {String prefix = '', String unit = ''}) {
    if (m is! Map) {
      return _latexLine(_valueToLatex(m));
    }

    final keys = m.keys.map((k) => k.toString()).toList()..sort();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: keys.map((k) {
        final v = m[k];

        final String label = _formatMeasuredLabel(k, prefix: prefix);

        String displayValue;
        if (v is Complex) {
          displayValue = v.toPrettyString();
        } else {
          displayValue = _simple(v);
        }

        displayValue = displayValue.trim();
        displayValue = displayValue.replaceAll(RegExp(r'\s*A$'), '');
        displayValue = displayValue.replaceAll(
          RegExp(r'\\,\s*\\mathrm\{A\}$'),
          '',
        );
        displayValue = displayValue.replaceAll(RegExp(r'\\mathrm\{A\}$'), '');

        final latex =
            _measureLabelToLatex(label) +
            '=' +
            _valueToLatex(displayValue) +
            (unit.isNotEmpty ? r'\,' + unit : '');

        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: _stepDecoration(),
          child: InkWell(
            onTap: () {
              controller.setHighlightNode(k);
            },
            child: _latexLine(latex),
          ),
        );
      }).toList(),
    );
  }

  static const int _prettyMaxItems = 12;
  static const int _prettyMaxChars = 600;

  String _prettyStr(dynamic v, {int depth = 0}) {
    if (v == null) return 'null';
    if (v is num) return formatDisplayNumber(v);
    if (v is String) return formatDisplayText(v);
    if (v is List) {
      if (depth > 1 || v.length > _prettyMaxItems) {
        return '[…${v.length} items]';
      }
      final parts = v
          .take(_prettyMaxItems)
          .map((e) => _prettyStr(e, depth: depth + 1));
      final suffix = v.length > _prettyMaxItems ? ', …' : '';
      return '[${parts.join(', ')}$suffix]';
    }
    if (v is Map) {
      if (depth > 1 || v.length > _prettyMaxItems) {
        return '{…${v.length} entries}';
      }
      final parts = v.entries
          .take(_prettyMaxItems)
          .map((e) => '${e.key}: ${_prettyStr(e.value, depth: depth + 1)}');
      final suffix = v.length > _prettyMaxItems ? ', …' : '';
      return '{${parts.join(', ')}$suffix}';
    }
    return v.toString();
  }

  Widget _prettyAny(dynamic v) {
    if (v == null) return const Text('null');
    if (v is List) {
      const int max = _prettyMaxItems;
      final shown = v.length <= max ? v : v.sublist(0, max);
      final lines = shown
          .map((e) => '  • ${_prettyStr(e, depth: 1)}')
          .join('\n');
      final suffix = v.length > max ? '\n  … (${v.length - max} more)' : '';
      final s = '$lines$suffix';
      return Text(
        s.length > _prettyMaxChars ? '${s.substring(0, _prettyMaxChars)}…' : s,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
      );
    }
    if (v is Map) {
      const int max = _prettyMaxItems;
      final entries = v.entries.toList();
      final shown = entries.length <= max ? entries : entries.sublist(0, max);
      final lines = shown
          .map((e) => '  ${e.key}: ${_prettyStr(e.value, depth: 1)}')
          .join('\n');
      final suffix = entries.length > max
          ? '\n  … (${entries.length - max} more)'
          : '';
      final s = '$lines$suffix';
      return Text(
        s.length > _prettyMaxChars ? '${s.substring(0, _prettyMaxChars)}…' : s,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
      );
    }
    return Text(
      _simple(v),
      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
    );
  }

  Widget _mono(String s) {
    s = formatDisplayText(s);
    final capped = s.length > _prettyMaxChars
        ? '${s.substring(0, _prettyMaxChars)}…'
        : s;
    return Text(
      capped,
      style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
    );
  }

  String _simple(dynamic v) {
    if (v == null) return 'null';
    if (v is num) return formatDisplayNumber(v);
    return formatDisplayText(v.toString());
  }

  // ── Transient step renderers ────────────────────────────────────────────

  Widget _buildTransientStepBody(String title, dynamic data) {
    if (data is! Map) return _mono(data?.toString() ?? '');

    switch (title) {
      case 'Transient Setup':
        return _transientSetup(data);
      case 'Transient Netlist':
        return _transientNetlist(data);
      case 'Transient Node Voltages':
        return _transientNodeTable(data);
      case 'Transient Branch Results':
        return _transientBranchResults(data);
      case 'Transient Initial Conditions':
        return _transientInitialConditions(data);
      case 'Transient Companion Models':
        return _transientCompanionModels(data);
      case 'Transient Time Step':
        return _transientTimeStep(data);
      case 'Transient Matrix Snapshot':
        return _transientMatrixSnapshot(data);
      case 'Transient RC Reference':
        return _transientRcReference(data);
      case 'Transient RLC Reference':
        return _transientRlcReference(data);
      case 'Transient Op-Amp Reference':
        return _transientOpampReference(data);
      case 'Transient Source Reference':
        return _transientSourceReference(data);
      default:
        return _mono(data.toString());
    }
  }

  String _engFmt(double x) {
    if (x == 0) return '0';
    final a = x.abs();
    if (a >= 1e9) return '${(x / 1e9).toDisplay()} G';
    if (a >= 1e6) return '${(x / 1e6).toDisplay()} M';
    if (a >= 1e3) return '${(x / 1e3).toDisplay()} k';
    if (a >= 1) return x.toDisplay();
    if (a >= 1e-3) return '${(x * 1e3).toDisplay()} m';
    if (a >= 1e-6) return '${(x * 1e6).toDisplay()} μ';
    if (a >= 1e-9) return '${(x * 1e9).toDisplay()} n';
    return x.toDisplayScientific();
  }

  Widget _transientSetup(Map data) {
    String fmtS(dynamic v) {
      final d = (v is num) ? v.toDouble() : double.tryParse(v.toString());
      return d != null ? '${_engFmt(d)} s' : v.toString();
    }

    final waveform = data['waveform']?.toString() ?? '';
    final showFreq = waveform != 'dc' && waveform != 'step';
    final ampUnit =
        (data['sourceType']?.toString() ?? '').toLowerCase() == 'current'
        ? 'A'
        : 'V';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Simulation Parameters ──────────────────────────────────────────
        const Text(
          '1. Simulation Parameters',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _trRow('Method', data['method']),
              _trRow('Source type', data['sourceType']),
              _trRow('Waveform', waveform),
              _trRow(
                'Amplitude',
                '${_engFmt((data['amplitude'] as num).toDouble())} $ampUnit',
              ),
              if (showFreq)
                _trRow(
                  'Frequency',
                  '${_engFmt((data['frequency'] as num).toDouble())} Hz',
                ),
              if (showFreq) _trRow('Offset', data['offset']),
              _trRow('tStop', fmtS(data['tStop'])),
              _trRow('dt (Δt)', fmtS(data['dt'])),
              _trRow('Total steps', data['totalSteps']),
              _trRow('GND node', data['gndNode']),
            ],
          ),
        ),
      ],
    );
  }

  Widget _transientNetlist(Map data) {
    final elements = (data['elements'] as List?) ?? [];
    if (elements.isEmpty) return _mono('(empty netlist)');

    const ts = TextStyle(fontSize: 12);
    const th = TextStyle(fontSize: 12, fontWeight: FontWeight.w600);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Netlist table ────────────────────────────────────────────────
        const Text(
          '1. Circuit Netlist',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),

        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 28,
            dataRowMinHeight: 24,
            dataRowMaxHeight: 28,
            columnSpacing: 16,
            columns: const [
              DataColumn(label: Text('Name', style: th)),
              DataColumn(label: Text('Type', style: th)),
              DataColumn(label: Text('n+', style: th)),
              DataColumn(label: Text('n−', style: th)),
              DataColumn(label: Text('ctrl+', style: th)),
              DataColumn(label: Text('ctrl-', style: th)),
              DataColumn(label: Text('Value', style: th)),
            ],
            rows: elements.map<DataRow>((e) {
              final m = e as Map;
              String pin(String? raw) =>
                  controller.getPinDisplayName(raw ?? '');
              return DataRow(
                cells: [
                  DataCell(Text(m['name']?.toString() ?? '', style: ts)),
                  DataCell(Text(m['type']?.toString() ?? '', style: ts)),
                  DataCell(Text(pin(m['n+']?.toString()), style: ts)),
                  DataCell(Text(pin(m['n-']?.toString()), style: ts)),
                  DataCell(Text(pin(m['ctrl+']?.toString()), style: ts)),
                  DataCell(Text(pin(m['ctrl-']?.toString()), style: ts)),
                  DataCell(Text(m['value']?.toString() ?? '', style: ts)),
                ],
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _transientNodeTable(Map data) {
    final nodeNames = (data['nodeNames'] as List?)?.cast<String>() ?? [];
    final table = (data['table'] as List?) ?? [];
    if (table.isEmpty) return _mono('(no data)');

    const ts = TextStyle(fontSize: 11, fontFamily: 'monospace');
    const th = TextStyle(fontSize: 11, fontWeight: FontWeight.w600);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Sampled node voltage table ────────────────────────────────────
        const Text(
          'Node Voltage Waveform (sampled points)',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),

        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 26,
            dataRowMinHeight: 22,
            dataRowMaxHeight: 26,
            columnSpacing: 12,
            columns: [
              const DataColumn(label: Text('t', style: th)),
              ...nodeNames.map(
                (n) => DataColumn(
                  label: Text(controller.getPinDisplayName(n), style: th),
                ),
              ),
            ],
            rows: table.map<DataRow>((row) {
              final m = row as Map;
              final t = (m['t'] as num).toDouble();
              return DataRow(
                cells: [
                  DataCell(Text('${_engFmt(t)} s', style: ts)),
                  ...nodeNames.map((n) {
                    final v = m[n];
                    final d = (v is num) ? v.toDouble() : 0.0;
                    return DataCell(Text('${_engFmt(d)} V', style: ts));
                  }),
                ],
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _transientBranchResults(Map data) {
    final tFinal = (data['tFinal'] as num?)?.toDouble() ?? 0.0;
    final voltages = (data['voltages'] as Map?) ?? {};
    final currents = (data['currents'] as Map?) ?? {};
    final hasC = data['hasC'] as bool? ?? false;
    final hasL = data['hasL'] as bool? ?? false;
    final hasVSRC = data['hasVSRC'] as bool? ?? false;
    final hasVCVS = data['hasVCVS'] as bool? ?? false;
    final hasOpamp = data['hasOpamp'] as bool? ?? false;
    final hasDynamic = hasC || hasL;
    final hasAuxCurrent = hasVSRC || hasVCVS || hasOpamp;

    Widget resultSection(String heading, Map items, String unit) {
      if (items.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            heading,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const SizedBox(height: 4),
          ...items.entries.map((e) {
            final d = (e.value is num) ? (e.value as num).toDouble() : 0.0;
            return _trRow(
              controller.getPinDisplayName(e.key),
              '${_engFmt(d)} $unit',
            );
          }),
          const SizedBox(height: 8),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Branch quantity formulas — always visible, adapted to circuit ─
        const Text(
          '1. Branch Quantity Formulas',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),

        // Branch voltage — always shown
        _latexBlock(
          r'V_{\mathrm{elem}} = V_{n^+}[k] - V_{n^-}[k]'
          r'\qquad\text{(branch voltage)}',
        ),
        const SizedBox(height: 6),

        // Resistor current — always shown (every circuit has at least R or wire)
        _latexBlock(r'I_R = \frac{V_R}{R} = G_R\,V_R'),

        // VSRC / VCVS / Op-Amp auxiliary current
        if (hasAuxCurrent) ...[
          const SizedBox(height: 6),
          _latexBlock(
            r'I_{\mathrm{VSRC/VCVS/OA}} = j_k'
            r'\qquad\text{(MNA auxiliary current, read from solution vector)}',
          ),
        ],

        // Capacitor companion — only when C present
        if (hasC) ...[
          const SizedBox(height: 6),
          _latexBlock(
            r'I_C[k] = G_{C,eq}\,V_C[k] - I_{C,src}[k-1]'
            r'\quad G_{C,eq}=C/\Delta t',
          ),
        ],

        // Inductor companion — only when L present
        if (hasL) ...[
          const SizedBox(height: 6),
          _latexBlock(
            r'I_L[k] = I_{L,src}[k-1] + G_{L,eq}\,V_L[k]'
            r'\quad G_{L,eq}=\Delta t/L',
          ),
        ],

        if (!hasDynamic)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: const Text(
              'No C/L elements — no backward-Euler history terms.',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ),

        const SizedBox(height: 14),

        // ── Evaluated values ─────────────────────────────────────────────
        const Text(
          '2. Evaluated Values at Final Step',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: _stepDecoration(),
          child: _trRow(
            'Evaluated at t =',
            '${_engFmt(tFinal)} s  (last simulated step)',
          ),
        ),
        const SizedBox(height: 8),
        resultSection('Branch Voltages', voltages, 'V'),
        resultSection('Branch Currents', currents, 'A'),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF8E1),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFFFD54F)),
          ),
          child: const Text(
            'Note — "final step" ≠ DC steady state:\n'
            '• Backward-Euler is a first-order method with truncation error O(Δt) per step. '
            'Accumulated error over N steps is O(Δt).\n'
            '• If the simulation window (tStop) is shorter than the circuit\'s time constants, '
            'the waveform has not yet settled.\n'
            '• Reduce Δt for higher per-step accuracy; increase tStop to observe settling.',
            style: TextStyle(fontSize: 12, color: Color(0xFF5D4037)),
          ),
        ),
      ],
    );
  }

  Widget _transientInitialConditions(Map data) {
    final elements = (data['elements'] as List?) ?? [];

    if (elements.isEmpty) {
      return _mono('No C/L elements — no initial conditions to set.');
    }

    const ts = TextStyle(fontSize: 12);
    const th = TextStyle(fontSize: 12, fontWeight: FontWeight.w600);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Initial conditions applied at t = 0',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: _stepDecoration(),
          child: Table(
            border: TableBorder.all(color: Colors.grey.shade300, width: 0.5),
            columnWidths: const {
              0: FlexColumnWidth(2),
              1: FixedColumnWidth(50),
              2: FlexColumnWidth(2),
            },
            children: [
              TableRow(
                decoration: BoxDecoration(color: Colors.grey.shade100),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text('Name', style: th),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text('Type', style: th),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text('IC Value', style: th),
                  ),
                ],
              ),
              for (final e in elements)
                TableRow(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text((e['name'] ?? '').toString(), style: ts),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text((e['type'] ?? '').toString(), style: ts),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text('${e['ic']} ${e['unit']}', style: ts),
                    ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'C: backward-Euler starts with V_C[0] = icVoltage\n'
          'L: backward-Euler starts with I_L[0] = icCurrent',
          style: TextStyle(fontSize: 11, color: Colors.grey),
        ),
      ],
    );
  }

  Widget _transientCompanionModels(Map data) {
    final dt = (data['dt'] as num?)?.toDouble() ?? 0.0;
    final elements = (data['elements'] as List?) ?? [];
    final hasDynamic = data['hasDynamic'] as bool? ?? false;

    const ts = TextStyle(fontSize: 12);
    const th = TextStyle(fontSize: 12, fontWeight: FontWeight.w600);

    final hasC = elements.any((e) => (e as Map)['type'] == 'C');
    final hasL = elements.any((e) => (e as Map)['type'] == 'L');
    final hasR = elements.any((e) => (e as Map)['type'] == 'R');
    final hasOpamp = elements.any((e) => (e as Map)['type'] == 'OPAMP');

    // ── Pure-resistive shortcut ──────────────────────────────────────
    if (!hasDynamic) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFE8F5E9),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF81C784)),
            ),
            child: const Text(
              'No C/L dynamic elements detected.\n'
              'Backward-Euler companion models are not required for this circuit — '
              'resistors stamp G = 1/R directly and there are no history sources.\n\n'
              '当前电路不含 C/L 动态元件，无需历史源。每个时间步求解同一个电阻 MNA 系统；'
              '若输入源不变，节点电压也保持不变。',
              style: TextStyle(fontSize: 12, color: Color(0xFF1B5E20)),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '1. Computed Conductance Values  (Δt = ${_engFmt(dt)} s)',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(height: 6),
          if (elements.isEmpty)
            _mono('(no stamped elements)')
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowHeight: 28,
                dataRowMinHeight: 24,
                dataRowMaxHeight: 28,
                columnSpacing: 16,
                columns: const [
                  DataColumn(label: Text('Name', style: th)),
                  DataColumn(label: Text('Type', style: th)),
                  DataColumn(label: Text('Value', style: th)),
                  DataColumn(label: Text('Formula', style: th)),
                  DataColumn(label: Text('G / G_eq / gm', style: th)),
                ],
                rows: elements.map<DataRow>((raw) {
                  final e = raw as Map;
                  final type = e['type']?.toString() ?? '';
                  final val = (e['value'] as num?)?.toDouble() ?? 0.0;
                  final geq = (e['G'] ?? e['Geq'] as num?)?.toDouble();
                  final geqText = geq == null ? '—' : _engFmt(geq);
                  final unit = type == 'R' ? 'Ω' : (type == 'C' ? 'F' : 'H');
                  return DataRow(
                    cells: [
                      DataCell(Text(e['name']?.toString() ?? '', style: ts)),
                      DataCell(Text(type, style: ts)),
                      DataCell(Text('${_engFmt(val)} $unit', style: ts)),
                      DataCell(Text(e['formula']?.toString() ?? '', style: ts)),
                      DataCell(Text(geqText, style: ts)),
                    ],
                  );
                }).toList(),
              ),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Theory ──────────────────────────────────────────────────────
        const Text(
          '1. Backward-Euler Time Discretization',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        const Text(
          'Replace each derivative with a backward-difference quotient at step k:',
          style: TextStyle(fontSize: 13, color: Colors.black87),
        ),
        const SizedBox(height: 6),
        _latexBlock(
          r'\left.\frac{dx}{dt}\right|_{t=k\Delta t}'
          r'\;\approx\;\frac{x[k]-x[k-1]}{\Delta t}',
        ),

        const SizedBox(height: 14),

        if (hasC) ...[
          const Text(
            '2. Capacitor Model',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(height: 6),
          _latexBlock(r'I_C = C\,\frac{dV_C}{dt}'),
          const SizedBox(height: 4),
          _latexBlock(
            r'I_C[k] \approx C\,\frac{V_C[k]-V_C[k-1]}{\Delta t}'
            r'= \underbrace{\frac{C}{\Delta t}}_{G_{eq}}\,V_C[k]'
            r'- \underbrace{\frac{C}{\Delta t}\,V_C[k-1]}_{I_{src}[k-1]}',
          ),
          const SizedBox(height: 6),
          _latexBlock(
            r'G_{C,\mathrm{eq}}=\frac{C}{\Delta t},\quad '
            r'I_{C,\mathrm{src}}[k-1]=G_{C,\mathrm{eq}}V_C[k-1]',
          ),
          const SizedBox(height: 14),
        ],

        if (hasL) ...[
          Text(
            '${hasC ? 3 : 2}. Inductor Model',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(height: 6),
          _latexBlock(r'V_L = L\,\frac{dI_L}{dt}'),
          const SizedBox(height: 4),
          _latexBlock(
            r'I_L[k] = I_L[k-1] + \frac{\Delta t}{L}\,V_L[k]'
            r'= \underbrace{\frac{\Delta t}{L}}_{G_{eq}}\,V_L[k]'
            r'+ \underbrace{I_L[k-1]}_{I_{src}[k-1]}',
          ),
          const SizedBox(height: 6),
          _latexBlock(
            r'G_{L,\mathrm{eq}}=\frac{\Delta t}{L},\quad '
            r'I_{L,\mathrm{src}}[k-1]=I_L[k-1]',
          ),
          const SizedBox(height: 14),
        ],

        if (hasOpamp) ...[
          Text(
            '${2 + (hasC ? 1 : 0) + (hasL ? 1 : 0)}. Op-Amp MNA Model',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(height: 6),
          const Text(
            'An op-amp is modeled as a high-gain VCVS: '
            'V_out = A·(V+ − V−), where A is the open-loop gain. '
            'It introduces one extra unknown j_opamp (output current) '
            'and one constraint row — identical to VCVS stamping with μ = A.',
            style: TextStyle(fontSize: 13, color: Colors.black87),
          ),
          const SizedBox(height: 6),
          _latexBlock(
            r'\text{Finite gain: }V_{\mathrm{out}}=A\left(V_+-V_-\right)'
            r'\qquad'
            r'\text{Ideal limit }(A\!\to\!\infty):\;V_+=V_-',
          ),
          const SizedBox(height: 6),
          const Text(
            'No discretization is needed — the op-amp has no energy storage. '
            'Its branch current j_opamp appears directly in the solution vector.',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const SizedBox(height: 14),
        ],

        // ── Per-element computed values ─────────────────────────────────
        Text(
          '${2 + (hasC ? 1 : 0) + (hasL ? 1 : 0) + (hasOpamp ? 1 : 0)}. Computed Conductance Values  (Δt = ${_engFmt(dt)} s)',
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),

        if (elements.isEmpty)
          _mono('(no stamped elements)')
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowHeight: 28,
              dataRowMinHeight: 24,
              dataRowMaxHeight: 28,
              columnSpacing: 16,
              columns: const [
                DataColumn(label: Text('Name', style: th)),
                DataColumn(label: Text('Type', style: th)),
                DataColumn(label: Text('Value', style: th)),
                DataColumn(label: Text('Formula', style: th)),
                DataColumn(label: Text('G / G_eq / gm', style: th)),
              ],
              rows: elements.map<DataRow>((raw) {
                final e = raw as Map;
                final type = e['type']?.toString() ?? '';
                final val = (e['value'] as num?)?.toDouble() ?? 0.0;
                final geq = (e['G'] ?? e['Geq'] as num?)?.toDouble();
                final geqText = type == 'VCVS'
                    ? '—'
                    : (geq == null ? '—' : _engFmt(geq));
                final unit = type == 'R'
                    ? 'Ω'
                    : (type == 'C'
                          ? 'F'
                          : (type == 'VCCS'
                                ? 'S'
                                : (type == 'VCVS' || type == 'OPAMP'
                                      ? ''
                                      : 'H')));
                return DataRow(
                  cells: [
                    DataCell(Text(e['name']?.toString() ?? '', style: ts)),
                    DataCell(Text(type, style: ts)),
                    DataCell(Text('${_engFmt(val)} $unit', style: ts)),
                    DataCell(Text(e['formula']?.toString() ?? '', style: ts)),
                    DataCell(Text(geqText, style: ts)),
                  ],
                );
              }).toList(),
            ),
          ),

        if (hasR) ...[
          const SizedBox(height: 8),
          const Text(
            'Resistors stamp G = 1/R directly; no discretization needed.',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
        ],
      ],
    );
  }

  // ── Per-time-step MNA detail renderer ──────────────────────────────────

  /// Keep matrix coefficients in base units with three significant digits.
  String _fmtMVal(double v) {
    return formatMatrixNumber(v);
  }

  static String _fmtKclNum(double v) {
    return formatKclNumber(v);
  }

  static String _complexKclToLatex(Complex c) {
    const eps = 1e-15;
    if (c.imag.abs() < eps) return _fmtKclNum(c.real);
    final iStr = _fmtKclNum(c.imag.abs());
    if (c.real.abs() < eps) {
      return c.imag >= 0 ? r'\mathrm{j}' + iStr : r'-\mathrm{j}' + iStr;
    }
    final rStr = _fmtKclNum(c.real);
    final sign = c.imag >= 0 ? '+' : '-';
    return '$rStr $sign \\mathrm{j}$iStr';
  }

  /// Build a LaTeX string for one row of the MNA system: sum_j A[i][j]*x_j = b[i].
  String _buildKclRowLatex(
    List<double> row,
    List<double> bVec,
    int rowIdx,
    List<String> unknowns,
  ) {
    final terms = <String>[];
    for (int j = 0; j < row.length && j < unknowns.length; j++) {
      final c = row[j];
      if (c.abs() < 1e-15) continue;
      final uk = _latexUnknown(unknowns[j]);
      final abs = _fmtKclNum(c.abs());
      if (terms.isEmpty) {
        terms.add(c < 0 ? '-$abs\\,$uk' : '$abs\\,$uk');
      } else {
        terms.add(c < 0 ? ' - $abs\\,$uk' : ' + $abs\\,$uk');
      }
    }
    final lhs = terms.isEmpty ? '0' : terms.join('');
    final rhs = rowIdx < bVec.length ? bVec[rowIdx] : 0.0;
    final rhsStr = _fmtKclNum(rhs);
    return '$lhs = $rhsStr';
  }

  /// Build a symbolic LaTeX KCL equation for matrix row [rowIdx].
  ///
  /// Uses element names from [netlist] to produce terms like
  /// `\\frac{1}{R_{R1}} V_{A}` or `G_{eq,C1} V_{A}` instead of raw numbers.
  ///
  /// [unknownNames] — ordered: [nodeVoltages..., I(vsrcName)...]
  /// [gndNode]      — ground node name (excluded from unknowns)
  String _buildKclRowSymbolic(
    List<Map<String, dynamic>> netlist,
    List<String> unknownNames,
    String gndNode,
    int rowIdx,
  ) {
    // Number of node-voltage unknowns (entries that are not branch currents).
    final n = unknownNames.where((u) => !u.startsWith('I(')).length;

    // Map nodeName → column index.
    final nodeIdx = <String, int>{};
    for (int i = 0; i < n; i++) {
      nodeIdx[unknownNames[i]] = i;
    }

    final lhsTerms = <String>[];
    final rhsTerms = <String>[];

    // Helper: format node voltage in LaTeX.
    String vOf(String node) {
      final s = node.replaceAll('_', r'\_');
      return 'V_{$s}';
    }

    // Helper: append a coefficient×variable term to the LHS list.
    void addLhs(bool positive, String coeff, String varLatex) {
      final product = coeff.isEmpty ? varLatex : '$coeff \\cdot $varLatex';
      if (lhsTerms.isEmpty) {
        lhsTerms.add(positive ? product : '-$product');
      } else {
        lhsTerms.add(positive ? ' + $product' : ' - $product');
      }
    }

    // Helper: append a term to RHS list, keeping sign prefix.
    void addRhs(bool positive, String sym) {
      if (rhsTerms.isEmpty) {
        rhsTerms.add(positive ? sym : '-$sym');
      } else {
        rhsTerms.add(positive ? ' + $sym' : ' - $sym');
      }
    }

    int vsrcIdx = 0;
    for (final e in netlist) {
      final type = (e['type'] ?? '').toString();
      final name = (e['name'] ?? '').toString();
      final safeName = name.replaceAll('_', r'\_');
      final n1 = (e['n1'] ?? '').toString();
      final n2 = (e['n2'] ?? '').toString();
      final i1 = nodeIdx[n1]; // null when n1 is ground
      final i2 = nodeIdx[n2]; // null when n2 is ground

      if (type == 'R') {
        final rSym = 'R_{$safeName}';
        if (i1 == rowIdx) {
          final vDiff = n2 == gndNode ? vOf(n1) : '${vOf(n1)} - ${vOf(n2)}';
          final frac = '\\frac{$vDiff}{$rSym}';
          if (lhsTerms.isEmpty) {
            lhsTerms.add(frac);
          } else {
            lhsTerms.add(' + $frac');
          }
        }
        if (i2 == rowIdx) {
          final vDiff = n1 == gndNode ? vOf(n2) : '${vOf(n2)} - ${vOf(n1)}';
          final frac = '\\frac{$vDiff}{$rSym}';
          if (lhsTerms.isEmpty) {
            lhsTerms.add(frac);
          } else {
            lhsTerms.add(' + $frac');
          }
        }
      } else if (type == 'C') {
        // Backward-Euler companion: Geq stamped, Ihist injected into b.
        final gSym = 'G_{eq,$safeName}';
        final iSym = 'I_{hist,$safeName}';
        if (i1 == rowIdx) {
          final vDiff = n2 == gndNode
              ? vOf(n1)
              : '\\left(${vOf(n1)} - ${vOf(n2)}\\right)';
          addLhs(true, gSym, vDiff);
          addRhs(true, iSym);
        }
        if (i2 == rowIdx) {
          final vDiff = n1 == gndNode
              ? vOf(n2)
              : '\\left(${vOf(n2)} - ${vOf(n1)}\\right)';
          addLhs(true, gSym, vDiff);
          addRhs(false, iSym);
        }
      } else if (type == 'L') {
        // Backward-Euler companion: Geq stamped, Iprev injected into b.
        final gSym = 'G_{eq,$safeName}';
        final iSym = 'I_{prev,$safeName}';
        if (i1 == rowIdx) {
          final vDiff = n2 == gndNode
              ? vOf(n1)
              : '\\left(${vOf(n1)} - ${vOf(n2)}\\right)';
          addLhs(true, gSym, vDiff);
          addRhs(false, iSym);
        }
        if (i2 == rowIdx) {
          final vDiff = n1 == gndNode
              ? vOf(n2)
              : '\\left(${vOf(n2)} - ${vOf(n1)}\\right)';
          addLhs(true, gSym, vDiff);
          addRhs(true, iSym);
        }
      } else if (type == 'VSRC') {
        final k = n + vsrcIdx++;
        final branchVar = 'I_{$safeName}';
        // KCL rows for connected nodes get the branch-current column entry.
        if (i1 == rowIdx) addLhs(true, '', branchVar);
        if (i2 == rowIdx) addLhs(false, '', branchVar);
        // Constraint row k: V(n1) - V(n2) = Vsrc(t).
        if (k == rowIdx) {
          if (n1 != gndNode) addLhs(true, '', vOf(n1));
          if (n2 != gndNode) addLhs(false, '', vOf(n2));
          addRhs(true, 'V_{$safeName}(t)');
        }
      } else if (type == 'VCVS') {
        final k = n + vsrcIdx++;
        final cn1 = (e['cn1'] ?? '').toString();
        final cn2 = (e['cn2'] ?? '').toString();
        final safeCn1 = cn1.replaceAll('_', r'\_');
        final safeCn2 = cn2.replaceAll('_', r'\_');
        final muSym = r'\mu_{' + safeName + r'}';
        final branchVar = 'I_{$safeName}';
        if (i1 == rowIdx) addLhs(true, '', branchVar);
        if (i2 == rowIdx) addLhs(false, '', branchVar);
        // Constraint row k: V(n1) - V(n2) - μ(V(cn1) - V(cn2)) = 0.
        if (k == rowIdx) {
          if (n1 != gndNode) addLhs(true, '', vOf(n1));
          if (n2 != gndNode) addLhs(false, '', vOf(n2));
          if (cn1.isNotEmpty && cn1 != gndNode)
            addLhs(false, muSym, 'V_{$safeCn1}');
          if (cn2.isNotEmpty && cn2 != gndNode)
            addLhs(true, muSym, 'V_{$safeCn2}');
          // RHS = 0 (nothing added).
        }
      } else if (type == 'ISRC') {
        // b[i1] -= Isrc, b[i2] += Isrc.
        final iSym = 'I_{$safeName}(t)';
        if (i1 == rowIdx) addRhs(false, iSym);
        if (i2 == rowIdx) addRhs(true, iSym);
      } else if (type == 'VCCS') {
        final gm = parseVal((e['value'] ?? '').toString()) ?? 0.0;
        if (gm == 0.0) {
          continue;
        }
        final cn1 = (e['cn1'] ?? '').toString();
        final cn2 = (e['cn2'] ?? '').toString();
        final ic1 = nodeIdx[cn1];
        final ic2 = nodeIdx[cn2];
        final gmSym = r'g_{m,' + safeName + r'}';
        if (i1 == rowIdx) {
          if (cn1 != gndNode && ic1 != null) addLhs(true, gmSym, vOf(cn1));
          if (cn2 != gndNode && ic2 != null) addLhs(false, gmSym, vOf(cn2));
        }
        if (i2 == rowIdx) {
          if (cn1 != gndNode && ic1 != null) addLhs(false, gmSym, vOf(cn1));
          if (cn2 != gndNode && ic2 != null) addLhs(true, gmSym, vOf(cn2));
        }
      }
    }

    final lhs = lhsTerms.isEmpty ? '0' : lhsTerms.join('');
    final rhs = rhsTerms.isEmpty ? '0' : rhsTerms.join('');
    return '$lhs = $rhs';
  }

  Widget _transientTimeStep(Map data) {
    final k = (data['k'] as num?)?.toInt() ?? 0;
    final totalSteps = (data['totalSteps'] as num?)?.toInt() ?? 0;
    final t = (data['t'] as num?)?.toDouble() ?? 0.0;
    final dt = (data['dt'] as num?)?.toDouble() ?? 0.0;

    final capBefore =
        (data['capBefore'] as Map?)?.cast<String, dynamic>() ?? {};
    final indBefore =
        (data['indBefore'] as Map?)?.cast<String, dynamic>() ?? {};
    final capAfter = (data['capAfter'] as Map?)?.cast<String, dynamic>() ?? {};
    final indAfter = (data['indAfter'] as Map?)?.cast<String, dynamic>() ?? {};

    if (data['isInitialState'] == true) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Initial state · k = 0 · t = 0 s',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          const Text(
            'Apply the specified initial capacitor voltages and inductor '
            'currents. The first Backward Euler step occurs at t = Δt.',
          ),
          const SizedBox(height: 8),
          if (capAfter.isNotEmpty || indAfter.isNotEmpty)
            _kvBlock({
              for (final entry in capAfter.entries)
                'V(${entry.key})':
                    '${_engFmt((entry.value as num).toDouble())} V',
              for (final entry in indAfter.entries)
                'I(${entry.key})':
                    '${_engFmt((entry.value as num).toDouble())} A',
            }),
        ],
      );
    }

    final sourceValues =
        (data['sourceValues'] as Map?)?.cast<String, dynamic>() ?? {};
    final geqForC = (data['geqForC'] as Map?)?.cast<String, dynamic>() ?? {};
    final iHistForC =
        (data['iHistForC'] as Map?)?.cast<String, dynamic>() ?? {};
    final geqForL = (data['geqForL'] as Map?)?.cast<String, dynamic>() ?? {};
    final iHistForL =
        (data['iHistForL'] as Map?)?.cast<String, dynamic>() ?? {};

    final unknownNames = (data['unknownNames'] as List?)?.cast<String>() ?? [];
    final netlist =
        (data['netlist'] as List?)
            ?.map((e) => (e as Map).cast<String, dynamic>())
            .toList() ??
        [];
    final gndNode = data['gndNode']?.toString() ?? '';
    final rawA = data['A'] as List?;
    final rawB = data['b'] as List?;
    final rawX = data['x'] as List?;

    final sz = unknownNames.length;
    final hasMatrix = rawA != null && rawA.length == sz && sz > 0;

    final List<List<double>> A = hasMatrix
        ? List.generate(sz, (i) {
            final row = rawA[i] as List;
            return List.generate(sz, (j) => (row[j] as num).toDouble());
          })
        : [];
    final List<double> b = rawB != null
        ? rawB.map((v) => (v as num).toDouble()).toList()
        : [];
    final List<double> x = rawX != null
        ? rawX.map((v) => (v as num).toDouble()).toList()
        : [];

    final hasC = geqForC.isNotEmpty;
    final hasL = geqForL.isNotEmpty;
    final hasDynamic = hasC || hasL;

    // Pre-format A, b, x as string lists for _latexMatrix / _latexColumnVector.
    final aStr = hasMatrix
        ? List.generate(sz, (i) => List.generate(sz, (j) => _fmtMVal(A[i][j])))
        : <List<String>>[];
    final bStr = b.map(_fmtMVal).toList();
    final xStr = x.map(_fmtMVal).toList();

    // Pretty unknown names for display (V_{n} / I_{src}).
    final prettyUnknowns = unknownNames
        .map((n) => _prettyUnknownName(n))
        .toList();

    // ── header chip ──────────────────────────────────────────────────────
    final headerColor = k == 0
        ? const Color(0xFFE3F2FD)
        : k == totalSteps
        ? const Color(0xFFE8F5E9)
        : const Color(0xFFFFF8E1);
    final headerBorder = k == 0
        ? const Color(0xFF90CAF9)
        : k == totalSteps
        ? const Color(0xFFA5D6A7)
        : const Color(0xFFFFE082);

    const secStyle = TextStyle(fontWeight: FontWeight.w600, fontSize: 14);

    Widget sectionTitle(String s) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Text(s, style: secStyle),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Step header ────────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: headerColor,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: headerBorder),
          ),
          child: Wrap(
            spacing: 20,
            runSpacing: 4,
            children: [
              Text(
                'Step  k = $k  /  $totalSteps',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
                ),
              ),
              if (k == totalSteps)
                const Text(
                  'Final step',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF2E7D32),
                  ),
                ),
              Text(
                't = ${_engFmt(t)} s',
                style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
              ),
              Text(
                'Δt = ${_engFmt(dt)} s',
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.black54,
                  fontFamily: 'monospace',
                ),
              ),
            ],
          ),
        ),

        // ── 1. Source values at t ──────────────────────────────────────
        if (sourceValues.isNotEmpty) ...[
          sectionTitle('1. Evaluate sources at  t = ${_engFmt(t)} s'),
          const Text(
            'Each independent source is evaluated at the current time step:',
            style: TextStyle(fontSize: 13, color: Colors.black87),
          ),
          const SizedBox(height: 8),
          ...sourceValues.entries.map((e) {
            final val = (e.value as num).toDouble();
            final isVsrc = !e.key.startsWith('I');
            final unit = isVsrc ? r'\mathrm{V}' : r'\mathrm{A}';
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: _stepDecoration(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.key,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    _latexBlock(
                      '\\mathrm{${e.key.replaceAll('_', r'\_')}}(t)'
                      ' = ${_fmtMVal(val)}\\,$unit',
                    ),
                  ],
                ),
              ),
            );
          }),
        ],

        // ── 2. Dynamic element state before solve ─────────────────────
        if (hasDynamic) ...[
          sectionTitle('2. Dynamic element history  (before this step)'),
          const Text(
            'Reactive element states from the previous step serve as '
            'history sources in the companion model:',
            style: TextStyle(fontSize: 13, color: Colors.black87),
          ),
          const SizedBox(height: 8),
          if (hasC)
            ...capBefore.entries.map((e) {
              final vp = (e.value as num).toDouble();
              final safe = e.key.replaceAll('_', r'\_');
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: _stepDecoration(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${e.key}  (Capacitor)',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      _latexBlock(
                        'V_{$safe}[k{-}1] = ${_fmtMVal(vp)}\\,\\mathrm{V}',
                      ),
                    ],
                  ),
                ),
              );
            }),
          if (hasL)
            ...indBefore.entries.map((e) {
              final ip = (e.value as num).toDouble();
              final safe = e.key.replaceAll('_', r'\_');
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: _stepDecoration(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${e.key}  (Inductor)',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      _latexBlock(
                        'I_{$safe}[k{-}1] = ${_fmtMVal(ip)}\\,\\mathrm{A}',
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],

        // ── 3. Companion model derivation ─────────────────────────────
        if (hasDynamic) ...[
          sectionTitle('3. Compute companion model values'),
          const Text(
            'Backward-Euler discretisation converts each reactive element '
            'into an equivalent conductance G_eq plus a history-current '
            'injection into the RHS vector b:',
            style: TextStyle(fontSize: 13, color: Colors.black87),
          ),
          const SizedBox(height: 8),

          if (hasC) ...[
            ...geqForC.entries.map((e) {
              final gEq = (e.value as num).toDouble();
              final iHist = (iHistForC[e.key] as num?)?.toDouble() ?? 0.0;
              final vPrev = (capBefore[e.key] as num?)?.toDouble() ?? 0.0;
              final safe = e.key.replaceAll('_', r'\_');
              final capacitor = netlist.firstWhere(
                (element) => element['type'] == 'C' && element['name'] == e.key,
                orElse: () => <String, dynamic>{},
              );
              final n1 = capacitor['n1']?.toString() ?? '';
              final n2 = capacitor['n2']?.toString() ?? '';
              final rhsContributions = [
                if (n1.isNotEmpty && n1 != gndNode) 'b[$n1] += I_hist',
                if (n2.isNotEmpty && n2 != gndNode) 'b[$n2] -= I_hist',
              ];
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: _stepDecoration(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${e.key}  (Capacitor)',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      _latexBlock(
                        'G_{\\mathrm{eq}} = \\frac{C}{\\Delta t}'
                        ' = \\frac{${_fmtMVal(gEq * dt)}}{${_fmtMVal(dt)}}'
                        ' = ${_fmtMVal(gEq)}\\,\\mathrm{S}',
                      ),
                      const SizedBox(height: 4),
                      _latexBlock(
                        'I_{\\mathrm{hist}} = G_{\\mathrm{eq}} \\cdot V_{$safe}[k{-}1]'
                        ' = ${_fmtMVal(gEq)} \\times ${_fmtMVal(vPrev)}'
                        ' = ${_fmtMVal(iHist)}\\,\\mathrm{A}',
                      ),
                      if (rhsContributions.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'RHS contribution: ${rhsContributions.join('; ')}',
                          style: const TextStyle(fontSize: 13),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
          ],

          if (hasL) ...[
            ...geqForL.entries.map((e) {
              final gEq = (e.value as num).toDouble();
              final iPrev = (iHistForL[e.key] as num?)?.toDouble() ?? 0.0;
              final safe = e.key.replaceAll('_', r'\_');
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: _stepDecoration(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${e.key}  (Inductor)',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      _latexBlock(
                        'G_{\\mathrm{eq}} = \\frac{\\Delta t}{L}'
                        ' = \\frac{${_fmtMVal(dt)}}{${_fmtMVal(dt / gEq)}}'
                        ' = ${_fmtMVal(gEq)}\\,\\mathrm{S}',
                      ),
                      const SizedBox(height: 4),
                      _latexBlock(
                        'I_{\\mathrm{hist}} = I_{$safe}[k{-}1]'
                        ' = ${_fmtMVal(iPrev)}\\,\\mathrm{A}\\quad'
                        r'(\text{history current source})',
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ],

        // ── 4. Write KCL / constraint equations ───────────────────────
        if (hasMatrix) ...[
          sectionTitle('4. Write KCL equations  (one per matrix row)'),
          const Text(
            'Stamp each element and write the KCL equation for every unknown:',
            style: TextStyle(fontSize: 13, color: Colors.black87),
          ),
          const SizedBox(height: 4),
          const Text(
            'Matrix Unknown Order:',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          _prettyAny(prettyUnknowns),
          const SizedBox(height: 8),

          ...List.generate(sz, (i) {
            // Determine row label
            String rowLabel;
            if (i < unknownNames.length) {
              final uname = unknownNames[i];
              if (uname.startsWith('I(')) {
                // voltage-source constraint row
                final src = uname.substring(2, uname.length - 1);
                rowLabel = 'Voltage source constraint  ($src)  — row $i';
              } else {
                rowLabel =
                    'KCL at node  ${controller.getPinDisplayName(uname)}  (matrix row $i)';
              }
            } else {
              rowLabel = 'Row $i';
            }

            final symbolicLatex = netlist.isNotEmpty
                ? _buildKclRowSymbolic(netlist, unknownNames, gndNode, i)
                : null;
            final rowLatex = _buildKclRowLatex(A[i], b, i, unknownNames);

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: _stepDecoration(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      rowLabel,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    if (symbolicLatex != null) ...[
                      const Text(
                        'KCL Equation (symbolic):',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      _latexBlock(symbolicLatex),
                      const SizedBox(height: 6),
                      const Text(
                        'KCL Equation (values substituted):',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ] else ...[
                      const Text(
                        'KCL Equation:',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                    const SizedBox(height: 4),
                    _latexBlock(rowLatex),
                    const SizedBox(height: 6),
                    const Text(
                      'Corresponding Matrix Stamping:',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    ...List.generate(sz, (j) {
                      final c = A[i][j];
                      if (c.abs() < 1e-15) return const SizedBox.shrink();
                      return Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: _stepDecoration(),
                        child: _latexLine(
                          'A_{$i,$j} \\mathrel{+}= ${_fmtKclNum(c)}'
                          '\\quad \\rightarrow\\quad '
                          '${_latexUnknown(unknownNames[j])}',
                        ),
                      );
                    }).where((w) => w is! SizedBox || w.height != 0),
                  ],
                ),
              ),
            );
          }),
        ],

        // ── 5. Full MNA matrix equation A·x = b ───────────────────────
        if (hasMatrix) ...[
          sectionTitle('5. MNA equation after substitution'),
          const Text(
            'Standard MNA Matrix Form:',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          _latexBlock(r'\mathbf{A}[k]\,\mathbf{x}[k]=\mathbf{b}[k]'),
          const SizedBox(height: 10),
          const Text(
            'Unknown vector x:',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          _latexBlock(
            r'\mathbf{x}[k]=' + _latexUnknownColumnVector(prettyUnknowns),
          ),
          const SizedBox(height: 10),
          const Text(
            'MNA equation with numeric values:',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          _latexBlock(
            '${_latexMatrix(aStr)}'
            r'\cdot'
            '${_latexUnknownColumnVector(prettyUnknowns)}'
            '=${_latexColumnVector(bStr)}',
          ),
        ],

        // ── 6. Solve Ax = b by Gaussian elimination ───────────────────
        if (x.isNotEmpty) ...[
          sectionTitle('6. Solve Ax = b (Gaussian elimination)'),
          const Text(
            'Gaussian elimination with partial pivoting:',
            style: TextStyle(fontSize: 13, color: Colors.black87),
          ),
          const SizedBox(height: 6),
          _latexBlock(
            '${_latexUnknownColumnVector(prettyUnknowns)}'
            '=${_latexColumnVector(xStr)}',
          ),
          const SizedBox(height: 8),
          // Annotated result list
          ...List.generate(min(unknownNames.length, x.length), (i) {
            final isI = unknownNames[i].startsWith('I(');
            return Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: _stepDecoration(),
              child: _latexLine(
                '${_latexUnknown(unknownNames[i])} = ${_fmtMVal(x[i])}'
                '${isI ? r'\,\mathrm{A}' : r'\,\mathrm{V}'}',
              ),
            );
          }),
        ],

        // ── 7. History update ─────────────────────────────────────────
        if (hasDynamic) ...[
          sectionTitle('7. Update history  (state after this step)'),
          const Text(
            'Store the solved voltages/currents as the new history for the next step:',
            style: TextStyle(fontSize: 13, color: Colors.black87),
          ),
          const SizedBox(height: 8),
          if (hasC)
            ...capAfter.entries.map((e) {
              final vNow = (e.value as num).toDouble();
              final safe = e.key.replaceAll('_', r'\_');
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: _stepDecoration(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${e.key}  →  V_C[k] stored as V_C[k−1] for next step',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      _latexBlock(
                        'V_{$safe}[k] = ${_fmtMVal(vNow)}\\,\\mathrm{V}',
                      ),
                    ],
                  ),
                ),
              );
            }),
          if (hasL)
            ...indAfter.entries.map((e) {
              final iNow = (e.value as num).toDouble();
              final safe = e.key.replaceAll('_', r'\_');
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: _stepDecoration(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${e.key}  →  I_L[k] stored as I_L[k−1] for next step',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      _latexBlock(
                        'I_{$safe}[k] = ${_fmtMVal(iNow)}\\,\\mathrm{A}',
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ],
    );
  }

  Widget _transientMatrixSnapshot(Map data) {
    final nodes = (data['nodes'] as List?)?.cast<String>() ?? [];
    final gnd = data['gnd']?.toString() ?? 'GND';
    final dt = (data['dt'] as num?)?.toDouble() ?? 0.0;
    final rawG = data['G'] as List?;
    final hasVCCS = data['hasVCCS'] as bool? ?? false;
    final hasVCVS = data['hasVCVS'] as bool? ?? false;
    final hasOpamp = data['hasOpamp'] as bool? ?? false;

    if (nodes.isEmpty || rawG == null) return _mono('(no matrix data)');

    final N = nodes.length;
    final G = List.generate(N, (i) {
      final row = rawG[i] as List;
      return List.generate(N, (j) => (row[j] as num).toDouble());
    });

    const ts = TextStyle(fontSize: 11, fontFamily: 'monospace');
    const th = TextStyle(fontSize: 11, fontWeight: FontWeight.w600);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Theory recap ────────────────────────────────────────────────
        const Text(
          '1. Nodal Conductance Submatrix G',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        const Text(
          'Each passive element stamps its equivalent conductance into G. '
          'For a two-terminal element between nodes i and j:',
          style: TextStyle(fontSize: 13, color: Colors.black87),
        ),
        const SizedBox(height: 6),
        _latexBlock(
          r'\begin{aligned}'
          r'G_{ii}&\leftarrow G_{ii}+G_{\mathrm{eq}}\\'
          r'G_{jj}&\leftarrow G_{jj}+G_{\mathrm{eq}}\\'
          r'G_{ij}&\leftarrow G_{ij}-G_{\mathrm{eq}}\\'
          r'G_{ji}&\leftarrow G_{ji}-G_{\mathrm{eq}}'
          r'\end{aligned}',
        ),
        const SizedBox(height: 6),
        Text(
          'GND node "$gnd" is eliminated (row/col removed).  Δt = ${_engFmt(dt)} s',
          style: const TextStyle(fontSize: 12, color: Colors.black54),
        ),

        const SizedBox(height: 14),

        // ── VCCS stamping ────────────────────────────────────────────────
        if (hasVCCS) ...[
          const Text(
            '1b. VCCS Stamping (Voltage-Controlled Current Source)',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(height: 6),
          const Text(
            'A VCCS with transconductance gm drives current from out+ to out− '
            'proportional to the voltage across ctrl+/ctrl−. '
            'It stamps four off-diagonal entries (no diagonal contribution):',
            style: TextStyle(fontSize: 13, color: Colors.black87),
          ),
          const SizedBox(height: 6),
          _latexBlock(
            r'\begin{aligned}'
            r'G_{\mathrm{out+,ctrl+}}&\leftarrow G_{\mathrm{out+,ctrl+}}+g_m\\'
            r'G_{\mathrm{out-,ctrl-}}&\leftarrow G_{\mathrm{out-,ctrl-}}+g_m\\'
            r'G_{\mathrm{out+,ctrl-}}&\leftarrow G_{\mathrm{out+,ctrl-}}-g_m\\'
            r'G_{\mathrm{out-,ctrl+}}&\leftarrow G_{\mathrm{out-,ctrl+}}-g_m'
            r'\end{aligned}',
          ),
          const SizedBox(height: 6),
          const Text(
            'gm has units of Siemens (S).  '
            'GND rows/cols are dropped before solving.',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),

          const SizedBox(height: 14),

          // ── VCVS stamping ────────────────────────────────────────────────
        ],

        if (hasVCVS) ...[
          const Text(
            '1c. VCVS Stamping (Voltage-Controlled Voltage Source)',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(height: 6),
          const Text(
            'A VCVS enforces V_out+ − V_out− = μ·(V_ctrl+ − V_ctrl−). '
            'It cannot be stamped as a conductance alone — it introduces an auxiliary '
            'branch-current unknown jk and extends the MNA system by one row and one column:',
            style: TextStyle(fontSize: 13, color: Colors.black87),
          ),
          const SizedBox(height: 6),
          _latexBlock(
            r'\text{KCL at out+:}\quad G_{\mathrm{out+,}j_k}\mathrel{+}=+1'
            r'\qquad\text{KCL at out-:}\quad G_{\mathrm{out-,}j_k}\mathrel{+}=-1',
          ),
          const SizedBox(height: 6),
          _latexBlock(
            r'\begin{aligned}'
            r'G_{j_k,\mathrm{out+}}&\leftarrow G_{j_k,\mathrm{out+}}+1\\'
            r'G_{j_k,\mathrm{out-}}&\leftarrow G_{j_k,\mathrm{out-}}-1\\'
            r'G_{j_k,\mathrm{ctrl+}}&\leftarrow G_{j_k,\mathrm{ctrl+}}-\mu\\'
            r'G_{j_k,\mathrm{ctrl-}}&\leftarrow G_{j_k,\mathrm{ctrl-}}+\mu'
            r'\end{aligned}',
          ),
          const SizedBox(height: 6),
          const Text(
            'μ is dimensionless (V/V). The constraint row enforces the voltage gain; '
            'GND rows/cols and the jk column corresponding to GND-connected pins are dropped.',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),

          const SizedBox(height: 14),

          // ── Numeric G matrix ────────────────────────────────────────────
        ],

        if (hasOpamp) ...[
          const Text(
            '1d. Op-Amp Stamping (Ideal/High-Gain VCVS)',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(height: 6),
          const Text(
            'An op-amp (V_out = A·(V+ − V−)) is stamped exactly like a VCVS '
            'with out+ = Vout, out− = GND, ctrl+ = V+, ctrl− = V−, μ = A. '
            'One extra row/column is added for the output current j_opamp:',
            style: TextStyle(fontSize: 13, color: Colors.black87),
          ),
          const SizedBox(height: 6),
          _latexBlock(
            r'\text{KCL at }V_{\mathrm{out}}:\quad G_{V_{\mathrm{out}},\,j}\mathrel{+}=+1',
          ),
          const SizedBox(height: 6),
          _latexBlock(
            r'\begin{aligned}'
            r'\text{Constraint row }j:\quad'
            r'G_{j,V_{\mathrm{out}}}&\leftarrow G_{j,V_{\mathrm{out}}}+1\\'
            r'G_{j,V_+}&\leftarrow G_{j,V_+}-A\\'
            r'G_{j,V_-}&\leftarrow G_{j,V_-}+A'
            r'\end{aligned}',
          ),
          const SizedBox(height: 6),
          const Text(
            'For an ideal op-amp (A → ∞) the constraint simplifies to '
            'G[j, V+] += 1, G[j, V−] −= 1, enforcing the virtual-short V+ = V−. '
            'GND rows/cols are dropped before solving.',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const SizedBox(height: 14),
        ],

        const Text(
          '2. Numeric Submatrix G  (units: S)',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),

        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 26,
            dataRowMinHeight: 22,
            dataRowMaxHeight: 26,
            columnSpacing: 10,
            columns: [
              const DataColumn(label: Text('', style: th)),
              ...nodes.map((n) => DataColumn(label: Text(n, style: th))),
            ],
            rows: List.generate(N, (i) {
              return DataRow(
                cells: [
                  DataCell(Text(nodes[i], style: th)),
                  ...List.generate(N, (j) {
                    final v = G[i][j];
                    final s = v == 0.0 ? '0' : _engFmt(v);
                    final color = i == j
                        ? Colors.blue.shade700
                        : (v < 0 ? Colors.red.shade700 : Colors.black87);
                    return DataCell(Text(s, style: ts.copyWith(color: color)));
                  }),
                ],
              );
            }),
          ),
        ),

        const SizedBox(height: 10),
        const Text(
          'Diagonal entries (blue) = sum of all conductances at that node.\n'
          'Off-diagonal entries (red) = negative coupling conductance between nodes.',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
      ],
    );
  }

  Widget _transientRcReference(Map data) {
    // ── Not-applicable path ──────────────────────────────────────────────
    final valid = data['valid'] as bool? ?? true;
    if (!valid) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Conditions for RC Step Reference check:',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 4),
          const Text(
            '  • Exactly one capacitor\n'
            '  • One or more resistors\n'
            '  • No inductors\n'
            '  • Step waveform',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFFB74D)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline,
                  size: 16,
                  color: Color(0xFFE65100),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    data['reason']?.toString() ?? 'Conditions not met.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFBF360C),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    // ── Valid path ───────────────────────────────────────────────────────
    final R = (data['R'] as num?)?.toDouble() ?? 0.0;
    final C = (data['C'] as num?)?.toDouble() ?? 0.0;
    final tau = (data['tau'] as num?)?.toDouble() ?? 1.0;
    final vInf = (data['vInf'] as num?)?.toDouble() ?? 0.0;
    final tStop = (data['tStop'] as num?)?.toDouble() ?? 0.0;
    final dt = (data['dt'] as num?)?.toDouble() ?? 0.0;
    final theoMaxErr = (data['theoMaxErr'] as num?)?.toDouble() ?? 0.0;
    final cName = data['cName']?.toString() ?? 'C';
    final rNames =
        (data['rNames'] as List?)?.map((e) => e.toString()).toList() ?? [];
    final samples = (data['samples'] as List?) ?? [];
    final maxAbsErr = (data['maxAbsErr'] as num?)?.toDouble() ?? 0.0;
    final maxRelErrPct = (data['maxRelErrPct'] as num?)?.toDouble() ?? 0.0;
    final tauRatio = tau > 0 ? tStop / tau : 0.0;
    final dtOverTau = tau > 0 ? dt / tau : 0.0;

    const ts = TextStyle(fontSize: 11, fontFamily: 'monospace');
    const th = TextStyle(fontSize: 11, fontWeight: FontWeight.w600);

    final settled = tauRatio >= 5.0;
    final badgeColor = settled
        ? const Color(0xFFE8F5E9)
        : const Color(0xFFFFF8E1);
    final badgeBorder = settled
        ? const Color(0xFF81C784)
        : const Color(0xFFFFD54F);
    final badgeText = settled
        ? const Color(0xFF2E7D32)
        : const Color(0xFF5D4037);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 1. Analytical solution ──────────────────────────────────────
        const Text(
          '1. Analytical Solution (Series RC, Step Input)',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        const Text(
          'For a step V∞ applied at t = 0 to a series R–C circuit '
          '(capacitor initially uncharged):',
          style: TextStyle(fontSize: 13, color: Colors.black87),
        ),
        const SizedBox(height: 6),
        _latexBlock(
          r'V_C(t) = V_\infty\!\left(1 - e^{-t/\tau}\right),'
          r'\qquad \tau = R_{\mathrm{eq}}\,C',
        ),
        const SizedBox(height: 6),
        _latexBlock(r'I(t) = \frac{V_\infty}{R_{\mathrm{eq}}}\,e^{-t/\tau}'),

        const SizedBox(height: 14),

        // ── 2. Circuit parameters ───────────────────────────────────────
        const Text(
          '2. Circuit Parameters',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _trRow(
                'R_eq',
                '${_engFmt(R)} Ω'
                    '  [${rNames.join(' + ')} in series]',
              ),
              _trRow('C', '${_engFmt(C)} F  [$cName]'),
              _trRow('τ = R·C', '${_engFmt(tau)} s'),
              _trRow('V∞ (step)', '${_engFmt(vInf)} V'),
              _trRow('t_stop / τ', tauRatio.toDisplay()),
              _trRow('Δt / τ', dtOverTau.toDisplayScientific()),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // τ-coverage badge
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: badgeColor,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: badgeBorder),
          ),
          child: Text(
            settled
                ? 'tStop = ${tauRatio.toDisplay()} τ — '
                      'fully settled (≥ 99.3 % of V∞ reached).'
                : 'tStop = ${tauRatio.toDisplay()} τ — '
                      'simulation ends before settling; '
                      '${(100.0 * (1.0 - (tau > 0 ? exp(-tauRatio) : 1.0))).toDisplay()} % '
                      'of V∞ reached at t_stop.',
            style: TextStyle(fontSize: 12, color: badgeText),
          ),
        ),

        const SizedBox(height: 14),

        // ── 3. Simulation vs exact table ────────────────────────────────
        const Text(
          '3. Simulation vs Exact Comparison',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),

        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 26,
            dataRowMinHeight: 22,
            dataRowMaxHeight: 26,
            columnSpacing: 14,
            columns: const [
              DataColumn(label: Text('t', style: th)),
              DataColumn(label: Text('t / τ', style: th)),
              DataColumn(label: Text('V_sim (V)', style: th)),
              DataColumn(label: Text('V_exact (V)', style: th)),
              DataColumn(label: Text('ε (V)', style: th)),
              DataColumn(label: Text('ε %', style: th)),
            ],
            rows: samples.map<DataRow>((raw) {
              final m = raw as Map;
              final t = (m['t'] as num).toDouble();
              final vSim = (m['vSim'] as num).toDouble();
              final vExact = (m['vExact'] as num).toDouble();
              final err = (m['err'] as num).toDouble();
              final relPct = m['relPct'] != null
                  ? (m['relPct'] as num).toDouble()
                  : null;
              final tOverTau = tau > 0 ? t / tau : 0.0;
              final ok = err.abs() <= theoMaxErr * 2;
              final errColor = ok
                  ? Colors.green.shade700
                  : Colors.orange.shade800;
              return DataRow(
                cells: [
                  DataCell(Text('${_engFmt(t)} s', style: ts)),
                  DataCell(Text(tOverTau.toDisplay(), style: ts)),
                  DataCell(Text(_engFmt(vSim), style: ts)),
                  DataCell(Text(_engFmt(vExact), style: ts)),
                  DataCell(
                    Text(_engFmt(err), style: ts.copyWith(color: errColor)),
                  ),
                  DataCell(
                    Text(
                      relPct != null ? '${relPct.toDisplay()} %' : '—',
                      style: ts.copyWith(
                        color: relPct != null ? errColor : Colors.black54,
                      ),
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ),

        const SizedBox(height: 10),

        // ── 4. Error summary ────────────────────────────────────────────
        const Text(
          '4. Error Summary',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _trRow('Max |ε|  (simulated)', '${_engFmt(maxAbsErr)} V'),
              _trRow('Max ε %  (simulated)', '${maxRelErrPct.toDisplay()} %'),
              _trRow(
                'Theoretical bound',
                '≈ ${_engFmt(theoMaxErr)} V   '
                    '(= V∞·Δt / 2τ  for Backward-Euler)',
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Backward-Euler global error ∝ Δt/τ.  '
          'Halving Δt halves the error; doubling C or R also halves it '
          '(longer τ makes the same Δt relatively smaller).',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
      ],
    );
  }

  Widget _transientRlcReference(Map data) {
    final valid = data['valid'] as bool? ?? true;
    if (!valid) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Conditions for RLC Step Reference check:',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 4),
          const Text(
            '  - Exactly one resistor\n'
            '  - Exactly one inductor\n'
            '  - Exactly one capacitor\n'
            '  - Simple series chain from input to ground\n'
            '  - Step waveform',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFFB74D)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline,
                  size: 16,
                  color: Color(0xFFE65100),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    data['reason']?.toString() ?? 'Conditions not met.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFBF360C),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final r = (data['R'] as num?)?.toDouble() ?? 0.0;
    final l = (data['L'] as num?)?.toDouble() ?? 0.0;
    final c = (data['C'] as num?)?.toDouble() ?? 0.0;
    final omega0 = (data['omega0'] as num?)?.toDouble() ?? 0.0;
    final alpha = (data['alpha'] as num?)?.toDouble() ?? 0.0;
    final zeta = (data['zeta'] as num?)?.toDouble() ?? 0.0;
    final omegaD = (data['omegaD'] as num?)?.toDouble() ?? 0.0;
    final td = (data['Td'] as num?)?.toDouble();
    final dampingType = data['dampingType']?.toString() ?? '';
    final expected = data['expectedPhenomenon']?.toString() ?? '';
    final rName = data['rName']?.toString() ?? 'R';
    final lName = data['lName']?.toString() ?? 'L';
    final cName = data['cName']?.toString() ?? 'C';

    final isUnder = zeta < 1.0;
    final badgeColor = isUnder
        ? const Color(0xFFE3F2FD)
        : const Color(0xFFE8F5E9);
    final badgeBorder = isUnder
        ? const Color(0xFF64B5F6)
        : const Color(0xFF81C784);
    final badgeText = isUnder
        ? const Color(0xFF0D47A1)
        : const Color(0xFF2E7D32);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '1. Series RLC Step Reference',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        const Text(
          'For a simple series R-L-C circuit, the damping behavior is determined by:',
          style: TextStyle(fontSize: 13, color: Colors.black87),
        ),
        const SizedBox(height: 6),
        _latexBlock(
          r'\omega_0=\frac{1}{\sqrt{LC}},\quad '
          r'\alpha=\frac{R}{2L},\quad '
          r'\zeta=\frac{\alpha}{\omega_0}',
        ),
        const SizedBox(height: 6),
        _latexBlock(r'\omega_d=\sqrt{\omega_0^2-\alpha^2}\quad(\zeta<1)'),
        const SizedBox(height: 14),
        const Text(
          '2. Circuit Parameters',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _trRow('R', '${_engFmt(r)} Ohm  [$rName]'),
              _trRow('L', '${_engFmt(l)} H  [$lName]'),
              _trRow('C', '${_engFmt(c)} F  [$cName]'),
              _trRow('omega0', '${_engFmt(omega0)} rad/s'),
              _trRow('alpha', '${_engFmt(alpha)} 1/s'),
              _trRow('zeta', zeta.toDisplay()),
              _trRow('omega_d', isUnder ? '${_engFmt(omegaD)} rad/s' : 'N/A'),
              if (isUnder && td != null) _trRow('Td', '${_engFmt(td)} s'),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: badgeColor,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: badgeBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Damping type: $dampingType',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: badgeText,
                ),
              ),
              const SizedBox(height: 4),
              Text(expected, style: TextStyle(fontSize: 12, color: badgeText)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _transientOpampReference(Map data) {
    final valid = data['valid'] as bool? ?? true;
    if (!valid) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Conditions for Op-Amp Reference check:',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 4),
          const Text(
            '  • Exactly one op-amp\n'
            '  • DC or step waveform\n'
            '  • Recognized topology (inverting / non-inverting / follower)',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFFB74D)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline,
                  size: 16,
                  color: Color(0xFFE65100),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    data['reason']?.toString() ?? 'Conditions not met.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFBF360C),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final opampName = data['opampName']?.toString() ?? 'U?';
    final topology = data['topology']?.toString() ?? 'Unknown';
    final gainTheo = (data['gainTheo'] as num?)?.toDouble() ?? 0.0;
    final vInFinal = (data['vInFinal'] as num?)?.toDouble() ?? 0.0;
    final vPlusFinal = (data['vPlusFinal'] as num?)?.toDouble() ?? 0.0;
    final vMinusFinal = (data['vMinusFinal'] as num?)?.toDouble() ?? 0.0;
    final vOutFinal = (data['vOutFinal'] as num?)?.toDouble() ?? 0.0;
    final vOutExpected = (data['vOutExpected'] as num?)?.toDouble() ?? 0.0;
    final virtualShortErr =
        (data['virtualShortErr'] as num?)?.toDouble() ?? 0.0;
    final absError = (data['absError'] as num?)?.toDouble() ?? 0.0;
    final relErrPct = (data['relErrPct'] as num?)?.toDouble();
    final opampGainA = (data['opampGainA'] as num?)?.toDouble() ?? 1e6;
    final opampI = (data['opampCurrentFinal'] as num?)?.toDouble();
    final iKey = data['iKey']?.toString() ?? 'I($opampName)';
    final rfName = data['rfName']?.toString();
    final rfVal = (data['rfVal'] as num?)?.toDouble();
    final rinName = data['rinName']?.toString();
    final rinVal = (data['rinVal'] as num?)?.toDouble();
    data['rgName']?.toString();
    final rgVal = (data['rgVal'] as num?)?.toDouble();
    final r3Name = data['r3Name']?.toString();
    final r3Val = (data['r3Val'] as num?)?.toDouble();
    final r4Name = data['r4Name']?.toString();
    final r4Val = (data['r4Val'] as num?)?.toDouble();
    final vpos = (data['vpos'] as num?)?.toDouble();
    final vneg = (data['vneg'] as num?)?.toDouble();
    final vOutPeak = (data['vOutPeak'] as num?)?.toDouble() ?? 0.0;
    final saturated = data['saturated'] as bool? ?? false;
    final satHigh = data['saturatedHigh'] as bool? ?? false;
    final satLow = data['saturatedLow'] as bool? ?? false;

    // ── topology-specific strings ─────────────────────────────────────────
    final String gainLatex;
    final String gainDescription;
    final String voutSectionTitle;
    final String vinLabel;
    final String outputCurrentDesc;

    switch (topology) {
      case 'Difference Amplifier':
        // Vout = R4/(R3+R4)·(1+Rf/R1)·V2 − (Rf/R1)·V1
        gainLatex =
            (rfVal != null && rinVal != null && r3Val != null && r4Val != null)
            ? r'V_{out}=\frac{' +
                  _engFmt(r4Val) +
                  r'}{' +
                  _engFmt(r3Val) +
                  '+' +
                  _engFmt(r4Val) +
                  r'}\!\left(1+\frac{' +
                  _engFmt(rfVal) +
                  r'}{' +
                  _engFmt(rinVal) +
                  r'}\right)V_2-\frac{' +
                  _engFmt(rfVal) +
                  r'}{' +
                  _engFmt(rinVal) +
                  r'}V_1'
            : r'V_{out}=\frac{R_4}{R_3+R_4}\!\left(1+\frac{R_f}{R_1}\right)V_2-\frac{R_f}{R_1}\,V_1';
        gainDescription =
            '差分放大器：V+ 通过 ${r3Name ?? 'R3'}/${r4Name ?? 'R4'} 分压接 V2，'
            'V− 经 ${rinName ?? 'R1'} 接 V1 并经 ${rfName ?? 'Rf'} 负反馈。'
            '虚短使 V− ≈ V+，KCL 于 V− 推导。当四电阻相等时 Vout = V2 − V1。';
        voutSectionTitle = '2. 输出电压验证  Vout ≈ f(V1, V2)';
        vinLabel = 'V1（输入1，末步）';
        outputCurrentDesc =
            '负载电流由运放输出支路提供；V1 通过 ${rinName ?? 'R1'} 注入虚地，'
            'V2 通过 ${r3Name ?? 'R3'}/${r4Name ?? 'R4'} 分压后驱动 V+。';
        break;
      case 'Inverting Summer':
        gainLatex =
            r'V_{out}=-R_f\!\left(\frac{V_1}{R_1}+\frac{V_2}{R_2}+\cdots\right)';
        gainDescription =
            '多输入加权求和电路：V+ = GND，虚地使 V− ≈ 0，'
            'KCL 于虚地节点：Vout = −Rf × (V1/R1 + V2/R2 + …)。'
            '此拓扑无单一 Av = Vout/Vin。';
        voutSectionTitle = '2. 输出电压验证  Vout ≈ −Rf×Σ(Vi/Ri)';
        vinLabel = 'Vin1（第一输入，末步）';
        outputCurrentDesc =
            '各输入电流经虚地汇聚后全部由运放输出支路吸收；'
            '输入端 V+ 接地，V− 虚地。';
        break;
      case 'Voltage Follower':
        gainLatex = r'A_v = 1,\quad V_{\mathrm{out}} = V_{\mathrm{in}}';
        gainDescription =
            '理想运放假设：输入阻抗无穷大，开环增益无穷大，闭环后 V+ ≈ V−，'
            '故输出电压完全跟随 V+ 处的输入电压。';
        voutSectionTitle = '2. 输出电压验证  Vout ≈ Vin';
        vinLabel = 'Vin = V+ (末步)';
        outputCurrentDesc =
            '负载电流全部由运放输出支路（VCVS 支路电流 j）提供，'
            '输入端几乎不汲取电流，实现阻抗隔离。';
        break;
      case 'Non-inverting Amplifier':
        gainLatex = (rfVal != null && rgVal != null)
            ? r'A_v = 1+\frac{R_f}{R_g} = 1+\frac{' +
                  _engFmt(rfVal) +
                  r'}{' +
                  _engFmt(rgVal) +
                  r'} = ' +
                  gainTheo.toDisplay()
            : r'A_v = 1+\frac{R_f}{R_g} = ' + gainTheo.toDisplay();
        gainDescription =
            '理想运放闭环：V− ≈ V+，KCL 于 V− 节点得 '
            'Vout × Rg/(Rf+Rg) = Vin，解得 Vout = (1+Rf/Rg)·Vin。';
        voutSectionTitle = '2. 输出电压验证  Vout ≈ Av · Vin';
        vinLabel = 'Vin = V+ (末步)';
        outputCurrentDesc =
            '负载电流由运放输出支路提供；输入端阻抗极高，'
            'V+ 引脚几乎不汲取电流，Rg/Rf 分压网络电流远小于负载电流。';
        break;
      case 'Inverting Amplifier':
        gainLatex = (rfVal != null && rinVal != null)
            ? r'A_v = -\frac{R_f}{R_{\mathrm{in}}} = -\frac{' +
                  _engFmt(rfVal) +
                  r'}{' +
                  _engFmt(rinVal) +
                  r'} = ' +
                  gainTheo.toDisplay()
            : r'A_v = -\frac{R_f}{R_{\mathrm{in}}} = ' + gainTheo.toDisplay();
        gainDescription =
            '理想运放闭环：V+ = GND，负反馈使 V− ≈ 0（虚地），'
            'KCL 于虚地：Vin/Rin = −Vout/Rf，解得 Vout = −(Rf/Rin)·Vin。';
        voutSectionTitle = '2. 输出电压验证  Vout ≈ Av · Vin';
        vinLabel = 'Vin（输入节点，末步）';
        outputCurrentDesc =
            '负载电流由运放输出支路提供；同时 Rin 上有输入电流 Vin/Rin，'
            '经虚地流向 Rf，最终由运放支路吸收。';
        break;
      default:
        gainLatex = r'A_v = ' + gainTheo.toDisplay();
        gainDescription = '拓扑未识别，无法给出标准增益推导。';
        voutSectionTitle = '2. 输出电压验证';
        vinLabel = 'Vin (末步)';
        outputCurrentDesc = '运放输出支路电流 j 由 MNA 解得。';
    }

    Widget badge(bool ok, String passMsg, String warnMsg) => Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: ok ? const Color(0xFFE8F5E9) : const Color(0xFFFFF8E1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: ok ? const Color(0xFF81C784) : const Color(0xFFFFD54F),
        ),
      ),
      child: Text(
        ok ? passMsg : warnMsg,
        style: TextStyle(
          fontSize: 12,
          color: ok ? const Color(0xFF2E7D32) : const Color(0xFF5D4037),
        ),
      ),
    );

    final String outputFormulaLabel;
    switch (topology) {
      case 'Non-inverting Amplifier':
        outputFormulaLabel = '= (1 + Rf/Rg) × Vin';
        break;
      case 'Inverting Amplifier':
        outputFormulaLabel = '= −(Rf/Rin) × Vin';
        break;
      case 'Inverting Summer':
        outputFormulaLabel = '= −Rf×Σ(Vi/Ri)';
        break;
      case 'Voltage Follower':
        outputFormulaLabel = '= Vin';
        break;
      case 'Difference Amplifier':
        outputFormulaLabel = '= R4/(R3+R4)·(1+Rf/R1)·V2 − (Rf/R1)·V1';
        break;
      default:
        outputFormulaLabel = '= Av × Vin';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 1. Gain formula ───────────────────────────────────────────────
        Text(
          (topology == 'Inverting Summer' || topology == 'Difference Amplifier')
              ? '1. 闭环关系推导  Closed-Loop Relation'
              : '1. 闭环增益推导  Closed-Loop Gain',
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        _latexBlock(gainLatex),
        const SizedBox(height: 4),
        Text(
          gainDescription,
          style: const TextStyle(fontSize: 12, color: Colors.black54),
        ),

        const SizedBox(height: 14),

        // ── 2. Vout verification ──────────────────────────────────────────
        Text(
          voutSectionTitle,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if ((topology == 'Inverting Summer' ||
                      topology == 'Difference Amplifier') &&
                  data['inputSamples'] is Map) ...[
                ...((data['inputSamples'] as Map).entries
                    .toList()
                    .asMap()
                    .entries
                    .map((me) {
                      final idx = me.key + 1;
                      final e = me.value;
                      final v = (e.value as num).toDouble();
                      // Difference Amplifier stores 'V1'/'V2' as keys; Summer stores raw node names.
                      final label = topology == 'Difference Amplifier'
                          ? '${e.key}（末步）'
                          : 'Vin$idx（末步）';
                      return _trRow(label, '${_engFmt(v)} V');
                    })),
              ] else
                _trRow(vinLabel, '${_engFmt(vInFinal)} V'),
              if (data['railClamped'] == true) ...[
                _trRow(
                  '线性理论 Vout',
                  '${_engFmt((data['vOutLinearExpected'] as num?)?.toDouble() ?? 0.0)} V'
                      '  ($outputFormulaLabel)',
                ),
                _trRow('钳位期望 Vout', '${_engFmt(vOutExpected)} V'),
              ] else
                _trRow(
                  'Vout 理论值',
                  '${_engFmt(vOutExpected)} V'
                      '  ($outputFormulaLabel)',
                ),
              _trRow('Vout 仿真值', '${_engFmt(vOutFinal)} V'),
              _trRow('|ε|', '${_engFmt(absError)} V'),
              if (relErrPct != null && relErrPct.isFinite)
                _trRow('ε %', '${relErrPct.toDisplay()} %'),
            ],
          ),
        ),
        const SizedBox(height: 6),
        _latexBlock(
          r'\varepsilon = \frac{|V_{\mathrm{out,sim}} - V_{\mathrm{out,theo}}|}'
          r'{|V_{\mathrm{out,theo}}|} = '
          '${relErrPct != null && relErrPct.isFinite ? '${relErrPct.toDisplay()}\\ \\%' : r'\text{N/A}'}',
        ),
        const SizedBox(height: 6),
        badge(
          relErrPct != null && relErrPct.isFinite
              ? relErrPct < 1.0
              : absError < 1e-4,
          'PASS — 相对误差 < 1 %，ε = ${relErrPct?.toDisplay() ?? '—'} %。',
          'WARN — 相对误差 = ${relErrPct?.toDisplay() ?? '—'} %，'
              '请检查仿真步长或电路连接。',
        ),

        const SizedBox(height: 14),

        // ── 4. Virtual short error ────────────────────────────────────────
        const Text(
          '3. 虚短与 VCVS 一致性检查  Virtual Short / VCVS Check',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        const Text(
          '有限开环增益 A 的 VCVS 模型满足 Vout = A·(V+−V−)，'
          '故理论虚短误差为 |Vout|/A。'
          '实测值与预测值吻合说明仿真正确执行了 VCVS 约束。',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
        const SizedBox(height: 8),
        () {
          final bool railClamped = data['railClamped'] == true;

          if (railClamped) {
            final clampedTo = (data['clampedTo'] as num?)?.toDouble();

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: _stepDecoration(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _trRow('状态', 'Rail-clamped / Saturated'),
                      _trRow('开环增益 A', _engFmt(opampGainA)),
                      _trRow('V+ (末步)', '${_engFmt(vPlusFinal)} V'),
                      _trRow('V− (末步)', '${_engFmt(vMinusFinal)} V'),
                      _trRow('实测 |V+−V−|', '${_engFmt(virtualShortErr)} V'),
                      if (clampedTo != null)
                        _trRow('钳位输出', '${_engFmt(clampedTo)} V'),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF7ED),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFDBA74)),
                  ),
                  child: const Text(
                    'SAT — 运放已经进入供电轨饱和区，此时 Vout 由供电轨决定，'
                    '不再满足线性闭环虚短条件，所以不进行 |V+−V−| ≈ |Vout|/A 判断。',
                    style: TextStyle(
                      fontSize: 13,
                      color: Color(0xFFC2410C),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            );
          }

          final predicted = vOutFinal.abs() / opampGainA;
          final vsOk = predicted > 0
              ? (virtualShortErr / predicted - 1.0).abs() < 0.1
              : virtualShortErr < 1e-9;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: _stepDecoration(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _trRow('开环增益 A', _engFmt(opampGainA)),
                    _trRow('V+ (末步)', '${_engFmt(vPlusFinal)} V'),
                    _trRow('V− (末步)', '${_engFmt(vMinusFinal)} V'),
                    _trRow('实测 |V+−V−|', '${_engFmt(virtualShortErr)} V'),
                    _trRow('预测 |Vout|/A', '${_engFmt(predicted)} V'),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              _latexBlock(
                r'|V_+ - V_-|_{\rm sim} = '
                '${_engFmt(virtualShortErr)}'
                r'\,\mathrm{V},\quad\frac{|V_{\rm out}|}{A} = '
                '${_engFmt(predicted)}'
                r'\,\mathrm{V}',
              ),
              const SizedBox(height: 6),
              badge(
                vsOk,
                'PASS — 实测虚短误差与 |Vout|/A 吻合（误差 < 10 %），VCVS 约束正确。',
                'WARN — 实测虚短误差偏离预测值，'
                    '实测 ${_engFmt(virtualShortErr)} V vs 预测 ${_engFmt(predicted)} V。',
              ),
            ],
          );
        }(),

        const SizedBox(height: 14),

        // ── 5. Output branch current ──────────────────────────────────────
        // ── 5. Supply-rail saturation warning ────────────────────────────
        const Text(
          '4. 供电轨饱和检查  Supply-Rail Check',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        const Text(
          '理想 VCVS 模型输出无限制，但真实运放受正负供电轨约束。'
          '若仿真输出峰值超过供电轨，说明实际电路会进入饱和——'
          '此处仅给出警告，不修改仿真结果。',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _trRow('V+ 供电轨', vpos != null ? '${_engFmt(vpos)} V' : '未设置'),
              _trRow('V− 供电轨', vneg != null ? '${_engFmt(vneg)} V' : '未设置'),
              _trRow('Vout 峰值', '${_engFmt(vOutPeak)} V'),
              if (satHigh && vpos != null)
                _trRow(
                  '超出 V+ 轨',
                  '${_engFmt(vOutPeak)} V > ${_engFmt(vpos)} V',
                ),
              if (satLow && vneg != null)
                _trRow(
                  '低于 V− 轨',
                  '${_engFmt(vOutPeak)} V < ${_engFmt(vneg)} V',
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        if (vpos == null && vneg == null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF5F5F5),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFBDBDBD)),
            ),
            child: const Text(
              'INFO — 运放元件未设置 vpos / vneg，跳过供电轨检查。',
              style: TextStyle(fontSize: 12, color: Color(0xFF616161)),
            ),
          )
        else
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: saturated
                  ? const Color(0xFFFFEBEE)
                  : const Color(0xFFE8F5E9),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: saturated
                    ? const Color(0xFFEF9A9A)
                    : const Color(0xFF81C784),
              ),
            ),
            child: Text(
              saturated
                  ? 'SAT — 输出峰值 ${_engFmt(vOutPeak)} V '
                        '超出供电轨（V+ = ${vpos != null ? _engFmt(vpos) : "—"} V，'
                        'V− = ${vneg != null ? _engFmt(vneg) : "—"} V）。'
                        '真实运放此时已饱和，仿真结果仅供参考。'
                  : 'OK — 输出峰值 ${_engFmt(vOutPeak)} V '
                        '在供电轨范围内（V− = ${vneg != null ? _engFmt(vneg) : "—"} V，'
                        'V+ = ${vpos != null ? _engFmt(vpos) : "—"} V）。',
              style: TextStyle(
                fontSize: 12,
                color: saturated
                    ? const Color(0xFFC62828)
                    : const Color(0xFF2E7D32),
              ),
            ),
          ),

        const SizedBox(height: 14),

        // ── 6. Output branch current ──────────────────────────────────────
        const Text(
          '5. 输出电流  由运放支路提供',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        Text(
          outputCurrentDesc,
          style: const TextStyle(fontSize: 12, color: Colors.black54),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _trRow('支路电流键', iKey),
              _trRow(
                'I(运放) 末步',
                (opampI == null || opampI.isNaN) ? '—' : '${_engFmt(opampI)} A',
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── Unified dispatcher ────────────────────────────────────────────────────
  Widget _transientSourceReference(Map data) {
    final bool valid = data['valid'] as bool? ?? true;
    final String wt = data['waveformType']?.toString() ?? '';

    if (!valid) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Conditions for ${wt.isEmpty ? 'Source' : wt[0].toUpperCase() + wt.substring(1)} Reference:',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 4),
          const Text(
            '  • Transient simulation must have been run\n'
            '  • Source waveform must be step, sine, square, pulse, or ramp',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFFB74D)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline,
                  size: 16,
                  color: Color(0xFFE65100),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    data['reason']?.toString() ?? 'Conditions not met.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFBF360C),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    switch (wt) {
      case 'step':
        return _transientStepReference(data);
      case 'sine':
        return _transientSineReference(data);
      case 'pulse':
        return _transientPulseReference(data);
      case 'square':
        return _transientSquareReference(data);
      case 'ramp':
        return _transientRampReference(data);
      default:
        return _mono('No reference renderer for waveform type "$wt".');
    }
  }

  // ── Step waveform reference ───────────────────────────────────────────────
  Widget _transientStepReference(Map data) {
    final double amp = (data['amplitude'] as num?)?.toDouble() ?? 0.0;
    final double off = (data['offset'] as num?)?.toDouble() ?? 0.0;
    final double vBefore = (data['vBefore'] as num?)?.toDouble() ?? 0.0;
    final double vAfter = (data['vAfter'] as num?)?.toDouble() ?? 0.0;
    final double stepSize = (data['stepSize'] as num?)?.toDouble() ?? 0.0;
    final double tStop = (data['tStop'] as num?)?.toDouble() ?? 0.0;
    final List samples = (data['samples'] as List?) ?? [];

    const ts = TextStyle(fontSize: 11, fontFamily: 'monospace');
    const th = TextStyle(fontSize: 11, fontWeight: FontWeight.w600);
    String fmtS(double v) => '${_engFmt(v)} s';
    String fmtV(double v) => '${_engFmt(v)} V';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 1. Waveform Definition ─────────────────────────────────────
        const Text(
          '1. Waveform Definition',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        _latexBlock(
          r'V(t) = \begin{cases}'
          r' V_{\mathrm{offset}} & t < 0 \\'
          r' V_{\mathrm{offset}} + A & t \geq 0'
          r'\end{cases}',
        ),
        const SizedBox(height: 4),
        const Text(
          'A = step amplitude,   t = 0 is the step instant.',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),

        const SizedBox(height: 14),

        // ── 2. Step Parameters ─────────────────────────────────────────
        const Text(
          '2. Step Parameters',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _trRow('Offset  V_offset', fmtV(off)),
              _trRow('Amplitude  A', fmtV(amp)),
              _trRow('V before step', fmtV(vBefore)),
              _trRow('V after step', fmtV(vAfter)),
              _trRow('Step size  ΔV', fmtV(stepSize)),
              _trRow('t_stop', fmtS(tStop)),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // ── 3. Sample Points ───────────────────────────────────────────
        if (samples.isNotEmpty) ...[
          const Text(
            '3. Sample Points',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowHeight: 26,
              dataRowMinHeight: 22,
              dataRowMaxHeight: 26,
              columnSpacing: 14,
              columns: const [
                DataColumn(label: Text('t', style: th)),
                DataColumn(label: Text('V_expected (V)', style: th)),
              ],
              rows: samples.map<DataRow>((raw) {
                final m = raw as Map;
                final t = (m['t'] as num).toDouble();
                final vExp = (m['vExpected'] as num).toDouble();
                return DataRow(
                  cells: [
                    DataCell(Text(fmtS(t), style: ts)),
                    DataCell(Text(_engFmt(vExp), style: ts)),
                  ],
                );
              }).toList(),
            ),
          ),
        ],
      ],
    );
  }

  // ── Sine waveform reference ───────────────────────────────────────────────
  Widget _transientSineReference(Map data) {
    final double A = (data['amplitude'] as num?)?.toDouble() ?? 0.0;
    final double f = (data['frequency'] as num?)?.toDouble() ?? 0.0;
    final double off = (data['offset'] as num?)?.toDouble() ?? 0.0;
    final double period = (data['period'] as num?)?.toDouble() ?? 0.0;
    final double rmsAC = (data['rmsAC'] as num?)?.toDouble() ?? 0.0;
    final double rmsTotal = (data['rmsTotal'] as num?)?.toDouble() ?? 0.0;
    final double peakPos = (data['peakPos'] as num?)?.toDouble() ?? 0.0;
    final double peakNeg = (data['peakNeg'] as num?)?.toDouble() ?? 0.0;
    final double peakToPeak = (data['peakToPeak'] as num?)?.toDouble() ?? 0.0;
    final double cycles = (data['cycles'] as num?)?.toDouble() ?? 0.0;
    final double tStop = (data['tStop'] as num?)?.toDouble() ?? 0.0;
    final List samples = (data['samples'] as List?) ?? [];

    const ts = TextStyle(fontSize: 11, fontFamily: 'monospace');
    const th = TextStyle(fontSize: 11, fontWeight: FontWeight.w600);
    String fmtS(double v) => '${_engFmt(v)} s';
    String fmtV(double v) => '${_engFmt(v)} V';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 1. Waveform Definition ─────────────────────────────────────
        const Text(
          '1. Waveform Definition',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        _latexBlock(r'V(t) = V_{\mathrm{offset}} + A \cdot \sin(2\pi f t)'),
        const SizedBox(height: 4),
        const Text(
          'A = amplitude,  f = frequency (Hz),  V_offset = DC offset',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),

        const SizedBox(height: 14),

        // ── 2. Sine Parameters ─────────────────────────────────────────
        const Text(
          '2. Sine Parameters',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _trRow('Amplitude  A', fmtV(A)),
              _trRow('Frequency  f', f > 0 ? '${_engFmt(f)} Hz' : '0 (DC)'),
              _trRow('Period  T', f > 0 ? fmtS(period) : '∞'),
              _trRow('DC offset', fmtV(off)),
              _trRow('Peak +  (off + A)', fmtV(peakPos)),
              _trRow('Peak −  (off − A)', fmtV(peakNeg)),
              _trRow('Peak-to-peak  2A', fmtV(peakToPeak)),
              _trRow('t_stop', fmtS(tStop)),
              _trRow('Cycles in sim', cycles.toDisplay()),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // ── 3. Derived Metrics ─────────────────────────────────────────
        const Text(
          '3. Derived Metrics',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        _latexBlock(r'V_{\mathrm{rms,AC}} = \dfrac{A}{\sqrt{2}}'),
        const SizedBox(height: 4),
        _latexBlock(
          r'V_{\mathrm{rms,total}} = \sqrt{V_{\mathrm{offset}}^2 + \dfrac{A^2}{2}}',
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _trRow('RMS  (AC only)', fmtV(rmsAC)),
              _trRow('RMS  (incl. DC)', fmtV(rmsTotal)),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // ── 4. Key Sample Points ───────────────────────────────────────
        if (samples.isNotEmpty) ...[
          const Text(
            '4. Key Sample Points',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowHeight: 26,
              dataRowMinHeight: 22,
              dataRowMaxHeight: 26,
              columnSpacing: 14,
              columns: const [
                DataColumn(label: Text('t', style: th)),
                DataColumn(label: Text('t / T', style: th)),
                DataColumn(label: Text('Feature', style: th)),
                DataColumn(label: Text('V_expected (V)', style: th)),
              ],
              rows: samples.map<DataRow>((raw) {
                final m = raw as Map;
                final t = (m['t'] as num).toDouble();
                final tInP = (m['tInPeriod'] as num?)?.toDouble() ?? 0.0;
                final feat = m['feature']?.toString() ?? '';
                final vExp = (m['vExpected'] as num).toDouble();
                Color featColor = Colors.black87;
                if (feat == 'Peak +') {
                  featColor = Colors.blue.shade700;
                } else if (feat == 'Peak −') {
                  featColor = Colors.red.shade700;
                } else if (feat.startsWith('Zero')) {
                  featColor = Colors.green.shade700;
                }
                return DataRow(
                  cells: [
                    DataCell(Text(fmtS(t), style: ts)),
                    DataCell(Text(f > 0 ? tInP.toDisplay() : '—', style: ts)),
                    DataCell(
                      Text(
                        feat,
                        style: ts.copyWith(
                          color: featColor,
                          fontWeight: feat.isNotEmpty
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                    DataCell(Text(_engFmt(vExp), style: ts)),
                  ],
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            't / T = fractional position within period. '
            'Peak +/− = extrema,  Zero ↑/↓ = rising/falling zero-crossing.',
            style: TextStyle(fontSize: 11, color: Colors.black54),
          ),
        ],
      ],
    );
  }

  Widget _transientPulseReference(Map data) {
    final valid = data['valid'] as bool? ?? true;
    if (!valid) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Conditions for Pulse Source Reference:',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 4),
          const Text(
            '  • Waveform type must be "pulse"\n'
            '  • Transient simulation must have been run',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFFB74D)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline,
                  size: 16,
                  color: Color(0xFFE65100),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    data['reason']?.toString() ?? 'Conditions not met.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFBF360C),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final double lo = (data['low'] as num?)?.toDouble() ?? 0.0;
    final double hi = (data['high'] as num?)?.toDouble() ?? 1.0;
    final double duty = (data['duty'] as num?)?.toDouble() ?? 0.5;
    final double freq = (data['frequency'] as num?)?.toDouble() ?? 0.0;
    final double period = (data['period'] as num?)?.toDouble() ?? 0.0;
    final double pulseWidth = (data['pulseWidth'] as num?)?.toDouble() ?? 0.0;
    final double avgVal = (data['avgValue'] as num?)?.toDouble() ?? 0.0;
    final double rmsVal = (data['rmsValue'] as num?)?.toDouble() ?? 0.0;
    final double cycles = (data['cycles'] as num?)?.toDouble() ?? 0.0;
    final double tStop = (data['tStop'] as num?)?.toDouble() ?? 0.0;
    final List samples = (data['samples'] as List?) ?? [];

    const ts = TextStyle(fontSize: 11, fontFamily: 'monospace');
    const th = TextStyle(fontSize: 11, fontWeight: FontWeight.w600);

    String fmtS(double v) => '${_engFmt(v)} s';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 1. Waveform Definition ───────────────────────────────────────
        const Text(
          '1. Waveform Definition',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        _latexBlock(
          r'V(t) = \begin{cases}'
          r' V_{\mathrm{high}} & \text{if } (t \bmod T) < D \cdot T \\'
          r' V_{\mathrm{low}}  & \text{otherwise}'
          r'\end{cases}',
        ),
        const SizedBox(height: 4),
        const Text(
          'T = 1 / f   (period),   D = duty cycle (0 – 1)',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),

        const SizedBox(height: 14),

        // ── 2. Pulse Parameters ──────────────────────────────────────────
        const Text(
          '2. Pulse Parameters',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _trRow('V_low', '${_engFmt(lo)} V'),
              _trRow('V_high', '${_engFmt(hi)} V'),
              _trRow('Swing', '${_engFmt(hi - lo)} V'),
              _trRow('Duty cycle D', '${(duty * 100).toDisplay()} %'),
              _trRow(
                'Frequency f',
                freq > 0 ? '${_engFmt(freq)} Hz' : '0 (DC)',
              ),
              _trRow('Period T', freq > 0 ? fmtS(period) : '∞'),
              _trRow('Pulse width (D·T)', freq > 0 ? fmtS(pulseWidth) : '—'),
              _trRow(
                'Dead time ((1−D)·T)',
                freq > 0 ? fmtS(period - pulseWidth) : '—',
              ),
              _trRow('t_stop', fmtS(tStop)),
              _trRow('Cycles in sim', cycles.toDisplay()),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // ── 3. Derived Metrics ───────────────────────────────────────────
        const Text(
          '3. Derived Metrics',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        _latexBlock(
          r'\bar{V} = V_{\mathrm{low}} + (V_{\mathrm{high}} - V_{\mathrm{low}})\cdot D',
        ),
        const SizedBox(height: 4),
        _latexBlock(
          r'V_{\mathrm{rms}} = \sqrt{V_{\mathrm{high}}^2\cdot D'
          r'+ V_{\mathrm{low}}^2\cdot(1-D)}',
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _trRow('Average  V̄', '${_engFmt(avgVal)} V'),
              _trRow('RMS  V_rms', '${_engFmt(rmsVal)} V'),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // ── 4. Key Sample Points ─────────────────────────────────────────
        if (samples.isNotEmpty) ...[
          const Text(
            '4. Key Sample Points',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowHeight: 26,
              dataRowMinHeight: 22,
              dataRowMaxHeight: 26,
              columnSpacing: 14,
              columns: const [
                DataColumn(label: Text('t', style: th)),
                DataColumn(label: Text('t / T', style: th)),
                DataColumn(label: Text('Level', style: th)),
                DataColumn(label: Text('V_expected (V)', style: th)),
              ],
              rows: samples.map<DataRow>((raw) {
                final m = raw as Map;
                final t = (m['t'] as num).toDouble();
                final phase = (m['phase'] as num?)?.toDouble() ?? 0.0;
                final level = m['level']?.toString() ?? '';
                final vExp = (m['vExpected'] as num).toDouble();
                final isHigh = level == 'HIGH';
                return DataRow(
                  cells: [
                    DataCell(Text(fmtS(t), style: ts)),
                    DataCell(Text(phase.toDisplay(), style: ts)),
                    DataCell(
                      Text(
                        level,
                        style: ts.copyWith(
                          color: isHigh
                              ? Colors.blue.shade700
                              : Colors.grey.shade600,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    DataCell(Text(_engFmt(vExp), style: ts)),
                  ],
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            't / T = fractional position within the current period '
            '(0 = rising edge, D = falling edge, 1 = next rising edge).',
            style: TextStyle(fontSize: 11, color: Colors.black54),
          ),
        ],
      ],
    );
  }

  Widget _transientRampReference(Map data) {
    final valid = data['valid'] as bool? ?? true;
    if (!valid) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Conditions for Ramp Source Reference:',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 4),
          const Text(
            '  • Waveform type must be "ramp"\n'
            '  • Transient simulation must have been run',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFFB74D)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline,
                  size: 16,
                  color: Color(0xFFE65100),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    data['reason']?.toString() ?? 'Conditions not met.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFBF360C),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final double vStart = (data['rampStart'] as num?)?.toDouble() ?? 0.0;
    final double vEnd = (data['rampEnd'] as num?)?.toDouble() ?? 1.0;
    final double tRise = (data['rampTime'] as num?)?.toDouble() ?? 1.0;
    final double deltaV = (data['deltaV'] as num?)?.toDouble() ?? 0.0;
    final double slope = (data['slope'] as num?)?.toDouble() ?? 0.0;
    final double tStop = (data['tStop'] as num?)?.toDouble() ?? 0.0;
    final List samples = (data['samples'] as List?) ?? [];

    const ts = TextStyle(fontSize: 11, fontFamily: 'monospace');
    const th = TextStyle(fontSize: 11, fontWeight: FontWeight.w600);

    String fmtS(double v) => '${_engFmt(v)} s';
    String fmtV(double v) => '${_engFmt(v)} V';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 1. Waveform Definition ───────────────────────────────────────
        const Text(
          '1. Waveform Definition',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        _latexBlock(
          r'V(t) = \begin{cases}'
          r' V_{\mathrm{start}} & t \leq 0 \\'
          r' V_{\mathrm{start}} + (V_{\mathrm{end}} - V_{\mathrm{start}})\cdot\dfrac{t}{t_{\mathrm{rise}}} & 0 < t < t_{\mathrm{rise}} \\'
          r' V_{\mathrm{end}} & t \geq t_{\mathrm{rise}}'
          r'\end{cases}',
        ),
        const SizedBox(height: 4),
        const Text(
          't_rise = rise time (s),   slope = ΔV / t_rise   (V/s)',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),

        const SizedBox(height: 14),

        // ── 2. Ramp Parameters ───────────────────────────────────────────
        const Text(
          '2. Ramp Parameters',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _trRow('V_start', fmtV(vStart)),
              _trRow('V_end', fmtV(vEnd)),
              _trRow('ΔV', fmtV(deltaV)),
              _trRow('t_rise', fmtS(tRise)),
              _trRow('Slope', '${_engFmt(slope)} V/s'),
              _trRow('t_stop', fmtS(tStop)),
              _trRow(
                'At t_stop',
                tStop <= tRise
                    ? '${(tStop / tRise * 100).toDisplay()} % of ramp'
                    : 'Fully ramped (held at V_end)',
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // ── 3. Derived Metrics ───────────────────────────────────────────
        const Text(
          '3. Derived Metrics',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        _latexBlock(
          r'\text{slope} = \frac{V_{\mathrm{end}} - V_{\mathrm{start}}}{t_{\mathrm{rise}}}',
        ),
        const SizedBox(height: 4),
        _latexBlock(
          r'\bar{V}_{\mathrm{ramp}} = \frac{V_{\mathrm{start}} + V_{\mathrm{end}}}{2}'
          r'\quad\text{(during ramp interval)}',
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _trRow('Slope', '${_engFmt(slope)} V/s'),
              _trRow('Average V̄ (ramp)', fmtV((vStart + vEnd) / 2)),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // ── 4. Key Sample Points ─────────────────────────────────────────
        if (samples.isNotEmpty) ...[
          const Text(
            '4. Key Sample Points',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowHeight: 26,
              dataRowMinHeight: 22,
              dataRowMaxHeight: 26,
              columnSpacing: 14,
              columns: const [
                DataColumn(label: Text('t', style: th)),
                DataColumn(label: Text('t / t_rise', style: th)),
                DataColumn(label: Text('Region', style: th)),
                DataColumn(label: Text('V_expected (V)', style: th)),
              ],
              rows: samples.map<DataRow>((raw) {
                final m = raw as Map;
                final t = (m['t'] as num).toDouble();
                final frac = (m['frac'] as num?)?.toDouble() ?? 0.0;
                final vExp = (m['vExpected'] as num).toDouble();
                final String region;
                final Color regionColor;
                if (frac <= 0) {
                  region = 'Pre-ramp';
                  regionColor = Colors.grey.shade600;
                } else if (frac >= 1.0) {
                  region = 'Post-ramp';
                  regionColor = Colors.blue.shade700;
                } else {
                  region = 'Ramping';
                  regionColor = Colors.green.shade700;
                }
                return DataRow(
                  cells: [
                    DataCell(Text(fmtS(t), style: ts)),
                    DataCell(Text(frac.toDisplay(), style: ts)),
                    DataCell(
                      Text(
                        region,
                        style: ts.copyWith(
                          color: regionColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    DataCell(Text(_engFmt(vExp), style: ts)),
                  ],
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            't / t_rise = 0: ramp start,  1: ramp end (held at V_end thereafter).',
            style: TextStyle(fontSize: 11, color: Colors.black54),
          ),
        ],
      ],
    );
  }

  // ── Square waveform reference ─────────────────────────────────────────────
  Widget _transientSquareReference(Map data) {
    final double amp = (data['amplitude'] as num?)?.toDouble() ?? 0.0;
    final double freq = (data['frequency'] as num?)?.toDouble() ?? 0.0;
    final double off = (data['offset'] as num?)?.toDouble() ?? 0.0;
    final double period = (data['period'] as num?)?.toDouble() ?? 0.0;
    final double hiLevel = (data['hiLevel'] as num?)?.toDouble() ?? 0.0;
    final double loLevel = (data['loLevel'] as num?)?.toDouble() ?? 0.0;
    final double peakToPeak = (data['peakToPeak'] as num?)?.toDouble() ?? 0.0;
    final double rmsVal = (data['rmsValue'] as num?)?.toDouble() ?? 0.0;
    final double avgVal = (data['avgValue'] as num?)?.toDouble() ?? 0.0;
    final double cycles = (data['cycles'] as num?)?.toDouble() ?? 0.0;
    final double tStop = (data['tStop'] as num?)?.toDouble() ?? 0.0;
    final List samples = (data['samples'] as List?) ?? [];

    const ts = TextStyle(fontSize: 11, fontFamily: 'monospace');
    const th = TextStyle(fontSize: 11, fontWeight: FontWeight.w600);
    String fmtS(double v) => '${_engFmt(v)} s';
    String fmtV(double v) => '${_engFmt(v)} V';
    String fmtHz(double v) => '${_engFmt(v)} Hz';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 1. Waveform Definition ───────────────────────────────────────
        const Text(
          '1. Waveform Definition',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        _latexBlock(
          r'V(t) = \begin{cases}'
          r' V_{\mathrm{offset}} + A & \sin(2\pi f t) \geq 0 \\'
          r' V_{\mathrm{offset}} - A & \sin(2\pi f t) < 0'
          r'\end{cases}',
        ),
        const SizedBox(height: 4),
        const Text(
          'Always 50 % duty cycle.  High half-period: sin ≥ 0.  Low half-period: sin < 0.',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),

        const SizedBox(height: 14),

        // ── 2. Parameters ────────────────────────────────────────────────
        const Text(
          '2. Parameters',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _trRow('Amplitude A', fmtV(amp)),
              _trRow('Frequency f', fmtHz(freq)),
              _trRow('Period T', freq > 0 ? fmtS(period) : '∞ (DC)'),
              _trRow('DC Offset', fmtV(off)),
              _trRow('High level', fmtV(hiLevel)),
              _trRow('Low level', fmtV(loLevel)),
              _trRow('Peak-to-peak', fmtV(peakToPeak)),
              _trRow('t_stop', fmtS(tStop)),
              _trRow('Cycles', cycles.toDisplay()),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // ── 3. Derived Metrics ───────────────────────────────────────────
        const Text(
          '3. Derived Metrics',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 6),
        _latexBlock(r'V_{\mathrm{avg}} = V_{\mathrm{offset}}'),
        const SizedBox(height: 4),
        _latexBlock(r'V_{\mathrm{rms}} = \sqrt{V_{\mathrm{offset}}^2 + A^2}'),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: _stepDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _trRow('Average V_avg', fmtV(avgVal)),
              _trRow('RMS V_rms', fmtV(rmsVal)),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // ── 4. Key Sample Points ─────────────────────────────────────────
        if (samples.isNotEmpty) ...[
          const Text(
            '4. Key Sample Points',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowHeight: 26,
              dataRowMinHeight: 22,
              dataRowMaxHeight: 26,
              columnSpacing: 14,
              columns: const [
                DataColumn(label: Text('t', style: th)),
                DataColumn(label: Text('t / T', style: th)),
                DataColumn(label: Text('Feature', style: th)),
                DataColumn(label: Text('Level', style: th)),
                DataColumn(label: Text('V_expected (V)', style: th)),
              ],
              rows: samples.map<DataRow>((raw) {
                final m = raw as Map;
                final t = (m['t'] as num).toDouble();
                final tInP = (m['tInPeriod'] as num?)?.toDouble() ?? 0.0;
                final level = m['level']?.toString() ?? '';
                final feat = m['feature']?.toString() ?? '';
                final vExp = (m['vExpected'] as num).toDouble();
                final isHigh = level == 'HIGH';
                final levelColor = isHigh
                    ? Colors.orange.shade800
                    : Colors.blue.shade700;
                return DataRow(
                  cells: [
                    DataCell(Text(fmtS(t), style: ts)),
                    DataCell(
                      Text(freq > 0 ? tInP.toDisplay() : '—', style: ts),
                    ),
                    DataCell(
                      Text(feat, style: ts.copyWith(color: Colors.black54)),
                    ),
                    DataCell(
                      Text(
                        level,
                        style: ts.copyWith(
                          color: levelColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    DataCell(Text(_engFmt(vExp), style: ts)),
                  ],
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            't/T = 0: rising edge,  0.5: falling edge.  HIGH = offset+A,  LOW = offset−A.',
            style: TextStyle(fontSize: 11, color: Colors.black54),
          ),
        ],
      ],
    );
  }

  Widget _trRow(String label, dynamic value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Colors.black54,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value?.toString() ?? '',
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Horizontal bar showing the active-load output swing window.
///
/// [lo] and [hi] are fractions of VDD (0..1).
/// [mid] is the recommended bias point fraction.
class _SwingBarPainter extends CustomPainter {
  final double lo;
  final double hi;
  final double mid;

  const _SwingBarPainter({
    required this.lo,
    required this.hi,
    required this.mid,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final double barTop = h * 0.25;
    final double barBottom = h * 0.75;
    final double barH = barBottom - barTop;

    // Background track (full rail GND→VDD)
    canvas.drawRRect(
      RRect.fromLTRBR(0, barTop, w, barBottom, const Radius.circular(4)),
      Paint()..color = const Color(0xFFCFD8DC),
    );

    // Valid swing (green band)
    if (lo.isFinite && hi.isFinite && hi > lo) {
      final double xLo = lo.clamp(0.0, 1.0) * w;
      final double xHi = hi.clamp(0.0, 1.0) * w;
      canvas.drawRRect(
        RRect.fromLTRBR(xLo, barTop, xHi, barBottom, const Radius.circular(4)),
        Paint()..color = const Color(0xFF43A047),
      );
    }

    // Lower limit line (red)
    if (lo.isFinite) {
      final double x = lo.clamp(0.0, 1.0) * w;
      canvas.drawLine(
        Offset(x, barTop - 4),
        Offset(x, barBottom + 4),
        Paint()
          ..color = const Color(0xFFB71C1C)
          ..strokeWidth = 2.0,
      );
    }

    // Upper limit line (blue)
    if (hi.isFinite) {
      final double x = hi.clamp(0.0, 1.0) * w;
      canvas.drawLine(
        Offset(x, barTop - 4),
        Offset(x, barBottom + 4),
        Paint()
          ..color = const Color(0xFF1565C0)
          ..strokeWidth = 2.0,
      );
    }

    // Midpoint marker (purple diamond)
    if (mid.isFinite) {
      final double x = mid.clamp(0.0, 1.0) * w;
      final double cy = h * 0.5;
      final double r = barH * 0.5;
      final path = Path()
        ..moveTo(x, cy - r)
        ..lineTo(x + r * 0.6, cy)
        ..lineTo(x, cy + r)
        ..lineTo(x - r * 0.6, cy)
        ..close();
      canvas.drawPath(path, Paint()..color = const Color(0xFF6A1B9A));
    }
  }

  @override
  bool shouldRepaint(_SwingBarPainter old) =>
      lo != old.lo || hi != old.hi || mid != old.mid;
}
