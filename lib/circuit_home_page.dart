import 'display_number_format.dart';
// lib/circuit_home_page.dart
import 'package:flutter/material.dart';
import 'circuit_controller.dart';
import 'paint.dart';
import 'complex.dart';
import 'component_detail.dart';
import 'dart:math';
import 'vin_vout_painter.dart';
import 'calculation_circuit_detail.dart';
import 'transient_simulation.dart';
import 'component_value_format.dart';

class CircuitHomePage extends StatefulWidget {
  final CircuitController? controller;
  const CircuitHomePage({super.key, this.controller});

  @override
  State<CircuitHomePage> createState() => _CircuitHomePageState();
}

class _CircuitHomePageState extends State<CircuitHomePage> {
  final TextEditingController _voltageController = TextEditingController();
  final TextEditingController _currentController = TextEditingController();
  final TextEditingController _freqController = TextEditingController(
    text: '50',
  );
  String _lastWarningShown = '';

  late final CircuitController controller;
  late final bool _ownsController;
  late final TextEditingController _vmainRController;

  final ValueNotifier<double> _scaleN = ValueNotifier(1.0);
  final ValueNotifier<Offset> _offsetN = ValueNotifier(Offset.zero);

  double _startScale = 1.0;
  Offset _startFocalLocal = Offset.zero;
  Offset _startFocalLogical = Offset.zero;

  Offset _toLogical(Offset local) => (local - _offsetN.value) / _scaleN.value;

  bool _didAutoFit = false;
  Size _lastCanvasSize = Size.zero;
  Size _lastCircuitDesignSize = CircuitController.designSize;
  double _rightPanelW = 430.0;
  bool _rightPanelCollapsed = false;
  static const double _minRightPanelW = 320.0;
  static const double _verticalSplitterW = 8.0;
  bool _userInteracted = false;
  double _rightTopRatio = 0.52;
  static const double _splitterH = 10.0;
  final TextEditingController _vinController = TextEditingController(
    text: '10',
  );

  // Transient simulation controls
  final TextEditingController _tStopCtrl = TextEditingController(text: '5m');
  final TextEditingController _dtCtrl = TextEditingController(text: '10u');
  final TextEditingController _trAmpCtrl = TextEditingController(text: '10');
  final TextEditingController _trFreqCtrl = TextEditingController(text: '1000');
  final TextEditingController _trOffsetCtrl = TextEditingController(text: '0');
  final TextEditingController _trPulseLowCtrl = TextEditingController(
    text: '0',
  );
  final TextEditingController _trPulseHighCtrl = TextEditingController(
    text: '10',
  );
  final TextEditingController _trDutyCtrl = TextEditingController(text: '50');
  final TextEditingController _trRampStartCtrl = TextEditingController(
    text: '0',
  );
  final TextEditingController _trRampEndCtrl = TextEditingController(
    text: '10',
  );
  final TextEditingController _trRampTimeCtrl = TextEditingController(
    text: '1m',
  );
  final TextEditingController _acCloadCtrl = TextEditingController(text: '10p');

  bool _isVoltageSourceLike(String type) {
    return type == 'VSRC' || type == 'VCVS' || type == 'CCVS';
  }

  void _fitToView(Size fullAvailable) {
    final design = controller.circuitDesignSize;
    const margin = 16.0;

    final canvasW =
        (fullAvailable.width -
                (_rightPanelCollapsed
                    ? 0.0
                    : _rightPanelW + _verticalSplitterW))
            .clamp(1.0, double.infinity);
    final canvasH = fullAvailable.height;

    final usableW = (canvasW - margin * 2).clamp(1.0, double.infinity);
    final usableH = (canvasH - margin * 2).clamp(1.0, double.infinity);

    final sx = usableW / design.width;
    final sy = usableH / design.height;
    final scale = (sx < sy ? sx : sy).clamp(0.01, 3.0);

    final dx = (canvasW - design.width * scale) / 2.0;
    final dy = (canvasH - design.height * scale) / 2.0;

    _scaleN.value = scale;
    _offsetN.value = Offset(dx, dy);
  }

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      controller = widget.controller!;
      _ownsController = false;
    } else {
      controller = CircuitController();
      _ownsController = true;
    }
    controller.addListener(_checkAndShowWarning);

    _voltageController.text = '10';
    _currentController.text = '0.1';
    _vmainRController = TextEditingController(
      text: controller.vmainInternalResistance.toString(),
    );
  }

  @override
  void dispose() {
    _scaleN.dispose();
    _offsetN.dispose();
    _voltageController.dispose();
    _currentController.dispose();
    _freqController.dispose();
    _vinController.dispose();
    _vmainRController.dispose();
    _tStopCtrl.dispose();
    _dtCtrl.dispose();
    _trAmpCtrl.dispose();
    _trFreqCtrl.dispose();
    _trOffsetCtrl.dispose();
    _trPulseLowCtrl.dispose();
    _trPulseHighCtrl.dispose();
    _trDutyCtrl.dispose();
    _trRampStartCtrl.dispose();
    _trRampEndCtrl.dispose();
    _trRampTimeCtrl.dispose();
    _acCloadCtrl.dispose();
    controller.removeListener(_checkAndShowWarning);
    if (_ownsController) {
      controller.dispose();
    }
    super.dispose();
  }

  void _checkAndShowWarning() {
    final design = controller.circuitDesignSize;
    if (design != _lastCircuitDesignSize) {
      _lastCircuitDesignSize = design;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_userInteracted && _lastCanvasSize != Size.zero) {
          _fitToView(_lastCanvasSize);
        }
      });
    }
    final warning = controller.opAmpWarning;

    if (warning.trim().isEmpty) return;

    if (warning == _lastWarningShown) return;

    _lastWarningShown = warning;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.orange),
              SizedBox(width: 8),
              Text('Circuit Warning'),
            ],
          ),
          content: SingleChildScrollView(
            child: Text(warning, style: const TextStyle(height: 1.5)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    });
  }

  void _handleRightClick({
    required Offset localPos,
    required Offset globalPos,
  }) {
    final elementInfo = controller.findElementAtPosition(localPos);
    if (elementInfo == null) return;

    final element = elementInfo['element'];
    if (element is Map &&
        (element['type'] == 'OPAMP_PIN' || element['type'] == 'MOS_PIN')) {
      return;
    }

    _showComponentContextMenu(globalPos, elementInfo);
  }

  Future<void> _showComponentContextMenu(
    Offset globalPos,
    Map<String, dynamic> elementInfo,
  ) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final Offset overlayLocal = overlay.globalToLocal(globalPos);

    final element = elementInfo['element'];

    final bool isTerminal =
        elementInfo['isTerminal'] == true ||
        (element is Map && element['type'] == 'TERMINAL');

    final bool isBridge =
        elementInfo['isBridge'] == true ||
        (element is Map && element['isBridge'] == true);

    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        overlayLocal.dx,
        overlayLocal.dy,
        overlay.size.width - overlayLocal.dx,
        overlay.size.height - overlayLocal.dy,
      ),
      items: [
        const PopupMenuItem(value: 'info', child: Text('View Parameters')),
        if (isTerminal)
          const PopupMenuItem(
            value: 'edit_terminal',
            child: Text('Edit Terminal'),
          )
        else if (!isBridge || (element is Map && element['type'] == 'R'))
          const PopupMenuItem(value: 'edit', child: Text('Edit Component')),
        const PopupMenuItem(value: 'delete', child: Text('Delete Component')),
      ],
    );

    if (selected == null) return;

    if (selected == 'info') {
      _showComponentInfoDialog(elementInfo);
    } else if (selected == 'delete') {
      _confirmAndDelete(elementInfo);
    } else if (selected == 'edit_terminal') {
      _showEditTerminalDialog(elementInfo);
    } else if (selected == 'edit') {
      _showEditComponentDialog(elementInfo);
    }
  }

  Future<void> _confirmAndDelete(Map<String, dynamic> elementInfo) async {
    final element = elementInfo['element'];
    final String name =
        (element is Map<String, dynamic>
            ? (element['name'] as String?)
            : null) ??
        'this component';

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm Delete'),
        content: Text('Are you sure you want to delete $name ?？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (ok == true) {
      final removed = controller.deleteElementByRef(elementInfo);
      if (!removed && mounted) {
        _showErrorDialog(
          'Delete Failed',
          'This component was not found in the data structure (the position cache may be stale or the painter did not return element/id).',
        );
        return;
      }
    }
  }

  // ── Terminal dialogs ────────────────────────────────────────────────────────

  void _showTerminalInfoDialog(Map<String, dynamic> t) {
    final String name = (t['name'] ?? 'Terminal').toString();
    final dcVolt = t['fixedVoltage'];
    final acAmp = t['acAmplitude'];

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Type: Terminal'),
            Text('Node: ${t['nodeName'] ?? name}'),
            Text(
              'DC Voltage: ${dcVolt == null ? 'floating' : '${formatDisplayNumber(dcVolt as num)} V'}',
            ),
            Text(
              'AC Amplitude: ${acAmp == null ? '0 V' : '${formatDisplayNumber(acAmp as num)} V'}',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showEditTerminalDialog(Map<String, dynamic> elementInfo) async {
    // Look up full terminal data from controller (the element map from paint
    // only carries a subset of keys).
    final String nameFromPaint = (elementInfo['element']?['name'] ?? '')
        .toString();
    final Map<String, dynamic> fullTerm = () {
      for (final t in controller.terminals) {
        if ((t['name'] ?? '').toString() == nameFromPaint) {
          return Map<String, dynamic>.from(t);
        }
      }
      return Map<String, dynamic>.from(elementInfo['element'] as Map? ?? {});
    }();

    final String oldName = (fullTerm['name'] ?? '').toString();

    // ── controllers ──────────────────────────────────────────────────────────
    final nameCtrl = TextEditingController(text: oldName);
    final dcCtrl = TextEditingController(
      text: fullTerm['fixedVoltage'] == null
          ? ''
          : (fullTerm['fixedVoltage'] as num).toDouble().toString(),
    );
    final acCtrl = TextEditingController(
      text: fullTerm['acAmplitude'] == null
          ? ''
          : (fullTerm['acAmplitude'] as num).toDouble().toString(),
    );
    // Waveform
    final ampCtrl = TextEditingController(
      text: fullTerm['waveAmp'] == null
          ? ''
          : (fullTerm['waveAmp'] as num).toDouble().toString(),
    );
    final freqCtrl = TextEditingController(
      text: fullTerm['waveFreq'] == null
          ? ''
          : (fullTerm['waveFreq'] as num).toDouble().toString(),
    );
    final offsetCtrl = TextEditingController(
      text: fullTerm['waveOffset'] == null
          ? ''
          : (fullTerm['waveOffset'] as num).toDouble().toString(),
    );
    final pulseLowCtrl = TextEditingController(
      text: (fullTerm['pulseLow'] as num?)?.toDouble().toString() ?? '0',
    );
    final pulseHighCtrl = TextEditingController(
      text: (fullTerm['pulseHigh'] as num?)?.toDouble().toString() ?? '5',
    );
    final dutyCtrl = TextEditingController(
      text: ((fullTerm['duty'] as num?)?.toDouble() ?? 50.0).toString(),
    );
    final rampStartCtrl = TextEditingController(
      text: (fullTerm['rampStart'] as num?)?.toDouble().toString() ?? '0',
    );
    final rampEndCtrl = TextEditingController(
      text: (fullTerm['rampEnd'] as num?)?.toDouble().toString() ?? '5',
    );
    final rampTimeCtrl = TextEditingController(
      text: (fullTerm['rampTime'] as num?)?.toDouble().toString() ?? '1m',
    );

    // Determine initial waveform type
    final String storedType = (fullTerm['waveType'] ?? 'none').toString();
    SourceWaveformType? initType;
    if (storedType != 'none') {
      try {
        initType = SourceWaveformType.values.firstWhere(
          (e) => e.name == storedType,
        );
      } catch (_) {}
    }

    bool? ok;
    ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        SourceWaveformType? waveType = initType;

        Widget numField(
          TextEditingController ctrl,
          String label, {
          String? helper,
        }) {
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextField(
              controller: ctrl,
              keyboardType: const TextInputType.numberWithOptions(
                signed: true,
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: label,
                helperText: helper,
                isDense: true,
              ),
            ),
          );
        }

        return StatefulBuilder(
          builder: (ctx, setState) {
            List<Widget> waveFields() {
              switch (waveType) {
                case SourceWaveformType.sine:
                case SourceWaveformType.square:
                  return [
                    numField(
                      ampCtrl,
                      'Amplitude (V)',
                      helper: 'Peak amplitude around offset',
                    ),
                    numField(freqCtrl, 'Frequency (Hz)'),
                    numField(
                      offsetCtrl,
                      'DC Offset (V)',
                      helper: 'Blank = use DC Voltage above',
                    ),
                    if (waveType == SourceWaveformType.square)
                      numField(
                        dutyCtrl,
                        'Duty Cycle (%)',
                        helper: '50 = symmetric square wave',
                      ),
                  ];
                case SourceWaveformType.pulse:
                  return [
                    numField(pulseLowCtrl, 'Low Level (V)'),
                    numField(pulseHighCtrl, 'High Level (V)'),
                    numField(freqCtrl, 'Frequency (Hz)'),
                    numField(
                      dutyCtrl,
                      'Duty Cycle (%)',
                      helper: 'Fraction of period at high level',
                    ),
                  ];
                case SourceWaveformType.ramp:
                  return [
                    numField(rampStartCtrl, 'Start Voltage (V)'),
                    numField(rampEndCtrl, 'End Voltage (V)'),
                    numField(
                      rampTimeCtrl,
                      'Rise Time (s)',
                      helper: 'e.g. 1m = 1 ms',
                    ),
                  ];
                case SourceWaveformType.step:
                  return [
                    numField(
                      ampCtrl,
                      'Step Amplitude (V)',
                      helper: 'Step size added to DC offset at t=0',
                    ),
                    numField(
                      offsetCtrl,
                      'DC Offset (V)',
                      helper: 'Blank = use DC Voltage above',
                    ),
                  ];
                default:
                  return [];
              }
            }

            return AlertDialog(
              title: const Text('Edit Terminal'),
              content: SizedBox(
                width: 340,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ── Static / AC section ───────────────────────────────
                      const Text(
                        'STATIC / AC SWEEP',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF6B7280),
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      TextField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Terminal Name',
                          helperText: 'e.g. VIN, VDD, OUT, GND',
                          isDense: true,
                        ),
                      ),
                      numField(
                        dcCtrl,
                        'DC Voltage (V)',
                        helper: 'Bias point; blank = floating',
                      ),
                      numField(
                        acCtrl,
                        'AC Amplitude (V)',
                        helper: 'Small-signal AC sweep; blank = 0',
                      ),

                      // ── Transient waveform section ────────────────────────
                      const SizedBox(height: 14),
                      const Text(
                        'TRANSIENT WAVEFORM',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF6B7280),
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      DropdownButtonFormField<SourceWaveformType?>(
                        value: waveType,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Waveform Type',
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: null,
                            child: Text('— none (use DC only) —'),
                          ),
                          DropdownMenuItem(
                            value: SourceWaveformType.sine,
                            child: Text('Sine'),
                          ),
                          DropdownMenuItem(
                            value: SourceWaveformType.square,
                            child: Text('Square'),
                          ),
                          DropdownMenuItem(
                            value: SourceWaveformType.pulse,
                            child: Text('Pulse'),
                          ),
                          DropdownMenuItem(
                            value: SourceWaveformType.ramp,
                            child: Text('Ramp'),
                          ),
                          DropdownMenuItem(
                            value: SourceWaveformType.step,
                            child: Text('Step'),
                          ),
                          DropdownMenuItem(
                            value: SourceWaveformType.dc,
                            child: Text('DC (fixed)'),
                          ),
                        ],
                        onChanged: (v) => setState(() => waveType = v),
                      ),
                      ...waveFields(),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    // Validate numeric fields
                    bool valid = true;
                    void check(TextEditingController c, String label) {
                      final s = c.text.trim();
                      if (s.isNotEmpty && parseEngValue(s) == null) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(
                            content: Text('$label must be a valid number'),
                          ),
                        );
                        valid = false;
                      }
                    }

                    check(dcCtrl, 'DC Voltage');
                    check(acCtrl, 'AC Amplitude');
                    if (waveType != null) {
                      check(ampCtrl, 'Amplitude');
                      check(freqCtrl, 'Frequency');
                      check(offsetCtrl, 'DC Offset');
                      check(pulseLowCtrl, 'Low Level');
                      check(pulseHighCtrl, 'High Level');
                      check(dutyCtrl, 'Duty Cycle');
                      check(rampStartCtrl, 'Ramp Start');
                      check(rampEndCtrl, 'Ramp End');
                      check(rampTimeCtrl, 'Rise Time');
                    }
                    if (!valid) return;
                    Navigator.pop(ctx, true);
                    // Capture waveType before pop removes ctx
                    initType = waveType;
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );

    if (ok == true) {
      final newName = nameCtrl.text.trim().isEmpty
          ? oldName
          : nameCtrl.text.trim();

      double? _v(TextEditingController c) {
        final s = c.text.trim();
        return s.isEmpty ? null : parseEngValue(s);
      }

      // Duty is stored as 0–1 fraction; UI shows 0–100 %
      double? dutyFraction;
      final dv = _v(dutyCtrl);
      if (dv != null) dutyFraction = (dv / 100.0).clamp(0.0, 1.0);

      controller.applyEditTerminal(
        oldName: oldName,
        newName: newName,
        fixedVoltage: _v(dcCtrl),
        acAmplitude: _v(acCtrl),
        waveType: initType?.name,
        waveAmp: initType != null ? _v(ampCtrl) : null,
        waveFreq: initType != null ? _v(freqCtrl) : null,
        waveOffset: initType != null ? _v(offsetCtrl) : null,
        pulseLow: initType == SourceWaveformType.pulse
            ? _v(pulseLowCtrl)
            : null,
        pulseHigh: initType == SourceWaveformType.pulse
            ? _v(pulseHighCtrl)
            : null,
        duty:
            (initType == SourceWaveformType.pulse ||
                initType == SourceWaveformType.square)
            ? dutyFraction
            : null,
        rampStart: initType == SourceWaveformType.ramp
            ? _v(rampStartCtrl)
            : null,
        rampEnd: initType == SourceWaveformType.ramp ? _v(rampEndCtrl) : null,
        rampTime: initType == SourceWaveformType.ramp ? _v(rampTimeCtrl) : null,
      );

      _calculate();
    }

    for (final c in [
      nameCtrl,
      dcCtrl,
      acCtrl,
      ampCtrl,
      freqCtrl,
      offsetCtrl,
      pulseLowCtrl,
      pulseHighCtrl,
      dutyCtrl,
      rampStartCtrl,
      rampEndCtrl,
      rampTimeCtrl,
    ]) {
      c.dispose();
    }
  }

  // ── Component info dialog ───────────────────────────────────────────────────

  void _showComponentInfoDialog(Map<String, dynamic> elementInfo) {
    final Map<String, dynamic>? element =
        elementInfo['element'] is Map<String, dynamic>
        ? (elementInfo['element'] as Map<String, dynamic>)
        : null;

    if (element == null) {
      _showErrorDialog('Error', 'Unable to get component information.');
      return;
    }

    // Terminal elements get their own dialog.
    if (element['type'] == 'TERMINAL') {
      _showTerminalInfoDialog(element);
      return;
    }

    // Bridge / chain elements get their own lightweight dialog.
    if (element['isBridge'] == true) {
      _showBridgeInfoDialog(element);
      return;
    }

    final String elementName = (element['name'] as String?) ?? 'Unknown';
    final String elementType = (element['type'] as String?) ?? 'R';

    final acAnalysisData = _findElementAcAnalysisData(element);
    final analysisData =
        acAnalysisData ?? _findElementAnalysisData(elementName);

    showDialog(
      context: context,
      builder: (context) => ComponentInfoDialog(
        element: element,
        voltage: analysisData?['V'] as Complex?,
        current: analysisData?['I'] as Complex?,
        impedance: analysisData?['Z'] as Complex?,
        circuitWarning: controller.opAmpWarning,
        opAmpGain: elementType == 'OPAMP' ? controller.opAmpGain : null,
        opAmpOutput: elementType == 'OPAMP'
            ? controller.opAmpOutputVoltage
            : null,
      ),
    );
  }

  void _showBridgeInfoDialog(Map<String, dynamic> element) {
    final name = (element['name'] as String?) ?? '?';
    final nodeA = (element['nodeA'] as String?) ?? '?';
    final nodeB = (element['nodeB'] as String?) ?? '?';
    final isParallel = element['parallel'] == true;
    final chainElems = element['chainElements'] as List?;

    Widget rowKV(String k, String v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 90,
            child: Text(
              k,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
            ),
          ),
          Expanded(
            child: Text(
              v,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ],
      ),
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.cable, size: 18, color: Colors.teal),
            const SizedBox(width: 8),
            Text(
              name,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            rowKV('Node A', controller.shortPinName(nodeA)),
            rowKV('Node B', controller.shortPinName(nodeB)),
            rowKV(
              'Topology',
              isParallel ? 'Parallel branch' : 'Cross-node bridge',
            ),
            if (chainElems != null && chainElems.isNotEmpty) ...[
              const Divider(height: 16),
              const Text(
                'Chain elements',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
              ),
              const SizedBox(height: 4),
              for (int i = 0; i < chainElems.length; i++)
                () {
                  final e = chainElems[i] is Map
                      ? Map<String, dynamic>.from(chainElems[i] as Map)
                      : <String, dynamic>{};
                  final eName = (e['name'] ?? '').toString().isEmpty
                      ? '${e['type'] ?? 'R'}${i + 1}'
                      : e['name'].toString();
                  final eType = (e['type'] ?? 'R').toString();
                  final eValue = (e['value'] ?? '?').toString();
                  return Padding(
                    padding: const EdgeInsets.only(left: 8, bottom: 2),
                    child: Text(
                      '${i + 1}. $eName  [$eType = $eValue]',
                      style: const TextStyle(fontSize: 12),
                    ),
                  );
                }(),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic>? _findElementAnalysisData(String elementName) {
    if (controller.groupAnalysis.isEmpty) return null;

    for (final group in controller.groupAnalysis) {
      final List elements = (group['elements'] as List?) ?? [];

      for (final element in elements) {
        if (element is! Map) continue;

        if (element['type'] == 'Series' && element['nestedElements'] != null) {
          final List nestedElems = element['nestedElements'] as List;
          for (final nestedElem in nestedElems) {
            if (nestedElem is Map &&
                (nestedElem['name'] as String?) == elementName) {
              return Map<String, dynamic>.from(nestedElem);
            }
          }
        } else if ((element['name'] as String?) == elementName) {
          return Map<String, dynamic>.from(element);
        }
      }
    }
    return null;
  }

  Map<String, dynamic>? _findElementAcAnalysisData(
    Map<String, dynamic> element,
  ) {
    final String type = (element['type'] as String?) ?? '';
    final String name = (element['name'] as String?) ?? type;

    if (type != 'R' &&
        type != 'L' &&
        type != 'C' &&
        type != 'ISRC' &&
        type != 'VSRC') {
      return null;
    }

    final String? n1 = element['nodeA'] as String?;
    final String? n2 = element['nodeB'] as String?;
    if (n1 == null || n2 == null) return null;

    final Complex? v1 = controller.nodeVoltagesAC[n1];
    final Complex? v2 = controller.nodeVoltagesAC[n2];

    Complex? voltage;
    if (v1 != null && v2 != null) {
      voltage = v1 - v2;
    }

    Complex? current = controller.branchCurrentsAC[name];

    Complex? impedance;
    final raw = element['controller'];
    final double val = (raw is TextEditingController)
        ? (parseEngValue(raw.text) ?? 0.0)
        : (parseEngValue((element['value'] ?? '').toString()) ?? 0.0);

    if (val > 0) {
      final double w = 2 * 3.141592653589793 * controller.frequency;
      switch (type) {
        case 'R':
          impedance = Complex(val, 0);
          break;
        case 'L':
          impedance = Complex(0, w * val);
          break;
        case 'C':
          impedance = (w == 0 || val == 0) ? null : Complex(0, -1 / (w * val));
          break;
        case 'ISRC':
        case 'VSRC':
          impedance = null;
          break;
      }
    }

    return {
      'name': name,
      'type': type,
      'V': voltage,
      'I': current,
      'Z': impedance,
    };
  }

  String formatNumber(double x) {
    if (x == 0) return '0';

    double absX = x.abs();

    if (absX >= 1e3 || absX < 1e-3) {
      return x.toDisplayScientific();
    } else {
      return x.toDisplay();
    }
  }

  Future<void> _showEditComponentDialog(
    Map<String, dynamic> elementInfo,
  ) async {
    final Map<String, dynamic> el =
        elementInfo['element'] as Map<String, dynamic>;
    final isBridge = elementInfo['isBridge'] == true || el['isBridge'] == true;

    final String? id = el['id'] as String?;
    if (id == null) {
      _showErrorDialog(
        'Edit Failed',
        'This component has no id (check whether the controller assigned an id to every component).',
      );
      return;
    }

    String type = (el['type'] as String?) ?? 'R';
    final String oldName = (el['name'] as String?) ?? type;

    final TextEditingController nameCtrl = TextEditingController(text: oldName);
    final TextEditingController ctrlNodeACtrl = TextEditingController(
      text: (el['ctrlNodeA'] ?? '').toString(),
    );
    final TextEditingController ctrlNodeBCtrl = TextEditingController(
      text: (el['ctrlNodeB']?.toString().isNotEmpty == true)
          ? el['ctrlNodeB'].toString()
          : 'n1',
    );

    TextEditingController? valueCtrl =
        el['controller'] as TextEditingController?;
    valueCtrl ??= TextEditingController(
      text: formatComponentValue(
        (el['value'] ?? controller.defaultValueForPublic(type)).toString(),
      ),
    );
    if (!isBridge) el['controller'] = valueCtrl;

    final TextEditingController ctrlSourceCtrl = TextEditingController(
      text: (el['ctrlSource'] ?? '').toString(),
    );

    final TextEditingController icCtrl = TextEditingController(
      text: type == 'C'
          ? (el['icVoltage'] ?? '').toString()
          : type == 'L'
          ? (el['icCurrent'] ?? '').toString()
          : '',
    );

    final Map<String, dynamic> rawParams = (el['params'] is Map)
        ? Map<String, dynamic>.from(el['params'] as Map)
        : {};

    final TextEditingController vthCtrl = TextEditingController(
      text: (rawParams['vth'] ?? '1.0').toString(),
    );

    final TextEditingController ronCtrl = TextEditingController(
      text: (rawParams['ron'] ?? '10').toString(),
    );

    final TextEditingController roffCtrl = TextEditingController(
      text: (rawParams['roff'] ?? '1000000').toString(),
    );

    final TextEditingController kCtrl = TextEditingController(
      text: (rawParams['k'] ?? '0.01').toString(),
    );

    final TextEditingController lambdaCtrl = TextEditingController(
      text: (rawParams['lambda'] ?? '0.02').toString(),
    );

    // MNA op-amp params
    final TextEditingController opGainCtrl = TextEditingController(
      text: (rawParams['gain'] ?? '100000').toString(),
    );
    final TextEditingController opRoutCtrl = TextEditingController(
      text: (rawParams['rout'] ?? '75').toString(),
    );
    final TextEditingController opVposCtrl = TextEditingController(
      text: (rawParams['vpos'] ?? '15').toString(),
    );
    final TextEditingController opVnegCtrl = TextEditingController(
      text: (rawParams['vneg'] ?? '-15').toString(),
    );

    bool isValidNumber(String s) {
      final v = parseEngValue(s.trim());
      return v != null && v.isFinite;
    }

    bool isSourceType(String t) {
      return t == 'VSRC' ||
          t == 'ISRC' ||
          t == 'VCCS' ||
          t == 'VCVS' ||
          t == 'CCCS' ||
          t == 'CCVS';
    }

    bool reversed = el['reversed'] == true;
    Future<dynamic>? dialogCompleted;

    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (context) {
        dialogCompleted ??= ModalRoute.of(context)?.completed;
        return StatefulBuilder(
          builder: (context, setLocal) {
            return AlertDialog(
              title: const Text('Edit Component'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Name (optional)',
                        isDense: true,
                      ),
                    ),

                    const SizedBox(height: 10),

                    if (type == 'OPAMP')
                      const Row(
                        children: [
                          Text('Type:  '),
                          SizedBox(width: 8),
                          Chip(label: Text('Op-Amp (MNA)')),
                        ],
                      )
                    else if (isBridge)
                      const Row(
                        children: [
                          Text('Type:  '),
                          SizedBox(width: 8),
                          Chip(label: Text('Resistor (R)')),
                        ],
                      )
                    else
                      Row(
                        children: [
                          const Text('Type:  '),
                          const SizedBox(width: 8),
                          DropdownButton<String>(
                            value: type,
                            items: const [
                              DropdownMenuItem(value: 'R', child: Text('R')),
                              DropdownMenuItem(value: 'L', child: Text('L')),
                              DropdownMenuItem(value: 'C', child: Text('C')),
                              DropdownMenuItem(
                                value: 'VSRC',
                                child: Text('VSRC'),
                              ),
                              DropdownMenuItem(
                                value: 'ISRC',
                                child: Text('ISRC'),
                              ),
                              DropdownMenuItem(
                                value: 'VCCS',
                                child: Text('VCCS'),
                              ),
                              DropdownMenuItem(
                                value: 'VCVS',
                                child: Text('VCVS'),
                              ),
                              DropdownMenuItem(
                                value: 'CCCS',
                                child: Text('CCCS'),
                              ),
                              DropdownMenuItem(
                                value: 'CCVS',
                                child: Text('CCVS'),
                              ),
                              DropdownMenuItem(
                                value: 'NMOS',
                                child: Text('NMOS'),
                              ),
                              DropdownMenuItem(
                                value: 'PMOS',
                                child: Text('PMOS'),
                              ),
                            ],
                            onChanged: (v) {
                              if (v == null) return;
                              setLocal(() {
                                type = v;

                                final cur = valueCtrl!.text.trim();
                                if (cur.isEmpty || !isValidNumber(cur)) {
                                  valueCtrl.text = controller
                                      .defaultValueForPublic(type)
                                      .toString();
                                }

                                if (!isSourceType(type)) {
                                  reversed = false;
                                }
                              });
                            },
                          ),
                        ],
                      ),

                    const SizedBox(height: 10),

                    if (type != 'NMOS' && type != 'PMOS' && type != 'OPAMP')
                      CompactComponentInput(
                        controller: valueCtrl!,
                        child: TextField(
                          controller: valueCtrl,
                          keyboardType: TextInputType.text,
                          decoration: InputDecoration(
                            labelText: 'Value (${controller.unitFor(type)})',
                            isDense: true,
                            helperText: type == 'VCCS'
                                ? 'Transconductance gm (S)'
                                : type == 'VCVS'
                                ? 'Voltage Gain μ (unit V/V)'
                                : type == 'CCCS'
                                ? 'CurrentGain β'
                                : type == 'CCVS'
                                ? 'Transresistance rm (Ohm)'
                                : 'SI prefixes supported: 1k, 2.2m, 4.7u, 100n',
                          ),
                        ),
                      ),

                    if (type == 'C') ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: icCtrl,
                        keyboardType: TextInputType.text,
                        decoration: const InputDecoration(
                          labelText: 'Initial Voltage (V)',
                          isDense: true,
                          helperText: 'Capacitor voltage at t=0; blank = 0',
                        ),
                      ),
                    ],

                    if (type == 'L') ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: icCtrl,
                        keyboardType: TextInputType.text,
                        decoration: const InputDecoration(
                          labelText: 'Initial Current (A)',
                          isDense: true,
                          helperText: 'Inductor current at t=0; blank = 0',
                        ),
                      ),
                    ],

                    if (type == 'VCCS' || type == 'VCVS') ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: ctrlNodeACtrl,
                        decoration: const InputDecoration(
                          labelText: 'Control Node +',
                          isDense: true,
                          helperText: 'Positive control voltage, e.g. n0',
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: ctrlNodeBCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Control Node −',
                          isDense: true,
                          helperText: 'Negative control voltage, default n1',
                        ),
                      ),
                    ],

                    if (type == 'CCCS' || type == 'CCVS') ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: ctrlSourceCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Control Branch',
                          isDense: true,
                          helperText:
                              'Control current branch name, e.g. VMAIN / R1 / VSENSE_R1',
                        ),
                      ),
                    ],

                    if (type == 'NMOS' || type == 'PMOS') ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: ctrlNodeACtrl,
                        decoration: const InputDecoration(
                          labelText: 'Gate Node G',
                          isDense: true,
                          helperText:
                              'For example n0; first version uses the main-line left/right ends for D/S',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: vthCtrl,
                        keyboardType: TextInputType.text,
                        decoration: const InputDecoration(
                          labelText: 'Threshold Vth',
                          isDense: true,
                          helperText:
                              'NMOS: Vgs ≥ Vth on; PMOS: Vsg ≥ |Vth| on',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: ronCtrl,
                        keyboardType: TextInputType.text,
                        decoration: const InputDecoration(
                          labelText: 'On Resistance Ron (Ω)',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: roffCtrl,
                        keyboardType: TextInputType.text,
                        decoration: const InputDecoration(
                          labelText: 'cut offResistor Roff (Ω)',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: kCtrl,
                        keyboardType: TextInputType.text,
                        decoration: const InputDecoration(
                          labelText: 'k (A/V²)',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: lambdaCtrl,
                        keyboardType: TextInputType.text,
                        decoration: const InputDecoration(
                          labelText: 'lambda (V⁻¹)',
                          isDense: true,
                        ),
                      ),
                    ],

                    if (type == 'OPAMP') ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: opGainCtrl,
                        keyboardType: TextInputType.text,
                        decoration: const InputDecoration(
                          labelText: '开环增益 Open-loop gain',
                          isDense: true,
                          helperText: 'Default 100000 (100 k V/V)',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: opVposCtrl,
                        keyboardType: TextInputType.text,
                        decoration: const InputDecoration(
                          labelText: '正电源 +V supply (V)',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: opVnegCtrl,
                        keyboardType: TextInputType.text,
                        decoration: const InputDecoration(
                          labelText: '负电源 −V supply (V)',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: opRoutCtrl,
                        keyboardType: TextInputType.text,
                        decoration: const InputDecoration(
                          labelText: '输出电阻 Rout (Ω)',
                          isDense: true,
                        ),
                      ),
                    ],

                    if (isSourceType(type)) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.orange.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.orange.shade300),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _isVoltageSourceLike(type)
                                  ? (reversed
                                        ? 'Current polarity: n1 positive, n0 negative'
                                        : 'Current polarity: n0 positive, n1 negative')
                                  : (reversed
                                        ? 'Current direction: n0 -> n1'
                                        : 'Current direction: n1 -> n0'),
                              style: const TextStyle(fontSize: 12),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: () {
                                setLocal(() {
                                  reversed = !reversed;
                                });

                                controller.setSourceDirection(id, reversed);
                                _calculate();
                              },
                              icon: const Icon(Icons.swap_horiz),
                              label: const Text('Reverse Direction'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    if (type == 'NMOS' || type == 'PMOS') {
                      if (!isValidNumber(vthCtrl.text) ||
                          !isValidNumber(ronCtrl.text) ||
                          !isValidNumber(roffCtrl.text)) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'MOS parameters must be valid numbers',
                            ),
                          ),
                        );
                        return;
                      }

                      if (ctrlNodeACtrl.text.trim().isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Please enter MOS gate node G'),
                          ),
                        );
                        return;
                      }
                    } else if (type == 'OPAMP') {
                      if (!isValidNumber(opGainCtrl.text) ||
                          !isValidNumber(opRoutCtrl.text) ||
                          !isValidNumber(opVposCtrl.text) ||
                          !isValidNumber(opVnegCtrl.text)) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Op-amp parameters must be valid numbers',
                            ),
                          ),
                        );
                        return;
                      }
                    } else {
                      final v = valueCtrl!.text.trim();
                      final parsed = parseVal(v);
                      if (isBridge &&
                          (parsed == null || !parsed.isFinite || parsed <= 0)) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Enter a positive resistance, e.g. 10k.',
                            ),
                          ),
                        );
                        return;
                      }
                      if (v.isEmpty || parseEngValue(v) == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Value must be a valid number'),
                          ),
                        );
                        return;
                      }
                    }

                    Navigator.pop(context, true);
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );

    // The dialog still owns its fields during the closing animation.
    await dialogCompleted;

    if (ok == true) {
      final newName = nameCtrl.text.trim().isEmpty
          ? oldName
          : nameCtrl.text.trim();

      if (isBridge) {
        compactComponentInput(valueCtrl);
        final saved = controller.applyEditBridgeResistor(
          id: id,
          name: newName,
          valueText: valueCtrl.text.trim(),
        );
        if (!saved && mounted) {
          _showErrorDialog('Edit Failed', 'The resistor could not be updated.');
        }
      } else if (type == 'VCCS' || type == 'VCVS') {
        controller.applyEditControlledSource(
          id: id,
          type: type,
          name: newName,
          valueText: valueCtrl.text.trim(),
          ctrlNodeA: ctrlNodeACtrl.text.trim(),
          ctrlNodeB: ctrlNodeBCtrl.text.trim(),
        );
      } else if (type == 'CCCS' || type == 'CCVS') {
        controller.applyEditCurrentControlledSource(
          id: id,
          type: type,
          name: newName,
          valueText: valueCtrl.text.trim(),
          ctrlSource: ctrlSourceCtrl.text.trim(),
        );
      } else if (type == 'NMOS' || type == 'PMOS') {
        controller.applyEditMos(
          id: id,
          type: type,
          name: newName,
          vth: vthCtrl.text.trim(),
          ron: ronCtrl.text.trim(),
          roff: roffCtrl.text.trim(),
          gateNode: ctrlNodeACtrl.text.trim(),
          k: kCtrl.text.trim(),
          lambda: lambdaCtrl.text.trim(),
        );
      } else if (type == 'OPAMP') {
        controller.applyEditMnaOpAmp(
          id: id,
          name: newName,
          gain: opGainCtrl.text.trim(),
          rout: opRoutCtrl.text.trim(),
          vpos: opVposCtrl.text.trim(),
          vneg: opVnegCtrl.text.trim(),
        );
      } else {
        controller.applyEdit(
          id: id,
          type: type,
          name: newName,
          valueText: valueCtrl.text.trim(),
          icText: icCtrl.text.trim(),
        );
      }

      if (isSourceType(type)) {
        controller.setSourceDirection(id, reversed);
      }

      if (!isBridge) _calculate();
    }

    nameCtrl.dispose();
    ctrlNodeACtrl.dispose();
    ctrlNodeBCtrl.dispose();
    ctrlSourceCtrl.dispose();
    icCtrl.dispose();
    vthCtrl.dispose();
    ronCtrl.dispose();
    roffCtrl.dispose();
    kCtrl.dispose();
    lambdaCtrl.dispose();
    opGainCtrl.dispose();
    opRoutCtrl.dispose();
    opVposCtrl.dispose();
    opVnegCtrl.dispose();
    if (isBridge) valueCtrl.dispose();
  }

  void _showTransientWaveforms() {
    // 'all' | 'node' | 'branchV' | 'branchI'
    String filter = 'all';
    // Keys toggled off by the clickable legend.
    final Set<String> hiddenKeys = {};

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final all = controller.transientWaveforms;
          final filtered = switch (filter) {
            'node' => Map.fromEntries(
              all.entries.where(
                (e) => !e.key.startsWith('V(') && !e.key.startsWith('I('),
              ),
            ),
            'branchV' => Map.fromEntries(
              all.entries.where((e) => e.key.startsWith('V(')),
            ),
            'branchI' => Map.fromEntries(
              all.entries.where((e) => e.key.startsWith('I(')),
            ),
            _ => all,
          };

          // Non-trivial keys in the current filtered view, in original order.
          final allEntries = all.entries.toList();
          final displayKeys = allEntries
              .where(
                (e) =>
                    filtered.containsKey(e.key) &&
                    e.value.any((p) => p.value.abs() > 1e-9),
              )
              .map((e) => e.key)
              .toList();

          Widget chip(String label, String value) => Padding(
            padding: const EdgeInsets.only(right: 4),
            child: ChoiceChip(
              label: Text(label, style: const TextStyle(fontSize: 11)),
              selected: filter == value,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => setLocal(() => filter = value),
            ),
          );

          return Dialog(
            insetPadding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.maxFinite,
              height: 420,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ── Title row + category chips ──────────────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                    child: Row(
                      children: [
                        const Text(
                          'Transient Waveforms',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        chip('All', 'all'),
                        chip('Node V', 'node'),
                        chip('V(x)', 'branchV'),
                        chip('I(x)', 'branchI'),
                      ],
                    ),
                  ),
                  // ── Clickable legend ────────────────────────────────────
                  if (displayKeys.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                      child: _buildWaveLegend(
                        allKeys: allEntries.map((e) => e.key).toList(),
                        displayKeys: displayKeys,
                        hiddenKeys: hiddenKeys,
                        onToggle: (key) => setLocal(() {
                          if (hiddenKeys.contains(key)) {
                            hiddenKeys.remove(key);
                          } else {
                            hiddenKeys.add(key);
                          }
                        }),
                      ),
                    ),
                  // ── Waveform plot ───────────────────────────────────────
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
                      child: CustomPaint(
                        painter: TransientWavePainter(
                          waveforms: filtered,
                          hiddenKeys: Set.of(hiddenKeys),
                        ),
                        size: Size.infinite,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Clickable legend that toggles waveform visibility.
  ///
  /// [allKeys] is the full ordered list of waveform keys (for stable colour
  /// index computation). [displayKeys] is the subset currently visible in the
  /// active filter. Toggled-off keys are greyed out and struck through.
  Widget _buildWaveLegend({
    required List<String> allKeys,
    required List<String> displayKeys,
    required Set<String> hiddenKeys,
    required void Function(String key) onToggle,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final key in displayKeys)
          Builder(
            builder: (ctx) {
              final colorIdx = allKeys.indexOf(key);
              final color = colorIdx >= 0
                  ? kWaveformPalette[colorIdx % kWaveformPalette.length]
                  : Colors.grey;
              final hidden = hiddenKeys.contains(key);

              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onToggle(key),
                child: AnimatedOpacity(
                  opacity: hidden ? 0.38 : 1.0,
                  duration: const Duration(milliseconds: 150),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: hidden
                          ? Colors.grey.withValues(alpha: 0.08)
                          : color.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: hidden ? Colors.grey.shade400 : color,
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 16,
                          height: 3,
                          decoration: BoxDecoration(
                            color: hidden ? Colors.grey.shade400 : color,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          key,
                          style: TextStyle(
                            fontSize: 11,
                            color: hidden
                                ? Colors.grey.shade500
                                : Colors.black87,
                            decoration: hidden
                                ? TextDecoration.lineThrough
                                : TextDecoration.none,
                            decorationColor: Colors.grey.shade500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  void _showErrorDialog(String title, String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showInsertDialogAt(Offset position, Map<String, dynamic> pointInfo) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Insert Component'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'At position (${position.dx.toInt()}, ${position.dy.toInt()}) insert:',
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildComponentButton('Resistor', 'R', position, pointInfo),
                _buildComponentButton('Capacitor', 'C', position, pointInfo),
                _buildComponentButton('Inductor', 'L', position, pointInfo),
                _buildComponentButton(
                  'Current Source',
                  'ISRC',
                  position,
                  pointInfo,
                ),
                _buildComponentButton(
                  'Voltage Source',
                  'VSRC',
                  position,
                  pointInfo,
                ),
                _buildComponentButton('VCCS', 'VCCS', position, pointInfo),
                _buildComponentButton('VCVS', 'VCVS', position, pointInfo),
                _buildComponentButton('CCCS', 'CCCS', position, pointInfo),
                _buildComponentButton('CCVS', 'CCVS', position, pointInfo),
                _buildComponentButton('NMOS', 'NMOS', position, pointInfo),
                _buildComponentButton('PMOS', 'PMOS', position, pointInfo),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Widget _buildComponentButton(
    String name,
    String type,
    Offset position,
    Map<String, dynamic> pointInfo,
  ) {
    return ElevatedButton(
      onPressed: () {
        controller.insertComponentAtEmptyPointInfo(pointInfo, type);
        Navigator.pop(context);
      },
      child: Text(name),
    );
  }

  void _handleCanvasTap(Offset logicalPos) {
    if (controller.connectModeActive) {
      final msg = controller.handleConnectTap(logicalPos);
      if (msg != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(msg)));
      } else {
        _showConnectElementPicker();
      }
      return;
    }

    if (controller.placeMnaMosMode) {
      final hit = controller.findElementAtPosition(logicalPos);
      if (hit == null) {
        controller.placeMnaMosAt(logicalPos);
      }
      return;
    }

    if (controller.placeMnaOpAmpMode) {
      final hit = controller.findElementAtPosition(logicalPos);
      if (hit == null) {
        controller.placeMnaOpAmpAt(logicalPos);
      }
      return;
    }

    if (controller.insertWireMode) {
      final info = controller.pickEmptyWirePointInfo(logicalPos);
      if (info != null) {
        final picked = info['pos'] as Offset;
        controller.selectedInsertionPoint = picked;
        controller.selectedInsertionPointInfo = info;
        _showInsertDialogAt(picked, info);
      } else {
        controller.selectedInsertionPoint = null;
        controller.selectedInsertionPointInfo = null;
      }
      return;
    }

    if (controller.addWireMode) {
      final hit = controller.findElementAtPosition(logicalPos);

      if (hit != null) {
        final element = hit['element'];

        if (element is Map &&
            (element['type'] == 'MOS_PIN' ||
                element['type'] == 'OPAMP_PIN' ||
                element['type'] == 'TERMINAL')) {
          final msg = controller.handleCanvasTapForWireByNode(
            element['nodeName']?.toString(),
          );

          if (msg != null && msg.isNotEmpty) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(msg)));
          }
          return;
        }
      }

      final msg = controller.handleCanvasTapForWire(logicalPos);
      if (msg != null && msg.isNotEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(msg)));
      }
      return;
    }

    if (controller.tapToAddMode) {
      final msg = controller.handleCanvasTapForParallel(
        logicalPos,
        hitRadius: (18 / _scaleN.value).clamp(8.0, 24.0),
      );
      if (msg != null && msg.isNotEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(msg)));
      }
      return;
    }
    if (controller.placeTerminalMode) {
      controller.placeTerminalAt(logicalPos);
      return;
    }
    if (controller.placeVinMode) {
      controller.placeVinAt(logicalPos);
      return;
    }
  }

  void _calculate() {
    final double amp = parseEngValue(_trAmpCtrl.text.trim()) ?? 0.0;
    final double vInput = controller.sourceType == 'Voltage' ? amp : 0.0;
    final double iInput = controller.sourceType == 'Current' ? amp : 0.0;
    final double freq = parseEngValue(_trFreqCtrl.text.trim()) ?? 1000.0;
    controller.calculate(vInput: vInput, iInput: iInput, freqInput: freq);
  }

  void _loadTextbookExample(VoidCallback load) {
    load();
    _voltageController.text = controller.vInputCached.toString();
    _currentController.text = controller.iInputCached.toString();
    _freqController.text = controller.frequency.toString();
    _vmainRController.text = controller.vmainInternalResistance.toString();
    _trAmpCtrl.text =
        (controller.sourceType == 'Voltage'
                ? controller.vInputCached
                : controller.iInputCached)
            .toString();
    _trFreqCtrl.text = controller.frequency.toString();
  }

  Future<void> _showConnectElementPicker() async {
    final nodeA = controller.connectNodeA;
    final nodeB = controller.connectNodeB;
    if (nodeA == null || nodeB == null) return;

    // Chain state — each entry: {type, name, value}
    final List<Map<String, String>> chain = [];
    bool exposeOutputNode = false;
    String type = 'R';
    final nameCtrl = TextEditingController();
    final valCtrl = TextEditingController(text: '10');
    final ctrlNodeACtrl = TextEditingController();
    final ctrlNodeBCtrl = TextEditingController();
    final ctrlSourceCtrl = TextEditingController();

    final vthCtrl = TextEditingController(text: '1.0');
    final ronCtrl = TextEditingController(text: '10');
    final roffCtrl = TextEditingController(text: '1000000');
    Map<String, String> buildBranchItem() {
      final val = valCtrl.text.trim().isEmpty
          ? controller.defaultValueForPublic(type)
          : valCtrl.text.trim();

      final item = <String, String>{
        'type': type,
        'name': nameCtrl.text.trim(),
        'value': val,
      };

      if (type == 'VCCS' || type == 'VCVS') {
        item['ctrlNodeA'] = ctrlNodeACtrl.text.trim();
        item['ctrlNodeB'] = ctrlNodeBCtrl.text.trim();
      }

      if (type == 'CCCS' || type == 'CCVS') {
        item['ctrlSource'] = ctrlSourceCtrl.text.trim();
      }

      if (type == 'NMOS' || type == 'PMOS') {
        item['gateNode'] = ctrlNodeACtrl.text.trim();
        item['vth'] = vthCtrl.text.trim();
        item['ron'] = ronCtrl.text.trim();
        item['roff'] = roffCtrl.text.trim();
      }

      return item;
    }

    void addToChain(StateSetter setLocal) {
      setLocal(() {
        chain.add(buildBranchItem());

        nameCtrl.clear();
        ctrlNodeACtrl.clear();
        ctrlNodeBCtrl.clear();
        ctrlSourceCtrl.clear();

        vthCtrl.text = '1.0';
        ronCtrl.text = '10';
        roffCtrl.text = '1000000';

        valCtrl.text = controller.defaultValueForPublic(type);
      });
    }

    final result = await showDialog<List<Map<String, String>>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final label =
              '${controller.shortPinName(nodeA)} ↔ ${controller.shortPinName(nodeB)}';
          return AlertDialog(
            title: Text('Add branch: $label'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ── Chain preview ──────────────────────────────
                  if (chain.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 6,
                        horizontal: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.teal.withValues(alpha: 0.07),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.teal.shade200),
                      ),
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (int i = 0; i < chain.length; i++) ...[
                            if (i > 0)
                              const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 2),
                                child: Text(
                                  '→',
                                  style: TextStyle(color: Colors.teal),
                                ),
                              ),
                            Chip(
                              label: Text(
                                '${chain[i]['name']?.isNotEmpty == true ? chain[i]['name']! : chain[i]['type']!}'
                                ' (${chain[i]['value']})',
                                style: const TextStyle(fontSize: 11),
                              ),
                              deleteIcon: const Icon(Icons.close, size: 14),
                              onDeleted: () =>
                                  setLocal(() => chain.removeAt(i)),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  // ── Element input ───────────────────────────────
                  Row(
                    children: [
                      const Text('Type: '),
                      const SizedBox(width: 8),
                      DropdownButton<String>(
                        value: type,
                        isDense: true,
                        items: const [
                          DropdownMenuItem(value: 'R', child: Text('R')),
                          DropdownMenuItem(value: 'L', child: Text('L')),
                          DropdownMenuItem(value: 'C', child: Text('C')),

                          DropdownMenuItem(value: 'VSRC', child: Text('VSRC')),
                          DropdownMenuItem(value: 'ISRC', child: Text('ISRC')),

                          DropdownMenuItem(value: 'VCCS', child: Text('VCCS')),
                          DropdownMenuItem(value: 'VCVS', child: Text('VCVS')),
                          DropdownMenuItem(value: 'CCCS', child: Text('CCCS')),
                          DropdownMenuItem(value: 'CCVS', child: Text('CCVS')),

                          DropdownMenuItem(value: 'NMOS', child: Text('NMOS')),
                          DropdownMenuItem(value: 'PMOS', child: Text('PMOS')),
                        ],
                        onChanged: (v) {
                          if (v == null) return;

                          setLocal(() {
                            type = v;

                            final cur = valCtrl.text.trim();

                            if (cur.isEmpty || parseEngValue(cur) == null) {
                              valCtrl.text = controller.defaultValueForPublic(
                                type,
                              );
                            } else {
                              // 如果用户刚才还停留在默认 1e3，也自动换成新类型默认值
                              if (cur == '10' || cur == '1000' || cur == '10') {
                                valCtrl.text = controller.defaultValueForPublic(
                                  type,
                                );
                              }
                            }
                          });
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Name (optional)',
                      isDense: true,
                    ),
                  ),

                  if (type != 'NMOS' && type != 'PMOS') ...[
                    const SizedBox(height: 6),
                    CompactComponentInput(
                      controller: valCtrl,
                      child: TextField(
                        controller: valCtrl,
                        decoration: InputDecoration(
                          labelText: 'Value (${controller.unitFor(type)})',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],

                  if (type == 'VCCS' || type == 'VCVS') ...[
                    const SizedBox(height: 6),
                    TextField(
                      controller: ctrlNodeACtrl,
                      decoration: const InputDecoration(
                        labelText: 'Control Node +',
                        isDense: true,
                        helperText: 'Example: n0',
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: ctrlNodeBCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Control Node -',
                        isDense: true,
                        helperText: 'Example: n1, leave empty for reference',
                      ),
                    ),
                  ],

                  if (type == 'CCCS' || type == 'CCVS') ...[
                    const SizedBox(height: 6),
                    TextField(
                      controller: ctrlSourceCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Control Branch',
                        isDense: true,
                        helperText: 'Example: VMAIN / R1 / VSENSE_R1',
                      ),
                    ),
                  ],

                  if (type == 'NMOS' || type == 'PMOS') ...[
                    const SizedBox(height: 6),
                    TextField(
                      controller: ctrlNodeACtrl,
                      decoration: const InputDecoration(
                        labelText: 'Gate Node G',
                        isDense: true,
                        helperText: 'Example: n0',
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: vthCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Vth',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: ronCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Ron (Ω)',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: roffCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Roff (Ω)',
                        isDense: true,
                      ),
                    ),
                  ],

                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => addToChain(setLocal),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add to chain'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.teal,
                      side: const BorderSide(color: Colors.teal),
                    ),
                  ),

                  const Divider(height: 18),

                  // ── Expose junction option ──────────────────────────
                  CheckboxListTile(
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    value: exposeOutputNode,
                    onChanged: (v) =>
                        setLocal(() => exposeOutputNode = v ?? false),
                    title: const Text(
                      'Generate junction at output',
                      style: TextStyle(fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Creates a new node after the last element '
                      'so you can branch or extend later.',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () {
                  final List<Map<String, String>> out =
                      List<Map<String, String>>.from(chain);

                  if (out.isEmpty) {
                    out.add(buildBranchItem());
                  }

                  Navigator.pop(ctx, out);
                },
                child: Text(chain.isEmpty ? 'Add' : 'Done (${chain.length})'),
              ),
            ],
          );
        },
      ),
    );

    if (result != null && result.isNotEmpty) {
      controller.addBridgeChain(
        nodeA: nodeA,
        nodeB: nodeB,
        elements: result,
        exposeOutputNode: exposeOutputNode,
      );
    } else {
      controller.clearConnectNodes();
    }

    nameCtrl.dispose();
    valCtrl.dispose();

    ctrlNodeACtrl.dispose();
    ctrlNodeBCtrl.dispose();
    ctrlSourceCtrl.dispose();

    vthCtrl.dispose();
    ronCtrl.dispose();
    roffCtrl.dispose();
  }

  String _fmtEng(double x, {int frac = 3}) {
    if (x.isNaN) return 'NaN';
    if (x.isInfinite) return x.isNegative ? '-∞' : '∞';
    if (x == 0) return '0';

    const units = {
      -12: 'p',
      -9: 'n',
      -6: 'u',
      -3: 'm',
      0: '',
      3: 'k',
      6: 'M',
      9: 'G',
    };

    double absX = x.abs();
    int exp = (log(absX) / ln10).floor();
    int engExp = (exp ~/ 3) * 3;

    if (engExp > 9) engExp = 9;
    if (engExp < -12) engExp = -12;

    double value = x / pow(10, engExp);

    String prefix = units[engExp] ?? '';

    String num = value.toDisplay();

    return '$num$prefix';
  }

  double? parseEngValue(String input) {
    final s = input.trim().replaceAll('Ω', '').replaceAll(' ', '');
    if (s.isEmpty) return null;

    final match = RegExp(
      r'^([-+]?\d*\.?\d+(?:[eE][-+]?\d+)?)([a-zA-Zμµ]*)$',
    ).firstMatch(s);

    if (match == null) return double.tryParse(s);

    final num = double.tryParse(match.group(1)!);
    if (num == null) return null;

    final suffix = match.group(2) ?? '';

    final scale = switch (suffix) {
      '' => 1.0,
      'p' || 'P' => 1e-12,
      'n' || 'N' => 1e-9,
      'u' || 'U' || 'μ' || 'µ' => 1e-6,
      'm' => 1e-3,
      'k' || 'K' => 1e3,
      'M' => 1e6,
      'g' || 'G' => 1e9,
      _ => double.nan,
    };

    if (scale.isNaN) return null;
    return num * scale;
  }

  String _fmtComplex(Complex? z, {int frac = 3, String unit = ''}) {
    if (z == null) return '?';

    final double re = z.real;
    final double im = z.imag;

    if (re.isNaN || re.isInfinite || im.isNaN || im.isInfinite) {
      return z.toString();
    }

    final String reStr = _fmtEng(re, frac: frac);
    final String imStr = _fmtEng(im.abs(), frac: frac);
    final String sign = im >= 0 ? '+' : '-';

    return '$reStr $sign ${imStr}j${unit.isNotEmpty ? ' $unit' : ''}';
  }

  String _fmtValue(double? x, {String unit = '', int frac = 3}) {
    if (x == null) return '?';
    return '${_fmtEng(x, frac: frac)}${unit.isNotEmpty ? ' $unit' : ''}';
  }

  Widget _buildModeIndicator() {
    if (controller.placeMnaOpAmpMode) {
      return Container(
        padding: const EdgeInsets.all(8),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: Colors.deepPurple.withOpacity(0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.deepPurple),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            Row(
              children: [
                Icon(Icons.control_point, color: Colors.deepPurple, size: 16),
                SizedBox(width: 8),
                Text(
                  'MNA op amp placement mode is active',
                  style: TextStyle(
                    color: Colors.deepPurple,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            SizedBox(height: 4),
            Text(
              'Click an empty canvas area to place an op amp',
              style: TextStyle(fontSize: 12, color: Colors.deepPurple),
            ),
          ],
        ),
      );
    }

    if (controller.tapToAddMode) {
      return Container(
        padding: const EdgeInsets.all(8),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: Colors.blue.withOpacity(0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.blue),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.info, color: Colors.blue, size: 16),
                SizedBox(width: 8),
                Text(
                  'Parallel mode is active',
                  style: TextStyle(
                    color: Colors.blue,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            SizedBox(height: 4),
            Text(
              (controller.groups.isNotEmpty || controller.editableTopology)
                  ? '${controller.tapHelpText}. For multiple components, select the two outer endpoints.'
                  : 'You can now see and select both component endpoints to add a parallel branch',
              style: TextStyle(fontSize: 12, color: Colors.blue),
            ),
          ],
        ),
      );
    }

    if (controller.addWireMode) {
      return Container(
        padding: const EdgeInsets.all(8),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: Colors.green.withOpacity(0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.green),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.info, color: Colors.green, size: 16),
                SizedBox(width: 8),
                Text(
                  'Wire mode is active',
                  style: TextStyle(
                    color: Colors.green,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            SizedBox(height: 4),
            Text(
              'Click two nodes to add a wire connection',
              style: TextStyle(fontSize: 12, color: Colors.green),
            ),
          ],
        ),
      );
    }

    return SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Circuit Simulator'),
        actions: [
          IconButton(
            tooltip: 'Restart',
            onPressed: () {
              controller.restartCircuit();

              _userInteracted = false;
              if (_lastCanvasSize != Size.zero) {
                _fitToView(_lastCanvasSize);
              }
            },
            icon: const Icon(Icons.restart_alt),
          ),
          IconButton(
            tooltip: 'Fit to Screen',
            onPressed: () {
              _userInteracted = false;
              if (_lastCanvasSize != Size.zero) _fitToView(_lastCanvasSize);
            },
            icon: const Icon(Icons.fit_screen),
          ),
          IconButton(
            tooltip: 'Reset View',
            onPressed: () {
              _scaleN.value = 1.0;
              _offsetN.value = Offset.zero;
            },
            icon: const Icon(Icons.center_focus_strong),
          ),
          IconButton(
            tooltip: _rightPanelCollapsed
                ? 'Show right panel'
                : 'Hide right panel',
            onPressed: () {
              setState(() {
                _rightPanelCollapsed = !_rightPanelCollapsed;
              });
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _lastCanvasSize != Size.zero) {
                  _fitToView(_lastCanvasSize);
                }
              });
            },
            icon: Icon(
              _rightPanelCollapsed
                  ? Icons.keyboard_double_arrow_left
                  : Icons.keyboard_double_arrow_right,
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: Container(
              color: Colors.white,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final available = Size(
                    constraints.maxWidth,
                    constraints.maxHeight,
                  );
                  final sizeChanged = available != _lastCanvasSize;
                  _lastCanvasSize = available;

                  if (!_didAutoFit) {
                    _didAutoFit = true;

                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted) return;
                      _fitToView(available);
                    });
                  } else if (sizeChanged && !_userInteracted) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted) return;
                      _fitToView(available);
                    });
                  }

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,

                    onTapDown: (d) =>
                        _handleCanvasTap(_toLogical(d.localPosition)),

                    onSecondaryTapDown: (details) {
                      _handleRightClick(
                        localPos: _toLogical(details.localPosition),
                        globalPos: details.globalPosition,
                      );
                    },

                    onLongPressStart: (details) {
                      _handleRightClick(
                        localPos: _toLogical(details.localPosition),
                        globalPos: details.globalPosition,
                      );
                    },

                    onScaleStart: (details) {
                      _userInteracted = true;
                      _startScale = _scaleN.value;

                      _startFocalLocal = details.localFocalPoint;
                      _startFocalLogical = _toLogical(_startFocalLocal);
                    },
                    onScaleUpdate: (details) {
                      final nextScale = (_startScale * details.scale).clamp(
                        0.01,
                        3.0,
                      );
                      final nextOffset =
                          details.localFocalPoint -
                          _startFocalLogical * nextScale;

                      _scaleN.value = nextScale;
                      _offsetN.value = nextOffset;
                    },

                    child: AnimatedBuilder(
                      animation: Listenable.merge([
                        controller,
                        _scaleN,
                        _offsetN,
                      ]),
                      builder: (_, __) {
                        return RepaintBoundary(
                          child: CustomPaint(
                            painter: RingCircuitPainter(
                              groups: controller.groups
                                  .map((e) => e.toMap())
                                  .toList(),
                              voltage: controller.voltageMag,
                              current: controller.currentMag,
                              sourceType: controller.sourceType,
                              highlightNode:
                                  controller.parallelStartNode ??
                                  controller.highlightNode,
                              onPositions: controller.recordPositions,
                              onNodePositions: (nodes) {
                                controller.recordNodePositions(nodes);
                              },
                              nodePositions: controller.nodePositions,
                              wireConnections: controller.wireConnections,
                              emptyWirePositions: controller.emptyWirePositions,
                              selectedInsertionPoint:
                                  controller.selectedInsertionPoint,
                              insertWireMode: controller.insertWireMode,
                              showAllNodes: controller.showAllNodes,
                              viewScale: _scaleN.value,
                              viewOffset: _offsetN.value,
                              designSize: controller.circuitDesignSize,
                              highlightElement: controller.highlightElement,
                              wires: controller.wires,
                              mnaOpAmps: controller.mnaOpAmps,
                              mnaMosfets: controller.mnaMosfets,
                              nodeLabelBuilder: (nodeName) {
                                return controller.shortPinName(nodeName);
                              },
                              terminals: controller.terminals,
                              controller: controller,
                            ),
                            child: const SizedBox.expand(),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ),

          Positioned(
            top: 0,
            right: 0,
            bottom: 0,
            width: _rightPanelCollapsed ? 0.0 : _rightPanelW,
            child: AnimatedBuilder(
              animation: controller,
              builder: (_, __) {
                return Container(
                  color: Colors.white.withOpacity(0.92),
                  child: Material(
                    elevation: 4,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final totalH = constraints.maxHeight;

                          const calcTitleH = 30.0;
                          const gapBeforeTitle = 6.0;
                          const gapAfterTitle = 8.0;

                          final usableH =
                              totalH -
                              _splitterH -
                              calcTitleH -
                              gapBeforeTitle -
                              gapAfterTitle;

                          const minPaneH = 120.0;

                          final double topH;
                          final double bottomH;

                          if (usableH <= minPaneH * 2) {
                            topH = usableH * 0.5;
                            bottomH = usableH * 0.5;
                          } else {
                            final maxTopH = usableH - minPaneH;
                            topH = (usableH * _rightTopRatio)
                                .clamp(minPaneH, maxTopH)
                                .toDouble();
                            bottomH = usableH - topH;
                          }

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                height: topH,
                                child: SingleChildScrollView(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      const Text(
                                        'Source & Simulation',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 8),

                                      // Row 1: Source type + Rinternal
                                      Row(
                                        children: [
                                          Expanded(
                                            flex: 2,
                                            child: InputDecorator(
                                              decoration: const InputDecoration(
                                                labelText: 'Type',
                                                isDense: true,
                                                border: OutlineInputBorder(),
                                              ),
                                              child: DropdownButtonHideUnderline(
                                                child: DropdownButton<String>(
                                                  value: controller.sourceType,
                                                  isDense: true,
                                                  isExpanded: true,
                                                  items: const [
                                                    DropdownMenuItem(
                                                      value: 'Voltage',
                                                      child: Text('Voltage'),
                                                    ),
                                                    DropdownMenuItem(
                                                      value: 'Current',
                                                      child: Text('Current'),
                                                    ),
                                                  ],
                                                  onChanged: (v) {
                                                    setState(
                                                      () =>
                                                          controller
                                                                  .sourceType =
                                                              v ?? 'Voltage',
                                                    );
                                                    _calculate();
                                                  },
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: TextField(
                                              controller: _vmainRController,
                                              decoration: const InputDecoration(
                                                labelText: 'Rint (Ω)',
                                                isDense: true,
                                                border: OutlineInputBorder(),
                                              ),
                                              style: const TextStyle(
                                                fontSize: 12,
                                              ),
                                              onChanged: (v) {
                                                final r = parseEngValue(v);
                                                if (r == null || r < 0) return;
                                                controller
                                                        .vmainInternalResistance =
                                                    r;
                                                _calculate();
                                              },
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),

                                      // Row 2: Amplitude + Frequency (shared for AC & transient)
                                      Row(
                                        children: [
                                          Expanded(
                                            child: TextField(
                                              controller: _trAmpCtrl,
                                              decoration: InputDecoration(
                                                labelText:
                                                    controller.sourceType ==
                                                        'Voltage'
                                                    ? 'Amp (V)'
                                                    : 'Amp (A)',
                                                isDense: true,
                                                border:
                                                    const OutlineInputBorder(),
                                              ),
                                              style: const TextStyle(
                                                fontSize: 12,
                                              ),
                                              onChanged: (_) => _calculate(),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: TextField(
                                              controller: _trFreqCtrl,
                                              decoration: const InputDecoration(
                                                labelText: 'Freq (Hz)',
                                                isDense: true,
                                                border: OutlineInputBorder(),
                                              ),
                                              style: const TextStyle(
                                                fontSize: 12,
                                              ),
                                              onChanged: (_) => _calculate(),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),

                                      // Row 3: Waveform type + Offset
                                      Row(
                                        children: [
                                          Expanded(
                                            child: InputDecorator(
                                              decoration: const InputDecoration(
                                                labelText: 'Waveform',
                                                isDense: true,
                                                border: OutlineInputBorder(),
                                              ),
                                              child: DropdownButtonHideUnderline(
                                                child:
                                                    DropdownButton<
                                                      SourceWaveformType
                                                    >(
                                                      value: controller
                                                          .transientWaveformType,
                                                      isDense: true,
                                                      isExpanded: true,
                                                      items: SourceWaveformType
                                                          .values
                                                          .map(
                                                            (t) =>
                                                                DropdownMenuItem(
                                                                  value: t,
                                                                  child: Text(
                                                                    t.name,
                                                                  ),
                                                                ),
                                                          )
                                                          .toList(),
                                                      onChanged: (v) {
                                                        if (v != null)
                                                          setState(
                                                            () =>
                                                                controller
                                                                        .transientWaveformType =
                                                                    v,
                                                          );
                                                      },
                                                    ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: TextField(
                                              controller: _trOffsetCtrl,
                                              decoration: const InputDecoration(
                                                labelText: 'Offset',
                                                isDense: true,
                                                border: OutlineInputBorder(),
                                              ),
                                              style: const TextStyle(
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),

                                      // Row 3.5: Pulse parameters (only for pulse waveform)
                                      if (controller.transientWaveformType ==
                                          SourceWaveformType.pulse) ...[
                                        Row(
                                          children: [
                                            Expanded(
                                              child: TextField(
                                                controller: _trPulseLowCtrl,
                                                decoration:
                                                    const InputDecoration(
                                                      labelText: 'Low (V)',
                                                      isDense: true,
                                                      border:
                                                          OutlineInputBorder(),
                                                    ),
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: TextField(
                                                controller: _trPulseHighCtrl,
                                                decoration:
                                                    const InputDecoration(
                                                      labelText: 'High (V)',
                                                      isDense: true,
                                                      border:
                                                          OutlineInputBorder(),
                                                    ),
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: TextField(
                                                controller: _trDutyCtrl,
                                                decoration:
                                                    const InputDecoration(
                                                      labelText: 'Duty (%)',
                                                      isDense: true,
                                                      border:
                                                          OutlineInputBorder(),
                                                    ),
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                      ],

                                      // Row 3.6: Ramp parameters (only for ramp waveform)
                                      if (controller.transientWaveformType ==
                                          SourceWaveformType.ramp) ...[
                                        Row(
                                          children: [
                                            Expanded(
                                              child: TextField(
                                                controller: _trRampStartCtrl,
                                                decoration:
                                                    const InputDecoration(
                                                      labelText: 'Start (V)',
                                                      isDense: true,
                                                      border:
                                                          OutlineInputBorder(),
                                                    ),
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: TextField(
                                                controller: _trRampEndCtrl,
                                                decoration:
                                                    const InputDecoration(
                                                      labelText: 'End (V)',
                                                      isDense: true,
                                                      border:
                                                          OutlineInputBorder(),
                                                    ),
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: TextField(
                                                controller: _trRampTimeCtrl,
                                                decoration:
                                                    const InputDecoration(
                                                      labelText: 'Rise Time',
                                                      isDense: true,
                                                      border:
                                                          OutlineInputBorder(),
                                                    ),
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                      ],

                                      // Row 4: Stop time + dt (transient)
                                      Row(
                                        children: [
                                          Expanded(
                                            child: TextField(
                                              controller: _tStopCtrl,
                                              decoration: const InputDecoration(
                                                labelText: 'Stop',
                                                isDense: true,
                                                border: OutlineInputBorder(),
                                              ),
                                              style: const TextStyle(
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: TextField(
                                              controller: _dtCtrl,
                                              decoration: const InputDecoration(
                                                labelText: 'dt',
                                                isDense: true,
                                                border: OutlineInputBorder(),
                                              ),
                                              style: const TextStyle(
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),

                                      // Action buttons
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          ElevatedButton(
                                            onPressed: _calculate,
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: Colors.blue,
                                              foregroundColor: Colors.white,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 8,
                                                  ),
                                            ),
                                            child: const Text(
                                              'Recalculate',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                          ),
                                          ElevatedButton(
                                            onPressed: () {
                                              controller.transientTStop =
                                                  parseEngValue(
                                                    _tStopCtrl.text.trim(),
                                                  ) ??
                                                  5e-3;

                                              controller.transientDt =
                                                  parseEngValue(
                                                    _dtCtrl.text.trim(),
                                                  ) ??
                                                  10e-6;

                                              controller.transientAmplitude =
                                                  parseEngValue(
                                                    _trAmpCtrl.text.trim(),
                                                  ) ??
                                                  10.0;

                                              controller.transientFrequency =
                                                  parseEngValue(
                                                    _trFreqCtrl.text.trim(),
                                                  ) ??
                                                  1000.0;

                                              controller.transientOffset =
                                                  parseEngValue(
                                                    _trOffsetCtrl.text.trim(),
                                                  ) ??
                                                  0.0;

                                              // Pulse parameters
                                              controller.transientPulseLow =
                                                  parseEngValue(
                                                    _trPulseLowCtrl.text.trim(),
                                                  ) ??
                                                  0.0;

                                              controller.transientPulseHigh =
                                                  parseEngValue(
                                                    _trPulseHighCtrl.text
                                                        .trim(),
                                                  ) ??
                                                  10.0;

                                              final dutyPercent =
                                                  parseEngValue(
                                                    _trDutyCtrl.text.trim(),
                                                  ) ??
                                                  50.0;

                                              controller.transientDuty =
                                                  (dutyPercent / 100.0).clamp(
                                                    0.0,
                                                    1.0,
                                                  );

                                              // Ramp parameters
                                              controller.transientRampStart =
                                                  parseEngValue(
                                                    _trRampStartCtrl.text
                                                        .trim(),
                                                  ) ??
                                                  0.0;

                                              controller.transientRampEnd =
                                                  parseEngValue(
                                                    _trRampEndCtrl.text.trim(),
                                                  ) ??
                                                  10.0;

                                              controller.transientRampTime =
                                                  parseEngValue(
                                                    _trRampTimeCtrl.text.trim(),
                                                  ) ??
                                                  0.001;

                                              if (controller
                                                          .loadedCircuitKind ==
                                                      'cmos_inverter' ||
                                                  controller
                                                          .loadedCircuitKind ==
                                                      'nmos_cs_amp' ||
                                                  controller
                                                          .loadedCircuitKind ==
                                                      'nmos_source_follower' ||
                                                  controller
                                                          .loadedCircuitKind ==
                                                      'mos_diff_pair') {
                                                controller.runMosTransient();
                                              } else if (controller
                                                  .loadedCircuitKind
                                                  .startsWith('opamp_')) {
                                                controller
                                                    .runOpAmpPresetTransient();
                                              } else {
                                                controller
                                                    .runTransientFromCircuit();
                                              }
                                            },
                                            style: ElevatedButton.styleFrom(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 8,
                                                  ),
                                            ),
                                            child: const Text(
                                              'Run Transient',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                          ),
                                          if (controller
                                              .transientWaveforms
                                              .isNotEmpty)
                                            OutlinedButton(
                                              onPressed:
                                                  _showTransientWaveforms,
                                              style: OutlinedButton.styleFrom(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 8,
                                                    ),
                                              ),
                                              child: const Text(
                                                'View',
                                                style: TextStyle(fontSize: 12),
                                              ),
                                            ),
                                        ],
                                      ),

                                      const SizedBox(height: 12),
                                      const Text('Example Circuits'),

                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          // ── Op-Amp Examples ───────────
                                          const Text(
                                            'Op-Amp Examples',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF37474F),
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 6,
                                            children: [
                                              ElevatedButton(
                                                onPressed: () => controller
                                                    .loadPrettyInvertingOpAmpExample(),
                                                child: const Text(
                                                  'Inverting Amplifier',
                                                ),
                                              ),
                                              ElevatedButton(
                                                onPressed: () => controller
                                                    .loadPrettyNonInvertingOpAmpExample(),
                                                child: const Text(
                                                  'Noninverting Amplifier',
                                                ),
                                              ),
                                              ElevatedButton(
                                                onPressed: () => controller
                                                    .loadPrettyFollowerExample(),
                                                child: const Text(
                                                  'Voltage Follower',
                                                ),
                                              ),
                                              ElevatedButton(
                                                onPressed: () => controller
                                                    .loadPrettyInvertingSummerExample(),
                                                child: const Text(
                                                  'Inverting Summer',
                                                ),
                                              ),
                                              ElevatedButton(
                                                onPressed: () => controller
                                                    .loadPrettyDifferenceAmpExample(),
                                                child: const Text(
                                                  'Difference Amplifier',
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 12),

                                          // ── MOS / CMOS Examples ───────
                                          const Text(
                                            'MOS / CMOS Examples',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF37474F),
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 6,
                                            children: [
                                              ElevatedButton(
                                                onPressed: () => controller
                                                    .loadCmosInverterExample(),
                                                child: const Text(
                                                  'CMOS Inverter',
                                                ),
                                              ),
                                              ElevatedButton(
                                                onPressed: () => controller
                                                    .loadNmosCommonSourceExample(),
                                                child: const Text(
                                                  'NMOS CS Amp',
                                                ),
                                              ),
                                              ElevatedButton(
                                                onPressed: () => controller
                                                    .loadNmosSourceFollowerExample(),
                                                child: const Text(
                                                  'NMOS Source Follower',
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 12),

                                          // ── Differential Pair Examples ─
                                          const Text(
                                            'Differential Pair Examples',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF37474F),
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 6,
                                            children: [
                                              ElevatedButton(
                                                onPressed: () => controller
                                                    .loadMosDifferentialPairExample(),
                                                child: const Text(
                                                  'MOS Diff Pair',
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 12),

                                          // ── Textbook Examples ─────────
                                          const Text(
                                            'Textbook Examples',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF37474F),
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 6,
                                            children: [
                                              ElevatedButton(
                                                onPressed: () {
                                                  _loadTextbookExample(
                                                    controller.example2,
                                                  );
                                                },
                                                child: const Text(
                                                  'Textbook 2.3',
                                                ),
                                              ),
                                              ElevatedButton(
                                                onPressed: () {
                                                  _loadTextbookExample(
                                                    controller.example4,
                                                  );
                                                },
                                                child: const Text(
                                                  'Textbook 4.2',
                                                ),
                                              ),
                                              ElevatedButton(
                                                onPressed: () {
                                                  _loadTextbookExample(
                                                    controller.example5,
                                                  );
                                                },
                                                child: const Text(
                                                  'Textbook 5.3',
                                                ),
                                              ),
                                              ElevatedButton(
                                                onPressed: () {
                                                  _loadTextbookExample(
                                                    controller
                                                        .exampleFigure49Vab,
                                                  );
                                                },
                                                child: const Text(
                                                  'Textbook 12.4',
                                                ),
                                              ),
                                              ElevatedButton(
                                                onPressed: () {
                                                  _loadTextbookExample(
                                                    controller
                                                        .exampleSeriesRParallelCLC,
                                                  );
                                                },
                                                child: const Text(
                                                  'Textbook 13.4',
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 16),

                                          // ── Analysis buttons (context-sensitive) ──
                                          if (controller.loadedCircuitKind ==
                                              'mos_diff_pair') ...[
                                            const Text(
                                              'MOS Diff Pair — Analysis',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF00695C),
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: [
                                                ElevatedButton(
                                                  onPressed: () => controller
                                                      .runMosDiffPairDcCheck(),
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                        backgroundColor:
                                                            const Color(
                                                              0xFF00838F,
                                                            ),
                                                        foregroundColor:
                                                            Colors.white,
                                                      ),
                                                  child: const Text('DC Check'),
                                                ),
                                                ElevatedButton(
                                                  onPressed: () => controller
                                                      .runMosDiffPairVidSweep(),
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                        backgroundColor:
                                                            const Color(
                                                              0xFF00695C,
                                                            ),
                                                        foregroundColor:
                                                            Colors.white,
                                                      ),
                                                  child: const Text(
                                                    'Vid Sweep',
                                                  ),
                                                ),
                                                // Gain Check hidden
                                                ElevatedButton(
                                                  onPressed: () => controller
                                                      .runMosDiffPairVcmRangeCheck(),
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                        backgroundColor:
                                                            const Color(
                                                              0xFFB71C1C,
                                                            ),
                                                        foregroundColor:
                                                            Colors.white,
                                                      ),
                                                  child: const Text(
                                                    'Vcm Range',
                                                  ),
                                                ),
                                                ElevatedButton(
                                                  onPressed: () => controller
                                                      .runMosDiffPairCmrrCheck(),
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                        backgroundColor:
                                                            const Color(
                                                              0xFF1565C0,
                                                            ),
                                                        foregroundColor:
                                                            Colors.white,
                                                      ),
                                                  child: const Text(
                                                    'CMRR Check',
                                                  ),
                                                ),
                                                ElevatedButton(
                                                  onPressed: () => controller
                                                      .runMosDiffPairFullValidation(),
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                        backgroundColor:
                                                            const Color(
                                                              0xFF2E7D32,
                                                            ),
                                                        foregroundColor:
                                                            Colors.white,
                                                      ),
                                                  child: const Text(
                                                    'Full Validation',
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 12),
                                          ],

                                          if (controller.loadedCircuitKind ==
                                              'active_load_diff_pair') ...[
                                            const Text(
                                              'Active-Load Diff Pair — Analysis',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF00695C),
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: [
                                                ElevatedButton(
                                                  onPressed: () => controller
                                                      .runActiveLoadDiffPairDcCheck(),
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                        backgroundColor:
                                                            const Color(
                                                              0xFF00695C,
                                                            ),
                                                        foregroundColor:
                                                            Colors.white,
                                                      ),
                                                  child: const Text('DC Check'),
                                                ),
                                                ElevatedButton(
                                                  onPressed: () => controller
                                                      .runActiveLoadDiffPairGainCheck(),
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                        backgroundColor:
                                                            const Color(
                                                              0xFF4527A0,
                                                            ),
                                                        foregroundColor:
                                                            Colors.white,
                                                      ),
                                                  child: const Text(
                                                    'Gain Check',
                                                  ),
                                                ),
                                                ElevatedButton(
                                                  onPressed: () => controller
                                                      .runActiveLoadOutputSwingCheck(),
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                        backgroundColor:
                                                            const Color(
                                                              0xFFB71C1C,
                                                            ),
                                                        foregroundColor:
                                                            Colors.white,
                                                      ),
                                                  child: const Text(
                                                    'Output Swing',
                                                  ),
                                                ),
                                                ElevatedButton(
                                                  onPressed: () => controller
                                                      .runActiveLoadDiffPairFullValidation(),
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                        backgroundColor:
                                                            const Color(
                                                              0xFF2E7D32,
                                                            ),
                                                        foregroundColor:
                                                            Colors.white,
                                                      ),
                                                  child: const Text(
                                                    'Full Validation',
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 12),
                                          ],

                                          if (controller.loadedCircuitKind ==
                                              'cmos_inverter') ...[
                                            const SizedBox(height: 4),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: [
                                                ElevatedButton(
                                                  onPressed: () =>
                                                      controller.runCmosVtc(),
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                        backgroundColor:
                                                            const Color(
                                                              0xFF1565C0,
                                                            ),
                                                        foregroundColor:
                                                            Colors.white,
                                                      ),
                                                  child: const Text('CMOS VTC'),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 12),
                                          ],

                                          if (controller.loadedCircuitKind ==
                                              'nmos_cs_amp') ...[
                                            const SizedBox(height: 4),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: [
                                                SizedBox(
                                                  width: 100,
                                                  child: TextField(
                                                    controller: _acCloadCtrl,
                                                    decoration:
                                                        const InputDecoration(
                                                          labelText: 'Cload',
                                                          hintText: '10p',
                                                          border:
                                                              OutlineInputBorder(),
                                                          isDense: true,
                                                        ),
                                                  ),
                                                ),
                                                ElevatedButton(
                                                  onPressed: () {
                                                    final cload =
                                                        parseEngValue(
                                                          _acCloadCtrl.text
                                                              .trim(),
                                                        ) ??
                                                        10e-12;
                                                    controller.runAcSweep(
                                                      cload: cload,
                                                    );
                                                  },
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                        backgroundColor:
                                                            const Color(
                                                              0xFF2E7D32,
                                                            ),
                                                        foregroundColor:
                                                            Colors.white,
                                                      ),
                                                  child: const Text(
                                                    'Run AC Sweep',
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 12),
                                          ],

                                          if (controller.loadedCircuitKind ==
                                              'nmos_source_follower') ...[
                                            const SizedBox(height: 4),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: [
                                                ElevatedButton(
                                                  onPressed: () => controller
                                                      .runNmosSourceFollowerCheck(),
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                        backgroundColor:
                                                            const Color(
                                                              0xFF6A1B9A,
                                                            ),
                                                        foregroundColor:
                                                            Colors.white,
                                                      ),
                                                  child: const Text(
                                                    'SF Gain Check',
                                                  ),
                                                ),
                                                SizedBox(
                                                  width: 100,
                                                  child: TextField(
                                                    controller: _acCloadCtrl,
                                                    decoration:
                                                        const InputDecoration(
                                                          labelText: 'Cload',
                                                          hintText: '10p',
                                                          border:
                                                              OutlineInputBorder(),
                                                          isDense: true,
                                                        ),
                                                  ),
                                                ),
                                                ElevatedButton(
                                                  onPressed: () {
                                                    final cload =
                                                        parseEngValue(
                                                          _acCloadCtrl.text
                                                              .trim(),
                                                        ) ??
                                                        10e-12;
                                                    controller
                                                        .runSourceFollowerAcSweep(
                                                          cload: cload,
                                                        );
                                                  },
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                        backgroundColor:
                                                            const Color(
                                                              0xFF2E7D32,
                                                            ),
                                                        foregroundColor:
                                                            Colors.white,
                                                      ),
                                                  child: const Text(
                                                    'Run AC Sweep',
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 12),
                                          ],
                                        ],
                                      ),

                                      Wrap(
                                        spacing: 8,
                                        children: [
                                          TextField(
                                            controller: _vinController,
                                            keyboardType: TextInputType.text,
                                            decoration: const InputDecoration(
                                              labelText: 'VIN Voltage (V)',
                                            ),
                                            onChanged: (v) {
                                              final vin = parseEngValue(v);
                                              if (vin == null) return;

                                              controller.setTerminalVoltage(
                                                'VIN',
                                                vin,
                                              );
                                              _calculate();
                                            },
                                          ),
                                        ],
                                      ),

                                      const SizedBox(height: 18),
                                      const Divider(),

                                      const Text(
                                        'Edit Mode',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 10),

                                      _buildModeIndicator(),

                                      if (controller.editableTextbookTopology)
                                        const Padding(
                                          padding: EdgeInsets.only(bottom: 12),
                                          child: Text(
                                            'Editable circuit: use Insert to create junctions, '
                                            'Use Add Parallel to connect two endpoints, including endpoints on different branches.',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.blueGrey,
                                            ),
                                          ),
                                        ),

                                      Row(
                                        children: [
                                          const Text('ComponentType: '),
                                          const SizedBox(width: 8),
                                          DropdownButton<String>(
                                            value: controller.newElementType,
                                            items: const [
                                              DropdownMenuItem(
                                                value: 'R',
                                                child: Text('R'),
                                              ),
                                              DropdownMenuItem(
                                                value: 'L',
                                                child: Text('L'),
                                              ),
                                              DropdownMenuItem(
                                                value: 'C',
                                                child: Text('C'),
                                              ),
                                              DropdownMenuItem(
                                                value: 'ISRC',
                                                child: Text('ISRC'),
                                              ),
                                              DropdownMenuItem(
                                                value: 'VSRC',
                                                child: Text('VSRC'),
                                              ),
                                              DropdownMenuItem(
                                                value: 'VCCS',
                                                child: Text('VCCS'),
                                              ),
                                              DropdownMenuItem(
                                                value: 'VCVS',
                                                child: Text('VCVS'),
                                              ),
                                              DropdownMenuItem(
                                                value: 'CCCS',
                                                child: Text('CCCS'),
                                              ),
                                              DropdownMenuItem(
                                                value: 'CCVS',
                                                child: Text('CCVS'),
                                              ),
                                              DropdownMenuItem(
                                                value: 'NMOS',
                                                child: Text('NMOS'),
                                              ),
                                              DropdownMenuItem(
                                                value: 'PMOS',
                                                child: Text('PMOS'),
                                              ),
                                            ],
                                            onChanged: (v) {
                                              setState(() {
                                                controller.newElementType =
                                                    v ?? 'R';
                                              });
                                            },
                                          ),
                                        ],
                                      ),

                                      const SizedBox(height: 8),

                                      OutlinedButton(
                                        onPressed: () {
                                          controller.toggleInsertWireMode();
                                        },
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor:
                                              controller.insertWireMode
                                              ? Colors.white
                                              : Colors.blue,
                                          backgroundColor:
                                              controller.insertWireMode
                                              ? Colors.blue
                                              : null,
                                          side: const BorderSide(
                                            color: Colors.blue,
                                          ),
                                        ),
                                        child: Text(
                                          controller.insertWireMode
                                              ? 'Exit Insert Mode'
                                              : 'Insert Component (blue point)',
                                        ),
                                      ),

                                      const SizedBox(height: 8),

                                      OutlinedButton(
                                        onPressed: () {
                                          controller.toggleTapToAdd();
                                        },
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor:
                                              controller.tapToAddMode
                                              ? Colors.white
                                              : Colors.blue,
                                          backgroundColor:
                                              controller.tapToAddMode
                                              ? Colors.blue
                                              : null,
                                          side: const BorderSide(
                                            color: Colors.blue,
                                          ),
                                        ),
                                        child: Text(
                                          controller.tapToAddMode
                                              ? 'Cancel Add Parallel'
                                              : 'Add Parallel (two points)',
                                        ),
                                      ),

                                      const SizedBox(height: 8),

                                      OutlinedButton(
                                        onPressed: () {
                                          controller.toggleAddWireMode();
                                        },
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor:
                                              controller.addWireMode
                                              ? Colors.white
                                              : Colors.green,
                                          backgroundColor:
                                              controller.addWireMode
                                              ? Colors.green
                                              : null,
                                          side: const BorderSide(
                                            color: Colors.green,
                                          ),
                                        ),
                                        child: Text(
                                          controller.addWireMode
                                              ? 'CancelWire Mode'
                                              : 'Add Wire',
                                        ),
                                      ),

                                      const SizedBox(height: 8),

                                      OutlinedButton(
                                        onPressed: () {
                                          controller.togglePlaceMnaOpAmpMode();
                                        },
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor:
                                              controller.placeMnaOpAmpMode
                                              ? Colors.white
                                              : Colors.deepPurple,
                                          backgroundColor:
                                              controller.placeMnaOpAmpMode
                                              ? Colors.deepPurple
                                              : null,
                                          side: const BorderSide(
                                            color: Colors.deepPurple,
                                          ),
                                        ),
                                        child: Text(
                                          controller.placeMnaOpAmpMode
                                              ? 'Cancel Op Amp Placement'
                                              : 'Add Op Amp',
                                        ),
                                      ),

                                      OutlinedButton(
                                        onPressed: () {
                                          controller.togglePlaceMnaMosMode(
                                            'NMOS',
                                          );
                                        },
                                        child: Text(
                                          controller.placeMnaMosMode &&
                                                  controller.pendingMosType ==
                                                      'NMOS'
                                              ? 'Cancel NMOS Placement'
                                              : 'Add NMOS',
                                        ),
                                      ),

                                      OutlinedButton(
                                        onPressed: () {
                                          controller.togglePlaceMnaMosMode(
                                            'PMOS',
                                          );
                                        },
                                        child: Text(
                                          controller.placeMnaMosMode &&
                                                  controller.pendingMosType ==
                                                      'PMOS'
                                              ? 'Cancel PMOS Placement'
                                              : 'Add PMOS',
                                        ),
                                      ),

                                      OutlinedButton(
                                        onPressed: () {
                                          controller.togglePlaceTerminalMode(
                                            'VOUT',
                                          );
                                        },
                                        child: Text(
                                          controller.placeTerminalMode &&
                                                  controller
                                                          .pendingTerminalType ==
                                                      'VOUT'
                                              ? 'Cancel VOUT Placement'
                                              : 'Add VOUT',
                                        ),
                                      ),

                                      OutlinedButton(
                                        onPressed: () {
                                          controller.togglePlaceVinMode();
                                        },
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor:
                                              controller.placeVinMode
                                              ? Colors.white
                                              : Colors.deepPurple,
                                          backgroundColor:
                                              controller.placeVinMode
                                              ? Colors.deepPurple
                                              : null,
                                          side: const BorderSide(
                                            color: Colors.deepPurple,
                                          ),
                                        ),
                                        child: Text(
                                          controller.placeVinMode
                                              ? 'Cancel VIN Placement'
                                              : 'Add VIN',
                                        ),
                                      ),

                                      const SizedBox(height: 8),

                                      // Ring circuits use Add Parallel for node-to-node branches.
                                      // Standalone device pins still need the Connect workflow.
                                      if (controller.groups.isEmpty ||
                                          controller.mnaOpAmps.isNotEmpty ||
                                          controller.mnaMosfets.isNotEmpty ||
                                          controller.terminals.isNotEmpty ||
                                          controller.connectModeActive)
                                        OutlinedButton(
                                          onPressed: () {
                                            setState(() {
                                              controller.toggleConnectMode();
                                            });
                                          },
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor:
                                                controller.connectModeActive
                                                ? Colors.white
                                                : Colors.teal,
                                            backgroundColor:
                                                controller.connectModeActive
                                                ? Colors.teal
                                                : null,
                                            side: const BorderSide(
                                              color: Colors.teal,
                                            ),
                                          ),
                                          child: Text(
                                            controller.connectModeActive
                                                ? 'Exit Connect Mode'
                                                : 'Connect Nodes A↔B',
                                          ),
                                        ),

                                      if (controller.connectModeActive)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 6,
                                          ),
                                          child: Text(
                                            controller.connectNodeA == null
                                                ? 'Tap a node to select A'
                                                : 'A: ${controller.shortPinName(controller.connectNodeA!)}  — tap node B',
                                            style: TextStyle(
                                              color: Colors.teal[700],
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),

                                      if (controller.placeMnaOpAmpMode)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 6,
                                          ),
                                          child: Text(
                                            'Click an empty canvas area to place an MNA op amp',
                                            style: TextStyle(
                                              color: Colors.deepPurple[700],
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),

                                      const SizedBox(height: 8),

                                      Text(
                                        controller.tapHelpText,
                                        style: TextStyle(
                                          color: controller.tapToAddMode
                                              ? Colors.blueGrey
                                              : Colors.black54,
                                          fontStyle: FontStyle.italic,
                                        ),
                                      ),

                                      if (controller.insertWireMode)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 6,
                                          ),
                                          child: Text(
                                            'Click the blue plus on an empty wire to insert a component',
                                            style: TextStyle(
                                              color: Colors.blue[700],
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),

                                      const SizedBox(height: 18),
                                      const Divider(),

                                      const Text(
                                        'Calculation Result',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),

                                      const SizedBox(height: 10),

                                      _ResultLine(
                                        label: 'Z_total',
                                        value:
                                            controller.totalImpedanceAC != null
                                            ? _fmtComplex(
                                                controller.totalImpedanceAC,
                                                unit: 'Ω',
                                              )
                                            : (controller.totalImpedance != null
                                                  ? _fmtComplex(
                                                      controller.totalImpedance,
                                                      unit: 'Ω',
                                                    )
                                                  : '?'),
                                      ),

                                      _ResultLine(
                                        label: 'V_total',
                                        value: controller.V_totalAC != null
                                            ? _fmtComplex(
                                                controller.V_totalAC,
                                                unit: 'V',
                                              )
                                            : (controller.V_totalPh != null
                                                  ? _fmtComplex(
                                                      controller.V_totalPh,
                                                      unit: 'V',
                                                    )
                                                  : _fmtValue(
                                                      controller.voltageMag,
                                                      unit: 'V',
                                                    )),
                                      ),

                                      const SizedBox(height: 6),

                                      _ResultLine(
                                        label: 'I_total',
                                        value: controller.I_totalAC != null
                                            ? _fmtComplex(
                                                controller.I_totalAC,
                                                unit: 'A',
                                              )
                                            : (controller.I_totalPh != null
                                                  ? _fmtComplex(
                                                      controller.I_totalPh,
                                                      unit: 'A',
                                                    )
                                                  : _fmtValue(
                                                      controller.currentMag,
                                                      unit: 'A',
                                                    )),
                                      ),

                                      const SizedBox(height: 12),
                                      const Divider(),
                                      const SizedBox(height: 12),

                                      const Text(
                                        'Tips',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),

                                      const SizedBox(height: 8),

                                      _buildInstruction(
                                        'Right-click / long-press component',
                                        'View details / edit / delete',
                                      ),
                                      _buildInstruction(
                                        'Add Parallel Mode',
                                        'Show component endpoints for precise connection selection',
                                      ),
                                      _buildInstruction(
                                        'Wire Mode',
                                        'Connect two nodes',
                                      ),
                                      _buildInstruction(
                                        'Insert Mode',
                                        'Insert a component at the blue plus',
                                      ),

                                      const SizedBox(height: 8),

                                      const Text(
                                        'Desktop: right-click component\nMobile: long-press component',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.black54,
                                          fontStyle: FontStyle.italic,
                                        ),
                                      ),

                                      const SizedBox(height: 12),
                                      const Divider(),
                                      const SizedBox(height: 12),
                                    ],
                                  ),
                                ),
                              ),

                              GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onVerticalDragUpdate: (details) {
                                  setState(() {
                                    final nextTopH = topH + details.delta.dy;
                                    _rightTopRatio = (nextTopH / usableH).clamp(
                                      0.20,
                                      0.85,
                                    );
                                  });
                                },
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.resizeUpDown,
                                  child: SizedBox(
                                    height: _splitterH,
                                    child: Center(
                                      child: Container(
                                        width: 90,
                                        height: 4,
                                        decoration: BoxDecoration(
                                          color: Colors.black26,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                              const SizedBox(height: 6),

                              const Text(
                                'Calculation Steps',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),

                              const SizedBox(height: 8),

                              SizedBox(
                                height: bottomH,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8F4FB),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: Colors.black12),
                                  ),
                                  child: CalcStepsPage(
                                    controller: controller,
                                    embedded: true,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          // ── Left-right splitter handle ─────────────────────────────────
          if (!_rightPanelCollapsed)
            Positioned(
              top: 0,
              right: _rightPanelW,
              bottom: 0,
              width: _verticalSplitterW,
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeColumn,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragUpdate: (d) {
                    setState(() {
                      final maxW = MediaQuery.of(context).size.width * 0.65;
                      _rightPanelW = (_rightPanelW - d.delta.dx).clamp(
                        _minRightPanelW,
                        maxW,
                      );
                    });
                  },
                  child: Container(
                    color: Colors.grey.withOpacity(0.12),
                    child: Center(
                      child: Container(
                        width: 3,
                        height: 48,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade400,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInstruction(String action, String description) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 6,
            height: 6,
            margin: const EdgeInsets.only(top: 6, right: 8),
            decoration: BoxDecoration(
              color: Colors.blue,
              shape: BoxShape.circle,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  action,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  description,
                  style: const TextStyle(fontSize: 11, color: Colors.black54),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultLine extends StatelessWidget {
  final String label;
  final String value;

  const _ResultLine({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text('$label:'),
        Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontFamily: 'Monospace',
          ),
        ),
      ],
    );
  }
}
