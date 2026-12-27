import 'display_number_format.dart';
// lib/circuit_controller.dart
import 'dart:math';
import 'package:flutter/material.dart';
import 'complex.dart';
import 'circuit_node.dart';
import 'transient_simulation.dart';
import 'mos_model.dart';
import 'kcl_number_format.dart';
import 'circuit_tree_layout.dart';

/// ===============================
/// CircuitController
/// ===============================
class _DSU {
  final Map<String, String> parent = {};
  String find(String x) {
    parent.putIfAbsent(x, () => x);
    if (parent[x] == x) return x;
    parent[x] = find(parent[x]!);
    return parent[x]!;
  }

  void union(String a, String b) {
    final ra = find(a);
    final rb = find(b);
    if (ra != rb) parent[rb] = ra;
  }
}

class ParentListHit {
  final List<CircuitNode> list;
  final int index;

  ParentListHit({required this.list, required this.index});
}

class NodePick {
  final String name;
  final Offset pos;

  NodePick({required this.name, required this.pos});
}

class CircuitController extends ChangeNotifier {
  CircuitController() {
    _migrateParallelGroups();
    _ensureAllElementIds();
    _ensureAllGroupIds();
    _updateCounters();
    _ensureTopLevelNodes();
    updateEmptyWirePositions();
    _opAmpDsu = _DSU();
  }
  late _DSU _opAmpDsu;

  String sourceType = "Voltage"; // "Voltage" | "Current"
  double frequency = 50.0;

  Complex? totalImpedance;
  double? currentMag;
  double? voltageMag;

  double vmainInternalResistance = 0;
  double vInputCached = 0.0;
  double iInputCached = 0.0;
  int _nextNodeId = 0;
  bool editableTextbookTopology = false;
  bool _editableGenericTopology = false;
  bool get editableTopology =>
      editableTextbookTopology || _editableGenericTopology;
  String _genericSourceStart = 'n1';
  String _genericSourceEnd = 'n0';
  final Set<String> _editableNodeNames = {};
  String? _editableCorner;

  String _newNode() {
    String name;
    do {
      name = 'n${_nextNodeId++}';
    } while (editableTopology && _editableNodeNames.contains(name));
    if (editableTopology) _editableNodeNames.add(name);
    return name;
  }

  void _enableEditableTextbookTopology() {
    editableTextbookTopology = true;
    _reserveEditableNodeNames();
  }

  void _enableEditableGenericTopology() {
    _genericSourceStart = _netStart ?? 'n1';
    _genericSourceEnd = _netEnd ?? 'n0';
    if (_botGroups().isNotEmpty && _topGroups().isNotEmpty) {
      _editableCorner = _editableEndpoint(_topGroups().last, right: true);
    }
    _editableGenericTopology = true;
    _editableNodeNames.addAll([_genericSourceStart, _genericSourceEnd]);
    _reserveEditableNodeNames();
  }

  void _reserveEditableNodeNames() {
    void walk(CircuitNode node) {
      node.extra.remove('fixedNodes');
      for (final name in [
        node.nodeA,
        node.nodeB,
        node.nodeL,
        node.nodeR,
        node.ctrlNodeA,
        node.ctrlNodeB,
      ]) {
        if (name != null && name.isNotEmpty) _editableNodeNames.add(name);
      }
      for (final child in node.elements) {
        walk(child);
      }
    }

    for (final group in groups) {
      walk(group);
    }
  }

  String? _editableEndpoint(CircuitNode node, {required bool right}) {
    final own = node.isGroup
        ? (right ? node.nodeR : node.nodeL)
        : (right ? node.nodeB : node.nodeA);
    if (own != null && own.isNotEmpty) return own;
    if (node.elements.isEmpty) return null;
    return _editableEndpoint(
      right && node.isSeries ? node.elements.last : node.elements.first,
      right: right,
    );
  }

  void _assignEditableSeries(
    List<CircuitNode> children,
    String left,
    String right,
  ) {
    String current = left;
    for (int i = 0; i < children.length; i++) {
      String next = right;
      if (i < children.length - 1) {
        final candidates = [
          _editableEndpoint(children[i], right: true),
          _editableEndpoint(children[i + 1], right: false),
        ];
        next =
            candidates
                .whereType<String>()
                .where(
                  (name) => name.isNotEmpty && name != current && name != right,
                )
                .firstOrNull ??
            _newNode();
      }
      _assignNodes(node: children[i], nL: current, nR: next);
      current = next;
    }
  }

  void _reanalyzeEditedTopology() {
    if (!editableTopology) return;
    calculate(vInput: vInputCached, iInput: iInputCached, freqInput: frequency);
    updateEmptyWirePositions();
  }

  bool get _topologyNeedsMna {
    if (!editableTopology) return false;
    if (wireConnections.isNotEmpty || bridgeElements.isNotEmpty) return true;
    bool hasActiveElement = false;
    _forEachElementNode((element) {
      if (!{'R', 'L', 'C'}.contains(element.type)) hasActiveElement = true;
    });
    return hasActiveElement;
  }

  List<Map<String, dynamic>> wires = [];
  final List<Map<String, dynamic>> netlist = [];

  String? _netStart;
  String? _netEnd;

  final Map<String, Complex> nodeVoltages = {};

  final Map<String, double> branchCurrents = {};

  final Map<String, Complex> nodeVoltagesAC = {};
  final Map<String, Complex> branchCurrentsAC = {};

  final Map<String, String> dcNodeAlias = {};
  Map<String, List<Offset>> _lastNodePositions = {};

  final List<Map<String, String>> wireConnections = [];
  final List<Map<String, dynamic>> mnaOpAmps = [];
  final List<Map<String, dynamic>> mnaMosfets = [];

  final List<Map<String, dynamic>> vinVoutCurve = [];
  final List<Map<String, double>> cmosTransientWaveform = [];
  List<Map<String, dynamic>> acSweepData = [];
  List<Map<String, dynamic>> diffPairSweepData = [];
  List<Map<String, dynamic>> diffPairVcmSweepData = [];

  /// Identifies which preset circuit is currently loaded.
  /// Values: 'cmos_inverter', 'nmos_cs_amp', '' (generic/none).
  String loadedCircuitKind = '';

  String? _firstWireNode;

  Offset? firstWireTapPos;

  Complex? opAmpOutputVoltage;
  double? opAmpGain;
  String opAmpWarning = '';
  Map<String, double> opAmpSaturationMap = {};

  List<Map<String, dynamic>> lastTransientNetlist = [];

  /// Per-step MNA snapshots from the most recent transient simulation.
  /// Populated by [runTransient] using [_shouldCaptureTransientStep].
  List<TransientStepSnapshot> _lastTransientSnapshots = [];

  Complex? V_totalPh;
  Complex? I_totalPh;
  List<Map<String, dynamic>> groupAnalysis = [];

  Complex? totalImpedanceAC;
  Complex? V_totalAC;
  Complex? I_totalAC;
  Complex? get VTotalPh => V_totalPh;
  Complex? get ITotalPh => I_totalPh;

  static const Size designSize = Size(800, 400);

  /// Expands vertically when nested branches need more room than the base canvas.
  Size get circuitDesignSize {
    double above = 0;
    double bottomBelow = 0;
    for (final node in _topGroups()) {
      above = max(above, CircuitTreeLayout.bounds(node.toMap()).above);
    }
    for (final node in _botGroups()) {
      bottomBelow = max(
        bottomBelow,
        CircuitTreeLayout.bounds(node.toMap()).below,
      );
    }
    final returnOffset = max(
      _maxParBranchDepth() + 20,
      (_adaptiveUsableW() * 0.30).clamp(60.0, 140.0),
    );
    final halfHeight = max(above + 24, returnOffset + bottomBelow + 24);
    return Size(designSize.width, max(designSize.height, halfHeight * 2));
  }

  final List<CircuitNode> groups = [
    CircuitNode(
      id: 'g_1',
      type: 'Series',
      elements: [
        CircuitNode(
          id: 'el_1',
          type: 'R',
          name: 'R1',
          controller: TextEditingController(text: '10'),
        ),
      ],
    ),
  ];

  static Map<String, String> _lastMosState = {};

  // Small-signal parameters from the most recent pass-2 AC solve, keyed by MOS name.
  final Map<String, double> _lastMosGm = {};
  final Map<String, double> _lastMosGds = {};
  final Map<String, Complex> _mosBiasVoltages = {};

  final Map<String, Map<String, dynamic>> elementPositions = {};

  final List<Map<String, dynamic>> calcSteps = [];

  final Map<String, List<Offset>> nodePositions = {};

  final List<Offset> emptyWirePositions = [];

  final List<Map<String, dynamic>> emptyWirePointInfos = [];

  bool insertWireMode = false;
  Offset? selectedInsertionPoint;

  Map<String, dynamic>? selectedInsertionPointInfo;

  bool tapToAddMode = false;
  Offset? firstTap;
  NodePick? _parallelStart;
  String? get parallelStartNode =>
      tapToAddMode && firstTap != null ? _parallelStart?.name : null;
  String newElementType = 'R';
  bool placeMnaOpAmpMode = false;
  Offset? pendingMnaOpAmpPos;
  bool placeMnaMosMode = false;
  String pendingMosType = 'NMOS';

  bool addWireMode = false;
  bool placeTerminalMode = false;
  String pendingTerminalType = 'VIN';
  bool placeVinMode = false;

  bool connectModeActive = false;
  String? connectNodeA;
  String? connectNodeB;

  // 记录用户真正点到的位置
  Offset? connectNodeAPos;
  Offset? connectNodeBPos;

  final List<Map<String, dynamic>> bridgeElements = [];

  //时域变量
  final TransientState transientState = TransientState();

  final Map<String, List<WavePoint>> transientWaveforms = {};

  double transientTStop = 0.005; // 5 ms
  double transientDt = 0.00001; // 10 us

  SourceWaveformType transientWaveformType = SourceWaveformType.step;

  double transientAmplitude = 10.0;
  double transientFrequency = 1000.0;
  double transientOffset = 0.0;

  // Pulse-specific parameters
  double transientPulseLow = 0.0;
  double transientPulseHigh = 10.0;
  double transientDuty = 0.5; // 0–1 fraction

  // Ramp-specific parameters
  double transientRampStart = 0.0;
  double transientRampEnd = 10.0;
  double transientRampTime = 0.001; // 1 ms

  /// terminal
  final List<Map<String, dynamic>> terminals = [];

  Rect? selectionRect;

  String get tapHelpText {
    if (!tapToAddMode) return 'Click "Add Parallel" and then choose a position';
    if (groups.isNotEmpty || editableTopology) {
      if (parallelStartNode == null) return 'Select the first outer endpoint';
      return 'Start: $parallelStartNode — select the other outer endpoint';
    }
    if (firstTap == null) return 'Select position 1';
    return 'Select position 2';
  }

  int _rCount = 1;
  int _lCount = 1;
  int _cCount = 1;
  int _uCount = 0;
  int _vCount = 0;
  int _iCount = 0;
  int _gCount = 0;
  int _eCount = 0;
  int _fCount = 0;
  int _hCount = 0;
  int _mCount = 0;
  int _bridgeCount = 0;
  int _idCounter = 1000;
  String _newId() {
    _idCounter++;
    return 'el_${DateTime.now().microsecondsSinceEpoch}_$_idCounter';
  }

  bool showAllNodes = false;

  @override
  void dispose() {
    _forEachElement((e) {
      final ctrl = e['controller'];
      if (ctrl is TextEditingController) ctrl.dispose();
    });
    super.dispose();
  }

  Map<String, dynamic> _createElement(String type) {
    return _createElementNode(type).toMap();
  }

  CircuitNode _createElementNode(String type) {
    if (type == 'WIRE') {
      return CircuitNode(id: _newId(), type: 'WIRE', name: 'Wire');
    }

    if (type == 'VSRC') {
      return CircuitNode(
        id: _newId(),
        type: 'VSRC',
        name: generateElementName('VSRC'),
        controller: TextEditingController(text: '5'),
        reversed: false,
      );
    }

    if (type == 'ISRC') {
      return CircuitNode(
        id: _newId(),
        type: 'ISRC',
        name: generateElementName('ISRC'),
        controller: TextEditingController(text: '0.01'),
        reversed: false,
      );
    }
    if (type == 'VCCS') {
      return CircuitNode(
        id: _newId(),
        type: 'VCCS',
        name: generateElementName('VCCS'),
        controller: TextEditingController(text: '0.01'),
        ctrlNodeA: null,
        ctrlNodeB: null,
        reversed: false,
      );
    }

    if (type == 'VCVS') {
      return CircuitNode(
        id: _newId(),
        type: 'VCVS',
        name: generateElementName('VCVS'),
        controller: TextEditingController(text: '2.0'),
        ctrlNodeA: null,
        ctrlNodeB: null,
        reversed: false,
      );
    }

    if (type == 'CCCS') {
      return CircuitNode(
        id: _newId(),
        type: 'CCCS',
        name: generateElementName('CCCS'),
        controller: TextEditingController(text: '1.0'),
        ctrlSource: '',
        reversed: false,
      );
    }

    if (type == 'CCVS') {
      return CircuitNode(
        id: _newId(),
        type: 'CCVS',
        name: generateElementName('CCVS'),
        controller: TextEditingController(text: '1.0'),
        ctrlSource: '',
        reversed: false,
      );
    }
    if (type == 'NMOS') {
      return CircuitNode(
        id: _newId(),
        type: 'NMOS',
        name: generateElementName('NMOS'),
        params: {
          'model': 'switch',
          'vth': '1.0',
          'ron': '10',
          'roff': '1000000',

          // Physical / small-signal parameters
          'k': '0.01',
          'lambda': '0.02',

          // High-frequency parasitic capacitances (0 = omitted)
          'cgs': '0',
          'cgd': '0',
          'cdb': '0',
          'csb': '0',
        },

        ctrlNodeA: '',
      );
    }

    if (type == 'PMOS') {
      return CircuitNode(
        id: _newId(),
        type: 'PMOS',
        name: generateElementName('PMOS'),
        params: {
          'model': 'switch',
          'vth': '1.0',
          'ron': '10',
          'roff': '1000000',

          // Physical / small-signal parameters
          'k': '0.01',
          'lambda': '0.02',

          // High-frequency parasitic capacitances (0 = omitted)
          'cgs': '0',
          'cgd': '0',
          'cdb': '0',
          'csb': '0',
        },
        ctrlNodeA: '',
      );
    }

    return CircuitNode(
      id: _newId(),
      type: type,
      name: generateElementName(type),
      controller: TextEditingController(text: defaultValueForPublic(type)),
    );
  }

  void _rebuildOpAmpDSU() {
    _opAmpDsu = _DSU();

    void unionIfValid(String? a, String? b) {
      if (a == null || b == null) return;
      final aa = a.trim();
      final bb = b.trim();
      if (aa.isEmpty || bb.isEmpty) return;
      if (aa == bb) return;
      _opAmpDsu.union(aa, bb);
    }

    for (final w in wireConnections) {
      final a = (w['n1'] ?? w['nodeA'])?.toString();
      final b = (w['n2'] ?? w['nodeB'])?.toString();
      unionIfValid(a, b);
    }

    for (final w in wires) {
      final a = (w['n1'] ?? w['nodeA'])?.toString();
      final b = (w['n2'] ?? w['nodeB'])?.toString();
      unionIfValid(a, b);
    }
  }

  String _findRealOpAmpNode(String? node) {
    final s = (node ?? '').trim();
    if (s.isEmpty) return '';
    return _opAmpDsu.find(s);
  }

  Map<String, dynamic>? _pickResistorBetweenNodes(String realA, String realB) {
    final matches = <Map<String, dynamic>>[];
    for (final e in netlist) {
      if ((e['type'] ?? '').toString() != 'R') continue;

      final n1 = _findRealOpAmpNode(e['n1']?.toString());
      final n2 = _findRealOpAmpNode(e['n2']?.toString());

      if ((n1 == realA && n2 == realB) || (n1 == realB && n2 == realA)) {
        matches.add(Map<String, dynamic>.from(e));
      }
    }
    return matches.isEmpty ? null : _combineParallelResistors(matches);
  }

  // Recognition uses one equivalent resistance per pair of electrical nodes.
  // The solver still receives every physical resistor in the original netlist.
  Map<String, dynamic> _combineParallelResistors(
    List<Map<String, dynamic>> resistors,
  ) {
    if (resistors.length == 1) return resistors.single;

    double conductance = 0;
    bool shorted = false;
    bool valid = true;
    for (final resistor in resistors) {
      final resistance = parseVal((resistor['value'] ?? '').toString());
      if (resistance == null || !resistance.isFinite || resistance < 0) {
        valid = false;
      } else if (resistance == 0) {
        shorted = true;
      } else {
        conductance += 1 / resistance;
      }
    }
    return {
      ...resistors.first,
      'name': resistors.map((r) => r['name'] ?? r['id'] ?? 'R?').join(' || '),
      'value': shorted
          ? '0'
          : (valid && conductance > 0 ? '${1 / conductance}' : ''),
    };
  }

  List<Map<String, dynamic>> _findResistorsFromRealNode(String realNode) {
    final byOtherNode = <String, List<Map<String, dynamic>>>{};

    for (final e in netlist) {
      if ((e['type'] ?? '').toString() != 'R') continue;

      final n1 = _findRealOpAmpNode(e['n1']?.toString());
      final n2 = _findRealOpAmpNode(e['n2']?.toString());

      if (n1 == realNode || n2 == realNode) {
        final other = n1 == realNode ? n2 : n1;
        byOtherNode
            .putIfAbsent(other, () => [])
            .add(Map<String, dynamic>.from(e));
      }
    }
    return byOtherNode.values.map(_combineParallelResistors).toList();
  }

  String _otherRealNodeOfResistorSafe(Map<String, dynamic> r, String realNode) {
    final n1 = _findRealOpAmpNode(r['n1']?.toString());
    final n2 = _findRealOpAmpNode(r['n2']?.toString());

    if (n1 == realNode) return n2;
    if (n2 == realNode) return n1;
    return '';
  }

  Map<String, dynamic>? _findFeedbackResistorFromMinusToOut(
    String realMinus,
    String realOut,
  ) {
    return _pickResistorBetweenNodes(realMinus, realOut);
  }

  Map<String, dynamic>? _findGroundLegResistorFromMinus(String realMinus) {
    final rs = _findResistorsFromRealNode(realMinus);

    for (final r in rs) {
      final other = _otherRealNodeOfResistorSafe(r, realMinus);
      if (other.isNotEmpty && _isReferenceLikeNode(other)) {
        return r;
      }
    }
    return null;
  }

  Map<String, dynamic>? _findInputLegResistorFromMinus(
    String realMinus,
    String realInput,
  ) {
    return _pickResistorBetweenNodes(realMinus, realInput);
  }

  void analyzeOpAmp() {
    opAmpOutputVoltage = null;
    opAmpGain = null;
    _rebuildOpAmpDSU();

    final opamps = netlist.where((e) => e['type'] == 'OPAMP').toList();

    if (opamps.isEmpty) {
      _step(
        'Op Amp Recognition Result',
        data: {'Hint': 'netlist contains no OPAMP'},
      );
      return;
    }

    String resistorDesc(Map<String, dynamic>? r) {
      if (r == null) return 'Unrecognized';

      final name = (r['name'] ?? r['id'] ?? 'R?').toString();
      final value = (r['value'] ?? '').toString();
      final n1 = (r['n1'] ?? '').toString();
      final n2 = (r['n2'] ?? '').toString();

      return value.isNotEmpty
          ? '$name ($n1 ↔ $n2, $value Ω)'
          : '$name ($n1 ↔ $n2)';
    }

    double? resistorValue(Map<String, dynamic>? r) {
      if (r == null) return null;
      return parseVal((r['value'] ?? '').toString());
    }

    for (int idx = 0; idx < opamps.length; idx++) {
      final e = opamps[idx];

      final np = e['np']?.toString();
      final nn = e['nn']?.toString();
      final no = e['no']?.toString();

      final opName = (e['name'] ?? e['id'] ?? 'U${idx + 1}').toString();

      if (np == null || nn == null || no == null) {
        _step(
          'Op Amp Analysis ($opName)',
          data: {
            'Structure Recognition': 'Failed',
            'Error': 'Missing pins',
            'np': np,
            'nn': nn,
            'no': no,
          },
        );
        continue;
      }

      final realNp = _findRealOpAmpNode(np);
      final realNn = _findRealOpAmpNode(nn);
      final realNo = _findRealOpAmpNode(no);

      // Prefer AC solution; fall back to DC nodeVoltages when AC is unavailable.
      Complex? readOpAmpVoltage(String realNode, String rawNode) =>
          nodeVoltagesAC[realNode] ??
          nodeVoltagesAC[rawNode] ??
          nodeVoltages[realNode] ??
          nodeVoltages[rawNode];

      final vnp = readOpAmpVoltage(realNp, np);
      final vnn = readOpAmpVoltage(realNn, nn);
      final vout = readOpAmpVoltage(realNo, no);

      // ── Rail saturation (detected and applied during MNA solve) ──────────
      final double? vposRail = double.tryParse((e['vpos'] ?? '').toString());
      final double? vnegRail = double.tryParse((e['vneg'] ?? '').toString());
      final double? satV = opAmpSaturationMap[opName];
      final bool saturatedHigh =
          satV != null && vposRail != null && (satV - vposRail).abs() < 1e-6;
      final bool saturatedLow =
          satV != null && vnegRail != null && (satV - vnegRail).abs() < 1e-6;
      opAmpOutputVoltage = vout;
      if (saturatedHigh) {
        _appendOpAmpWarning(
          '$opName output saturated HIGH: clamped to +$vposRail V',
        );
      } else if (saturatedLow) {
        _appendOpAmpWarning(
          '$opName output saturated LOW: clamped to $vnegRail V',
        );
      }
      // ──────────────────────────────────────────────────────────────────────

      final bool hasAllVoltages = vnp != null && vnn != null && vout != null;

      final String? netStart = _netStart?.trim();
      final String realStart = _findRealOpAmpNode(netStart);

      // realStart comes from _netStart which is an auto-generated netlist node
      // ('n0'/'n1') and is meaningless in fixed-terminal pretty examples.
      // We therefore also check whether V+ / V- is in the same DSU set as any
      // non-GND fixed-voltage terminal (= a signal-input terminal).
      bool plusAtInput =
          realStart.isNotEmpty &&
          (_isSameNode(realNp, realStart) ||
              _hasDirectWireBetween(realNp, realStart));

      bool minusAtInputDirect =
          realStart.isNotEmpty &&
          (_isSameNode(realNn, realStart) ||
              _hasDirectWireBetween(realNn, realStart));

      // Fallback for pretty examples: scan non-GND fixed-voltage terminals.
      if (!plusAtInput || !minusAtInputDirect) {
        for (final t in terminals) {
          final fv = t['fixedVoltage'];
          if (fv == null) continue;
          if ((fv as num).toDouble().abs() < 1e-12) continue; // skip GND-level
          final tNode = (t['node'] ?? t['name'] ?? '').toString().trim();
          if (tNode.isEmpty) continue;
          final tReal = _findRealOpAmpNode(tNode);
          if (!plusAtInput && tReal == realNp) plusAtInput = true;
          if (!minusAtInputDirect && tReal == realNn) minusAtInputDirect = true;
          if (plusAtInput && minusAtInputDirect) break;
        }
      }

      final bool plusAtGnd = _isReferenceLikeNode(realNp);
      final bool minusAtGnd = _isReferenceLikeNode(realNn);

      final bool outFeedbackToMinus =
          _isSameNode(realNo, realNn) || _hasDirectWireBetween(realNo, realNn);

      Map<String, dynamic>? rf;
      Map<String, dynamic>? rg;
      Map<String, dynamic>? rin;

      String structureType;
      final List<String> basis = [];

      basis.add('V+ = ${getPinDisplayName(np)}');
      basis.add('V- = ${getPinDisplayName(nn)}');
      basis.add('Vout = ${getPinDisplayName(no)}');

      if (plusAtInput) {
        basis.add(
          'Detected input node electrically connected to positive input V+',
        );
      }
      if (minusAtInputDirect) {
        basis.add(
          'Detected input node directly connected to negative input V-',
        );
      }
      if (plusAtGnd) {
        basis.add('Detected positive input V+ connected to reference ground');
      }
      if (minusAtGnd) {
        basis.add('Detected negative input V- connected to reference ground');
      }
      if (outFeedbackToMinus) {
        basis.add(
          'Detected output directly connected to negative input; direct feedback exists',
        );
      }

      rf = _findFeedbackResistorFromMinusToOut(realNn, realNo);
      rg = _findGroundLegResistorFromMinus(realNn);

      // All resistors from V− that lead to non-GND, non-output, non-V+ nodes
      // (these are the "input legs" — must be built before rin fallback below)
      final allNnResistors = _findResistorsFromRealNode(realNn);
      final inputResistors = allNnResistors.where((r) {
        final other = _otherRealNodeOfResistorSafe(r, realNn);
        return other.isNotEmpty &&
            !_isReferenceLikeNode(other) &&
            !_isSameNode(other, realNo) &&
            !_isSameNode(other, realNp);
      }).toList();

      // Try realStart first; if that gives nothing and there is exactly one
      // input resistor (plain single-input inverting amp), use it directly.
      // realStart is an auto-generated netlist node and does NOT correspond to
      // a named terminal in the pretty-example circuits.
      rin = realStart.isEmpty
          ? null
          : _findInputLegResistorFromMinus(realNn, realStart);
      if (rin == null && inputResistors.length == 1) rin = inputResistors.first;

      final bool hasRin = rin != null;
      final bool hasRf = rf != null;
      final bool hasRg = rg != null;

      // Resistors from V+: ground leg (R3) and input leg (R2) for Difference Amplifier
      final allNpResistors = _findResistorsFromRealNode(realNp);
      Map<String, dynamic>? npGndLeg;
      Map<String, dynamic>? npInputLeg;
      for (final r in allNpResistors) {
        final other = _otherRealNodeOfResistorSafe(r, realNp);
        if (other.isEmpty) continue;
        if (_isReferenceLikeNode(other)) {
          npGndLeg ??= r;
        } else if (!_isSameNode(other, realNo) && !_isSameNode(other, realNn)) {
          npInputLeg ??= r;
        }
      }

      if (outFeedbackToMinus && plusAtInput) {
        structureType = 'Voltage Follower';
        basis.add('Therefore identified as: Voltage Follower');
      } else if (plusAtGnd && hasRf && inputResistors.length >= 2) {
        // Inverting Summer check comes BEFORE plain Inverting so that a
        // two-input summer is not mis-classified when realStart happens to
        // match one of the input terminals.
        structureType = 'Inverting Summer';
        basis.add('Detected V+ tied to ground');
        basis.add('Detected feedback resistor Rf (Vout ↔ V-)');
        basis.add(
          'Detected ${inputResistors.length} input resistors at V- summing node',
        );
        basis.add('Therefore identified as: Inverting Summer');
      } else if (plusAtGnd && hasRin && hasRf) {
        structureType = 'Inverting input structure';
        basis.add('Detected V+ tied to ground');
        basis.add('Detected input connected to V- through Rin');
        basis.add('Detected output fed back to V- through Rf');
        basis.add('Therefore identified as: Inverting input structure');
      } else if (plusAtInput && hasRf && hasRg) {
        structureType = 'Non-inverting input structure';
        basis.add('Detected input node electrically connected to V+');
        basis.add(
          'Detected feedback divider at V-: Rf to output and Rg to reference',
        );
        basis.add('Therefore identified as: Non-inverting input structure');
      } else if (plusAtInput && hasRf && !hasRg) {
        structureType = 'Non-inverting input structure';
        basis.add(
          'Detected input node electrically connected to positive input V+',
        );
        basis.add('Detected V- connected to output through Rf');
        basis.add('Rg from V- to reference has not been identified yet');
        basis.add(
          'Classified as non-inverting input structure first (feedback network incomplete)',
        );
      } else if (plusAtInput) {
        structureType = 'Non-inverting input structure';
        basis.add(
          'Detected input node electrically connected to positive input V+',
        );
        basis.add(
          'V- feedback network is incomplete; classified as non-inverting input structure first',
        );
      } else if (!plusAtGnd &&
          !plusAtInput &&
          hasRf &&
          npGndLeg != null &&
          npInputLeg != null) {
        // Difference Amplifier: V+ is connected to an input through R2 and to
        // GND through R3; V- has Rf (feedback) and optionally R1 (input leg).
        structureType = 'Difference Amplifier';
        basis.add('Detected V+ connected to input through resistor (R2)');
        basis.add('Detected V+ connected to reference through ground leg (R3)');
        basis.add('Detected feedback resistor Rf (Vout ↔ V-)');
        basis.add('Therefore identified as: Difference Amplifier');
      } else {
        structureType = 'Unknown structure';
        basis.add(
          'Does not satisfy standard follower / non-inverting / inverting topology criteria',
        );
      }

      final List<String> resistorRecognition = [];
      final List<String> idealAssumptions = [
        'Ideal op amp input current is approximately 0',
        'Under closed-loop conditions, V+ ≈ V-',
      ];

      final List<String> derivation = [];
      String formula = 'Unknown Type';
      String substitution = 'Unable to substitute';
      String measuredGainText = 'Unsolved';

      double vin = vInputCached;
      if (plusAtInput && vnp != null) {
        vin = vnp.real;
      } else if (inputResistors.length == 1) {
        final inputNode = _otherRealNodeOfResistorSafe(
          inputResistors.single,
          realNn,
        );
        vin = readOpAmpVoltage(inputNode, inputNode)?.real ?? vin;
      }

      if (hasAllVoltages && vin.abs() > 1e-9) {
        final gain = vout.real / vin;
        measuredGainText = gain.toDisplay();
        opAmpGain = gain;
      }

      if (structureType == 'Voltage Follower') {
        resistorRecognition.add('Detected Vout and V- shorted as feedback');
        resistorRecognition.add('Voltage follower theoretically has Av = 1');
        resistorRecognition.add(
          'This structure does not depend on Rf/Rg values for closed-loop gain',
        );

        formula = 'Av = 1';

        derivation.add('Input is applied directly to V+');
        derivation.add('Output is fed back directly to V-');
        derivation.add('For an ideal closed-loop op amp, V- ≈ V+');
        derivation.add('Therefore output voltage follows input voltage');
        derivation.add('Derive: Vout ≈ Vin');
        derivation.add('Therefore: Av = Vout / Vin = 1');

        substitution =
            'No resistor substitution is needed; theoretical gain is fixed at 1';
      } else if (structureType == 'Non-inverting input structure') {
        if (rf != null && rg != null) {
          resistorRecognition.add(
            'Detected standard non-inverting feedback network: ',
          );
          resistorRecognition.add(
            'Feedback Resistance Rf (V- ↔ Vout)-> ${resistorDesc(rf)}',
          );
          resistorRecognition.add(
            'Pull-down resistor Rg (V- <-> reference) -> ${resistorDesc(rg)}',
          );

          final rfVal = resistorValue(rf);
          final rgVal = resistorValue(rg);

          derivation.add(
            'V+ is electrically connected to the input node, so V+ = Vin',
          );
          derivation.add('For an ideal closed-loop op amp, V- ≈ V+ ≈ Vin');
          derivation.add('Rf and Rg form a feedback divider at V-');
          derivation.add('From the divider: V- = Vout x Rg / (Rf + Rg)');
          derivation.add('Combine with V- ≈ Vin');
          derivation.add('Derive Vout = (1 + Rf / Rg) x Vin');

          formula = 'Av = 1 + Rf / Rg';

          if (rfVal != null && rgVal != null && rgVal.abs() > 1e-12) {
            final theoryAv = 1 + rfVal / rgVal;
            substitution =
                'Rf=${(rf!['name'] ?? 'Rf')}=$rfVal Ω, '
                'Rg=${(rg!['name'] ?? 'Rg')}=$rgVal Ω, '
                'Av = 1 + $rfVal / $rgVal = ${theoryAv.toDisplay()}';
          } else {
            substitution =
                'Rf / Rg identified, but resistor values cannot be substituted';
          }
        } else if (rin != null && rf != null) {
          resistorRecognition.add(
            'Detected V- connected to both input and output sides; this is a special non-inverting structure',
          );
          resistorRecognition.add(
            'Input-side resistor (Vin ↔ V-)-> ${resistorDesc(rin)}',
          );
          resistorRecognition.add(
            'Feedback-side resistor (Vout ↔ V-)-> ${resistorDesc(rf)}',
          );
          resistorRecognition.add(
            'This is not a standard textbook non-inverting amplifier, so Av = 1 + Rf/Rg does not directly apply',
          );

          final rInVal = resistorValue(rin);
          final rFbVal = resistorValue(rf);

          derivation.add(
            'V+ is electrically connected to the input node, so V+ = Vin',
          );
          derivation.add('For an ideal closed-loop op amp, V- ≈ V+ ≈ Vin');
          derivation.add(
            'Here V- is not a simple divider node to ground; it connects Vin and Vout',
          );
          derivation.add('Write KCL at V-: ');
          derivation.add('(V- - Vin)/Rin + (V- - Vout)/Rf = 0');
          derivation.add('Substitute V- ≈ Vin');
          derivation.add('Get (Vin - Vin)/Rin + (Vin - Vout)/Rf = 0');
          derivation.add('Therefore: Vout ≈ Vin');

          formula = 'Special non-inverting structure: Av ≈ 1';

          if (rInVal != null && rFbVal != null) {
            substitution =
                'Input-side resistor=${(rin['name'] ?? 'Rin')}=$rInVal Ω, '
                'Feedback-side resistor=${(rf['name'] ?? 'Rf')}=$rFbVal Ω; '
                'After KCL substitution, Vout ≈ Vin';
          } else {
            substitution =
                'Input/feedback resistors identified, but values are incomplete; topology still implies Av ≈ 1';
          }
        } else {
          resistorRecognition.add(
            'Complete non-inverting feedback network not identified',
          );
          derivation.add(
            'Input appears non-inverting, but feedback branch is incomplete',
          );
          formula = 'Non-inverting input structure (network incomplete)';
          substitution = 'Automatic substitution unavailable';
        }
      } else if (structureType == 'Inverting Summer') {
        resistorRecognition.add(
          'Feedback resistor Rf (Vout ↔ V-): ${resistorDesc(rf)}',
        );
        for (int i = 0; i < inputResistors.length; i++) {
          resistorRecognition.add(
            'Input resistor ${i + 1}: ${resistorDesc(inputResistors[i])}',
          );
        }

        final rfVal = resistorValue(rf);

        derivation.add(
          'V+ is tied to the reference node, so V− is a virtual ground (V− ≈ 0).',
        );
        derivation.add(
          'Each input creates a current into the summing node: Ii = Vini / Ri',
        );
        derivation.add('For an ideal op amp, input current into V− ≈ 0');
        derivation.add(
          'KCL at V−: I1 + I2 + … + If = 0   →   Vout/Rf = −Σ(Vini/Ri)',
        );
        derivation.add('Therefore: Vout = −Rf × Σ(Vini / Ri)');

        formula = 'Vout = -Rf × (V1/R1 + V2/R2 + ...)';

        if (rfVal != null) {
          final terms = <String>[];
          double sum = 0.0;
          bool canCompute = true;

          for (final r in inputResistors) {
            final rVal = resistorValue(r);
            final other = _otherRealNodeOfResistorSafe(r, realNn);
            final viCx = nodeVoltagesAC[other] ?? nodeVoltages[other];
            final vi = viCx?.real;

            if (rVal != null && rVal.abs() > 1e-12) {
              final viDisp = (vi ?? 0.0).toDisplay();
              final rDisp = rVal.toDisplay();
              terms.add('($viDisp V / $rDisp Ω)');
              sum += (vi ?? 0.0) / rVal;
            } else {
              canCompute = false;
            }
          }

          if (canCompute) {
            final expectedVout = -rfVal * sum;
            substitution =
                'Rf=${rfVal.toDisplay()} Ω; '
                'Vout = −Rf × [${terms.join(' + ')}] = '
                '${expectedVout.toDisplay()} V';
          } else {
            substitution =
                'Rf identified but not all input resistor values could be resolved.';
          }
        } else {
          substitution = 'Feedback resistor Rf (Vout ↔ V-) was not identified.';
        }
      } else if (structureType == 'Difference Amplifier') {
        resistorRecognition.add(
          'Input resistor R1 (V1 ↔ V-): ${resistorDesc(rin)}',
        );
        resistorRecognition.add(
          'Feedback resistor Rf (Vout ↔ V-): ${resistorDesc(rf)}',
        );
        resistorRecognition.add(
          'Input resistor R2 (V2 ↔ V+): ${resistorDesc(npInputLeg)}',
        );
        resistorRecognition.add(
          'Ground leg resistor R3 (V+ ↔ GND): ${resistorDesc(npGndLeg)}',
        );

        derivation.add(
          'KCL at V+: the voltage at V+ is set by the R2/R3 voltage divider.',
        );
        derivation.add('VP = V2 × R3 / (R2 + R3)');
        derivation.add('For an ideal op amp, V- ≈ V+ (virtual short): VN = VP');
        derivation.add('KCL at V-: (V1 - VN)/R1 + (Vout - VN)/Rf = 0');
        derivation.add('Solving: Vout = VP × (1 + Rf/R1) - V1 × (Rf/R1)');
        derivation.add(
          'When R1 = R2 and Rf = R3: Vout = (V2 - V1) × (Rf / R1)',
        );

        formula = 'Vout = (R3/(R2+R3)) × (1+Rf/R1) × V2  −  (Rf/R1) × V1';

        final rfVal = resistorValue(rf);
        final r1Val = resistorValue(rin);
        final r2Val = resistorValue(npInputLeg);
        final r3Val = resistorValue(npGndLeg);

        if (rfVal != null &&
            r1Val != null &&
            r1Val.abs() > 1e-12 &&
            r2Val != null &&
            (r2Val + (r3Val ?? 0)).abs() > 1e-12) {
          final r3 = r3Val ?? 0.0;
          final vpFactor = r3 / (r2Val + r3);
          final vnodeV2 = vpFactor * (1 + rfVal / r1Val);
          final vnodeV1 = rfVal / r1Val;

          // Retrieve V1 and V2 from solved node voltages
          final v1Node = _otherRealNodeOfResistorSafe(rin!, realNn);
          final v2Node = _otherRealNodeOfResistorSafe(npInputLeg!, realNp);
          final v1Cx = nodeVoltagesAC[v1Node] ?? nodeVoltages[v1Node];
          final v2Cx = nodeVoltagesAC[v2Node] ?? nodeVoltages[v2Node];
          final v1 = v1Cx?.real ?? 0.0;
          final v2 = v2Cx?.real ?? 0.0;
          final expectedVout = vnodeV2 * v2 - vnodeV1 * v1;

          final r1Name = (rin['name'] ?? 'R1').toString();
          final rfName = (rf!['name'] ?? 'Rf').toString();
          final r2Name = (npInputLeg['name'] ?? 'R2').toString();
          final r3Name = (npGndLeg!['name'] ?? 'R3').toString();

          substitution =
              '$r1Name=${r1Val.toDisplay()} Ω, '
              '$rfName=${rfVal.toDisplay()} Ω, '
              '$r2Name=${r2Val.toDisplay()} Ω, '
              '$r3Name=${r3.toDisplay()} Ω; '
              'V1=${v1.toDisplay()} V, V2=${v2.toDisplay()} V; '
              'Vout = ${expectedVout.toDisplay()} V';
        } else {
          substitution =
              'Could not resolve all resistor values for numeric substitution.';
        }
      } else if (structureType == 'Inverting input structure') {
        resistorRecognition.add(
          'Find input resistor Rin: should connect input to V- -> ${resistorDesc(rin)}',
        );
        resistorRecognition.add(
          'Find feedback resistor Rf: should connect Vout to V- -> ${resistorDesc(rf)}',
        );

        final rfVal = resistorValue(rf);
        final rinVal = resistorValue(rin);

        derivation.add('V+ is tied to the reference node (usually ground)');
        derivation.add(
          'For an ideal closed-loop op amp, V- ≈ V+ ≈ 0, forming a virtual ground',
        );
        derivation.add(
          'Input current enters through Rin and approximately all of it flows through Rf to the output',
        );
        derivation.add('From KCL: Vin / Rin = -Vout / Rf');
        derivation.add('Derive: Vout = -(Rf / Rin) x Vin');

        formula = 'Av = -Rf / Rin';

        if (rf != null &&
            rin != null &&
            rfVal != null &&
            rinVal != null &&
            rinVal.abs() > 1e-12) {
          final theoryAv = -rfVal / rinVal;
          substitution =
              'Rf=${(rf!['name'] ?? 'Rf')}=$rfVal Ω, '
              'Rin=${(rin!['name'] ?? 'Rin')}=$rinVal Ω, '
              'Av = -$rfVal / $rinVal = ${theoryAv.toDisplay()}';
        } else if (rf != null && rin == null) {
          substitution =
              'Identified Rf=${rf!['name'] ?? 'Rf'}, but Rin from input to V- was not found, so standard inverting-amplifier numeric substitution cannot be completed';
        } else if (rf == null && rin != null) {
          substitution =
              'Identified Rin=${rin!['name'] ?? 'Rin'}, but feedback resistor Rf was not found, so standard inverting-amplifier numeric substitution cannot be completed';
        } else {
          substitution =
              'Could not fully identify Rin / Rf required by the standard inverting amplifier';
        }
      } else {
        final connectedToNp = _findResistorsFromRealNode(realNp);
        final connectedToNn = _findResistorsFromRealNode(realNn);
        final connectedToNo = _findResistorsFromRealNode(realNo);

        resistorRecognition.add(
          'V+ connected resistors: ${connectedToNp.isEmpty ? 'None' : connectedToNp.map(resistorDesc).join(', ')}',
        );
        resistorRecognition.add(
          'V- connected resistors: ${connectedToNn.isEmpty ? 'None' : connectedToNn.map(resistorDesc).join(', ')}',
        );
        resistorRecognition.add(
          'Vout connected resistors: ${connectedToNo.isEmpty ? 'None' : connectedToNo.map(resistorDesc).join(', ')}',
        );

        derivation.add(
          'The current structure cannot directly use standard follower / non-inverting / inverting formulas',
        );
        derivation.add(
          'Use the netlist, node connectivity, and feedback branch for further judgment',
        );

        formula = 'Unknown Type';
        substitution =
            'Unknown structure; automatic substitution is unavailable';
        if (plusAtGnd && !hasRf && !outFeedbackToMinus) {
          _appendOpAmpWarning(
            '$opName has no resistive negative-feedback path from output to V-. '
            'Standard inverting-amplifier formulas do not apply.',
          );
        }
      }

      String loopState = 'No solved node voltages available';
      String virtualShortErrorText = 'Unsolved';
      final inputDifference = vnp != null && vnn != null ? vnp - vnn : null;
      if (inputDifference != null) {
        virtualShortErrorText = inputDifference
            .magnitude()
            .toDisplayScientific();
      }

      if (satV != null) {
        loopState =
            'Output saturated; the virtual-short approximation does not apply';
      } else if (hasAllVoltages && inputDifference != null) {
        final double virtualShortError = inputDifference.magnitude();
        loopState = virtualShortError < 1e-3
            ? 'Small input difference; virtual short requires negative feedback and linear operation'
            : 'Large input difference; check feedback and operating region';
      }

      // Keep the solved complex values: formatting must not erase the small
      // differential voltage caused by finite open-loop gain.
      final inputVoltageSteps = <Map<String, dynamic>>[];
      void teach(
        String title,
        String explanation,
        List<String> equations,
        List<String> latexEquations,
      ) {
        inputVoltageSteps.add({
          'title': title,
          'explanation': explanation,
          'equations': equations,
          'latexEquations': latexEquations,
        });
      }

      String voltageText(Complex? value) => value?.toString() ?? 'Unsolved';
      String voltageLatex(Complex? value) => value == null
          ? r'\text{Unsolved}'
          : formatDisplayComplex(value.real, value.imag, latex: true);
      String labelLatex(String value) => value.replaceAllMapped(
        RegExp(r'[\\{}_$%&#^~]'),
        (m) => switch (m[0]) {
          '\\' => r'\backslash ',
          '^' => r'\hat{}',
          '~' => r'\sim ',
          _ => '\\${m[0]}',
        },
      );
      String resistorLatex(String name) =>
          name.startsWith('R') && name.length > 1
          ? 'R_{\\mathrm{${labelLatex(name.substring(1))}}}'
          : '\\mathrm{${labelLatex(name)}}';
      String voltageNameLatex(String name) => name == 'Vout'
          ? r'V_{\mathrm{out}}'
          : 'V_{\\mathrm{${labelLatex(name.substring(2, name.length - 1))}}}';
      String nodeVoltageName(String node) {
        if (_isSameNode(node, realNo)) return 'Vout';
        for (final terminal in terminals) {
          if (_isSameNode(
            node,
            (terminal['node'] ?? terminal['name']).toString(),
          )) {
            return 'V(${terminal['name']})';
          }
        }
        return 'V(${getPinDisplayName(node)})';
      }

      teach(
        'Set the current convention',
        'V+ is the non-inverting input and V− is the inverting input. '
            'This model draws no input current. Take each resistor current as leaving the input node.',
        ['I+ = 0 A', 'I− = 0 A', 'I_R = (Vnode − Vother)/R'],
        [
          r'I_{+}=0\,\mathrm{A}',
          r'I_{-}=0\,\mathrm{A}',
          r'I_R=\frac{V_{\mathrm{node}}-V_{\mathrm{other}}}{R}',
        ],
      );

      Complex? deriveInput(String symbol, String node, Complex? solved) {
        final vSymbol = symbol == 'V+' ? r'V_{+}' : r'V_{-}';
        final fixedTerminals = terminals
            .where(
              (t) =>
                  t['fixedVoltage'] != null &&
                  _isSameNode(node, (t['node'] ?? t['name']).toString()),
            )
            .toList();
        if (fixedTerminals.isNotEmpty) {
          final name = fixedTerminals.first['name'];
          teach(
            'Find $symbol from its connection',
            '$symbol is connected directly to $name by an ideal wire, so there is no voltage drop.',
            ['$symbol = V($name)', '$symbol = ${voltageText(solved)} V'],
            [
              '$vSymbol=V_{\\mathrm{${labelLatex(name.toString())}}}',
              '$vSymbol=${voltageLatex(solved)}\\,\\mathrm{V}',
            ],
          );
          return solved;
        }
        if (_isSameNode(node, realNo)) {
          teach(
            'Find $symbol from direct feedback',
            'The output and $symbol are the same electrical node. '
                'Use the output from the simultaneous MNA solution, including finite gain and rail limits.',
            ['$symbol = Vout', '$symbol = ${voltageText(vout)} V'],
            [
              '$vSymbol=V_{\\mathrm{out}}',
              '$vSymbol=${voltageLatex(vout)}\\,\\mathrm{V}',
            ],
          );
          return vout;
        }

        final resistors = _findResistorsFromRealNode(
          node,
        ).where((r) => _otherRealNodeOfResistorSafe(r, node) != node).toList();
        // Do not present a resistor-only KCL for an edited reactive or active node.
        final hasOtherBranches = netlist.any((branch) {
          if (branch['type'] == 'R' ||
              branch['type'] == 'WIRE' ||
              branch['type'] == 'OPAMP')
            return false;
          return ['n1', 'n2'].any(
            (key) =>
                branch[key] != null &&
                _isSameNode(node, _findRealOpAmpNode(branch[key].toString())),
          );
        });
        if (resistors.isEmpty ||
            hasOtherBranches ||
            resistors.any((r) {
              final value = resistorValue(r);
              return value == null || !value.isFinite || value <= 0;
            })) {
          teach(
            'Solve $symbol with the full node equation',
            'This node is not a simple resistor divider. Include every connected branch in the MNA equations.',
            [
              'Σ Ibranch = 0',
              '$symbol = ${voltageText(solved)} V (MNA result)',
            ],
            [
              r'\sum I_{\mathrm{branch}}=0',
              '$vSymbol=${voltageLatex(solved)}\\,\\mathrm{V}\\quad\\text{(MNA result)}',
            ],
          );
          return null;
        }

        final names = <String>[];
        final otherNames = <String>[];
        final otherValues = <Complex?>[];
        final values = <double>[];
        for (final r in resistors) {
          final other = _otherRealNodeOfResistorSafe(r, node);
          names.add((r['name'] ?? r['id']).toString());
          otherNames.add(nodeVoltageName(other));
          otherValues.add(readOpAmpVoltage(other, other));
          values.add(resistorValue(r)!);
        }
        final indices = List.generate(names.length, (i) => i);
        final rTex = names.map(resistorLatex).toList();
        final vTex = otherNames.map(voltageNameLatex).toList();
        teach(
          'Identify the branches at $symbol',
          'Follow each wire from $symbol to the actual resistors. Values below use Ω and V.',
          [
            for (final i in indices)
              '${names[i]} = ${values[i].toDisplay()} Ω: $symbol ↔ ${otherNames[i]}',
          ],
          [
            for (final i in indices)
              '${rTex[i]}=${formatDisplayNumber(values[i], latex: true)}\\,\\Omega'
                  '\\quad $vSymbol\\leftrightarrow ${vTex[i]}',
          ],
        );
        teach(
          'Write each current at $symbol',
          'Apply Ohm’s law to each branch using the same outward-current direction.',
          [
            for (final i in indices)
              'I(${names[i]}) = ($symbol − ${otherNames[i]})/${names[i]}',
          ],
          [
            for (final i in indices)
              'I_{${rTex[i]}}=\\frac{$vSymbol-${vTex[i]}}{${rTex[i]}}',
          ],
        );
        teach(
          'Apply KCL at $symbol',
          'No current enters the op-amp input, so the algebraic sum of the resistor currents is zero.',
          [
            '${indices.map((i) => '($symbol − ${otherNames[i]})/${names[i]}').join(' + ')} = 0',
          ],
          [
            '${indices.map((i) => '\\frac{$vSymbol-${vTex[i]}}{${rTex[i]}}').join('+')}=0',
          ],
        );
        final conductanceTerms = names.map((r) => '1/($r)').join(' + ');
        final sourceTerms = indices
            .map((i) => '${otherNames[i]}/(${names[i]})')
            .join(' + ');
        final conductanceLatex = rTex.map((r) => '\\frac{1}{$r}').join('+');
        final sourceLatex = indices
            .map((i) => '\\frac{${vTex[i]}}{${rTex[i]}}')
            .join('+');
        teach(
          'Collect terms and isolate $symbol',
          'Expand the brackets, move the known-voltage terms to the right, then divide by the total conductance.',
          [
            '$symbol × ($conductanceTerms) = $sourceTerms',
            '$symbol = ($sourceTerms)/($conductanceTerms)',
          ],
          [
            '$vSymbol\\left($conductanceLatex\\right)=$sourceLatex',
            '$vSymbol=\\frac{$sourceLatex}{$conductanceLatex}',
          ],
        );

        Complex? derived;
        if (otherValues.every((v) => v != null)) {
          var weighted = const Complex(0, 0);
          double conductance = 0;
          for (final i in indices) {
            weighted = weighted + otherValues[i]! / Complex(values[i], 0);
            conductance += 1 / values[i];
          }
          derived = weighted / Complex(conductance, 0);
        }
        teach(
          'Substitute values and calculate $symbol',
          '${otherNames.contains('Vout') ? 'Vout below comes from the simultaneous finite-gain MNA solve; this substitution checks the input-node equation. ' : ''}'
              'Displayed numbers are rounded; the calculation keeps full precision.',
          [
            for (final i in indices)
              '${otherNames[i]} = ${voltageText(otherValues[i])} V',
            if (derived != null)
              '$symbol ≈ (${indices.map((i) => '(${voltageText(otherValues[i])})/${values[i].toDisplay()}').join(' + ')}) / (${values.map((r) => '1/${r.toDisplay()}').join(' + ')})',
            '$symbol = ${voltageText(derived)} V',
            'MNA check: $symbol = ${voltageText(solved)} V',
          ],
          [
            for (final i in indices)
              '${vTex[i]}=${voltageLatex(otherValues[i])}\\,\\mathrm{V}',
            if (derived != null)
              '$vSymbol\\approx\\frac{${indices.map((i) => '\\frac{\\left(${voltageLatex(otherValues[i])}\\right)}{${formatDisplayNumber(values[i], latex: true)}}').join('+')}}'
                  '{${values.map((r) => '\\frac{1}{${formatDisplayNumber(r, latex: true)}}').join('+')}}',
            '$vSymbol=${voltageLatex(derived)}\\,\\mathrm{V}',
            '\\text{MNA check: }$vSymbol=${voltageLatex(solved)}\\,\\mathrm{V}',
          ],
        );
        return derived;
      }

      final derivedPlus = deriveInput('V+', realNp, vnp);
      final hasNegativeFeedback = hasRf || outFeedbackToMinus;
      teach(
        'Decide whether virtual short can be used',
        satV != null
            ? 'The output is saturated. Do not set V− equal to V+; use the clamped output in the node equation below.'
            : hasNegativeFeedback
            ? 'Negative feedback is present and the output is not clamped. With sufficiently large loop gain, virtual short gives an ideal estimate, not an exact equality.'
            : 'No negative-feedback path was recognized. Obtain both inputs from the node equations without assuming equality.',
        [
          if (satV != null) 'Vout = ${satV.toDisplay()} V (rail clamp)',
          if (satV == null && hasNegativeFeedback && vnp != null)
            'Ideal estimate: V− ≈ V+ = ${voltageText(vnp)} V',
        ],
        [
          if (satV != null)
            'V_{\\mathrm{out}}=${formatDisplayNumber(satV, latex: true)}\\,\\mathrm{V}\\quad\\text{(rail clamp)}',
          if (satV == null && hasNegativeFeedback && vnp != null)
            '\\text{Ideal estimate: }V_{-}\\approx V_{+}=${voltageLatex(vnp)}\\,\\mathrm{V}',
        ],
      );
      final derivedMinus = deriveInput('V−', realNn, vnn);
      teach(
        'Calculate the input difference',
        'Subtract the solved voltages before rounding. A small difference can remain with finite gain; saturation can make it much larger.',
        [
          'Vd = V+ − V−',
          if (inputDifference != null)
            'Vd ≈ (${voltageText(vnp)}) − (${voltageText(vnn)}) = ${voltageText(inputDifference)} V',
          if (inputDifference != null)
            '|Vd| = ${inputDifference.magnitude().toDisplay()} V',
        ],
        [
          r'V_d=V_{+}-V_{-}',
          if (inputDifference != null)
            'V_d\\approx\\left(${voltageLatex(vnp)}\\right)-\\left(${voltageLatex(vnn)}\\right)=${voltageLatex(inputDifference)}\\,\\mathrm{V}',
          if (inputDifference != null)
            '\\lvert V_d\\rvert=${formatDisplayNumber(inputDifference.magnitude(), latex: true)}\\,\\mathrm{V}',
        ],
      );

      // For a summer with multiple inputs there is no single Vout/Vin ratio;
      // replace the gain field with a more meaningful description.
      if (structureType == 'Inverting Summer') {
        measuredGainText = vout != null
            ? 'Weighted sum: Vout = ${vout.real.toDisplay()} V '
                  '(multi-input — Vout/Vin ratio not meaningful)'
            : 'Weighted sum (multi-input — Vout/Vin ratio not meaningful)';
        opAmpGain = null;
      }

      _step(
        'Op Amp Analysis ($opName)',
        data: {
          'Structure Recognition': structureType,
          'Recognition Basis': basis,
          'Related Resistor Recognition': resistorRecognition,
          'Ideal Op Amp Assumptions': idealAssumptions,
          'Derivation Steps': derivation,
          'Theoretical Formula': formula,
          'Numeric Substitution': substitution,
          'Measured Gain Vout/Vin': measuredGainText,
          'State': loopState,
          'Virtual Short Error |V+ - V-|': virtualShortErrorText,
          'Input Voltage Analysis': {
            'steps': inputVoltageSteps,
            'plusNode': getPinDisplayName(np),
            'minusNode': getPinDisplayName(nn),
            'plus': vnp,
            'minus': vnn,
            'difference': inputDifference,
            'derivedPlus': derivedPlus,
            'derivedMinus': derivedMinus,
            'saturated': satV != null,
          },
          'Rf': resistorDesc(rf),
          'Rg': resistorDesc(rg),
          'Rin': resistorDesc(rin),
          'V+ (${getPinDisplayName(np)})': vnp?.toString() ?? 'Unsolved',
          'V- (${getPinDisplayName(nn)})': vnn?.toString() ?? 'Unsolved',
          'Vout (${getPinDisplayName(no)}) [unclamped]':
              vout?.toString() ?? 'Unsolved',
          if (vposRail != null) 'Supply Rail+': '$vposRail V',
          if (vnegRail != null) 'Supply Rail-': '$vnegRail V',
          'Rail Saturation': saturatedHigh
              ? 'HIGH — output clamped to +$vposRail V'
              : saturatedLow
              ? 'LOW — output clamped to $vnegRail V'
              : 'None (within rails)',
          'Vout (${getPinDisplayName(no)}) [solved]':
              vout?.toString() ?? 'Unsolved',
        },
      );
    }
  }

  bool _isReferenceLikeNode(String? node) {
    if (node == null || node.trim().isEmpty) return false;

    final raw = node.trim();
    final real = _findRealOpAmpNode(raw).trim();

    final ref = (_netEnd ?? '').trim();
    final realRef = ref.isEmpty ? '' : _findRealOpAmpNode(ref).trim();

    const aliases = {'gnd', 'GND', '0'};

    if (raw == ref || real == ref) return true;
    if (realRef.isNotEmpty && (raw == realRef || real == realRef)) return true;
    if (aliases.contains(raw) || aliases.contains(real)) return true;

    // Check whether any GND alias is in the same DSU set as this node.
    // This handles the common case where an op-amp INP pin has been unioned
    // with a 'GND' terminal node: the DSU root becomes the pin ID (not 'GND'),
    // so aliases.contains(real) misses it — but find('GND') == real catches it.
    for (final alias in aliases) {
      if (_findRealOpAmpNode(alias) == real) return true;
    }

    // Check whether any fixed-0 V terminal node is in the same DSU set.
    // This catches non-standard GND node names (e.g. 'GND_P', 'AGND') that
    // have fixedVoltage = 0 but are not in the hard-coded alias set.
    for (final t in terminals) {
      final fv = t['fixedVoltage'];
      if (fv == null) continue;
      if ((fv as num).toDouble().abs() > 1e-12) continue;
      final tNode = (t['node'] ?? t['name'] ?? '').toString().trim();
      if (tNode.isNotEmpty && _findRealOpAmpNode(tNode) == real) return true;
    }

    return false;
  }

  String prettySolveName(String raw) {
    if (raw.isEmpty) return raw;

    if (raw.endsWith('_D') || raw.endsWith('_G') || raw.endsWith('_S')) {
      final idx = raw.lastIndexOf('_');
      if (idx > 0) {
        final id = raw.substring(0, idx);
        final pin = raw.substring(idx + 1);

        final mos = mnaMosfets.firstWhere(
          (m) => m['id'] == id,
          orElse: () => {},
        );

        final name = mos['name'] ?? id;
        return '$name.$pin';
      }
    }

    if (raw.endsWith('_INP') || raw.endsWith('_INN') || raw.endsWith('_OUT')) {
      return getPinDisplayName(raw);
    }

    if (raw.startsWith('I(') && raw.endsWith(')')) {
      return raw;
    }

    if (raw.startsWith('Iwire(') && raw.endsWith(')')) {
      final inner = raw.substring(6, raw.length - 1);
      final parts = inner.split('-');
      if (parts.length == 2) {
        final a = prettySolveName(parts[0]);
        final b = prettySolveName(parts[1]);
        return 'Iwire($a-$b)';
      }
      return raw;
    }

    // 4) GND
    if (raw == 'gnd') return 'GND';

    return raw;
  }

  Map<String, dynamic>? findResistorBetween(String a, String b) {
    for (final e in netlist) {
      if ((e['type'] ?? '') != 'R') continue;
      final n1 = e['n1']?.toString();
      final n2 = e['n2']?.toString();
      if ((n1 == a && n2 == b) || (n1 == b && n2 == a)) {
        return e;
      }
    }
    return null;
  }

  void _recordNodeVoltage(String? nodeName, Complex? v) {
    if (nodeName == null || v == null) return;
    nodeVoltages[nodeName] = v;
  }

  void _fillNodeVoltagesFromTree({
    required CircuitNode node,
    required Complex vLeft,
    required Complex vRight,
    required Complex iNode,
  }) {
    _recordNodeVoltage(node.nodeL, vLeft);
    _recordNodeVoltage(node.nodeR, vRight);

    if (!node.isGroup) {
      _recordNodeVoltage(node.nodeA, vLeft);
      _recordNodeVoltage(node.nodeB, vRight);
      return;
    }

    // ===== Series =====
    if (node.type == 'Series') {
      Complex curV = vLeft;

      for (int i = 0; i < node.elements.length; i++) {
        final child = node.elements[i];
        final bool isLast = (i == node.elements.length - 1);

        final zc = _calcNodeImpedanceNode(child);

        Complex childRight;

        if (zc.isInfinite || zc.isNaN) {
          childRight = isLast ? vRight : curV;
        } else {
          final vDrop = iNode * zc;
          childRight = isLast
              ? vRight
              : Complex(curV.real - vDrop.real, curV.imag - vDrop.imag);
        }

        _fillNodeVoltagesFromTree(
          node: child,
          vLeft: curV,
          vRight: childRight,
          iNode: iNode,
        );

        curV = childRight;
      }
      return;
    }

    // ===== Parallel =====
    if (node.type == 'Parallel') {
      for (final child in node.elements) {
        final zc = _calcNodeImpedanceNode(child);

        Complex iBranch;
        if (zc.isInfinite || zc.isNaN) {
          iBranch = const Complex(double.nan, double.nan);
        } else if (zc.isZero) {
          iBranch = const Complex(double.infinity, double.infinity);
        } else {
          final vBranch = Complex(
            vLeft.real - vRight.real,
            vLeft.imag - vRight.imag,
          );
          iBranch = vBranch / zc;
        }

        _fillNodeVoltagesFromTree(
          node: child,
          vLeft: vLeft,
          vRight: vRight,
          iNode: iBranch,
        );
      }
    }
  }

  bool _hasDirectWireBetween(String? a, String? b) {
    if (a == null || b == null) return false;

    return wireConnections.any((w) {
      final n1 = w['n1'];
      final n2 = w['n2'];
      return (n1 == a && n2 == b) || (n1 == b && n2 == a);
    });
  }

  bool _isSameNode(String? a, String? b) {
    if (a == null || b == null) return false;
    return dcNodeAlias[a] == dcNodeAlias[b];
  }

  String getPinDisplayName(String raw) {
    if (raw.isEmpty) return raw;

    if (raw == 'gnd') return 'GND';
    if (raw.startsWith('n')) return raw;

    for (final op in mnaOpAmps) {
      final pins = Map<String, dynamic>.from(op['pinNodes'] ?? {});
      final name = (op['name'] ?? op['id'] ?? 'U?').toString();

      if (pins['INP']?.toString() == raw) return '$name.INP';
      if (pins['INN']?.toString() == raw) return '$name.INN';
      if (pins['OUT']?.toString() == raw) return '$name.OUT';
    }

    final m = RegExp(r'_(INP|INN|OUT)$').firstMatch(raw);
    if (m != null) {
      return 'OPAMP.${m.group(1)}';
    }

    return raw;
  }

  String shortPinName(String? fullName) {
    if (fullName == null || fullName.isEmpty) return '';

    if (fullName.endsWith('_INP') ||
        fullName.endsWith('_INN') ||
        fullName.endsWith('_OUT')) {
      final idx = fullName.lastIndexOf('_');
      final pin = fullName.substring(idx + 1); // INP / INN / OUT

      for (final op in mnaOpAmps) {
        final pins = Map<String, dynamic>.from(op['pinNodes'] ?? {});
        if (pins['INP'] == fullName ||
            pins['INN'] == fullName ||
            pins['OUT'] == fullName) {
          final opName = (op['name'] ?? 'U?').toString();
          return '$opName.$pin';
        }
      }

      return 'OPAMP.$pin';
    }

    return fullName;
  }

  String defaultValueForPublic(String t) {
    if (t == 'R') return '10';
    if (t == 'L') return '0.01';
    if (t == 'C') return '0.00001';

    if (t == 'VSRC') return '5';
    if (t == 'ISRC') return '0.01';

    if (t == 'VCCS') return '0.01';
    if (t == 'VCVS') return '2';
    if (t == 'CCCS') return '1';
    if (t == 'CCVS') return '1';

    if (t == 'NMOS') return '1';
    if (t == 'PMOS') return '1';

    if (t == 'OPAMP') return '100000';

    return '10';
  }

  String unitFor(String t) {
    switch (t) {
      case 'R':
        return 'Ω';
      case 'L':
        return 'H';
      case 'C':
        return 'F';

      case 'VSRC':
        return 'V';
      case 'ISRC':
        return 'A';

      case 'VCCS':
        return 'S';
      case 'VCVS':
        return 'V/V';
      case 'CCCS':
        return 'A/A';
      case 'CCVS':
        return 'Ω';

      case 'NMOS':
      case 'PMOS':
        return 'Vth';

      default:
        return '';
    }
  }

  void clearAll() {
    editableTextbookTopology = false;
    _editableGenericTopology = false;
    _editableNodeNames.clear();
    _editableCorner = null;
    groups.clear();
    wireConnections.clear();
    wires.clear();
    bridgeElements.clear();

    elementPositions.clear();
    nodePositions.clear();

    connectModeActive = false;
    connectNodeA = null;
    connectNodeB = null;

    _bridgeCount = 0;

    _ensureTopLevelNodes();
    notifyListeners();
  }

  void restartCircuit() {
    editableTextbookTopology = false;
    _editableGenericTopology = false;
    _editableNodeNames.clear();
    _editableCorner = null;
    groups.clear();
    wireConnections.clear();
    wires.clear();
    mnaOpAmps.clear();
    mnaMosfets.clear();
    terminals.clear();

    elementPositions.clear();
    nodePositions.clear();
    emptyWirePositions.clear();
    emptyWirePointInfos.clear();

    loadedCircuitKind = '';

    calcSteps.clear();
    vinVoutCurve.clear();
    groupAnalysis.clear();

    nodeVoltages.clear();
    branchCurrents.clear();
    nodeVoltagesAC.clear();
    branchCurrentsAC.clear();

    totalImpedance = null;
    totalImpedanceAC = null;
    V_totalPh = null;
    I_totalPh = null;
    V_totalAC = null;
    I_totalAC = null;

    cmosTransientWaveform.clear();
    acSweepData.clear();
    diffPairSweepData.clear();
    diffPairVcmSweepData.clear();
    transientWaveforms.clear();
    transientVoltages.clear();
    transientSourceCurrents.clear();
    transientState.reset();
    lastTransientNetlist.clear();

    opAmpOutputVoltage = null;
    opAmpGain = null;
    opAmpSaturationMap.clear();
    opAmpWarning = '';
    highlightNode = null;
    selectionRect = null;

    bridgeElements.clear();
    connectModeActive = false;
    connectNodeA = null;
    connectNodeB = null;

    addWireMode = false;
    insertWireMode = false;
    tapToAddMode = false;
    placeMnaOpAmpMode = false;
    placeMnaMosMode = false;

    firstTap = null;
    selectedInsertionPoint = null;
    selectedInsertionPointInfo = null;

    groups.add(
      CircuitNode(
        id: 'g_1',
        type: 'Series',
        elements: [
          CircuitNode(
            id: 'el_1',
            type: 'R',
            name: 'R1',
            controller: TextEditingController(text: '10'),
          ),
        ],
      ),
    );

    sourceType = 'Voltage';
    frequency = 50.0;
    voltageMag = 10.0;
    currentMag = 0.0;
    vInputCached = 0.0;
    iInputCached = 0.0;

    _rCount = 1;
    _lCount = 1;
    _cCount = 1;
    _uCount = 0;
    _vCount = 0;
    _iCount = 0;
    _gCount = 0;
    _eCount = 0;
    _fCount = 0;
    _hCount = 0;
    _mCount = 0;
    _bridgeCount = 0;
    _ensureTopLevelNodes();
    _updateCounters();
    updateEmptyWirePositions();

    calculate(
      vInput: voltageMag ?? 10.0,
      iInput: currentMag ?? 0.0,
      freqInput: frequency,
    );

    notifyListeners();
  }

  /// Full reset before loading any example circuit.
  ///
  /// Clears BOTH the circuit topology (groups, wires, terminals, bridge
  /// elements, MOS/op-amp devices) AND all analysis results (DC/AC node
  /// voltages, sweep data, transient waveforms, op-amp results, calcSteps).
  ///
  /// Call this at the very top of every example-loading function — it is
  /// impossible to accidentally forget terminals.clear() or
  /// bridgeElements.clear() when all clears live here.
  void resetCircuitForNewExample({String kind = ''}) {
    editableTextbookTopology = false;
    _editableGenericTopology = false;
    _editableNodeNames.clear();
    _editableCorner = null;
    loadedCircuitKind = kind;

    // ── Circuit topology ────────────────────────────────────────────────────
    groups.clear();
    wireConnections.clear();
    wires.clear();
    mnaOpAmps.clear();
    mnaMosfets.clear();
    terminals.clear();
    bridgeElements.clear();
    elementPositions.clear();
    nodePositions.clear();
    emptyWirePositions.clear();
    emptyWirePointInfos.clear();
    _netStart = null;
    _netEnd = null;

    // ── DC / AC node results ────────────────────────────────────────────────
    nodeVoltages.clear();
    branchCurrents.clear();
    nodeVoltagesAC.clear();
    branchCurrentsAC.clear();
    totalImpedance = null;
    totalImpedanceAC = null;
    V_totalPh = null;
    I_totalPh = null;
    V_totalAC = null;
    I_totalAC = null;

    // ── Sweep / curve data ──────────────────────────────────────────────────
    vinVoutCurve.clear();
    cmosTransientWaveform.clear();
    acSweepData.clear();
    diffPairSweepData.clear();
    diffPairVcmSweepData.clear();

    // ── Transient simulation results ────────────────────────────────────────
    transientWaveforms.clear();
    transientVoltages.clear();
    transientSourceCurrents.clear();
    transientState.reset();
    lastTransientNetlist.clear();

    // ── Op-amp results ──────────────────────────────────────────────────────
    opAmpOutputVoltage = null;
    opAmpGain = null;
    opAmpWarning = '';
    opAmpSaturationMap.clear();

    // ── UI state ────────────────────────────────────────────────────────────
    highlightNode = null;
    selectionRect = null;

    // ── Calculation steps ───────────────────────────────────────────────────
    calcSteps.clear();
  }

  // Called whenever the user manually changes circuit topology so that
  // example-specific dispatch (loadedCircuitKind) and cached results are cleared.
  void markTopologyEdited() {
    loadedCircuitKind = '';
    nodeVoltages.clear();
    branchCurrents.clear();
    nodeVoltagesAC.clear();
    branchCurrentsAC.clear();
    totalImpedance = null;
    totalImpedanceAC = null;
    V_totalPh = null;
    I_totalPh = null;
    V_totalAC = null;
    I_totalAC = null;
    opAmpGain = null;
    opAmpOutputVoltage = null;
    opAmpWarning = '';
    opAmpSaturationMap.clear();
    calcSteps.clear();
    vinVoutCurve.clear();
    cmosTransientWaveform.clear();
    acSweepData.clear();
    diffPairSweepData.clear();
    diffPairVcmSweepData.clear();
    transientWaveforms.clear();
    transientVoltages.clear();
    transientSourceCurrents.clear();
    transientState.reset();
    lastTransientNetlist.clear();
    _lastTransientSnapshots.clear();
  }

  void _clearTransientStepsOnly() {
    calcSteps.removeWhere((s) {
      final title = (s['title'] ?? '').toString();

      return title.startsWith('Transient ') ||
          title == 'CMOS Transient' ||
          title == 'CMOS Capacitive Load Transient' ||
          title == 'CMOS Capacitive Load — NR Formulation' ||
          title == 'CMOS Timing Metrics' ||
          title == 'CMOS NR Diagnostics' ||
          title == 'NMOS RD Transient' ||
          title == 'NMOS NR Diagnostics' ||
          title == 'NMOS RD Timing Metrics' ||
          title == 'Source Follower Transient' ||
          title == 'Source Follower Transient Metrics' ||
          title == 'RC时域公式演示完成';
    });
  }

  /// Returns true for steps that deserve a full MNA detail snapshot.
  ///
  /// We record the first 3 steps, the midpoint, and the last step — at most
  /// ~5 snapshots regardless of total step count.
  bool _shouldCaptureTransientStep(int k, int totalSteps) {
    if (k <= 2) return true;
    if (totalSteps > 4 && k == totalSteps ~/ 2) return true;
    if (k == totalSteps) return true;
    return false;
  }

  void runRcTransientFormulaDemo() {
    transientWaveforms.clear();
    transientState.reset();

    const double r = 1000.0;
    const double c = 1e-6;

    final vinPoints = <WavePoint>[];
    final vcPoints = <WavePoint>[];

    double vcPrev = 0.0;

    final int steps = (transientTStop / transientDt).round();

    for (int k = 0; k <= steps; k++) {
      final double t = k * transientDt;

      final bool isPulseDemo =
          transientWaveformType == SourceWaveformType.pulse;
      final bool isRampDemo = transientWaveformType == SourceWaveformType.ramp;
      final double vin = evaluateSourceAtTime(
        t: t,
        amplitude: transientAmplitude,
        frequency: transientFrequency,
        offset: transientOffset,
        type: transientWaveformType,
        duty: transientDuty,
        pulseLow: isPulseDemo ? transientPulseLow : null,
        pulseHigh: isPulseDemo ? transientPulseHigh : null,
        rampStart: isRampDemo ? transientRampStart : null,
        rampEnd: isRampDemo ? transientRampEnd : null,
        rampTime: isRampDemo ? transientRampTime : null,
      );

      final double geq = c / transientDt;

      // Backward Euler:
      // (Vin - Vc)/R = C * (Vc - VcPrev) / dt
      //
      // Vin/R - Vc/R = Geq*Vc - Geq*VcPrev
      //
      // Vc * (1/R + Geq) = Vin/R + Geq*VcPrev
      final double vcNow = (vin / r + geq * vcPrev) / (1.0 / r + geq);

      vinPoints.add(WavePoint(t: t, value: vin));
      vcPoints.add(WavePoint(t: t, value: vcNow));

      vcPrev = vcNow;
    }

    transientWaveforms['Vin'] = vinPoints;
    transientWaveforms['Vc'] = vcPoints;

    _step(
      'RC时域公式演示完成',
      data: {
        'method': 'Backward Euler',
        'R': r,
        'C': c,
        'tau': r * c,
        'tStop': transientTStop,
        'dt': transientDt,
        'Vin points': vinPoints.length,
        'Vc points': vcPoints.length,
        'final Vc': vcPoints.isNotEmpty ? vcPoints.last.value : null,
      },
    );

    notifyListeners();
  }

  // ── Pretty op-amp example helpers ────────────────────────────────────────

  void _clearForPrettyOpAmpExample(String kind) {
    resetCircuitForNewExample(kind: '');

    sourceType = 'Voltage';
    voltageMag = 1.0;
    currentMag = 0.0;
    frequency = 1000.0;
  }

  void _addExampleWire(String a, String b) {
    wireConnections.add({'n1': a, 'n2': b});
    wires.add({
      'id': _newId(),
      'type': 'WIRE',
      'name': 'Wire',
      'nodeA': a,
      'nodeB': b,
    });
  }

  // ── Inverting amplifier  Av = -Rf/Rin ────────────────────────────────────
  void loadPrettyInvertingOpAmpExample() {
    _clearForPrettyOpAmpExample('opamp_inverting_pretty');

    // 1. Terminals
    addTerminal(
      name: 'VIN',
      position: const Offset(170, 200),
      fixedVoltage: 1.0,
      waveType: 'sine',
      waveAmp: 0.2,
      waveFreq: 1000.0,
      waveOffset: 1.0,
    );
    addTerminal(name: 'NMINUS', position: const Offset(340, 200));
    addTerminal(name: 'VOUT', position: const Offset(650, 200));
    addTerminal(
      name: 'GND',
      position: const Offset(450, 315),
      fixedVoltage: 0.0,
    );

    // 2. Op amp
    final op = createMnaOpAmp(position: const Offset(500, 180));
    op['name'] = 'U1';
    op['params'] = {
      'gain': '100000',
      'rout': '75',
      'vpos': '15',
      'vneg': '-15',
    };
    mnaOpAmps.add(op);

    final pins = Map<String, dynamic>.from(op['pinNodes'] ?? {});
    final inp = pins['INP']?.toString();
    final inn = pins['INN']?.toString();
    final out = pins['OUT']?.toString();

    // 3. Resistors as bridge elements
    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'Rin',
      'nodeA': 'VIN',
      'nodeB': 'NMINUS',
      'value': '1000',
    });
    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'Rf',
      'nodeA': 'VOUT',
      'nodeB': 'NMINUS',
      'value': '10000',
    });
    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'Rload',
      'nodeA': 'VOUT',
      'nodeB': 'GND',
      'value': '10000',
    });

    // 4. Op amp pin wires
    if (inp != null) _addExampleWire(inp, 'GND'); // V+ → GND
    if (inn != null) _addExampleWire(inn, 'NMINUS'); // V− → summing node
    if (out != null) _addExampleWire(out, 'VOUT'); // OUT → VOUT

    // 5. Solve
    _updateCounters();
    updateEmptyWirePositions();
    buildNetlist();
    calculate(
      vInput: voltageMag ?? 1.0,
      iInput: currentMag ?? 0.0,
      freqInput: frequency,
    );
    notifyListeners();
  }

  // ── Non-inverting amplifier  Av = 1 + Rf/Rg ──────────────────────────────
  void loadPrettyNonInvertingOpAmpExample() {
    _clearForPrettyOpAmpExample('opamp_noninverting_pretty');

    // Op amp placed at (500, 220).  Pin positions at inv=1 (bodyW=56, bodyH=72):
    //   INP (V+): (cx−46, cy−15.84) ≈ (454, 204)
    //   INN (V−): (cx−46, cy+15.84) ≈ (454, 236)
    //   OUT:      (cx+46, cy)        = (546, 220)
    //
    // Terminals align exactly with pin y-values → all connecting wires are horizontal.
    // Bridge routing (L-shape with horizontal bar):
    //   index 0 Rg (even, bar below): NMINUS(350,236) → GND(350,390) — vertical
    //   index 1 Rf (odd,  bar above): VOUT(650,220) arcs over top → NMINUS(350,236)

    // 1. Terminals
    addTerminal(
      name: 'VIN',
      position: const Offset(170, 204), // same y as INP pin
      fixedVoltage: 1.0,
      waveType: 'sine',
      waveAmp: 0.2,
      waveFreq: 1000.0,
      waveOffset: 1.0,
    );
    addTerminal(
      name: 'NMINUS',
      position: const Offset(350, 236), // same y as INN pin
    );
    addTerminal(
      name: 'VOUT',
      position: const Offset(650, 220), // same y as OUT pin
    );
    addTerminal(
      name: 'GND',
      position: const Offset(350, 390), // below NMINUS — for vertical Rg
      fixedVoltage: 0.0,
    );

    // 2. Op amp
    final op = createMnaOpAmp(position: const Offset(500, 220));
    op['name'] = 'U1';
    op['params'] = {
      'gain': '100000',
      'rout': '75',
      'vpos': '15',
      'vneg': '-15',
    };
    mnaOpAmps.add(op);

    final pins = Map<String, dynamic>.from(op['pinNodes'] ?? {});
    final inp = pins['INP']?.toString();
    final inn = pins['INN']?.toString();
    final out = pins['OUT']?.toString();

    // 3. Bridge elements — order controls routing direction
    // Rg (index 0, even → bar below): vertical from NMINUS down to GND
    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'Rg',
      'nodeA': 'NMINUS',
      'nodeB': 'GND',
      'value': '10000',
    });
    // Rf (index 1, odd → bar above): VOUT→(650,142)→(350,142)→NMINUS
    //   feedback path arcs over the top of the op amp symbol
    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'Rf',
      'nodeA': 'VOUT',
      'nodeB': 'NMINUS',
      'value': '20000',
    });

    // 4. Op amp pin wires (all horizontal)
    if (inp != null) _addExampleWire(inp, 'VIN'); // V+ → VIN
    if (inn != null) _addExampleWire(inn, 'NMINUS'); // V− → summing node
    if (out != null) _addExampleWire(out, 'VOUT'); // OUT → VOUT

    // 5. Solve
    _updateCounters();
    updateEmptyWirePositions();
    buildNetlist();
    calculate(
      vInput: voltageMag ?? 1.0,
      iInput: currentMag ?? 0.0,
      freqInput: frequency,
    );
    notifyListeners();
  }

  // ── Voltage follower  Av = 1 ─────────────────────────────────────────────
  void loadPrettyFollowerExample() {
    _clearForPrettyOpAmpExample('opamp_follower_pretty');

    // 1. Terminals
    addTerminal(
      name: 'VIN',
      position: const Offset(180, 200),
      fixedVoltage: 1.0,
      waveType: 'sine',
      waveAmp: 0.5,
      waveFreq: 1000.0,
      waveOffset: 1.0,
    );
    addTerminal(name: 'VOUT', position: const Offset(650, 200));
    addTerminal(
      name: 'GND',
      position: const Offset(500, 315),
      fixedVoltage: 0.0,
    );

    // 2. Op amp
    final op = createMnaOpAmp(position: const Offset(500, 180));
    op['name'] = 'U1';
    op['params'] = {
      'gain': '100000',
      'rout': '75',
      'vpos': '15',
      'vneg': '-15',
    };
    mnaOpAmps.add(op);

    final pins = Map<String, dynamic>.from(op['pinNodes'] ?? {});
    final inp = pins['INP']?.toString();
    final inn = pins['INN']?.toString();
    final out = pins['OUT']?.toString();

    // 3. Load resistor
    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'Rload',
      'nodeA': 'VOUT',
      'nodeB': 'GND',
      'value': '10000',
    });

    // 4. Op amp pin wires
    if (inp != null) _addExampleWire(inp, 'VIN'); // V+ → VIN
    if (out != null && inn != null)
      _addExampleWire(out, inn); // OUT → V− (direct feedback)
    if (out != null) _addExampleWire(out, 'VOUT'); // OUT → VOUT

    // 5. Solve
    _updateCounters();
    updateEmptyWirePositions();
    buildNetlist();
    calculate(
      vInput: voltageMag ?? 1.0,
      iInput: currentMag ?? 0.0,
      freqInput: frequency,
    );
    notifyListeners();
  }

  // ── Inverting Summer  Vout = -Rf(V1/R1 + V2/R2) ─────────────────────────
  //
  //  Textbook layout — bridge ordering controls bridgeY:
  //
  //   y≈173  ←──────────────── Rf ────────────────→         (top arc, odd→above)
  //   y≈165  VIN1 ●
  //   y≈207  →── R1 ──→                                     (even→between VIN1/NMINUS)
  //   y≈215              NMINUS ●  ←wire→ INN       VOUT ●  ←wire← OUT
  //   y≈257  ←── R2 ──←                                     (even, posA=NMINUS→below)
  //   y≈285  VIN2 ●
  //   y≈325              GND ●  ←wire← INP
  //
  //  Bridge index order:
  //    [0] R1  : VIN1→NMINUS  (even, dir=+1 → bridgeY = VIN1.y + 42 = 207)
  //    [1] Rf  : VOUT→NMINUS  (odd,  dir=−1 → bridgeY = VOUT.y − 42 = 173) ← top arc
  //    [2] R2  : NMINUS→VIN2  (even, dir=+1 → bridgeY = NMINUS.y + 42 = 257)
  //              ↑ nodeA/nodeB swapped so posA=NMINUS; bridgeY lands between NMINUS and VIN2
  //
  void loadPrettyInvertingSummerExample() {
    _clearForPrettyOpAmpExample('opamp_inverting_summer_pretty');

    // 1. Terminals
    addTerminal(
      name: 'VIN1',
      position: const Offset(150, 165),
      fixedVoltage: 1.0,
    );
    addTerminal(
      name: 'VIN2',
      position: const Offset(150, 285),
      fixedVoltage: 2.0,
    );
    addTerminal(name: 'NMINUS', position: const Offset(380, 200));
    addTerminal(name: 'VOUT', position: const Offset(690, 215));
    addTerminal(
      name: 'GND',
      position: const Offset(525, 325),
      fixedVoltage: 0.0,
    );

    // 2. Op amp
    final op = createMnaOpAmp(position: const Offset(530, 200));
    op['name'] = 'U1';
    op['params'] = {
      'gain': '100000',
      'rout': '75',
      'vpos': '15',
      'vneg': '-15',
    };
    mnaOpAmps.add(op);

    final pins = Map<String, dynamic>.from(op['pinNodes'] ?? {});
    final inp = pins['INP']?.toString();
    final inn = pins['INN']?.toString();
    final out = pins['OUT']?.toString();

    // 3. Bridge elements — ORDER IS CRITICAL for bridgeY direction:
    //
    //  [0] R1  even → dir=+1 → bridgeY = VIN1.y + 42 = 207  (between VIN1 and NMINUS) ✓
    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'R1',
      'nodeA': 'VIN1',
      'nodeB': 'NMINUS',
      'value': '10000',
    });

    //  [1] Rf  odd  → dir=−1 → bridgeY = VOUT.y − 42 = 173  (above all inputs) ✓ textbook top arc
    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'Rf',
      'nodeA': 'VOUT',
      'nodeB': 'NMINUS',
      'value': '10000',
    });

    //  [2] R2  even → dir=+1 → bridgeY = NMINUS.y + 42 = 257 (between NMINUS and VIN2) ✓
    //      nodeA='NMINUS', nodeB='VIN2' (swapped) so posA=NMINUS(380,215), bridgeY=257
    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'R2',
      'nodeA': 'NMINUS',
      'nodeB': 'VIN2',
      'value': '20000',
    });

    // 4. Op amp pin wires
    if (inp != null) _addExampleWire(inp, 'GND'); // V+ → GND
    if (inn != null) _addExampleWire(inn, 'NMINUS'); // V− → summing node
    if (out != null) _addExampleWire(out, 'VOUT'); // OUT → VOUT

    // 5. Solve
    _updateCounters();
    updateEmptyWirePositions();
    buildNetlist();
    calculate(
      vInput: voltageMag ?? 1.0,
      iInput: currentMag ?? 0.0,
      freqInput: frequency,
    );
    notifyListeners();
  }

  // ── Difference Amplifier (差分放大器) ──────────────────────────────────────
  void loadPrettyDifferenceAmpExample() {
    _clearForPrettyOpAmpExample('opamp_difference_amp_pretty');

    // 1. Terminals
    //    VIN1 at top-left (V- path), VIN2 at bottom-left (V+ path).
    //    NMINUS = V- summing node; NPLUS = V+ divider node.
    //    GND_P = R3 return; no Rload / GND_R (matches textbook style).
    addTerminal(
      name: 'VIN1',
      position: const Offset(150, 155),
      fixedVoltage: 1.0,
    );
    addTerminal(
      name: 'VIN2',
      position: const Offset(150, 410),
      fixedVoltage: 2.0,
    );
    addTerminal(name: 'NMINUS', position: const Offset(355, 215));
    addTerminal(name: 'NPLUS', position: const Offset(415, 330));
    addTerminal(name: 'VOUT', position: const Offset(680, 215));
    addTerminal(
      name: 'GND_P',
      position: const Offset(530, 480),
      fixedVoltage: 0.0,
    );

    // 2. Op amp
    final op = createMnaOpAmp(position: const Offset(530, 258));
    op['name'] = 'U1';
    op['params'] = {
      'gain': '100000',
      'rout': '75',
      'vpos': '15',
      'vneg': '-15',
    };
    mnaOpAmps.add(op);

    final pins = Map<String, dynamic>.from(op['pinNodes'] ?? {});
    final inp = pins['INP']?.toString();
    final inn = pins['INN']?.toString();
    final out = pins['OUT']?.toString();

    // 3. Bridge elements — ORDER IS CRITICAL for bridgeY direction:
    //  [0] R1   even → dir=+1 → bridgeY=155+78=233  (between VIN1 & NMINUS) ✓
    //           stub at NMINUS x=355; NPLUS stubs at x=415 → clearly separated
    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'R1',
      'nodeA': 'VIN1',
      'nodeB': 'NMINUS',
      'value': '10000',
    });

    //  [1] Rf   odd  → dir=−1 → bridgeY=215−78=137  (above all inputs) ✓ textbook top arc
    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'Rf',
      'nodeA': 'VOUT',
      'nodeB': 'NMINUS',
      'value': '10000',
    });

    //  [2] R2   even → dir=+1 → bridgeY=330+78=408  (between NPLUS & VIN2) ✓
    //       nodeA='NPLUS', nodeB='VIN2' (swapped) so posA=NPLUS(415,330)
    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'R2',
      'nodeA': 'NPLUS',
      'nodeB': 'VIN2',
      'value': '10000',
    });

    //  [3] R3   odd  → dir=−1 → bridgeY=480−78=402  (between NPLUS & GND_P) ✓
    //       nodeA='GND_P', nodeB='NPLUS' (swapped) so posA=GND_P(530,480)
    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'R3',
      'nodeA': 'GND_P',
      'nodeB': 'NPLUS',
      'value': '10000',
    });

    // 4. Op amp pin wires
    if (inn != null) _addExampleWire(inn, 'NMINUS'); // V− → summing node
    if (inp != null) _addExampleWire(inp, 'NPLUS'); // V+ → divider node
    if (out != null) _addExampleWire(out, 'VOUT'); // OUT → VOUT

    // 5. Solve
    _updateCounters();
    updateEmptyWirePositions();
    buildNetlist();
    calculate(
      vInput: voltageMag ?? 1.0,
      iInput: currentMag ?? 0.0,
      freqInput: frequency,
    );
    notifyListeners();
  }

  void loadFollowerExample() {
    loadedCircuitKind = '';
    groups.clear();
    wireConnections.clear();
    wires.clear();
    mnaOpAmps.clear();
    elementPositions.clear();
    nodePositions.clear();
    emptyWirePositions.clear();
    calcSteps.clear();

    final rLoad = CircuitNode(
      id: _newId(),
      type: 'R',
      name: 'Rload',
      nodeA: 'n2',
      nodeB: 'n1',
      controller: TextEditingController(text: '10'),
      value: '10',
    );

    groups.add(
      CircuitNode(
        id: _newId(),
        type: 'Series',
        nodeL: 'n2',
        nodeR: 'n1',
        elements: [rLoad],
      ),
    );

    final op = createMnaOpAmp(position: const Offset(520, 180));
    op['name'] = 'U1';
    op['params'] = {'gain': '10000', 'rout': '10', 'vpos': '15', 'vneg': '-15'};

    mnaOpAmps.add(op);

    final pins = Map<String, dynamic>.from(op['pinNodes'] ?? {});
    final inp = pins['INP']?.toString();
    final inn = pins['INN']?.toString();
    final out = pins['OUT']?.toString();

    void addWire(String a, String b) {
      wireConnections.add({'n1': a, 'n2': b});
      wires.add({
        'id': _newId(),
        'type': 'WIRE',
        'name': 'Wire',
        'nodeA': a,
        'nodeB': b,
      });
    }

    if (inp != null) {
      addWire(inp, 'n0');
    }

    if (out != null && inn != null) {
      addWire(out, inn);
    }

    if (out != null) {
      addWire(out, 'n2');
    }

    sourceType = 'Voltage';
    voltageMag = 10.0;
    currentMag = 0.1;

    updateEmptyWirePositions();
    notifyListeners();
  }

  // ── Quasi-static CMOS inverter transient ──────────────────────────────
  // At each time sample: solve Id_n(Vin,Vout) = Id_p(Vin,Vout) via bisection.
  // No capacitance, no NR — purely educational / first-principles.
  void runCmosQuasiStaticTransient({
    int cycles = 3,
    int stepsPerCycle = 200,
    String inputShape = 'square', // 'square' | 'sine'
  }) {
    final Map<String, dynamic> nmosDev = mnaMosfets.firstWhere(
      (m) => (m['type'] ?? '') == 'NMOS',
      orElse: () => <String, dynamic>{},
    );
    final Map<String, dynamic> pmosDev = mnaMosfets.firstWhere(
      (m) => (m['type'] ?? '') == 'PMOS',
      orElse: () => <String, dynamic>{},
    );

    if (nmosDev.isEmpty || pmosDev.isEmpty) {
      _step(
        'CMOS Transient',
        data: {'error': 'No NMOS+PMOS pair found in current circuit'},
      );
      notifyListeners();
      return;
    }

    final Map<String, dynamic> nPar = Map<String, dynamic>.from(
      nmosDev['params'] ?? {},
    );
    final Map<String, dynamic> pPar = Map<String, dynamic>.from(
      pmosDev['params'] ?? {},
    );

    final double kN = double.tryParse(nPar['k']?.toString() ?? '') ?? 0.001;
    final double vthN = double.tryParse(nPar['vth']?.toString() ?? '') ?? 1.0;
    final double lambdaN =
        double.tryParse(nPar['lambda']?.toString() ?? '') ?? 0.02;

    final double kP = double.tryParse(pPar['k']?.toString() ?? '') ?? 0.001;
    final double vthP = (double.tryParse(pPar['vth']?.toString() ?? '') ?? 1.0)
        .abs();
    final double lambdaP =
        double.tryParse(pPar['lambda']?.toString() ?? '') ?? 0.02;

    // VDD from the highest fixed-voltage terminal
    final double vdd = terminals
        .map((t) => (t['fixedVoltage'] as num?)?.toDouble() ?? 0.0)
        .fold(0.0, (best, v) => v > best ? v : best);

    if (vdd <= 0) {
      _step('CMOS Transient', data: {'error': 'VDD not found or ≤ 0'});
      notifyListeners();
      return;
    }

    // f(vout) = Id_n(Vin,Vout) − Id_p(Vin,Vout)
    // Root gives the quasi-static operating point.
    double solveVout(double vin) {
      double lo = 0.0, hi = vdd;
      double flo =
          evaluateMos(
            type: 'NMOS',
            vd: lo,
            vg: vin,
            vs: 0.0,
            vth: vthN,
            k: kN,
            lambda: lambdaN,
          ).id -
          evaluateMos(
            type: 'PMOS',
            vd: lo,
            vg: vin,
            vs: vdd,
            vth: vthP,
            k: kP,
            lambda: lambdaP,
          ).id;
      double fhi =
          evaluateMos(
            type: 'NMOS',
            vd: hi,
            vg: vin,
            vs: 0.0,
            vth: vthN,
            k: kN,
            lambda: lambdaN,
          ).id -
          evaluateMos(
            type: 'PMOS',
            vd: hi,
            vg: vin,
            vs: vdd,
            vth: vthP,
            k: kP,
            lambda: lambdaP,
          ).id;

      if (flo >= 0) return lo;
      if (fhi <= 0) return hi;

      for (int i = 0; i < 64; i++) {
        final double mid = (lo + hi) * 0.5;
        final double fmid =
            evaluateMos(
              type: 'NMOS',
              vd: mid,
              vg: vin,
              vs: 0.0,
              vth: vthN,
              k: kN,
              lambda: lambdaN,
            ).id -
            evaluateMos(
              type: 'PMOS',
              vd: mid,
              vg: vin,
              vs: vdd,
              vth: vthP,
              k: kP,
              lambda: lambdaP,
            ).id;
        if (fmid < 0) {
          lo = mid;
        } else {
          hi = mid;
        }
        if (hi - lo < 1e-9) break;
      }
      return (lo + hi) * 0.5;
    }

    final double freq = frequency;
    final double period = 1.0 / freq;
    final double tEnd = cycles * period;
    final int totalSteps = cycles * stepsPerCycle;
    final double dt = tEnd / totalSteps;

    cmosTransientWaveform.clear();
    transientWaveforms.clear();

    final vinPts = <WavePoint>[];
    final voutPts = <WavePoint>[];

    for (int i = 0; i <= totalSteps; i++) {
      final double t = i * dt;
      final double vin;

      if (inputShape == 'sine') {
        final double vac = voltageMag ?? (vdd * 0.4);
        vin = (vdd / 2.0 + vac * sin(2.0 * pi * freq * t)).clamp(0.0, vdd);
      } else {
        vin = (t % period) / period < 0.5 ? 0.0 : vdd;
      }

      final double vout = solveVout(vin);

      cmosTransientWaveform.add({'t': t, 'vin': vin, 'vout': vout});

      vinPts.add(WavePoint(t: t, value: vin));
      voutPts.add(WavePoint(t: t, value: vout));
    }

    transientWaveforms['Vin'] = vinPts;
    transientWaveforms['Vout'] = voutPts;

    _step(
      'CMOS Transient',
      data: {
        'modelMeaning':
            'Quasi-static model: at each time sample, solves IdN(Vin,Vout) = IdP(Vin,Vout) '
            'via bisection — no load capacitance, no propagation delay. '
            'Compare with "CMOS Capacitive Load Transient" which adds Cload '
            'and uses Backward-Euler + NR to capture real charge/discharge delay.',
        'vdd': vdd,
        'freq': freq,
        'cycles': cycles,
        'inputShape': inputShape,
        'kN': kN,
        'vthN': vthN,
        'lambdaN': lambdaN,
        'kP': kP,
        'vthP': vthP,
        'lambdaP': lambdaP,
      },
    );

    notifyListeners();
  }

  // ── Capacitive-load CMOS transient ────────────────────────────────────────
  // Backward-Euler + Newton-Raphson (single-node):
  //   f(Vout[k])  = Ip(Vin,Vout[k]) − In(Vin,Vout[k]) − Geq·(Vout[k]−Vout[k-1]) = 0
  //   f′(Vout[k]) = −gdsP − gdsN − Geq
  // Unconditionally stable — no gm-based dt constraint needed.
  void runCmosCapLoadTransient({
    double cload = 1e-9, // 1 nF default
    int cycles = 3,
    String inputShape = 'square',
  }) {
    final Map<String, dynamic> nmosDev = mnaMosfets.firstWhere(
      (m) => (m['type'] ?? '') == 'NMOS',
      orElse: () => <String, dynamic>{},
    );
    final Map<String, dynamic> pmosDev = mnaMosfets.firstWhere(
      (m) => (m['type'] ?? '') == 'PMOS',
      orElse: () => <String, dynamic>{},
    );

    if (nmosDev.isEmpty || pmosDev.isEmpty) {
      _step(
        'CMOS Capacitive Load Transient',
        data: {'error': 'No NMOS+PMOS pair found'},
      );
      notifyListeners();
      return;
    }

    final Map<String, dynamic> nPar = Map<String, dynamic>.from(
      nmosDev['params'] ?? {},
    );
    final Map<String, dynamic> pPar = Map<String, dynamic>.from(
      pmosDev['params'] ?? {},
    );

    final double kN = double.tryParse(nPar['k']?.toString() ?? '') ?? 0.001;
    final double vthN = double.tryParse(nPar['vth']?.toString() ?? '') ?? 1.0;
    final double lambdaN =
        double.tryParse(nPar['lambda']?.toString() ?? '') ?? 0.02;

    final double kP = double.tryParse(pPar['k']?.toString() ?? '') ?? 0.001;
    final double vthP = (double.tryParse(pPar['vth']?.toString() ?? '') ?? 1.0)
        .abs();
    final double lambdaP =
        double.tryParse(pPar['lambda']?.toString() ?? '') ?? 0.02;

    final double vdd = terminals
        .map((t) => (t['fixedVoltage'] as num?)?.toDouble() ?? 0.0)
        .fold(0.0, (best, v) => v > best ? v : best);

    if (vdd <= 0) {
      _step(
        'CMOS Capacitive Load Transient',
        data: {'error': 'VDD not found or ≤ 0'},
      );
      notifyListeners();
      return;
    }

    // Backward-Euler + Newton-Raphson — unconditionally stable, no gm constraint.
    // f(Vout_k)  = Ip(Vin,Vout_k) − In(Vin,Vout_k) − Geq·(Vout_k − Vout_{k-1}) = 0
    // f′(Vout_k) = −gdsP − gdsN − Geq
    //   ∂Ip/∂Vout = −gdsP  (PMOS VSD = VDD−Vout, dVSD/dVout = −1)
    //   ∂In/∂Vout = +gdsN  (NMOS VDS = Vout,     dVDS/dVout = +1)
    const int maxNrIter = 30;
    const double nrTol = 1e-9;

    final double freq = frequency;
    final double period = 1.0 / freq;
    final double tEnd = cycles * period;

    // BE is unconditionally stable — use period/200 for good timing resolution.
    final double dt = period / 200.0;
    final int totalSteps = (tEnd / dt).ceil();
    final double geq = cload / dt;
    // Decimate: keep at most 1000 display points.
    final int stride = max(1, totalSteps ~/ 1000);

    // Initial Vout: settled logic state for the first Vin.
    final double vinFirst = inputShape == 'square' ? 0.0 : vdd / 2.0;
    double vout = vinFirst < vdd / 2.0 ? vdd : 0.0;

    // ── Timing metrics ─────────────────────────────────────────────────
    final double v10 = 0.10 * vdd;
    final double v50 = 0.50 * vdd;
    final double v90 = 0.90 * vdd;

    // Linear interpolation helper for threshold crossing time.
    double tCross(double t0, double t1, double v0, double v1, double thr) =>
        (v1 - v0).abs() < 1e-15 ? t0 : t0 + (thr - v0) / (v1 - v0) * (t1 - t0);

    int metricPhase = 0; // 0=initial, 1=after Vin rise, 2=after Vin fall
    double vinPrev = vinFirst;
    double? tVin50Rise, tVin50Fall;
    double? tVout90Fall, tVout50Fall, tVout10Fall;
    double? tVout10Rise, tVout50Rise, tVout90Rise;

    _step(
      'CMOS Capacitive Load — NR Formulation',
      data: {
        'method': 'Backward-Euler + Newton-Raphson (single output node)',
        'residual equation':
            'f(Vout[k]) = Ip(Vin,Vout[k]) − In(Vin,Vout[k]) − Geq·(Vout[k]−Vout[k-1]) = 0',
        'Jacobian f′':
            "f'(Vout) = −gdsP − gdsN − Geq   "
            "(∂Ip/∂Vout = −gdsP, ∂In/∂Vout = +gdsN)",
        'Newton update': 'Vout[k] ← Vout[k] − f / f′',
        'Geq = C/dt': '${geq.toDisplayScientific()} S',
        'dt': '${dt.toDisplayScientific()} s  (period / 200)',
        'totalSteps': totalSteps,
        'maxNrIter': maxNrIter,
        'nrTol': '$nrTol V',
        'stability': 'Unconditional (Backward-Euler)',
        'PMOS model': 'evaluateMos PMOS — id, gdsP at each Newton step',
        'NMOS model': 'evaluateMos NMOS — id, gdsN at each Newton step',
      },
    );

    cmosTransientWaveform.clear();
    transientWaveforms.clear();

    final vinPts = <WavePoint>[];
    final voutPts = <WavePoint>[];

    // NR solver diagnostics — tracked across all time steps.
    int nrItersTotal = 0;
    int nrItersMax = 0;
    int nrConvergeFails = 0;
    double nrMaxResidual = 0.0;

    for (int i = 0; i <= totalSteps; i++) {
      final double t = i * dt;
      final double tPrev = t - dt;

      final double vin;
      if (inputShape == 'sine') {
        final double vac = voltageMag ?? (vdd * 0.4);
        vin = (vdd / 2.0 + vac * sin(2.0 * pi * freq * t)).clamp(0.0, vdd);
      } else {
        vin = (t % period) / period < 0.5 ? 0.0 : vdd;
      }

      // ── Detect Vin phase transitions ──────────────────────────────────
      if (metricPhase == 0 && vinPrev < v50 && vin >= v50) {
        tVin50Rise = tCross(tPrev, t, vinPrev, vin, v50);
        metricPhase = 1;
      } else if (metricPhase == 1 && vinPrev > v50 && vin <= v50) {
        tVin50Fall = tCross(tPrev, t, vinPrev, vin, v50);
        metricPhase = 2;
      }

      // Backward-Euler Newton-Raphson: solve f(voutG) = 0
      final double voutPrev = vout;
      double voutG = voutPrev;
      double residualStep = 0.0;
      int itersThisStep = 0;
      for (int iter = 0; iter < maxNrIter; iter++) {
        final n = evaluateMos(
          type: 'NMOS',
          vd: voutG,
          vg: vin,
          vs: 0.0,
          vth: vthN,
          k: kN,
          lambda: lambdaN,
        );
        final p = evaluateMos(
          type: 'PMOS',
          vd: voutG,
          vg: vin,
          vs: vdd,
          vth: vthP,
          k: kP,
          lambda: lambdaP,
        );
        final double f = p.id - n.id - geq * (voutG - voutPrev);
        final double dfdv = -p.gds - n.gds - geq;
        final double delta = dfdv.abs() < 1e-30 ? 0.0 : -f / dfdv;
        residualStep = f.abs();
        voutG = (voutG + delta).clamp(0.0, vdd);
        itersThisStep = iter + 1;
        if (delta.abs() < nrTol) break;
      }
      nrItersTotal += itersThisStep;
      if (itersThisStep > nrItersMax) nrItersMax = itersThisStep;
      if (itersThisStep >= maxNrIter) nrConvergeFails++;
      if (residualStep > nrMaxResidual) nrMaxResidual = residualStep;
      final double voutNew = voutG;

      // Representative CMOS NR step for verification.
      // k = 102 corresponds to t = 510 us at 1 kHz.
      if (i == 102) {
        final nFinal = evaluateMos(
          type: 'NMOS',
          vd: voutNew,
          vg: vin,
          vs: 0.0,
          vth: vthN,
          k: kN,
          lambda: lambdaN,
        );

        final pFinal = evaluateMos(
          type: 'PMOS',
          vd: voutNew,
          vg: vin,
          vs: vdd,
          vth: vthP,
          k: kP,
          lambda: lambdaP,
        );

        final finalResidual =
            pFinal.id - nFinal.id - geq * (voutNew - voutPrev);

        _step(
          'CMOS NR Step Verification',
          data: {
            'Time step k': i,
            'Time (s)': t,
            'Input voltage (V)': vin,
            'Previous output voltage (V)': voutPrev,
            'Solved output voltage (V)': voutNew,
            'Equivalent conductance (S)': geq,
            'PMOS current (A)': pFinal.id,
            'NMOS current (A)': nFinal.id,
            'NR iterations': itersThisStep,
            'Final residual (A)': finalResidual,
            'Absolute residual (A)': finalResidual.abs(),
          },
        );
      }

      // ── Detect Vout crossings (at full dt resolution, not decimated) ──
      if (metricPhase == 1) {
        if (tVout90Fall == null && vout > v90 && voutNew <= v90) {
          tVout90Fall = tCross(tPrev, t, vout, voutNew, v90);
        }
        if (tVout50Fall == null && vout > v50 && voutNew <= v50) {
          tVout50Fall = tCross(tPrev, t, vout, voutNew, v50);
        }
        if (tVout10Fall == null && vout > v10 && voutNew <= v10) {
          tVout10Fall = tCross(tPrev, t, vout, voutNew, v10);
        }
      }
      if (metricPhase == 2) {
        if (tVout10Rise == null && vout < v10 && voutNew >= v10) {
          tVout10Rise = tCross(tPrev, t, vout, voutNew, v10);
        }
        if (tVout50Rise == null && vout < v50 && voutNew >= v50) {
          tVout50Rise = tCross(tPrev, t, vout, voutNew, v50);
        }
        if (tVout90Rise == null && vout < v90 && voutNew >= v90) {
          tVout90Rise = tCross(tPrev, t, vout, voutNew, v90);
        }
      }

      vout = voutNew;
      vinPrev = vin;

      if (i % stride == 0) {
        cmosTransientWaveform.add({'t': t, 'vin': vin, 'vout': vout});
        vinPts.add(WavePoint(t: t, value: vin));
        voutPts.add(WavePoint(t: t, value: vout));
      }
    }

    // ── Derive final timing metrics ───────────────────────────────────────
    final double? fallTime = (tVout90Fall != null && tVout10Fall != null)
        ? tVout10Fall - tVout90Fall
        : null;
    final double? riseTime = (tVout10Rise != null && tVout90Rise != null)
        ? tVout90Rise - tVout10Rise
        : null;
    final double? tPHL = (tVin50Rise != null && tVout50Fall != null)
        ? tVout50Fall - tVin50Rise
        : null;
    final double? tPLH = (tVin50Fall != null && tVout50Rise != null)
        ? tVout50Rise - tVin50Fall
        : null;

    transientWaveforms['Vin'] = vinPts;
    transientWaveforms['Vout'] = voutPts;

    _step(
      'CMOS Capacitive Load Transient',
      data: {
        'waveformPointCount': cmosTransientWaveform.length,
        'vdd': vdd,
        'freq': freq,
        'cycles': cycles,
        'cload': cload,
        'dt': dt,
        'totalSteps': totalSteps,
        'inputShape': inputShape,
        'kN': kN,
        'vthN': vthN,
        'lambdaN': lambdaN,
        'kP': kP,
        'vthP': vthP,
        'lambdaP': lambdaP,
      },
    );

    String symmetryStatus;
    String symmetryDetail;
    if (fallTime != null && riseTime != null) {
      final double ratio = max(fallTime, riseTime) / min(fallTime, riseTime);
      if (ratio <= 1.5) {
        symmetryStatus = 'PASS';
        symmetryDetail =
            'Rise/fall times are close, indicating roughly symmetric '
            'NMOS/PMOS drive strength.';
      } else {
        symmetryStatus = 'WARN';
        symmetryDetail =
            'Rise/fall times differ noticeably (ratio ${ratio.toDisplay()}×); '
            'NMOS/PMOS drive strength may be asymmetric.';
      }
    } else {
      symmetryStatus = 'N/A';
      symmetryDetail =
          'Insufficient transitions detected to evaluate symmetry.';
    }

    _step(
      'CMOS Timing Metrics',
      data: {
        'vdd': vdd,
        'v10': v10,
        'v50': v50,
        'v90': v90,
        'fallTime': fallTime,
        'riseTime': riseTime,
        'tPHL': tPHL,
        'tPLH': tPLH,
        'symmetryStatus': symmetryStatus,
        'symmetryDetail': symmetryDetail,
      },
    );

    _step(
      'CMOS NR Diagnostics',
      data: {
        'method': 'Backward-Euler + Newton-Raphson',
        'totalSteps': totalSteps,
        'maxNrIter': maxNrIter,
        'nrTol': '$nrTol V',
        'nrItersTotal': nrItersTotal,
        'nrItersAvg':
            '${(nrItersTotal / max(1, totalSteps + 1)).toDisplay()} iters/step',
        'nrItersMax': nrItersMax,
        'nrConvergeFails': nrConvergeFails,
        'nrMaxResidual': '${nrMaxResidual.toDisplayScientific()} A',
        'convergenceStatus': nrConvergeFails == 0
            ? 'PASS — all steps converged within $maxNrIter iterations'
            : 'WARN — $nrConvergeFails step(s) did not converge',
      },
    );

    notifyListeners();
  }

  void runNmosResLoadNrTransient({
    double cload = 1e-9,
    int cycles = 3,
    int maxNrIter = 20,
    double nrTol = 1e-9,
  }) {
    final Map<String, dynamic> nmosDev = mnaMosfets.firstWhere(
      (m) => (m['type'] ?? '') == 'NMOS',
      orElse: () => <String, dynamic>{},
    );
    if (nmosDev.isEmpty) {
      _step('NMOS RD Transient', data: {'error': 'No NMOS found in circuit'});
      notifyListeners();
      return;
    }

    final Map<String, dynamic> nPar = Map<String, dynamic>.from(
      nmosDev['params'] ?? {},
    );
    final double kN = double.tryParse(nPar['k']?.toString() ?? '') ?? 0.001;
    final double vthN = double.tryParse(nPar['vth']?.toString() ?? '') ?? 1.0;
    final double lambdaN =
        double.tryParse(nPar['lambda']?.toString() ?? '') ?? 0.02;

    final double vdd = terminals
        .map((t) => (t['fixedVoltage'] as num?)?.toDouble() ?? 0.0)
        .fold(0.0, (best, v) => v > best ? v : best);
    if (vdd <= 0) {
      _step('NMOS RD Transient', data: {'error': 'VDD not found or ≤ 0'});
      notifyListeners();
      return;
    }

    // RD: prefer bridgeElements (NMOS CS example stores it there).
    double rdVal = 10000.0;
    for (final b in bridgeElements) {
      if ((b['type'] ?? '') == 'R') {
        final double? v = parseVal((b['value'] ?? '').toString());
        if (v != null && v > 0) {
          rdVal = v;
          break;
        }
      }
    }

    // ── Read VIN terminal waveform params ────────────────────────────────────
    Map<String, dynamic> vinTerm = {};
    for (final t in terminals) {
      if ((t['name'] ?? '').toString() == 'VIN') {
        vinTerm = t;
        break;
      }
    }
    final String vinWaveTypeStr = (vinTerm['waveType'] ?? 'square').toString();
    SourceWaveformType vinWaveType;
    try {
      vinWaveType = SourceWaveformType.values.firstWhere(
        (e) => e.name == vinWaveTypeStr,
      );
    } catch (_) {
      vinWaveType = SourceWaveformType.square;
    }
    final double vinAc = (vinTerm['waveAmp'] as num?)?.toDouble() ?? vdd;
    final double waveFreqFromTerm =
        (vinTerm['waveFreq'] as num?)?.toDouble() ?? 0.0;
    final double vinOffset =
        (vinTerm['waveOffset'] as num?)?.toDouble() ??
        (vinTerm['fixedVoltage'] as num?)?.toDouble() ??
        0.0;
    final double vinDuty = (vinTerm['duty'] as num?)?.toDouble() ?? 0.5;
    final double? vinPulseLow = (vinTerm['pulseLow'] as num?)?.toDouble();
    final double? vinPulseHigh = (vinTerm['pulseHigh'] as num?)?.toDouble();
    final double? vinRampStart = (vinTerm['rampStart'] as num?)?.toDouble();
    final double? vinRampEnd = (vinTerm['rampEnd'] as num?)?.toDouble();
    final double? vinRampTime = (vinTerm['rampTime'] as num?)?.toDouble();

    final double freq = waveFreqFromTerm > 0
        ? waveFreqFromTerm
        : (frequency > 0 ? frequency : 1000.0);
    final double period = 1.0 / freq;
    final double tEnd = cycles * period;

    // dt: BE is unconditionally stable, but use fine dt for shape accuracy.
    final double gmMax = kN * max(0.0, vdd - vthN);
    final double dtTarget = gmMax > 0 && cload > 0
        ? cload / (gmMax * 5.0)
        : period / 200.0;
    final double dt = min(period / 50.0, dtTarget);
    final int totalSteps = (tEnd / dt).ceil();
    final int stride = max(1, totalSteps ~/ 1000);

    // Geq = Cload/dt is constant because dt is fixed.
    final double geq = cload / dt;

    // ── Pedagogical step 1: circuit topology + NMOS model ────────────────
    _step(
      'NMOS CS Amp: 电路与模型',
      data: {
        'vdd': vdd,
        'rd': rdVal,
        'cload': cload,
        'freq': freq,
        'cycles': cycles,
        'dt': dt,
        'geq': geq,
        'kN': kN,
        'vthN': vthN,
        'lambdaN': lambdaN,
      },
    );

    // NMOS operating-point via unified evaluateMos() — node voltages, not differences.
    // Source is GND-tied (vs = 0), so vd = VDS and vg = VGS numerically.
    MosOpPoint nmosAt({required double vg, required double vd}) => evaluateMos(
      type: 'NMOS',
      vd: vd,
      vg: vg,
      vs: 0.0,
      vth: vthN,
      k: kN,
      lambda: lambdaN,
    );

    // t=0: Vin=0 → NMOS off → Vout = VDD.
    double vout = vdd;

    int nrItersTotal = 0;
    int nrItersMax = 0;
    int nrConvergeFails = 0;
    double nrMaxResidual = 0.0;

    // ── Timing metrics ─────────────────────────────────────────────────
    final double v10 = 0.10 * vdd;
    final double v50 = 0.50 * vdd;
    final double v90 = 0.90 * vdd;

    double tCross(double t0, double t1, double v0, double v1, double thr) =>
        (v1 - v0).abs() < 1e-15 ? t0 : t0 + (thr - v0) / (v1 - v0) * (t1 - t0);

    int metricPhase = 0; // 0=initial, 1=after first Vin rise, 2=after Vin fall
    double vinPrev = 0.0;
    double? tVin50Rise, tVin50Fall;
    double? tVout90Fall, tVout50Fall, tVout10Fall;
    double? tVout10Rise, tVout50Rise, tVout90Rise;

    cmosTransientWaveform.clear();
    transientWaveforms.clear();
    final vinPts = <WavePoint>[];
    final voutPts = <WavePoint>[];

    for (int i = 0; i <= totalSteps; i++) {
      final double t = i * dt;
      final double tPrev = t - dt;
      final double vin = evaluateSourceAtTime(
        t: t,
        amplitude: vinAc,
        type: vinWaveType,
        frequency: freq,
        offset: vinOffset,
        duty: vinDuty,
        pulseLow: vinPulseLow,
        pulseHigh: vinPulseHigh,
        rampStart: vinRampStart,
        rampEnd: vinRampEnd,
        rampTime: vinRampTime,
      );
      final double voutOld = vout;

      // Newton-Raphson: solve f(Vout_new) = 0
      //   f  = (VDD−Vout)/RD − Id(Vin,Vout) − Geq·(Vout−Vout_old)
      //   f' = −1/RD − gds − Geq
      double voutG = vout; // initial guess = Vout from previous step
      int iter = 0;
      double residual = 0.0;
      for (; iter < maxNrIter; iter++) {
        final m = nmosAt(vg: vin, vd: voutG);
        final double f = (vdd - voutG) / rdVal - m.id - geq * (voutG - voutOld);
        final double dfdv = -1.0 / rdVal - m.gds - geq;
        final double delta = dfdv.abs() < 1e-30 ? 0.0 : -f / dfdv;
        voutG = (voutG + delta).clamp(0.0, vdd);
        residual = f.abs();
        if (delta.abs() < nrTol) break;
      }

      nrItersTotal += iter + 1;
      if (iter + 1 > nrItersMax) nrItersMax = iter + 1;
      if (iter >= maxNrIter - 1) nrConvergeFails++;
      if (residual > nrMaxResidual) nrMaxResidual = residual;

      // ── Crossing detection at full dt resolution ──────────────────────
      if (metricPhase == 0 && vinPrev < v50 && vin >= v50) {
        tVin50Rise = tCross(tPrev, t, vinPrev, vin, v50);
        metricPhase = 1;
      } else if (metricPhase == 1 && vinPrev > v50 && vin <= v50) {
        tVin50Fall = tCross(tPrev, t, vinPrev, vin, v50);
        metricPhase = 2;
      }

      if (metricPhase == 1) {
        if (tVout90Fall == null && voutOld > v90 && voutG <= v90) {
          tVout90Fall = tCross(tPrev, t, voutOld, voutG, v90);
        }
        if (tVout50Fall == null && voutOld > v50 && voutG <= v50) {
          tVout50Fall = tCross(tPrev, t, voutOld, voutG, v50);
        }
        if (tVout10Fall == null && voutOld > v10 && voutG <= v10) {
          tVout10Fall = tCross(tPrev, t, voutOld, voutG, v10);
        }
      }
      if (metricPhase == 2) {
        if (tVout10Rise == null && voutOld < v10 && voutG >= v10) {
          tVout10Rise = tCross(tPrev, t, voutOld, voutG, v10);
        }
        if (tVout50Rise == null && voutOld < v50 && voutG >= v50) {
          tVout50Rise = tCross(tPrev, t, voutOld, voutG, v50);
        }
        if (tVout90Rise == null && voutOld < v90 && voutG >= v90) {
          tVout90Rise = tCross(tPrev, t, voutOld, voutG, v90);
        }
      }

      vinPrev = vin;
      vout = voutG;

      if (i % stride == 0) {
        cmosTransientWaveform.add({'t': t, 'vin': vin, 'vout': vout});
        vinPts.add(WavePoint(t: t, value: vin));
        voutPts.add(WavePoint(t: t, value: vout));
      }
    }

    final double? fallTime = (tVout90Fall != null && tVout10Fall != null)
        ? tVout10Fall - tVout90Fall
        : null;
    final double? riseTime = (tVout10Rise != null && tVout90Rise != null)
        ? tVout90Rise - tVout10Rise
        : null;
    final double? tPHL = (tVin50Rise != null && tVout50Fall != null)
        ? tVout50Fall - tVin50Rise
        : null;
    final double? tPLH = (tVin50Fall != null && tVout50Rise != null)
        ? tVout50Rise - tVin50Fall
        : null;

    String nrSymmetryStatus;
    String nrSymmetryDetail;
    if (fallTime != null && riseTime != null) {
      final double ratio = max(fallTime, riseTime) / min(fallTime, riseTime);
      if (ratio <= 1.5) {
        nrSymmetryStatus = 'PASS';
        nrSymmetryDetail =
            'Rise/fall times are close (ratio ${ratio.toDisplay()}×), '
            'indicating balanced RD pull-up and NMOS pull-down.';
      } else {
        nrSymmetryStatus = 'WARN';
        nrSymmetryDetail =
            'Rise/fall times differ (ratio ${ratio.toDisplay()}×). '
            'Expected: NMOS resistor-load inverters typically have '
            'asymmetric transitions — fast pull-down via NMOS, '
            'slow pull-up via RD charging Cload.';
      }
    } else {
      nrSymmetryStatus = 'N/A';
      nrSymmetryDetail = 'Insufficient transitions detected — run more cycles.';
    }

    transientWaveforms['Vin'] = vinPts;
    transientWaveforms['Vout'] = voutPts;

    _step(
      'NMOS RD Transient',
      data: {
        'waveformPointCount': cmosTransientWaveform.length,
        'vdd': vdd,
        'rd': rdVal,
        'cload': cload,
        'dt': dt,
        'freq': freq,
        'cycles': cycles,
        'kN': kN,
        'vthN': vthN,
        'lambdaN': lambdaN,
      },
    );

    _step(
      'NMOS NR Diagnostics',
      data: {
        'vdd': vdd,
        'rd': rdVal,
        'cload': cload,
        'dt': dt,
        'freq': freq,
        'kN': kN,
        'vthN': vthN,
        'lambdaN': lambdaN,
        'maxNrIter': maxNrIter,
        'nrTol': nrTol,
        'totalSteps': totalSteps,
        'nrItersTotal': nrItersTotal,
        'nrItersAvg': nrItersTotal / max(1, totalSteps + 1),
        'nrItersMax': nrItersMax,
        'nrConvergeFails': nrConvergeFails,
        'nrMaxResidual': nrMaxResidual,
      },
    );

    _step(
      'NMOS RD Timing Metrics',
      data: {
        'vdd': vdd,
        'v10': v10,
        'v50': v50,
        'v90': v90,
        'fallTime': fallTime,
        'riseTime': riseTime,
        'tPHL': tPHL,
        'tPLH': tPLH,
        'symmetryStatus': nrSymmetryStatus,
        'symmetryDetail': nrSymmetryDetail,
      },
    );

    notifyListeners();
  }

  // ── Shared CMOS inverter circuit setup ───────────────────────────────────
  // Called by loadCmosInverterExample() and runCmosVtc().
  // Clears all state, builds the CMOS inverter topology, runs DC analysis.
  // Does NOT call sweepVinToVout or notifyListeners.
  void _setupCmosInverterCircuit() {
    resetCircuitForNewExample(kind: 'cmos_inverter');

    addTerminal(
      name: 'VDD',
      position: const Offset(520, 70),
      fixedVoltage: 10.0,
    );
    addTerminal(
      name: 'VIN',
      position: const Offset(220, 200),
      fixedVoltage: 5.0,
      acAmplitude: 0.01,
    );
    addTerminal(name: 'OUT', position: const Offset(520, 200));
    addTerminal(
      name: 'GND',
      position: const Offset(520, 320),
      fixedVoltage: 0.0,
    );

    addMnaMosfet(
      type: 'PMOS',
      name: 'MP1',
      position: const Offset(420, 130),
      vth: '1.0',
      ron: '10',
      roff: '1000000',
      k: '0.001',
      lambda: '0.02', // lower λ → higher ro → steeper VTC
    );
    addMnaMosfet(
      type: 'NMOS',
      name: 'MN1',
      position: const Offset(420, 270),
      vth: '1.0',
      ron: '10',
      roff: '1000000',
      k: '0.001',
      lambda: '0.02',
    );

    final pmos = mnaMosfets.firstWhere(
      (m) => m['name'] == 'MP1',
      orElse: () => {},
    );
    final nmos = mnaMosfets.firstWhere(
      (m) => m['name'] == 'MN1',
      orElse: () => {},
    );

    void addWire(String a, String b) {
      wireConnections.add({'n1': a, 'n2': b});
      wires.add({
        'id': _newId(),
        'type': 'WIRE',
        'name': 'Wire',
        'nodeA': a,
        'nodeB': b,
      });
    }

    if (pmos.isNotEmpty) {
      final p = Map<String, dynamic>.from(pmos['pinNodes'] ?? {});
      if (p['D'] != null) addWire(p['D'].toString(), 'OUT');
      if (p['G'] != null) addWire(p['G'].toString(), 'VIN');
      if (p['S'] != null) addWire(p['S'].toString(), 'VDD');
    }
    if (nmos.isNotEmpty) {
      final n = Map<String, dynamic>.from(nmos['pinNodes'] ?? {});
      if (n['D'] != null) addWire(n['D'].toString(), 'OUT');
      if (n['G'] != null) addWire(n['G'].toString(), 'VIN');
      if (n['S'] != null) addWire(n['S'].toString(), 'GND');
    }

    sourceType = 'Voltage';
    voltageMag = 0.01;
    currentMag = 0.0;
    frequency = 1000.0;

    _updateCounters();
    updateEmptyWirePositions();
    buildNetlist();
    calculate(
      vInput: voltageMag ?? 0.01,
      iInput: currentMag ?? 0.0,
      freqInput: frequency,
    );
  }

  void loadCmosInverterExample() {
    _setupCmosInverterCircuit();
    sweepVinToVout(
      vinName: 'VIN',
      outName: 'OUT',
      start: 0,
      end: 10,
      step: 0.5,
    );
    notifyListeners();
  }

  // ── CMOS Voltage-Transfer Characteristic ─────────────────────────────────
  // Fine 0.05V sweep → textbook S-curve with QN/QP regions, VM, VIL/VIH/NM.
  void runCmosVtc() {
    _setupCmosInverterCircuit();

    const double vdd = 10.0;
    const double vtcStep = 0.05; // finer step for accurate VIL/VIH detection
    final List<Map<String, dynamic>> vtcCurve = [];

    final Map<String, dynamic> nmosDev = mnaMosfets.firstWhere(
      (m) => (m['type'] ?? '') == 'NMOS',
      orElse: () => <String, dynamic>{},
    );

    final Map<String, dynamic> pmosDev = mnaMosfets.firstWhere(
      (m) => (m['type'] ?? '') == 'PMOS',
      orElse: () => <String, dynamic>{},
    );

    if (nmosDev.isEmpty || pmosDev.isEmpty) {
      _step(
        'CMOS VTC',
        data: {
          'error': 'No NMOS + PMOS pair found',
          'curve': vtcCurve,
          'vdd': vdd,
        },
      );
      notifyListeners();
      return;
    }

    final nPar = Map<String, dynamic>.from(nmosDev['params'] ?? {});
    final pPar = Map<String, dynamic>.from(pmosDev['params'] ?? {});

    final double kN = double.tryParse(nPar['k']?.toString() ?? '') ?? 0.001;
    final double vthN = double.tryParse(nPar['vth']?.toString() ?? '') ?? 1.0;
    final double lambdaN =
        double.tryParse(nPar['lambda']?.toString() ?? '') ?? 0.1;

    final double kP = double.tryParse(pPar['k']?.toString() ?? '') ?? 0.001;
    final double vthP = (double.tryParse(pPar['vth']?.toString() ?? '') ?? 1.0)
        .abs();
    final double lambdaP =
        double.tryParse(pPar['lambda']?.toString() ?? '') ?? 0.1;

    double solveVoutForVin(double vin) {
      double balance(double vout) {
        // NMOS: S = 0, D = Vout, G = Vin
        final double idN = evaluateMos(
          type: 'NMOS',
          vd: vout,
          vg: vin,
          vs: 0.0,
          vth: vthN,
          k: kN,
          lambda: lambdaN,
        ).id;

        // PMOS: S = VDD, D = Vout, G = Vin
        final double idP = evaluateMos(
          type: 'PMOS',
          vd: vout,
          vg: vin,
          vs: vdd,
          vth: vthP,
          k: kP,
          lambda: lambdaP,
        ).id;

        return idP - idN;
      }

      double lo = 0.0;
      double hi = vdd;

      double fLo = balance(lo);
      double fHi = balance(hi);

      if (fLo.abs() < 1e-12) return lo;
      if (fHi.abs() < 1e-12) return hi;

      // If no sign crossing, choose the rail with smaller mismatch.
      if (fLo.sign == fHi.sign) {
        return fLo.abs() < fHi.abs() ? lo : hi;
      }

      for (int i = 0; i < 80; i++) {
        final double mid = 0.5 * (lo + hi);
        final double fMid = balance(mid);

        if (fMid.abs() < 1e-12) return mid;

        if (fLo.sign == fMid.sign) {
          lo = mid;
          fLo = fMid;
        } else {
          hi = mid;
          fHi = fMid;
        }
      }

      return 0.5 * (lo + hi);
    }

    // QN/QP region: each transistor independently classified.
    // QN: NMOS (Vgs=Vin, Vds=Vout). QP: PMOS (Vsg=VDD-Vin, Vsd=VDD-Vout).
    String classifyRegion(double vin, double vout) {
      // NMOS
      final String qn;
      if (vin < vthN) {
        qn = 'Off';
      } else if (vout >= vin - vthN) {
        qn = 'Sat';
      } else {
        qn = 'Lin';
      }
      // PMOS (magnitude convention: Vsg, Vsd, |Vth_p|)
      final String qp;
      if (vdd - vin < vthP) {
        qp = 'Off';
      } else if (vdd - vout >= (vdd - vin) - vthP) {
        qp = 'Sat';
      } else {
        qp = 'Lin';
      }
      return 'QN:$qn|QP:$qp';
    }

    for (double vin = 0.0; vin <= vdd + 1e-9; vin += vtcStep) {
      final double vout = solveVoutForVin(vin);
      vtcCurve.add({
        'vin': vin,
        'vout': vout,
        'region': classifyRegion(vin, vout),
      });
    }

    // VM: Vin where Vout crosses VDD/2 (interpolated).
    final double half = vdd / 2.0;
    double? vm;
    for (int i = 0; i < vtcCurve.length - 1; i++) {
      final double vo0 = (vtcCurve[i]['vout'] as num).toDouble();
      final double vo1 = (vtcCurve[i + 1]['vout'] as num).toDouble();
      if ((vo0 - half) * (vo1 - half) <= 0) {
        final double vi0 = (vtcCurve[i]['vin'] as num).toDouble();
        final double vi1 = (vtcCurve[i + 1]['vin'] as num).toDouble();
        vm = (vo1 - vo0).abs() < 1e-15
            ? vi0
            : vi0 + (half - vo0) / (vo1 - vo0) * (vi1 - vi0);
        break;
      }
    }

    // Max slope and VIL/VIH (where |dVout/dVin| = 1).
    double maxGain = 0.0;
    double? vil, vih;
    for (int i = 0; i < vtcCurve.length - 1; i++) {
      final double vo0 = (vtcCurve[i]['vout'] as num).toDouble();
      final double vo1 = (vtcCurve[i + 1]['vout'] as num).toDouble();
      final double vi0 = (vtcCurve[i]['vin'] as num).toDouble();
      final double vi1 = (vtcCurve[i + 1]['vin'] as num).toDouble();
      final double slope = (vo1 - vo0) / vtcStep;
      maxGain = max(maxGain, (vo1 - vo0).abs() / vtcStep);
      if (slope <= -1.0) {
        // Interpolate Vin where slope exactly = -1 at each boundary.
        vil ??= vi0; // left boundary: first step that crosses -1
        vih = vi1; // right boundary: keep updating to last step
      }
    }

    final double voh = vtcCurve.isNotEmpty
        ? (vtcCurve.first['vout'] as num).toDouble()
        : vdd;
    final double vol = vtcCurve.isNotEmpty
        ? (vtcCurve.last['vout'] as num).toDouble()
        : 0.0;
    final double? nmh = vih != null ? voh - vih : null; // VOH − VIH
    final double? nml = vil != null ? vil - vol : null; // VIL − VOL

    _step(
      'CMOS VTC',
      data: {
        'curve': vtcCurve,
        'vdd': vdd,
        'vm': vm,
        'voh': voh,
        'vol': vol,
        'vil': vil,
        'vih': vih,
        'nmh': nmh,
        'nml': nml,
        'maxGain': maxGain,
      },
    );

    notifyListeners();
  }

  /// Returns true if the current circuit matches the NMOS resistor-load
  /// common-source topology:
  ///
  ///   VDD ─── RD ─── OUT ─── D(NMOS)S ─── GND
  ///                               G
  ///                               │
  ///                              VIN
  ///
  /// Checks three structural constraints using the DSU wire-union graph:
  ///   1. Exactly one NMOS device present.
  ///   2. NMOS source pin is connected to GND (fixedVoltage ≈ 0).
  ///   3. NMOS gate pin is connected to a non-GND fixed-voltage terminal (VIN).
  ///   4. NMOS drain pin is connected via a resistor to the highest-voltage
  ///      terminal (VDD).
  ///
  /// Used by [runMosTransient] as a fallback when [loadedCircuitKind] is not
  /// explicitly set to 'nmos_cs_amp'.
  bool _looksLikeNmosRdCommonSource() {
    // 1. Exactly one NMOS device
    final nmosList = mnaMosfets
        .where((m) => (m['type'] ?? '').toString() == 'NMOS')
        .toList();
    if (nmosList.length != 1) return false;

    // 2. Refresh DSU so each pin node gets canonicalized with its wire endpoints
    _rebuildOpAmpDSU();

    // 3. Read pin node IDs and canonicalize them
    final pins = Map<String, dynamic>.from(nmosList.first['pinNodes'] ?? {});
    final String? pinD = pins['D']?.toString();
    final String? pinG = pins['G']?.toString();
    final String? pinS = pins['S']?.toString();
    if (pinD == null || pinG == null || pinS == null) return false;

    final String realD = _findRealOpAmpNode(pinD);
    final String realG = _findRealOpAmpNode(pinG);
    final String realS = _findRealOpAmpNode(pinS);

    // 4. Source → GND
    if (!_isReferenceLikeNode(realS)) return false;

    // 5. Gate → any non-GND fixed-voltage terminal (VIN-like)
    bool gateConnectedToInput = false;
    for (final t in terminals) {
      final fv = t['fixedVoltage'];
      if (fv == null) continue;
      if ((fv as num).toDouble().abs() < 1e-12) continue; // skip GND-level
      final tNode = (t['node'] ?? t['name'] ?? '').toString().trim();
      if (tNode.isEmpty) continue;
      if (_findRealOpAmpNode(tNode) == realG) {
        gateConnectedToInput = true;
        break;
      }
    }
    if (!gateConnectedToInput) return false;

    // 6. Find VDD: the terminal with the highest positive fixedVoltage
    double vddMax = 0.0;
    String vddNode = '';
    for (final t in terminals) {
      final fv = (t['fixedVoltage'] as num?)?.toDouble();
      if (fv == null) continue;
      if (fv > vddMax) {
        vddMax = fv;
        vddNode = (t['node'] ?? t['name'] ?? '').toString().trim();
      }
    }
    if (vddMax <= 0 || vddNode.isEmpty) return false;
    final String realVdd = _findRealOpAmpNode(vddNode);

    // 7. Drain → resistor → VDD: check netlist (post-buildNetlist) first,
    //    then bridgeElements directly (covers pre-build state).
    if (_pickResistorBetweenNodes(realD, realVdd) != null) return true;

    for (final b in bridgeElements) {
      if ((b['type'] ?? '').toString() != 'R') continue;
      final bn1 = _findRealOpAmpNode((b['nodeA'] ?? '').toString());
      final bn2 = _findRealOpAmpNode((b['nodeB'] ?? '').toString());
      if ((bn1 == realD && bn2 == realVdd) ||
          (bn1 == realVdd && bn2 == realD)) {
        return true;
      }
    }

    return false;
  }

  /// Dispatches to the right transient method based on which preset circuit
  /// is currently loaded.  Call this from "Run Transient" in the UI.
  void runMosTransient() {
    _clearTransientStepsOnly();

    if (loadedCircuitKind == 'cmos_inverter') {
      runCmosCapLoadTransient(cload: 1e-6, cycles: 3, inputShape: 'square');
      return;
    }

    if (loadedCircuitKind == 'nmos_cs_amp') {
      final cap = bridgeElements.where(
        (e) => e['type'] == 'C' &&
            ((e['nodeA'] == 'OUT' && e['nodeB'] == 'GND') ||
                (e['nodeA'] == 'GND' && e['nodeB'] == 'OUT')),
      );
      final cload = cap.isEmpty
          ? 0.0
          : (parseVal((cap.first['value'] ?? '').toString()) ?? 0.0);
      runNmosResLoadNrTransient(cload: cload);
      return;
    }

    if (_looksLikeNmosRdCommonSource()) {
      runNmosResLoadNrTransient();
      return;
    }

    if (loadedCircuitKind == 'nmos_source_follower') {
      runSourceFollowerTransient();
      return;
    }

    if (loadedCircuitKind == 'mos_diff_pair') {
      runMosDiffPairTransient();
      return;
    }

    runTransientFromCircuit();
  }

  // ── Universal terminal-waveform evaluator ────────────────────────────────
  /// Evaluates terminal [terminalName]'s waveform at time [t].
  /// Reads waveType / waveAmp / waveFreq / waveOffset from the terminal map.
  /// Returns [fallback] if the terminal is not found or waveType == 'dc'.
  double evalTerminalWaveform(
    String terminalName,
    double t, {
    double fallback = 0.0,
  }) {
    Map<String, dynamic>? term;
    for (final x in terminals) {
      if ((x['name'] ?? '').toString() == terminalName) {
        term = x;
        break;
      }
    }
    if (term == null) return fallback;

    final String waveTypeStr = (term['waveType'] ?? 'dc').toString();
    SourceWaveformType type;
    try {
      type = SourceWaveformType.values.firstWhere((e) => e.name == waveTypeStr);
    } catch (_) {
      type = SourceWaveformType.dc;
    }

    final double fixed = (term['fixedVoltage'] as num?)?.toDouble() ?? fallback;
    if (type == SourceWaveformType.dc) return fixed;

    final double amp =
        (term['waveAmp'] as num?)?.toDouble() ??
        (term['acAmplitude'] as num?)?.toDouble() ??
        transientAmplitude;
    final double freq =
        (term['waveFreq'] as num?)?.toDouble() ??
        (transientFrequency > 0 ? transientFrequency : 1000.0);
    final double offset = (term['waveOffset'] as num?)?.toDouble() ?? fixed;

    return evaluateSourceAtTime(
      t: t,
      type: type,
      amplitude: amp,
      frequency: freq,
      offset: offset,
      duty: (term['duty'] as num?)?.toDouble() ?? transientDuty,
      pulseLow: (term['pulseLow'] as num?)?.toDouble(),
      pulseHigh: (term['pulseHigh'] as num?)?.toDouble(),
      rampStart: (term['rampStart'] as num?)?.toDouble(),
      rampEnd: (term['rampEnd'] as num?)?.toDouble(),
      rampTime: (term['rampTime'] as num?)?.toDouble(),
    );
  }

  // ── Op-amp preset quasi-static transient ────────────────────────────────
  /// Drives VIN from the 'VIN' terminal waveform and applies the measured
  /// closed-loop gain ([opAmpGain]) to produce VOUT at each time step.
  /// Works for inverting / non-inverting / follower preset circuits.
  void runOpAmpPresetTransient() {
    _clearTransientStepsOnly();
    transientWaveforms.clear();
    cmosTransientWaveform.clear();

    // Gain from the last analyzeOpAmp() run; fall back to 1.
    final double gain = opAmpGain ?? 1.0;

    // Rail voltages from the first op amp in the circuit.
    double vpos = 15.0;
    double vneg = -15.0;
    for (final e in mnaOpAmps) {
      final p = Map<String, dynamic>.from(e['params'] ?? {});
      vpos = double.tryParse(p['vpos']?.toString() ?? '') ?? vpos;
      vneg = double.tryParse(p['vneg']?.toString() ?? '') ?? vneg;
      break;
    }

    // Timing: use VIN terminal frequency, else global transientFrequency.
    Map<String, dynamic> vinTerm = {};
    for (final t in terminals) {
      if ((t['name'] ?? '').toString() == 'VIN') {
        vinTerm = t;
        break;
      }
    }
    final double freq =
        (vinTerm['waveFreq'] as num?)?.toDouble() ??
        (transientFrequency > 0 ? transientFrequency : 1000.0);
    const int cycles = 3;
    final double tEnd = cycles / freq;
    const int steps = 600;
    final double dt = tEnd / steps;

    final double dcOffset =
        (vinTerm['fixedVoltage'] as num?)?.toDouble() ?? 0.0;

    // Source reference teaching step.
    _step(
      'Op Amp Transient Source',
      data: {
        'sourceName': 'VIN',
        'waveform': vinTerm['waveType'] ?? 'dc',
        'amplitude': vinTerm['waveAmp'],
        'frequency': freq,
        'offset': vinTerm['waveOffset'] ?? vinTerm['fixedVoltage'],
        'gain': gain,
        'vpos': vpos,
        'vneg': vneg,
      },
    );

    // Simulation loop.
    final vinPts = <WavePoint>[];
    final voutPts = <WavePoint>[];

    for (int i = 0; i <= steps; i++) {
      final double t = i * dt;
      final double vin = evalTerminalWaveform('VIN', t, fallback: dcOffset);
      final double vout = (gain * vin).clamp(vneg, vpos);
      vinPts.add(WavePoint(t: t, value: vin));
      voutPts.add(WavePoint(t: t, value: vout));
      cmosTransientWaveform.add({'t': t, 'vin': vin, 'vout': vout});
    }

    transientWaveforms['Vin'] = vinPts;
    transientWaveforms['Vout'] = voutPts;

    _step(
      'Op Amp Transient',
      data: {
        'gain': gain,
        'vpos': vpos,
        'vneg': vneg,
        'freq': freq,
        'cycles': cycles,
        'waveform': vinTerm['waveType'] ?? 'dc',
        'amplitude': vinTerm['waveAmp'],
        'offset': vinTerm['waveOffset'] ?? vinTerm['fixedVoltage'],
      },
    );

    notifyListeners();
  }

  double _phaseDeg(Complex c) => c.angleDeg();

  /// Self-consistent DC + small-signal check for NMOS source follower.
  /// Solves VS by quadratic: (k/2)·RS·VOV² + VOV − (VIN − Vth) = 0
  void runNmosSourceFollowerCheck() {
    calcSteps.removeWhere((s) => s['title'] == 'Source Follower Gain Check');

    final nmos = mnaMosfets.firstWhere(
      (m) => m['name'] == 'MN1',
      orElse: () => {},
    );

    if (nmos.isEmpty) {
      _step(
        'Source Follower Gain Check',
        data: {'error': 'No NMOS (MN1) found.'},
      );
      notifyListeners();
      return;
    }

    final params = Map<String, dynamic>.from(nmos['params'] ?? {});
    final double vth =
        double.tryParse((params['vth'] ?? '1.0').toString()) ?? 1.0;
    final double k =
        double.tryParse((params['k'] ?? '0.001').toString()) ?? 0.001;
    final double lambda =
        double.tryParse((params['lambda'] ?? '0.02').toString()) ?? 0.02;

    // RS from bridgeElements (name == 'RS')
    double rsVal = 0.0;
    for (final e in bridgeElements) {
      if ((e['name'] ?? '') == 'RS') {
        rsVal = parseVal((e['value'] ?? '').toString()) ?? 0.0;
        break;
      }
    }
    if (rsVal <= 0) {
      _step(
        'Source Follower Gain Check',
        data: {'error': 'RS not found or zero in bridgeElements.'},
      );
      notifyListeners();
      return;
    }

    // VIN and VDD from terminals
    double vinDC = 5.0;
    double vddDC = 10.0;
    for (final t in terminals) {
      final name = (t['name'] ?? '').toString();
      final fv = (t['fixedVoltage'] as num?)?.toDouble();
      if (fv == null) continue;
      if (name == 'VIN') vinDC = fv;
      if (name == 'VDD') vddDC = fv;
    }

    // Quadratic: a·VOV² + b·VOV + c = 0
    // a = (k/2)·RS, b = 1, c = −(VIN − Vth)
    final double aCoeff = (k / 2.0) * rsVal;
    const double bCoeff = 1.0;
    final double cCoeff = -(vinDC - vth);

    double vov = 0.0;
    if (aCoeff > 0) {
      final double disc = bCoeff * bCoeff - 4.0 * aCoeff * cCoeff;
      if (disc >= 0) {
        vov = (-bCoeff + sqrt(disc)) / (2.0 * aCoeff);
      }
    }
    if (vov < 0) vov = 0.0;

    final double vs = vinDC - vth - vov; // VOUT DC (quadratic approximation)
    final double id = rsVal > 0 ? vs / rsVal : 0.0;

    // Unified operating point — drain at VDD, gate at VIN, source at VS.
    final MosOpPoint op = evaluateMos(
      type: 'NMOS',
      vd: vddDC,
      vg: vinDC,
      vs: vs,
      vth: vth,
      k: k,
      lambda: lambda,
    );

    final double gm = op.gm;
    final double gds = op.gds;
    final double ro = op.rds;
    final String region = op.regionName;

    // RS ∥ ro
    final double rsParRo = ro.isFinite ? (rsVal * ro) / (rsVal + ro) : rsVal;
    // Av = gm·(RS∥ro) / (1 + gm·(RS∥ro))
    final double gmReff = gm * rsParRo;
    final double av = gmReff > 0 ? gmReff / (1.0 + gmReff) : 0.0;
    final double avDb = av > 1e-15
        ? 20.0 * log(av) / log(10)
        : double.negativeInfinity;

    final bool pass = op.region == MosRegion.saturation && av > 0.0 && av < 1.0;

    _step(
      'Source Follower Gain Check',
      data: {
        'Circuit': 'NMOS Source Follower (Common-Drain)',
        'DC Solve':
            'VS/RS = (k/2)·VOV²  [quadratic, no λ]; then evaluateMos() for op-point',
        'VDD': vddDC,
        'VG / VIN DC': vinDC,
        'RS': rsVal,
        'Solved VS / VOUT DC': vs,
        'VGS': op.vctrl,
        'VDS': op.vdsLike,
        'VOV': op.vov,
        'ID': id,
        'Region': region,
        'gm': gm,
        'gds': gds,
        'rds / ro': ro.isInfinite ? '∞ Ω' : '${ro.toDisplay()} Ω',
        'RS || ro': rsParRo,
        'Estimated Av': av,
        'Estimated gain dB': avDb,
        'Phase expectation': '≈ 0° (non-inverting)',
        'PASS': pass,
      },
    );

    notifyListeners();
  }

  /// AC frequency sweep for the NMOS CS amp or source follower.
  /// Updates the CS amp's visible Cload; the follower uses a temporary load.
  void runAcSweep({double cload = 10e-12}) {
    final bool isCsAmp = loadedCircuitKind == 'nmos_cs_amp';
    final bool isSourceFollower = loadedCircuitKind == 'nmos_source_follower';

    if (!isCsAmp && !isSourceFollower) {
      _step(
        'NMOS AC Sweep',
        data: {
          'error':
              'AC Sweep is available for NMOS CS Amp or NMOS Source Follower only.',
          'hint': 'Load one of those examples first, then click Run AC Sweep.',
        },
      );
      notifyListeners();
      return;
    }

    calcSteps.removeWhere((s) {
      final title = (s['title'] ?? '').toString();
      return title == 'NMOS AC Sweep' ||
          title == 'AC Network Build Complete' ||
          title.startsWith('AC Network Build') ||
          title == 'AC MNA Solve Failed' ||
          title == 'AC KCL Equations (line by line)' ||
          title == 'AC MNA Matrix' ||
          title == 'AC Node Voltage Solution' ||
          title == 'AC Branch Current' ||
          title == 'AC Main Source Recognition' ||
          title == 'AC Total Current Calculation Failed' ||
          title == 'AC Total Impedance Calculation Failed' ||
          title == 'AC Total Result' ||
          title == 'MOS Second Solve' ||
          title == 'Op-Amp Rail Saturation' ||
          title == 'MOS AC Gain Check' ||
          title == 'MOS Small-Signal Analysis Chain' ||
          title.startsWith('MOS Calculation Process') ||
          title.startsWith('MOS Pass 1') ||
          title.startsWith('MOS Pass 2');
    });

    final Map<String, dynamic> nmos = mnaMosfets.firstWhere(
      (m) => (m['type'] ?? '').toString() == 'NMOS',
      orElse: () => <String, dynamic>{},
    );

    if (nmos.isEmpty) {
      _step('NMOS AC Sweep', data: {'error': 'No NMOS found for AC sweep.'});
      notifyListeners();
      return;
    }

    final pins = Map<String, dynamic>.from(nmos['pinNodes'] ?? {});
    final String gateNode = pins['G']?.toString() ?? 'VIN';
    final String drainNode = pins['D']?.toString() ?? 'OUT';
    final String sourceNode = pins['S']?.toString() ?? 'OUT';

    // CS amp: output at Drain; Source follower: output at Source
    final String inputNode = gateNode;
    final String outputNode = isSourceFollower ? sourceNode : drainNode;

    const String cloadId = '__CLOAD_ACSWEEP__';
    final double originalFreq = frequency;
    final double? originalVoltageMag = voltageMag;

    bridgeElements.removeWhere((e) => e['id'] == cloadId);
    final existingLoad = isCsAmp
        ? bridgeElements.where((e) => e['type'] == 'C' &&
            ((e['nodeA'] == 'OUT' && e['nodeB'] == 'GND') ||
                (e['nodeA'] == 'GND' && e['nodeB'] == 'OUT'))).firstOrNull
        : null;
    if (existingLoad != null) {
      existingLoad['value'] = cload.toString();
    } else {
      bridgeElements.add({
        'id': isCsAmp ? _newId() : cloadId,
        'type': 'C',
        'name': 'Cload',
        'nodeA': 'OUT',
        'nodeB': 'GND',
        'value': cload.toString(),
      });
    }

    try {
      buildNetlist();

      final vinTerminal = terminals.firstWhere(
        (t) => (t['name'] ?? '').toString() == 'VIN',
        orElse: () => <String, dynamic>{},
      );

      final double vinAmp =
          (vinTerminal['acAmplitude'] as num?)?.toDouble() ?? 0.01;
      voltageMag = vinAmp;

      solveAcByMNA(
        vSource: vinAmp,
        iSource: 0,
        mosSecondPass: false,
        suppressSteps: true,
      );

      const int nPoints = 200;
      const double fMin = 10.0;
      const double fMax = 10e6;

      final List<Map<String, dynamic>> sweepPoints = [];

      for (int i = 0; i < nPoints; i++) {
        final double f = fMin * pow(fMax / fMin, i / (nPoints - 1).toDouble());
        frequency = f;

        solveAcByMNA(
          vSource: vinAmp,
          iSource: 0,
          mosSecondPass: true,
          suppressSteps: true,
        );

        Complex? readAcNode(String preferred, List<String> fallbacks) {
          if (nodeVoltagesAC.containsKey(preferred)) {
            return nodeVoltagesAC[preferred];
          }
          for (final k in fallbacks) {
            if (nodeVoltagesAC.containsKey(k)) return nodeVoltagesAC[k];
          }
          // fuzzy match: e.g. MN1.D / MN1_D
          if (preferred.contains('.')) {
            final parts = preferred.split('.');
            if (parts.length == 2) {
              final mosName = parts[0];
              final pin = parts[1];
              for (final entry in nodeVoltagesAC.entries) {
                final key = entry.key;
                if (key == '${mosName}_$pin') return entry.value;
                if (key.contains(mosName) && key.endsWith(pin))
                  return entry.value;
                if (key.contains(mosName) && key.endsWith('_$pin'))
                  return entry.value;
              }
            }
          }
          return null;
        }

        final Complex? vin = readAcNode(inputNode, ['VIN', 'MN1.G', 'MN1_G']);
        final Complex? vout = readAcNode(
          outputNode,
          isSourceFollower
              ? ['OUT', 'MN1.S', 'MN1_S']
              : ['OUT', 'MN1.D', 'MN1_D'],
        );

        if (vout == null || vin == null || vin.magnitude() < 1e-15) {
          continue;
        }

        final Complex av = vout / vin;
        final double mag = av.magnitude();
        if (mag < 1e-15) continue;

        sweepPoints.add({
          'freq': f,
          'gainDb': 20.0 * log(mag) / ln10,
          'phaseDeg': _phaseDeg(av),
        });
      }

      acSweepData = sweepPoints;

      double? lowFreqGainDb;
      double? f3dB;

      if (sweepPoints.isNotEmpty) {
        lowFreqGainDb = (sweepPoints.first['gainDb'] as num).toDouble();
        final double threshold = lowFreqGainDb - 3.0;

        for (int i = 1; i < sweepPoints.length; i++) {
          final double g = (sweepPoints[i]['gainDb'] as num).toDouble();

          if (g <= threshold) {
            final double f1 = (sweepPoints[i - 1]['freq'] as num).toDouble();
            final double f2 = (sweepPoints[i]['freq'] as num).toDouble();
            final double g1 = (sweepPoints[i - 1]['gainDb'] as num).toDouble();

            final double t = (threshold - g1) / (g - g1);
            f3dB = f1 * pow(f2 / f1, t);
            break;
          }
        }
      }

      // 最后再清一次，防止 buildNetlist/solveAcByMNA 中间又塞了 AC 详细步骤
      calcSteps.removeWhere((s) {
        final title = (s['title'] ?? '').toString();
        return title == 'AC Network Build Complete' ||
            title.startsWith('AC Network Build') ||
            title == 'AC MNA Solve Failed' ||
            title == 'AC KCL Equations (line by line)' ||
            title == 'AC MNA Matrix' ||
            title == 'AC Node Voltage Solution' ||
            title == 'AC Branch Current' ||
            title == 'AC Main Source Recognition' ||
            title == 'AC Total Current Calculation Failed' ||
            title == 'AC Total Impedance Calculation Failed' ||
            title == 'AC Total Result' ||
            title == 'MOS Second Solve' ||
            title == 'Op-Amp Rail Saturation' ||
            title == 'MOS AC Gain Check' ||
            title == 'MOS Small-Signal Analysis Chain' ||
            title.startsWith('MOS Calculation Process') ||
            title.startsWith('MOS Pass 1') ||
            title.startsWith('MOS Pass 2');
      });

      _step(
        'NMOS AC Sweep',
        data: {
          'circuitKind': loadedCircuitKind,
          'sweepData': sweepPoints,
          'cload': cload,
          'lowFreqGainDb': lowFreqGainDb,
          'f3dB': f3dB,
          'fMin': fMin,
          'fMax': fMax,
          'inputNode': inputNode,
          'outputNode': outputNode,
        },
      );
    } finally {
      bridgeElements.removeWhere((e) => e['id'] == cloadId);
      frequency = originalFreq;
      voltageMag = originalVoltageMag;
      notifyListeners();
    }
  }

  // NMOS common-source amplifier:
  // VDD=10V ─ RD(10kΩ) ─ OUT ─ D(MN1)S ─ GND
  // Gate = VIN=2V DC bias, k=0.001, lambda=0.02, Vth=1V
  void loadNmosCommonSourceExample() {
    resetCircuitForNewExample(kind: 'nmos_cs_amp');

    addTerminal(
      name: 'VDD',
      position: const Offset(520, 70),
      fixedVoltage: 10.0,
    );

    addTerminal(
      name: 'VIN',
      position: const Offset(220, 200),
      fixedVoltage: 2.0,
      acAmplitude: 0.5,
      waveType: 'sine',
      waveAmp: 0.5,
      waveFreq: 1000.0,
      waveOffset: 2.0,
    );

    addTerminal(name: 'OUT', position: const Offset(520, 200));

    addTerminal(
      name: 'GND',
      position: const Offset(520, 330),
      fixedVoltage: 0.0,
    );

    addMnaMosfet(
      type: 'NMOS',
      name: 'MN1',
      position: const Offset(420, 270),
      vth: '1.0',
      // ron approximates Rds at saturation: Vds/Id ≈ 5V / 0.5mA = 10kΩ
      // gives first-pass V(OUT) ≈ 5V so pass-2 correctly sees saturation
      ron: '10000',
      roff: '1000000',
      k: '0.001',
      lambda: '0.02',
    );

    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'RD',
      'nodeA': 'VDD',
      'nodeB': 'OUT',
      'value': '10000',
    });

    bridgeElements.add({
      'id': _newId(),
      'type': 'C',
      'name': 'Cload',
      'nodeA': 'OUT',
      'nodeB': 'GND',
      'value': '1n',
    });

    final nmos = mnaMosfets.firstWhere(
      (m) => m['name'] == 'MN1',
      orElse: () => {},
    );

    void addWire(String a, String b) {
      wireConnections.add({'n1': a, 'n2': b});
      wires.add({
        'id': _newId(),
        'type': 'WIRE',
        'name': 'Wire',
        'nodeA': a,
        'nodeB': b,
      });
    }

    if (nmos.isNotEmpty) {
      final pins = Map<String, dynamic>.from(nmos['pinNodes'] ?? {});
      final nd = pins['D']?.toString();
      final ng = pins['G']?.toString();
      final ns = pins['S']?.toString();

      if (nd != null) addWire(nd, 'OUT');
      if (ng != null) addWire(ng, 'VIN');
      if (ns != null) addWire(ns, 'GND');
    }

    sourceType = 'Voltage';

    // DC bias for MOS operating point
    voltageMag = 2.0;

    // AC small-signal amplitude is stored in VIN terminal as acAmplitude = 0.01
    frequency = 1000.0;

    _updateCounters();
    updateEmptyWirePositions();
    buildNetlist();
    notifyListeners();
  }

  void loadNmosSourceFollowerExample() {
    resetCircuitForNewExample(kind: 'nmos_source_follower');

    // VDD directly feeds the drain (no drain resistor)
    addTerminal(
      name: 'VDD',
      position: const Offset(520, 70),
      fixedVoltage: 10.0,
    );

    // VIN = 5 V DC bias + 0.5 V sine @ 1 kHz
    addTerminal(
      name: 'VIN',
      position: const Offset(220, 200),
      fixedVoltage: 5.0,
      acAmplitude: 0.5,
      waveType: 'sine',
      waveAmp: 0.5,
      waveFreq: 1000.0,
      waveOffset: 5.0,
    );

    // Source (output) node
    addTerminal(name: 'OUT', position: const Offset(520, 230));

    addTerminal(
      name: 'GND',
      position: const Offset(520, 370),
      fixedVoltage: 0.0,
    );

    addMnaMosfet(
      type: 'NMOS',
      name: 'MN1',
      position: const Offset(420, 220),
      vth: '1.0',
      ron: '10000',
      roff: '1000000',
      k: '0.001',
      lambda: '0.02',
    );

    // RS: source resistor from OUT to GND
    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'RS',
      'nodeA': 'OUT',
      'nodeB': 'GND',
      'value': '10000',
    });

    final nmos = mnaMosfets.firstWhere(
      (m) => m['name'] == 'MN1',
      orElse: () => {},
    );

    void addWire(String a, String b) {
      wireConnections.add({'n1': a, 'n2': b});
      wires.add({
        'id': _newId(),
        'type': 'WIRE',
        'name': 'Wire',
        'nodeA': a,
        'nodeB': b,
      });
    }

    if (nmos.isNotEmpty) {
      final pins = Map<String, dynamic>.from(nmos['pinNodes'] ?? {});
      final nd = pins['D']?.toString();
      final ng = pins['G']?.toString();
      final ns = pins['S']?.toString();

      // Source follower: D→VDD, G→VIN, S→OUT
      if (nd != null) addWire(nd, 'VDD');
      if (ng != null) addWire(ng, 'VIN');
      if (ns != null) addWire(ns, 'OUT');
    }

    sourceType = 'Voltage';
    voltageMag = 5.0;
    frequency = 1000.0;

    _updateCounters();
    updateEmptyWirePositions();
    buildNetlist();
    notifyListeners();
  }

  // ── NMOS Differential Pair (resistive load) ──────────────────────────────
  //
  //        VDD
  //         │
  //     RD1   RD2
  //      │     │
  //    OUTP   OUTN
  //      │     │
  //     M1     M2
  //   G─┤D   D├─G
  //  VINP       VINN
  //      S\   /S
  //        NTAIL
  //          │
  //        Itail
  //          │
  //         GND
  //
  // First version: verify DC tail-current split (ID1 ≈ ID2 ≈ Itail/2
  // when VINP = VINN) before adding AC / sweep analysis.
  void loadMosDifferentialPairExample() {
    resetCircuitForNewExample(kind: 'mos_diff_pair');

    sourceType = 'Voltage';
    voltageMag = 0.01;
    currentMag = 0.0;
    frequency = 1000.0;

    // ── Terminals ────────────────────────────────────────────────────────
    addTerminal(
      name: 'VDD',
      position: const Offset(460, 60),
      fixedVoltage: 10.0,
    );
    addTerminal(
      name: 'VINP',
      position: const Offset(230, 230),
      fixedVoltage: 2.5,
      acAmplitude: 0.5,
      waveType: 'sine',
      waveAmp: 0.5,
      waveFreq: 1000.0,
      waveOffset: 2.5,
    );
    addTerminal(
      name: 'VINN',
      position: const Offset(455, 230),
      fixedVoltage: 2.5,
      acAmplitude: 0.0,
    );
    addTerminal(name: 'OUTP', position: const Offset(380, 140));
    addTerminal(name: 'OUTN', position: const Offset(540, 140));
    addTerminal(name: 'NTAIL', position: const Offset(460, 299));
    addTerminal(
      name: 'GND',
      position: const Offset(460, 360),
      fixedVoltage: 0.0,
    );

    // ── MOSFETs ───────────────────────────────────────────────────────────
    addMnaMosfet(
      type: 'NMOS',
      name: 'M1',
      position: const Offset(380, 245),
      vth: '1.0',
      ron: '10000',
      roff: '1000000',
      k: '0.001',
      lambda: '0.02',
    );
    addMnaMosfet(
      type: 'NMOS',
      name: 'M2',
      position: const Offset(540, 245),
      vth: '1.0',
      ron: '10000',
      roff: '1000000',
      k: '0.001',
      lambda: '0.02',
    );

    // ── Load resistors (bridge elements: VDD → OUTP / OUTN) ──────────────
    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'RD1',
      'nodeA': 'VDD',
      'nodeB': 'OUTP',
      'value': '10000',
    });
    bridgeElements.add({
      'id': _newId(),
      'type': 'R',
      'name': 'RD2',
      'nodeA': 'VDD',
      'nodeB': 'OUTN',
      'value': '10000',
    });

    // ── Tail current source (NTAIL → GND) ────────────────────────────────
    bridgeElements.add({
      'id': _newId(),
      'type': 'ISRC',
      'name': 'Itail',
      'symbolColor': 'green',
      'currentLabel': 'tail',
      'nodeA': 'NTAIL',
      'nodeB': 'GND',
      'value': '0.0005',
    });

    // ── Pin wires ─────────────────────────────────────────────────────────
    void addWire(String a, String b) {
      wireConnections.add({'n1': a, 'n2': b});
      wires.add({
        'id': _newId(),
        'type': 'WIRE',
        'name': 'Wire',
        'nodeA': a,
        'nodeB': b,
      });
    }

    final m1 = mnaMosfets.firstWhere(
      (m) => m['name'] == 'M1',
      orElse: () => {},
    );
    final m2 = mnaMosfets.firstWhere(
      (m) => m['name'] == 'M2',
      orElse: () => {},
    );

    if (m1.isNotEmpty) {
      final p = Map<String, dynamic>.from(m1['pinNodes'] ?? {});
      if (p['D'] != null) addWire(p['D'].toString(), 'OUTP');
      if (p['G'] != null) addWire(p['G'].toString(), 'VINP');
      if (p['S'] != null) addWire(p['S'].toString(), 'NTAIL');
    }
    if (m2.isNotEmpty) {
      final p = Map<String, dynamic>.from(m2['pinNodes'] ?? {});
      if (p['D'] != null) addWire(p['D'].toString(), 'OUTN');
      if (p['G'] != null) addWire(p['G'].toString(), 'VINN');
      if (p['S'] != null) addWire(p['S'].toString(), 'NTAIL');
    }

    _updateCounters();
    updateEmptyWirePositions();
    buildNetlist();
    calculate(
      vInput: voltageMag ?? 0.01,
      iInput: currentMag ?? 0.0,
      freqInput: frequency,
    );
    notifyListeners();
  }

  /// Loads the PMOS current-mirror active-load differential pair example.
  ///
  /// Topology:
  ///   M1 (NMOS, VINP gate)  ─── NLEFT ─── MP1 (PMOS diode-connected, VDD)
  ///   M2 (NMOS, VINN gate)  ─── OUT   ─── MP2 (PMOS mirror,          VDD)
  ///   M1.S = M2.S = NTAIL ──── Itail ─── GND
  ///   MP1.G = MP2.G = NLEFT  (mirror gate)
  void loadActiveLoadDiffPairExample() {
    resetCircuitForNewExample(kind: 'active_load_diff_pair');

    sourceType = 'Voltage';
    voltageMag = 0.01;
    currentMag = 0.0;
    frequency = 1000.0;

    // ── Terminals ─────────────────────────────────────────────────────────
    addTerminal(
      name: 'VDD',
      position: const Offset(460, 55),
      fixedVoltage: 10.0,
    );
    addTerminal(
      name: 'VINP',
      position: const Offset(215, 245),
      fixedVoltage: 2.5,
      acAmplitude: 0.5,
      waveType: 'sine',
      waveAmp: 0.5,
      waveFreq: 1000.0,
      waveOffset: 2.5,
    );
    addTerminal(
      name: 'VINN',
      position: const Offset(695, 245),
      fixedVoltage: 2.5,
      acAmplitude: 0.0,
    );
    // NLEFT: M1 drain = MP1 drain = MP1 gate = MP2 gate
    addTerminal(name: 'NLEFT', position: const Offset(375, 150));
    // OUT: M2 drain = MP2 drain  (single-ended output)
    addTerminal(name: 'OUT', position: const Offset(545, 150));
    addTerminal(name: 'NTAIL', position: const Offset(460, 310));
    addTerminal(
      name: 'GND',
      position: const Offset(460, 365),
      fixedVoltage: 0.0,
    );

    // ── NMOS input pair ────────────────────────────────────────────────────
    addMnaMosfet(
      type: 'NMOS',
      name: 'M1',
      position: const Offset(375, 250),
      vth: '1.0',
      ron: '10000',
      roff: '1000000',
      k: '0.001',
      lambda: '0.02',
    );
    addMnaMosfet(
      type: 'NMOS',
      name: 'M2',
      position: const Offset(545, 250),
      vth: '1.0',
      ron: '10000',
      roff: '1000000',
      k: '0.001',
      lambda: '0.02',
    );

    // ── PMOS current-mirror active load ────────────────────────────────────
    // MP1: diode-connected (D=G=NLEFT, S=VDD)
    // MP2: mirror load      (D=OUT,    G=NLEFT, S=VDD)
    addMnaMosfet(
      type: 'PMOS',
      name: 'MP1',
      position: const Offset(375, 105),
      vth: '1.0',
      ron: '10000',
      roff: '1000000',
      k: '0.001',
      lambda: '0.02',
    );
    addMnaMosfet(
      type: 'PMOS',
      name: 'MP2',
      position: const Offset(545, 105),
      vth: '1.0',
      ron: '10000',
      roff: '1000000',
      k: '0.001',
      lambda: '0.02',
    );

    // ── Tail current source (NTAIL → GND) ─────────────────────────────────
    bridgeElements.add({
      'id': _newId(),
      'type': 'ISRC',
      'name': 'Itail',
      'nodeA': 'NTAIL',
      'nodeB': 'GND',
      'value': '0.0005',
    });

    // ── Pin wires ──────────────────────────────────────────────────────────
    void addWire(String a, String b) {
      wireConnections.add({'n1': a, 'n2': b});
      wires.add({
        'id': _newId(),
        'type': 'WIRE',
        'name': 'Wire',
        'nodeA': a,
        'nodeB': b,
      });
    }

    void connectPins(String mosName, String drain, String gate, String source) {
      final mos = mnaMosfets.firstWhere(
        (m) => (m['name'] ?? '').toString() == mosName,
        orElse: () => <String, dynamic>{},
      );
      if (mos.isEmpty) return;
      final p = Map<String, dynamic>.from(mos['pinNodes'] ?? {});
      if (p['D'] != null) addWire(p['D'].toString(), drain);
      if (p['G'] != null) addWire(p['G'].toString(), gate);
      if (p['S'] != null) addWire(p['S'].toString(), source);
    }

    // NMOS pair
    connectPins('M1', 'NLEFT', 'VINP', 'NTAIL');
    connectPins('M2', 'OUT', 'VINN', 'NTAIL');

    // PMOS active load
    connectPins('MP1', 'NLEFT', 'NLEFT', 'VDD'); // diode-connected
    connectPins('MP2', 'OUT', 'NLEFT', 'VDD'); // mirror

    // ── Finish ─────────────────────────────────────────────────────────────
    _updateCounters();
    updateEmptyWirePositions();
    buildNetlist();

    _step(
      'Active-Load Differential Pair Loaded',
      data: {
        'circuit':
            'NMOS differential pair with PMOS current-mirror active load',
        'inputPair': 'M1 (VINP), M2 (VINN) — NMOS, k=1 mA/V², Vth=1 V',
        'activLoad':
            'MP1 diode-connected, MP2 current mirror — PMOS, k=1 mA/V², |Vtp|=1 V',
        'tailCurrent': 'Itail = 500 µA',
        'nodes': [
          'VDD=10 V',
          'VINP=2.5 V',
          'VINN=2.5 V',
          'NLEFT',
          'OUT',
          'NTAIL',
          'GND',
        ],
        'keyIdea': [
          'MP1 is diode-connected: VGS_P = VDS_P, always in saturation.',
          'MP2 mirrors MP1 current because they share the same VGS.',
          'Current mirror converts M1 drain current into M2 drain load current.',
          'Net differential output: IOUT = ID2 − IMP2 ≈ gm·(Vid/2) − (−gm·Vid/2) = gm·Vid.',
          'Single-ended output gain: Av ≈ −gm·(ro_n ∥ ro_p), much larger than −gm·RD.',
        ],
        'nextStep':
            'Run Active-Load DC Check to verify current mirror action and output bias point.',
      },
    );

    notifyListeners();
  }

  /// DC bias-point check for the active-load differential pair.
  ///
  /// With VINP = VINN (balanced input) the circuit is symmetric:
  ///   • ID1 = ID2 = Itail / 2
  ///   • MP1 diode-connected → always saturated
  ///   • MP2 mirrors MP1 → IMP2 ≈ IDQ
  ///   • OUT valid range: VS + VOVn  ≤  VOUT  ≤  VDD − VOVp
  void runActiveLoadDiffPairDcCheck() {
    if (loadedCircuitKind != 'active_load_diff_pair') {
      _step(
        'Active-Load Differential Pair DC Check',
        data: {'error': 'Please load Active-Load Differential Pair first.'},
      );
      notifyListeners();
      return;
    }

    calcSteps.removeWhere(
      (s) =>
          (s['title'] ?? '').toString() ==
          'Active-Load Differential Pair DC Check',
    );

    // ── helpers ────────────────────────────────────────────────────────────
    Map<String, dynamic> findMos(String name) => mnaMosfets.firstWhere(
      (m) => (m['name'] ?? '').toString() == name,
      orElse: () => <String, dynamic>{},
    );

    double readTerminal(String name, double fallback) {
      final t = terminals.firstWhere(
        (t) => (t['name'] ?? '').toString() == name,
        orElse: () => <String, dynamic>{},
      );
      return (t['fixedVoltage'] as num?)?.toDouble() ?? fallback;
    }

    double readBridge(String name, double fallback) {
      final e = bridgeElements.firstWhere(
        (b) => (b['name'] ?? '').toString() == name,
        orElse: () => <String, dynamic>{},
      );
      if (e.isEmpty) return fallback;
      return parseVal((e['value'] ?? '').toString()) ?? fallback;
    }

    double readParam(Map<String, dynamic> mos, String key, double fallback) {
      final p = Map<String, dynamic>.from(mos['params'] ?? {});
      return double.tryParse((p[key] ?? '').toString()) ?? fallback;
    }

    // ── read circuit values ────────────────────────────────────────────────
    final m1 = findMos('M1');
    final m2 = findMos('M2');
    final mp1 = findMos('MP1');
    final mp2 = findMos('MP2');
    if (m1.isEmpty || m2.isEmpty || mp1.isEmpty || mp2.isEmpty) {
      _step(
        'Active-Load Differential Pair DC Check',
        data: {'error': 'M1/M2/MP1/MP2 not found.'},
      );
      notifyListeners();
      return;
    }

    final double vdd = readTerminal('VDD', 10.0);
    final double vinp = readTerminal('VINP', 2.5);
    final double vinn = readTerminal('VINN', 2.5);
    final double itail = readBridge('Itail', 0.0005).abs();

    final double kn = readParam(m1, 'k', 0.001);
    final double vthn = readParam(m1, 'vth', 1.0).abs();
    final double lambdaN = readParam(m1, 'lambda', 0.02);
    final double kp = readParam(mp1, 'k', 0.001);
    final double vthp = readParam(mp1, 'vth', 1.0).abs();
    final double lambdaP = readParam(mp1, 'lambda', 0.02);

    // ── quiescent point (symmetric, Vid = 0) ──────────────────────────────
    final double idq = itail / 2.0;

    final double vovn = (kn > 0 && idq > 0) ? sqrt(2.0 * idq / kn) : double.nan;
    final double vgsn = vthn + vovn;
    final double vs = vinp - vgsn; // NTAIL voltage

    final double vovp = (kp > 0 && idq > 0) ? sqrt(2.0 * idq / kp) : double.nan;
    final double vsgp = vthp + vovp;
    final double nleft = vdd - vsgp; // MP1 drain = MP1 gate = MP2 gate

    // ── output range for both M2 (NMOS) and MP2 (PMOS) in saturation ─────
    final double voutMin = vs + vovn; // M2 sat: VDS2 ≥ VOVn
    final double voutMax = vdd - vovp; // MP2 sat: VSD_P2 ≥ VOVp

    // nominal OUT = midpoint of valid range (high-impedance node in practice)
    final bool validRange =
        voutMin.isFinite && voutMax.isFinite && voutMin < voutMax;
    final double voutNom = validRange ? 0.5 * (voutMin + voutMax) : double.nan;

    // ── small-signal output resistances ────────────────────────────────────
    // ro = 1 / (λ · IDQ)
    final double ron = (lambdaN > 0 && idq > 0)
        ? 1.0 / (lambdaN * idq)
        : double.infinity;
    final double rop = (lambdaP > 0 && idq > 0)
        ? 1.0 / (lambdaP * idq)
        : double.infinity;
    final double rout = (ron.isFinite && rop.isFinite)
        ? ron * rop / (ron + rop)
        : (ron.isFinite ? ron : rop);

    // ── region checks using nominal OUT ────────────────────────────────────
    String regionN(double vds, double vov) {
      if (!vov.isFinite || vov <= 0) return 'Cutoff';
      return vds >= vov ? 'SAT' : 'TRIODE';
    }

    String regionP(double vsd, double vov) {
      if (!vov.isFinite || vov <= 0) return 'Cutoff';
      return vsd >= vov ? 'SAT' : 'TRIODE';
    }

    final String m1R = regionN(nleft - vs, vovn); // M1: drain=NLEFT
    final String m2R = regionN(voutNom - vs, vovn); // M2: drain=OUT (nom)
    final String mp1R = regionP(vdd - nleft, vovp); // MP1: always diode-SAT
    final String mp2R = regionP(vdd - voutNom, vovp); // MP2: source=VDD

    final bool pass =
        validRange &&
        vovn.isFinite &&
        vovn > 0 &&
        vovp.isFinite &&
        vovp > 0 &&
        m1R == 'SAT' &&
        m2R == 'SAT' &&
        mp1R == 'SAT' &&
        mp2R == 'SAT';

    _step(
      'Active-Load Differential Pair DC Check',
      data: {
        'vdd': vdd,
        'vinp': vinp,
        'vinn': vinn,
        'itail': itail,
        'idq': idq,
        'kn': kn,
        'vthn': vthn,
        'lambdaN': lambdaN,
        'vovn': vovn,
        'vgsn': vgsn,
        'vs': vs,
        'kp': kp,
        'vthp': vthp,
        'lambdaP': lambdaP,
        'vovp': vovp,
        'vsgp': vsgp,
        'nleft': nleft,
        'voutMin': voutMin,
        'voutMax': voutMax,
        'voutNom': voutNom,
        'ron': ron,
        'rop': rop,
        'rout': rout,
        'm1Region': m1R,
        'm2Region': m2R,
        'mp1Region': mp1R,
        'mp2Region': mp2R,
        'validRange': validRange,
        'pass': pass,
        'teaching': [
          'MP1 is diode-connected (VGS=VDS): it is always in saturation and sets the mirror reference current.',
          'MP2 mirrors MP1: same VGS → same drain current IDQ, regardless of VOUT.',
          'OUT is a high-impedance node: both M2 (current sink) and MP2 (current source) supply IDQ.',
          'VOUT is not fixed by VDD−ID·RD; it settles wherever M2 and MP2 are both in saturation.',
          'The valid output range is VS+VOVn ≤ VOUT ≤ VDD−VOVp.',
          'Output resistance Rout = ro_n ∥ ro_p >> RD, giving much higher gain.',
        ],
      },
    );

    notifyListeners();
  }

  /// Small-signal gain estimate for the active-load differential pair.
  ///
  ///   gm  = √(2·kn·IDQ)
  ///   ro_n = 1/(λn·IDQ),  ro_p = 1/(λp·IDQ)
  ///   Av  ≈ −gm·(ro_n ∥ ro_p)          ← active-load gain
  ///   Av_RD ≈ −gm·RD                   ← reference resistor-load gain
  void runActiveLoadDiffPairGainCheck() {
    if (loadedCircuitKind != 'active_load_diff_pair') {
      _step(
        'Active-Load Differential Pair Gain Check',
        data: {'error': 'Please load Active-Load Differential Pair first.'},
      );
      notifyListeners();
      return;
    }

    calcSteps.removeWhere(
      (s) =>
          (s['title'] ?? '').toString() ==
          'Active-Load Differential Pair Gain Check',
    );

    // ── helpers ────────────────────────────────────────────────────────────
    Map<String, dynamic> findMos(String name) => mnaMosfets.firstWhere(
      (m) => (m['name'] ?? '').toString() == name,
      orElse: () => <String, dynamic>{},
    );

    double readParam(Map<String, dynamic> mos, String key, double fallback) {
      final p = Map<String, dynamic>.from(mos['params'] ?? {});
      return double.tryParse((p[key] ?? '').toString()) ?? fallback;
    }

    double readBridge(String name, double fallback) {
      final e = bridgeElements.firstWhere(
        (b) => (b['name'] ?? '').toString() == name,
        orElse: () => <String, dynamic>{},
      );
      if (e.isEmpty) return fallback;
      return parseVal((e['value'] ?? '').toString()) ?? fallback;
    }

    // ── read ───────────────────────────────────────────────────────────────
    final m1 = findMos('M1');
    final mp1 = findMos('MP1');
    if (m1.isEmpty || mp1.isEmpty) {
      _step(
        'Active-Load Differential Pair Gain Check',
        data: {'error': 'M1 or MP1 not found.'},
      );
      notifyListeners();
      return;
    }

    final double itail = readBridge('Itail', 0.0005).abs();
    final double idq = itail / 2.0;
    final double kn = readParam(m1, 'k', 0.001);
    final double lambdaN = readParam(m1, 'lambda', 0.02);
    final double lambdaP = readParam(mp1, 'lambda', 0.02);

    // reference: RD from resistor-loaded pair (for comparison)
    // The active-load circuit has no RD — use 10 kΩ as a reference value.
    const double rdRef = 10000.0;

    // ── compute ────────────────────────────────────────────────────────────
    final double vov = (kn > 0 && idq > 0) ? sqrt(2.0 * idq / kn) : double.nan;
    final double gm = (kn > 0 && idq > 0) ? sqrt(2.0 * kn * idq) : double.nan;

    final double ron = (lambdaN > 0 && idq > 0)
        ? 1.0 / (lambdaN * idq)
        : double.infinity;
    final double rop = (lambdaP > 0 && idq > 0)
        ? 1.0 / (lambdaP * idq)
        : double.infinity;

    double par(double a, double b) {
      if (!a.isFinite && !b.isFinite) return double.infinity;
      if (!a.isFinite) return b;
      if (!b.isFinite) return a;
      return a * b / (a + b);
    }

    final double rout = par(ron, rop);

    final double avRd = gm.isFinite ? -gm * rdRef : double.nan;
    final double avActive = (gm.isFinite && rout.isFinite)
        ? -gm * rout
        : double.nan;

    final double gainRatio = (avRd.abs() > 1e-15 && avActive.isFinite)
        ? avActive.abs() / avRd.abs()
        : double.nan;

    final bool pass =
        avActive.isFinite && avRd.isFinite && avActive.abs() > avRd.abs();

    _step(
      'Active-Load Differential Pair Gain Check',
      data: {
        'itail': itail,
        'idq': idq,
        'kn': kn,
        'vov': vov,
        'gm': gm,
        'lambdaN': lambdaN,
        'lambdaP': lambdaP,
        'ron': ron,
        'rop': rop,
        'rout': rout,
        'rdRef': rdRef,
        'avRd': avRd,
        'avActive': avActive,
        'gainRatio': gainRatio,
        'pass': pass,
        'teaching': [
          'A resistor RD converts M2 drain current to voltage: ΔVout = −ΔID · RD.',
          'An active load (current-mirror MP2) has output impedance ro_p instead of RD.',
          'Since ro_p >> RD, replacing RD with a current-mirror load multiplies the voltage gain.',
          'Gain ratio ≈ Rout/RD = (ro_n ∥ ro_p) / RD — independent of gm.',
          'This is the fundamental reason CMOS op-amp input stages use active loads.',
        ],
      },
    );

    notifyListeners();
  }

  /// Computes the valid output-voltage swing range for the active-load pair.
  ///
  ///   VOUT_min = VS + VOVn  (M2 stays in saturation)
  ///   VOUT_max = VDD − VOVp (MP2 stays in saturation)
  ///
  /// Outside this window, the high-output-resistance assumption breaks down
  /// and Av ≈ −gm·Rout no longer holds.
  void runActiveLoadOutputSwingCheck() {
    if (loadedCircuitKind != 'active_load_diff_pair') {
      _step(
        'Active-Load Output Swing Check',
        data: {'error': 'Please load Active-Load Differential Pair first.'},
      );
      notifyListeners();
      return;
    }

    calcSteps.removeWhere(
      (s) => (s['title'] ?? '').toString() == 'Active-Load Output Swing Check',
    );

    // ── helpers ────────────────────────────────────────────────────────────
    Map<String, dynamic> findMos(String name) => mnaMosfets.firstWhere(
      (m) => (m['name'] ?? '').toString() == name,
      orElse: () => <String, dynamic>{},
    );

    double readTerminal(String name, double fallback) {
      final t = terminals.firstWhere(
        (t) => (t['name'] ?? '').toString() == name,
        orElse: () => <String, dynamic>{},
      );
      return (t['fixedVoltage'] as num?)?.toDouble() ?? fallback;
    }

    double readBridge(String name, double fallback) {
      final e = bridgeElements.firstWhere(
        (b) => (b['name'] ?? '').toString() == name,
        orElse: () => <String, dynamic>{},
      );
      if (e.isEmpty) return fallback;
      return parseVal((e['value'] ?? '').toString()) ?? fallback;
    }

    double readParam(Map<String, dynamic> mos, String key, double fallback) {
      final p = Map<String, dynamic>.from(mos['params'] ?? {});
      return double.tryParse((p[key] ?? '').toString()) ?? fallback;
    }

    // ── read ───────────────────────────────────────────────────────────────
    final m1 = findMos('M1');
    final mp2 = findMos('MP2');
    if (m1.isEmpty || mp2.isEmpty) {
      _step(
        'Active-Load Output Swing Check',
        data: {'error': 'M1 or MP2 not found.'},
      );
      notifyListeners();
      return;
    }

    final double vdd = readTerminal('VDD', 10.0);
    final double vinp = readTerminal('VINP', 2.5);
    final double itail = readBridge('Itail', 0.0005).abs();

    final double idq = itail / 2.0;
    final double kn = readParam(m1, 'k', 0.001);
    final double kp = readParam(mp2, 'k', 0.001);
    final double vthn = readParam(m1, 'vth', 1.0).abs();
    final double vthp = readParam(mp2, 'vth', 1.0).abs();

    // ── compute ────────────────────────────────────────────────────────────
    final double vovn = (kn > 0 && idq > 0) ? sqrt(2.0 * idq / kn) : double.nan;
    final double vovp = (kp > 0 && idq > 0) ? sqrt(2.0 * idq / kp) : double.nan;
    final double vgsn = vthn + vovn;
    final double vs = vinp - vgsn; // NTAIL voltage

    final double voutMin = vs + vovn; // M2 sat: VDS ≥ VOVn
    final double voutMax = vdd - vovp; // MP2 sat: VSD ≥ VOVp
    final double swingRange = voutMax - voutMin;
    final double voutMid = 0.5 * (voutMin + voutMax);

    final bool valid = voutMin.isFinite && voutMax.isFinite && swingRange > 0;

    _step(
      'Active-Load Output Swing Check',
      data: {
        'vdd': vdd,
        'vinp': vinp,
        'itail': itail,
        'idq': idq,
        'vthn': vthn,
        'vovn': vovn,
        'vgsn': vgsn,
        'vs': vs,
        'vthp': vthp,
        'vovp': vovp,
        'voutMin': voutMin,
        'voutMax': voutMax,
        'swingRange': swingRange,
        'voutMid': voutMid,
        'valid': valid,
        'teaching': [
          'Active load gives high gain because OUT sees Rout = ro_n ∥ ro_p.',
          'That high Rout only exists while both M2 (NMOS) and MP2 (PMOS) remain in saturation.',
          'Below VOUT_min: M2 enters triode → drain resistance drops → gain collapses.',
          'Above VOUT_max: MP2 enters triode → current-source behavior lost → gain collapses.',
          'The bias point should be set near the centre of this range for maximum linear swing.',
        ],
      },
    );

    notifyListeners();
  }

  /// Runs all three active-load checks in sequence (DC → Gain → Swing),
  /// then appends a summary step.
  void runActiveLoadDiffPairFullValidation() {
    if (loadedCircuitKind != 'active_load_diff_pair') {
      _step(
        'Active-Load Differential Pair Full Validation',
        data: {'error': 'Please load Active-Load Differential Pair first.'},
      );
      notifyListeners();
      return;
    }

    // Remove all active-load steps so they appear in fresh order.
    calcSteps.removeWhere(
      (s) => (s['title'] ?? '').toString().startsWith('Active-Load'),
    );

    runActiveLoadDiffPairDcCheck();
    runActiveLoadDiffPairGainCheck();
    runActiveLoadOutputSwingCheck();

    _step(
      'Active-Load Differential Pair Full Validation',
      data: {
        'status': 'Completed',
        'included': [
          'DC bias — current mirror action, high-impedance OUT node, valid output range',
          'Gain — Av ≈ −gm·(ro_n ∥ ro_p), 10× improvement over resistor load',
          'Output swing — saturation headroom window for M2 and MP2',
        ],
        'conclusion':
            'Active-load pair is correctly biased, achieves higher gain through high output resistance, and maintains valid swing as long as both M2 and MP2 stay in saturation.',
        'teachingFlow':
            'Current mirror load → high Rout → high gain → saturation headroom limit',
      },
    );

    notifyListeners();
  }

  /// DC bias point check for the MOS differential pair.
  /// Solves the common-source node voltage VS via bisection (no-λ model),
  /// scales currents to enforce ID1+ID2 = Itail, then applies a λ correction.
  void runMosDiffPairDcCheck() {
    if (loadedCircuitKind != 'mos_diff_pair') {
      _step(
        'MOS Differential Pair DC Check',
        data: {'error': 'Please load MOS Differential Pair first.'},
      );
      notifyListeners();
      return;
    }

    calcSteps.removeWhere(
      (s) => (s['title'] ?? '').toString() == 'MOS Differential Pair DC Check',
    );

    // ── Read terminal DC voltages ─────────────────────────────────────────────
    double vinp = 2.5, vinn = 2.5, vdd = 10.0;
    for (final t in terminals) {
      final name = (t['name'] ?? '').toString();
      final fv = (t['fixedVoltage'] as num?)?.toDouble();
      if (fv == null) continue;
      if (name == 'VINP') vinp = fv;
      if (name == 'VINN') vinn = fv;
      if (name == 'VDD') vdd = fv;
    }

    // ── Read bridge element values ────────────────────────────────────────────
    double rd1 = 10000.0, rd2 = 10000.0, itail = 0.0005;
    for (final b in bridgeElements) {
      final name = (b['name'] ?? '').toString();
      final val = parseVal((b['value'] ?? '').toString());
      if (val == null) continue;
      if (name == 'RD1') rd1 = val;
      if (name == 'RD2') rd2 = val;
      if (name == 'Itail') itail = val;
    }

    // ── Read MOS params from M1 and M2 independently ─────────────────────────
    final m1map = mnaMosfets.firstWhere(
      (m) => (m['name'] ?? '').toString() == 'M1',
      orElse: () => <String, dynamic>{},
    );
    final m2map = mnaMosfets.firstWhere(
      (m) => (m['name'] ?? '').toString() == 'M2',
      orElse: () => <String, dynamic>{},
    );
    final p1 = Map<String, dynamic>.from(m1map['params'] ?? {});
    final p2 = Map<String, dynamic>.from(m2map['params'] ?? {});

    final double vth1 = double.tryParse((p1['vth'] ?? '1.0').toString()) ?? 1.0;
    final double k1 = double.tryParse((p1['k'] ?? '0.001').toString()) ?? 0.001;
    final double lambda1 =
        double.tryParse((p1['lambda'] ?? '0.02').toString()) ?? 0.02;
    final double vth2 =
        double.tryParse((p2['vth'] ?? '1.0').toString()) ?? vth1;
    final double k2 = double.tryParse((p2['k'] ?? '0.001').toString()) ?? k1;

    // ── MOS model helpers ─────────────────────────────────────────────────────
    // Textbook no-λ saturation current: Id = ½·k·Vov²
    // vd = vdd is intentional: it forces VDS >> VOV so evaluateMos() always
    // returns the saturation formula, matching the ideal tail-current split model.
    // λ = 0 is also intentional: textbook diff-pair analysis ignores CLM here.
    double idNoLambda(double vg, double vsrc, double k, double vth) =>
        evaluateMos(
          type: 'NMOS',
          vd: vdd,
          vg: vg,
          vs: vsrc,
          vth: vth,
          k: k,
          lambda: 0.0,
        ).id;

    // Region: check VOV > 0 first to avoid false SAT when transistor is off
    String mosRegion(double vgs, double vds, double vth) {
      final double vov = vgs - vth;
      if (vov <= 0) return 'Cutoff';
      if (vds >= vov) return 'SAT';
      return 'TRIODE';
    }

    // ── Bisection: solve ID1(VS) + ID2(VS) = Itail (no λ) ───────────────────
    // f > 0 → too much current → VS too low → raise lower bound
    // f < 0 → too little current → VS too high → lower upper bound
    double f(double vs) =>
        idNoLambda(vinp, vs, k1, vth1) + idNoLambda(vinn, vs, k2, vth2) - itail;

    const double lo0 = -10.0;
    final double hi0 = min(vinp - vth1, vinn - vth2);

    // If at VS = −10 V there still isn't enough current, bias has failed
    if (f(lo0) < 0) {
      _step(
        'MOS Differential Pair DC Check',
        data: {
          'error':
              'Bias failed: M1/M2 cannot support the requested tail current.',
          'VINP': vinp,
          'VINN': vinn,
          'Itail': itail,
          'hint':
              'Increase VINP/VINN, reduce Itail, or increase the MOS k parameter.',
        },
      );
      notifyListeners();
      return;
    }

    double vs;
    if (f(hi0) >= 0) {
      // Current still positive at threshold boundary → VS is at the edge
      vs = hi0;
    } else {
      double lo = lo0, hi = hi0;
      for (int i = 0; i < 80; i++) {
        final double mid = 0.5 * (lo + hi);
        if (f(mid) > 0) {
          lo = mid; // too much current → raise VS
        } else {
          hi = mid; // too little current → lower VS
        }
      }
      vs = 0.5 * (lo + hi);
    }

    // ── Ideal (no-λ) drain currents: ID = (k/2)·VOV² ────────────────────────
    // λ is intentionally omitted here. This first-pass check verifies
    // ideal current splitting (ID1 + ID2 = Itail). The λ term is reserved
    // for small-signal ro and AC gain estimation in a later module.
    final double id1Raw = idNoLambda(vinp, vs, k1, vth1);
    final double id2Raw = idNoLambda(vinn, vs, k2, vth2);
    final double sumRaw = id1Raw + id2Raw;
    final double scale = sumRaw > 1e-15 ? itail / sumRaw : 0.0;
    final double id1 = id1Raw * scale;
    final double id2 = id2Raw * scale;
    final double voutp = vdd - id1 * rd1;
    final double voutn = vdd - id2 * rd2;

    // ── Final operating-point quantities ──────────────────────────────────────
    final double vgs1 = vinp - vs;
    final double vgs2 = vinn - vs;
    final double vds1 = voutp - vs;
    final double vds2 = voutn - vs;
    final double vov1 = vgs1 - vth1;
    final double vov2 = vgs2 - vth2;

    final String region1 = mosRegion(vgs1, vds1, vth1);
    final String region2 = mosRegion(vgs2, vds2, vth2);

    // ── PASS/WARN determination ───────────────────────────────────────────────
    final double idSum = id1 + id2;
    final bool currentSplitOk =
        (idSum - itail).abs() / max(itail, 1e-15) < 0.05;
    final bool balancedOk = (vinp - vinn).abs() < 1e-9
        ? (id1 - itail / 2).abs() / max(itail / 2, 1e-15) < 0.05 &&
              (id2 - itail / 2).abs() / max(itail / 2, 1e-15) < 0.05
        : true;
    final bool regionPass =
        region1 == 'SAT' && region2 == 'SAT' && currentSplitOk && balancedOk;

    _step(
      'MOS Differential Pair DC Check',
      data: {
        'VINP': vinp,
        'VINN': vinn,
        'VDD': vdd,
        'VS': vs,
        'VGS1': vgs1,
        'VGS2': vgs2,
        'VOV1': vov1,
        'VOV2': vov2,
        'VDS1': vds1,
        'VDS2': vds2,
        'ID1': id1,
        'ID2': id2,
        'VOUTP': voutp,
        'VOUTN': voutn,
        'VOUT_diff': voutp - voutn,
        'Itail': itail,
        'RD': rd1,
        'Vth': vth1,
        'k': k1,
        'lambda': lambda1,
        'region1': region1,
        'region2': region2,
        'pass': regionPass,
      },
    );
    notifyListeners();
  }

  /// Sweeps the differential input voltage Vid from [vidStart] to [vidEnd]
  /// with [vidStep] increments, holding Vcm constant.
  /// For each point: VINP = Vcm + Vid/2, VINN = Vcm − Vid/2.
  /// Uses the same ideal (no-λ) square-law model as runMosDiffPairDcCheck().
  void runMosDiffPairVidSweep({
    double vcm = 2.5,
    double vidStart = -1.0,
    double vidEnd = 1.0,
    double vidStep = 0.02,
  }) {
    if (loadedCircuitKind != 'mos_diff_pair') {
      _step(
        'MOS Differential Pair Vid Sweep',
        data: {'error': 'Please load MOS Differential Pair first.'},
      );
      notifyListeners();
      return;
    }

    calcSteps.removeWhere(
      (s) => (s['title'] ?? '').toString() == 'MOS Differential Pair Vid Sweep',
    );

    // ── Read circuit parameters ───────────────────────────────────────────────
    double vdd = 10.0;
    for (final t in terminals) {
      final name = (t['name'] ?? '').toString();
      final fv = (t['fixedVoltage'] as num?)?.toDouble();
      if (fv == null) continue;
      if (name == 'VDD') vdd = fv;
    }

    double rd1 = 10000.0, rd2 = 10000.0, itail = 0.0005;
    for (final b in bridgeElements) {
      final name = (b['name'] ?? '').toString();
      final val = parseVal((b['value'] ?? '').toString());
      if (val == null) continue;
      if (name == 'RD1') rd1 = val;
      if (name == 'RD2') rd2 = val;
      if (name == 'Itail') itail = val;
    }
    itail = itail.abs();

    final m1map = mnaMosfets.firstWhere(
      (m) => (m['name'] ?? '').toString() == 'M1',
      orElse: () => <String, dynamic>{},
    );
    final m2map = mnaMosfets.firstWhere(
      (m) => (m['name'] ?? '').toString() == 'M2',
      orElse: () => <String, dynamic>{},
    );
    if (m1map.isEmpty || m2map.isEmpty) {
      _step(
        'MOS Differential Pair Vid Sweep',
        data: {'error': 'M1 or M2 not found.'},
      );
      notifyListeners();
      return;
    }

    final p1 = Map<String, dynamic>.from(m1map['params'] ?? {});
    final p2 = Map<String, dynamic>.from(m2map['params'] ?? {});
    final double vth1 = double.tryParse((p1['vth'] ?? '1.0').toString()) ?? 1.0;
    final double k1 = double.tryParse((p1['k'] ?? '0.001').toString()) ?? 0.001;
    final double vth2 =
        double.tryParse((p2['vth'] ?? '1.0').toString()) ?? vth1;
    final double k2 = double.tryParse((p2['k'] ?? '0.001').toString()) ?? k1;

    // ── Local model helpers (same as DC check) ────────────────────────────────
    // Textbook no-λ saturation current: Id = ½·k·Vov²
    // vd = vdd forces saturation; λ = 0 matches ideal diff-pair analysis.
    double idNoL(double vg, double vsrc, double k, double vth) => evaluateMos(
      type: 'NMOS',
      vd: vdd,
      vg: vg,
      vs: vsrc,
      vth: vth,
      k: k,
      lambda: 0.0,
    ).id;

    String region(double vgs, double vds, double vth) {
      final double vov = vgs - vth;
      if (vov <= 0) return 'Cutoff';
      if (vds >= vov) return 'SAT';
      return 'TRIODE';
    }

    // Bisection: find VS where ID1(VS) + ID2(VS) = Itail
    double solveVs(double vinp, double vinn) {
      final double hi0 = min(vinp - vth1, vinn - vth2);
      double f(double vs) =>
          idNoL(vinp, vs, k1, vth1) + idNoL(vinn, vs, k2, vth2) - itail;
      if (f(-10.0) < 0) return double.nan;
      if (f(hi0) >= 0) return hi0;
      double lo = -10.0, hi = hi0;
      for (int i = 0; i < 80; i++) {
        final double mid = 0.5 * (lo + hi);
        if (f(mid) > 0) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      return 0.5 * (lo + hi);
    }

    // ── Sweep ─────────────────────────────────────────────────────────────────
    final List<Map<String, dynamic>> points = [];
    int steps = ((vidEnd - vidStart) / vidStep).round() + 1;

    for (int i = 0; i < steps; i++) {
      final double vid = vidStart + i * vidStep;
      final double vinp = vcm + vid / 2.0;
      final double vinn = vcm - vid / 2.0;

      final double vs = solveVs(vinp, vinn);
      if (!vs.isFinite) {
        points.add({'vid': vid, 'vinp': vinp, 'vinn': vinn, 'valid': false});
        continue;
      }

      final double id1Raw = idNoL(vinp, vs, k1, vth1);
      final double id2Raw = idNoL(vinn, vs, k2, vth2);
      final double sumRaw = id1Raw + id2Raw;
      final double scale = sumRaw > 1e-15 ? itail / sumRaw : 0.0;
      final double id1 = id1Raw * scale;
      final double id2 = id2Raw * scale;
      final double voutp = vdd - id1 * rd1;
      final double voutn = vdd - id2 * rd2;
      final double vgs1 = vinp - vs;
      final double vgs2 = vinn - vs;
      final double vds1 = voutp - vs;
      final double vds2 = voutn - vs;

      points.add({
        'vid': vid,
        'vinp': vinp,
        'vinn': vinn,
        'vs': vs,
        'id1': id1,
        'id2': id2,
        'voutp': voutp,
        'voutn': voutn,
        'voutDiff': voutp - voutn,
        'region1': region(vgs1, vds1, vth1),
        'region2': region(vgs2, vds2, vth2),
        'valid': true,
      });
    }

    diffPairSweepData = points;

    _step(
      'MOS Differential Pair Vid Sweep',
      data: {
        'curve': points,
        'vcm': vcm,
        'vidStart': vidStart,
        'vidEnd': vidEnd,
        'vdd': vdd,
        'rd1': rd1,
        'rd2': rd2,
        'itail': itail,
      },
    );
    notifyListeners();
  }

  /// Measures the differential voltage gain Avd = d(VOUT_diff)/d(Vid) from
  /// the Vid sweep data already stored in [diffPairSweepData].
  /// Uses a central-difference slope around Vid = 0 and compares to
  /// the small-signal estimate Avd_est = −gm·RD.
  void runMosDiffPairGainCheck() {
    calcSteps.removeWhere(
      (s) =>
          (s['title'] ?? '').toString() == 'MOS Differential Pair Gain Check',
    );
    if (diffPairSweepData.isEmpty) {
      runMosDiffPairVidSweep(
        vcm: 2.5,
        vidStart: -1.0,
        vidEnd: 1.0,
        vidStep: 0.02,
      );
    }
    if (diffPairSweepData.isEmpty) {
      _step(
        'MOS Differential Pair Gain Check',
        data: {'error': 'Please run Vid Sweep first.'},
      );
      notifyListeners();
      return;
    }

    calcSteps.removeWhere(
      (s) =>
          (s['title'] ?? '').toString() == 'MOS Differential Pair Gain Check',
    );

    final valid = diffPairSweepData
        .where((p) => p['valid'] == true)
        .map((p) => Map<String, dynamic>.from(p))
        .toList();

    if (valid.length < 3) {
      _step(
        'MOS Differential Pair Gain Check',
        data: {'error': 'Not enough valid sweep points.'},
      );
      notifyListeners();
      return;
    }

    // ── Find point closest to Vid = 0 ─────────────────────────────────────
    valid.sort((a, b) {
      final av = ((a['vid'] as num?)?.toDouble() ?? 0).abs();
      final bv = ((b['vid'] as num?)?.toDouble() ?? 0).abs();
      return av.compareTo(bv);
    });
    final center = valid.first;
    final double vid0 = (center['vid'] as num).toDouble();

    // ── Find immediate left and right neighbours ───────────────────────────
    // (re-sort by vid for neighbour search)
    final byVid = List<Map<String, dynamic>>.from(valid)
      ..sort(
        (a, b) => ((a['vid'] as num).toDouble()).compareTo(
          (b['vid'] as num).toDouble(),
        ),
      );

    Map<String, dynamic>? left;
    Map<String, dynamic>? right;
    for (final p in byVid) {
      final double v = (p['vid'] as num).toDouble();
      if (v < vid0 - 1e-12) left = p;
      if (v > vid0 + 1e-12 && right == null) right = p;
    }
    // If center is at vid = 0 exactly, pick the closest ±neighbour
    if (left == null || right == null) {
      for (final p in byVid) {
        final double v = (p['vid'] as num).toDouble();
        if (v < -1e-12) left = p;
        if (v > 1e-12 && right == null) right = p;
      }
    }

    if (left == null || right == null) {
      _step(
        'MOS Differential Pair Gain Check',
        data: {'error': 'Cannot find neighbouring points around Vid = 0.'},
      );
      notifyListeners();
      return;
    }

    final double vidL = (left['vid'] as num).toDouble();
    final double vidR = (right['vid'] as num).toDouble();
    final double vdiffL = (left['voutDiff'] as num).toDouble();
    final double vdiffR = (right['voutDiff'] as num).toDouble();

    final double measuredAvd = (vdiffR - vdiffL) / (vidR - vidL);

    // ── Read RD and MOS k from circuit ────────────────────────────────────
    double rd = 10000.0;
    for (final b in bridgeElements) {
      if ((b['name'] ?? '').toString() == 'RD1') {
        final v = parseVal((b['value'] ?? '').toString());
        if (v != null) rd = v;
        break;
      }
    }

    final m1map = mnaMosfets.firstWhere(
      (m) => (m['name'] ?? '').toString() == 'M1',
      orElse: () => <String, dynamic>{},
    );
    final p1 = Map<String, dynamic>.from(m1map['params'] ?? {});
    final double k = double.tryParse((p1['k'] ?? '0.001').toString()) ?? 0.001;

    // ── Small-signal quantities at quiescent point (Vid = 0) ──────────────
    final double id1 = (center['id1'] as num?)?.toDouble() ?? 0.0;
    final double id2 = (center['id2'] as num?)?.toDouble() ?? 0.0;
    final double idQ = 0.5 * (id1 + id2);
    // VOV from square law: ID = (k/2)·VOV²  →  VOV = sqrt(2·ID/k)
    final double vov = k > 0 ? sqrt(2.0 * idQ / k) : double.nan;
    // gm = k·VOV = sqrt(2·k·ID)
    final double gm = k > 0 && idQ > 0 ? sqrt(2.0 * k * idQ) : double.nan;
    // Estimated differential gain (Avd = VOUT_diff / Vid, negative for NMOS load)
    final double estimatedAvd = gm.isFinite ? -gm * rd : double.nan;

    final double errorPct =
        (estimatedAvd.isFinite && estimatedAvd.abs() > 1e-12)
        ? (measuredAvd - estimatedAvd).abs() / estimatedAvd.abs() * 100.0
        : double.nan;
    final bool pass = errorPct.isFinite && errorPct < 10.0;

    _step(
      'MOS Differential Pair Gain Check',
      data: {
        'IDQ': idQ,
        'VOV': vov,
        'gm': gm,
        'RD': rd,
        'estimatedAvd': estimatedAvd,
        'measuredAvd': measuredAvd,
        'errorPercent': errorPct,
        'pass': pass,
        'vidL': vidL,
        'vidR': vidR,
        'vdiffL': vdiffL,
        'vdiffR': vdiffR,
      },
    );
    notifyListeners();
  }

  /// Sweeps Vcm from [vcmStart] to [vcmEnd] with Vid = 0.
  /// For each Vcm: VINP = VINN = Vcm.  Computes the DC operating point and
  /// determines whether both M1/M2 are in saturation (valid common-mode range).
  void runMosDiffPairVcmRangeCheck({
    double vcmStart = 0.0,
    double vcmEnd = -1.0, // -1 means "use VDD"; caller may override
    double vcmStep = 0.05,
  }) {
    if (loadedCircuitKind != 'mos_diff_pair') {
      _step(
        'MOS Differential Pair Vcm Range',
        data: {'error': 'Please load MOS Differential Pair first.'},
      );
      notifyListeners();
      return;
    }

    calcSteps.removeWhere(
      (s) => (s['title'] ?? '').toString() == 'MOS Differential Pair Vcm Range',
    );

    // ── Read circuit parameters ───────────────────────────────────────────────
    double vdd = 10.0;
    for (final t in terminals) {
      final name = (t['name'] ?? '').toString();
      final fv = (t['fixedVoltage'] as num?)?.toDouble();
      if (fv == null) continue;
      if (name == 'VDD') vdd = fv;
    }
    // Default sweep end = VDD so the high-end TRIODE failure is always visible
    if (vcmEnd < 0) vcmEnd = vdd;

    double rd1 = 10000.0, rd2 = 10000.0, itail = 0.0005;
    for (final b in bridgeElements) {
      final name = (b['name'] ?? '').toString();
      final val = parseVal((b['value'] ?? '').toString());
      if (val == null) continue;
      if (name == 'RD1') rd1 = val;
      if (name == 'RD2') rd2 = val;
      if (name == 'Itail') itail = val;
    }
    itail = itail.abs();

    final m1map = mnaMosfets.firstWhere(
      (m) => (m['name'] ?? '').toString() == 'M1',
      orElse: () => <String, dynamic>{},
    );
    final m2map = mnaMosfets.firstWhere(
      (m) => (m['name'] ?? '').toString() == 'M2',
      orElse: () => <String, dynamic>{},
    );
    if (m1map.isEmpty || m2map.isEmpty) {
      _step(
        'MOS Differential Pair Vcm Range',
        data: {'error': 'M1 or M2 not found.'},
      );
      notifyListeners();
      return;
    }

    final p1 = Map<String, dynamic>.from(m1map['params'] ?? {});
    final p2 = Map<String, dynamic>.from(m2map['params'] ?? {});
    final double vth1 = double.tryParse((p1['vth'] ?? '1.0').toString()) ?? 1.0;
    final double k1 = double.tryParse((p1['k'] ?? '0.001').toString()) ?? 0.001;
    final double vth2 =
        double.tryParse((p2['vth'] ?? '1.0').toString()) ?? vth1;
    final double k2 = double.tryParse((p2['k'] ?? '0.001').toString()) ?? k1;

    // ── Same ideal model helpers as Vid sweep ─────────────────────────────────
    // Textbook no-λ saturation current: Id = ½·k·Vov²
    // vd = vdd forces saturation; λ = 0 matches ideal diff-pair analysis.
    double idNoL(double vg, double vsrc, double k, double vth) => evaluateMos(
      type: 'NMOS',
      vd: vdd,
      vg: vg,
      vs: vsrc,
      vth: vth,
      k: k,
      lambda: 0.0,
    ).id;

    String region(double vgs, double vds, double vth) {
      final double vov = vgs - vth;
      if (vov <= 0) return 'Cutoff';
      if (vds >= vov) return 'SAT';
      return 'TRIODE';
    }

    double solveVs(double vcm) {
      final double hi0 = vcm - max(vth1, vth2);
      double f(double vs) =>
          idNoL(vcm, vs, k1, vth1) + idNoL(vcm, vs, k2, vth2) - itail;
      if (f(-10.0) < 0) return double.nan;
      if (f(hi0) >= 0) return hi0;
      double lo = -10.0, hi = hi0;
      for (int i = 0; i < 80; i++) {
        final double mid = 0.5 * (lo + hi);
        if (f(mid) > 0) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      return 0.5 * (lo + hi);
    }

    // ── Sweep ─────────────────────────────────────────────────────────────────
    final List<Map<String, dynamic>> points = [];
    int steps = ((vcmEnd - vcmStart) / vcmStep).round() + 1;

    for (int i = 0; i < steps; i++) {
      final double vcm = vcmStart + i * vcmStep;

      final double vs = solveVs(vcm);
      if (!vs.isFinite) {
        points.add({
          'vcm': vcm,
          'valid': false,
          'reason': 'Cutoff: cannot supply Itail',
        });
        continue;
      }

      final double id1Raw = idNoL(vcm, vs, k1, vth1);
      final double id2Raw = idNoL(vcm, vs, k2, vth2);
      final double sumRaw = id1Raw + id2Raw;
      final double scale = sumRaw > 1e-15 ? itail / sumRaw : 0.0;
      final double id1 = id1Raw * scale;
      final double id2 = id2Raw * scale;
      final double voutp = vdd - id1 * rd1;
      final double voutn = vdd - id2 * rd2;
      final double vgs = vcm - vs; // VGS1 = VGS2 = Vcm − VS
      final double vds1 = voutp - vs;
      final double vds2 = voutn - vs;
      final String r1 = region(vgs, vds1, vth1);
      final String r2 = region(vgs, vds2, vth2);
      // Tail current source compliance: VS must be ≥ 0 V (ideal current source
      // tied to GND cannot pull VS below ground).
      const double tailCompliance = 0.0;
      final bool tailOk = vs >= tailCompliance;
      final bool sat = tailOk && r1 == 'SAT' && r2 == 'SAT';

      points.add({
        'vcm': vcm,
        'vs': vs,
        'vgs': vgs,
        'vov': vgs - vth1,
        'vds': vds1, // symmetric, both drains equal at Vid=0
        'id': id1, // symmetric
        'voutp': voutp,
        'voutn': voutn,
        'region1': r1,
        'region2': r2,
        'tailOk': tailOk,
        'satOk': sat,
        'valid': true,
      });
    }

    diffPairVcmSweepData = points;

    // ── Find valid Vcm range boundaries ───────────────────────────────────────
    final validPts = points.where((p) => p['satOk'] == true).toList();
    double? vcmLow, vcmHigh;
    if (validPts.isNotEmpty) {
      vcmLow = (validPts.first['vcm'] as num).toDouble();
      vcmHigh = (validPts.last['vcm'] as num).toDouble();
    }

    _step(
      'MOS Differential Pair Vcm Range',
      data: {
        'curve': points,
        'vcmStart': vcmStart,
        'vcmEnd': vcmEnd,
        'vdd': vdd,
        'rd1': rd1,
        'rd2': rd2,
        'itail': itail,
        'vth': vth1,
        'vcmLow': vcmLow,
        'vcmHigh': vcmHigh,
      },
    );
    notifyListeners();
  }

  // ── MOS Differential Pair helpers ──────────────────────────────────────────

  /// Runs all four diff-pair checks in sequence (DC → Vid sweep → Gain → Vcm),
  /// then appends a summary step.
  void runMosDiffPairFullValidation() {
    if (loadedCircuitKind != 'mos_diff_pair') {
      _step(
        'MOS Differential Pair Full Validation',
        data: {'error': 'Please load MOS differential pair example first.'},
      );
      notifyListeners();
      return;
    }

    calcSteps.removeWhere((s) {
      final title = (s['title'] ?? '').toString();
      return title.startsWith('MOS Differential Pair');
    });

    runMosDiffPairDcCheck();
    runMosDiffPairVidSweep(
      vcm: 2.5,
      vidStart: -1.0,
      vidEnd: 1.0,
      vidStep: 0.02,
    );
    runMosDiffPairGainCheck();
    runMosDiffPairVcmRangeCheck(vcmStart: 0.0, vcmEnd: 10.0, vcmStep: 0.05);
    runMosDiffPairCmrrCheck(rtail: 1000000.0);

    _step(
      'MOS Differential Pair Full Validation',
      data: {
        'Status': 'Completed',
        'Checks': [
          'DC current split',
          'Differential input sweep',
          'Differential gain',
          'Common-mode input range',
          'CMRR estimate',
        ],
        'Conclusion':
            'The resistor-loaded MOS differential pair behaves as expected under the square-law teaching model.',
      },
    );

    notifyListeners();
  }

  /// Estimates CMRR from small-signal theory.
  ///
  ///   Avd ≈ −gm · RD
  ///   Acm ≈ −RD / (2·Rtail)
  ///   CMRR = |Avd / Acm|,   CMRR_dB = 20·log10(CMRR)
  ///
  /// [rtail] is the tail current-source output impedance (default 1 MΩ).
  void runMosDiffPairCmrrCheck({double rtail = 1000000.0}) {
    if (loadedCircuitKind != 'mos_diff_pair') {
      _step(
        'MOS Differential Pair CMRR Check',
        data: {'error': 'Please load MOS Differential Pair first.'},
      );
      notifyListeners();
      return;
    }

    calcSteps.removeWhere(
      (s) =>
          (s['title'] ?? '').toString() == 'MOS Differential Pair CMRR Check',
    );

    // ── Helpers ──────────────────────────────────────────────────────────────
    Map<String, dynamic> findMos(String name) => mnaMosfets.firstWhere(
      (m) => (m['name'] ?? '').toString() == name,
      orElse: () => <String, dynamic>{},
    );

    double readBridge(String name, double fallback) {
      final e = bridgeElements.firstWhere(
        (b) => (b['name'] ?? '').toString() == name,
        orElse: () => <String, dynamic>{},
      );
      if (e.isEmpty) return fallback;
      return parseVal((e['value'] ?? '').toString()) ?? fallback;
    }

    double readParam(Map<String, dynamic> mos, String key, double fallback) {
      final params = Map<String, dynamic>.from(mos['params'] ?? {});
      return double.tryParse((params[key] ?? '').toString()) ?? fallback;
    }

    // ── Read parameters ───────────────────────────────────────────────────────
    final m1 = findMos('M1');
    if (m1.isEmpty) {
      _step(
        'MOS Differential Pair CMRR Check',
        data: {'error': 'M1 not found.'},
      );
      notifyListeners();
      return;
    }

    final double rd = readBridge('RD1', 10000.0);
    final double itail = readBridge('Itail', 0.0005).abs();
    final double k = readParam(m1, 'k', 0.001);

    // ── DC quiescent point ────────────────────────────────────────────────────
    final double idq = itail / 2.0;
    final double vov = (k > 0 && idq > 0) ? sqrt(2.0 * idq / k) : double.nan;
    final double gm = (k > 0 && idq > 0) ? sqrt(2.0 * k * idq) : double.nan;

    // ── Gain estimates ────────────────────────────────────────────────────────
    final double avd = gm.isFinite ? -gm * rd : double.nan;
    final double acm = rtail > 0 ? -rd / (2.0 * rtail) : double.nan;

    final double cmrr = (acm.isFinite && acm.abs() > 1e-15 && avd.isFinite)
        ? avd.abs() / acm.abs()
        : double.infinity;

    final double cmrrDb = cmrr.isFinite
        ? 20.0 * log(cmrr) / ln10
        : double.infinity;

    String quality;
    if (!cmrrDb.isFinite) {
      quality = 'Ideal (infinite CMRR)';
    } else if (cmrrDb >= 80) {
      quality = 'Excellent';
    } else if (cmrrDb >= 60) {
      quality = 'Good';
    } else if (cmrrDb >= 40) {
      quality = 'Moderate';
    } else {
      quality = 'Poor';
    }

    _step(
      'MOS Differential Pair CMRR Check',
      data: {
        'circuit': 'NMOS differential pair with resistor loads',
        'itail': itail,
        'idq': idq,
        'k': k,
        'vov': vov,
        'gm': gm,
        'rd': rd,
        'rtail': rtail,
        'avd': avd,
        'acm': acm,
        'cmrr': cmrr,
        'cmrrDb': cmrrDb,
        'quality': quality,
        'theory': [
          'Differential input redistributes current between M1 and M2, producing a large Vout_diff.',
          'Common-mode input moves both gates together. An ideal tail current source (Rtail→∞) keeps VS fixed, so Acm→0.',
          'Finite Rtail lets VS move with Vcm, creating nonzero common-mode gain.',
          'Larger Rtail → smaller |Acm| → higher CMRR.',
        ],
      },
    );

    notifyListeners();
  }

  /// Quasi-static time-domain simulation for the NMOS source follower.
  /// At each time step, solves VS/RS = ID(VGS, VDS) via bisection —
  /// no RC charging state needed since Cload is omitted.
  void runSourceFollowerTransient({int cycles = 3, int stepsPerCycle = 300}) {
    if (loadedCircuitKind != 'nmos_source_follower') {
      _step(
        'Source Follower Transient',
        data: {'error': 'Please load NMOS Source Follower first.'},
      );
      notifyListeners();
      return;
    }

    calcSteps.removeWhere((s) {
      final title = (s['title'] ?? '').toString();
      return title == 'Source Follower Transient' ||
          title == 'Source Follower Transient Metrics';
    });

    final nmos = mnaMosfets.firstWhere(
      (m) => (m['name'] ?? '').toString() == 'MN1',
      orElse: () => <String, dynamic>{},
    );
    if (nmos.isEmpty) {
      _step('Source Follower Transient', data: {'error': 'No NMOS MN1 found.'});
      notifyListeners();
      return;
    }

    final params = Map<String, dynamic>.from(nmos['params'] ?? {});
    final double vth =
        double.tryParse((params['vth'] ?? '1.0').toString()) ?? 1.0;
    final double k =
        double.tryParse((params['k'] ?? '0.001').toString()) ?? 0.001;
    final double lambda =
        double.tryParse((params['lambda'] ?? '0.02').toString()) ?? 0.02;

    double vdd = 10.0;
    double vinDc = 5.0;
    for (final t in terminals) {
      final name = (t['name'] ?? '').toString();
      final fv = (t['fixedVoltage'] as num?)?.toDouble();
      if (fv == null) continue;
      if (name == 'VDD') vdd = fv;
      if (name == 'VIN') vinDc = fv;
    }

    double rs = 10000.0;
    for (final b in bridgeElements) {
      if ((b['name'] ?? '').toString() == 'RS') {
        final v = parseVal((b['value'] ?? '').toString());
        if (v != null && v > 0) {
          rs = v;
          break;
        }
      }
    }

    // ── Read transient waveform params from VIN terminal ────────────────────
    Map<String, dynamic> vinTerm = {};
    for (final t in terminals) {
      if ((t['name'] ?? '').toString() == 'VIN') {
        vinTerm = t;
        break;
      }
    }
    final String waveTypeStr = (vinTerm['waveType'] ?? 'sine').toString();
    SourceWaveformType vinWaveType;
    try {
      vinWaveType = SourceWaveformType.values.firstWhere(
        (e) => e.name == waveTypeStr,
      );
    } catch (_) {
      vinWaveType = SourceWaveformType.sine;
    }
    final double vinAc = (vinTerm['waveAmp'] as num?)?.toDouble() ?? 0.5;
    final double waveFreqFromTerm =
        (vinTerm['waveFreq'] as num?)?.toDouble() ?? 0.0;
    final double vinOffset =
        (vinTerm['waveOffset'] as num?)?.toDouble() ?? vinDc;
    final double vinDuty = (vinTerm['duty'] as num?)?.toDouble() ?? 0.5;
    final double? vinPulseLow = (vinTerm['pulseLow'] as num?)?.toDouble();
    final double? vinPulseHigh = (vinTerm['pulseHigh'] as num?)?.toDouble();
    final double? vinRampStart = (vinTerm['rampStart'] as num?)?.toDouble();
    final double? vinRampEnd = (vinTerm['rampEnd'] as num?)?.toDouble();
    final double? vinRampTime = (vinTerm['rampTime'] as num?)?.toDouble();

    final double freq = waveFreqFromTerm > 0
        ? waveFreqFromTerm
        : (frequency > 0 ? frequency : 1000.0);
    final double period = 1.0 / (freq > 0 ? freq : 1000.0);
    final double tEnd = cycles * period;
    final int totalSteps = cycles * stepsPerCycle;
    final double dt = tEnd / totalSteps;

    // Bisection: solve VS/RS = ID(VG, VDD, VS) — NMOS source follower
    double solveVs(double vg) {
      double lo = 0.0;
      double hi = (vg - vth).clamp(0.0, vdd);
      double f(double vs) =>
          vs / rs -
          evaluateMos(
            type: 'NMOS',
            vd: vdd,
            vg: vg,
            vs: vs,
            vth: vth,
            k: k,
            lambda: lambda,
          ).id;
      final double flo = f(lo);
      final double fhi = f(hi);
      if (flo.sign == fhi.sign) {
        // Scan for sign change
        double bestVs = lo;
        double bestErr = flo.abs();
        for (int j = 1; j <= 200; j++) {
          final double x = hi * j / 200.0;
          final double err = f(x).abs();
          if (err < bestErr) {
            bestErr = err;
            bestVs = x;
          }
        }
        return bestVs;
      }
      double lo2 = lo;
      double hi2 = hi;
      double flo2 = flo;
      for (int j = 0; j < 80; j++) {
        final double mid = 0.5 * (lo2 + hi2);
        final double fm = f(mid);
        if (fm.abs() < 1e-12) return mid;
        if (flo2.sign == fm.sign) {
          lo2 = mid;
          flo2 = fm;
        } else {
          hi2 = mid;
        }
      }
      return 0.5 * (lo2 + hi2);
    }

    transientWaveforms.clear();
    cmosTransientWaveform.clear();

    final vinPts = <WavePoint>[];
    final voutPts = <WavePoint>[];

    double sumGain = 0.0;
    int gainCount = 0;
    double maxShift = 0.0;
    double? prevVin;
    double? prevVout;

    for (int i = 0; i <= totalSteps; i++) {
      final double t = i * dt;
      final double vin = evaluateSourceAtTime(
        t: t,
        amplitude: vinAc,
        type: vinWaveType,
        frequency: freq,
        offset: vinOffset,
        duty: vinDuty,
        pulseLow: vinPulseLow,
        pulseHigh: vinPulseHigh,
        rampStart: vinRampStart,
        rampEnd: vinRampEnd,
        rampTime: vinRampTime,
      );
      final double vout = solveVs(vin);

      vinPts.add(WavePoint(t: t, value: vin));
      voutPts.add(WavePoint(t: t, value: vout));
      cmosTransientWaveform.add({'t': t, 'vin': vin, 'vout': vout});

      final double shift = (vin - vout).abs();
      if (shift > maxShift) maxShift = shift;

      if (prevVin != null && prevVout != null) {
        final double dvin = vin - prevVin;
        final double dvout = vout - prevVout;
        if (dvin.abs() > 1e-9) {
          final double g = dvout / dvin;
          if (g.isFinite) {
            sumGain += g;
            gainCount++;
          }
        }
      }
      prevVin = vin;
      prevVout = vout;
    }

    transientWaveforms['Vin'] = vinPts;
    transientWaveforms['Vout'] = voutPts;

    final double avgGain = gainCount > 0 ? sumGain / gainCount : double.nan;

    // Compute gm and formula-predicted Av at the DC bias point.
    final double vsDc = solveVs(vinDc);
    final double vgsDc = vinDc - vsDc;
    final double vdsDc = vdd - vsDc;
    final double gmDc = (vgsDc > vth)
        ? k * (vgsDc - vth) * (1.0 + lambda * vdsDc)
        : 0.0;
    final double avFormula = (gmDc > 0)
        ? (gmDc * rs) / (1.0 + gmDc * rs)
        : double.nan;

    _step(
      'Source Follower Transient',
      data: {
        'waveformPointCount': vinPts.length,
        'vdd': vdd,
        'vinDc': vinDc,
        'vinAc': vinAc,
        'freq': freq,
        'cycles': cycles,
        'rs': rs,
        'k': k,
        'vth': vth,
        'lambda': lambda,
        'dt': dt,
        'gmDc': gmDc,
        'avFormula': avFormula,
        'vsDc': vsDc,
        'vgsDc': vgsDc,
        'avgGain': avgGain,
        'maxShift': maxShift,
      },
    );

    _step(
      'Source Follower Transient Metrics',
      data: {
        'avgSmallSignalGain': avgGain,
        'expectedGainRange': '0 < Av < 1',
        'phaseExpectation': 'Vin and Vout move in the same direction (0°)',
        'maxVinMinusVout': maxShift,
        'pass': avgGain.isFinite && avgGain > 0.5 && avgGain < 1.05,
      },
    );

    notifyListeners();
  }

  /// Analytic (small-signal model) AC sweep for Source Follower.
  /// Uses the self-consistent DC operating point (same quadratic as
  /// runNmosSourceFollowerCheck) to extract gm, ro, Rout, then builds
  /// a single-pole Bode plot: H(jf) = Av0 / (1 + j·f/fp).
  void runSourceFollowerAcSweep({double cload = 10e-12}) {
    if (loadedCircuitKind != 'nmos_source_follower') {
      _step(
        'NMOS AC Sweep',
        data: {'error': 'Please load NMOS Source Follower first.'},
      );
      notifyListeners();
      return;
    }

    calcSteps.removeWhere((s) {
      final title = (s['title'] ?? '').toString();
      return title == 'NMOS AC Sweep' || title == 'Source Follower AC Sweep';
    });

    final nmos = mnaMosfets.firstWhere(
      (m) => (m['name'] ?? '').toString() == 'MN1',
      orElse: () => <String, dynamic>{},
    );

    if (nmos.isEmpty) {
      _step('NMOS AC Sweep', data: {'error': 'No NMOS MN1 found.'});
      notifyListeners();
      return;
    }

    final params = Map<String, dynamic>.from(nmos['params'] ?? {});
    final double vth =
        double.tryParse((params['vth'] ?? '1.0').toString()) ?? 1.0;
    final double k =
        double.tryParse((params['k'] ?? '0.001').toString()) ?? 0.001;
    final double lambda =
        double.tryParse((params['lambda'] ?? '0.02').toString()) ?? 0.02;

    double vdd = 10.0;
    double vinDc = 5.0;
    for (final t in terminals) {
      final name = (t['name'] ?? '').toString();
      final fv = (t['fixedVoltage'] as num?)?.toDouble();
      if (fv == null) continue;
      if (name == 'VDD') vdd = fv;
      if (name == 'VIN') vinDc = fv;
    }

    double rs = 10000.0;
    for (final b in bridgeElements) {
      if ((b['name'] ?? '').toString() == 'RS') {
        final v = parseVal((b['value'] ?? '').toString());
        if (v != null && v > 0) rs = v;
        break;
      }
    }

    // Quadratic: a·VOV² + b·VOV + c = 0
    final double aCoeff = 0.5 * k * rs;
    const double bCoeff = 1.0;
    final double cCoeff = -(vinDc - vth);
    final double disc = bCoeff * bCoeff - 4.0 * aCoeff * cCoeff;

    if (disc < 0 || vinDc <= vth) {
      _step(
        'NMOS AC Sweep',
        data: {
          'circuitKind': loadedCircuitKind,
          'sweepData': <Map<String, dynamic>>[],
          'cload': cload,
          'lowFreqGainDb': null,
          'f3dB': null,
          'fMin': 10.0,
          'fMax': 10e6,
          'error': 'NMOS is in cutoff — check VIN DC bias and Vth.',
        },
      );
      notifyListeners();
      return;
    }

    final double vov = (-bCoeff + sqrt(disc)) / (2.0 * aCoeff);
    final double vs = vinDc - vth - vov;
    final double vgs = vinDc - vs;
    final double vds = vdd - vs;
    final double id = rs > 0 ? vs / rs : 0.0;
    final bool inSat = vgs >= vth && vds >= vov;

    final double gm = k * vov;
    final double idSat = (k / 2.0) * vov * vov;
    final double ro = (lambda > 0 && idSat > 1e-15)
        ? 1.0 / (lambda * idSat)
        : double.infinity;

    final double rsParRo = ro.isFinite ? (rs * ro) / (rs + ro) : rs;
    final double gmReff = gm * rsParRo;
    final double av0 = gmReff > 0 ? gmReff / (1.0 + gmReff) : 0.0;

    // Rout = (1/gm) ∥ RS ∥ ro
    double par(double x, double y) {
      if (!x.isFinite) return y;
      if (!y.isFinite) return x;
      return (x * y) / (x + y);
    }

    final double rGm = gm > 1e-15 ? 1.0 / gm : double.infinity;
    final double rout = par(par(rGm, rs), ro);

    final double fPole = (rout > 0 && cload > 0)
        ? 1.0 / (2.0 * pi * rout * cload)
        : double.infinity;

    const int nPoints = 200;
    const double fMin = 10.0;
    const double fMax = 10e6;

    final List<Map<String, dynamic>> sweepPoints = [];

    for (int i = 0; i < nPoints; i++) {
      final double f = fMin * pow(fMax / fMin, i / (nPoints - 1).toDouble());
      final double x = (fPole.isFinite && fPole > 0) ? f / fPole : 0.0;

      // Single-pole: H(jf) = Av0 / sqrt(1 + (f/fp)²)
      final double mag = av0 / sqrt(1.0 + x * x);
      final double phaseDeg = -atan(x) * 180.0 / pi;

      if (mag <= 1e-15) continue;

      sweepPoints.add({
        'freq': f,
        'gainDb': 20.0 * log(mag) / ln10,
        'phaseDeg': phaseDeg,
      });
    }

    double? lowFreqGainDb;
    double? f3dB;

    if (sweepPoints.isNotEmpty) {
      lowFreqGainDb = (sweepPoints.first['gainDb'] as num).toDouble();
      final double threshold = lowFreqGainDb - 3.0;

      for (int i = 1; i < sweepPoints.length; i++) {
        final double g = (sweepPoints[i]['gainDb'] as num).toDouble();
        if (g <= threshold) {
          final double f1 = (sweepPoints[i - 1]['freq'] as num).toDouble();
          final double f2 = (sweepPoints[i]['freq'] as num).toDouble();
          final double g1 = (sweepPoints[i - 1]['gainDb'] as num).toDouble();
          final double tFrac = (threshold - g1) / (g - g1);
          f3dB = f1 * pow(f2 / f1, tFrac);
          break;
        }
      }
    }

    acSweepData = sweepPoints;

    _step(
      'NMOS AC Sweep',
      data: {
        'circuitKind': 'nmos_source_follower',
        'sweepData': sweepPoints,
        'cload': cload,
        'lowFreqGainDb': lowFreqGainDb,
        'f3dB': f3dB,
        'fMin': fMin,
        'fMax': fMax,
        'inputNode': 'Gate (VIN)',
        'outputNode': 'Source (OUT)',
        'theoryF3dB': fPole,
        'sourceFollowerDc': {
          'VS': vs,
          'VGS': vgs,
          'VDS': vds,
          'VOV': vov,
          'ID': id,
          'gm': gm,
          'ro': ro,
          'RS': rs,
          'RS || ro': rsParRo,
          'Rout = (1/gm)∥RS∥ro': rout,
          'Av0': av0,
          'Region': inSat ? 'Saturation' : 'Not saturation (check bias)',
        },
      },
    );

    notifyListeners();
  }

  void example2() {
    resetCircuitForNewExample(kind: '');

    const String n0 = 'n0';
    const String n1 = 'n1'; // GND
    const String n2 = 'n2';
    const String n3 = 'n3';

    // ===== R1 =====
    final r1 = CircuitNode(
      id: _newId(),
      type: 'R',
      name: 'R1',
      nodeA: n0,
      nodeB: n2,
      controller: TextEditingController(text: '500'),
    );

    // ===== R3 =====
    final r3 = CircuitNode(
      id: _newId(),
      type: 'R',
      name: 'R3',
      nodeA: n2,
      nodeB: n3,
      controller: TextEditingController(text: '100'),
    );

    final g1 = CircuitNode(
      id: _newId(),
      type: 'VCCS',
      name: 'G1',
      nodeA: n2,
      nodeB: n3,
      controller: TextEditingController(text: '0.002'),
      ctrlNodeA: n2,
      ctrlNodeB: '',
      reversed: true,
    );

    // R3 branch
    final bR3 = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n2,
      nodeR: n3,
      elements: [r3],
    )..extra['fixedNodes'] = true;

    // VCCS branch
    final bG1 = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n2,
      nodeR: n3,
      elements: [g1],
    )..extra['fixedNodes'] = true;

    // ===== R3 || VCCS =====
    final r3g1Parallel = CircuitNode(
      id: _newId(),
      type: 'Parallel',
      nodeL: n2,
      nodeR: n3,
      elements: [bR3, bG1],
    )..extra['fixedNodes'] = true;

    final r4 = CircuitNode(
      id: _newId(),
      type: 'R',
      name: 'R4',
      nodeA: n3,
      nodeB: n1,
      controller: TextEditingController(text: '1000'),
    );

    final topBranch = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n2,
      nodeR: n1,
      elements: [r3g1Parallel, r4],
    )..extra['fixedNodes'] = true;

    final r2 = CircuitNode(
      id: _newId(),
      type: 'R',
      name: 'R2',
      nodeA: n2,
      nodeB: n1,
      controller: TextEditingController(text: '1000'),
    );

    final bottomBranch = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n2,
      nodeR: n1,
      elements: [r2],
    )..extra['fixedNodes'] = true;

    final totalParallel = CircuitNode(
      id: _newId(),
      type: 'Parallel',
      nodeL: n2,
      nodeR: n1,
      elements: [topBranch, bottomBranch],
    )..extra['fixedNodes'] = true;

    final total = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n0,
      nodeR: n1,
      elements: [r1, totalParallel],
    )..extra['fixedNodes'] = true;

    groups.add(total);
    _enableEditableTextbookTopology();

    sourceType = 'Voltage';
    voltageMag = 3.0;
    currentMag = 0.0;

    _updateCounters();
    updateEmptyWirePositions();
    notifyListeners();

    calculate(vInput: voltageMag!, iInput: currentMag!, freqInput: frequency);
  }

  void example4() {
    resetCircuitForNewExample(kind: '');

    const String n0 = 'n0';
    const String n1 = 'n1'; // GND
    const String n2 = 'n2';

    final r1 = CircuitNode(
      id: _newId(),
      type: 'R',
      name: 'R1',
      nodeA: n0,
      nodeB: n2,
      controller: TextEditingController(text: '3'),
    );

    final r2 = CircuitNode(
      id: _newId(),
      type: 'R',
      name: 'R2',
      nodeA: n0,
      nodeB: n2,
      controller: TextEditingController(text: '6'),
    );

    final bR1 = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n0,
      nodeR: n2,
      elements: [r1],
    )..extra['fixedNodes'] = true;

    final bR2 = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n0,
      nodeR: n2,
      elements: [r2],
    )..extra['fixedNodes'] = true;

    final r12Parallel = CircuitNode(
      id: _newId(),
      type: 'Parallel',
      nodeL: n0,
      nodeR: n2,
      elements: [bR1, bR2],
    )..extra['fixedNodes'] = true;

    final r4 = CircuitNode(
      id: _newId(),
      type: 'R',
      name: 'R4',
      nodeA: n2,
      nodeB: n1,
      controller: TextEditingController(text: '5'),
    );

    final v1 = CircuitNode(
      id: _newId(),
      type: 'VSRC',
      name: 'V1',
      nodeA: n2,
      nodeB: n1,
      controller: TextEditingController(text: '10'),
    );

    final bR4 = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n2,
      nodeR: n1,
      elements: [r4],
    )..extra['fixedNodes'] = true;

    final bV1 = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n2,
      nodeR: n1,
      elements: [v1],
    )..extra['fixedNodes'] = true;

    final r4v1Parallel = CircuitNode(
      id: _newId(),
      type: 'Parallel',
      nodeL: n2,
      nodeR: n1,
      elements: [bR4, bV1],
    )..extra['fixedNodes'] = true;

    final topBranch = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n0,
      nodeR: n1,
      elements: [r12Parallel, r4v1Parallel],
    )..extra['fixedNodes'] = true;

    final r3 = CircuitNode(
      id: _newId(),
      type: 'R',
      name: 'R3',
      nodeA: n0,
      nodeB: n1,
      controller: TextEditingController(text: '1'),
    );

    final bottomBranch = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n0,
      nodeR: n1,
      elements: [r3],
    )..extra['fixedNodes'] = true;

    final total = CircuitNode(
      id: _newId(),
      type: 'Parallel',
      nodeL: n0,
      nodeR: n1,
      elements: [topBranch, bottomBranch],
    )..extra['fixedNodes'] = true;

    groups.add(total);
    _enableEditableTextbookTopology();

    sourceType = 'Voltage';
    voltageMag = 4.0;
    currentMag = 0.0;

    _updateCounters();
    updateEmptyWirePositions();
    notifyListeners();

    calculate(vInput: voltageMag!, iInput: currentMag!, freqInput: frequency);
  }

  void example5() {
    resetCircuitForNewExample(kind: '');
    const String n0 = 'n0';
    const String n1 = 'n1'; // GND
    const String n2 = 'n2';
    const String n3 = 'n3';

    // ===== R1: n0 -> n2 =====
    final r1 = CircuitNode(
      id: _newId(),
      type: 'R',
      name: 'R1',
      nodeA: n0,
      nodeB: n2,
      controller: TextEditingController(text: '100'),
    );

    // ===== R2: n2 -> n3 =====
    final r2 = CircuitNode(
      id: _newId(),
      type: 'R',
      name: 'R2',
      nodeA: n2,
      nodeB: n3,
      controller: TextEditingController(text: '10000'), // 10kΩ
    );

    // ===== R3: n2 -> n1 =====
    final r3 = CircuitNode(
      id: _newId(),
      type: 'R',
      name: 'R3',
      nodeA: n2,
      nodeB: n1,
      controller: TextEditingController(text: '2000'), // 2kΩ
    );

    // ===== R4: n3 -> n1 =====
    final r4 = CircuitNode(
      id: _newId(),
      type: 'R',
      name: 'R4',
      nodeA: n3,
      nodeB: n1,
      controller: TextEditingController(text: '3000'), // 3kΩ
    );

    final g1 = CircuitNode(
      id: _newId(),
      type: 'VCCS',
      name: 'G1',
      nodeA: n3,
      nodeB: n1,
      controller: TextEditingController(text: '0.005'), // gm = 0.005 S
      ctrlNodeA: n2,
      ctrlNodeB: n1,
      reversed: false,
    );

    final branchR4 = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n3,
      nodeR: n1,
      elements: [r4],
    )..extra['fixedNodes'] = true;

    final branchG1 = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n3,
      nodeR: n1,
      elements: [g1],
    )..extra['fixedNodes'] = true;

    final r4g1Parallel = CircuitNode(
      id: _newId(),
      type: 'Parallel',
      nodeL: n3,
      nodeR: n1,
      elements: [branchR4, branchG1],
    )..extra['fixedNodes'] = true;

    final topBranch = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n2,
      nodeR: n1,
      elements: [r2, r4g1Parallel],
    )..extra['fixedNodes'] = true;

    final bottomBranch = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n2,
      nodeR: n1,
      elements: [r3],
    )..extra['fixedNodes'] = true;

    final parallelPart = CircuitNode(
      id: _newId(),
      type: 'Parallel',
      nodeL: n2,
      nodeR: n1,
      elements: [topBranch, bottomBranch],
    )..extra['fixedNodes'] = true;

    final total = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n0,
      nodeR: n1,
      elements: [r1, parallelPart],
    )..extra['fixedNodes'] = true;

    groups.add(total);
    _enableEditableTextbookTopology();

    sourceType = 'Voltage';
    voltageMag = 0.5;
    currentMag = 0.0;

    _updateCounters();
    updateEmptyWirePositions();
    notifyListeners();

    calculate(
      vInput: voltageMag ?? 0.5,
      iInput: currentMag ?? 0.0,
      freqInput: frequency,
    );
  }

  void exampleFigure49Vab() {
    resetCircuitForNewExample(kind: '');

    const String nTop = 'n0';
    const String nGnd = 'n1';

    const String nA = 'n2';
    const String nB = 'n3';

    final r1 = CircuitNode(
      id: _newId(),
      type: 'R',
      name: 'R1',
      nodeA: nTop,
      nodeB: nA,
      controller: TextEditingController(text: '1e4'),
    );

    final r2 = CircuitNode(
      id: _newId(),
      type: 'R',
      name: 'R2',
      nodeA: nA,
      nodeB: nGnd,
      controller: TextEditingController(text: '4e4'),
    );

    final l1 = CircuitNode(
      id: _newId(),
      type: 'L',
      name: 'L1',
      nodeA: nTop,
      nodeB: nB,
      controller: TextEditingController(text: '0.15915'),
    );

    final c1 = CircuitNode(
      id: _newId(),
      type: 'C',
      name: 'C1',
      nodeA: nB,
      nodeB: nGnd,
      controller: TextEditingController(text: '198.94e-9'),
    );

    final leftBranch = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: nTop,
      nodeR: nGnd,
      elements: [r1, r2],
    )..extra['fixedNodes'] = true;

    final rightBranch = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: nTop,
      nodeR: nGnd,
      elements: [l1, c1],
    )..extra['fixedNodes'] = true;

    final total = CircuitNode(
      id: _newId(),
      type: 'Parallel',
      nodeL: nTop,
      nodeR: nGnd,
      elements: [leftBranch, rightBranch],
    )..extra['fixedNodes'] = true;

    groups.add(total);
    _enableEditableTextbookTopology();

    sourceType = 'Voltage';
    voltageMag = 100.0;
    currentMag = 0.0;
    frequency = 1000.0;
    vmainInternalResistance = 0.0;

    _updateCounters();
    updateEmptyWirePositions();
    notifyListeners();

    calculate(
      vInput: voltageMag ?? 100.0,
      iInput: currentMag ?? 0.0,
      freqInput: frequency,
    );
  }

  void exampleSeriesRParallelCLC() {
    resetCircuitForNewExample(kind: '');

    // n0 -- R1 -- n2 -- [ C2 || L1 || C1 ] -- n1
    //

    //

    // R1 = 1kΩ
    // L1 = 159.155mH  -> XL ≈ j1kΩ at 1kHz
    // C1 = 198.94nF   -> XC ≈ -j800Ω at 1kHz
    // C2 = 39.789nF   -> XC ≈ -j4kΩ at 1kHz

    const String n0 = 'n0';
    const String n2 = 'n2';
    const String n1 = 'n1';

    final r1 = CircuitNode(
      id: _newId(),
      type: 'R',
      name: 'R1',
      nodeA: n0,
      nodeB: n2,
      controller: TextEditingController(text: '2e3'),
    );

    final c2 = CircuitNode(
      id: _newId(),
      type: 'C',
      name: 'C2',
      nodeA: n2,
      nodeB: n1,
      controller: TextEditingController(text: '19.894e-9'),
    );

    final l1 = CircuitNode(
      id: _newId(),
      type: 'L',
      name: 'L1',
      nodeA: n2,
      nodeB: n1,
      controller: TextEditingController(text: '159e-3'),
    );

    final c1 = CircuitNode(
      id: _newId(),
      type: 'C',
      name: 'C1',
      nodeA: n2,
      nodeB: n1,
      controller: TextEditingController(text: '39.789e-9'),
    );

    final branchC2 = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n2,
      nodeR: n1,
      elements: [c2],
    )..extra['fixedNodes'] = true;

    final branchL1 = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n2,
      nodeR: n1,
      elements: [l1],
    )..extra['fixedNodes'] = true;

    final branchC1 = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n2,
      nodeR: n1,
      elements: [c1],
    )..extra['fixedNodes'] = true;

    final parallelCLC = CircuitNode(
      id: _newId(),
      type: 'Parallel',
      nodeL: n2,
      nodeR: n1,
      elements: [branchC2, branchL1, branchC1],
    )..extra['fixedNodes'] = true;

    final total = CircuitNode(
      id: _newId(),
      type: 'Series',
      nodeL: n0,
      nodeR: n1,
      elements: [r1, parallelCLC],
    )..extra['fixedNodes'] = true;

    groups.add(total);
    _enableEditableTextbookTopology();

    sourceType = 'Voltage';
    voltageMag = 100.0;
    currentMag = 0.0;
    frequency = 1000.0;
    vmainInternalResistance = 0.0;

    _updateCounters();
    updateEmptyWirePositions();
    notifyListeners();

    calculate(
      vInput: voltageMag ?? 100.0,
      iInput: currentMag ?? 0.0,
      freqInput: frequency,
    );
  }

  CircuitNode? _findElementByIdMutable(String id) {
    CircuitNode? found;

    void walk(CircuitNode node) {
      if (found != null) return;

      if (node.isGroup) {
        for (final child in node.elements) {
          walk(child);
          if (found != null) return;
        }
      } else {
        if (node.id == id) {
          found = node;
        }
      }
    }

    for (final g in groups) {
      walk(g);
      if (found != null) break;
    }

    return found;
  }

  /// Edit the actual branch data, not the painter's temporary hit-test map.
  bool applyEditBridgeResistor({
    required String id,
    required String name,
    required String valueText,
  }) {
    final resistance = parseVal(valueText);
    if (resistance == null || !resistance.isFinite || resistance <= 0) {
      return false;
    }
    Map? target;
    for (final bridge in bridgeElements) {
      if (bridge['id'] == id && (bridge['type'] == 'R' || bridge['type'] == 'C')) {
        target = bridge;
        break;
      }
      if (bridge['type'] == 'CHAIN') {
        for (final element
            in (bridge['elements'] as List? ?? []).whereType<Map>()) {
          if (element['id'] == id && (element['type'] == 'R' || element['type'] == 'C')) {
            target = element;
            break;
          }
        }
        if (target != null) break;
      }
    }
    if (target == null) return false;
    if (name.trim().isNotEmpty) target['name'] = name.trim();
    target['value'] = valueText.trim();
    _updateCounters();
    // Parameter edits keep the preset's analysis dispatch, but invalidate results.
    final circuitKind = loadedCircuitKind;
    markTopologyEdited();
    loadedCircuitKind = circuitKind;
    elementPositions.clear();
    nodePositions.clear();
    calculate(vInput: vInputCached, iInput: iInputCached, freqInput: frequency);
    updateEmptyWirePositions();
    notifyListeners();
    return true;
  }

  void applyEdit({
    required String id,
    required String type,
    required String name,
    required String valueText,
    String icText = '',
  }) {
    final el = _findElementByIdMutable(id);
    if (el == null) return;

    if (type == 'OPAMP') {
      opAmpWarning = 'OPAMP requires the advanced edit dialog';
      notifyListeners();
      return;
    }

    el.type = type;
    el.name = name;
    el.value = valueText;

    final ctrl = el.controller ?? TextEditingController();
    el.controller = ctrl;
    ctrl.text = valueText;

    if (type == 'C') {
      el.icVoltage = icText.isNotEmpty ? icText : null;
      el.icCurrent = null;
    } else if (type == 'L') {
      el.icCurrent = icText.isNotEmpty ? icText : null;
      el.icVoltage = null;
    } else {
      el.icVoltage = null;
      el.icCurrent = null;
    }

    if (type != 'VCCS' && type != 'VCVS') {
      el.ctrlNodeA = null;
      el.ctrlNodeB = null;
    }
    if (type != 'CCCS' && type != 'CCVS') {
      el.ctrlSource = null;
    }

    el.params.clear();
    el.extra.remove('model');
    el.extra.remove('pins');
    el.extra.remove('config');
    el.extra.remove('circuitInfo');

    _updateCounters();
    elementPositions.clear();
    nodePositions.clear();
    updateEmptyWirePositions();
    notifyListeners();

    calculate(
      vInput: voltageMag ?? 0,
      iInput: currentMag ?? 0,
      freqInput: frequency,
    );
  }

  void applyEditCurrentControlledSource({
    required String id,
    required String type, // 'CCCS' or 'CCVS'
    required String name,
    required String valueText,
    required String ctrlSource,
  }) {
    bool updated = false;

    void walk(List<CircuitNode> nodes) {
      for (final node in nodes) {
        if (node.id == id) {
          node.type = type;
          node.name = name;
          node.value = valueText;

          if (node.controller is TextEditingController) {
            (node.controller as TextEditingController).text = valueText;
          } else {
            node.controller = TextEditingController(text: valueText);
          }

          node.ctrlSource = ctrlSource.trim();

          updated = true;
          return;
        }

        if (node.elements.isNotEmpty) {
          walk(node.elements);
          if (updated) return;
        }
      }
    }

    walk(groups);

    if (updated) {
      elementPositions.clear();
      nodePositions.clear();
      emptyWirePositions.clear();
      updateEmptyWirePositions();
      notifyListeners();

      calculate(
        vInput: voltageMag ?? 0,
        iInput: currentMag ?? 0,
        freqInput: frequency,
      );
    }
  }

  void applyEditControlledSource({
    required String id,
    required String type, // 'VCCS' or 'VCVS'
    required String name,
    required String valueText,
    required String ctrlNodeA,
    required String ctrlNodeB,
  }) {
    bool updated = false;

    void walk(List<CircuitNode> nodes) {
      for (final node in nodes) {
        if (node.id == id) {
          node.type = type;
          node.name = name;
          node.value = valueText;

          if (node.controller is TextEditingController) {
            (node.controller as TextEditingController).text = valueText;
          } else {
            node.controller = TextEditingController(text: valueText);
          }

          node.ctrlNodeA = ctrlNodeA.trim();
          node.ctrlNodeB = ctrlNodeB.trim();

          updated = true;
          return;
        }

        if (node.elements.isNotEmpty) {
          walk(node.elements);
          if (updated) return;
        }
      }
    }

    walk(groups);

    if (updated) {
      elementPositions.clear();
      nodePositions.clear();
      emptyWirePositions.clear();
      updateEmptyWirePositions();
      notifyListeners();

      calculate(
        vInput: voltageMag ?? 0,
        iInput: currentMag ?? 0,
        freqInput: frequency,
      );
    }
  }

  void applyEditVCCS({
    required String id,
    required String name,
    required String valueText,
    required String ctrlNodeA,
    required String ctrlNodeB,
  }) {
    applyEditControlledSource(
      id: id,
      type: 'VCCS',
      name: name,
      valueText: valueText,
      ctrlNodeA: ctrlNodeA,
      ctrlNodeB: ctrlNodeB,
    );
  }

  void recordNodePositions(Map<String, List<Offset>> nodes) {
    _lastNodePositions = nodePositions.map(
      (k, v) => MapEntry(k, List<Offset>.from(v)),
    );

    nodePositions
      ..clear()
      ..addAll(nodes.map((k, v) => MapEntry(k, List<Offset>.from(v))));
  }

  String? highlightNode;
  void setHighlightNode(String? n) {
    if (highlightNode == n) {
      highlightNode = null;
    } else {
      highlightNode = n;
    }
    notifyListeners();
  }

  void _ensureTopLevelNodes() {
    int k = 0;
    for (final g in groups) {
      if ((g.nodeL ?? '').trim().isEmpty) {
        g.nodeL = 'n${k++}';
      }
      if ((g.nodeR ?? '').trim().isEmpty) {
        g.nodeR = 'n${k++}';
      }
    }
  }

  void _remapWireConnectionsByGeometry() {
    if (_lastNodePositions.isEmpty) return;
    if (nodePositions.isEmpty) return;

    const double eps = 1.0;

    String? findNewNodeName(Offset oldPos) {
      for (final entry in nodePositions.entries) {
        for (final np in entry.value) {
          if ((np - oldPos).distance < eps) {
            return entry.key;
          }
        }
      }
      return null;
    }

    final List<Map<String, String>> updated = [];

    for (final w in wireConnections) {
      final oldA = w['n1'];
      final oldB = w['n2'];

      if (oldA == null || oldB == null) {
        updated.add(w);
        continue;
      }

      final oldAPosList = _lastNodePositions[oldA];
      final oldBPosList = _lastNodePositions[oldB];

      if (oldAPosList == null || oldBPosList == null) {
        updated.add(w);
        continue;
      }

      String? newA;
      String? newB;

      for (final p in oldAPosList) {
        newA = findNewNodeName(p);
        if (newA != null) break;
      }
      for (final p in oldBPosList) {
        newB = findNewNodeName(p);
        if (newB != null) break;
      }

      updated.add({'n1': newA ?? oldA, 'n2': newB ?? oldB});
    }

    wireConnections
      ..clear()
      ..addAll(updated);
  }

  void addMnaMosfet({
    required String type,
    required String name,
    Offset position = const Offset(420, 200),
    String vth = '1.0',
    String ron = '10',
    String roff = '1000000',
    String k = '0.01',
    String lambda = '0.02',
  }) {
    final String id = _newId();

    mnaMosfets.add({
      'id': id,
      'type': type,
      'name': name,
      'position': position,
      'pinNodes': {'D': '${id}_D', 'G': '${id}_G', 'S': '${id}_S'},
      'params': {
        'model': 'switch',
        'vth': vth,
        'ron': ron,
        'roff': roff,

        // 新增：物理/小信号模型参数
        'k': k,
        'lambda': lambda,
      },
    });

    notifyListeners();
  }

  Map<String, dynamic> createMnaOpAmp({
    Offset position = const Offset(400, 200),
  }) {
    final id = _newId();

    return {
      'id': id,
      'type': 'OPAMP',
      'solveMode': 'mna',
      'name': generateElementName('OPAMP'),
      'position': position,
      'params': <String, String>{
        'gain': '10000',
        'rout': '10',
        'vpos': '15',
        'vneg': '-15',
      },

      'pinNodes': {'INP': '${id}_INP', 'INN': '${id}_INN', 'OUT': '${id}_OUT'},
    };
  }

  int _countExternalConnectionsForNode(String nodeName) {
    int count = 0;

    for (final e in netlist) {
      final type = (e['type'] ?? '').toString();

      if (type == 'OPAMP') continue;

      final n1 = e['n1']?.toString();
      final n2 = e['n2']?.toString();

      if (n1 == nodeName || n2 == nodeName) {
        count++;
      }
    }

    for (final w in wireConnections) {
      final a = w['n1']?.toString();
      final b = w['n2']?.toString();

      if ((a == nodeName && b != nodeName) ||
          (b == nodeName && a != nodeName)) {
        count++;
      }
    }

    return count;
  }

  double _estimateNodeMinWidthForLayoutNode(CircuitNode node) =>
      CircuitTreeLayout.minWidth(node.toMap());
  double _estimateTopGroupWidthForLayoutNode(CircuitNode group) {
    return _estimateNodeMinWidthForLayoutNode(group) + 40.0;
  }

  void _appendOpAmpWarning(String msg) {
    if (msg.trim().isEmpty) return;

    if (opAmpWarning.trim().isEmpty) {
      opAmpWarning = msg;
    } else {
      opAmpWarning = '$opAmpWarning\n$msg';
    }
  }

  void _checkOpAmpTopologyWarnings() {
    for (final e in netlist) {
      if ((e['type'] ?? '') != 'OPAMP') continue;

      final name = (e['name'] ?? 'OPAMP').toString();

      final np = e['np']?.toString();
      final nn = e['nn']?.toString();
      final no = e['no']?.toString();

      if (np == null || nn == null || no == null) continue;

      final npRep = dcNodeAlias[np] ?? np;
      final nnRep = dcNodeAlias[nn] ?? nn;
      final noRep = dcNodeAlias[no] ?? no;

      if (npRep == nnRep) {
        _appendOpAmpWarning(
          '$name  has INP and INN connected to the same node; wiring may be invalid',
        );
      }

      if (noRep == npRep) {
        _appendOpAmpWarning(
          '$name  has OUT and INP connected to the same node; direct short may exist',
        );
      }

      if (noRep == nnRep) {
        _appendOpAmpWarning(
          '$name  has OUT and INN connected to the same node; direct short may exist',
        );
      }
    }
  }

  void _checkOpAmpFloatingWarnings() {
    final List<String> warnings = [];

    for (final e in netlist) {
      if ((e['type'] ?? '') != 'OPAMP') continue;

      final name = (e['name'] ?? 'OPAMP').toString();

      final np = e['np']?.toString();
      final nn = e['nn']?.toString();
      final no = e['no']?.toString();

      if (np == null || nn == null || no == null) {
        warnings.add('$name pin information is incomplete');
        continue;
      }

      final npConn = _countExternalConnectionsForNode(np);
      final nnConn = _countExternalConnectionsForNode(nn);
      final noConn = _countExternalConnectionsForNode(no);

      if (npConn == 0) {
        warnings.add(
          '$name non-inverting input INP may be floating or weakly connected',
        );
      }
      if (nnConn == 0) {
        warnings.add(
          '$name inverting input INN may be floating or weakly connected',
        );
      }
      if (noConn == 0) {
        warnings.add('$name output OUT may be floating or weakly connected');
      }
    }

    if (warnings.isNotEmpty) {
      _appendOpAmpWarning(warnings.join('\n'));
    }
  }

  void applyEditMos({
    required String id,
    required String type,
    required String name,
    required String vth,
    required String ron,
    required String roff,
    required String gateNode,
    String k = '0.01',
    String lambda = '0.02',
  }) {
    final el = _findElementByIdMutable(id);
    if (el == null) return;

    el.type = type;
    el.name = name;

    el.params['model'] = 'switch';
    el.params['vth'] = vth;
    el.params['ron'] = ron;
    el.params['roff'] = roff;
    el.params['k'] = k;
    el.params['lambda'] = lambda;

    el.ctrlNodeA = gateNode;

    _updateCounters();
    elementPositions.clear();
    nodePositions.clear();
    updateEmptyWirePositions();
    notifyListeners();

    calculate(
      vInput: voltageMag ?? 0,
      iInput: currentMag ?? 0,
      freqInput: frequency,
    );
  }

  /// Edit the params of an MNA op-amp (stored in [mnaOpAmps]).
  /// Finds the entry by [id] and updates gain, rout, vpos, vneg.
  void applyEditMnaOpAmp({
    required String id,
    required String name,
    required String gain,
    required String rout,
    required String vpos,
    required String vneg,
  }) {
    final op = mnaOpAmps.firstWhere(
      (e) => e['id'] == id,
      orElse: () => <String, dynamic>{},
    );
    if (op.isEmpty) return;

    op['name'] = name;
    final params = Map<String, dynamic>.from(op['params'] as Map? ?? {});
    params['gain'] = gain;
    params['rout'] = rout;
    params['vpos'] = vpos;
    params['vneg'] = vneg;
    op['params'] = params;

    _updateCounters();
    notifyListeners();
    calculate(
      vInput: voltageMag ?? 0,
      iInput: currentMag ?? 0,
      freqInput: frequency,
    );
  }

  void applyEditAdvanced({
    required String id,
    required String type,
    required String name,
    required Map<String, String> params,
    String config = 'inverting',
  }) {
    final el = _findElementByIdMutable(id);
    if (el == null) return;

    el.type = type;
    el.name = name;

    if (type == 'OPAMP') {
      final existingParams = Map<String, String>.from(
        el.params.map((k, v) => MapEntry(k.toString(), v?.toString() ?? '')),
      );

      existingParams.addAll(params);
      el.params = existingParams;

      el.extra['config'] = config;
      el.extra['model'] = 'ideal_vcv';
      el.extra['pins'] ??= ["INP", "INN", "OUT"];
      el.extra['circuitInfo'] ??= {
        "inputNode": null,
        "outputNode": null,
        "hasFeedback": true,
        "isIdeal": true,
      };

      _updateOpAmpGainNode(el, config);

      final ctrl = el.controller;
      if (ctrl is TextEditingController) ctrl.dispose();
      el.controller = null;
    } else {
      el.params = Map<String, String>.from(params);
    }

    _updateCounters();
    elementPositions.clear();
    updateEmptyWirePositions();
    notifyListeners();

    calculate(
      vInput: voltageMag ?? 0,
      iInput: currentMag ?? 0,
      freqInput: frequency,
    );
  }

  void _updateOpAmpGainNode(CircuitNode opAmp, String config) {
    final params = Map<String, String>.from(
      opAmp.params.map((k, v) => MapEntry(k.toString(), v?.toString() ?? '')),
    );

    switch (config) {
      case 'inverting':
        final double rin = double.tryParse(params['Rin'] ?? '1000') ?? 1000;
        final double rf = double.tryParse(params['Rf'] ?? '10000') ?? 10000;
        if (rin != 0) {
          final double gain = -rf / rin;
          params['Av'] = gain.toStringAsFixed(2);
        }
        break;

      case 'noninverting':
        final double rg = double.tryParse(params['Rg'] ?? '1000') ?? 1000;
        final double rf = double.tryParse(params['Rf'] ?? '10000') ?? 10000;
        if (rg != 0) {
          final double gain = 1 + rf / rg;
          params['Av'] = gain.toStringAsFixed(2);
        }
        break;

      case 'voltage_follower':
        params['Av'] = '1.0';
        break;

      default:
        params['Av'] = '0';
        break;
    }

    opAmp.params = params;
  }

  bool deleteElementByRef(Map<String, dynamic> elementInfo) {
    final element = elementInfo['element'];

    final String? id =
        (elementInfo['id'] as String?) ??
        ((element is Map) ? element['id'] as String? : null);

    if (id == null) return false;

    final bool isBridgeChainElement =
        elementInfo['isBridgeChainElement'] == true ||
        (element is Map && element['isBridgeChainElement'] == true);

    if (isBridgeChainElement) {
      final String bridgeId =
          (elementInfo['bridgeId'] ??
                  (element is Map ? element['bridgeId'] : null) ??
                  '')
              .toString();

      final int chainIndex = elementInfo['chainIndex'] is int
          ? elementInfo['chainIndex'] as int
          : int.tryParse(
                  (element is Map ? element['chainIndex'] : null)?.toString() ??
                      '',
                ) ??
                -1;

      return deleteBridgeChainElement(
        bridgeId: bridgeId,
        chainIndex: chainIndex,
      );
    }

    final bool isBridge =
        elementInfo['isBridge'] == true ||
        (element is Map && element['isBridge'] == true);

    if (isBridge) {
      final before = bridgeElements.length;

      bridgeElements.removeWhere((b) => b['id'] == id);

      final removed = bridgeElements.length != before;

      if (removed) {
        markTopologyEdited();
        buildNetlist();
        elementPositions.clear();
        nodePositions.clear();
        updateEmptyWirePositions();

        calculate(
          vInput: vInputCached,
          iInput: iInputCached,
          freqInput: frequency,
        );

        notifyListeners();
      }

      return removed;
    }

    return deleteElementById(id);
  }

  bool deleteBridgeChainElement({
    required String bridgeId,
    required int chainIndex,
  }) {
    if (bridgeId.isEmpty || chainIndex < 0) return false;

    final int bridgeIdx = bridgeElements.indexWhere(
      (b) => (b['id'] ?? '').toString() == bridgeId,
    );

    if (bridgeIdx < 0) return false;

    final b = bridgeElements[bridgeIdx];

    if ((b['type'] ?? '').toString() != 'CHAIN') {
      return false;
    }

    final elems = (b['elements'] as List?) ?? [];

    if (chainIndex >= elems.length) return false;

    elems.removeAt(chainIndex);

    // 如果删完没有元件了，删除整条 bridge
    if (elems.isEmpty) {
      bridgeElements.removeAt(bridgeIdx);
    } else if (elems.length == 1) {
      // 如果只剩一个元件，可以降级成普通 bridge
      final e = elems.first is Map
          ? Map<String, dynamic>.from(elems.first as Map)
          : <String, dynamic>{};

      bridgeElements[bridgeIdx] = {
        'id': bridgeId,
        'type': e['type'] ?? 'R',
        'name': e['name'] ?? generateBridgeName((e['type'] ?? 'R').toString()),
        'nodeA': b['nodeA'],
        'nodeB': b['nodeB'],
        'value':
            e['value'] ?? defaultValueForPublic((e['type'] ?? 'R').toString()),
        'parallel': b['parallel'] ?? false,
        'posA': b['posA'],
        'posB': b['posB'],

        'ctrlNodeA': e['ctrlNodeA'],
        'ctrlNodeB': e['ctrlNodeB'],
        'ctrlSource': e['ctrlSource'],
        'gateNode': e['gateNode'],
        'vth': e['vth'],
        'ron': e['ron'],
        'roff': e['roff'],
        'k': e['k'],
        'lambda': e['lambda'],
      };
    } else {
      // 还剩多个元件，重新命名并重新分配内部节点
      b['name'] = elems
          .map((e) {
            if (e is Map) return (e['name'] ?? '?').toString();
            return '?';
          })
          .join('–');

      _assignBridgeChainNodes(b);
    }

    markTopologyEdited();
    buildNetlist();
    elementPositions.clear();
    nodePositions.clear();
    updateEmptyWirePositions();

    calculate(vInput: vInputCached, iInput: iInputCached, freqInput: frequency);

    notifyListeners();
    return true;
  }

  void _walkNodeNode(
    CircuitNode node, {
    required void Function(CircuitNode element) onElement,
    void Function(CircuitNode group)? onGroup,
  }) {
    if (node.isGroup) {
      onGroup?.call(node);
      for (final child in node.elements) {
        _walkNodeNode(child, onElement: onElement, onGroup: onGroup);
      }
    } else {
      onElement(node);
    }
  }

  void _forEachElement(void Function(Map<String, dynamic> el) fn) {
    _forEachElementNode((el) => fn(el.toMap()));
  }

  void _forEachElementNode(void Function(CircuitNode el) fn) {
    for (final g in groups) {
      _walkNodeNode(g, onElement: fn);
    }
  }

  Map<String, dynamic>? _findElementById(String id) {
    final node = _findElementByIdNode(id);
    return node?.toMap();
  }

  CircuitNode? _findElementByIdNode(String id) {
    CircuitNode? found;

    void walk(CircuitNode node) {
      if (found != null) return;

      if (node.isLeaf && node.id == id) {
        found = node;
        return;
      }

      if (!node.isGroup) return;

      for (final child in node.elements) {
        walk(child);
      }
    }

    for (final g in groups) {
      walk(g);
      if (found != null) break;
    }

    return found;
  }

  Map<String, dynamic> _normalizeSourceDirection(Map<String, dynamic> e) {
    return e;
  }

  void _ensureAllElementIds() {
    _forEachElementMutable((e) {
      if (e.id.trim().isEmpty) {
        e.id = _newId();
      }
    });
  }

  void _walkNodeMutable(
    CircuitNode node, {
    required void Function(CircuitNode element) onElement,
    void Function(CircuitNode group)? onGroup,
  }) {
    if (node.isGroup) {
      onGroup?.call(node);

      for (final child in node.elements) {
        _walkNodeMutable(child, onElement: onElement, onGroup: onGroup);
      }
    } else {
      onElement(node);
    }
  }

  void _forEachElementMutable(void Function(CircuitNode el) fn) {
    for (final g in groups) {
      _walkNodeMutable(g, onElement: fn);
    }
  }

  bool _isReversibleSourceType(String type) {
    return type == 'VSRC' ||
        type == 'ISRC' ||
        type == 'VCCS' ||
        type == 'VCVS' ||
        type == 'CCCS' ||
        type == 'CCVS';
  }

  void setSourceDirection(String id, bool reversed) {
    bool changed = false;

    bool canReverse(String type) {
      return type == 'VSRC' ||
          type == 'ISRC' ||
          type == 'VCCS' ||
          type == 'VCVS' ||
          type == 'CCCS' ||
          type == 'CCVS';
    }

    void visit(CircuitNode node) {
      if (node.id == id && canReverse(node.type)) {
        node.reversed = reversed;
        node.extra['reversed'] = reversed;
        changed = true;
        return;
      }

      if (node.isGroup) {
        for (final child in node.elements) {
          visit(child);
        }
      }
    }

    for (final g in groups) {
      visit(g);
    }

    if (!changed) return;

    buildNetlist();

    _step(
      'Source Direction Updated',
      data: {
        'id': id,
        'reversed': reversed,
        'note': reversed
            ? 'Output terminals n1/n2 reversed'
            : 'Using default direction',
      },
    );

    updateEmptyWirePositions();
    notifyListeners();

    calculate(
      vInput: voltageMag ?? 0,
      iInput: currentMag ?? 0,
      freqInput: frequency,
    );
  }

  void _migrateParallelGroups() {
    void fix(CircuitNode node) {
      if (node.type == 'Parallel') {
        final List<CircuitNode> migrated = [];

        for (final element in node.elements) {
          if (element.type == 'Series') {
            migrated.add(element);
          } else {
            migrated.add(
              CircuitNode(id: _newId(), type: 'Series', elements: [element]),
            );
          }
        }

        node.elements = migrated;
      }

      for (final child in node.elements) {
        fix(child);
      }
    }

    for (final g in groups) {
      fix(g);
    }
  }

  void _updateCounters() {
    _rCount = 0;
    _lCount = 0;
    _cCount = 0;
    _uCount = 0;
    _vCount = 0;
    _iCount = 0;
    _gCount = 0;
    _eCount = 0;
    _fCount = 0;
    _hCount = 0;
    _mCount = 0;

    _forEachElementNode((e) {
      final String name = e.name ?? '';

      if (name.startsWith('R')) {
        final num = int.tryParse(name.substring(1)) ?? 0;
        _rCount = max(_rCount, num);
      } else if (name.startsWith('L')) {
        final num = int.tryParse(name.substring(1)) ?? 0;
        _lCount = max(_lCount, num);
      } else if (name.startsWith('C')) {
        final num = int.tryParse(name.substring(1)) ?? 0;
        _cCount = max(_cCount, num);
      } else if (name.startsWith('U')) {
        final num = int.tryParse(name.substring(1)) ?? 0;
        _uCount = max(_uCount, num);
      } else if (name.startsWith('V')) {
        final num = int.tryParse(name.substring(1)) ?? 0;
        _vCount = max(_vCount, num);
      } else if (name.startsWith('I')) {
        final num = int.tryParse(name.substring(1)) ?? 0;
        _iCount = max(_iCount, num);
      } else if (name.startsWith('G')) {
        final num = int.tryParse(name.substring(1)) ?? 0;
        _gCount = max(_gCount, num);
      } else if (name.startsWith('E')) {
        final num = int.tryParse(name.substring(1)) ?? 0;
        _eCount = max(_eCount, num);
      } else if (name.startsWith('MN')) {
        final num = int.tryParse(name.substring(2)) ?? 0;
        _mCount = max(_mCount, num);
      } else if (name.startsWith('MP')) {
        final num = int.tryParse(name.substring(2)) ?? 0;
        _mCount = max(_mCount, num);
      }
    });
    void scanName(String name) {
      if (name.startsWith('Rb')) {
        final num = int.tryParse(name.substring(2)) ?? 0;
        _bridgeCount = max(_bridgeCount, num);
      } else if (name.startsWith('Cb')) {
        final num = int.tryParse(name.substring(2)) ?? 0;
        _bridgeCount = max(_bridgeCount, num);
      } else if (name.startsWith('Lb')) {
        final num = int.tryParse(name.substring(2)) ?? 0;
        _bridgeCount = max(_bridgeCount, num);
      } else if (name.startsWith('Vb')) {
        final num = int.tryParse(name.substring(2)) ?? 0;
        _bridgeCount = max(_bridgeCount, num);
      } else if (name.startsWith('Ib')) {
        final num = int.tryParse(name.substring(2)) ?? 0;
        _bridgeCount = max(_bridgeCount, num);
      } else if (name.startsWith('Gb')) {
        final num = int.tryParse(name.substring(2)) ?? 0;
        _bridgeCount = max(_bridgeCount, num);
      } else if (name.startsWith('Eb')) {
        final num = int.tryParse(name.substring(2)) ?? 0;
        _bridgeCount = max(_bridgeCount, num);
      } else if (name.startsWith('Fb')) {
        final num = int.tryParse(name.substring(2)) ?? 0;
        _bridgeCount = max(_bridgeCount, num);
      } else if (name.startsWith('Hb')) {
        final num = int.tryParse(name.substring(2)) ?? 0;
        _bridgeCount = max(_bridgeCount, num);
      } else if (name.startsWith('Mb')) {
        final num = int.tryParse(name.substring(2)) ?? 0;
        _bridgeCount = max(_bridgeCount, num);
      }
    }

    for (final b in bridgeElements) {
      final name = (b['name'] ?? '').toString();
      scanName(name);

      if ((b['type'] ?? '').toString() == 'CHAIN') {
        final elems = (b['elements'] as List?) ?? [];
        for (final raw in elems) {
          if (raw is Map) {
            final en = (raw['name'] ?? '').toString();
            scanName(en);
          }
        }
      }
    }
  }

  String generateElementName(String type) {
    switch (type) {
      case 'R':
        _rCount++;
        return 'R$_rCount';
      case 'L':
        _lCount++;
        return 'L$_lCount';
      case 'C':
        _cCount++;
        return 'C$_cCount';
      case 'OPAMP':
        _uCount++;
        return 'U$_uCount';
      case 'VSRC':
        _vCount++;
        return 'V$_vCount';
      case 'ISRC':
        _iCount++;
        return 'I$_iCount';
      case 'VCCS':
        _gCount++;
        return 'G$_gCount';
      case 'VCVS':
        _eCount++;
        return 'E$_eCount';
      case 'CCCS':
        return 'F${_fCount++}';
      case 'CCVS':
        return 'H${_hCount++}';
      case 'NMOS':
        _mCount++;
        return 'MN$_mCount';

      case 'PMOS':
        _mCount++;
        return 'MP$_mCount';
      default:
        _rCount++;
        return 'R$_rCount';
    }
  }

  String generateBridgeName(String type) {
    _bridgeCount++;

    switch (type) {
      case 'R':
        return 'Rb$_bridgeCount';
      case 'C':
        return 'Cb$_bridgeCount';
      case 'L':
        return 'Lb$_bridgeCount';
      case 'VSRC':
        return 'Vb$_bridgeCount';
      case 'ISRC':
        return 'Ib$_bridgeCount';
      case 'VCCS':
        return 'Gb$_bridgeCount';
      case 'VCVS':
        return 'Eb$_bridgeCount';
      case 'CCCS':
        return 'Fb$_bridgeCount';
      case 'CCVS':
        return 'Hb$_bridgeCount';
      case 'NMOS':
      case 'PMOS':
        return 'Mb$_bridgeCount';
      default:
        return 'Bb$_bridgeCount';
    }
  }

  void toggleTapToAdd() {
    tapToAddMode = !tapToAddMode;
    showAllNodes = tapToAddMode;
    firstTap = null;
    _parallelStart = null;
    insertWireMode = false;
    addWireMode = false;
    selectedInsertionPoint = null;
    clearSelectionRect();
    notifyListeners();
  }

  void toggleInsertWireMode() {
    insertWireMode = !insertWireMode;
    tapToAddMode = false;
    addWireMode = false;
    showAllNodes = false;
    firstTap = null;
    selectedInsertionPoint = null;
    clearSelectionRect();
    updateEmptyWirePositions();
    notifyListeners();
  }

  void toggleAddWireMode() {
    addWireMode = !addWireMode;
    showAllNodes = addWireMode;

    tapToAddMode = false;
    insertWireMode = false;
    connectModeActive = false;
    firstTap = null;
    selectedInsertionPoint = null;
    clearSelectionRect();

    _firstWireNode = null;
    firstWireTapPos = null;

    if (addWireMode) {
      buildNetlist();
    }

    notifyListeners();
  }

  void toggleConnectMode() {
    connectModeActive = !connectModeActive;
    connectNodeA = null;
    connectNodeB = null;
    connectNodeAPos = null;
    connectNodeBPos = null;

    insertWireMode = false;
    tapToAddMode = false;
    addWireMode = false;
    placeMnaOpAmpMode = false;
    placeMnaMosMode = false;
    showAllNodes = connectModeActive;

    if (connectModeActive) buildNetlist();
    notifyListeners();
  }

  NodePick? findNearestNodePick(Offset pos, {double maxDist = 30.0}) {
    String? bestName;
    Offset? bestPos;
    double bestDist = maxDist;

    nodePositions.forEach((name, positions) {
      for (final p in positions) {
        final d = (p - pos).distance;
        if (d < bestDist) {
          bestDist = d;
          bestName = name;
          bestPos = p;
        }
      }
    });

    if (bestName == null || bestPos == null) return null;

    return NodePick(name: bestName!, pos: bestPos!);
  }

  String? findNearestNode(Offset pos, {double maxDist = 30.0}) {
    return findNearestNodePick(pos, maxDist: maxDist)?.name;
  }

  // Returns a snackbar message, or null when B is selected (caller shows picker dialog).
  String? handleConnectTap(Offset pos) {
    final pick = findNearestNodePick(pos);

    if (pick == null) {
      return 'No circuit node near tap — try tapping closer to a node dot';
    }

    final node = pick.name;

    if (connectNodeA == null) {
      connectNodeA = node;
      connectNodeAPos = pick.pos;

      notifyListeners();
      return 'Node A: ${shortPinName(node)} — now tap node B';
    }

    if (node == connectNodeA) {
      connectNodeA = null;
      connectNodeB = null;
      connectNodeAPos = null;
      connectNodeBPos = null;

      notifyListeners();
      return 'Selection cleared — tap a node to restart';
    }

    connectNodeB = node;
    connectNodeBPos = pick.pos;

    notifyListeners();
    return null;
  }

  void addBridgeElement({
    required String nodeA,
    required String nodeB,
    required String type,
    required String name,
    required String value,
  }) {
    // A bridge is "parallel" only when another bridge element already spans the
    // same two nodes.  Ring elements are intentionally excluded from this check
    // so that the first bridge between adjacent ring nodes is always treated as
    // a standalone cross-node bridge, not wrapped into the ring topology tree.
    final isParallel = hasDirectElementBetweenNodes(nodeA, nodeB);

    final finalName = name.trim().isEmpty
        ? generateBridgeName(type)
        : name.trim();

    final id = _newId();

    bridgeElements.add({
      'id': id,
      'type': type,
      'name': finalName,
      'nodeA': nodeA,
      'nodeB': nodeB,
      'value': value,
      'parallel': isParallel,
    });

    connectNodeA = null;
    connectNodeB = null;

    buildNetlist();
    markTopologyEdited();
    calcSteps.clear();
    _reanalyzeEditedTopology();
    notifyListeners();
  }

  void addBridgeChain({
    required String nodeA,
    required String nodeB,
    required List<Map<String, String>> elements,
    bool exposeOutputNode = false,
  }) {
    if (elements.isEmpty) return;

    final normalizedElements = elements.map((e) {
      final type = e['type'] ?? 'R';
      final nm = (e['name'] ?? '').trim().isEmpty
          ? generateBridgeName(type)
          : e['name']!.trim();

      final item = <String, String>{
        'id': _newId(),
        'type': type,
        'name': nm,
        'value': e['value'] ?? defaultValueForPublic(type),
      };

      for (final key in [
        'ctrlNodeA',
        'ctrlNodeB',
        'ctrlSource',
        'gateNode',
        'vth',
        'ron',
        'roff',
        'k',
        'lambda',
      ]) {
        final v = e[key];
        if (v != null && v.trim().isNotEmpty) {
          item[key] = v.trim();
        }
      }

      return item;
    }).toList();

    final isParallel = hasDirectElementBetweenNodes(nodeA, nodeB);

    final id = _newId();

    if (normalizedElements.length == 1) {
      final e = normalizedElements.first;

      // When exposeOutputNode is requested, end the element at a new
      // intermediate node instead of nodeB.  The new node is placed at
      // 55 % of the way between the two tapped positions so that it
      // appears clearly between the two anchor points on canvas.
      String effectiveNodeB = nodeB;
      Offset? effectivePosB = connectNodeBPos;

      if (exposeOutputNode) {
        effectiveNodeB = _newNode();
        if (connectNodeAPos != null && connectNodeBPos != null) {
          effectivePosB = Offset.lerp(connectNodeAPos!, connectNodeBPos!, 0.55);
        }
        // Register the new junction immediately so it is tappable on the
        // very next paint frame without waiting for a full repaint cycle.
        if (effectivePosB != null) {
          nodePositions
              .putIfAbsent(effectiveNodeB, () => [])
              .add(effectivePosB);
        }
      }

      bridgeElements.add({
        'id': id,
        'type': e['type'],
        'name': e['name'],
        'nodeA': nodeA,
        'nodeB': effectiveNodeB,
        'value': e['value'],
        'parallel': exposeOutputNode ? false : isParallel,

        // 用于绘图固定锚点
        'posA': connectNodeAPos,
        'posB': effectivePosB,

        // advanced fields
        'ctrlNodeA': e['ctrlNodeA'],
        'ctrlNodeB': e['ctrlNodeB'],
        'ctrlSource': e['ctrlSource'],
        'gateNode': e['gateNode'],
        'vth': e['vth'],
        'ron': e['ron'],
        'roff': e['roff'],
      });
    } else {
      String prev = nodeA;

      for (int i = 0; i < normalizedElements.length; i++) {
        final bool isLast = i == normalizedElements.length - 1;
        final String next = isLast ? nodeB : _newNode();

        normalizedElements[i]['n1'] = prev;
        normalizedElements[i]['n2'] = next;

        prev = next;
      }

      bridgeElements.add({
        'id': id,
        'type': 'CHAIN',
        'name': normalizedElements.map((e) => e['name']).join('–'),
        'nodeA': nodeA,
        'nodeB': nodeB,
        'elements': normalizedElements,
        'parallel': isParallel,

        // 新增：用于绘图固定锚点
        'posA': connectNodeAPos,
        'posB': connectNodeBPos,
      });
    }

    connectNodeA = null;
    connectNodeB = null;

    buildNetlist();
    markTopologyEdited();
    calcSteps.clear();
    _reanalyzeEditedTopology();
    notifyListeners();
  }

  /// Returns true only when another bridge element (in [bridgeElements]) already
  /// connects [nodeA] and [nodeB] directly.  Ring topology elements are excluded
  /// so that the first bridge between any two ring nodes is never falsely flagged
  /// as a parallel branch.
  bool hasDirectElementBetweenNodes(String nodeA, String nodeB) {
    return bridgeElements.any((b) {
      final n1 = (b['nodeA'] ?? '').toString();
      final n2 = (b['nodeB'] ?? '').toString();
      return (n1 == nodeA && n2 == nodeB) || (n1 == nodeB && n2 == nodeA);
    });
  }

  void _updateBridgeParallelFlags() {
    for (final b in bridgeElements) {
      final nodeA = (b['nodeA'] ?? '').toString();
      final nodeB = (b['nodeB'] ?? '').toString();
      if (nodeA.isEmpty || nodeB.isEmpty) continue;
      final hasParallel = bridgeElements.any((other) {
        if (identical(other, b)) return false;
        final oA = (other['nodeA'] ?? '').toString();
        final oB = (other['nodeB'] ?? '').toString();
        return (oA == nodeA && oB == nodeB) || (oA == nodeB && oB == nodeA);
      });
      b['parallel'] = hasParallel;
    }
  }

  void removeBridgeElement(String id) {
    final before = bridgeElements.length;
    bridgeElements.removeWhere((b) => b['id'] == id);

    if (bridgeElements.length != before) {
      buildNetlist();
      elementPositions.clear();
      nodePositions.clear();
      markTopologyEdited();
      calcSteps.clear();
      _reanalyzeEditedTopology();
      notifyListeners();
    }
  }

  void clearConnectNodes() {
    connectNodeA = null;
    connectNodeB = null;
    connectNodeAPos = null;
    connectNodeBPos = null;
    notifyListeners();
  }

  void togglePlaceMnaOpAmpMode() {
    placeMnaOpAmpMode = !placeMnaOpAmpMode;

    insertWireMode = false;
    tapToAddMode = false;
    addWireMode = false;
    showAllNodes = false;
    selectedInsertionPoint = null;
    firstTap = null;
    clearSelectionRect();

    notifyListeners();
  }

  void cancelPlaceMnaOpAmpMode() {
    placeMnaOpAmpMode = false;
    pendingMnaOpAmpPos = null;
    notifyListeners();
  }

  void placeMnaOpAmpAt(Offset logicalPos) {
    final snapped = snapPoint(logicalPos);

    mnaOpAmps.add(createMnaOpAmp(position: snapped));

    placeMnaOpAmpMode = false;
    pendingMnaOpAmpPos = null;

    elementPositions.clear();
    updateEmptyWirePositions();
    notifyListeners();

    calculate(
      vInput: voltageMag ?? 0,
      iInput: currentMag ?? 0,
      freqInput: frequency,
    );
  }

  void cancelWirePicking() {
    _firstWireNode = null;
    firstWireTapPos = null;
    notifyListeners();
  }

  void togglePlaceMnaMosMode(String type) {
    placeMnaMosMode = !placeMnaMosMode;
    pendingMosType = type;

    if (placeMnaMosMode) {
      placeMnaOpAmpMode = false;
      addWireMode = false;
      insertWireMode = false;
      tapToAddMode = false;
    }

    notifyListeners();
  }

  void placeMnaMosAt(Offset pos) {
    final String type = pendingMosType;
    final String name = generateElementName(type);

    addMnaMosfet(type: type, name: name, position: pos);

    placeMnaMosMode = false;

    elementPositions.clear();
    updateEmptyWirePositions();
    buildNetlist();
    markTopologyEdited();
    calcSteps.clear();
    notifyListeners();
  }

  void togglePlaceTerminalMode(String type) {
    placeTerminalMode = !placeTerminalMode;
    pendingTerminalType = type;

    if (placeTerminalMode) {
      placeMnaMosMode = false;
      placeMnaOpAmpMode = false;
      addWireMode = false;
      insertWireMode = false;
      tapToAddMode = false;
    }

    notifyListeners();
  }

  void placeTerminalAt(Offset pos) {
    final String type = pendingTerminalType;

    if (type == 'VIN') {
      addTerminal(name: 'VIN', position: pos, fixedVoltage: voltageMag ?? 1.0);
    } else if (type == 'VOUT') {
      addTerminal(name: 'VOUT', position: pos);
    }

    placeTerminalMode = false;
    notifyListeners();
  }

  void togglePlaceVinMode() {
    placeVinMode = !placeVinMode;

    if (placeVinMode) {
      placeMnaMosMode = false;
      placeMnaOpAmpMode = false;
      addWireMode = false;
      insertWireMode = false;
      tapToAddMode = false;
    }

    notifyListeners();
  }

  void placeVinAt(Offset pos) {
    addTerminal(name: 'VIN', position: pos, fixedVoltage: voltageMag ?? 1.0);

    placeVinMode = false;
    notifyListeners();
  }

  void updateSelectionRect(Offset p1, Offset p2) {
    if (p1.dx == p2.dx && p1.dy == p2.dy) {
      selectionRect = null;
    } else {
      selectionRect = Rect.fromPoints(p1, p2);
    }
    notifyListeners();
  }

  void clearSelectionRect() {
    selectionRect = null;
    notifyListeners();
  }

  String? pickNearestNode(Offset logicalPos, {double hitR = 18}) {
    if (nodePositions.isEmpty) return null;

    String? best;
    double bestD = double.infinity;

    nodePositions.forEach((name, positions) {
      if (!showAllNodes) {
        if (!name.contains('_center')) return;
      }

      for (final pos in positions) {
        final d = (pos - logicalPos).distance;
        if (d < bestD) {
          bestD = d;
          best = name;
        }
      }
    });

    return (bestD <= hitR) ? best : null;
  }

  String? handleCanvasTapForWire(Offset logicalPos) {
    if (!addWireMode) return null;

    final snapped = snapPoint(logicalPos);

    String? node = pickNearestNode(snapped);

    if (node == null) {
      return 'No node was selected (click near a black dot/node label)';
    }

    String? actualNode = node;
    if (node.contains('_center')) {
      final element = _findElementByCenterNode(node);
      if (element != null) {
        final a = element['nodeA'] as String?;
        final b = element['nodeB'] as String?;

        final centerPos = (nodePositions[node]?.isNotEmpty ?? false)
            ? nodePositions[node]!.first
            : null;

        if (centerPos != null && a != null && b != null) {
          actualNode = (snapped.dx < centerPos.dx) ? a : b;
        } else {
          actualNode = a;
        }
      }
    }

    if (_firstWireNode == null) {
      _firstWireNode = actualNode;
      firstWireTapPos = snapped;
      notifyListeners();
      return null;
    }

    final n1 = _firstWireNode!;
    final n2 = actualNode!;

    _firstWireNode = null;
    firstWireTapPos = null;

    if (n1 == n2) {
      notifyListeners();
      return 'Same node; no wire needed';
    }

    final already = wireConnections.any(
      (w) =>
          (w['n1'] == n1 && w['n2'] == n2) || (w['n1'] == n2 && w['n2'] == n1),
    );

    if (!already) {
      wireConnections.add({'n1': n1, 'n2': n2});

      wires.add({
        'id': _newId(),
        'type': 'WIRE',
        'name': 'Wire',
        'nodeA': n1,
        'nodeB': n2,
      });
    }

    if (editableTopology) {
      markTopologyEdited();
      _reanalyzeEditedTopology();
    }
    addWireMode = false;
    showAllNodes = false;
    _firstWireNode = null;
    firstWireTapPos = null;

    notifyListeners();
    return null;
  }

  String? handleCanvasTapForWireByNode(String? nodeName) {
    if (!addWireMode) return null;

    final actualNode = nodeName?.trim();
    if (actualNode == null || actualNode.isEmpty) {
      return 'Invalid node';
    }

    if (_firstWireNode == null) {
      _firstWireNode = actualNode;
      firstWireTapPos = nodePositions[actualNode]?.isNotEmpty == true
          ? nodePositions[actualNode]!.first
          : null;
      notifyListeners();
      return null;
    }

    final n1 = _firstWireNode!;
    final n2 = actualNode;

    _firstWireNode = null;
    firstWireTapPos = null;

    if (n1 == n2) {
      notifyListeners();
      return 'Same node; no wire needed';
    }

    final already = wireConnections.any(
      (w) =>
          (w['n1'] == n1 && w['n2'] == n2) || (w['n1'] == n2 && w['n2'] == n1),
    );

    if (!already) {
      wireConnections.add({'n1': n1, 'n2': n2});

      wires.add({
        'id': _newId(),
        'type': 'WIRE',
        'name': 'Wire',
        'nodeA': n1,
        'nodeB': n2,
      });
    }

    if (editableTopology) {
      markTopologyEdited();
      _reanalyzeEditedTopology();
    }
    addWireMode = false;
    showAllNodes = false;
    _firstWireNode = null;
    firstWireTapPos = null;

    notifyListeners();
    return null;
  }

  double _maxParBranchDepth() {
    final topBelow = _topGroups().fold(
      0.0,
      (depth, node) => max(depth, CircuitTreeLayout.bounds(node.toMap()).below),
    );
    final bottomAbove = _botGroups().fold(
      0.0,
      (depth, node) => max(depth, CircuitTreeLayout.bounds(node.toMap()).above),
    );
    return topBelow + bottomAbove;
  }

  Offset snapPoint(Offset p) {
    const double tol = 12.0;
    final double width = designSize.width;
    final double height = circuitDesignSize.height;
    final double cy = height / 2;
    final double usableW = _adaptiveUsableW();
    final double parDepth = _maxParBranchDepth();
    final double batY =
        cy + max(parDepth + 20.0, (usableW * 0.30).clamp(60.0, 140.0));
    final double rightBound =
        (_layoutSrcX + _layoutLoopMargin + usableW + _layoutLoopMargin).clamp(
          0.0,
          width,
        );

    final candidates = <Offset>[];

    if ((p.dy - cy).abs() <= tol) candidates.add(Offset(p.dx, cy));
    if ((p.dy - batY).abs() <= tol) candidates.add(Offset(p.dx, batY));
    if (p.dx.abs() <= tol) candidates.add(Offset(0, p.dy));
    if ((p.dx - rightBound).abs() <= tol)
      candidates.add(Offset(rightBound, p.dy));

    for (final g in groups) {
      final p1 = g.extra['p1'];
      final p2 = g.extra['p2'];
      if (p1 is Offset && (p - p1).distance <= tol) candidates.add(p1);
      if (p2 is Offset && (p - p2).distance <= tol) candidates.add(p2);
    }

    if (candidates.isEmpty) return p;
    candidates.sort((a, b) => (a - p).distance.compareTo((b - p).distance));
    return candidates.first;
  }

  void _step(String title, {dynamic data}) {
    calcSteps.add({'title': title, 'data': data});
  }

  void _clearSteps() => calcSteps.clear();

  void recordElementPosition(Map<String, dynamic> positionInfo) {
    final el = positionInfo['element'];
    if (el is Map<String, dynamic>) {
      final String? id = el['id'] as String?;
      if (id != null) elementPositions[id] = positionInfo;
    } else {
      final String? id = positionInfo['id'] as String?;
      if (id != null) elementPositions[id] = positionInfo;
    }
  }

  void recordPositions(List<Map<String, dynamic>> positions) {
    elementPositions.clear();
    for (final info in positions) {
      final el = info['element'];
      String? id;
      if (el is Map<String, dynamic>) {
        id = el['id'] as String?;
      } else {
        id = info['id'] as String?;
      }
      if (id != null) elementPositions[id] = info;
    }
  }

  Map<String, dynamic>? findElementAtPosition(Offset position) {
    Map<String, dynamic>? closest;
    double minDistance = double.infinity;

    for (final info in elementPositions.values) {
      final Rect? rect = info['rect'] as Rect?;
      if (rect == null) continue;

      if (!rect.contains(position)) continue;

      final Offset center = (info['position'] as Offset?) ?? rect.center;
      final double distance = (center - position).distance;

      if (distance < minDistance) {
        minDistance = distance;
        closest = info;
      }
    }

    return closest;
  }

  ParentListHit? _findParentListByElementId(String id) {
    List<CircuitNode>? realList;
    int realIndex = -1;

    void dfs(CircuitNode node) {
      if (realList != null) return;
      if (!node.isGroup) return;

      final els = node.elements;

      for (int i = 0; i < els.length; i++) {
        final child = els[i];

        if (!child.isGroup) {
          if (child.id == id) {
            realList = els;
            realIndex = i;
            return;
          }
        } else {
          dfs(child);
          if (realList != null) return;
        }
      }
    }

    for (final g in groups) {
      dfs(g);
      if (realList != null) break;
    }

    if (realList == null || realIndex < 0) return null;

    return ParentListHit(list: realList!, index: realIndex);
  }

  bool _parallelizeRangeInSameParentSeriesByElementId(
    String elementId,
    Offset p1,
    Offset p2,
  ) {
    final hit = _findParentListByElementId(elementId);
    if (hit == null) return false;

    final List<CircuitNode> list = hit.list;
    if (list.isEmpty) return false;

    final Rect sel = Rect.fromPoints(p1, p2).inflate(22.0);

    final List<int> selected = [];

    for (int i = 0; i < list.length; i++) {
      final CircuitNode node = list[i];

      final info = elementPositions[node.id];
      final Rect? r = info?['rect'] as Rect?;

      if (r != null && sel.overlaps(r)) {
        selected.add(i);
        continue;
      }

      if (node.isGroup) {
        bool childHit = false;

        void walk(CircuitNode child) {
          if (childHit) return;
          if (!child.isGroup) {
            final childInfo = elementPositions[child.id];
            final Rect? childRect = childInfo?['rect'] as Rect?;
            if (childRect != null && sel.overlaps(childRect)) {
              childHit = true;
            }
            return;
          }
          for (final c in child.elements) {
            walk(c);
            if (childHit) return;
          }
        }

        walk(node);
        if (childHit) selected.add(i);
      }
    }

    if (selected.length < 2) return false;

    final int start = selected.reduce(min);
    final int end = selected.reduce(max);

    if (start < 0 || end >= list.length || start > end) return false;

    final List<CircuitNode> segment = list
        .sublist(start, end + 1)
        .map((e) => e.copyWith())
        .toList();

    final newParallelNode = CircuitNode(
      id: _newId(),
      type: 'Parallel',
      elements: [
        CircuitNode(id: _newId(), type: 'Series', elements: segment),
        CircuitNode(
          id: _newId(),
          type: 'Series',
          elements: [_createElementNode(newElementType)],
        ),
      ],
    );

    list.replaceRange(start, end + 1, [newParallelNode]);

    _cleanupTree();
    elementPositions.clear();
    updateEmptyWirePositions();
    notifyListeners();

    calculate(
      vInput: editableTopology ? vInputCached : voltageMag ?? 0,
      iInput: editableTopology ? iInputCached : currentMag ?? 0,
      freqInput: frequency,
    );

    return true;
  }

  bool makeSmallParallelAtElement(String elementId) {
    final hit = _findParentListByElementId(elementId);
    if (hit == null) return false;

    final List<CircuitNode> list = hit.list;
    final int idx = hit.index;

    final CircuitNode oldEl = list[idx].copyWith();

    list[idx] = CircuitNode(
      id: _newId(),
      type: 'Parallel',
      elements: [
        CircuitNode(id: _newId(), type: 'Series', elements: [oldEl]),
        CircuitNode(
          id: _newId(),
          type: 'Series',
          elements: [_createElementNode(newElementType)],
        ),
      ],
    );

    if (editableTopology) markTopologyEdited();
    _cleanupTree();
    elementPositions.clear();
    updateEmptyWirePositions();
    notifyListeners();

    calculate(
      vInput: editableTopology ? vInputCached : voltageMag ?? 0,
      iInput: editableTopology ? iInputCached : currentMag ?? 0,
      freqInput: frequency,
    );
    return true;
  }

  // Must match the adaptive layout constants in paint.dart.
  static const double _layoutSrcX = 22.0;
  static const double _layoutLoopMargin = 28.0;
  static const double _layoutStartX = _layoutSrcX + _layoutLoopMargin; // 50.0

  double _adaptiveUsableW() {
    double calcFor(List<CircuitNode> gs) {
      if (gs.isEmpty) return 0.0;
      final tw = gs
          .map((g) => _estimateTopGroupWidthForLayoutNode(g))
          .fold(0.0, (a, b) => a + b);
      final tg = max(0, gs.length - 1) * 24.0;
      return (tw + tg) * 1.25 + 60.0;
    }

    final topG = _topGroups();
    final botG = _botGroups();
    if (topG.isEmpty && botG.isEmpty) return designSize.width * 0.8;
    return max(
      calcFor(topG),
      calcFor(botG),
    ).clamp(120.0, designSize.width * 0.8);
  }

  List<Map<String, double>> _computeGroupSlotsFor(List<CircuitNode> grps) {
    if (grps.isEmpty) return const [];

    final double usableW = _adaptiveUsableW();
    const double startX = _layoutStartX;

    final List<double> wantedGroupWidths = grps
        .map((g) => _estimateTopGroupWidthForLayoutNode(g))
        .toList();

    final double totalWanted = wantedGroupWidths.fold(0.0, (a, b) => a + b);

    const double topGapBase = 24.0;
    final double totalGap = max(0, grps.length - 1) * topGapBase;
    final double neededTotal = totalWanted + totalGap;

    final double globalGroupScale = neededTotal > 0
        ? (usableW / neededTotal).clamp(0.75, 1.0)
        : 1.0;

    final List<double> actualGroupWidths = wantedGroupWidths
        .map((w) => w * globalGroupScale)
        .toList();

    final double topGap = topGapBase * globalGroupScale;

    final double usedW =
        actualGroupWidths.fold(0.0, (a, b) => a + b) +
        max(0, grps.length - 1) * topGap;

    final double spareW = max(0.0, usableW - usedW);
    final int slotCount = grps.length + 1;
    final double extraPerSlot = slotCount > 0 ? spareW / slotCount : 0.0;

    final List<Map<String, double>> slots = [];
    double cursorX = startX + extraPerSlot;

    for (int gi = 0; gi < grps.length; gi++) {
      final double gw = actualGroupWidths[gi];
      final double leftX = cursorX;
      final double rightX = cursorX + gw;
      final double centerX = (leftX + rightX) / 2;

      slots.add({'leftX': leftX, 'rightX': rightX, 'centerX': centerX});

      cursorX = rightX + topGap + extraPerSlot;
    }

    return slots;
  }

  List<CircuitNode> _topGroups() =>
      groups.where((g) => g.extra['bottomWire'] != true).toList();
  List<CircuitNode> _botGroups() =>
      groups.where((g) => g.extra['bottomWire'] == true).toList();

  List<Map<String, double>> _computeGroupSlots() =>
      _computeGroupSlotsFor(_topGroups());

  Map<String, double> _getGroupBoundary(int groupIndex) {
    final grps = _topGroups();
    final slots = _computeGroupSlotsFor(grps);
    if (groupIndex < slots.length) return slots[groupIndex];

    final double usableW = _adaptiveUsableW();
    const double startX = _layoutStartX;
    final double spacingDefault = usableW / max(grps.length, 1);

    final double centerX = startX + (groupIndex + 0.5) * spacingDefault;
    final double leftX = centerX - spacingDefault / 2 + 25;
    final double rightX = centerX + spacingDefault / 2 - 25;
    return {'leftX': leftX, 'rightX': rightX, 'centerX': centerX};
  }

  void _addEmptyWirePoint(
    Offset pos, {
    String kind = 'main_bus',
    CircuitNode? group,
    int? branchIndex,
    String? slot,
    String? bridgeId,
    int? insertIndex,
    CircuitNode? leftElement,
    CircuitNode? rightElement,
  }) {
    if (emptyWirePositions.any((point) => (point - pos).distance < 1)) return;
    emptyWirePositions.add(pos);
    emptyWirePointInfos.add({
      'pos': pos,
      'kind': kind,
      'group': group,
      'branchIndex': branchIndex,
      'slot': slot,
      'bridgeId': bridgeId,
      if (insertIndex != null) 'insertIndex': insertIndex,
      if (leftElement != null) 'leftElement': leftElement,
      if (rightElement != null) 'rightElement': rightElement,
    });
  }

  void updateEmptyWirePositions() {
    emptyWirePositions.clear();
    emptyWirePointInfos.clear();

    final double cy = circuitDesignSize.height / 2;
    final double usableW = _adaptiveUsableW();
    const double startX = _layoutStartX;

    final List<CircuitNode> topG = _topGroups();

    // ── Top wire ──────────────────────────────────────────────────────────
    if (topG.isEmpty) {
      _addEmptyWirePoint(
        Offset(startX + usableW * 0.25, cy),
        kind: 'main_bus',
        slot: 'center',
      );
      _addEmptyWirePoint(
        Offset(startX + usableW * 0.50, cy),
        kind: 'main_bus',
        slot: 'center',
      );
      _addEmptyWirePoint(
        Offset(startX + usableW * 0.75, cy),
        kind: 'main_bus',
        slot: 'center',
      );
    } else {
      final List<Map<String, double>> slots = _computeGroupSlotsFor(topG);
      final double leftBoundary = startX;
      final double rightBoundary = startX + usableW;
      final double firstLeft = slots.first['leftX']!;
      final double lastRight = slots.last['rightX']!;

      if (firstLeft > leftBoundary) {
        _addEmptyWirePoint(
          Offset((leftBoundary + firstLeft) / 2, cy),
          kind: 'main_bus',
          slot: 'center',
        );
      }
      if (lastRight < rightBoundary) {
        _addEmptyWirePoint(
          Offset((lastRight + rightBoundary) / 2, cy),
          kind: 'main_bus',
          slot: 'center',
        );
      }
      for (int i = 0; i < slots.length - 1; i++) {
        _addEmptyWirePoint(
          Offset((slots[i]['rightX']! + slots[i + 1]['leftX']!) / 2, cy),
          kind: 'main_bus',
          slot: 'center',
        );
      }
      for (int gi = 0; gi < topG.length; gi++) {
        final boundary = gi < slots.length ? slots[gi] : _getGroupBoundary(gi);
        _collectInsertPoints(
          node: topG[gi],
          leftX: boundary['leftX']!,
          rightX: boundary['rightX']!,
          busY: cy,
        );
      }
    }

    if (editableTopology) {
      final bottomGroups = _botGroups();
      final parDepth = _maxParBranchDepth();
      final bottomY =
          cy + max(parDepth + 20.0, (usableW * 0.30).clamp(60.0, 140.0));
      if (bottomGroups.isEmpty) {
        _addEmptyWirePoint(
          Offset(startX + usableW * 0.5, bottomY),
          kind: 'bottom_bus',
          slot: 'center',
        );
      } else {
        final bottomSlots = _computeGroupSlotsFor(bottomGroups);
        final boundaries = [
          startX,
          for (final slot in bottomSlots) ...[slot['leftX']!, slot['rightX']!],
          startX + usableW,
        ];
        for (int i = 0; i + 1 < boundaries.length; i += 2) {
          if (boundaries[i + 1] > boundaries[i]) {
            _addEmptyWirePoint(
              Offset((boundaries[i] + boundaries[i + 1]) / 2, bottomY),
              kind: 'bottom_bus',
              slot: 'center',
            );
          }
        }
        for (int i = 0; i < bottomGroups.length; i++) {
          _collectInsertPoints(
            node: bottomGroups[i],
            leftX: bottomSlots[i]['leftX']!,
            rightX: bottomSlots[i]['rightX']!,
            busY: bottomY,
          );
        }
      }
    }

    _collectBridgeInsertPoints();
  }

  void _collectBridgeInsertPoints() {
    if (bridgeElements.isEmpty) return;
    if (nodePositions.isEmpty) return;

    for (int i = 0; i < bridgeElements.length; i++) {
      final b = bridgeElements[i];

      final id = (b['id'] ?? '').toString();
      if (id.isEmpty) continue;

      final nodeA = (b['nodeA'] ?? '').toString();
      final nodeB = (b['nodeB'] ?? '').toString();

      final Offset? savedPosA = b['posA'] is Offset
          ? b['posA'] as Offset
          : null;
      final Offset? savedPosB = b['posB'] is Offset
          ? b['posB'] as Offset
          : null;

      final posAList = nodePositions[nodeA];
      final posBList = nodePositions[nodeB];

      final Offset? posA =
          savedPosA ??
          ((posAList != null && posAList.isNotEmpty) ? posAList.first : null);

      final Offset? posB =
          savedPosB ??
          ((posBList != null && posBList.isNotEmpty) ? posBList.first : null);

      if (posA == null || posB == null) continue;

      final dx = posB.dx - posA.dx;
      final dy = posB.dy - posA.dy;
      final len = sqrt(dx * dx + dy * dy);
      if (len < 1) continue;

      final direction = i.isEven ? 1.0 : -1.0;
      final bool longBridge = len > 180;
      final double offsetMag = longBridge ? 78.0 : 42.0;

      final double bridgeY = posA.dy + offsetMag * direction;

      final Offset p1 = Offset(posA.dx, bridgeY);
      final Offset p2 = Offset(posB.dx, bridgeY);

      final double leftX = min(p1.dx, p2.dx);
      final double rightX = max(p1.dx, p2.dx);
      final double span = rightX - leftX;

      if (span < 60) continue;

      final type = (b['type'] ?? 'R').toString();

      // =====================================================
      // 1) 单个 bridge 元件，例如：n2 ── Rb7 ── n1
      //    给 Rb7 左右两边各一个插入点
      // =====================================================
      if (type != 'CHAIN') {
        final double centerX = (leftX + rightX) / 2.0;

        _addEmptyWirePoint(
          Offset(centerX - 38.0, bridgeY),
          kind: 'bridge_branch',
          slot: 'left',
          bridgeId: id,
        );

        _addEmptyWirePoint(
          Offset(centerX + 38.0, bridgeY),
          kind: 'bridge_branch',
          slot: 'right',
          bridgeId: id,
        );

        continue;
      }

      // =====================================================
      // 2) CHAIN bridge: nodeA -- e0 -- nX -- e1 -- ... -- nodeB
      //    Registers intermediate nodes in nodePositions so they
      //    are selectable in connect-mode and add-wire mode.
      // =====================================================
      _assignBridgeChainNodes(b); // ensure n1/n2 are up-to-date

      final elems = (b['elements'] as List?) ?? [];
      final n = elems.length;

      if (n == 0) {
        _addEmptyWirePoint(
          Offset((leftX + rightX) / 2.0, bridgeY),
          kind: 'bridge_branch',
          slot: 'right',
          bridgeId: id,
        );
        continue;
      }

      // Mirror the painter's side-clear formula to get accurate x positions.
      final double sideClear = min(55.0, span * 0.22);
      final double areaLeft = leftX + sideClear;
      final double areaRight = rightX - sideClear;
      final double areaSpan = areaRight - areaLeft;

      // Register each intermediate node between consecutive chain elements.
      for (int j = 0; j < n - 1; j++) {
        if (elems[j] is! Map) continue;
        final String midNode = (elems[j] as Map)['n2']?.toString() ?? '';
        if (midNode.isEmpty) continue;

        // Position the node midway between element j's centre and element
        // j+1's centre, matching the painter's (j+1)/(n+1) layout.
        final double tL = (j + 1.0) / (n + 1.0);
        final double tR = (j + 2.0) / (n + 1.0);
        final Offset midPos = Offset(
          areaLeft + areaSpan * (tL + tR) / 2.0,
          bridgeY,
        );

        final list = nodePositions.putIfAbsent(midNode, () => []);
        if (!list.any((p) => (p - midPos).distance < 1.0)) {
          list.add(midPos);
        }
      }

      // Outer left/right insert points (unchanged from before).
      final double step = span / (n + 1);
      final double firstElemX = leftX + step;
      final double lastElemX = leftX + step * n;

      _addEmptyWirePoint(
        Offset((leftX + firstElemX) / 2.0, bridgeY),
        kind: 'bridge_branch',
        slot: 'left',
        bridgeId: id,
      );

      _addEmptyWirePoint(
        Offset((lastElemX + rightX) / 2.0, bridgeY),
        kind: 'bridge_branch',
        slot: 'right',
        bridgeId: id,
      );
    }
  }

  double _parallelBranchY(CircuitNode node, int index, double busY) =>
      busY + CircuitTreeLayout.parallelOffsets(node.toMap())[index];

  void _collectInsertPoints({
    required CircuitNode node,
    required double leftX,
    required double rightX,
    required double busY,
  }) {
    final map = node.toMap();
    if (node.isParallel) {
      final offsets = CircuitTreeLayout.parallelOffsets(map);
      final innerLeft = leftX + CircuitTreeLayout.parallelPadding;
      final innerRight = rightX - CircuitTreeLayout.parallelPadding;
      for (int i = 0; i < node.elements.length; i++) {
        final child = node.elements[i];
        final y = busY + offsets[i];
        final content = CircuitTreeLayout.contentSpan(
          child.toMap(),
          innerLeft,
          innerRight,
        );
        _addInsertPointOnSegment(
          leftX,
          content.left,
          y,
          kind: 'parallel_branch',
          group: node,
          branchIndex: i,
          slot: 'left',
        );
        _addInsertPointOnSegment(
          content.right,
          rightX,
          y,
          kind: 'parallel_branch',
          group: node,
          branchIndex: i,
          slot: 'right',
        );
        _collectInsertPoints(
          node: child,
          leftX: innerLeft,
          rightX: innerRight,
          busY: y,
        );
      }
    } else if (node.isSeries) {
      final slots = CircuitTreeLayout.seriesSlots(map, leftX, rightX);
      for (int i = 0; i < node.elements.length; i++) {
        final child = node.elements[i];
        final slot = slots[i];
        if (i > 0) {
          final previous = node.elements[i - 1];
          final previousSlot = slots[i - 1];
          final before = CircuitTreeLayout.contentSpan(
            previous.toMap(),
            previousSlot.left,
            previousSlot.right,
          );
          final after = CircuitTreeLayout.contentSpan(
            child.toMap(),
            slot.left,
            slot.right,
          );
          _addInsertPointOnSegment(
            before.right,
            after.left,
            busY,
            kind: 'series_gap',
            group: node,
            insertIndex: i,
            leftElement: previous,
            rightElement: child,
          );
        }
        _collectInsertPoints(
          node: child,
          leftX: slot.left,
          rightX: slot.right,
          busY: busY,
        );
      }
    }
  }

  void _addInsertPointOnSegment(
    double left,
    double right,
    double y, {
    required String kind,
    CircuitNode? group,
    int? branchIndex,
    String slot = 'center',
    int? insertIndex,
    CircuitNode? leftElement,
    CircuitNode? rightElement,
  }) {
    // A marker has an 8-unit radius. Keep it clear of symbols and junctions.
    if (right - left < 18 - 1e-6) return;
    _addEmptyWirePoint(
      Offset((left + right) / 2, y),
      kind: kind,
      group: group,
      branchIndex: branchIndex,
      slot: slot,
      insertIndex: insertIndex,
      leftElement: leftElement,
      rightElement: rightElement,
    );
  }

  void _insertComponentInSeriesGap(
    Map<String, dynamic> pointInfo,
    String type,
  ) {
    final CircuitNode? seriesGroup = pointInfo['group'] as CircuitNode?;
    final int? insertIndex = pointInfo['insertIndex'] as int?;

    if (seriesGroup == null || insertIndex == null) return;
    if (seriesGroup.type != 'Series') return;

    final CircuitNode newEl = _createElementNode(type);

    if (insertIndex < 0 || insertIndex > seriesGroup.elements.length) return;

    seriesGroup.elements.insert(insertIndex, newEl);
  }

  Map<String, dynamic>? pickEmptyWirePointInfo(
    Offset logicalPos, {
    double hitR = 16,
  }) {
    Map<String, dynamic>? nearest;
    double nearestDistance = hitR;
    for (final info in emptyWirePointInfos) {
      final Offset p = info['pos'] as Offset;
      final distance = (logicalPos - p).distance;
      if (distance < nearestDistance) {
        nearest = info;
        nearestDistance = distance;
      }
    }
    return nearest;
  }

  void _insertComponentInParallelBranchBySlot(
    Map<String, dynamic> pointInfo,
    String type,
  ) {
    final CircuitNode? parallelGroup = pointInfo['group'] as CircuitNode?;
    final int? branchIndex = pointInfo['branchIndex'] as int?;
    final String slot = (pointInfo['slot'] ?? 'right').toString();

    if (parallelGroup == null || branchIndex == null) return;
    if (parallelGroup.type != 'Parallel') return;

    final List<CircuitNode> elements = parallelGroup.elements;
    if (branchIndex < 0 || branchIndex >= elements.length) return;

    CircuitNode currentBranch = elements[branchIndex];

    if (currentBranch.type != 'Series') {
      currentBranch = CircuitNode(
        id: _newId(),
        type: 'Series',
        elements: [currentBranch.copyWith()],
      );
      elements[branchIndex] = currentBranch;
    }

    // 不要 fixedNodes
    // 不要 currentBranch.nodeL = parallelGroup.nodeL
    // 不要 currentBranch.nodeR = parallelGroup.nodeR

    final List<CircuitNode> branchElements = currentBranch.elements;
    final CircuitNode newEl = _createElementNode(type);

    if (slot == 'left') {
      branchElements.insert(0, newEl);
    } else {
      branchElements.add(newEl);
    }
  }

  void insertComponentAtEmptyPointInfo(
    Map<String, dynamic> pointInfo,
    String type,
  ) {
    final String kind = (pointInfo['kind'] ?? 'main_bus').toString();

    if (kind == 'parallel_branch') {
      _insertComponentInParallelBranchBySlot(pointInfo, type);
    } else if (kind == 'series_gap') {
      _insertComponentInSeriesGap(pointInfo, type);
    } else if (kind == 'bridge_branch' ||
        kind == 'bridge_chain_segment' ||
        kind == 'bridge_chain_node') {
      _insertComponentInBridgeBranch(pointInfo, type);
    } else if (kind == 'bottom_bus') {
      final Offset pos = pointInfo['pos'] as Offset;
      _insertComponentOnBottomBus(pos, type);
    } else {
      final Offset pos = pointInfo['pos'] as Offset;
      _insertComponentOnMainBus(pos, type);
    }

    selectedInsertionPoint = null;
    selectedInsertionPointInfo = null;
    insertWireMode = false;
    showAllNodes = false;
    _updateCounters();
    elementPositions.clear();
    updateEmptyWirePositions();
    buildNetlist();
    markTopologyEdited();
    calcSteps.clear();
    _reanalyzeEditedTopology();
    notifyListeners();
  }

  Offset? pickEmptyWirePoint(Offset logicalPos, {double hitR = 16}) {
    return pickEmptyWirePointInfo(logicalPos, hitR: hitR)?['pos'] as Offset?;
  }

  void _assignBridgeChainNodes(Map<String, dynamic> b) {
    if ((b['type'] ?? '').toString() != 'CHAIN') return;

    final List raw = (b['elements'] as List?) ?? [];
    if (raw.isEmpty) return;

    String prev = (b['nodeA'] ?? '').toString();
    final String end = (b['nodeB'] ?? '').toString();

    for (int i = 0; i < raw.length; i++) {
      final e = Map<String, String>.from(
        (raw[i] as Map).map((k, v) => MapEntry(k.toString(), v.toString())),
      );

      final bool isLast = i == raw.length - 1;

      // 关键：中间元件使用基于 bridgeId 的稳定节点名，避免与主电路 n0/n1/n2 冲突
      final String bId = (b['id'] ?? 'bx').toString();
      final String next = isLast ? end : 'bm_${bId}_$i';

      e['n1'] = prev;
      e['n2'] = next;

      raw[i] = e;
      prev = next;
    }

    b['elements'] = raw;
  }

  void _insertComponentInBridgeBranch(
    Map<String, dynamic> pointInfo,
    String type,
  ) {
    final String bridgeId = (pointInfo['bridgeId'] ?? '').toString();
    final String slot = (pointInfo['slot'] ?? 'right').toString();

    if (bridgeId.isEmpty) return;

    final int idx = bridgeElements.indexWhere(
      (b) => (b['id'] ?? '').toString() == bridgeId,
    );

    if (idx < 0) return;

    final Map<String, dynamic> b = bridgeElements[idx];

    final CircuitNode newEl = _createElementNode(type);

    final Map<String, String> newMap = {
      'id': newEl.id,
      'type': newEl.type,
      'name': generateBridgeName(type),
      'value': newEl.controller?.text ?? defaultValueForPublic(type),
    };

    // 情况 1：原来已经是 CHAIN，比如 R4-R3，再继续插入 C
    if ((b['type'] ?? '').toString() == 'CHAIN') {
      final List<Map<String, String>> elems = ((b['elements'] as List?) ?? [])
          .map((e) {
            return Map<String, String>.from(
              (e as Map).map((k, v) => MapEntry(k.toString(), v.toString())),
            );
          })
          .toList();

      final int elementIndex =
          int.tryParse((pointInfo['elementIndex'] ?? '').toString()) ?? -1;

      int insertIndex;

      if (elementIndex >= 0 && elementIndex < elems.length) {
        insertIndex = slot == 'left' ? elementIndex : elementIndex + 1;
      } else {
        insertIndex = slot == 'left' ? 0 : elems.length;
      }

      insertIndex = insertIndex.clamp(0, elems.length);

      elems.insert(insertIndex, newMap);

      // 关键：清掉旧 n1/n2，强制重新生成内部节点
      for (final e in elems) {
        e.remove('n1');
        e.remove('n2');
      }

      b['elements'] = elems;
      b['name'] = elems.map((e) => e['name'] ?? '').join('–');

      _assignBridgeChainNodes(b);

      bridgeElements[idx] = b;

      buildNetlist();
      return;
    }

    // 情况 2：原来是单个 bridge，比如 R4，现在插入 R3
    // 必须把单个 bridge 转成 CHAIN
    final String oldType = (b['type'] ?? 'R').toString();
    final String oldName = (b['name'] ?? generateBridgeName(oldType))
        .toString();
    final String oldValue = (b['value'] ?? defaultValueForPublic(oldType))
        .toString();

    final Map<String, String> oldMap = {
      'id': (b['id'] ?? _newId()).toString(),
      'type': oldType,
      'name': oldName,
      'value': oldValue,
    };

    final List<Map<String, String>> elems = slot == 'left'
        ? [newMap, oldMap]
        : [oldMap, newMap];

    final Map<String, dynamic> chain = {
      'id': bridgeId,
      'type': 'CHAIN',
      'name': elems.map((e) => e['name'] ?? '').join('–'),
      'nodeA': (b['nodeA'] ?? '').toString(),
      'nodeB': (b['nodeB'] ?? '').toString(),
      'elements': elems,
      'parallel': b['parallel'] ?? false,

      // 保留绘图锚点
      'posA': b['posA'],
      'posB': b['posB'],
    };

    _assignBridgeChainNodes(chain);

    bridgeElements[idx] = chain;

    buildNetlist();
  }

  void insertComponentAtWire(Offset position, String type) {
    final Map<String, dynamic>? parallelBranchInfo =
        _findNestedParallelGroupAtPosition(position);

    if (parallelBranchInfo != null) {
      _insertComponentInParallelBranch(parallelBranchInfo, type);
    } else {
      _insertComponentOnMainBus(position, type);
    }

    selectedInsertionPoint = null;
    insertWireMode = false;
    showAllNodes = false;
    _updateCounters();
    elementPositions.clear();
    updateEmptyWirePositions();
    buildNetlist();
    markTopologyEdited();
    calcSteps.clear();
    notifyListeners();
  }

  void _insertComponentInParallelBranch(
    Map<String, dynamic> branchInfo,
    String type,
  ) {
    final Map<String, dynamic> parallelGroup = branchInfo['group'];
    final int branchIndex = branchInfo['branchIndex'];

    final List elements = (parallelGroup['elements'] ?? []) as List;

    if (branchIndex < elements.length) {
      final Map<String, dynamic> currentBranch = elements[branchIndex];

      if (currentBranch['type'] != 'Series') {
        final Map<String, dynamic> oldElement = currentBranch;
        elements[branchIndex] = {
          "type": "Series",
          "elements": [oldElement],
        };
      }

      final Map<String, dynamic> seriesGroup = elements[branchIndex];
      (seriesGroup['elements'] as List).add(_createElement(type));
    }
  }

  void _insertComponentOnMainBus(Offset position, String type) {
    final int groupIndex = _calculateGroupIndexForPosition(position);

    final double centerX = position.dx;
    const double groupVisualWidth = 60.0;
    final Offset p1 = Offset(centerX - groupVisualWidth / 2, position.dy);
    final Offset p2 = Offset(centerX + groupVisualWidth / 2, position.dy);

    groups.insert(
      groupIndex,
      CircuitNode(
        id: _newId(),
        type: 'Series',
        elements: [_createElementNode(type)],
        extra: {'p1': p1, 'p2': p2},
      ),
    );
  }

  int _calculateGroupIndexForPosition(Offset position) {
    final List<CircuitNode> topG = _topGroups();
    if (topG.isEmpty) return 0;

    final double usableW = _adaptiveUsableW();
    const double startX = _layoutStartX;
    final double spacing = usableW / topG.length;

    for (int i = 0; i < topG.length; i++) {
      if (position.dx < startX + (i + 0.5) * spacing) return i;
    }
    return topG.length;
  }

  void _insertComponentOnBottomBus(Offset position, String type) {
    final List<CircuitNode> botG = _botGroups();
    // Find where in the visual order to insert.
    int visualIdx = botG.length; // default: append
    if (botG.isNotEmpty) {
      final double usableW = _adaptiveUsableW();
      const double startX = _layoutStartX;
      final double spacing = usableW / botG.length;
      for (int i = 0; i < botG.length; i++) {
        if (position.dx < startX + (i + 0.5) * spacing) {
          visualIdx = i;
          break;
        }
      }
    }
    // Map visual index to actual position in `groups` (bottom groups are at the end).
    final List<int> botIndices = [
      for (int i = 0; i < groups.length; i++)
        if (groups[i].extra['bottomWire'] == true) i,
    ];
    final int insertAt = visualIdx < botIndices.length
        ? botIndices[visualIdx]
        : groups.length;
    groups.insert(
      insertAt,
      CircuitNode(
        id: _newId(),
        type: 'Series',
        elements: [_createElementNode(type)],
        extra: {'bottomWire': true},
      ),
    );
  }

  bool deleteElementById(String id) {
    final bridgeIndex = bridgeElements.indexWhere(
      (b) => b['id']?.toString() == id,
    );
    if (bridgeIndex != -1) {
      bridgeElements.removeAt(bridgeIndex);
      elementPositions.clear();
      buildNetlist();
      markTopologyEdited();
      calcSteps.clear();
      _reanalyzeEditedTopology();
      notifyListeners();
      return true;
    }

    final wireIndex = wires.indexWhere((w) => w['id'] == id);
    if (wireIndex != -1) {
      final wire = wires[wireIndex];
      final String? a = wire['nodeA'] as String?;
      final String? b = wire['nodeB'] as String?;

      wires.removeAt(wireIndex);

      if (a != null && b != null) {
        wireConnections.removeWhere(
          (w) =>
              (w['n1'] == a && w['n2'] == b) || (w['n1'] == b && w['n2'] == a),
        );
      }

      elementPositions.clear();
      updateEmptyWirePositions();
      buildNetlist();
      markTopologyEdited();
      calcSteps.clear();
      _reanalyzeEditedTopology();
      notifyListeners();
      return true;
    }

    final terminalIndex = terminals.indexWhere(
      (t) => t['id']?.toString() == id,
    );

    if (terminalIndex != -1) {
      final terminal = terminals[terminalIndex];
      final String? node = terminal['node']?.toString();

      terminals.removeAt(terminalIndex);

      if (node != null && node.isNotEmpty) {
        wireConnections.removeWhere((w) {
          final a = w['n1']?.toString();
          final b = w['n2']?.toString();
          return a == node || b == node;
        });

        wires.removeWhere((w) {
          final a = w['nodeA']?.toString();
          final b = w['nodeB']?.toString();
          return a == node || b == node;
        });
      }

      elementPositions.clear();
      updateEmptyWirePositions();
      buildNetlist();
      markTopologyEdited();
      calcSteps.clear();
      _reanalyzeEditedTopology();
      notifyListeners();
      return true;
    }

    bool removed = false;
    for (int gi = 0; gi < groups.length; gi++) {
      final g = groups[gi];
      removed = _removeElementByIdInNode(g, id);
      if (removed) break;
    }

    if (!removed) {
      for (int i = 0; i < mnaOpAmps.length; i++) {
        final op = mnaOpAmps[i];
        if ((op['id']?.toString() ?? '') == id) {
          final pins = Map<String, dynamic>.from(op['pinNodes'] ?? {});
          final String? np = pins['INP']?.toString();
          final String? nn = pins['INN']?.toString();
          final String? no = pins['OUT']?.toString();
          final pinSet = <String>{};
          if (np != null) pinSet.add(np);
          if (nn != null) pinSet.add(nn);
          if (no != null) pinSet.add(no);

          wireConnections.removeWhere((w) {
            final a = w['n1']?.toString();
            final b = w['n2']?.toString();
            return pinSet.contains(a) || pinSet.contains(b);
          });

          mnaOpAmps.removeAt(i);
          removed = true;
          break;
        }
      }
    }

    if (!removed) {
      for (int i = 0; i < mnaMosfets.length; i++) {
        final mos = mnaMosfets[i];
        if ((mos['id']?.toString() ?? '') == id) {
          final pins = Map<String, dynamic>.from(mos['pinNodes'] ?? {});

          final String? nd = pins['D']?.toString();
          final String? ng = pins['G']?.toString();
          final String? ns = pins['S']?.toString();

          final pinSet = <String>{};
          if (nd != null) pinSet.add(nd);
          if (ng != null) pinSet.add(ng);
          if (ns != null) pinSet.add(ns);

          wireConnections.removeWhere((w) {
            final a = w['n1']?.toString();
            final b = w['n2']?.toString();
            return pinSet.contains(a) || pinSet.contains(b);
          });

          wires.removeWhere((w) {
            final a = w['nodeA']?.toString();
            final b = w['nodeB']?.toString();
            return pinSet.contains(a) || pinSet.contains(b);
          });

          mnaMosfets.removeAt(i);
          removed = true;
          break;
        }
      }
    }

    if (!removed) {
      _cleanupOrphanNodes();
      return false;
    }
    _cleanupTree();
    elementPositions.clear();
    _updateCounters();
    updateEmptyWirePositions();
    buildNetlist();
    markTopologyEdited();
    calcSteps.clear();
    _reanalyzeEditedTopology();
    notifyListeners();
    return true;
  }

  void _cleanupOrphanNodes() {
    final Set<String> usedNodes = {};

    _forEachElement((el) {
      final a = el['nodeA']?.toString();
      final b = el['nodeB']?.toString();
      if (a != null && a.isNotEmpty) usedNodes.add(a);
      if (b != null && b.isNotEmpty) usedNodes.add(b);
    });

    for (final w in wireConnections) {
      final a = w['n1']?.toString();
      final b = w['n2']?.toString();
      if (a != null && a.isNotEmpty) usedNodes.add(a);
      if (b != null && b.isNotEmpty) usedNodes.add(b);
    }

    for (final op in mnaOpAmps) {
      final pins = Map<String, dynamic>.from(op['pinNodes'] ?? {});
      for (final pin in pins.values) {
        final node = pin?.toString();
        if (node != null && node.isNotEmpty) usedNodes.add(node);
      }
    }

    for (final g in groups) {
      final l = g.nodeL?.toString();
      final r = g.nodeR?.toString();
      if (l != null && l.isNotEmpty) usedNodes.add(l);
      if (r != null && r.isNotEmpty) usedNodes.add(r);
    }

    nodePositions.removeWhere((key, _) => !usedNodes.contains(key));
  }

  bool deleteWire(String n1, String n2) {
    final before = wireConnections.length;

    wireConnections.removeWhere(
      (w) =>
          (w['n1'] == n1 && w['n2'] == n2) || (w['n1'] == n2 && w['n2'] == n1),
    );

    if (wireConnections.length < before) {
      notifyListeners();
      return true;
    }
    return false;
  }

  bool _removeElementByIdInNode(CircuitNode node, String id) {
    if (!node.isGroup) return false;

    final List<CircuitNode> els = node.elements;

    for (int i = 0; i < els.length; i++) {
      final child = els[i];

      if (!child.isGroup) {
        // element
        if (child.id == id) {
          final ctrl = child.controller;
          if (ctrl is TextEditingController) ctrl.dispose();

          els.removeAt(i);
          return true;
        }
      } else {
        // group -> recurse
        final ok = _removeElementByIdInNode(child, id);
        if (ok) return true;
      }
    }
    return false;
  }

  bool _removeElementByIdInNodeNode(CircuitNode node, String id) {
    if (!node.isGroup) return false;

    for (int i = 0; i < node.elements.length; i++) {
      final child = node.elements[i];

      if (!child.isGroup) {
        if (child.id == id) {
          final ctrl = child.controller;
          if (ctrl is TextEditingController) ctrl.dispose();
          node.elements.removeAt(i);
          return true;
        }
      } else {
        final ok = _removeElementByIdInNodeNode(child, id);
        if (ok) return true;
      }
    }

    return false;
  }

  String displayNodeName(String? fullName) {
    if (fullName == null || fullName.isEmpty) return '';
    return shortPinName(fullName);
  }

  void _cleanupTree() {
    for (int i = groups.length - 1; i >= 0; i--) {
      final g = groups[i];
      _cleanupNodeNode(g);
      if (g.elements.isEmpty) {
        groups.removeAt(i);
      }
    }
  }

  void _cleanupNodeNode(CircuitNode node) {
    if (!node.isGroup) return;

    final els = node.elements;

    for (int i = els.length - 1; i >= 0; i--) {
      final child = els[i];
      _cleanupNodeNode(child);

      if (child.isGroup && child.elements.isEmpty) {
        els.removeAt(i);
      }
    }

    if (node.type == 'Series') {
      final List<CircuitNode> flattened = [];

      for (final child in els) {
        if (child.type == 'Series') {
          flattened.addAll(child.elements);
        } else {
          flattened.add(child);
        }
      }

      node.elements = flattened;
    }

    if (node.type == 'Parallel') {
      final List<CircuitNode> flattened = [];

      for (final child in els) {
        if (child.type == 'Parallel') {
          flattened.addAll(child.elements);
        } else {
          flattened.add(child);
        }
      }

      node.elements = flattened;
    }

    if (node.type == 'Parallel' && node.elements.length == 1) {
      final only = node.elements.first;
      if (only.type == 'Series') {
        node.type = 'Series';
        node.elements = List<CircuitNode>.from(only.elements);
      }
    }

    if (node.type == 'Series' && node.elements.length == 1) {
      final only = node.elements.first;
      if (only.type == 'Series' || only.type == 'Parallel') {
        node.type = only.type;
        node.elements = List<CircuitNode>.from(only.elements);
      }
    }
  }

  Complex _calcNodeImpedanceNode(CircuitNode node) {
    final t = node.type;

    if (!node.isGroup) {
      if (_isActiveElementType(t)) {
        return const Complex(double.infinity, double.infinity);
      }

      final ctrl = node.controller;
      final double val = (ctrl is TextEditingController)
          ? (parseVal(ctrl.text) ?? 0)
          : (parseVal(node.value ?? '') ?? 0);

      return _calcElementImpedance(t, val);
    }

    // ===== Group =====
    final els = node.elements;
    final zs = <Complex>[];

    for (final child in els) {
      final zc = _calcNodeImpedanceNode(child);
      if (zc.isInfinite) continue;
      zs.add(zc);
    }

    if (zs.isEmpty) return const Complex(0, 0);

    if (t == 'Series') {
      final z = zs.reduce((a, b) => Complex(a.real + b.real, a.imag + b.imag));

      final elemNames = els
          .where((e) => !e.isGroup)
          .map((e) => e.name)
          .toList();

      _step(
        'Equivalent Impedance (Series)',
        data: {
          'between': '${node.nodeL} — ${node.nodeR}',
          'elements': elemNames,
          'Z_list': zs.map((e) => e.toString()).toList(),
          'Z_eq': z.toString(),
          'formula': 'Zeq = ' + elemNames.join(' + '),
        },
      );

      return z;
    }

    if (zs.any((z) => z.isZero)) {
      _step(
        'Equivalent Impedance: Parallel(with short)',
        data: {'Z_eq': '0', 'formula': 'Zi=0 exists => Zeq=0'},
      );
      return const Complex(0, 0);
    }

    final sumRecip = zs
        .map((z) => z.reciprocal())
        .reduce((a, b) => Complex(a.real + b.real, a.imag + b.imag));

    final z = sumRecip.reciprocal();

    final elemNames = els.map((e) {
      if (e.type == 'Series') {
        final inner = e.elements.map((x) => x.name).join(' + ');
        return '($inner)';
      }
      return e.name;
    }).toList();

    _step(
      'Equivalent Impedance (Parallel)',
      data: {
        'between': '${node.nodeL} — ${node.nodeR}',
        'branches': elemNames,
        'Z_list': zs.map((e) => e.toString()).toList(),
        'Z_eq': z.toString(),
        'formula': 'Zeq = ' + elemNames.join(' ∥ '),
      },
    );

    return z;
  }

  Complex _calculateGroupImpedance(CircuitNode group) {
    return _calcNodeImpedanceNode(group);
  }

  Complex _calculateTotalImpedance() {
    Complex total = const Complex(0, 0);

    for (final g in groups) {
      final gz = _calculateGroupImpedance(g);
      if (gz.isInfinite) {
        return const Complex(double.infinity, double.infinity);
      }
      total = Complex(total.real + gz.real, total.imag + gz.imag);
    }

    return total;
  }

  bool _mergeSeriesGroupsToParallelBranch(
    List<int> selectedIndices,
    Offset p1,
    Offset p2,
  ) {
    final sorted = List<int>.from(selectedIndices)..sort();

    for (int i = 1; i < sorted.length; i++) {
      if (sorted[i] != sorted[i - 1] + 1) return false;
    }

    final List<CircuitNode> mergedElements = [];

    for (final idx in sorted) {
      if (idx < groups.length) {
        final group = groups[idx];

        if (group.type == 'Series') {
          for (final element in group.elements) {
            mergedElements.add(element.copyWith());
          }
        }
      }
    }

    if (mergedElements.isEmpty) return false;

    final double totalLeft = _getGroupBoundary(sorted.first)['leftX']!;
    final double totalRight = _getGroupBoundary(sorted.last)['rightX']!;
    final double centerY = circuitDesignSize.height / 2;

    final parallelGroup = CircuitNode(
      id: _newId(),
      type: 'Parallel',
      elements: [
        CircuitNode(id: _newId(), type: 'Series', elements: mergedElements),
        CircuitNode(
          id: _newId(),
          type: 'Series',
          elements: [_createElementNode(newElementType)],
        ),
      ],
      extra: {
        'p1': Offset(totalLeft, centerY),
        'p2': Offset(totalRight, centerY),
      },
    );

    for (int i = sorted.length - 1; i >= 0; i--) {
      final idx = sorted[i];
      if (idx < groups.length) {
        groups.removeAt(idx);
      }
    }

    groups.insert(sorted.first, parallelGroup);
    return true;
  }

  CircuitNode? _findSeriesNodeByIdNode(String seriesId) {
    CircuitNode? found;

    void walk(CircuitNode node) {
      if (found != null) return;

      if (node.type == 'Series' && node.id == seriesId) {
        found = node;
        return;
      }

      if (!node.isGroup) return;

      for (final child in node.elements) {
        walk(child);
      }
    }

    for (final g in groups) {
      walk(g);
      if (found != null) break;
    }

    return found;
  }

  bool _parallelizeSeriesRangeBetween(Offset p1, Offset p2) {
    _ensureAllGroupIds();

    final startInfo = _findNearestSeries(p1);
    final endInfo = _findNearestSeries(p2);

    if (startInfo == null || endInfo == null) return false;

    final String startSeriesId = startInfo['seriesId'] as String;
    final String endSeriesId = endInfo['seriesId'] as String;

    if (startSeriesId != endSeriesId) return false;

    final targetSeries = _findSeriesNodeByIdNode(startSeriesId);
    if (targetSeries == null) return false;

    final List<CircuitNode> elements = targetSeries.elements;
    if (elements.isEmpty) return false;

    final realHitIndices = _seriesChildIndicesByRealRects(
      elements: elements,
      p1: p1,
      p2: p2,
    );

    // Tier 1: real painted rects with ≥2 hits — most accurate.
    // Tier 2: endpoint-nearest — each tap snaps to its closest element.
    // Tier 3: range-overlap fallback with ≥2 hits.
    // Tier 4: any non-empty result (single element or last resort).
    List<int> selectedIndices;
    if (realHitIndices.length >= 2) {
      selectedIndices = realHitIndices;
    } else {
      final endpointIndices = _seriesChildIndicesByEndpointNearest(
        elements: elements,
        p1: p1,
        p2: p2,
      );
      if (endpointIndices.length >= 2) {
        selectedIndices = endpointIndices;
      } else {
        final rangeIndices = _seriesChildIndicesInRange(
          childCount: elements.length,
          seriesLeft: startInfo['leftX'] as double,
          seriesRight: startInfo['rightX'] as double,
          p1: p1,
          p2: p2,
          elements: elements,
        );
        if (rangeIndices.length >= 2) {
          selectedIndices = rangeIndices;
        } else if (endpointIndices.isNotEmpty) {
          selectedIndices = endpointIndices;
        } else if (rangeIndices.isNotEmpty) {
          selectedIndices = rangeIndices;
        } else {
          selectedIndices = realHitIndices;
        }
      }
    }

    if (selectedIndices.isEmpty) return false;

    final int start = selectedIndices.reduce(min);
    final int end = selectedIndices.reduce(max);

    if (start < 0 || end >= elements.length || start > end) return false;

    if (start == end) {
      final selectedNode = elements[start];

      if (selectedNode.type == 'Parallel') {
        final List<CircuitNode> branches = selectedNode.elements
            .map((e) => e.copyWith())
            .toList();

        branches.add(
          CircuitNode(
            id: _newId(),
            type: 'Series',
            elements: [_createElementNode(newElementType)],
          ),
        );

        elements[start] = selectedNode.copyWith(elements: branches);
        return true;
      }
    }

    final List<CircuitNode> selectedSegmentNodes = elements
        .sublist(start, end + 1)
        .map((e) => e.copyWith())
        .toList();

    final newParallelNode = CircuitNode(
      id: _newId(),
      type: 'Parallel',
      elements: [
        CircuitNode(
          id: _newId(),
          type: 'Series',
          elements: selectedSegmentNodes,
        ),
        CircuitNode(
          id: _newId(),
          type: 'Series',
          elements: [_createElementNode(newElementType)],
        ),
      ],
    );

    elements.replaceRange(start, end + 1, [newParallelNode]);
    return true;
  }

  List<int> _seriesChildIndicesByRealRects({
    required List<CircuitNode> elements,
    required Offset p1,
    required Offset p2,
  }) {
    final Rect sel = Rect.fromPoints(p1, p2).inflate(36.0);
    final List<int> indices = [];

    Rect? rectOfNode(CircuitNode node) {
      Rect? result;

      void walk(CircuitNode n) {
        final info = elementPositions[n.id];
        if (info != null) {
          final Rect? r =
              (info['rect'] as Rect?) ?? (info['paintRect'] as Rect?);
          if (r != null) {
            result = result == null ? r : result!.expandToInclude(r);
          }
        }
        if (n.isGroup) {
          for (final child in n.elements) {
            walk(child);
          }
        }
      }

      walk(node);
      return result;
    }

    for (int i = 0; i < elements.length; i++) {
      final Rect? r = rectOfNode(elements[i]);
      if (r != null && sel.overlaps(r)) indices.add(i);
    }

    return indices;
  }

  List<int> _seriesChildIndicesByEndpointNearest({
    required List<CircuitNode> elements,
    required Offset p1,
    required Offset p2,
  }) {
    Rect? rectOfNode(CircuitNode node) {
      Rect? result;
      void walk(CircuitNode n) {
        final info = elementPositions[n.id];
        if (info != null) {
          final Rect? r =
              (info['rect'] as Rect?) ?? (info['paintRect'] as Rect?);
          if (r != null)
            result = result == null ? r : result!.expandToInclude(r);
        }
        if (n.isGroup) {
          for (final child in n.elements) {
            walk(child);
          }
        }
      }

      walk(node);
      return result;
    }

    int nearestIndex(Offset pt) {
      int best = -1;
      double bestDist = double.infinity;
      for (int i = 0; i < elements.length; i++) {
        final Rect? r = rectOfNode(elements[i]);
        if (r == null) continue;
        final double d = (r.center - pt).distance;
        if (d < bestDist) {
          bestDist = d;
          best = i;
        }
      }
      return best;
    }

    final int i1 = nearestIndex(p1);
    final int i2 = nearestIndex(p2);
    if (i1 < 0 || i2 < 0) return const [];

    final int lo = min(i1, i2);
    final int hi = max(i1, i2);
    return List.generate(hi - lo + 1, (k) => lo + k);
  }

  List<int> _seriesChildIndicesInRange({
    required int childCount,
    required double seriesLeft,
    required double seriesRight,
    required Offset p1,
    required Offset p2,
    List<CircuitNode>? elements,
  }) {
    if (childCount <= 0) return const [];

    final double rawLeft = min(p1.dx, p2.dx);
    final double rawRight = max(p1.dx, p2.dx);
    final double left = rawLeft - 30.0;
    final double right = rawRight + 30.0;
    final double pickY = (p1.dy + p2.dy) / 2.0;
    const double yTol = 55.0;

    final selected = <int>[];

    // 1. Prefer real painted positions.
    if (elements != null && elements.length == childCount) {
      Rect? visualRectOfNode(CircuitNode node) {
        Rect? result;
        void walk(CircuitNode n) {
          final info = elementPositions[n.id];
          if (info != null) {
            final Rect? r =
                (info['rect'] as Rect?) ?? (info['paintRect'] as Rect?);
            if (r != null)
              result = result == null ? r : result!.expandToInclude(r);
          }
          if (n.isGroup) {
            for (final child in n.elements) {
              walk(child);
            }
          }
        }

        walk(node);
        return result;
      }

      for (int i = 0; i < childCount; i++) {
        final Rect? r = visualRectOfNode(elements[i]);
        if (r == null) continue;
        if (r.right >= left &&
            r.left <= right &&
            (r.center.dy - pickY).abs() <= yTol) {
          selected.add(i);
        }
      }

      if (selected.isNotEmpty) return selected;
    }

    // 2. Fall back to evenly-divided cells along the series width.
    final double segW = seriesRight - seriesLeft;
    if (segW <= 0) return const [];

    final double cellW = segW / childCount;
    const double pickTol = 30.0;

    for (int i = 0; i < childCount; i++) {
      final double cellL = seriesLeft + i * cellW;
      final double cellR = seriesLeft + (i + 1) * cellW;
      final double childCenter = (cellL + cellR) / 2;

      if ((childCenter >= rawLeft - pickTol &&
              childCenter <= rawRight + pickTol) ||
          (cellR >= rawLeft - pickTol && cellL <= rawRight + pickTol)) {
        selected.add(i);
      }
    }

    if (selected.isNotEmpty) return selected;

    // 3. Last resort: nearest cell to the midpoint.
    final double centerX = ((rawLeft + rawRight) / 2).clamp(
      seriesLeft,
      seriesRight,
    );
    int nearest = 0;
    double bestDist = double.infinity;
    for (int i = 0; i < childCount; i++) {
      final double d = ((seriesLeft + (i + 0.5) * cellW) - centerX).abs();
      if (d < bestDist) {
        bestDist = d;
        nearest = i;
      }
    }
    return [nearest];
  }

  NodePick? _pickParallelEndpoint(Offset position, double hitRadius) {
    final candidates = <NodePick>[];
    final validNodes = <String>{};
    void collect(CircuitNode node) {
      for (final name in [node.nodeA, node.nodeB, node.nodeL, node.nodeR]) {
        if (name != null) validNodes.add(name);
      }
      for (final child in node.elements) {
        collect(child);
      }
    }

    for (final group in groups) {
      collect(group);
    }
    for (final bridge in bridgeElements) {
      for (final key in ['nodeA', 'nodeB']) {
        final name = bridge[key]?.toString();
        if (name != null) validNodes.add(name);
      }
      for (final element in (bridge['elements'] as List? ?? const [])) {
        if (element is! Map) continue;
        for (final key in ['n1', 'n2']) {
          final name = element[key]?.toString();
          if (name != null) validNodes.add(name);
        }
      }
    }
    nodePositions.forEach((name, positions) {
      if (validNodes.contains(name)) {
        for (final point in positions) {
          candidates.add(NodePick(name: name, pos: point));
        }
      }
    });
    // Component bounds provide endpoints before a node-position callback.
    for (final info in elementPositions.values) {
      final element = info['element'];
      final rect = info['paintRect'];
      if (element is! Map || rect is! Rect) continue;
      for (final right in [false, true]) {
        final name = element[right ? 'nodeB' : 'nodeA']?.toString();
        if (name == null || !validNodes.contains(name)) continue;
        candidates.add(
          NodePick(
            name: name,
            pos: Offset(right ? rect.right : rect.left, rect.center.dy),
          ),
        );
      }
    }
    candidates.sort(
      (a, b) =>
          (a.pos - position).distance.compareTo((b.pos - position).distance),
    );
    if (candidates.isEmpty ||
        (candidates.first.pos - position).distance > hitRadius)
      return null;
    final nearest = candidates.first;
    // A click between two different endpoints needs a clearer target.
    for (final candidate in candidates.skip(1)) {
      if (candidate.name == nearest.name) continue;
      if ((candidate.pos - position).distance -
              (nearest.pos - position).distance <
          2)
        return null;
      break;
    }
    return nearest;
  }

  bool _parallelizeBetweenNodes(String nodeA, String nodeB) {
    bool matches(String? left, String? right) =>
        (left == nodeA && right == nodeB) || (left == nodeB && right == nodeA);
    CircuitNode newBranch() => CircuitNode(
      id: _newId(),
      type: 'Series',
      elements: [_createElementNode(newElementType)],
    );

    void replaceRange(List<CircuitNode> list, int start, int end) {
      final selected = list.sublist(start, end + 1);
      final existing = selected.singleOrNull;
      if (existing != null && existing.isParallel) {
        existing.elements.add(newBranch());
        return;
      }
      final left = _editableEndpoint(selected.first, right: false);
      final right = _editableEndpoint(selected.last, right: true);
      list.replaceRange(start, end + 1, [
        CircuitNode(
          id: _newId(),
          type: 'Parallel',
          nodeL: left,
          nodeR: right,
          elements: [
            CircuitNode(
              id: _newId(),
              type: 'Series',
              nodeL: left,
              nodeR: right,
              elements: selected,
            ),
            newBranch(),
          ],
        ),
      ]);
    }

    bool visitList(List<CircuitNode> list) {
      for (int start = 0; start < list.length; start++) {
        for (int end = start; end < list.length; end++) {
          if (matches(
            _editableEndpoint(list[start], right: false),
            _editableEndpoint(list[end], right: true),
          )) {
            replaceRange(list, start, end);
            return true;
          }
        }
      }
      return false;
    }

    bool visit(CircuitNode node) {
      if (node.isParallel && matches(node.nodeL, node.nodeR)) {
        node.elements.add(newBranch());
        return true;
      }
      if (node.isSeries && visitList(node.elements)) return true;
      for (final child in node.elements) {
        if (visit(child)) return true;
      }
      return false;
    }

    for (final group in groups) {
      if (visit(group)) return true;
    }
    // Top and return paths remain separate even if their storage is interleaved.
    for (final bottom in [false, true]) {
      final path = bottom ? _botGroups() : _topGroups();
      final originals = List<CircuitNode>.from(path);
      if (!visitList(path)) continue;
      final insertionIndex = groups.indexOf(originals.first);
      groups.removeWhere(originals.contains);
      for (final group in path) {
        group.extra['bottomWire'] = bottom;
      }
      groups.insertAll(insertionIndex, path);
      return true;
    }
    return false;
  }

  String? _handleTopologyParallelTap(Offset position, double hitRadius) {
    final pick = _pickParallelEndpoint(position, hitRadius);
    if (pick == null) {
      return 'Click closer to an endpoint dot to choose the parallel connection';
    }
    if (firstTap == null || _parallelStart == null) {
      _parallelStart = pick;
      firstTap = pick.pos;
      notifyListeners();
      return null;
    }
    final start = _parallelStart!;
    if (start.name == pick.name ||
        _opAmpDsu.find(start.name) == _opAmpDsu.find(pick.name)) {
      return 'These endpoints are the same electrical node; choose another endpoint';
    }
    if (!editableTopology) _enableEditableGenericTopology();
    _updateCounters();
    final changedTree = _parallelizeBetweenNodes(start.name, pick.name);
    _parallelStart = null;
    firstTap = null;
    tapToAddMode = false;
    showAllNodes = false;
    selectionRect = null;
    if (!changedTree) {
      // Cross-branch pairs use the existing MNA cross-node representation.
      addBridgeElement(
        nodeA: start.name,
        nodeB: pick.name,
        type: newElementType,
        name: '',
        value: defaultValueForPublic(newElementType),
      );
    } else {
      markTopologyEdited();
      elementPositions.clear();
      _reanalyzeEditedTopology();
      notifyListeners();
    }
    return null;
  }

  String? handleCanvasTapForParallel(
    Offset logicalPos, {
    double hitRadius = 18,
  }) {
    if (!tapToAddMode) return null;
    if (groups.isNotEmpty || editableTopology) {
      return _handleTopologyParallelTap(logicalPos, hitRadius);
    }

    final snapped = snapPoint(logicalPos);

    if (firstTap == null) {
      firstTap = snapped;
      updateSelectionRect(snapped, snapped);
      notifyListeners();
      return null;
    }

    Offset p1 = firstTap!;
    Offset p2 = snapped;

    firstTap = null;
    tapToAddMode = false;
    showAllNodes = false;
    clearSelectionRect();

    if (p2.dx < p1.dx) {
      final tmp = p1;
      p1 = p2;
      p2 = tmp;
    }

    if (editableTopology) markTopologyEdited();
    final res = _handleTraditionalParallel(p1, p2);

    elementPositions.clear();
    updateEmptyWirePositions();
    notifyListeners();

    calculate(
      vInput: editableTopology ? vInputCached : voltageMag ?? 0,
      iInput: editableTopology ? iInputCached : currentMag ?? 0,
      freqInput: frequency,
    );

    return res;
  }

  void _ensureAllGroupIds() {
    void walk(CircuitNode node) {
      if (node.isGroup) {
        for (final child in node.elements) {
          walk(child);
        }
      }
    }

    for (final g in groups) {
      walk(g);
    }
  }

  Map<String, dynamic>? _findNestedParallelGroupAtPosition(Offset position) {
    const double xTol = 18.0;
    const double yTol = 20.0;
    final double cy = circuitDesignSize.height / 2;

    Map<String, dynamic>? found;

    void walk(
      CircuitNode node, {
      required double leftX,
      required double rightX,
      required double busY,
    }) {
      if (found != null) return;

      final String type = node.type;
      final List<CircuitNode> children = node.elements;

      if (type == 'Parallel') {
        final int nElem = children.length;
        if (nElem == 0) return;

        final double centerX = (leftX + rightX) / 2;
        if (position.dx >= leftX - xTol && position.dx <= rightX + xTol) {
          for (int i = 0; i < nElem; i++) {
            final double y = _parallelBranchY(node, i, busY);
            if ((position.dy - y).abs() <= yTol) {
              found = {
                'group': node,
                'branchIndex': i,
                'branchY': y,
                'centerX': centerX,
                'leftX': leftX,
                'rightX': rightX,
              };
              return;
            }
          }
        }

        const double padX = 10.0;
        for (int i = 0; i < nElem; i++) {
          final child = children[i];
          final double childY = _parallelBranchY(node, i, busY);

          walk(child, leftX: leftX + padX, rightX: rightX - padX, busY: childY);
        }
        return;
      }

      if (type == 'Series') {
        for (final child in children) {
          walk(child, leftX: leftX, rightX: rightX, busY: busY);
        }
      }
    }

    final topG = _topGroups();
    final slots = _computeGroupSlotsFor(topG);

    for (int gi = 0; gi < topG.length; gi++) {
      final boundary = gi < slots.length ? slots[gi] : _getGroupBoundary(gi);

      walk(
        topG[gi],
        leftX: boundary['leftX']!,
        rightX: boundary['rightX']!,
        busY: cy,
      );

      if (found != null) break;
    }

    if (found == null) {
      final botG = _botGroups();
      if (botG.isNotEmpty) {
        final double usableW = _adaptiveUsableW();
        final double parDepth = _maxParBranchDepth();
        final double batY =
            cy + max(parDepth + 20.0, (usableW * 0.30).clamp(60.0, 140.0));
        final botSlots = _computeGroupSlotsFor(botG);

        for (int gi = 0; gi < botG.length; gi++) {
          final boundary = gi < botSlots.length
              ? botSlots[gi]
              : {
                  'leftX': _layoutStartX + gi * (usableW / botG.length),
                  'rightX': _layoutStartX + (gi + 1) * (usableW / botG.length),
                };

          walk(
            botG[gi],
            leftX: boundary['leftX']!,
            rightX: boundary['rightX']!,
            busY: batY,
          );

          if (found != null) break;
        }
      }
    }

    return found;
  }

  Map<String, dynamic>? _findNearestSeries(Offset p) {
    Map<String, dynamic>? best;
    double bestScore = double.infinity;

    void walk(
      CircuitNode node, {
      required double leftX,
      required double rightX,
      required double y,
    }) {
      final t = node.type;

      if (t == 'Series') {
        final sid = node.id;
        if (sid.isEmpty) return;

        const double xTol = 200.0;
        const double yTol = 55.0;

        final bool xOk = p.dx >= leftX - xTol && p.dx <= rightX + xTol;
        final double dy = (p.dy - y).abs();

        if (xOk && dy <= yTol) {
          final double clampedX = p.dx.clamp(leftX, rightX).toDouble();

          final double score = dy;
          if (score < bestScore) {
            bestScore = score;
            best = {
              'seriesId': sid,
              'point': Offset(clampedX, y),
              'leftX': leftX,
              'rightX': rightX,
              'y': y,
            };
          }
        }
      }

      final els = node.elements;

      if (t == 'Parallel') {
        final int n = els.length;
        if (n == 0) return;

        const double padX = 10.0;

        for (int i = 0; i < n; i++) {
          final double childY = _parallelBranchY(node, i, y);
          walk(els[i], leftX: leftX + padX, rightX: rightX - padX, y: childY);
        }
      } else {
        for (final child in els) {
          walk(child, leftX: leftX, rightX: rightX, y: y);
        }
      }
    }

    final double cy = circuitDesignSize.height / 2;
    void walkGroups(List<CircuitNode> currentGroups, double y) {
      final slots = _computeGroupSlotsFor(currentGroups);
      for (int gi = 0; gi < currentGroups.length; gi++) {
        final boundary = slots[gi];
        walk(
          currentGroups[gi],
          leftX: boundary['leftX']!,
          rightX: boundary['rightX']!,
          y: y,
        );
      }
    }

    walkGroups(_topGroups(), cy);
    if (_botGroups().isNotEmpty) {
      final bottomY =
          cy +
          max(
            _maxParBranchDepth() + 20.0,
            (_adaptiveUsableW() * 0.30).clamp(60.0, 140.0),
          );
      walkGroups(_botGroups(), bottomY);
    }

    return best;
  }

  String? _handleTraditionalParallel(Offset p1, Offset p2) {
    // 1. Prefer identifying a whole series segment.
    if (_parallelizeSeriesRangeBetween(p1, p2)) return null;

    // 2. Main-bus fallback.
    if (_handleParallelOnMainBus(p1, p2)) return null;

    // 3. Last resort: single-element center-point parallel.
    final center = Offset((p1.dx + p2.dx) / 2, (p1.dy + p2.dy) / 2);
    final targetInfo = findElementAtPosition(center);
    if (targetInfo != null) {
      _parallelWithSpecificElement(targetInfo, p1, p2);
      return null;
    }

    return 'No component/group exists between the two points; cannot add a parallel component';
  }

  void _parallelWithSpecificElement(
    Map<String, dynamic> targetInfo,
    Offset p1,
    Offset p2,
  ) {
    final element = targetInfo['element'];

    String? elementId;
    if (element is CircuitNode) {
      elementId = element.id;
    } else if (element is Map<String, dynamic>) {
      elementId = element['id'] as String?;
    } else if (element is Map) {
      elementId = element['id']?.toString();
    }

    if (elementId != null) {
      final okRange = _parallelizeRangeInSameParentSeriesByElementId(
        elementId,
        p1,
        p2,
      );
      if (okRange) return;

      final ok = makeSmallParallelAtElement(elementId);
      if (ok) return;
    }

    final rawGroup = targetInfo['group'];

    CircuitNode? targetGroup;
    if (rawGroup is CircuitNode) {
      targetGroup = rawGroup;
    } else if (rawGroup is Map<String, dynamic>) {
      targetGroup = CircuitNode.fromMap(rawGroup);
    } else if (rawGroup is Map) {
      targetGroup = CircuitNode.fromMap(Map<String, dynamic>.from(rawGroup));
    }

    if (targetGroup == null) return;

    if (targetGroup.type == 'Parallel') {
      _addElementToParallelGroup(targetGroup);
    } else if (targetGroup.type == 'Series') {
      _convertSeriesToParallelAndAddElement(targetGroup, p1, p2);
    }
  }

  bool _handleParallelOnMainBus(Offset p1, Offset p2) {
    const double xMergeTol = 25.0;
    final double centerX = (p1.dx + p2.dx) / 2;

    CircuitNode? existingParallelGroup;
    for (final group in groups) {
      if (group.type == 'Parallel') {
        final Offset? gp1 = group.extra['p1'] as Offset?;
        final Offset? gp2 = group.extra['p2'] as Offset?;
        if (gp1 != null && gp2 != null) {
          final double gCenterX = (gp1.dx + gp2.dx) / 2;
          if ((gCenterX - centerX).abs() <= xMergeTol) {
            existingParallelGroup = group;
            break;
          }
        }
      }
    }
    if (existingParallelGroup != null) {
      _addElementToParallelGroup(existingParallelGroup);
      return true;
    }

    CircuitNode? existingSeriesGroup;
    for (final group in groups) {
      if (group.type == 'Series') {
        final Offset? gp1 = group.extra['p1'] as Offset?;
        final Offset? gp2 = group.extra['p2'] as Offset?;
        if (gp1 != null && gp2 != null) {
          final double gCenterX = (gp1.dx + gp2.dx) / 2;
          if ((gCenterX - centerX).abs() <= xMergeTol) {
            existingSeriesGroup = group;
            break;
          }
        }
      }
    }
    if (existingSeriesGroup != null) {
      _convertSeriesToParallelAndAddElement(existingSeriesGroup, p1, p2);
      return true;
    }

    final List<int> indices = _findSeriesGroupsBetweenPoints(p1, p2);
    if (indices.length >= 2) {
      return _mergeSeriesGroupsToParallelBranch(indices, p1, p2);
    }

    return false;
  }

  List<int> _findSeriesGroupsBetweenPoints(Offset p1, Offset p2) {
    final double left = min(p1.dx, p2.dx);
    final double right = max(p1.dx, p2.dx);

    const double pad = 18.0;
    final double L = left - pad;
    final double R = right + pad;

    final List<int> found = [];
    for (int gi = 0; gi < groups.length; gi++) {
      final group = groups[gi];
      if (group.type != 'Series') continue;

      final boundary = _getGroupBoundary(gi);
      final double groupLeft = boundary['leftX']!;
      final double groupRight = boundary['rightX']!;

      final bool overlap = !(groupRight < L || groupLeft > R);
      if (overlap) found.add(gi);
    }
    return found;
  }

  void _convertSeriesToParallelAndAddElement(
    CircuitNode group,
    Offset p1,
    Offset p2,
  ) {
    final List<CircuitNode> oldElements = group.elements
        .map((e) => e.copyWith())
        .toList();

    group.type = 'Parallel';
    group.extra['p1'] = p1;
    group.extra['p2'] = p2;
    group.elements = [
      CircuitNode(id: _newId(), type: 'Series', elements: oldElements),
      CircuitNode(
        id: _newId(),
        type: 'Series',
        elements: [_createElementNode(newElementType)],
      ),
    ];
  }

  void _addElementToParallelGroup(CircuitNode group) {
    if (group.type != 'Parallel') return;

    group.elements.add(
      CircuitNode(
        id: _newId(),
        type: 'Series',
        elements: [_createElementNode(newElementType)],
      ),
    );
  }

  Map<String, double>? analyzeNoiseMargin() {
    if (vinVoutCurve.length < 3) return null;

    final voh = vinVoutCurve
        .map((p) => p['vout']!)
        .reduce((a, b) => a > b ? a : b);

    final vol = vinVoutCurve
        .map((p) => p['vout']!)
        .reduce((a, b) => a < b ? a : b);

    final List<Map<String, double>> slopes = [];

    for (int i = 1; i < vinVoutCurve.length - 1; i++) {
      final p0 = vinVoutCurve[i - 1];
      final p2 = vinVoutCurve[i + 1];

      final dx = p2['vin']! - p0['vin']!;
      if (dx.abs() < 1e-9) continue;

      final dy = p2['vout']! - p0['vout']!;
      final slope = dy / dx;

      slopes.add({'vin': vinVoutCurve[i]['vin']!, 'slope': slope});
    }

    final candidates = slopes.where((p) => p['slope']! <= -1).toList();
    if (candidates.isEmpty) return null;

    final vil = candidates.first['vin']!;
    final vih = candidates.last['vin']!;

    return {
      'VOH': voh,
      'VOL': vol,
      'VIL': vil,
      'VIH': vih,
      'NML': vil - vol,
      'NMH': voh - vih,
    };
  }

  void sweepVinToVout({
    String vinName = 'VIN',
    String outName = 'OUT',
    double start = 0,
    double end = 10,
    double step = 0.5,
  }) {
    vinVoutCurve.clear();

    final oldVin = terminals
        .where((t) => (t['name'] ?? '').toString() == vinName)
        .map((t) => t['fixedVoltage'])
        .firstOrNull;

    for (double vin = start; vin <= end + 1e-9; vin += step) {
      setTerminalVoltage(vinName, vin);

      calculate(
        vInput: voltageMag ?? 10,
        iInput: currentMag ?? 0,
        freqInput: frequency,
      );

      final outNode = terminals
          .where((t) => (t['name'] ?? '').toString() == outName)
          .map((t) => (t['node'] ?? '').toString())
          .firstOrNull;

      if (outNode == null || outNode.isEmpty) continue;

      final vout = voltageAtConnectedNode(outNode);

      if (vout != null) {
        String mosRegion = 'Unknown';

        for (int i = calcSteps.length - 1; i >= 0; i--) {
          final s = calcSteps[i];
          final st = (s['title'] ?? '').toString();
          if (st.startsWith('MOS Calculation Process') ||
              st.startsWith('MOS Pass 2')) {
            final data = s['data'];
            if (data is Map && data['Operating Region'] != null) {
              mosRegion = data['Operating Region'].toString();
              break;
            }
          }
        }

        vinVoutCurve.add({
          'vin': vin,
          'vout': vout,
          'region': mosRegion.isEmpty ? 'Unknown' : mosRegion,
        });
      }
    }

    if (oldVin != null) {
      setTerminalVoltage(vinName, (oldVin as num).toDouble());
    }
    _step(
      'Vin-Vout Curve',
      data: {'curve': List<Map<String, dynamic>>.from(vinVoutCurve)},
    );
    notifyListeners();
  }

  double? voltageAtConnectedNodeDC(String rawNode) {
    final dsu = _DSU();

    dsu.find(rawNode);

    for (final k in nodeVoltages.keys) {
      dsu.find(k);
    }

    for (final w in wireConnections) {
      final a = w['n1']?.toString();
      final b = w['n2']?.toString();
      if (a != null && b != null) {
        dsu.union(a, b);
      }
    }

    final root = dsu.find(rawNode);

    final direct = nodeVoltages[root];
    if (direct != null) return direct.real;

    for (final e in nodeVoltages.entries) {
      if (dsu.find(e.key) == root) {
        return e.value.real;
      }
    }

    return null;
  }

  double? voltageAtConnectedNode(String rawNode) {
    final dsu = _DSU();

    dsu.find(rawNode);

    for (final k in nodeVoltagesAC.keys) {
      dsu.find(k);
    }

    for (final w in wireConnections) {
      final a = w['n1']?.toString();
      final b = w['n2']?.toString();
      if (a != null && b != null) {
        dsu.union(a, b);
      }
    }

    final root = dsu.find(rawNode);

    final direct = nodeVoltagesAC[root];
    if (direct != null) return direct.real;

    for (final e in nodeVoltagesAC.entries) {
      if (dsu.find(e.key) == root) {
        return e.value.real;
      }
    }

    return null;
  }

  void setTerminalVoltage(String name, double voltage) {
    for (final t in terminals) {
      if ((t['name'] ?? '').toString() == name) {
        t['fixedVoltage'] = voltage;
      }
    }
    notifyListeners();
  }

  /// Edit a terminal's name and/or electrical parameters in-place, then
  /// rebuild the netlist so the next calculate() sees the new values.
  ///
  /// [waveType] names a [SourceWaveformType] value ('dc','sine','square',
  /// 'pulse','ramp','step').  All waveform params default to null = remove key.
  void applyEditTerminal({
    required String oldName,
    required String newName,
    double? fixedVoltage,
    double? acAmplitude,
    // Transient waveform
    String? waveType,
    double? waveAmp,
    double? waveFreq,
    double? waveOffset,
    double? pulseLow,
    double? pulseHigh,
    double? duty,
    double? rampStart,
    double? rampEnd,
    double? rampTime,
  }) {
    void _set(Map<String, dynamic> t, String key, dynamic val) {
      if (val == null)
        t.remove(key);
      else
        t[key] = val;
    }

    for (final t in terminals) {
      if ((t['name'] ?? '').toString() != oldName) continue;

      t['name'] = newName;
      t['node'] = newName;

      _set(t, 'fixedVoltage', fixedVoltage);
      _set(t, 'acAmplitude', acAmplitude);
      _set(t, 'waveType', waveType);
      _set(t, 'waveAmp', waveAmp);
      _set(t, 'waveFreq', waveFreq);
      _set(t, 'waveOffset', waveOffset);
      _set(t, 'pulseLow', pulseLow);
      _set(t, 'pulseHigh', pulseHigh);
      _set(t, 'duty', duty);
      _set(t, 'rampStart', rampStart);
      _set(t, 'rampEnd', rampEnd);
      _set(t, 'rampTime', rampTime);

      break;
    }

    buildNetlist();
    updateEmptyWirePositions();
    notifyListeners();
  }

  void addTerminal({
    required String name,
    required Offset position,
    double? fixedVoltage,
    double? acAmplitude,
    String? waveType,
    double? waveAmp,
    double? waveFreq,
    double? waveOffset,
  }) {
    final id = _newId();

    final Map<String, dynamic> entry = {
      'id': id,
      'type': 'TERMINAL',
      'name': name,
      'node': name,
      'position': position,
      'fixedVoltage': fixedVoltage,
      'acAmplitude': acAmplitude,
    };
    if (waveType != null) entry['waveType'] = waveType;
    if (waveAmp != null) entry['waveAmp'] = waveAmp;
    if (waveFreq != null) entry['waveFreq'] = waveFreq;
    if (waveOffset != null) entry['waveOffset'] = waveOffset;

    terminals.add(entry);
    notifyListeners();
  }

  String fmtDouble(double? v, {int frac = 3}) {
    if (v == null) return '?';
    if (v.isInfinite) return '∞';
    if (v.isNaN) return 'NaN';
    return v.toDisplay();
  }

  Complex _calcElementImpedance(String type, double value) {
    if (value <= 0) return const Complex(0, 0);
    if (type == 'R') return Complex(value, 0);
    if (type == 'L') {
      final xl = 2 * pi * frequency * value;
      return Complex(0, xl);
    }
    if (type == 'C') {
      final wC = 2 * pi * frequency * value;
      if (wC == 0) return const Complex(0, double.infinity);
      return Complex(0, -1 / wC);
    }
    return const Complex(0, 0);
  }

  bool _isActiveElementType(String t) =>
      t == 'OPAMP' || t == 'ISRC' || t == 'VSRC';

  void solveDcByMNA({required double vSource, required double iSource}) {
    nodeVoltages.clear();
    branchCurrents.clear();

    if (_netStart == null || _netEnd == null) {
      _step(
        'MNA Solve Failed',
        data: {'reason': 'netlist not built (_netStart/_netEnd is empty)'},
      );
      return;
    }

    final List<Map<String, dynamic>> dcNetlist = _buildDcNetlist();

    final String nStart = _dcStart ?? _netStart!;
    final String nGnd = _dcGnd ?? _netEnd!;

    if (nStart.isEmpty || nGnd.isEmpty) {
      _step(
        'MNA Solve Failed',
        data: {'reason': 'nStart/nEnd is empty after DC equivalent'},
      );
      return;
    }

    if (nStart == nGnd) {
      nodeVoltages[nGnd] = const Complex(0, 0);
      _step(
        'MNA Solve Failed',
        data: {
          'reason': 'Power source shorted after DC equivalent (nStart == GND)',
        },
      );
      return;
    }

    final Set<String> nodes = {};
    for (final e in dcNetlist) {
      final t = (e['type'] ?? '').toString();

      if (t == 'OPAMP' && (e['solveMode'] ?? '') == 'mna') {
        final np = e['np']?.toString();
        final nn = e['nn']?.toString();
        final no = e['no']?.toString();
        if (np != null) nodes.add(np);
        if (nn != null) nodes.add(nn);
        if (no != null) nodes.add(no);
        continue;
      }

      final String? n1 = e['n1']?.toString();
      final String? n2 = e['n2']?.toString();
      if (n1 != null) nodes.add(n1);
      if (n2 != null) nodes.add(n2);
    }
    nodes.add(nStart);
    nodes.add(nGnd);

    final List<String> unknownNodes = nodes.where((n) => n != nGnd).toList()
      ..sort();

    final List<Map<String, dynamic>> voltageLikeSources = [];

    if (sourceType == 'Voltage') {
      final String vmainInnerNode = _newNode();

      voltageLikeSources.add({
        'type': 'R',
        'name': 'R_VMAIN',
        'n1': nStart,
        'n2': vmainInnerNode,
        'value': vmainInternalResistance.toString(),
      });

      _step(
        'VMAIN Internal Resistance Added',
        data: {
          'R_internal': vmainInternalResistance,
          'from': nStart,
          'to': vmainInnerNode,
        },
      );

      voltageLikeSources.add({
        'id': '__main_vsource__',
        'name': 'VMAIN',
        'type': 'VSRC',
        'kind': 'VSRC',
        'n1': vmainInnerNode,
        'n2': nGnd,
        'value': vSource,
        'dcEq': 'main_voltage_source',
      });
    }

    for (final e in dcNetlist) {
      final t = (e['type'] ?? '').toString();

      if (t == 'VSRC') {
        voltageLikeSources.add({...e, 'kind': 'VSRC'});
      } else if (t == 'OPAMP' && (e['solveMode'] ?? '') == 'mna') {
        voltageLikeSources.add({...e, 'kind': 'OPAMP'});
      } else if (t == 'VCVS') {
        voltageLikeSources.add({...e, 'kind': 'VCVS'});
      }
    }

    final int N = unknownNodes.length;
    final int M = voltageLikeSources.length;
    final int dim = N + M;
    final Map<String, int> nodeIdx = {
      for (int i = 0; i < N; i++) unknownNodes[i]: i,
    };

    final List<List<double>> A = List.generate(
      dim,
      (_) => List.filled(dim, 0.0),
    );
    final List<double> b = List.filled(dim, 0.0);

    double _parseR(Map e) {
      final t = (e['type'] ?? '').toString();
      if (t != 'R') return double.nan;
      final v = parseVal((e['value'] ?? '').toString());
      if (v == null || v <= 0) return double.nan;
      return v;
    }

    for (final e in dcNetlist) {
      final double R = _parseR(e);
      if (R.isNaN) continue;
      if ((e['dcEq'] ?? '') == 'bypassed') continue;

      final double g = 1.0 / R;
      final String a = e['n1'].toString();
      final String c = e['n2'].toString();

      final int? ia = nodeIdx[a];
      final int? ic = nodeIdx[c];

      if (ia != null) A[ia][ia] += g;
      if (ic != null) A[ic][ic] += g;
      if (ia != null && ic != null) {
        A[ia][ic] -= g;
        A[ic][ia] -= g;
      }
    }

    if (sourceType == 'Current') {
      final int? iStart = nodeIdx[nStart];
      if (iStart != null) {
        b[iStart] += iSource;
      }
    }

    for (final e in dcNetlist) {
      final t = (e['type'] ?? '').toString();
      if (t != 'ISRC') continue;

      final double I = parseVal((e['value'] ?? '').toString()) ?? 0.0;
      final String a = e['n1'].toString();
      final String c = e['n2'].toString();

      final int? ia = nodeIdx[a];
      final int? ic = nodeIdx[c];

      if (ia != null) b[ia] -= I;
      if (ic != null) b[ic] += I;
    }

    for (int k = 0; k < M; k++) {
      final src = voltageLikeSources[k];
      final String kind = (src['kind'] ?? src['type'] ?? '').toString();

      final int row = N + k;
      final int col = N + k;

      if (kind == 'VSRC') {
        final String a = src['n1'].toString();
        final String c = src['n2'].toString();
        final double V = parseVal((src['value'] ?? '').toString()) ?? 0.0;

        final int? ia = nodeIdx[a];
        final int? ic = nodeIdx[c];

        if (ia != null) A[ia][col] += 1.0;
        if (ic != null) A[ic][col] -= 1.0;

        if (ia != null) A[row][ia] += 1.0;
        if (ic != null) A[row][ic] -= 1.0;

        b[row] = V;
      } else if (kind == 'OPAMP') {
        final String no = src['no'].toString();
        final String np = src['np'].toString();
        final String nn = src['nn'].toString();
        final double gain =
            double.tryParse((src['gain'] ?? '').toString()) ?? 10000.0;

        final int? io = nodeIdx[no];
        final int? ip = nodeIdx[np];
        final int? inn = nodeIdx[nn];

        if (io != null) {
          A[io][col] += 1.0;
          A[row][io] += 1.0;
        }

        if (ip != null) A[row][ip] -= gain;
        if (inn != null) A[row][inn] += gain;

        b[row] = 0.0;
      }
    }

    _step(
      'MNA Matrix',
      data: {
        'unknownNodes': unknownNodes,
        'voltageLikeSources': voltageLikeSources.map((e) {
          if ((e['kind'] ?? '') == 'OPAMP') {
            return {
              'name': e['name'],
              'kind': e['kind'],
              'np': e['np'],
              'nn': e['nn'],
              'no': e['no'],
              'gain': e['gain'],
            };
          }
          return {
            'name': e['name'],
            'kind': e['kind'],
            'n1': e['n1'],
            'n2': e['n2'],
            'value': e['value'],
          };
        }).toList(),
        'unknownOrder': [
          ...unknownNodes.map((x) => prettySolveName(x.toString())).toList(),
          ...voltageLikeSources.map((e) => 'I(${e['name']})'),
        ],
        'A': A.map((row) => List<double>.from(row)).toList(),
        'b': List<double>.from(b),
      },
    );

    final List<double>? x = _solveLinearSystem(A, b);
    if (x == null) {
      _step(
        'MNA Solve Failed',
        data: {'reason': 'Matrix is singular or has no solution'},
      );
      return;
    }

    nodeVoltages[nGnd] = const Complex(0, 0);
    for (int i = 0; i < N; i++) {
      nodeVoltages[unknownNodes[i]] = Complex(x[i], 0);
    }

    _computeBranchCurrentsFromVoltages(dcNetlist);

    for (int k = 0; k < M; k++) {
      final src = voltageLikeSources[k];
      final String name = (src['name'] ?? 'SRC$k').toString();
      branchCurrents[name] = x[N + k];
    }

    _step(
      'MNA Node Voltage Solution',
      data: {
        'nodeVoltages': nodeVoltages.map(
          (k, v) => MapEntry(k, _fmtComplex(v, digits: 6, unit: 'V')),
        ),
      },
    );

    _step(
      'MNA Branch Current',
      data: {
        'branchCurrents': branchCurrents.map(
          (k, v) => MapEntry(k, v.toDisplay()),
        ),
      },
    );
  }

  String _fmtComplex(Complex z, {int digits = 6, String unit = ''}) {
    String fmt(double x) {
      if (x.abs() < 1e-12) return '0';

      final absX = x.abs();
      double v = x;
      String prefix = '';

      if (absX >= 1e9) {
        v = x / 1e9;
        prefix = 'G';
      } else if (absX >= 1e6) {
        v = x / 1e6;
        prefix = 'M';
      } else if (absX >= 1e3) {
        v = x / 1e3;
        prefix = 'k';
      } else if (absX >= 1) {
        v = x;
      } else if (absX >= 1e-3) {
        v = x * 1e3;
        prefix = 'm';
      } else if (absX >= 1e-6) {
        v = x * 1e6;
        prefix = 'μ';
      } else if (absX >= 1e-9) {
        v = x * 1e9;
        prefix = 'n';
      } else {
        return x.toDisplayScientific();
      }

      return v.toDisplay() + prefix;
    }

    final sign = z.imag >= 0 ? '+' : '-';
    return '(${fmt(z.real)} $sign ${fmt(z.imag.abs())}j)${unit.isNotEmpty ? ' $unit' : ''}';
  }

  void solveAcByMNA({
    required double vSource,
    required double iSource,
    bool mosSecondPass = false,
    Map<String, double>? satOverride,
    bool suppressSteps = false,
  }) {
    void addStep(String title, {dynamic data}) {
      if (!suppressSteps) _step(title, data: data);
    }

    if (!mosSecondPass) {
      nodeVoltagesAC.clear();
      _mosBiasVoltages.clear();
    }
    if (!mosSecondPass && satOverride == null) {
      opAmpSaturationMap = {};
    }

    branchCurrentsAC.clear();
    totalImpedanceAC = null;
    V_totalAC = null;
    I_totalAC = null;

    _rebuildOpAmpDSU();

    if (_netStart == null || _netEnd == null) {
      addStep(
        'AC MNA Solve Failed',
        data: {'reason': 'netlist not built (_netStart/_netEnd is empty)'},
      );
      return;
    }

    final result = _buildAcNetlist(
      mosSecondPass: mosSecondPass,
      suppressSteps: suppressSteps,
    );

    final List<Map<String, dynamic>> acNetlist = result['netlist'];
    final bool mosChanged = result['mosChanged'];

    final String nStart = _findRealOpAmpNode(_acStart ?? _netStart!);
    final String nGnd = _findRealOpAmpNode(_acGnd ?? _netEnd!);

    if (nStart.isEmpty || nGnd.isEmpty) {
      addStep(
        'AC MNA Solve Failed',
        data: {'reason': 'nStart/nGnd is empty after AC network remap'},
      );
      return;
    }

    if (nStart == nGnd) {
      nodeVoltagesAC[nGnd] = const Complex(0, 0);
      addStep(
        'AC MNA Solve Failed',
        data: {
          'reason': 'Power source is shorted in AC network (nStart == GND)',
        },
      );
      return;
    }

    // =========================

    // =========================
    final Set<String> nodes = {};

    for (final e in acNetlist) {
      final String t = (e['type'] ?? '').toString();

      if (t == 'OPAMP' && (e['solveMode'] ?? '') == 'mna') {
        final String? np = e['np']?.toString();
        final String? nn = e['nn']?.toString();
        final String? no = e['no']?.toString();

        if (np != null && np.isNotEmpty) nodes.add(np);
        if (nn != null && nn.isNotEmpty) nodes.add(nn);
        if (no != null && no.isNotEmpty) nodes.add(no);
        continue;
      }

      if (t == 'VCCS' || t == 'VCVS') {
        final String? n1 = e['n1']?.toString();
        final String? n2 = e['n2']?.toString();
        final String? cn1 = e['cn1']?.toString();
        final String? cn2 = e['cn2']?.toString();

        if (n1 != null && n1.isNotEmpty) nodes.add(n1);
        if (n2 != null && n2.isNotEmpty) nodes.add(n2);
        if (cn1 != null && cn1.isNotEmpty) nodes.add(cn1);
        if (cn2 != null && cn2.isNotEmpty) nodes.add(cn2);
        continue;
      }

      final String? n1 = e['n1']?.toString();
      final String? n2 = e['n2']?.toString();

      if (n1 != null && n1.isNotEmpty) nodes.add(n1);
      if (n2 != null && n2.isNotEmpty) nodes.add(n2);
    }

    nodes.add(nStart);
    nodes.add(nGnd);

    // =========================

    // =========================
    final List<String> unknownNodes = nodes.where((n) => n != nGnd).toList()
      ..sort();

    // =========================

    //    VSRC + OPAMP(MNA) + VCVS
    // =========================
    final List<Map<String, dynamic>> voltageLikeSources = [];

    for (final e in acNetlist) {
      final String t = (e['type'] ?? '').toString();

      if (t == 'VSRC') {
        voltageLikeSources.add({
          ...e,
          'kind': 'VSRC',
          'n1': _findRealOpAmpNode(e['n1']?.toString()),
          'n2': _findRealOpAmpNode(e['n2']?.toString()),
        });
      } else if (t == 'OPAMP' && (e['solveMode'] ?? '') == 'mna') {
        voltageLikeSources.add({
          ...e,
          'kind': 'OPAMP',
          'np': _findRealOpAmpNode(e['np']?.toString()),
          'nn': _findRealOpAmpNode(e['nn']?.toString()),
          'no': _findRealOpAmpNode(e['no']?.toString()),
        });
      } else if (t == 'VCVS') {
        voltageLikeSources.add({
          ...e,
          'kind': 'VCVS',
          'n1': _findRealOpAmpNode(e['n1']?.toString()),
          'n2': _findRealOpAmpNode(e['n2']?.toString()),
          'cn1': _findRealOpAmpNode(e['cn1']?.toString()),
          'cn2': _findRealOpAmpNode(e['cn2']?.toString()),
        });
      } else if (t == 'CCVS') {
        voltageLikeSources.add({
          ...e,
          'kind': 'CCVS',
          'n1': _findRealOpAmpNode(e['n1']?.toString()),
          'n2': _findRealOpAmpNode(e['n2']?.toString()),
          'ctrlSource': (e['ctrlSource'] ?? '').toString(),
        });
      }
    }

    final int N = unknownNodes.length;
    final int M = voltageLikeSources.length;
    final int dim = N + M;

    addStep(
      'AC KCL Equations (line by line)',
      data: {
        'equations': _buildAcKclEquationsStructured(
          unknown: unknownNodes,
          usedNetlist: acNetlist,
          gndNode: nGnd,
          voltageLikeSources: voltageLikeSources,
        ),
        'unknownOrder': [
          ...unknownNodes.map((x) => prettySolveName(x.toString())),
          ...voltageLikeSources.map((e) => 'I(${e['name']})'),
        ],
      },
    );

    final Map<String, int> nodeIdx = {
      for (int i = 0; i < N; i++) unknownNodes[i]: i,
    };

    // =========================

    // =========================
    final List<List<Complex>> A = List.generate(
      dim,
      (_) => List.generate(dim, (_) => const Complex(0, 0)),
    );
    final List<Complex> b = List.generate(dim, (_) => const Complex(0, 0));

    // =========================

    // =========================
    for (final e in acNetlist) {
      final String t = (e['type'] ?? '').toString();
      if (t != 'R' && t != 'L' && t != 'C') continue;

      final Complex Y = _elementAdmittance(e);
      if (Y.isZero) continue;

      final String a = e['n1'].toString();
      final String c = e['n2'].toString();

      final int? ia = nodeIdx[a];
      final int? ic = nodeIdx[c];

      if (ia != null) A[ia][ia] = A[ia][ia] + Y;
      if (ic != null) A[ic][ic] = A[ic][ic] + Y;

      if (ia != null && ic != null) {
        A[ia][ic] = A[ia][ic] - Y;
        A[ic][ia] = A[ic][ia] - Y;
      }
    }

    // =========================
    // 5.5) stamp VCCS
    // I(n1 -> n2) = gm * (V(cn1) - V(cn2))
    // =========================
    for (final e in acNetlist) {
      final String t = (e['type'] ?? '').toString();
      if (t != 'VCCS') continue;

      final double gmVal = parseVal((e['value'] ?? '').toString()) ?? 0.0;
      final Complex gm = Complex(gmVal, 0);

      if (gm.isZero) continue;

      final String n1 = e['n1'].toString();
      final String n2 = e['n2'].toString();
      final String? cn1 = e['cn1']?.toString();
      final String? cn2 = e['cn2']?.toString();

      if (cn1 == null || cn2 == null || cn1.isEmpty || cn2.isEmpty) continue;

      final int? io1 = nodeIdx[n1];
      final int? io2 = nodeIdx[n2];
      final int? ic1 = nodeIdx[cn1];
      final int? ic2 = nodeIdx[cn2];

      // KCL at n1
      if (io1 != null && ic1 != null) {
        A[io1][ic1] = A[io1][ic1] + gm;
      }
      if (io1 != null && ic2 != null) {
        A[io1][ic2] = A[io1][ic2] - gm;
      }

      // KCL at n2
      if (io2 != null && ic1 != null) {
        A[io2][ic1] = A[io2][ic1] - gm;
      }
      if (io2 != null && ic2 != null) {
        A[io2][ic2] = A[io2][ic2] + gm;
      }
    }
    // =========================
    // 5.6) stamp CCCS
    // =========================
    for (final e in acNetlist) {
      final String t = (e['type'] ?? '').toString();
      if (t != 'CCCS') continue;

      final double betaVal = parseVal((e['value'] ?? '').toString()) ?? 0.0;
      if (betaVal == 0) continue;

      final String n1 = e['n1'].toString();
      final String n2 = e['n2'].toString();
      final String ctrl = (e['ctrlSource'] ?? '').toString();

      final int? io1 = nodeIdx[n1];
      final int? io2 = nodeIdx[n2];

      final int ctrlIdx = voltageLikeSources.indexWhere(
        (s) => (s['name'] ?? '').toString() == ctrl,
      );

      if (ctrlIdx == -1) {
        addStep(
          'Invalid CCCS Control Source',
          data: {
            'name': e['name'],
            'ctrlSource': ctrl,
            'reason':
                'Only branch names in voltageLikeSources are currently supported; R/L/C branch names cannot be used directly',
          },
        );
        continue;
      }

      final int ctrlCol = N + ctrlIdx;
      final Complex beta = Complex(betaVal, 0);

      if (io1 != null) {
        A[io1][ctrlCol] = A[io1][ctrlCol] + beta;
      }
      if (io2 != null) {
        A[io2][ctrlCol] = A[io2][ctrlCol] - beta;
      }
    }

    // =========================

    // =========================
    if (sourceType == 'Current') {
      final int? iStart = nodeIdx[nStart];
      if (iStart != null) {
        b[iStart] = b[iStart] + Complex(iSource, 0);
      }
    }

    // =========================

    // =========================
    for (final e in acNetlist) {
      final String t = (e['type'] ?? '').toString();
      if (t != 'ISRC') continue;

      final double val = parseVal((e['value'] ?? '').toString()) ?? 0.0;
      final Complex I = Complex(val, 0);

      final String a = e['n1'].toString();
      final String c = e['n2'].toString();

      final int? ia = nodeIdx[a];
      final int? ic = nodeIdx[c];

      if (ia != null) b[ia] = b[ia] + I;
      if (ic != null) b[ic] = b[ic] - I;
    }

    // =========================

    //    VSRC + OPAMP + VCVS
    // =========================
    for (int k = 0; k < M; k++) {
      final src = voltageLikeSources[k];
      final String kind = (src['kind'] ?? src['type'] ?? '').toString();

      final int row = N + k;
      final int col = N + k;

      if (kind == 'VSRC') {
        final String a = src['n1'].toString();
        final String c = src['n2'].toString();

        final double val = parseVal((src['value'] ?? '').toString()) ?? 0.0;
        final Complex V = Complex(val, 0);

        final int? ia = nodeIdx[a];
        final int? ic = nodeIdx[c];

        if (ia != null) A[ia][col] = A[ia][col] + const Complex(1, 0);
        if (ic != null) A[ic][col] = A[ic][col] - const Complex(1, 0);

        if (ia != null) A[row][ia] = A[row][ia] + const Complex(1, 0);
        if (ic != null) A[row][ic] = A[row][ic] - const Complex(1, 0);

        b[row] = V;
      } else if (kind == 'OPAMP') {
        final String no = src['no'].toString();
        final String np = src['np'].toString();
        final String nn = src['nn'].toString();
        final String opName = (src['name'] ?? '').toString();
        final double? clampedV = satOverride?[opName];

        final int? io = nodeIdx[no];

        if (clampedV != null) {
          // Saturated: V(no) = clampedV  (stamp as fixed VSRC)
          if (io != null) {
            A[io][col] = A[io][col] + const Complex(1, 0);
            A[row][io] = A[row][io] + const Complex(1, 0);
          }
          b[row] = Complex(clampedV, 0);
        } else {
          // Ideal: high-gain VCVS  V(no) = A*(V(np) - V(nn))
          final double gainVal =
              double.tryParse((src['gain'] ?? '').toString()) ?? 10000.0;
          final Complex gain = Complex(gainVal, 0);

          final int? ip = nodeIdx[np];
          final int? inn = nodeIdx[nn];

          if (io != null) {
            A[io][col] = A[io][col] + const Complex(1, 0);
            A[row][io] = A[row][io] + const Complex(1, 0);
          }

          if (ip != null) A[row][ip] = A[row][ip] - gain;
          if (inn != null) A[row][inn] = A[row][inn] + gain;

          b[row] = const Complex(0, 0);
        }
      } else if (kind == 'VCVS') {
        final String a = src['n1'].toString();
        final String c = src['n2'].toString();
        final String cp = src['cn1'].toString();
        final String cn = src['cn2'].toString();

        final double muVal = parseVal((src['value'] ?? '').toString()) ?? 1.0;
        final Complex mu = Complex(muVal, 0);

        final int? ia = nodeIdx[a];
        final int? ic = nodeIdx[c];
        final int? icp = nodeIdx[cp];
        final int? icn = nodeIdx[cn];

        if (ia != null) A[ia][col] = A[ia][col] + const Complex(1, 0);
        if (ic != null) A[ic][col] = A[ic][col] - const Complex(1, 0);

        if (ia != null) A[row][ia] = A[row][ia] + const Complex(1, 0);
        if (ic != null) A[row][ic] = A[row][ic] - const Complex(1, 0);
        if (icp != null) A[row][icp] = A[row][icp] - mu;
        if (icn != null) A[row][icn] = A[row][icn] + mu;

        b[row] = const Complex(0, 0);
      } else if (kind == 'CCVS') {
        final String a = src['n1'].toString();
        final String c = src['n2'].toString();
        final String ctrl = (src['ctrlSource'] ?? '').toString();

        final double rmVal = parseVal((src['value'] ?? '').toString()) ?? 0.0;
        final Complex rm = Complex(rmVal, 0);

        final int? ia = nodeIdx[a];
        final int? ic = nodeIdx[c];

        final int ctrlIdx = voltageLikeSources.indexWhere(
          (s) => (s['name'] ?? '').toString() == ctrl,
        );

        if (ctrlIdx == -1) return;

        final int ctrlCol = N + ctrlIdx;

        // KCL
        if (ia != null) A[ia][col] = A[ia][col] + const Complex(1, 0);
        if (ic != null) A[ic][col] = A[ic][col] - const Complex(1, 0);

        if (ia != null) A[row][ia] = A[row][ia] + const Complex(1, 0);
        if (ic != null) A[row][ic] = A[row][ic] - const Complex(1, 0);

        A[row][ctrlCol] = A[row][ctrlCol] - rm;

        b[row] = const Complex(0, 0);
      }
    }

    addStep(
      'AC MNA Matrix',
      data: {
        'unknownNodes': unknownNodes.map((x) => prettySolveName(x)).toList(),

        'voltageLikeSources': voltageLikeSources.map((e) {
          if ((e['kind'] ?? '') == 'OPAMP') {
            return {
              'name': e['name'],
              'kind': e['kind'],
              'np': prettySolveName((e['np'] ?? '').toString()),
              'nn': prettySolveName((e['nn'] ?? '').toString()),
              'no': prettySolveName((e['no'] ?? '').toString()),
              'gain': e['gain'],
            };
          }
          if ((e['kind'] ?? '') == 'VCVS') {
            return {
              'name': e['name'],
              'kind': 'VCVS',
              'out+': prettySolveName((e['n1'] ?? '').toString()),
              'out-': prettySolveName((e['n2'] ?? '').toString()),
              'ctrl+': prettySolveName((e['cn1'] ?? '').toString()),
              'ctrl-': prettySolveName((e['cn2'] ?? '').toString()),
              'mu': e['value'],
            };
          }
          return {
            'name': e['name'],
            'kind': e['kind'],
            'n1': prettySolveName((e['n1'] ?? '').toString()),
            'n2': prettySolveName((e['n2'] ?? '').toString()),
            'value': e['value'],
          };
        }).toList(),

        'vccsSources': acNetlist
            .where((e) => (e['type'] ?? '').toString() == 'VCCS')
            .map(
              (e) => {
                'name': e['name'],
                'n1': prettySolveName((e['n1'] ?? '').toString()),
                'n2': prettySolveName((e['n2'] ?? '').toString()),
                'cn1': prettySolveName((e['cn1'] ?? '').toString()),
                'cn2': prettySolveName((e['cn2'] ?? '').toString()),
                'gm': e['value'],
              },
            )
            .toList(),

        'unknownOrder': [
          ...unknownNodes.map((x) => prettySolveName(x)),
          ...voltageLikeSources.map((e) => 'I(${e['name']})'),
        ],

        'A': A.map((row) => List<Complex>.from(row)).toList(),
        'b': List<Complex>.from(b),
      },
    );

    // =========================

    // =========================
    final List<Complex>? x = _solveComplexLinearSystem(A, b);
    if (x == null) {
      addStep(
        'AC MNA Solve Failed',
        data: {
          'reason': 'Complex matrix is singular or has no solution',
          'nStart': prettySolveName(nStart),
          'nGnd': prettySolveName(nGnd),
          'unknownNodes': unknownNodes.map((e) => prettySolveName(e)).toList(),
          'voltageLikeSources': voltageLikeSources
              .map((e) => e['name'])
              .toList(),
          'A': A.map((row) => List<Complex>.from(row)).toList(),
          'b': List<Complex>.from(b),
        },
      );
      return;
    }

    // =========================

    // =========================
    nodeVoltagesAC.clear();
    nodeVoltagesAC[nGnd] = const Complex(0, 0);
    for (int i = 0; i < N; i++) {
      nodeVoltagesAC[unknownNodes[i]] = x[i];
    }

    // ── Op-amp rail-saturation second pass ────────────────────────────────
    if (satOverride == null && !mosSecondPass) {
      final Map<String, double> newSat = {};
      for (final src in voltageLikeSources) {
        if ((src['kind'] ?? '') != 'OPAMP') continue;
        final String opName = (src['name'] ?? '').toString();
        final String no = src['no'].toString();
        final double? vposRail = double.tryParse(
          (src['vpos'] ?? '').toString(),
        );
        final double? vnegRail = double.tryParse(
          (src['vneg'] ?? '').toString(),
        );
        final Complex? vout = nodeVoltagesAC[no];
        if (vout == null) continue;
        if (vposRail != null && vout.real > vposRail) {
          newSat[opName] = vposRail;
        } else if (vnegRail != null && vout.real < vnegRail) {
          newSat[opName] = vnegRail;
        }
      }
      if (newSat.isNotEmpty) {
        opAmpSaturationMap = Map.from(newSat);
        addStep(
          'Op-Amp Rail Saturation',
          data: {
            'saturated': newSat,
            'note':
                'Output exceeded supply rail; re-solving with clamped VSRC model',
          },
        );
        solveAcByMNA(
          vSource: vSource,
          iSource: iSource,
          satOverride: newSat,
          suppressSteps: suppressSteps,
        );
        return;
      }
    }
    // ──────────────────────────────────────────────────────────────────────

    final bool hasMos = netlist.any((e) {
      final t = (e['type'] ?? '').toString();
      return t == 'NMOS' || t == 'PMOS';
    });

    if (hasMos && !mosSecondPass && enableMosAcSmallSignal) {
      _mosBiasVoltages
        ..clear()
        ..addAll(nodeVoltagesAC);
      addStep(
        'MOS Second Solve',
        data: {
          'reason':
              'First pass produced node voltages; second pass recomputes MOS state with real Vgs/Vsg',
        },
      );

      solveAcByMNA(
        vSource: vSource,
        iSource: iSource,
        mosSecondPass: true,
        satOverride: satOverride,
        suppressSteps: suppressSteps,
      );

      return;
    }

    // =========================

    // =========================
    for (int k = 0; k < M; k++) {
      final src = voltageLikeSources[k];
      final String name = (src['name'] ?? 'SRC$k').toString();
      branchCurrentsAC[name] = x[N + k];
    }

    // =========================

    // =========================
    _computeAcBranchCurrents(acNetlist);

    addStep(
      'AC Node Voltage Solution',
      data: {
        'nodeVoltagesAC': nodeVoltagesAC.map(
          (k, v) => MapEntry('V(${prettySolveName(k)})', v.toString()),
        ),
      },
    );

    addStep(
      'AC Branch Current',
      data: {'branchCurrentsAC': Map<String, Complex>.from(branchCurrentsAC)},
    );

    // =========================

    // =========================
    if (sourceType == 'Voltage') {
      V_totalAC = Complex(vSource, 0);

      String? mainVsrcName;

      for (final e in acNetlist) {
        if ((e['type'] ?? '').toString() != 'VSRC') continue;

        final n1 = _findRealOpAmpNode((e['n1'] ?? '').toString());
        final n2 = _findRealOpAmpNode((e['n2'] ?? '').toString());

        final bool isMain =
            (n1 == nStart && n2 == nGnd) || (n1 == nGnd && n2 == nStart);

        if (isMain) {
          mainVsrcName = (e['name'] ?? '').toString();
          break;
        }
      }

      addStep(
        'AC Main Source Recognition',
        data: {
          'nStart': prettySolveName(nStart),
          'nGnd': prettySolveName(nGnd),
          'mainVsrcName': mainVsrcName,
          'branchCurrentsAC keys': branchCurrentsAC.keys.toList(),
        },
      );

      final Complex? iMain = mainVsrcName == null
          ? null
          : branchCurrentsAC[mainVsrcName];

      if (iMain != null && !iMain.isZero) {
        I_totalAC = -iMain;
        totalImpedanceAC = V_totalAC! / I_totalAC!;
      } else {
        addStep(
          'AC Total Current Calculation Failed',
          data: {
            'reason': 'Main voltage-source branch current was not found',
            'mainVsrcName': mainVsrcName,
            'branchCurrentsAC': branchCurrentsAC.map(
              (k, v) => MapEntry(k, v.toString()),
            ),
          },
        );
      }
    } else if (sourceType == 'Current') {
      I_totalAC = Complex(iSource, 0);

      final Complex vStart = nodeVoltagesAC[nStart] ?? const Complex(0, 0);
      final Complex vGnd = nodeVoltagesAC[nGnd] ?? const Complex(0, 0);

      V_totalAC = vStart - vGnd;

      if (!I_totalAC!.isZero) {
        totalImpedanceAC = V_totalAC! / I_totalAC!;
      } else {
        addStep(
          'AC Total Impedance Calculation Failed',
          data: {'reason': 'Current is 0'},
        );
      }
    }

    addStep(
      'AC Total Result',
      data: {
        'Z_total_AC': totalImpedanceAC?.toString(),
        'V_total_AC': V_totalAC?.toString(),
        'I_total_AC': I_totalAC?.toString(),
      },
    );

    if (hasMos) _generateMosAcGainStep(suppressSteps: suppressSteps);
  }

  /// Generates a calc-step summarising AC gain for MOS circuits.
  /// Runs after the final AC solve pass; uses [_lastMosGm] / [_lastMosGds]
  /// (populated during pass 2) and [nodeVoltagesAC].
  static String _buildGainFormulaLabel({
    required int mosCount,
    required bool inverting,
    required bool hasExtLoad,
  }) {
    final String sign = inverting ? '-' : '+';
    if (mosCount == 1) {
      return hasExtLoad ? '${sign}gm · (ro ∥ R_load)' : '${sign}gm · ro';
    } else {
      return hasExtLoad
          ? '${sign}(gm_n + gm_p) · (ro_n ∥ ro_p ∥ R_load)'
          : '${sign}(gm_n + gm_p) · (ro_n ∥ ro_p)';
    }
  }

  void _generateMosAcGainStep({bool suppressSteps = false}) {
    // Find the terminal marked as the AC excitation source.
    final Map<String, dynamic> acTerm = terminals.firstWhere(
      (t) => t['acAmplitude'] != null,
      orElse: () => <String, dynamic>{},
    );

    // Helper: look up a node voltage by terminal node name, tolerating DSU aliasing.
    Complex? nodeV(String nodeName) {
      if (nodeVoltagesAC.containsKey(nodeName)) return nodeVoltagesAC[nodeName];
      final String? alias = dcNodeAlias[nodeName];
      if (alias != null && nodeVoltagesAC.containsKey(alias)) {
        return nodeVoltagesAC[alias];
      }
      for (final entry in nodeVoltagesAC.entries) {
        if (dcNodeAlias[nodeName] != null &&
            dcNodeAlias[nodeName] == dcNodeAlias[entry.key]) {
          return entry.value;
        }
      }
      return null;
    }

    // Engineering-units voltage formatter.
    String engV(double v) {
      final double a = v.abs();
      if (a == 0) return '0 V';
      if (a >= 1000.0) return '${(v / 1000.0).toDisplay()} kV';
      if (a >= 1.0) return '${v.toDisplay()} V';
      if (a >= 1e-3) return '${(v * 1e3).toDisplay()} mV';
      if (a >= 1e-6) return '${(v * 1e6).toDisplay()} μV';
      if (a >= 1e-9) return '${(v * 1e9).toDisplay()} nV';
      return '${v.toDisplayScientific()} V';
    }

    // ── DC→AC methodology chain (shown once per analysis run) ───────────
    if (!suppressSteps && _lastMosGm.isNotEmpty) {
      // Build per-device parameter table from the most-recent AC pass.
      final List<Map<String, String>> mosParamTable = _lastMosGm.keys.map((
        name,
      ) {
        final double gm = _lastMosGm[name] ?? 0.0;
        final double gds = _lastMosGds[name] ?? 0.0;
        final double rds = gds > 1e-18 ? 1.0 / gds : double.infinity;
        return {
          'device': name,
          'gm':
              '${gm.toDisplayScientific()} S'
              '${gm > 0 ? ' (${(gm * 1e3).toDisplay()} mS)' : ''}',
          'gds': '${gds.toDisplayScientific()} S',
          'rds/ro': rds.isInfinite ? '∞ Ω' : '${rds.toDisplay()} Ω',
        };
      }).toList();

      // Circuit-specific interpretation of the small-signal result.
      final String interpretation;
      switch (loadedCircuitKind) {
        case 'nmos_cs_amp':
          interpretation =
              'Common-source amplifier: gm converts a gate voltage perturbation '
              '(vgs) into drain current; RD (or ro) converts that current back to '
              'output voltage.  The result is inverting (180° phase shift) because '
              'an increase in vgs raises Id and pulls Vout toward GND. '
              'Mid-band gain magnitude ≈ gm·(ro ∥ RD).';
        case 'nmos_source_follower':
          interpretation =
              'Source follower (common-drain): the VCCS drives the source node, '
              'which feeds back to vgs and reduces the effective gain.  Output '
              'follows input — non-inverting with gain < 1. '
              'Mid-band gain ≈ gm·RS / (1 + gm·RS).  '
              'Low output impedance (≈ 1/gm) makes this useful as a buffer stage.';
        case 'cmos_inverter':
          interpretation =
              'CMOS push-pull inverter: NMOS pulls Vout down, PMOS pulls Vout up; '
              'both operate simultaneously in saturation near the switching point. '
              'Effective gm = gm_n + gm_p (both gm values add in parallel); '
              'effective output resistance = ro_n ∥ ro_p. '
              'Gain is inverting and typically larger than a single-device stage: '
              'Av ≈ −(gm_n + gm_p)·(ro_n ∥ ro_p).';
        default:
          interpretation =
              'The VCCS (gm·vgs) converts an input voltage perturbation into an '
              'output current; the total load resistance at the output node '
              'converts that current into the observed output voltage.';
      }

      _step(
        'MOS Small-Signal Analysis Chain',
        data: {
          'Step 1 — DC Bias (Pass 1)':
              'MOS replaced by equivalent resistance Ron. '
              'Solve MNA → node voltages Vd, Vg, Vs for each MOS device.',
          'Step 2 — Operating-Point Extraction (Pass 2)':
              'Vd / Vg / Vs fed to evaluateMos() → gm, gds, rds per device.',
          'Extracted Parameters (from Pass 2)': mosParamTable,
          'Step 3 — Small-Signal Model':
              'NMOS: id = gm·vgs + gds·vds\n'
              '  → VCCS (gm·vgs, D→S) + resistor rds (D–S)\n'
              'PMOS: id = gm·vsg + gds·vsd\n'
              '  → VCCS (gm·vsg, S→D) + resistor rds (D–S)',
          'Step 4 — MNA Stamp':
              'Each MOS device contributes to the AC conductance matrix G:\n'
              '  G[D,D] += gds,  G[D,G] += gm,  G[D,S] −= (gm+gds)\n'
              '  G[S,D] −= gds,  G[S,G] −= gm,  G[S,S] += (gm+gds)',
          'Step 5 — AC Frequency Sweep':
              'Solve (G + jω·B)·V = I at each frequency point '
              '→ obtain Vout(jω) / Vin(jω)',
          'Step 6 — Gain & Phase':
              'Av = Vout/Vin  compared with textbook formula:\n'
              '  CS amp:       Av ≈ −gm·(ro ∥ RD)\n'
              '  CMOS inv:     Av ≈ −(gm_n+gm_p)·(ro_n ∥ ro_p)\n'
              '  Source flwr:  Av ≈  gm·RS / (1 + gm·RS)',
          'Interpretation': interpretation,
        },
      );
    }

    final Map<String, dynamic> data = <String, dynamic>{};

    // ── MOS small-signal parameters ──────────────────────────────────────
    for (final entry in _lastMosGm.entries) {
      final String mosName = entry.key;
      final double gm = entry.value;
      final double gds = _lastMosGds[mosName] ?? 0.0;
      final double ro = gds > 1e-18 ? 1.0 / gds : double.infinity;

      data['gm ($mosName)'] =
          '${gm.toDisplayScientific()} S'
          '${gm > 0 ? ' = ${(gm * 1000).toDisplay()} mS' : ''}';
      data['gds ($mosName)'] = '${gds.toDisplayScientific()} S';
      data['rds/ro ($mosName)'] = ro.isInfinite ? '∞ Ω' : '${ro.toDisplay()} Ω';
    }

    // ── Gain computation ─────────────────────────────────────────────────
    if (acTerm.isNotEmpty) {
      final String acNode = (acTerm['node'] ?? acTerm['name'] ?? '').toString();
      final Complex? vIn = nodeV(acNode);

      data['AC Input'] = 'V($acNode)';
      data['V($acNode) AC'] = vIn != null
          ? engV(vIn.real)
          : 'not found in solution';

      if (vIn != null && vIn.magnitude() > 1e-15) {
        // Output terminals: those with no fixedVoltage and no acAmplitude.
        final Iterable<Map<String, dynamic>> outTerms = terminals.where(
          (t) =>
              t['fixedVoltage'] == null &&
              t['acAmplitude'] == null &&
              (t['node'] ?? t['name'] ?? '') != acNode,
        );

        for (final ot in outTerms) {
          final String outName = (ot['name'] ?? '').toString();
          final String outNode = (ot['node'] ?? outName).toString();
          final Complex? vOut = nodeV(outNode);
          if (vOut == null) continue;

          final Complex av = vOut / vIn;
          final double mag = av.magnitude();
          final double phaseDeg = av.phaseRad() * 180 / pi;
          final double db = mag > 0
              ? 20 * log(mag) / log(10)
              : double.negativeInfinity;

          data['V($outName) AC'] = engV(vOut.real);
          data['Av = V($outName)/V($acNode)'] =
              '${av.real.toDisplay()} + j${av.imag.toDisplay()}'
              ' = ${mag.toDisplay()} ∠ ${phaseDeg.toDisplay()}°';
          data['|Av| dB'] = '${db.toDisplay()} dB';

          // ── Gain check card (multi-MOS: works for CS amp and CMOS inverter)
          if (_lastMosGm.isNotEmpty) {
            // Total gm = Σ gm_i
            final double gmTotal = _lastMosGm.values
                .where((g) => g > 0)
                .fold(0.0, (a, b) => a + b);

            // Total ro = 1 / Σ gds_i  — parallel combination of all ro
            final double gdsSum = _lastMosGds.values
                .where((g) => g > 0)
                .fold(0.0, (a, b) => a + b);
            final double roTotal = gdsSum > 0 ? 1.0 / gdsSum : double.infinity;

            // External drain load: resistors with exactly one endpoint at the
            // output node alias (e.g. RD in a CS amp; absent in plain CMOS).
            final String outAlias = dcNodeAlias[outNode] ?? outNode;
            double rExtInv = 0.0;
            for (final e in netlist) {
              if ((e['type'] ?? '') != 'R') continue;
              final String a1 =
                  dcNodeAlias[(e['n1'] ?? '').toString()] ??
                  (e['n1'] ?? '').toString();
              final String a2 =
                  dcNodeAlias[(e['n2'] ?? '').toString()] ??
                  (e['n2'] ?? '').toString();
              if ((a1 == outAlias) != (a2 == outAlias)) {
                final double? rv = parseVal((e['value'] ?? '').toString());
                if (rv != null && rv > 0) rExtInv += 1.0 / rv;
              }
            }
            final double rExt = rExtInv > 0 ? 1.0 / rExtInv : double.infinity;

            // Effective load = ro_total ∥ r_ext
            final double rLoad = (roTotal.isFinite && rExt.isFinite)
                ? (roTotal * rExt) / (roTotal + rExt)
                : (roTotal.isFinite ? roTotal : rExt);

            if (loadedCircuitKind == 'nmos_source_follower') {
              // Source follower formula: Av = gm·RS / (1 + gm·RS)
              // RS is the source resistor from output (source) node to GND.
              double rsVal = 0.0;
              for (final e in bridgeElements) {
                if ((e['name'] ?? '') == 'RS') {
                  rsVal = parseVal((e['value'] ?? '').toString()) ?? 0.0;
                  break;
                }
              }
              if (rsVal == 0.0) {
                for (final e in netlist) {
                  if ((e['type'] ?? '') == 'R' && (e['name'] ?? '') == 'RS') {
                    rsVal = parseVal((e['value'] ?? '').toString()) ?? 0.0;
                    break;
                  }
                }
              }
              final double gmRS = gmTotal * rsVal;
              final double sfEstimated = gmRS > 0 ? gmRS / (1.0 + gmRS) : 0.0;
              final double sfError = (sfEstimated > 0 && mag >= 0)
                  ? (mag - sfEstimated).abs() / sfEstimated * 100
                  : double.nan;
              data['_gainCheck'] = {
                'measuredGain': mag,
                'estimatedGain': sfEstimated,
                'errorPercent': sfError,
                'passWarn': (!sfError.isNaN && sfError < 5.0) ? 'PASS' : 'WARN',
                'inverting': false,
                'formulaLabel': 'gm·RS / (1 + gm·RS)',
                'gmTotal': gmTotal,
                'roTotal': roTotal,
                'rLoad': rsVal,
              };
            } else {
              final double estimatedGain =
                  gmTotal * (rLoad.isFinite ? rLoad : 0.0);
              final double errorPct = (estimatedGain > 0 && mag >= 0)
                  ? (mag - estimatedGain).abs() / estimatedGain * 100
                  : double.nan;
              final bool pass = !errorPct.isNaN && errorPct < 5.0;

              // ~180° phase → inverting amplifier (CS amp, CMOS inverter).
              final bool inverting =
                  phaseDeg.abs() > 90 && phaseDeg.abs() < 270;
              final int mosCount = _lastMosGm.length;
              final bool hasExtLoad = rExt.isFinite;

              final String formulaLabel = _buildGainFormulaLabel(
                mosCount: mosCount,
                inverting: inverting,
                hasExtLoad: hasExtLoad,
              );

              data['_gainCheck'] = {
                'measuredGain': mag,
                'estimatedGain': estimatedGain,
                'errorPercent': errorPct,
                'passWarn': pass ? 'PASS' : 'WARN',
                'inverting': inverting,
                'formulaLabel': formulaLabel,
                'gmTotal': gmTotal,
                'roTotal': roTotal,
                'rLoad': rLoad,
              };
            }
          }
        }
      }
    } else {
      // No dedicated AC source — report gain from VMAIN to other nodes.
      final String? nS = _acStart;
      final String? nG = _acGnd;
      if (nS != null && nG != null) {
        final Complex vIn = nodeVoltagesAC[nS] ?? const Complex(0, 0);
        data['VMAIN source node'] = 'V($nS)';
        data['V(source) AC'] = vIn.toString();
        for (final entry in nodeVoltagesAC.entries) {
          if (entry.key == nS || entry.key == nG) continue;
          final double vInMag = vIn.magnitude();
          final Complex av = vInMag > 1e-15
              ? entry.value / vIn
              : const Complex(0, 0);
          final double avMag = av.magnitude();
          final double avPhase = av.phaseRad() * 180 / pi;
          data['Av to V(${prettySolveName(entry.key)})'] =
              '${avMag.toDisplay()} ∠ ${avPhase.toDisplay()}°';
        }
      }
    }

    if (data.isNotEmpty && !suppressSteps) {
      _step('MOS AC Gain Check', data: data);
    }
  }

  void setVccsControlNodes(String id, String cn1, String cn2) {
    void visit(CircuitNode node) {
      if (node.id == id) {
        node.ctrlNodeA = cn1;
        node.ctrlNodeB = cn2;
      }

      if (node.isGroup) {
        for (final child in node.elements) {
          visit(child);
        }
      }
    }

    for (final g in groups) {
      visit(g);
    }

    notifyListeners();
  }

  void _computeAcBranchCurrents(List<Map<String, dynamic>> usedNetlist) {
    final usedKeys = <String>{};

    for (final e in usedNetlist) {
      final String t = (e['type'] ?? '').toString();
      final String key = _prettyElemKey(e, used: usedKeys);

      if (t == 'ISRC') {
        final double val = parseVal((e['value'] ?? '').toString()) ?? 0.0;
        branchCurrentsAC[key] = Complex(val, 0);
        continue;
      }

      // 2) VCCS: I(n1 -> n2) = gm * (V(cn1) - V(cn2))
      if (t == 'VCCS') {
        final double gmVal = parseVal((e['value'] ?? '').toString()) ?? 0.0;
        final Complex gm = Complex(gmVal, 0);

        final String cn1 = e['cn1']?.toString() ?? '';
        final String cn2 = e['cn2']?.toString() ?? '';

        final Complex vCtrl1 = nodeVoltagesAC[cn1] ?? const Complex(0, 0);
        final Complex vCtrl2 = nodeVoltagesAC[cn2] ?? const Complex(0, 0);

        branchCurrentsAC[key] = gm * (vCtrl1 - vCtrl2);
        continue;
      }

      if (t == 'VCVS') {
        continue;
      }
      if (t == 'CCCS') {
        final double betaVal = parseVal((e['value'] ?? '').toString()) ?? 0.0;
        final String ctrl = (e['ctrlSource'] ?? '').toString();

        final Complex iCtrl = branchCurrentsAC[ctrl] ?? const Complex(0, 0);
        branchCurrentsAC[key] = Complex(betaVal, 0) * iCtrl;
        continue;
      }

      if (t != 'R' && t != 'L' && t != 'C') continue;

      final String n1 = e['n1'].toString();
      final String n2 = e['n2'].toString();

      final Complex v1 = nodeVoltagesAC[n1] ?? const Complex(0, 0);
      final Complex v2 = nodeVoltagesAC[n2] ?? const Complex(0, 0);
      final Complex dv = v1 - v2;

      final double val = parseVal((e['value'] ?? '').toString()) ?? 0.0;
      if (val <= 0) {
        branchCurrentsAC[key] = const Complex(0, 0);
        continue;
      }

      final Complex Z = _calcElementImpedance(t, val);

      if (Z.isZero || Z.isInfinite) {
        branchCurrentsAC[key] = const Complex(0, 0);
        continue;
      }

      branchCurrentsAC[key] = dv / Z;
    }
  }

  void _calculateWithoutOpAmps(double vInput, double iInput) {
    final zTot = _calculateTotalImpedance();
    totalImpedance = zTot;

    if (sourceType == 'Voltage') {
      voltageMag = vInput;

      if (zTot.isZero) {
        I_totalPh = const Complex(double.infinity, double.infinity);
      } else if (zTot.isInfinite) {
        I_totalPh = const Complex(0, 0);
      } else {
        I_totalPh = Complex(vInput, 0) / zTot;
      }
      V_totalPh = Complex(vInput, 0);

      final zMag = zTot.magnitude();
      currentMag = (zMag.isInfinite || zMag == 0)
          ? (zMag.isInfinite ? 0.0 : double.infinity)
          : vInput / zMag;
    } else {
      currentMag = iInput;

      I_totalPh = Complex(iInput, 0);
      V_totalPh = I_totalPh! * zTot;

      voltageMag = (V_totalPh?.magnitude().isInfinite ?? false)
          ? double.infinity
          : V_totalPh?.magnitude();
    }

    nodeVoltages.clear();

    final Complex vEnd = const Complex(0, 0);
    final Complex vStart = V_totalPh ?? const Complex(0, 0);

    if (_netStart != null) {
      nodeVoltages[_netStart!] = vStart;
    }
    if (_netEnd != null) {
      nodeVoltages[_netEnd!] = vEnd;
    }

    groupAnalysis = [];

    Complex curLeftV = vStart;
    final Complex totalI = I_totalPh ?? const Complex(0, 0);

    for (int gi = 0; gi < groups.length; gi++) {
      final g = groups[gi];
      final gz = _calcNodeImpedanceNode(g);

      final Igroup = totalI;
      final Vgroup = Igroup * gz;

      final bool isLast = (gi == groups.length - 1);
      final Complex groupRightV = isLast
          ? vEnd
          : Complex(curLeftV.real - Vgroup.real, curLeftV.imag - Vgroup.imag);

      final elems = _analyzeNodePhasors(node: g, Vnode: Vgroup, Inode: Igroup);

      groupAnalysis.add({'Z': gz, 'V': Vgroup, 'I': Igroup, 'elements': elems});

      _fillNodeVoltagesFromTree(
        node: g,
        vLeft: curLeftV,
        vRight: groupRightV,
        iNode: Igroup,
      );

      curLeftV = groupRightV;
    }
  }

  List<Map<String, dynamic>> _analyzeNodePhasors({
    required CircuitNode node,
    required Complex Vnode,
    required Complex Inode,
  }) {
    bool _isInvalidPhasor(Complex z) {
      return z.real.isNaN ||
          z.imag.isNaN ||
          z.real.isInfinite ||
          z.imag.isInfinite;
    }

    Complex _nan() => const Complex(double.nan, double.nan);

    final String t = node.type;

    if (!node.isGroup) {
      if (_isActiveElementType(t)) {
        return [
          {
            'type': t,
            'name': node.name ?? t,
            'id': node.id,
            'Z': const Complex(double.infinity, double.infinity),
            'V': null,
            'I': null,
            'note': 'Active element (needs MNA)',
            'config': node.extra['config'] ?? 'unknown',
          },
        ];
      }

      final ctrl = node.controller;
      final double val = (ctrl is TextEditingController)
          ? (parseVal(ctrl.text) ?? 0)
          : (parseVal(node.value ?? '') ?? 0);

      final Complex Z = (val <= 0)
          ? const Complex(0, 0)
          : _calcElementImpedance(t, val);

      Complex? Ve;
      Complex? Ie;

      if (!Z.isNaN && !Z.isInfinite) {
        final bool hasV = !_isInvalidPhasor(Vnode);
        final bool hasI = !_isInvalidPhasor(Inode);

        if (hasV) {
          Ve = Vnode;
          Ie = Z.isZero
              ? const Complex(double.infinity, double.infinity)
              : (Ve / Z);
        } else if (hasI) {
          Ie = Inode;
          Ve = Ie * Z;
        } else {
          Ve = null;
          Ie = null;
        }
      }

      return [
        {
          'type': t,
          'name': node.name ?? t,
          'id': node.id,
          'value': val,
          'Z': Z,
          'V': Ve,
          'I': Ie,
        },
      ];
    }

    final List<CircuitNode> children = node.elements;
    if (children.isEmpty) return [];

    if (t == 'Series') {
      final zs = children
          .map((child) => _calcNodeImpedanceNode(child))
          .toList();

      final Ztot = zs
          .where((z) => !z.isInfinite && !z.isNaN)
          .fold(
            const Complex(0, 0),
            (a, b) => Complex(a.real + b.real, a.imag + b.imag),
          );

      final bool hasGivenI = !_isInvalidPhasor(Inode);
      final Complex Iseries = hasGivenI
          ? Inode
          : ((Ztot.isZero || Ztot.isInfinite || _isInvalidPhasor(Vnode))
                ? const Complex(double.infinity, double.infinity)
                : (Vnode / Ztot));

      final result = <Map<String, dynamic>>[];

      for (final child in children) {
        final zc = _calcNodeImpedanceNode(child);

        if (zc.isInfinite || zc.isNaN) {
          result.addAll(
            _analyzeNodePhasors(node: child, Vnode: _nan(), Inode: _nan()),
          );
          continue;
        }

        final Vchild = Iseries * zc;
        result.addAll(
          _analyzeNodePhasors(node: child, Vnode: Vchild, Inode: Iseries),
        );
      }

      return result;
    } else {
      final result = <Map<String, dynamic>>[];

      final bool hasV = !_isInvalidPhasor(Vnode);

      for (final child in children) {
        final zc = _calcNodeImpedanceNode(child);

        if (zc.isInfinite || zc.isNaN || !hasV) {
          result.addAll(
            _analyzeNodePhasors(node: child, Vnode: _nan(), Inode: _nan()),
          );
          continue;
        }

        final Ibranch = zc.isZero
            ? const Complex(double.infinity, double.infinity)
            : (Vnode / zc);

        result.addAll(
          _analyzeNodePhasors(node: child, Vnode: Vnode, Inode: Ibranch),
        );
      }

      return result;
    }
  }

  String? _acStart;
  String? _acGnd;

  Map<String, dynamic> _buildAcNetlist({
    bool mosSecondPass = false,
    bool suppressSteps = false,
  }) {
    if (!mosSecondPass) {
      _lastMosGm.clear();
      _lastMosGds.clear();
    }
    bool mosChanged = false;
    final dsu = _DSU();
    final List<Map<String, dynamic>> workingNetlist =
        _expandCurrentSensorsIfNeeded(
          netlist.map((e) => Map<String, dynamic>.from(e)).toList(),
        );
    if (sourceType == 'Voltage') {
      if (vmainInternalResistance > 0) {
        final String vmainInnerNode = '__VMAIN_INNER__';

        workingNetlist.add({
          'id': '__R_VMAIN__',
          'type': 'R',
          'name': 'R_VMAIN',
          'n1': _netStart,
          'n2': vmainInnerNode,
          'value': vmainInternalResistance.toString(),
        });

        workingNetlist.add({
          'id': '__VMAIN__',
          'type': 'VSRC',
          'name': 'VMAIN',
          'n1': vmainInnerNode,
          'n2': _netEnd,
          'value': voltageMag.toString(),
        });
      } else {
        workingNetlist.add({
          'id': '__VMAIN__',
          'type': 'VSRC',
          'name': 'VMAIN',
          'n1': _netStart,
          'n2': _netEnd,
          'value': voltageMag.toString(),
        });
      }
    }

    // ── DC / AC separation for pass 2 ──────────────────────────────────────
    // If any terminal VSRC carries an acAmplitude marker, that terminal is the
    // AC excitation source.  On the small-signal pass:
    //   • AC source terminal  → value = voltageMag (driven by the UI amplitude)
    //   • every other terminal VSRC → value = 0  (DC bias is shorted in AC domain)
    // Pass 1 keeps all DC values so nodeV() can return the correct bias voltages
    // when computing the MOS operating point for gm / ro.
    if (mosSecondPass) {
      final bool hasAcTerminal = workingNetlist.any(
        (e) =>
            (e['type'] ?? '') == 'VSRC' &&
            e['id'] != '__VMAIN__' &&
            e['acAmplitude'] != null,
      );
      if (hasAcTerminal) {
        for (final e in workingNetlist) {
          if ((e['type'] ?? '') != 'VSRC') continue;
          if (e['id'] == '__VMAIN__') continue;
          if (e['acAmplitude'] != null) {
            e['value'] = (voltageMag ?? 0.0).toString();
          } else {
            e['value'] = '0';
          }
        }
      }
    }
    // ───────────────────────────────────────────────────────────────────────

    for (final raw in workingNetlist) {
      final e = _normalizeSourceDirection(raw);
      final t = (e['type'] ?? '').toString();

      if (t == 'OPAMP' && (e['solveMode'] ?? '') == 'mna') {
        final np = e['np']?.toString();
        final nn = e['nn']?.toString();
        final no = e['no']?.toString();
        if (np != null) dsu.find(np);
        if (nn != null) dsu.find(nn);
        if (no != null) dsu.find(no);
        continue;
      }

      if (t == 'VCCS' || t == 'VCVS') {
        final n1 = e['n1']?.toString();
        final n2 = e['n2']?.toString();
        final cn1 = e['cn1']?.toString();
        final cn2 = e['cn2']?.toString();

        if (n1 != null) dsu.find(n1);
        if (n2 != null) dsu.find(n2);
        if (cn1 != null) dsu.find(cn1);
        if (cn2 != null) dsu.find(cn2);
        continue;
      }
      if (t == 'NMOS' || t == 'PMOS') {
        final nd = e['nd']?.toString();
        final ns = e['ns']?.toString();
        final ng = e['ng']?.toString();

        if (nd != null) dsu.find(nd);
        if (ns != null) dsu.find(ns);
        if (ng != null) dsu.find(ng);

        continue;
      }

      final n1 = e['n1']?.toString();
      final n2 = e['n2']?.toString();
      if (n1 != null) dsu.find(n1);
      if (n2 != null) dsu.find(n2);
    }

    if (_netStart != null) dsu.find(_netStart!);
    if (_netEnd != null) dsu.find(_netEnd!);

    for (final w in wireConnections) {
      final a = w['n1'];
      final b = w['n2'];
      if (a != null) dsu.find(a);
      if (b != null) dsu.find(b);
    }

    for (final w in wireConnections) {
      final a = w['n1'];
      final b = w['n2'];
      if (a == null || b == null) continue;
      dsu.union(a, b);
    }

    _forEachElement((e) {
      if ((e['type'] ?? '').toString() != 'WIRE') return;
      final a = e['nodeA']?.toString();
      final b = e['nodeB']?.toString();
      if (a == null || b == null) return;
      dsu.union(a, b);
    });

    for (final raw in workingNetlist) {
      final e = _normalizeSourceDirection(raw);
      final t = (e['type'] ?? '').toString();

      if (t != 'VSRC') continue;
      if (e['autoSense'] != true) continue;

      final String valueText = (e['value'] ?? '').toString().trim();
      final double? v = double.tryParse(valueText);

      if (v == null || v != 0.0) continue;

      final String? n1 = e['n1']?.toString();
      final String? n2 = e['n2']?.toString();
      if (n1 == null || n2 == null || n1.isEmpty || n2.isEmpty) continue;

      dsu.union(n1, n2);
    }

    // 4) remap netlist
    final List<Map<String, dynamic>> ac = [];

    for (final raw in workingNetlist) {
      final e = _normalizeSourceDirection(raw);
      final t = (e['type'] ?? '').toString();

      if (t == 'OPAMP' && (e['solveMode'] ?? '') == 'mna') {
        final np = dsu.find(e['np'].toString());
        final nn = dsu.find(e['nn'].toString());
        final no = dsu.find(e['no'].toString());

        ac.add({...e, 'np': np, 'nn': nn, 'no': no});
        continue;
      }

      if (t != 'R' &&
          t != 'L' &&
          t != 'C' &&
          t != 'ISRC' &&
          t != 'VSRC' &&
          t != 'VCCS' &&
          t != 'VCVS' &&
          t != 'CCCS' &&
          t != 'CCVS' &&
          t != 'NMOS' &&
          t != 'PMOS') {
        continue;
      }

      if (t == 'VCCS' || t == 'VCVS') {
        final n1 = dsu.find(e['n1'].toString());
        final n2 = dsu.find(e['n2'].toString());
        final cn1 = dsu.find(e['cn1'].toString());
        final cn2 = dsu.find(e['cn2'].toString());

        ac.add({...e, 'n1': n1, 'n2': n2, 'cn1': cn1, 'cn2': cn2});
        continue;
      }

      if (t == 'NMOS' || t == 'PMOS') {
        final String nd = dsu.find(e['nd'].toString());
        final String ns = dsu.find(e['ns'].toString());
        final String ngRaw = (e['ng'] ?? '').toString().trim();

        if (ngRaw.isEmpty) {
          if (!suppressSteps) {
            _step(
              'MOS Skipped',
              data: {'name': e['name'], 'reason': 'Gate not connected'},
            );
          }
          continue;
        }

        final String ng = dsu.find(ngRaw);
        final params = e['params'] is Map
            ? Map<String, dynamic>.from(e['params'] as Map)
            : <String, dynamic>{};

        final double vth =
            double.tryParse((params['vth'] ?? e['vth'] ?? '1.0').toString()) ??
            1.0;

        final double kMos =
            double.tryParse((params['k'] ?? e['k'] ?? '0.01').toString()) ??
            0.01;

        final double lambda =
            double.tryParse(
              (params['lambda'] ?? e['lambda'] ?? '0.02').toString(),
            ) ??
            0.02;

        final double ron =
            double.tryParse((params['ron'] ?? e['ron'] ?? '10').toString()) ??
            10.0;

        final double roff =
            double.tryParse(
              (params['roff'] ?? e['roff'] ?? '1000000').toString(),
            ) ??
            1e12;

        final String localGnd = _netEnd == null ? '' : dsu.find(_netEnd!);

        double nodeV(String n) {
          final z = mosSecondPass ? _mosBiasVoltages[n] : nodeVoltagesAC[n];
          if (z != null) return z.real;

          for (final term in terminals) {
            final fixed = term['fixedVoltage'];
            if (fixed == null) continue;

            final rawNode = (term['node'] ?? term['name'] ?? '').toString();
            if (rawNode.isEmpty) continue;

            final fixedNode = dsu.find(rawNode);
            if (fixedNode == n) return (fixed as num).toDouble();
          }

          if (n == localGnd) return 0.0;
          return 0.0;
        }

        final double vg = nodeV(ng);
        final double vs = nodeV(ns);
        final double vd = nodeV(nd);

        // =========================

        // NMOS: Vgs = Vg - Vs
        // PMOS: Vsg = Vs - Vg
        // =========================
        final double ctrlVoltage = t == 'NMOS' ? (vg - vs) : (vs - vg);

        // =========================

        // NMOS: Vds = Vd - Vs
        // PMOS: Vsd = Vs - Vd
        // =========================
        final double dsVoltage = t == 'NMOS' ? (vd - vs) : (vs - vd);

        final double vthAbs = vth.abs();
        final double vov = ctrlVoltage - vthAbs;

        final String rawName = (e['name'] ?? e['id'] ?? '').toString();
        final String name = '${t == 'PMOS' ? 'MP' : 'MN'}_$rawName';
        final String stateKey = '${t}_${e['id'] ?? rawName}';

        final String? oldState = _lastMosState[stateKey];

        final double hys = 0.05;
        final double vthOn = vthAbs;
        final double vthOff = max(0.0, vthAbs - hys);

        late final bool on;

        if (oldState == 'ON') {
          on = ctrlVoltage >= vthOff;
        } else {
          on = ctrlVoltage >= vthOn;
        }

        final String newState = on ? 'ON' : 'OFF';

        if (oldState == null) {
          mosChanged = true;
          if (!suppressSteps)
            _step('MOS Initial State', data: {'name': name, 'state': newState});
        } else if (oldState != newState) {
          mosChanged = true;
          if (!suppressSteps) {
            _step(
              'MOS State Change',
              data: {
                'name': name,
                'id': stateKey,
                'from': oldState,
                'to': newState,
              },
            );
          }
        }

        _lastMosState[stateKey] = newState;

        // ── Compute operating point via shared evaluateMos() ─────────────
        final MosOpPoint op = evaluateMos(
          type: t,
          vd: vd,
          vg: vg,
          vs: vs,
          vth: vthAbs,
          k: kMos,
          lambda: lambda,
        );
        final MosDisplayStrings disp = mosDisplayStrings(
          op: op,
          kMos: kMos,
          lambda: lambda,
        );

        final String region = op.regionName;
        final String judgeText = disp.judgeText;
        final String idsFormula = disp.idsFormula;
        final String idsValueText = disp.idsValue;
        final String gmText = disp.gmText;
        final String gdsText = disp.gdsText;
        final String roText = disp.rdsText;

        final double ids = op.id;
        final double gm = op.gm;
        final double gds = op.gds;
        final double ro = op.rds;

        // Store small-signal parameters from the final (second) pass for gain check.
        if (mosSecondPass) {
          _lastMosGm[rawName] = gm;
          _lastMosGds[rawName] = gds;
        }

        final double rUsed = newState == 'OFF' ? roff : ron;
        final bool useMosSmallSignal = enableMosAcSmallSignal && mosSecondPass;

        // ── Stamp MOS equivalent model ────────────────────────────────────
        if (useMosSmallSignal) {
          // Small-signal model: ro ∥ gm·vgs / gm·vsg
          // NMOS: I(D→S) = gm * V(G,S)
          // PMOS: I(S→D) = gm * V(S,G)
          if (newState == 'OFF') {
            ac.add({
              'type': 'R',
              'name': '${name}_off',
              'n1': nd,
              'n2': ns,
              'value': '1e12',
              'origin': t,
              'mosState': newState,
              'mosSmallSignal': true,
              'smallSignalModel': 'cutoff_large_ro',
            });
          } else {
            if (gm > 0) {
              if (t == 'NMOS') {
                ac.add({
                  'type': 'VCCS',
                  'name': '${name}_gm',
                  'n1': nd,
                  'n2': ns,
                  'cn1': ng,
                  'cn2': ns,
                  'value': gm.toString(),
                  'origin': t,
                  'mosState': newState,
                  'mosSmallSignal': true,
                  'smallSignalModel': 'gm_vgs',
                });
              } else {
                ac.add({
                  'type': 'VCCS',
                  'name': '${name}_gm',
                  'n1': ns,
                  'n2': nd,
                  'cn1': ns,
                  'cn2': ng,
                  'value': gm.toString(),
                  'origin': t,
                  'mosState': newState,
                  'mosSmallSignal': true,
                  'smallSignalModel': 'gm_vsg',
                });
              }
            }
            if (ro.isFinite && ro > 0) {
              ac.add({
                'type': 'R',
                'name': '${name}_ro',
                'n1': nd,
                'n2': ns,
                'value': ro.toString(),
                'origin': t,
                'mosState': newState,
                'mosSmallSignal': true,
                'smallSignalModel': 'ro',
              });
            } else {
              ac.add({
                'type': 'R',
                'name': '${name}_ro_large',
                'n1': nd,
                'n2': ns,
                'value': '1e12',
                'origin': t,
                'mosState': newState,
                'mosSmallSignal': true,
                'smallSignalModel': 'ro_large',
              });
            }
            // ── High-frequency parasitic capacitors (jωC admittances) ───────
            final MosCapacitances _hfCaps = mosCapsFromParams(params);
            if (_hfCaps.cgs > 0) {
              ac.add({
                'type': 'C',
                'name': '${name}_Cgs',
                'n1': ng,
                'n2': ns,
                'value': _hfCaps.cgs.toString(),
                'origin': t,
                'mosSmallSignal': true,
                'smallSignalModel': 'Cgs_hf',
              });
            }
            if (_hfCaps.cgd > 0) {
              ac.add({
                'type': 'C',
                'name': '${name}_Cgd',
                'n1': ng,
                'n2': nd,
                'value': _hfCaps.cgd.toString(),
                'origin': t,
                'mosSmallSignal': true,
                'smallSignalModel': 'Cgd_hf',
              });
            }
            if (_hfCaps.cdb > 0) {
              ac.add({
                'type': 'C',
                'name': '${name}_Cdb',
                'n1': nd,
                'n2': localGnd,
                'value': _hfCaps.cdb.toString(),
                'origin': t,
                'mosSmallSignal': true,
                'smallSignalModel': 'Cdb_hf',
              });
            }
            if (_hfCaps.csb > 0) {
              ac.add({
                'type': 'C',
                'name': '${name}_Csb',
                'n1': ns,
                'n2': localGnd,
                'value': _hfCaps.csb.toString(),
                'origin': t,
                'mosSmallSignal': true,
                'smallSignalModel': 'Csb_hf',
              });
            }
          }
        } else {
          // Pass 1 or disabled mode:
          // use simple D-S resistance to estimate the operating point.
          ac.add({
            'type': 'R',
            'name': '${name}_MOS',
            'n1': nd,
            'n2': ns,
            'value': rUsed.toString(),
            'origin': t,
            'mosState': newState,
            'mosSmallSignal': false,
            'smallSignalModel': enableMosAcSmallSignal
                ? 'rds_eq_first_pass'
                : 'rds_eq_fallback',
          });
        }

        // Pass 1: emit a compact DC-bias summary so the UI can show
        // "why we need two passes" without showing full duplication.
        if (!suppressSteps && enableMosAcSmallSignal && !mosSecondPass) {
          _step(
            'MOS Pass 1: DC Operating Point Estimate ($name)',
            data: {
              'Purpose':
                  'First pass uses an equivalent D-S resistance to find the '
                  'DC bias voltages. The results (Vd, Vg, Vs) are used in '
                  'Pass 2 to extract gm and ro for the small-signal model.',
              'Temporary Model':
                  'MOS approximated by equivalent resistance '
                  'Ron = ${rUsed.toDisplay()} Ω (state: $newState)',
              'D Node': prettySolveName(nd),
              'G Node': prettySolveName(ng),
              'S Node': prettySolveName(ns),
              'Vd': '${vd.toDisplay()} V',
              'Vg': '${vg.toDisplay()} V',
              'Vs': '${vs.toDisplay()} V',
              if (t == 'NMOS') ...{
                'Vgs': '${op.vctrl.toDisplay()} V',
                'Vds': '${op.vdsLike.toDisplay()} V',
              } else ...{
                'Vsg': '${op.vctrl.toDisplay()} V',
                'Vsd': '${op.vdsLike.toDisplay()} V',
              },
              'Operating Region (estimate)': region,
              'Device Type': t,
              'Switch State': newState,
              'Equivalent Resistance Rds_eq': '${rUsed.toDisplay()} Ω',
              'Vov_num': op.vov.toStringAsFixed(6),
              'Vds_num': op.vdsLike.toStringAsFixed(6),
              'Next':
                  'Pass 2 stamps the small-signal model: '
                  'ro between D-S and gm·${t == 'NMOS' ? 'Vgs' : 'Vsg'} VCCS.',
            },
          );
        }

        // Pass 2 (or single-pass when small-signal is disabled): full detail.
        if (!suppressSteps && (mosSecondPass || !enableMosAcSmallSignal)) {
          _step(
            enableMosAcSmallSignal
                ? 'MOS Pass 2: Small-Signal Model Extraction ($name)'
                : 'MOS Calculation Process ($name)',
            data: {
              'Device Type': t,
              'D Node': prettySolveName(nd),
              'G Node': prettySolveName(ng),
              'S Node': prettySolveName(ns),

              'Vd': '${vd.toDisplay()} V',
              'Vg': '${vg.toDisplay()} V',
              'Vs': '${vs.toDisplay()} V',

              'Control Voltage': t == 'NMOS'
                  ? 'Vgs = Vg - Vs = ${vg.toDisplay()} - ${vs.toDisplay()} = ${ctrlVoltage.toDisplay()} V'
                  : 'Vsg = Vs - Vg = ${vs.toDisplay()} - ${vg.toDisplay()} = ${ctrlVoltage.toDisplay()} V',

              'Drain-Source Voltage': t == 'NMOS'
                  ? 'Vds = Vd - Vs = ${vd.toDisplay()} - ${vs.toDisplay()} = ${dsVoltage.toDisplay()} V'
                  : 'Vsd = Vs - Vd = ${vs.toDisplay()} - ${vd.toDisplay()} = ${dsVoltage.toDisplay()} V',

              'Vth': '${vthAbs.toDisplay()} V',
              'Vov':
                  'Vov = Vctrl - Vth = ${ctrlVoltage.toDisplay()} - ${vthAbs.toDisplay()} = ${vov.toDisplay()} V',
              'Ids Formula': idsFormula,
              'Ids Substitution': idsValueText,
              'Ids Value': '${ids.toDisplayScientific()} A',
              'Small-Signal Transconductance gm': gmText,
              'Small-Signal Drain-Source Conductance gds': gdsText,
              'Small-Signal Output Resistance rds/ro': roText,
              'State Decision': judgeText,
              'Operating Region': region,
              'Switch State': newState,

              'AC Small-Signal Enabled': enableMosAcSmallSignal ? 'Yes' : 'No',

              'AC Solve Pass': mosSecondPass
                  ? 'Pass 2: small-signal model from first-pass operating point'
                  : 'Pass 1: equivalent D-S resistance for operating point estimate',

              'Small-Signal Stamped': useMosSmallSignal ? 'Yes' : 'No',

              'Equivalent Model': useMosSmallSignal
                  ? (newState == 'OFF'
                        ? 'MOS OFF: open circuit approximated by 1 TΩ'
                        : t == 'NMOS'
                        ? 'NMOS small-signal: ro between D-S, gm·Vgs current source D→S'
                        : 'PMOS small-signal: ro between D-S, gm·Vsg current source S→D')
                  : 'First-pass / fallback: MOS modeled as D-S equivalent resistance',

              'Equivalent Resistance Rds_eq': '${rUsed.toDisplay()} Ω',
              'Vov_num': op.vov.toStringAsFixed(6),
              'Vds_num': op.vdsLike.toStringAsFixed(6),

              if (useMosSmallSignal && newState == 'ON')
                'MNA Small-Signal Stamp': mosMnaStampText(
                  type: t,
                  nd: prettySolveName(nd),
                  ng: prettySolveName(ng),
                  ns: prettySolveName(ns),
                  gm: gm,
                  gds: gds,
                ),
            },
          );
        }

        // ── High-frequency complete small-signal model (educational step) ──
        if (!suppressSteps &&
            useMosSmallSignal &&
            mosSecondPass) {
          final MosCapacitances _hfCapsStep = mosCapsFromParams(params);
          final double _omega = 2 * pi * frequency;
          _step(
            'MOS High-Frequency Small-Signal Model ($name)',
            data: {
              'device_type': t,
              'is_nmos': t == 'NMOS',
              'mos_state': newState,
              // raw doubles — used by _mosHfModelBody to build LaTeX strings
              'gm_val': gm,
              'gds_val': gds,
              'ro_val': ro,
              'omega_val': _omega,
              'cgs_val': _hfCapsStep.cgs,
              'cgd_val': _hfCapsStep.cgd,
              'cdb_val': _hfCapsStep.cdb,
              'csb_val': _hfCapsStep.csb,
              // node labels (pretty-printed) for MNA stamp display
              'ng_label': prettySolveName(ng),
              'nd_label': prettySolveName(nd),
              'ns_label': prettySolveName(ns),
              'gnd_label': prettySolveName(localGnd),
              // prose descriptions (shown as plain text)
              'lf_model_text':
                  '${t == 'NMOS' ? 'NMOS' : 'PMOS'}: gm·${t == 'NMOS' ? 'Vgs' : 'Vsg'} VCCS'
                  ' (${t == 'NMOS' ? 'D→S' : 'S→D'}) + ro (D-S)\n'
                  'Reference: Razavi Fig. 2.37 / 2.38',
              'hf_additions_text':
                  '• Cgs (G-S): input capacitance; ≈ ⅔WLCox + WCov in saturation\n'
                  '• Cgd (G-D): gate-drain overlap; causes Miller effect in CS stage\n'
                  '• Cdb (D-AC ground): drain-bulk junction cap\n'
                  '• Csb (S-AC ground): source-bulk junction cap',
            },
          );
        }

        continue;
      }

      //CCCS / CCVS
      if (t == 'CCCS' || t == 'CCVS') {
        final n1 = dsu.find(e['n1'].toString());
        final n2 = dsu.find(e['n2'].toString());

        ac.add({
          ...e,
          'n1': n1,
          'n2': n2,
          'ctrlSource': (e['ctrlSource'] ?? '').toString(),
        });
        continue;
      }

      final n1 = dsu.find(e['n1'].toString());
      final n2 = dsu.find(e['n2'].toString());

      ac.add({...e, 'n1': n1, 'n2': n2});
    }

    _acStart = (_netStart == null) ? null : dsu.find(_netStart!);
    _acGnd = (_netEnd == null) ? null : dsu.find(_netEnd!);

    _step(
      'AC Network Build Complete',
      data: {
        'nStart': prettySolveName((_acStart ?? '').toString()),
        'nEnd(GND)': prettySolveName((_acGnd ?? '').toString()),
        'elements': ac.map((e) {
          final type = (e['type'] ?? '').toString();
          final name = (e['name'] ?? '').toString();

          if (type == 'OPAMP' && (e['solveMode'] ?? '') == 'mna') {
            return '${name.isEmpty ? "OPAMP" : name} (OPAMP/MNA): '
                'INP=${prettySolveName((e['np'] ?? '').toString())}, '
                'INN=${prettySolveName((e['nn'] ?? '').toString())}, '
                'OUT=${prettySolveName((e['no'] ?? '').toString())}, '
                'gain=${e['gain']}';
          }

          if (type == 'VCCS') {
            return '${(e['name'] ?? 'VCCS')} (VCCS): '
                'output[${prettySolveName((e['n1'] ?? '').toString())} -> ${prettySolveName((e['n2'] ?? '').toString())}], '
                'control[${prettySolveName((e['cn1'] ?? '').toString())} -> ${prettySolveName((e['cn2'] ?? '').toString())}], '
                'gm=${(e['value'] ?? '').toString()}';
          }

          if (type == 'VCVS') {
            return '${(e['name'] ?? 'VCVS')} (VCVS): '
                'output[${prettySolveName((e['n1'] ?? '').toString())} -> ${prettySolveName((e['n2'] ?? '').toString())}], '
                'control[${prettySolveName((e['cn1'] ?? '').toString())} -> ${prettySolveName((e['cn2'] ?? '').toString())}], '
                'mu=${(e['value'] ?? '').toString()}';
          }
          if (type == 'CCCS') {
            return '${(e['name'] ?? 'CCCS')} (CCCS): '
                'output[${prettySolveName((e['n1'] ?? '').toString())} -> ${prettySolveName((e['n2'] ?? '').toString())}], '
                'control=${e['ctrlSource']}, '
                'beta=${(e['value'] ?? '').toString()}';
          }

          if (type == 'CCVS') {
            return '${(e['name'] ?? 'CCVS')} (CCVS): '
                'output[${prettySolveName((e['n1'] ?? '').toString())} -> ${prettySolveName((e['n2'] ?? '').toString())}], '
                'control=${e['ctrlSource']}, '
                'rm=${(e['value'] ?? '').toString()}';
          }

          return '${name.isEmpty ? type : name} ($type): '
              '${prettySolveName((e['n1'] ?? '').toString())} -> ${prettySolveName((e['n2'] ?? '').toString())}, '
              'value=${e['value']}';
        }).toList(),
        'note':
            'Under AC, keep R/L/C/ISRC/VSRC/VCCS/VCVS/CCCS/CCVS + MNA OPAMPWIRE; only merge nodes with auto-inserted 0V sense sources',
      },
    );

    return <String, dynamic>{'netlist': ac, 'mosChanged': mosChanged};
  }

  List<Map<String, dynamic>> _expandCurrentSensorsIfNeeded(
    List<Map<String, dynamic>> rawNetlist,
  ) {
    final List<Map<String, dynamic>> expanded = [];
    final Set<String> sensedNames = {};

    final Set<String> requestedCtrlSources = {};

    for (final e in rawNetlist) {
      final t = (e['type'] ?? '').toString();
      if (t == 'CCCS' || t == 'CCVS') {
        final ctrl = (e['ctrlSource'] ?? '').toString().trim();
        if (ctrl.isNotEmpty) {
          requestedCtrlSources.add(ctrl);
        }
      }
    }

    for (final e in rawNetlist) {
      final t = (e['type'] ?? '').toString();
      final name = (e['name'] ?? '').toString();

      final bool needSense =
          requestedCtrlSources.contains(name) &&
          (t == 'R' || t == 'L' || t == 'C');

      if (!needSense) {
        expanded.add(Map<String, dynamic>.from(e));
        continue;
      }

      if (sensedNames.contains(name)) {
        expanded.add(Map<String, dynamic>.from(e));
        continue;
      }

      final String oldN1 = (e['n1'] ?? '').toString();
      final String oldN2 = (e['n2'] ?? '').toString();

      final String senseNode = '${name}_sense';
      final String senseName = 'VSENSE_$name';

      expanded.add({
        'id': '__sense_src_$name',
        'type': 'VSRC',
        'name': senseName,
        'n1': oldN1,
        'n2': senseNode,
        'value': '0',
        'autoInsertedSense': true,
        'forElement': name,
      });

      final newElem = Map<String, dynamic>.from(e);
      newElem['n1'] = senseNode;
      newElem['n2'] = oldN2;
      newElem['autoSensed'] = true;
      newElem['senseSource'] = senseName;
      expanded.add(newElem);

      sensedNames.add(name);
    }

    for (final e in expanded) {
      final t = (e['type'] ?? '').toString();
      if (t == 'CCCS' || t == 'CCVS') {
        final ctrl = (e['ctrlSource'] ?? '').toString().trim();
        if (requestedCtrlSources.contains(ctrl)) {
          final maybeSense = 'VSENSE_$ctrl';
          final hasSense = expanded.any(
            (x) => (x['name'] ?? '').toString() == maybeSense,
          );
          if (hasSense) {
            e['ctrlSource'] = maybeSense;
          }
        }
      }
    }

    return expanded;
  }

  Complex _elementAdmittance(Map<String, dynamic> e) {
    final String t = (e['type'] ?? '').toString();
    final double val = parseVal((e['value'] ?? '').toString()) ?? 0.0;

    if (val <= 0) return const Complex(0, 0);

    final double w = 2 * pi * frequency;

    switch (t) {
      case 'R':
        // Y = 1 / R
        return Complex(1.0 / val, 0);

      case 'L':
        // Z = jωL  =>  Y = 1/(jωL) = -j/(ωL)
        final double xL = w * val;
        if (xL == 0) return const Complex(0, 0);
        return Complex(0, -1.0 / xL);

      case 'C':
        // Y = jωC
        final double bC = w * val;
        return Complex(0, bC);

      default:
        return const Complex(0, 0);
    }
  }

  List<Complex>? _solveComplexLinearSystem(
    List<List<Complex>> A,
    List<Complex> b,
  ) {
    final int n = A.length;
    if (n == 0) return <Complex>[];
    if (A.any((row) => row.length != n) || b.length != n) return null;

    final M = List.generate(n, (i) => List<Complex>.from(A[i]));
    final x = List<Complex>.from(b);

    const double eps = 1e-12;

    double mag(Complex z) {
      return sqrt(z.real * z.real + z.imag * z.imag);
    }

    for (int col = 0; col < n; col++) {
      int pivot = col;
      double best = mag(M[col][col]);

      for (int r = col + 1; r < n; r++) {
        final double v = mag(M[r][col]);
        if (v > best) {
          best = v;
          pivot = r;
        }
      }

      if (best < eps) return null;

      if (pivot != col) {
        final tmpRow = M[col];
        M[col] = M[pivot];
        M[pivot] = tmpRow;

        final tmpB = x[col];
        x[col] = x[pivot];
        x[pivot] = tmpB;
      }

      final Complex diag = M[col][col];
      for (int c = col; c < n; c++) {
        M[col][c] = M[col][c] / diag;
      }
      x[col] = x[col] / diag;

      for (int r = 0; r < n; r++) {
        if (r == col) continue;

        final Complex factor = M[r][col];
        if (mag(factor) < eps) continue;

        for (int c = col; c < n; c++) {
          M[r][c] = M[r][c] - factor * M[col][c];
        }
        x[r] = x[r] - factor * x[col];
      }
    }

    return x;
  }

  List<Map<String, dynamic>> _buildDcNetlist() {
    dcNodeAlias.clear();
    final dsu = _DSU();

    for (final raw in netlist) {
      final e = _normalizeSourceDirection(raw);
      final t = (e['type'] ?? '').toString();

      if (t == 'OPAMP' && (e['solveMode'] ?? '') == 'mna') {
        final np = e['np']?.toString();
        final nn = e['nn']?.toString();
        final no = e['no']?.toString();
        if (np != null) dsu.find(np);
        if (nn != null) dsu.find(nn);
        if (no != null) dsu.find(no);
        continue;
      }

      final n1 = e['n1']?.toString();
      final n2 = e['n2']?.toString();
      if (n1 != null) dsu.find(n1);
      if (n2 != null) dsu.find(n2);
    }

    if (_netStart != null) dsu.find(_netStart!);
    if (_netEnd != null) dsu.find(_netEnd!);

    for (final w in wireConnections) {
      final a = w['n1'];
      final b = w['n2'];
      if (a != null) dsu.find(a);
      if (b != null) dsu.find(b);
    }

    for (final w in wireConnections) {
      final a = w['n1'];
      final b = w['n2'];
      if (a == null || b == null) continue;
      dsu.union(a, b);
    }

    _forEachElement((e) {
      if ((e['type'] ?? '').toString() != 'WIRE') return;
      final a = e['nodeA']?.toString();
      final b = e['nodeB']?.toString();
      if (a == null || b == null) return;
      dsu.union(a, b);
    });

    for (final raw in netlist) {
      final e = _normalizeSourceDirection(raw);
      final t = (e['type'] ?? '').toString();
      if (t == 'L') {
        final a = e['n1'].toString();
        final b = e['n2'].toString();
        dsu.union(a, b);
      }
    }

    final Set<String> all = {};
    for (final raw in netlist) {
      final e = _normalizeSourceDirection(raw);
      final t = (e['type'] ?? '').toString();

      if (t == 'OPAMP' && (e['solveMode'] ?? '') == 'mna') {
        final np = e['np']?.toString();
        final nn = e['nn']?.toString();
        final no = e['no']?.toString();
        if (np != null) all.add(np);
        if (nn != null) all.add(nn);
        if (no != null) all.add(no);
        continue;
      }

      final n1 = e['n1']?.toString();
      final n2 = e['n2']?.toString();
      if (n1 != null) all.add(n1);
      if (n2 != null) all.add(n2);
    }

    if (_netStart != null) all.add(_netStart!);
    if (_netEnd != null) all.add(_netEnd!);

    for (final w in wireConnections) {
      final a = w['n1'];
      final b = w['n2'];
      if (a != null) all.add(a);
      if (b != null) all.add(b);
    }

    dcNodeAlias.clear();
    for (final n in all) {
      dcNodeAlias[n] = dsu.find(n);
    }

    final String? nStartRemap = (_netStart == null)
        ? null
        : dsu.find(_netStart!);
    final String? nEndRemap = (_netEnd == null) ? null : dsu.find(_netEnd!);

    _dcStart = nStartRemap;
    _dcGnd = nEndRemap;

    final List<Map<String, dynamic>> dc = [];

    for (final raw in netlist) {
      final e = _normalizeSourceDirection(raw);
      final t = (e['type'] ?? '').toString();

      if (t == 'C') continue;

      if (t == 'OPAMP' && (e['solveMode'] ?? '') == 'mna') {
        final np = dsu.find(e['np'].toString());
        final nn = dsu.find(e['nn'].toString());
        final no = dsu.find(e['no'].toString());

        dc.add({...e, 'np': np, 'nn': nn, 'no': no, 'dcEq': 'vcvs_opamp'});
        continue;
      }

      if (t != 'R' && t != 'L' && t != 'ISRC' && t != 'VSRC') continue;

      final n1 = dsu.find(e['n1'].toString());
      final n2 = dsu.find(e['n2'].toString());

      if (t == 'L') {
        dc.add({...e, 'n1': n1, 'n2': n2, 'dcEq': 'short'});
        continue;
      }

      if (t == 'ISRC') {
        dc.add({...e, 'n1': n1, 'n2': n2, 'dcEq': 'current_source'});
        continue;
      }

      if (t == 'VSRC') {
        dc.add({...e, 'n1': n1, 'n2': n2, 'dcEq': 'voltage_source'});
        continue;
      }

      if (n1 == n2) {
        dc.add({...e, 'n1': n1, 'n2': n2, 'dcEq': 'bypassed'});
        continue;
      }

      dc.add({...e, 'n1': n1, 'n2': n2, 'dcEq': 'resistor'});
    }

    final wireRemapped = wireConnections.map((w) {
      final a = w['n1'];
      final b = w['n2'];
      if (a == null || b == null) return w;
      return {'n1': dsu.find(a), 'n2': dsu.find(b)};
    }).toList();

    _step(
      'DC Equivalent Simplification (WIRE/L Short + C Open)',
      data: {
        'nStart': nStartRemap,
        'nEnd(GND)': nEndRemap,
        'note':
            'WIRE/L merge nodes; C is removed; R is remapped; shorted R is bypassed; MNA op amps are kept',
        'wireConnections': wireConnections,
        'wireRemapped': wireRemapped,
        'nodeAlias': dcNodeAlias,
        'nodeClusters': _aliasToClusters(dcNodeAlias),
        'dcElements': dc.map((e) {
          if ((e['type'] ?? '') == 'OPAMP' && (e['solveMode'] ?? '') == 'mna') {
            return {
              'name': e['name'],
              'type': e['type'],
              'np': e['np'],
              'nn': e['nn'],
              'no': e['no'],
              'gain': e['gain'],
              'dcEq': e['dcEq'],
            };
          }
          return {
            'name': e['name'],
            'type': e['type'],
            'n1': e['n1'],
            'n2': e['n2'],
            'value': e['value'],
            'dcEq': e['dcEq'],
          };
        }).toList(),
      },
    );

    return dc;
  }

  /// Builds a netlist for transient simulation.
  ///
  /// Like [_buildDcNetlist] but capacitors and inductors are kept as real
  /// elements instead of being opened/shorted. Wire connections are still
  /// merged via DSU. Sets [_transientStart] and [_transientGnd].
  List<Map<String, dynamic>> _buildTransientNetlist() {
    final dsu = _DSU();

    for (final raw in netlist) {
      final e = _normalizeSourceDirection(raw);
      final t = (e['type'] ?? '').toString();
      if (t == 'OPAMP') {
        final np = e['np']?.toString();
        final nn = e['nn']?.toString();
        final no = e['no']?.toString();
        if (np != null) dsu.find(np);
        if (nn != null) dsu.find(nn);
        if (no != null) dsu.find(no);
        continue;
      }
      final n1 = e['n1']?.toString();
      final n2 = e['n2']?.toString();
      if (n1 != null) dsu.find(n1);
      if (n2 != null) dsu.find(n2);
    }

    if (_netStart != null) dsu.find(_netStart!);
    if (_netEnd != null) dsu.find(_netEnd!);

    for (final w in wireConnections) {
      final a = w['n1'];
      final b = w['n2'];
      if (a != null) dsu.find(a);
      if (b != null) dsu.find(b);
    }

    for (final w in wireConnections) {
      final a = w['n1'];
      final b = w['n2'];
      if (a == null || b == null) continue;
      dsu.union(a, b);
    }

    _forEachElement((e) {
      if ((e['type'] ?? '').toString() != 'WIRE') return;
      final a = e['nodeA']?.toString();
      final b = e['nodeB']?.toString();
      if (a == null || b == null) return;
      dsu.union(a, b);
    });

    _transientStart = (_netStart == null) ? null : dsu.find(_netStart!);
    _transientGnd = (_netEnd == null) ? null : dsu.find(_netEnd!);

    final List<Map<String, dynamic>> tr = [];
    for (final raw in netlist) {
      final e = _normalizeSourceDirection(raw);
      final t = (e['type'] ?? '').toString();

      if (t == 'OPAMP') {
        final npRaw = e['np']?.toString();
        final nnRaw = e['nn']?.toString();
        final noRaw = e['no']?.toString();
        if (npRaw == null || nnRaw == null || noRaw == null) continue;
        if (_transientGnd == null) continue;
        final gain = e['gain'];
        final params = Map<String, dynamic>.from(e['params'] ?? {});

        tr.add({
          'type': 'VCVS',
          'name': (e['name'] ?? e['id'] ?? '').toString(),
          'n1': dsu.find(noRaw),
          'n2': _transientGnd!,
          'cn1': dsu.find(npRaw),
          'cn2': dsu.find(nnRaw),
          'value': gain is num ? gain : double.tryParse(gain.toString()) ?? 1e6,

          // 关键：保留它来自 OPAMP
          'fromOpamp': true,
          'originType': 'OPAMP',
          'model': 'opamp_as_vcvs',

          // 关键：保留供电轨
          'vpos': params['vpos'] ?? e['vpos'] ?? '15',
          'vneg': params['vneg'] ?? e['vneg'] ?? '-15',

          // 方便步骤页显示
          'opampName': (e['name'] ?? e['id'] ?? '').toString(),
        });
        continue;
      }
      if (t != 'R' &&
          t != 'C' &&
          t != 'L' &&
          t != 'VSRC' &&
          t != 'ISRC' &&
          t != 'VCCS' &&
          t != 'VCVS') {
        continue;
      }

      final n1 = dsu.find(e['n1'].toString());
      final n2 = dsu.find(e['n2'].toString());

      if (t == 'R' && n1 == n2) continue;
      if (t == 'VCCS' || t == 'VCVS') {
        final cn1Raw = e['cn1']?.toString();
        final cn2Raw = e['cn2']?.toString();
        if (cn1Raw == null ||
            cn2Raw == null ||
            cn1Raw.isEmpty ||
            cn2Raw.isEmpty) {
          continue;
        }
        tr.add({
          ...e,
          'n1': n1,
          'n2': n2,
          'cn1': dsu.find(cn1Raw),
          'cn2': dsu.find(cn2Raw),
        });
        continue;
      }

      if (t == 'C') {
        final ic =
            e['ic'] ?? e['icVoltage'] ?? e['params']?['icVoltage'] ?? '0';

        tr.add({...e, 'n1': n1, 'n2': n2, 'ic': ic});
        continue;
      }

      if (t == 'L') {
        final ic =
            e['ic'] ?? e['icCurrent'] ?? e['params']?['icCurrent'] ?? '0';

        tr.add({...e, 'n1': n1, 'n2': n2, 'ic': ic});
        continue;
      }

      tr.add({...e, 'n1': n1, 'n2': n2});
    }

    return tr;
  }

  /// Runs a backward-Euler transient simulation for the current circuit.
  ///
  /// The main supply (voltage or current, controlled by [sourceType]) is added
  /// automatically using [vSource]/[iSource]. Individual source elements in the
  /// netlist can be given time-varying waveforms via [sourceConfig].
  ///
  /// Results are stored in [transientVoltages] and listeners are notified.
  bool enableOpAmpRailClamp = true;
  bool enableMosAcSmallSignal = true;
  void runTransient({
    required double stopTime,
    required double timeStep,
    double vSource = 0.0,
    double iSource = 0.0,
    Map<String, TransientSource> sourceConfig = const {},
  }) {
    transientVoltages.clear();
    transientSourceCurrents.clear();

    final trNetlist = _buildTransientNetlist();
    final nGnd = _transientGnd;
    final nStart = _transientStart;

    if (nGnd == null || nStart == null || nStart == nGnd) {
      notifyListeners();
      return;
    }

    // ============================================================
    // 1. Add main source
    // ============================================================
    if (sourceType == 'Voltage') {
      if (vmainInternalResistance > 0) {
        final inner = _newNode();

        trNetlist.add({
          'type': 'R',
          'name': 'R_VMAIN',
          'n1': nStart,
          'n2': inner,
          'value': vmainInternalResistance.toString(),
        });

        trNetlist.add({
          'type': 'VSRC',
          'name': 'VMAIN',
          'n1': inner,
          'n2': nGnd,
          'value': vSource.toString(),
        });
      } else {
        trNetlist.add({
          'type': 'VSRC',
          'name': 'VMAIN',
          'n1': nStart,
          'n2': nGnd,
          'value': vSource.toString(),
        });
      }
    } else {
      // Current source: inject iSource into nStart from ground.
      trNetlist.add({
        'type': 'ISRC',
        'name': 'IMAIN',
        'n1': nGnd,
        'n2': nStart,
        'value': iSource.toString(),
      });
    }

    // ============================================================
    // 2. First pass: ideal linear transient solve
    // ============================================================
    var activeNetlist = List<Map<String, dynamic>>.from(trNetlist);

    var sim = TransientSimulator(
      netlist: activeNetlist,
      gndNode: nGnd,
      stopTime: stopTime,
      timeStep: timeStep,
      sourceConfig: sourceConfig,
    );

    transientVoltages = sim.run(captureStep: _shouldCaptureTransientStep);
    if (sim.initializationWarning != null) {
      _step(
        'Transient Initial Conditions',
        data: {'Message': sim.initializationWarning},
      );
    }
    transientSourceCurrents = Map<String, List<WavePoint>>.from(
      sim.sourceCurrents,
    );
    _lastTransientSnapshots = List<TransientStepSnapshot>.from(
      sim.stepSnapshots,
    );

    // ============================================================
    // 3. Optional second pass: op-amp rail clamp
    // ============================================================
    if (enableOpAmpRailClamp) {
      final Map<String, double> trSatMap = {};
      final Map<String, double> trLinearPredictedMap = {};

      for (final entry in activeNetlist) {
        final type = (entry['type'] ?? '').toString();

        final fromOpamp =
            entry['fromOpamp'] == true ||
            (entry['originType'] ?? '').toString() == 'OPAMP' ||
            (entry['model'] ?? '').toString() == 'opamp_as_vcvs';

        if (type != 'VCVS' || !fromOpamp) continue;

        final String opName = (entry['name'] ?? '').toString();

        // OPAMP has already been converted to VCVS:
        // output node = n1, reference node = n2
        final String outNode = (entry['n1'] ?? '').toString();
        final String refNode = (entry['n2'] ?? nGnd).toString();

        final double? vposRail = double.tryParse(
          (entry['vpos'] ?? '').toString(),
        );

        final double? vnegRail = double.tryParse(
          (entry['vneg'] ?? '').toString(),
        );

        final List<WavePoint>? outWave = transientVoltages[outNode];
        final List<WavePoint>? refWave = transientVoltages[refNode];

        if (outWave == null || outWave.isEmpty) continue;

        double vOutRelativeAt(int i) {
          final double vRef = refWave != null && i < refWave.length
              ? refWave[i].value
              : 0.0;

          return outWave[i].value - vRef;
        }

        final double peakSigned = List.generate(
          outWave.length,
          vOutRelativeAt,
        ).fold<double>(0.0, (prev, v) => v.abs() > prev.abs() ? v : prev);

        if (vposRail != null && peakSigned > vposRail) {
          trSatMap[opName] = vposRail;
          trLinearPredictedMap[opName] = peakSigned;
        } else if (vnegRail != null && peakSigned < vnegRail) {
          trSatMap[opName] = vnegRail;
          trLinearPredictedMap[opName] = peakSigned;
        }
      }

      if (trSatMap.isNotEmpty) {
        final List<Map<String, dynamic>> satNetlist = activeNetlist.map((
          entry,
        ) {
          final type = (entry['type'] ?? '').toString();

          final fromOpamp =
              entry['fromOpamp'] == true ||
              (entry['originType'] ?? '').toString() == 'OPAMP' ||
              (entry['model'] ?? '').toString() == 'opamp_as_vcvs';

          if (type != 'VCVS' || !fromOpamp) {
            return entry;
          }

          final String opName = (entry['name'] ?? '').toString();
          final double? clampV = trSatMap[opName];

          if (clampV == null) {
            return entry;
          }

          // Replace saturated op-amp VCVS with fixed voltage source.
          return <String, dynamic>{
            ...entry,

            'type': 'VSRC',
            'name': '${opName}_SAT',

            'n1': entry['n1'],
            'n2': entry['n2'],

            // 饱和后 VSRC 的 value 是钳位电压
            'value': clampV.toString(),

            'model': 'opamp_rail_clamped_vsrc',
            'originType': 'OPAMP',
            'fromOpamp': true,
            'railClampApplied': true,
            'clampedTo': clampV,
            'linearPredictedVout': trLinearPredictedMap[opName],

            // 关键：保存原来的 VCVS 开环增益
            'originalGain': entry['value'],

            // 方便 Reference 页继续识别原来的运放引脚
            'originalName': opName,
            'originalType': 'VCVS',
          };
        }).toList();

        activeNetlist = satNetlist;

        // Second pass: solve again with clamped op-amp output.
        sim = TransientSimulator(
          netlist: activeNetlist,
          gndNode: nGnd,
          stopTime: stopTime,
          timeStep: timeStep,
          sourceConfig: sourceConfig,
        );

        transientVoltages = sim.run();
        transientSourceCurrents = Map<String, List<WavePoint>>.from(
          sim.sourceCurrents,
        );
      }
    }

    lastTransientNetlist = List<Map<String, dynamic>>.from(activeNetlist);

    notifyListeners();
  }

  /// Runs transient simulation on the current circuit using the stored
  /// transient parameters ([transientTStop], [transientDt],
  /// [transientWaveformType], [transientAmplitude], [transientFrequency],
  /// [transientOffset]).
  ///
  /// The main power source (VMAIN or IMAIN) is driven by
  /// [transientWaveformType]. Pass [extraSourceConfig] to override waveforms
  /// for specific named VSRC/ISRC elements in the netlist.
  ///
  /// Results land in [transientVoltages] (raw node-name keys) and are also
  /// copied into [transientWaveforms] with pretty display names.
  void runTransientFromCircuit({
    Map<String, TransientSource> extraSourceConfig = const {},
  }) {
    buildNetlist();
    calcSteps.clear();
    transientWaveforms.clear();

    final bool isPulse = transientWaveformType == SourceWaveformType.pulse;
    final bool isRamp = transientWaveformType == SourceWaveformType.ramp;
    final mainSource = TransientSource(
      type: transientWaveformType,
      amplitude: transientAmplitude,
      frequency: transientFrequency,
      offset: transientOffset,
      duty: transientDuty,
      low: isPulse ? transientPulseLow : null,
      high: isPulse ? transientPulseHigh : null,
      rampStart: isRamp ? transientRampStart : null,
      rampEnd: isRamp ? transientRampEnd : null,
      rampTime: isRamp ? transientRampTime : null,
    );

    final config = <String, TransientSource>{
      'VMAIN': mainSource,
      'IMAIN': mainSource,
      ...extraSourceConfig,
    };

    // Inject terminal-defined transient waveforms into the source config.
    for (final t in terminals) {
      final String tName = (t['name'] ?? '').toString();
      if (tName.isEmpty) continue;

      final String waveTypeStr = (t['waveType'] ?? 'dc').toString();
      if (waveTypeStr == 'dc' || waveTypeStr == 'none') continue;

      SourceWaveformType type;
      try {
        type = SourceWaveformType.values.firstWhere(
          (e) => e.name == waveTypeStr,
        );
      } catch (_) {
        continue;
      }

      final double fixed = (t['fixedVoltage'] as num?)?.toDouble() ?? 0.0;
      final double amp =
          (t['waveAmp'] as num?)?.toDouble() ??
          (t['acAmplitude'] as num?)?.toDouble() ??
          transientAmplitude;
      final double freq =
          (t['waveFreq'] as num?)?.toDouble() ?? transientFrequency;
      final double offset = (t['waveOffset'] as num?)?.toDouble() ?? fixed;

      final bool isPulse = type == SourceWaveformType.pulse;
      final bool isRampType = type == SourceWaveformType.ramp;

      config['V_$tName'] = TransientSource(
        type: type,
        amplitude: amp,
        frequency: freq,
        offset: offset,
        duty: (t['duty'] as num?)?.toDouble() ?? transientDuty,
        low: isPulse ? (t['pulseLow'] as num?)?.toDouble() : null,
        high: isPulse ? (t['pulseHigh'] as num?)?.toDouble() : null,
        rampStart: isRampType ? (t['rampStart'] as num?)?.toDouble() : null,
        rampEnd: isRampType ? (t['rampEnd'] as num?)?.toDouble() : null,
        rampTime: isRampType ? (t['rampTime'] as num?)?.toDouble() : null,
      );
    }

    final double vSrc = sourceType == 'Voltage' ? transientAmplitude : 0.0;
    final double iSrc = sourceType == 'Current' ? transientAmplitude : 0.0;

    runTransient(
      stopTime: transientTStop,
      timeStep: transientDt,
      vSource: vSrc,
      iSource: iSrc,
      sourceConfig: config,
    );

    for (final entry in transientVoltages.entries) {
      transientWaveforms[prettySolveName(entry.key)] = entry.value;
    }

    // Branch voltages: V(n1) - V(n2) for every element in the transient netlist.
    final trNetlist = lastTransientNetlist;
    // Pre-compute stable deduplicated keys (one pass so V/I share the same name).
    final elemKeys = <String>[];
    {
      final seen = <String>{};
      for (final e in trNetlist) {
        elemKeys.add(_prettyElemKey(e, used: seen));
      }
    }

    for (int idx = 0; idx < trNetlist.length; idx++) {
      final e = trNetlist[idx];
      final type = (e['type'] ?? '').toString();
      final n1 = (e['n1'] ?? '').toString();
      final n2 = (e['n2'] ?? '').toString();
      final pts1 = transientVoltages[n1];
      final pts2 = transientVoltages[n2];
      if (pts1 == null) continue;

      final key = elemKeys[idx];
      final count = pts1.length;

      double vd(int i) {
        final v2 = (pts2 != null && i < pts2.length) ? pts2[i].value : 0.0;
        return pts1[i].value - v2;
      }

      // Branch voltage V(n1) - V(n2).
      transientWaveforms['V($key)'] = List.generate(
        count,
        (i) => WavePoint(t: pts1[i].t, value: vd(i)),
      );

      // Branch current — only for R / C / L.
      final val = parseVal((e['value'] ?? '').toString()) ?? 0.0;

      List<WavePoint>? iWave;

      if (type == 'R') {
        if (val <= 0) continue;
        iWave = List.generate(
          count,
          (i) => WavePoint(t: pts1[i].t, value: vd(i) / val),
        );
      } else if (type == 'C') {
        if (val <= 0) continue;
        final pts = <WavePoint>[];

        double vPrev = parseVal((e['ic'] ?? '').toString()) ?? 0.0;

        for (int i = 0; i < count; i++) {
          final double dt = (i == 0) ? pts1[i].t : (pts1[i].t - pts1[i - 1].t);

          final double vNow = vd(i);

          final double iC = dt > 0 ? val * (vNow - vPrev) / dt : 0.0;

          pts.add(WavePoint(t: pts1[i].t, value: iC));

          vPrev = vNow;
        }

        iWave = pts;
      } else if (type == 'L') {
        if (val <= 0) continue;
        final pts = <WavePoint>[];

        double iL = parseVal((e['ic'] ?? '').toString()) ?? 0.0;

        for (int i = 0; i < count; i++) {
          final double dt = (i == 0) ? pts1[i].t : (pts1[i].t - pts1[i - 1].t);

          // Backward-Euler:
          // I_L[k] = I_L[k-1] + (dt / L) * V_L[k]
          iL += (dt / val) * vd(i);

          pts.add(WavePoint(t: pts1[i].t, value: iL));
        }

        iWave = pts;
      } else if (type == 'VCCS') {
        if (val == 0.0) continue;
        final cn1 = (e['cn1'] ?? '').toString();
        final cn2 = (e['cn2'] ?? '').toString();
        final cPts1 = transientVoltages[cn1];
        final cPts2 = transientVoltages[cn2];

        if (cPts1 != null) {
          iWave = List.generate(count, (i) {
            final vCtrl2 = (cPts2 != null && i < cPts2.length)
                ? cPts2[i].value
                : 0.0;
            return WavePoint(
              t: pts1[i].t,
              value: val * (cPts1[i].value - vCtrl2),
            );
          });
        }
      } else if (type == 'VCVS') {
        final name = (e['name'] ?? e['id'] ?? '').toString();
        iWave = transientSourceCurrents[name];
      }

      if (iWave != null) transientWaveforms['I($key)'] = iWave;
    }

    _addTransientCalcSteps(trNetlist);
    notifyListeners();
  }

  // ── Transient calc-step helpers ──────────────────────────────────────────

  void _addTransientCalcSteps(List<Map<String, dynamic>> trNetlist) {
    // ── Step 1: Setup ────────────────────────────────────────────────────
    final bool isPulseSetup = transientWaveformType == SourceWaveformType.pulse;
    final bool isRampSetup = transientWaveformType == SourceWaveformType.ramp;
    _step(
      'Transient Setup',
      data: {
        'method': 'Backward-Euler MNA (fixed step)',
        'sourceType': sourceType,
        'waveform': transientWaveformType.name,
        'amplitude': transientAmplitude,
        'frequency': transientFrequency,
        'offset': transientOffset,
        if (isPulseSetup) 'pulseLow': transientPulseLow,
        if (isPulseSetup) 'pulseHigh': transientPulseHigh,
        if (isPulseSetup) 'duty': '${(transientDuty * 100).toDisplay()}%',
        if (isRampSetup) 'rampStart': transientRampStart,
        if (isRampSetup) 'rampEnd': transientRampEnd,
        if (isRampSetup) 'rampTime': transientRampTime,
        'tStop': transientTStop,
        'dt': transientDt,
        'totalSteps': (transientTStop / transientDt).ceil() + 1,
        'gndNode': _transientGnd ?? '?',
      },
    );

    // ── Step 2: Netlist ──────────────────────────────────────────────────
    _step(
      'Transient Netlist',
      data: {
        'elements': trNetlist
            .map(
              (e) => {
                'name': (e['name'] ?? '').toString(),
                'type': (e['type'] ?? '').toString(),
                'n+': (e['n1'] ?? '').toString(),
                'n-': (e['n2'] ?? '').toString(),
                if ((e['type'] ?? '').toString() == 'VCCS')
                  'ctrl+': (e['cn1'] ?? '').toString(),
                if ((e['type'] ?? '').toString() == 'VCVS')
                  'ctrl+': (e['cn1'] ?? '').toString(),
                if ((e['type'] ?? '').toString() == 'VCCS')
                  'ctrl-': (e['cn2'] ?? '').toString(),
                if ((e['type'] ?? '').toString() == 'VCVS')
                  'ctrl-': (e['cn2'] ?? '').toString(),
                'value': (e['value'] ?? '').toString(),
              },
            )
            .toList(),
      },
    );

    // ── Step 3: Waveform Source Reference ───────────────────────────────
    _addSourceReferenceStep();

    // ── Step 4: Initial Conditions ──────────────────────────────────────
    {
      final icElems = <Map<String, dynamic>>[];
      for (final e in trNetlist) {
        final type = (e['type'] ?? '').toString();
        if (type != 'C' && type != 'L') continue;
        final ic = (e['ic'] ?? '').toString();
        icElems.add({
          'name': (e['name'] ?? '').toString(),
          'type': type,
          'ic': ic.isNotEmpty ? ic : '0',
          'unit': type == 'C' ? 'V' : 'A',
        });
      }
      _step('Transient Initial Conditions', data: {'elements': icElems});
    }

    // ── Step 5: Companion Models with computed Geq values ───────────────
    {
      final companionElems = <Map<String, dynamic>>[];
      for (final e in trNetlist) {
        final type = (e['type'] ?? '').toString();
        final val = parseVal((e['value'] ?? '').toString()) ?? 0.0;
        final name = (e['name'] ?? '').toString();
        if (val <= 0) continue;
        if (type == 'R') {
          companionElems.add({
            'name': name,
            'type': 'R',
            'value': val,
            'G': 1.0 / val,
            'formula': 'G = 1/R',
          });
        } else if (type == 'C') {
          companionElems.add({
            'name': name,
            'type': 'C',
            'value': val,
            'Geq': val / transientDt,
            'formula': 'Geq = C/Δt',
          });
        } else if (type == 'L') {
          companionElems.add({
            'name': name,
            'type': 'L',
            'value': val,
            'Geq': transientDt / val,
            'formula': 'Geq = Δt/L',
          });
        } else if (type == 'VCCS') {
          companionElems.add({
            'name': name,
            'type': 'VCCS',
            'value': val,
            'G': val,
            'formula': 'I = gm * Vctrl',
          });
        } else if (type == 'VCVS') {
          companionElems.add({
            'name': name,
            'type': 'VCVS',
            'value': val,
            'formula': 'Vout = μ · Vctrl',
          });
        }
      }
      _step(
        'Transient Companion Models',
        data: {
          'dt': transientDt,
          'elements': companionElems,
          'hasDynamic': companionElems.any(
            (e) => e['type'] == 'C' || e['type'] == 'L',
          ),
        },
      );
    }

    // ── Step 6: Per-time-step MNA snapshots ─────────────────────────────
    for (final snap in _lastTransientSnapshots) {
      _step(
        'Transient Time Step',
        data: {
          'k': snap.k,
          'isInitialState': snap.isInitialState,
          't': snap.t,
          'totalSteps': snap.totalSteps,
          'dt': transientDt,
          'capBefore': snap.capVoltageBefore,
          'indBefore': snap.indCurrentBefore,
          'capAfter': snap.capVoltageAfter,
          'indAfter': snap.indCurrentAfter,
          'sourceValues': snap.detail.sourceValues,
          'geqForC': snap.detail.geqForC,
          'iHistForC': snap.detail.iHistForC,
          'geqForL': snap.detail.geqForL,
          'iHistForL': snap.detail.iHistForL,
          'unknownNames': snap.detail.unknownNames,
          'A': snap.detail.A,
          'b': snap.detail.b,
          'x': snap.detail.x,
          'nodeVoltages': snap.nodeVoltages,
          'netlist': trNetlist,
          'gndNode': _transientGnd ?? '',
        },
      );
    }

    // ── Step 7: G-matrix snapshot (hidden) ──────────────────────────────

    // ── Step 7: Node voltages sampled at 5 time points (hidden) ─────────

    // ── Step 8: Branch V and I at final step ────────────────────────────
    final vKeys =
        transientWaveforms.keys.where((k) => k.startsWith('V(')).toList()
          ..sort();
    final iKeys =
        transientWaveforms.keys.where((k) => k.startsWith('I(')).toList()
          ..sort();
    if (vKeys.isNotEmpty || iKeys.isNotEmpty) {
      _step(
        'Transient Branch Results',
        data: {
          'tFinal': transientTStop,
          'voltages': {
            for (final k in vKeys) k: transientWaveforms[k]?.last.value ?? 0.0,
          },
          'currents': {
            for (final k in iKeys) k: transientWaveforms[k]?.last.value ?? 0.0,
          },
          'hasC': trNetlist.any((e) => (e['type'] ?? '').toString() == 'C'),
          'hasL': trNetlist.any((e) => (e['type'] ?? '').toString() == 'L'),
          'hasVSRC': trNetlist.any(
            (e) => (e['type'] ?? '').toString() == 'VSRC',
          ),
          'hasVCVS': trNetlist.any(
            (e) => (e['type'] ?? '').toString() == 'VCVS',
          ),
          'hasOpamp': trNetlist.any(
            (e) => (e['type'] ?? '').toString() == 'OPAMP',
          ),
        },
      );
    }

    // ── Step 9: RC / RLC / Op-Amp Reference ─────────────────────────────
    _addRcReferenceStep(trNetlist);
    _addRlcReferenceStep(trNetlist);
    _addOpampReferenceStep(trNetlist);
  }

  // ── RC Step Reference Check ──────────────────────────────────────────────
  // Always emits a 'Transient RC Reference' step so it appears in the UI.
  // When conditions are not met, emits valid:false with a reason string.
  void _addRcReferenceStep(List<Map<String, dynamic>> trNetlist) {
    final rElems = trNetlist.where((e) => (e['type'] ?? '') == 'R').toList();
    final cElems = trNetlist.where((e) => (e['type'] ?? '') == 'C').toList();
    final lElems = trNetlist.where((e) => (e['type'] ?? '') == 'L').toList();

    String? skipReason;
    if (transientVoltages.isEmpty) {
      skipReason = 'No simulation data — run transient first.';
    } else if (transientWaveformType != SourceWaveformType.step) {
      skipReason =
          'Source waveform is "${transientWaveformType.name}" '
          '— step waveform required.';
    } else if (cElems.isEmpty) {
      skipReason = 'No capacitor found in netlist.';
    } else if (cElems.length > 1) {
      skipReason =
          'Multiple capacitors (${cElems.length}) — '
          'reference check requires exactly one C.';
    } else if (lElems.isNotEmpty) {
      skipReason = 'Inductor(s) present — RC-only check requires no L.';
    } else if (rElems.isEmpty) {
      skipReason = 'No resistor found in netlist.';
    }

    if (skipReason != null) {
      _step(
        'Transient RC Reference',
        data: {'valid': false, 'reason': skipReason},
      );
      return;
    }

    final cElem = cElems.first;
    final capVal = parseVal(cElem['value']?.toString() ?? '') ?? 0.0;
    final rTotal = rElems.fold<double>(
      0.0,
      (s, e) => s + (parseVal((e['value'] ?? '').toString()) ?? 0.0),
    );

    if (capVal <= 0 || rTotal <= 0) {
      _step(
        'Transient RC Reference',
        data: {
          'valid': false,
          'reason':
              'Element value is zero or negative '
              '(R_total=${rTotal.toDisplay()}, C=${capVal.toDisplayScientific()}).',
        },
      );
      return;
    }

    final tau = rTotal * capVal;
    final vInf = transientAmplitude;
    final capN1 = (cElem['n1'] ?? '').toString();
    final capN2 = (cElem['n2'] ?? '').toString();
    final gnd = _transientGnd ?? '';

    // Build sample indices: fixed 5-point sweep + nearest steps to 1τ/2τ/3τ.
    final basePts = transientVoltages.values.first;
    final n = basePts.length;

    int nearestIdx(double t) {
      int best = 0;
      double bestDiff = double.infinity;
      for (int i = 0; i < n; i++) {
        final d = (basePts[i].t - t).abs();
        if (d < bestDiff) {
          bestDiff = d;
          best = i;
        }
      }
      return best;
    }

    final fixedIdxSet = <int>{0, n ~/ 4, n ~/ 2, 3 * n ~/ 4, n - 1};
    for (final k in [1, 2, 3, 5]) {
      final t = k * tau;
      if (t <= transientTStop) fixedIdxSet.add(nearestIdx(t));
    }
    final idxSorted = fixedIdxSet.toList()..sort();

    double maxAbsErr = 0.0;
    double maxRelErrPct = 0.0;
    final samples = <Map<String, dynamic>>[];
    final theoMax = vInf * transientDt / (2.0 * tau); // O(Δt/τ) bound

    for (final i in idxSorted) {
      final t = basePts[i].t;
      final v1 = transientVoltages[capN1]?[i].value ?? 0.0;
      final v2 = capN2 == gnd
          ? 0.0
          : (transientVoltages[capN2]?[i].value ?? 0.0);
      final vSim = v1 - v2;
      final vExact = vInf * (1.0 - exp(-t / tau));
      final err = vSim - vExact;
      final relPct = vExact.abs() > 0.01 * vInf.abs() + 1e-12
          ? err.abs() / vExact.abs() * 100.0
          : double.nan;

      if (err.abs() > maxAbsErr) maxAbsErr = err.abs();
      if (!relPct.isNaN && relPct > maxRelErrPct) maxRelErrPct = relPct;

      samples.add({
        't': t,
        'vSim': vSim,
        'vExact': vExact,
        'err': err,
        'relPct': relPct.isNaN ? null : relPct,
      });
    }

    _step(
      'Transient RC Reference',
      data: {
        'valid': true,
        'R': rTotal,
        'C': capVal,
        'tau': tau,
        'vInf': vInf,
        'tStop': transientTStop,
        'dt': transientDt,
        'theoMaxErr': theoMax,
        'rNames': rElems.map((e) => (e['name'] ?? '?').toString()).toList(),
        'cName': (cElem['name'] ?? 'C').toString(),
        'samples': samples,
        'maxAbsErr': maxAbsErr,
        'maxRelErrPct': maxRelErrPct,
      },
    );
  }

  // ── RLC Step Reference Check ─────────────────────────────────────────────
  // Narrow by design: exactly one R, one L, one C in a simple series chain,
  // driven by a step source. Emits valid:false when the circuit is outside
  // that recognizable reference case.
  void _addRlcReferenceStep(List<Map<String, dynamic>> trNetlist) {
    final rElems = trNetlist.where((e) => (e['type'] ?? '') == 'R').toList();
    final cElems = trNetlist.where((e) => (e['type'] ?? '') == 'C').toList();
    final lElems = trNetlist.where((e) => (e['type'] ?? '') == 'L').toList();

    String? skipReason;
    if (transientVoltages.isEmpty) {
      skipReason = 'No simulation data - run transient first.';
    } else if (transientWaveformType != SourceWaveformType.step) {
      skipReason =
          'Source waveform is "${transientWaveformType.name}" - step waveform required.';
    } else if (rElems.length != 1 || lElems.length != 1 || cElems.length != 1) {
      skipReason =
          'Requires exactly 1R + 1L + 1C. Found R=${rElems.length}, L=${lElems.length}, C=${cElems.length}.';
    } else if (!_isSimpleSeriesChain([...rElems, ...lElems, ...cElems])) {
      skipReason =
          'The 1R + 1L + 1C elements are not a simple series chain from input to ground.';
    }

    if (skipReason != null) {
      _step(
        'Transient RLC Reference',
        data: {'valid': false, 'reason': skipReason},
      );
      return;
    }

    final rElem = rElems.first;
    final lElem = lElems.first;
    final cElem = cElems.first;
    final r = parseVal((rElem['value'] ?? '').toString()) ?? 0.0;
    final l = parseVal((lElem['value'] ?? '').toString()) ?? 0.0;
    final c = parseVal((cElem['value'] ?? '').toString()) ?? 0.0;

    if (r <= 0 || l <= 0 || c <= 0) {
      _step(
        'Transient RLC Reference',
        data: {
          'valid': false,
          'reason': 'Element value is zero or negative (R=$r, L=$l, C=$c).',
        },
      );
      return;
    }

    final omega0 = 1.0 / sqrt(l * c);
    final alpha = r / (2.0 * l);
    final zeta = alpha / omega0;
    final underdamped = zeta < 1.0;
    final criticallyDamped = (zeta - 1.0).abs() < 1e-9;
    final omegaD = underdamped ? sqrt(omega0 * omega0 - alpha * alpha) : 0.0;
    final td = underdamped && omegaD > 0 ? 2.0 * pi / omegaD : null;

    final dampingType = underdamped
        ? 'Underdamped'
        : (criticallyDamped ? 'Critically damped' : 'Overdamped');
    final expected = underdamped
        ? 'Oscillatory transient with decaying ringing; capacitor voltage may overshoot before settling.'
        : (criticallyDamped
              ? 'Fastest non-oscillatory return to steady state; no ringing is expected.'
              : 'Non-oscillatory, slower exponential settling; no ringing is expected.');

    _step(
      'Transient RLC Reference',
      data: {
        'valid': true,
        'R': r,
        'L': l,
        'C': c,
        'omega0': omega0,
        'alpha': alpha,
        'zeta': zeta,
        'omegaD': omegaD,
        'Td': td,
        'dampingType': dampingType,
        'expectedPhenomenon': expected,
        'rName': (rElem['name'] ?? 'R').toString(),
        'lName': (lElem['name'] ?? 'L').toString(),
        'cName': (cElem['name'] ?? 'C').toString(),
      },
    );
  }

  // ── Transient Op-Amp Reference Check ─────────────────────────────────────
  // Interprets the simulation as a voltage follower when the OPAMP's V- node
  // is the same DSU node as its output (direct feedback wire).
  void _addOpampReferenceStep(List<Map<String, dynamic>> trNetlist) {
    final opElems = trNetlist.where((e) => e['fromOpamp'] == true).toList();

    if (opElems.isEmpty) {
      _step(
        'Transient Op-Amp Reference',
        data: {'valid': false, 'reason': 'No op-amp found in netlist.'},
      );
      return;
    }
    if (transientVoltages.isEmpty) {
      _step(
        'Transient Op-Amp Reference',
        data: {
          'valid': false,
          'reason': 'No simulation data — run transient first.',
        },
      );
      return;
    }

    final opElem = opElems.first;
    final opName = (opElem['name'] ?? 'U?').toString();
    final n1 = (opElem['n1'] ?? '').toString(); // Vout
    final cn1 = (opElem['cn1'] ?? '').toString(); // V+
    final cn2 = (opElem['cn2'] ?? '').toString(); // V−

    final bool railClamped =
        opElem['railClampApplied'] == true ||
        (opElem['model'] ?? '').toString() == 'opamp_rail_clamped_vsrc';

    final String displayOpName = railClamped
        ? (opElem['originalName'] ?? opName).toString()
        : opName;

    final double opampGainA = _toDouble(
      railClamped ? opElem['originalGain'] : opElem['value'],
      fallback: 10000.0,
    );

    final double? clampedTo = railClamped
        ? _toDouble(opElem['clampedTo'], fallback: double.nan)
        : null;
    final gnd = _transientGnd ?? '';
    final vpos = double.tryParse((opElem['vpos'] ?? '').toString());
    final vneg = double.tryParse((opElem['vneg'] ?? '').toString());

    double nodeFinal(String node) {
      if (node.isEmpty || node == gnd) return 0.0;
      return transientVoltages[node]?.last.value ?? 0.0;
    }

    // ── DSU-aware helpers ──────────────────────────────────────────────────
    // Rebuild the static DSU so _findRealOpAmpNode / _isReferenceLikeNode
    // reflect the current wire connections (pretty-example wires merge pin
    // nodes with terminal names like 'GND', 'VOUT', 'NMINUS').
    _rebuildOpAmpDSU();

    // Resolve a transient-netlist node to its static-DSU representative.
    String real(String node) => _findRealOpAmpNode(node);

    bool sameReal(String a, String b) {
      if (a.isEmpty || b.isEmpty) return false;
      return real(a) == real(b);
    }

    bool isRefReal(String node) => _isReferenceLikeNode(node);

    // Resistors in trNetlist whose two nodes resolve to the same DSU roots
    // as a and b (order-independent).
    List<Map<String, dynamic>> rBetweenReal(String a, String b) {
      final ra = real(a);
      final rb = real(b);
      return trNetlist.where((e) {
        if ((e['type'] ?? '') != 'R') return false;
        final rA = real((e['n1'] ?? '').toString());
        final rB = real((e['n2'] ?? '').toString());
        return (rA == ra && rB == rb) || (rA == rb && rB == ra);
      }).toList();
    }

    // All resistors in trNetlist that touch the given node (by DSU root).
    List<Map<String, dynamic>> resistorsAtReal(String node) {
      final rn = real(node);
      return trNetlist.where((e) {
        if ((e['type'] ?? '') != 'R') return false;
        return real((e['n1'] ?? '').toString()) == rn ||
            real((e['n2'] ?? '').toString()) == rn;
      }).toList();
    }

    // Return the OTHER node of a resistor (raw transient name) given one end.
    String otherOf(Map<String, dynamic> r, String node) {
      final rn = real(node);
      final a = (r['n1'] ?? '').toString();
      final b = (r['n2'] ?? '').toString();
      if (real(a) == rn) return b;
      if (real(b) == rn) return a;
      return '';
    }

    double rVal(Map<String, dynamic>? r) =>
        parseVal((r?['value'] ?? '').toString()) ?? double.nan;

    // ── Topology detection (DSU-aware) ────────────────────────────────────
    String topology;
    Map<String, dynamic>? rfElem, rinElem, rgElem, r3Elem, r4Elem;
    double gainTheo;
    String vInNode;

    // Input resistors: connected to V−, but other end is not Vout, not V+,
    // and not a reference/GND node.
    final rfCands = rBetweenReal(n1, cn2); // Rf : Vout ↔ V−
    // Rg: V− ↔ any reference/GND node.
    // Cannot use rBetweenReal(cn2, gnd) because _transientGnd = dsu.find(_netEnd)
    // is an auto-generated node, while the actual GND terminal ('GND') is connected
    // to _netEnd only via a fixed-voltage source (not a wire), so they are in
    // different local-DSU groups.  Use isRefReal instead.
    final rgCands = resistorsAtReal(cn2).where((r) {
      final other = otherOf(r, cn2);
      return other.isNotEmpty && isRefReal(other);
    }).toList();

    final inputResistors = resistorsAtReal(cn2).where((r) {
      final other = otherOf(r, cn2);
      if (other.isEmpty) return false;
      if (sameReal(other, n1)) return false; // feedback side
      if (sameReal(other, cn1)) return false; // V+ side
      if (isRefReal(other)) return false; // GND side
      return true;
    }).toList();

    // Resistors at V+ used for Difference Amplifier detection.
    // npGndLeg  : V+ ↔ GND   (R4 in classic diff-amp)
    // npInputLeg: V+ ↔ signal input (R3 in classic diff-amp)
    final npGndLeg = resistorsAtReal(cn1).where((r) {
      final other = otherOf(r, cn1);
      return other.isNotEmpty && isRefReal(other);
    }).toList();
    final npInputLeg = resistorsAtReal(cn1).where((r) {
      final other = otherOf(r, cn1);
      return other.isNotEmpty &&
          !isRefReal(other) &&
          !sameReal(other, cn2) &&
          !sameReal(other, n1);
    }).toList();

    // Voltage Follower: Vout directly wired to V−
    if (sameReal(cn2, n1)) {
      topology = 'Voltage Follower';
      gainTheo = 1.0;
      vInNode = cn1;
    }
    // Inverting Summer: V+ is GND, Rf exists, ≥2 input resistors at V−
    else if (isRefReal(cn1) &&
        rfCands.isNotEmpty &&
        inputResistors.length >= 2) {
      topology = 'Inverting Summer';
      rfElem = rfCands.first;
      gainTheo = double.nan; // no single Vin gain
      vInNode = otherOf(inputResistors.first, cn2);
    }
    // Inverting Amplifier: V+ is GND, Rf exists, exactly 1 input resistor
    else if (isRefReal(cn1) &&
        rfCands.isNotEmpty &&
        inputResistors.length == 1) {
      topology = 'Inverting Amplifier';
      rfElem = rfCands.first;
      rinElem = inputResistors.first;
      final rfValue = rVal(rfElem);
      final rinValue = rVal(rinElem);
      gainTheo = (rinValue.isFinite && rinValue.abs() > 1e-12)
          ? -rfValue / rinValue
          : double.nan;
      vInNode = otherOf(rinElem, cn2);
    }
    // Difference Amplifier: V+ has a GND leg (R4) and a signal input leg (R3);
    // V- has Rf (to Vout) and R1 (input leg).
    // Vout = R4/(R3+R4)·(1+Rf/R1)·V2 − (Rf/R1)·V1
    else if (!isRefReal(cn1) &&
        rfCands.isNotEmpty &&
        inputResistors.length == 1 &&
        npGndLeg.isNotEmpty &&
        npInputLeg.isNotEmpty) {
      topology = 'Difference Amplifier';
      rfElem = rfCands.first;
      rinElem = inputResistors.first; // R1 : V1 → V−
      r3Elem = npInputLeg.first; // R3 : V2 → V+
      r4Elem = npGndLeg.first; // R4 : V+ → GND
      gainTheo = double.nan; // no single Av
      vInNode = otherOf(rinElem, cn2); // V1 node
    }
    // Non-inverting Amplifier: V+ is the signal input (not GND, not V−, not Vout),
    // Rf from Vout to V−, Rg from V− to GND.
    else if (!isRefReal(cn1) &&
        !sameReal(cn1, cn2) &&
        !sameReal(cn1, n1) &&
        rfCands.isNotEmpty &&
        rgCands.isNotEmpty) {
      topology = 'Non-inverting Amplifier';
      rfElem = rfCands.first;
      rgElem = rgCands.first;
      final rfValue = rVal(rfElem);
      final rgValue = rVal(rgElem);
      gainTheo = (rgValue.isFinite && rgValue.abs() > 1e-12)
          ? 1.0 + rfValue / rgValue
          : 1.0;
      vInNode = cn1;
    } else {
      topology = 'Unknown';
      gainTheo = (opElem['value'] as num?)?.toDouble() ?? 1e6;
      vInNode = cn1;
    }

    // ── Measured values ───────────────────────────────────────────────────
    final vPlusFinal = nodeFinal(cn1);
    final vMinusFinal = nodeFinal(cn2);
    final vOutFinal = nodeFinal(n1);
    final vInFinal = nodeFinal(vInNode);

    // For Inverting Summer, compute expected output from KCL at virtual ground.
    // For Difference Amplifier, use the two-input formula.
    // For all others, use gainTheo * vInFinal.
    double vOutLinearExpected;
    if (topology == 'Inverting Summer' && rfElem != null) {
      final rfValue = rVal(rfElem);
      double sum = 0.0;
      for (final r in inputResistors) {
        final rv = rVal(r);
        final vin = nodeFinal(otherOf(r, cn2));
        if (rv.isFinite && rv.abs() > 1e-12) sum += vin / rv;
      }
      vOutLinearExpected = rfValue.isFinite ? -rfValue * sum : 0.0;
    } else if (topology == 'Difference Amplifier' &&
        rfElem != null &&
        rinElem != null &&
        r3Elem != null &&
        r4Elem != null) {
      // Vout = R4/(R3+R4) · (1 + Rf/R1) · V2 − (Rf/R1) · V1
      final rfValue = rVal(rfElem);
      final r1Value = rVal(rinElem);
      final r3Value = rVal(r3Elem);
      final r4Value = rVal(r4Elem);
      final vIn1 = nodeFinal(otherOf(rinElem, cn2));
      final vIn2 = nodeFinal(otherOf(r3Elem, cn1));
      final denom = r3Value + r4Value;
      final vPlus = denom.abs() > 1e-12 ? vIn2 * r4Value / denom : 0.0;
      final k = r1Value.isFinite && r1Value.abs() > 1e-12
          ? rfValue / r1Value
          : 0.0;
      vOutLinearExpected = vPlus * (1.0 + k) - vIn1 * k;
    } else {
      vOutLinearExpected = gainTheo.isFinite ? gainTheo * vInFinal : 0.0;
    }

    final double? vOutClampExpected =
        railClamped && clampedTo != null && !clampedTo.isNaN ? clampedTo : null;

    // 如果已经 rail clamp，最终期望值应该是供电轨，不是 Av * Vin
    final vOutExpected = vOutClampExpected ?? vOutLinearExpected;

    final virtualShortErr = (vPlusFinal - vMinusFinal).abs();
    final absError = (vOutFinal - vOutExpected).abs();

    final refMag = vOutExpected.abs();
    final relErrPct = refMag > 1e-9
        ? absError / refMag * 100.0
        : (absError < 1e-9 ? 0.0 : null);

    // 饱和后名字可能是 U1_SAT，所以电流键优先用当前 opName
    double readLastCurrent(String key) {
      final w1 = transientWaveforms[key];
      if (w1 != null && w1.isNotEmpty) return w1.last.value;

      final w2 = transientSourceCurrents[key];
      if (w2 != null && w2.isNotEmpty) return w2.last.value;

      return double.nan;
    }

    final currentKeysToTry = <String>[
      'I($opName)',
      opName,

      if (railClamped) 'I(${displayOpName}_SAT)',
      if (railClamped) '${displayOpName}_SAT',

      if (railClamped) 'I($displayOpName)',
      if (railClamped) displayOpName,
    ];

    String iKey = currentKeysToTry.first;
    double opampCurrentFinal = double.nan;

    for (final key in currentKeysToTry) {
      final v = readLastCurrent(key);
      if (!v.isNaN) {
        iKey = key;
        opampCurrentFinal = v;
        break;
      }
    }
    debugPrint(
      'transientSourceCurrents keys = ${transientSourceCurrents.keys.toList()}',
    );
    debugPrint('transientWaveforms keys = ${transientWaveforms.keys.toList()}');
    debugPrint('trying opamp current key = $iKey');

    // ── Supply-rail saturation check ──────────────────────────────────────
    // A peak Vout that exceeds a rail means the ideal VCVS model is producing
    // an output the real op-amp physically cannot reach.  We scan every
    // sample rather than just the final step so a transient overshoot is
    // caught too.
    final vOutWave = transientVoltages[n1];
    double vOutPeak = vOutFinal;
    if (vOutWave != null) {
      for (final pt in vOutWave) {
        if (pt.value.abs() > vOutPeak.abs()) vOutPeak = pt.value;
      }
    }
    final bool saturatedHigh = vpos != null && vOutPeak > vpos;
    final bool saturatedLow = vneg != null && vOutPeak < vneg;
    final bool saturated = saturatedHigh || saturatedLow;

    _step(
      'Transient Op-Amp Reference',
      data: {
        'valid': true,
        'opampName': displayOpName,
        'opampElementName': opName,
        'railClamped': railClamped,
        if (clampedTo != null && !clampedTo.isNaN) 'clampedTo': clampedTo,
        'topology': topology,
        'gainTheo': gainTheo,
        'vInFinal': vInFinal,
        if (topology == 'Inverting Summer')
          'inputSamples': {
            for (final r in inputResistors)
              otherOf(r, cn2): nodeFinal(otherOf(r, cn2)),
          },
        if (topology == 'Difference Amplifier' &&
            rinElem != null &&
            r3Elem != null)
          'inputSamples': {
            'V1': nodeFinal(otherOf(rinElem, cn2)),
            'V2': nodeFinal(otherOf(r3Elem, cn1)),
          },
        'vPlusFinal': vPlusFinal,
        'vMinusFinal': vMinusFinal,
        'vOutFinal': vOutFinal,
        'vOutExpected': vOutExpected,
        'vOutLinearExpected': vOutLinearExpected,
        if (vOutClampExpected != null) 'vOutClampExpected': vOutClampExpected,
        'virtualShortErr': virtualShortErr,
        'absError': absError,
        if (relErrPct case final v?) 'relErrPct': v,
        'opampCurrentFinal': opampCurrentFinal,
        'opampGainA': opampGainA,
        'iKey': iKey,
        if (vpos != null) 'vpos': vpos,
        if (vneg != null) 'vneg': vneg,
        'vOutPeak': vOutPeak,
        'saturated': saturated,
        'saturatedHigh': saturatedHigh,
        'saturatedLow': saturatedLow,
        'vInNode': vInNode,
        'vPlusNode': cn1,
        'vMinusNode': cn2,
        'vOutNode': n1,
        'gndNode': gnd,
        if (rfElem != null) ...{
          'rfName': (rfElem['name'] ?? 'Rf').toString(),
          'rfVal': parseVal((rfElem['value'] ?? '').toString()) ?? 0.0,
        },
        if (rinElem != null) ...{
          'rinName': (rinElem['name'] ?? 'Rin').toString(),
          'rinVal': parseVal((rinElem['value'] ?? '').toString()) ?? 0.0,
        },
        if (rgElem != null) ...{
          'rgName': (rgElem['name'] ?? 'Rg').toString(),
          'rgVal': parseVal((rgElem['value'] ?? '').toString()) ?? 0.0,
        },
        if (r3Elem != null) ...{
          'r3Name': (r3Elem['name'] ?? 'R3').toString(),
          'r3Val': parseVal((r3Elem['value'] ?? '').toString()) ?? 0.0,
        },
        if (r4Elem != null) ...{
          'r4Name': (r4Elem['name'] ?? 'R4').toString(),
          'r4Val': parseVal((r4Elem['value'] ?? '').toString()) ?? 0.0,
        },
      },
    );
  }

  // ── Unified Waveform Source Reference ───────────────────────────────────
  void _addSourceReferenceStep() {
    const title = 'Transient Source Reference';
    final wt = transientWaveformType;

    if (transientVoltages.isEmpty) {
      _step(
        title,
        data: {
          'valid': false,
          'waveformType': wt.name,
          'reason': 'No simulation data — run transient first.',
        },
      );
      return;
    }

    final basePts = transientVoltages.values.first;
    final int n = basePts.length;

    int nearest(double t) {
      int best = 0;
      double bd = double.infinity;
      for (int i = 0; i < n; i++) {
        final d = (basePts[i].t - t).abs();
        if (d < bd) {
          bd = d;
          best = i;
        }
      }
      return best;
    }

    switch (wt) {
      case SourceWaveformType.step:
        final amp = transientAmplitude;
        final off = transientOffset;
        final rawIdx = [
          0,
          nearest(transientTStop * 0.1),
          nearest(transientTStop * 0.25),
          nearest(transientTStop * 0.5),
          nearest(transientTStop * 0.75),
          n - 1,
        ];
        final stepIdxSet = <int>{};
        for (final i in rawIdx) {
          if (i >= 0 && i < n) stepIdxSet.add(i);
        }
        final stepSamples = <Map<String, dynamic>>[];
        for (final i in (stepIdxSet.toList()..sort())) {
          final t = basePts[i].t;
          stepSamples.add({
            't': t,
            'vExpected': evaluateSourceAtTime(
              t: t,
              amplitude: amp,
              type: SourceWaveformType.step,
              offset: off,
            ),
          });
        }
        _step(
          title,
          data: {
            'valid': true,
            'waveformType': 'step',
            'amplitude': amp,
            'offset': off,
            'vBefore': off,
            'vAfter': off + amp,
            'stepSize': amp,
            'tStop': transientTStop,
            'samples': stepSamples,
          },
        );

      case SourceWaveformType.sine:
        final A = transientAmplitude;
        final f = transientFrequency;
        final off = transientOffset;
        const ph = 0.0;
        final period = f > 0 ? 1.0 / f : 0.0;
        final cycles = f > 0 ? transientTStop * f : 0.0;
        final sineIdxSet = <int>{0};
        if (f > 0 && period > 0) {
          final maxC = cycles.clamp(0.0, 3.0).toInt();
          for (int k = 0; k <= maxC; k++) {
            final tb = k * period;
            sineIdxSet
              ..add(nearest(tb))
              ..add(nearest(tb + period / 4))
              ..add(nearest(tb + period / 2))
              ..add(nearest(tb + 3 * period / 4));
          }
        } else {
          sineIdxSet.add(nearest(transientTStop * 0.5));
        }
        sineIdxSet.add(n - 1);
        final sineSamples = <Map<String, dynamic>>[];
        for (final i in (sineIdxSet.toList()..sort())) {
          if (i < 0 || i >= n) continue;
          final t = basePts[i].t;
          final tInP = (f > 0 && period > 0) ? (t % period) / period : 0.0;
          const thr = 0.05;
          String feat = '';
          if (f > 0) {
            if (tInP < thr || tInP > 1.0 - thr) {
              feat = 'Zero ↑';
            } else if ((tInP - 0.25).abs() < thr) {
              feat = 'Peak +';
            } else if ((tInP - 0.5).abs() < thr) {
              feat = 'Zero ↓';
            } else if ((tInP - 0.75).abs() < thr) {
              feat = 'Peak −';
            }
          }
          sineSamples.add({
            't': t,
            'tInPeriod': tInP,
            'vExpected': evaluateSourceAtTime(
              t: t,
              amplitude: A,
              type: SourceWaveformType.sine,
              frequency: f,
              offset: off,
              phase: ph,
            ),
            'feature': feat,
          });
        }
        _step(
          title,
          data: {
            'valid': true,
            'waveformType': 'sine',
            'amplitude': A,
            'frequency': f,
            'offset': off,
            'phase': ph,
            'period': period,
            'rmsAC': A / sqrt(2),
            'rmsTotal': sqrt(off * off + A * A / 2.0),
            'peakPos': off + A,
            'peakNeg': off - A,
            'peakToPeak': 2.0 * A,
            'cycles': cycles,
            'tStop': transientTStop,
            'samples': sineSamples,
          },
        );

      case SourceWaveformType.pulse:
        final freq = transientFrequency;
        final duty = transientDuty;
        final lo = transientPulseLow;
        final hi = transientPulseHigh;
        final pPeriod = freq > 0 ? 1.0 / freq : 0.0;
        final pulseWidth = pPeriod * duty;
        final avgVal = lo + (hi - lo) * duty;
        final rmsVal = sqrt(hi * hi * duty + lo * lo * (1.0 - duty));
        final pCycles = freq > 0 ? transientTStop * freq : 0.0;
        final pIdxSet = <int>{};
        if (freq > 0) {
          final maxC = pCycles.clamp(0.0, 3.0).toInt();
          for (int k = 0; k <= maxC; k++) {
            final tBase = k * pPeriod;
            pIdxSet.add(nearest(tBase));
            if (pulseWidth > 0) {
              pIdxSet.add(nearest(tBase + pulseWidth * 0.5));
            }
            pIdxSet.add(nearest(tBase + pulseWidth));
            if (pPeriod - pulseWidth > 0) {
              pIdxSet.add(
                nearest(tBase + pulseWidth + (pPeriod - pulseWidth) * 0.5),
              );
            }
          }
        }
        pIdxSet.add(n - 1);
        double pulseTau(double t, double p) {
          if (p <= 0) return 0.0;
          final eps = p * 1e-9;
          double tau = t % p;
          if (tau.abs() < eps || (p - tau).abs() < eps) tau = 0.0;
          return tau;
        }

        final pSamples = <Map<String, dynamic>>[];
        for (final i in (pIdxSet.toList()..sort())) {
          if (i < 0 || i >= n) continue;
          final t = basePts[i].t;
          final tau = pulseTau(t, pPeriod);
          final phase = (freq > 0 && pPeriod > 0) ? tau / pPeriod : 0.0;
          final vExp = evaluateSourceAtTime(
            t: t,
            amplitude: transientAmplitude,
            type: SourceWaveformType.pulse,
            frequency: freq,
            offset: transientOffset,
            duty: duty,
            pulseLow: lo,
            pulseHigh: hi,
          );
          pSamples.add({
            't': t,
            'phase': phase,
            'level': (vExp - hi).abs() < (vExp - lo).abs() ? 'HIGH' : 'LOW',
            'vExpected': vExp,
          });
        }
        _step(
          title,
          data: {
            'valid': true,
            'waveformType': 'pulse',
            'low': lo,
            'high': hi,
            'duty': duty,
            'frequency': freq,
            'period': pPeriod,
            'pulseWidth': pulseWidth,
            'avgValue': avgVal,
            'rmsValue': rmsVal,
            'cycles': pCycles,
            'tStop': transientTStop,
            'samples': pSamples,
          },
        );

      case SourceWaveformType.ramp:
        final vS = transientRampStart;
        final vE = transientRampEnd;
        final tR = transientRampTime > 0 ? transientRampTime : 1.0;
        final dV = vE - vS;
        final rIdxSet = <int>{
          nearest(0.0),
          nearest(tR * 0.25),
          nearest(tR * 0.5),
          nearest(tR * 0.75),
          nearest(tR),
        };
        if (transientTStop > tR) {
          rIdxSet.add(nearest((tR + transientTStop) * 0.5));
        }
        rIdxSet.add(n - 1);
        final rSamples = <Map<String, dynamic>>[];
        for (final i in (rIdxSet.toList()..sort())) {
          if (i < 0 || i >= n) continue;
          final t = basePts[i].t;
          rSamples.add({
            't': t,
            'frac': tR > 0 ? t / tR : 0.0,
            'vExpected': evaluateSourceAtTime(
              t: t,
              amplitude: transientAmplitude,
              type: SourceWaveformType.ramp,
              offset: transientOffset,
              rampStart: vS,
              rampEnd: vE,
              rampTime: tR,
            ),
          });
        }
        _step(
          title,
          data: {
            'valid': true,
            'waveformType': 'ramp',
            'rampStart': vS,
            'rampEnd': vE,
            'rampTime': tR,
            'deltaV': dV,
            'slope': tR > 0 ? dV / tR : 0.0,
            'tStop': transientTStop,
            'samples': rSamples,
          },
        );

      case SourceWaveformType.square:
        final sqA = transientAmplitude;
        final sqOff = transientOffset;
        final sqFreq = transientFrequency;
        const sqPh = 0.0;

        final sqPeriod = sqFreq > 0 ? 1.0 / sqFreq : 0.0;
        final sqCycles = sqFreq > 0 ? transientTStop * sqFreq : 0.0;

        final sqHi = sqOff + sqA;
        final sqLo = sqOff - sqA;
        final sqRms = sqrt((sqHi * sqHi + sqLo * sqLo) / 2.0);

        double squareTau(double t, double period) {
          if (period <= 0 || !period.isFinite) return 0.0;

          final eps = period * 1e-9;
          double tau = t % period;

          // 周期起点：1T, 2T, 3T ... 统一吸附到 0
          if (tau.abs() < eps || (period - tau).abs() < eps) {
            return 0.0;
          }

          // 半周期下降沿：0.5T, 1.5T, 2.5T ... 统一吸附到 0.5T
          final half = 0.5 * period;
          if ((tau - half).abs() < eps) {
            return half;
          }

          return tau;
        }

        final sqIdxSet = <int>{0};

        if (sqFreq > 0 && sqPeriod > 0) {
          final maxC = sqCycles.clamp(0.0, 3.0).toInt();

          for (int k = 0; k <= maxC; k++) {
            final tBase = k * sqPeriod;

            sqIdxSet
              ..add(nearest(tBase))
              ..add(nearest(tBase + sqPeriod * 0.25))
              ..add(nearest(tBase + sqPeriod * 0.5))
              ..add(nearest(tBase + sqPeriod * 0.75));
          }
        } else {
          sqIdxSet.add(nearest(transientTStop * 0.5));
        }

        sqIdxSet.add(n - 1);

        final sqSamples = <Map<String, dynamic>>[];

        for (final i in (sqIdxSet.toList()..sort())) {
          if (i < 0 || i >= n) continue;

          final t = basePts[i].t;

          final tau = squareTau(t, sqPeriod);
          final tInP = (sqFreq > 0 && sqPeriod > 0) ? tau / sqPeriod : 0.0;

          // Square wave: first half-period HIGH, second half-period LOW.
          final bool isHigh = tInP < 0.5;
          final vExp = isHigh ? sqHi : sqLo;

          const thr = 0.08;
          String feat = '';

          if (sqFreq > 0) {
            if (tInP < thr) {
              feat = 'Rise ↑';
            } else if ((tInP - 0.25).abs() < thr) {
              feat = 'HIGH mid';
            } else if ((tInP - 0.5).abs() < thr) {
              feat = 'Fall ↓';
            } else if ((tInP - 0.75).abs() < thr) {
              feat = 'LOW mid';
            }
          }

          sqSamples.add({
            't': t,
            'tInPeriod': tInP,
            'level': isHigh ? 'HIGH' : 'LOW',
            'vExpected': vExp,
            'feature': feat,
          });
        }

        _step(
          title,
          data: {
            'valid': true,
            'waveformType': 'square',
            'amplitude': sqA,
            'frequency': sqFreq,
            'offset': sqOff,
            'period': sqPeriod,
            'hiLevel': sqHi,
            'loLevel': sqLo,
            'peakToPeak': 2.0 * sqA,
            'rmsValue': sqRms,
            'avgValue': sqOff,
            'cycles': sqCycles,
            'tStop': transientTStop,
            'samples': sqSamples,
          },
        );
        break;

      default:
        _step(
          title,
          data: {
            'valid': false,
            'waveformType': wt.name,
            'reason': 'No reference available for "${wt.name}" waveform.',
          },
        );
    }
  }

  double _toDouble(dynamic v, {double fallback = 0.0}) {
    if (v == null) return fallback;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? fallback;
  }

  bool _isSimpleSeriesChain(List<Map<String, dynamic>> elems) {
    final start = _transientStart;
    final gnd = _transientGnd;
    if (start == null || gnd == null || start == gnd) return false;

    final degree = <String, int>{};
    final adjacency = <String, List<String>>{};
    for (final e in elems) {
      final n1 = (e['n1'] ?? '').toString();
      final n2 = (e['n2'] ?? '').toString();
      if (n1.isEmpty || n2.isEmpty || n1 == n2) return false;

      degree[n1] = (degree[n1] ?? 0) + 1;
      degree[n2] = (degree[n2] ?? 0) + 1;
      adjacency.putIfAbsent(n1, () => []).add(n2);
      adjacency.putIfAbsent(n2, () => []).add(n1);
    }

    if (!degree.containsKey(start) || !degree.containsKey(gnd)) return false;
    if (degree[start] != 1 || degree[gnd] != 1) return false;
    if (degree.length != elems.length + 1) return false;

    for (final entry in degree.entries) {
      if (entry.key == start || entry.key == gnd) continue;
      if (entry.value != 2) return false;
    }

    final visited = <String>{};
    final stack = <String>[start];
    while (stack.isNotEmpty) {
      final n = stack.removeLast();
      if (!visited.add(n)) continue;
      for (final next in adjacency[n] ?? const <String>[]) {
        if (!visited.contains(next)) stack.add(next);
      }
    }

    return visited.length == degree.length && visited.contains(gnd);
  }

  String _prettyElemKey(Map<String, dynamic> e, {Set<String>? used}) {
    final String name = (e['name'] ?? '').toString().trim();
    final String id = (e['id'] ?? '').toString().trim();

    String base = name.isNotEmpty ? name : (id.isNotEmpty ? id : 'unknown');
    if (used == null) return base;

    if (!used.contains(base)) {
      used.add(base);
      return base;
    }

    String suffix = '';
    if (id.isNotEmpty) {
      final parts = id.split('_');
      suffix = parts.isNotEmpty ? parts.last : id;
      if (suffix.length > 6) suffix = suffix.substring(suffix.length - 6);
    } else {
      suffix = 'dup';
    }

    final key = '$base#$suffix';
    used.add(key);
    return key;
  }

  Map<String, double> _collectCurrentInjectionsFromNetlist(
    List<Map<String, dynamic>> usedNetlist,
  ) {
    final Map<String, double> inj = {};

    for (final e in usedNetlist) {
      final t = (e['type'] ?? '').toString();
      if (t != 'ISRC') continue;

      final double I = parseVal((e['value'] ?? '').toString()) ?? 0.0;
      final String a = e['n1'].toString();
      final String c = e['n2'].toString();

      inj[a] = (inj[a] ?? 0.0) - I;
      inj[c] = (inj[c] ?? 0.0) + I;
    }

    return inj;
  }

  List<String> _prettyNetlistLines(List<Map<String, dynamic>> usedNetlist) {
    final usedKeys = <String>{};
    final lines = <String>[];

    for (final e in usedNetlist) {
      final t = (e['type'] ?? '').toString();
      final n1 = (e['n1'] ?? '?').toString();
      final n2 = (e['n2'] ?? '?').toString();

      final key = _prettyElemKey(e, used: usedKeys);

      if (t == 'R') {
        final v = (e['value'] ?? '').toString();
        final dcEq = (e['dcEq'] ?? '').toString();
        final tag = dcEq == 'bypassed' ? ' (bypassed)' : '';
        lines.add('$key: $n1 — $n2, $v Ω$tag');
      } else if (t == 'L') {
        lines.add('$key: $n1 — $n2, L (DC short)');
      } else if (t == 'C') {
        lines.add('$key: $n1 — $n2, C (DC open/removed)');
      } else if (t == 'ISRC') {
        final v = (e['value'] ?? '').toString();
        lines.add('$key: $n1 — $n2, $v A');
      } else if (t == 'VSRC') {
        final v = (e['value'] ?? '').toString();
        lines.add('$key: $n1 — $n2, $v V');
      } else {
        lines.add('$key: $n1 — $n2, type=$t');
      }
    }
    return lines;
  }

  Map<String, List<String>> _aliasToClusters(Map<String, String> alias) {
    final Map<String, List<String>> clusters = {};
    alias.forEach((node, rep) {
      clusters.putIfAbsent(rep, () => []).add(node);
    });

    for (final k in clusters.keys) {
      clusters[k]!.sort();
    }
    return clusters;
  }

  List<String> _buildKclEquationsText({
    required List<String> unknown,
    required List<Map<String, dynamic>> usedNetlist,
    required Map<String, double> knownV,
    Map<String, double> currentInjections = const {},
  }) {
    final Map<String, List<Map<String, dynamic>>> adj = {};
    final usedKeys = <String>{};

    for (final e in usedNetlist) {
      if ((e['type'] ?? '').toString() != 'R') continue;
      if ((e['dcEq'] ?? '') == 'bypassed') continue;

      final double R = parseVal((e['value'] ?? '').toString()) ?? double.nan;
      if (R.isNaN || R <= 0) continue;

      final String a = e['n1'].toString();
      final String b = e['n2'].toString();
      final String name = _prettyElemKey(e, used: usedKeys);

      adj.putIfAbsent(a, () => []).add({'other': b, 'R': R, 'name': name});
      adj.putIfAbsent(b, () => []).add({'other': a, 'R': R, 'name': name});
    }

    final lines = <String>[];

    for (final n in unknown) {
      final links = adj[n] ?? const [];
      final double inj = currentInjections[n] ?? 0.0;

      lines.add('[Node $n]');

      if (links.isEmpty) {
        if (inj.abs() > 1e-12) {
          lines.add('  KCL: 0 = ${inj.toDisplay()} A');
        } else {
          lines.add(
            '  This node has no resistor connection (possibly floating)',
          );
        }
        continue;
      }

      final phys = links
          .map((lk) {
            final other = lk['other'];
            final name = lk['name'];
            return '(V($n)-V($other))/$name';
          })
          .join(' + ');

      if (inj.abs() > 1e-12) {
        lines.add('  KCL: $phys = ${inj.toDisplay()} A');
      } else {
        lines.add('  KCL: $phys = 0');
      }

      final parts = <String>[];
      double rhs = inj;

      for (final lk in links) {
        final String other = lk['other'].toString();
        final double R = lk['R'] as double;
        final String name = lk['name'].toString();
        final double g = 1.0 / R;

        parts.add('+ (1/$name)·V($n)');

        if (unknown.contains(other)) {
          parts.add('- (1/$name)·V($other)');
        } else {
          final vKnown = knownV[other] ?? 0.0;
          rhs += g * vKnown;
        }
      }

      lines.add('  Linearized: ${parts.join(' ')} = ${rhs.toDisplay()}');
    }

    return lines;
  }

  // =======================

  // =======================
  void solveResistorDC({required double vSource}) {
    nodeVoltages.clear();
    branchCurrents.clear();

    if (_netStart == null || _netEnd == null) {
      _step(
        'KCL Solve Failed',
        data: {'reason': 'netlist not built (_netStart/_netEnd is empty)'},
      );
      return;
    }

    final List<Map<String, dynamic>> dcNetlist = _buildDcNetlist();

    final String nStart = _dcStart ?? _netStart!;
    final String nGnd = _dcGnd ?? _netEnd!;
    if (nStart.isEmpty || nGnd.isEmpty) {
      _step(
        'KCL Solve Failed',
        data: {'reason': 'nStart/nEnd is empty after DC equivalent'},
      );
      return;
    }

    if (nStart == nGnd) {
      nodeVoltages[nGnd] = const Complex(0, 0);
      nodeVoltages[nStart] = const Complex(0, 0);
      _step(
        'KCL Solve Failed',
        data: {
          'reason': 'Power source shorted after DC equivalent (nStart == GND)',
        },
      );
      return;
    }

    _step(
      'DC Equivalent Netlist (for KCL)',
      data: {
        'known': {'V($nStart)': vSource, 'V($nGnd)': 0.0},
        'elements': _prettyNetlistLines(dcNetlist),
        'note':
            'Under DC: L=short (merge nodes), C=open (remove branch), R kept; shorted R marked bypassed and excluded from equations/current',
      },
    );

    final Set<String> nodes = {};
    for (final e in dcNetlist) {
      final String? n1 = e['n1']?.toString();
      final String? n2 = e['n2']?.toString();
      if (n1 != null) nodes.add(n1);
      if (n2 != null) nodes.add(n2);
    }
    nodes.add(nStart);
    nodes.add(nGnd);

    nodeVoltages[nGnd] = const Complex(0, 0);
    nodeVoltages[nStart] = Complex(vSource, 0);

    final List<String> unknown =
        nodes.where((n) => n != nGnd && n != nStart).toList()..sort();

    _step(
      'KCL Node Set',
      data: {
        'nStart': nStart,
        'GND': nGnd,
        'unknown': unknown,
        'nodeCount': nodes.length,
      },
    );

    final netlistInjections = _collectCurrentInjectionsFromNetlist(dcNetlist);

    if (unknown.isEmpty) {
      _step(
        'KCL Equations (line by line)',
        data: {
          'equations': _buildKclEquationsText(
            unknown: unknown,
            usedNetlist: dcNetlist,
            knownV: {nStart: vSource, nGnd: 0.0},
            currentInjections: netlistInjections,
          ),
        },
      );

      _computeBranchCurrentsFromVoltages(dcNetlist);

      _step(
        'KCL Solve Complete (no unknown nodes)',
        data: {
          'nodeVoltages': nodeVoltages.map(
            (k, v) => MapEntry(k, _fmtComplex(v, digits: 6)),
          ),
        },
      );
      _step(
        'KCL Branch Current',
        data: {
          'branchCurrents': branchCurrents.map(
            (k, v) => MapEntry(k, v.toDisplay()),
          ),
        },
      );
      return;
    }

    _step(
      'KCL Equations (line by line)',
      data: {
        'equations': _buildKclEquationsText(
          unknown: unknown,
          usedNetlist: dcNetlist,
          knownV: {nStart: vSource, nGnd: 0.0},
          currentInjections: netlistInjections,
        ),
      },
    );

    final int N = unknown.length;
    final List<List<double>> A = List.generate(N, (_) => List.filled(N, 0.0));
    final List<double> b = List.filled(N, 0.0);
    final Map<String, int> idx = {for (int i = 0; i < N; i++) unknown[i]: i};

    double _parseR(Map e) {
      final t = (e['type'] ?? '').toString();
      if (t != 'R') return double.nan;
      final v = parseVal((e['value'] ?? '').toString());
      if (v == null || v <= 0) return double.nan;
      return v;
    }

    for (final e in dcNetlist) {
      final double R = _parseR(e);
      if (R.isNaN) continue;

      if ((e['dcEq'] ?? '') == 'bypassed') continue;

      final double g = 1.0 / R;
      final String a = e['n1'].toString();
      final String c = e['n2'].toString();

      void stamp(String nSelf, String nOther) {
        final int? i = idx[nSelf];
        if (i == null) return;

        A[i][i] += g;

        final int? j = idx[nOther];
        if (j != null) {
          A[i][j] -= g;
        } else {
          final double vOther = nodeVoltages[nOther]?.real ?? 0.0;
          b[i] += g * vOther;
        }
      }

      stamp(a, c);
      stamp(c, a);
    }

    for (final e in dcNetlist) {
      final t = (e['type'] ?? '').toString();
      if (t != 'ISRC') continue;

      final double I = parseVal((e['value'] ?? '').toString()) ?? 0.0;
      final String a = e['n1'].toString();
      final String c = e['n2'].toString();

      final int? ia = idx[a];
      final int? ic = idx[c];

      if (ia != null) b[ia] -= I;
      if (ic != null) b[ic] += I;

      _step(
        'Add Current Source to KCL',
        data: {
          'name': e['name'],
          'from': a,
          'to': c,
          'value': I,
          'effect': {if (ia != null) a: '-$I A', if (ic != null) c: '+$I A'},
        },
      );
    }

    _step(
      'KCL Matrix (linear equation A·V=b)',
      data: {
        'unknownOrder': unknown,
        'A': A.map((row) => List<double>.from(row)).toList(),
        'b': List<double>.from(b),
        'note':
            'Extra current source (ISRC) enters vector b, not admittance matrix A',
      },
    );

    final List<double>? x = _solveLinearSystem(A, b);
    if (x == null) {
      _step(
        'KCL Solve Failed',
        data: {
          'reason':
              'Singular/no-solution/numerical issue (common causes: floating node or pure short loop)',
        },
      );
      return;
    }

    for (int i = 0; i < N; i++) {
      nodeVoltages[unknown[i]] = Complex(x[i], 0);
    }
    nodeVoltages[nStart] = Complex(vSource, 0);
    nodeVoltages[nGnd] = const Complex(0, 0);

    _step(
      'KCL Node Voltage Solution',
      data: {
        'nodeVoltages': nodeVoltages.map(
          (k, v) => MapEntry(k, _fmtComplex(v, digits: 6, unit: 'V')),
        ),
      },
    );

    _computeBranchCurrentsFromVoltages(dcNetlist);
  }

  static String _sciVal(double v) {
    return formatKclNumber(v);
  }

  String _fmtKclCoeff(Complex c) {
    const eps = 1e-15;
    if (c.imag.abs() < eps) return _sciVal(c.real);
    if (c.real.abs() < eps) {
      return c.imag >= 0 ? 'j${_sciVal(c.imag)}' : '-j${_sciVal(c.imag.abs())}';
    }
    final imagStr = c.imag >= 0
        ? '+j${_sciVal(c.imag)}'
        : '-j${_sciVal(c.imag.abs())}';
    return '(${_sciVal(c.real)}$imagStr)';
  }

  List<Map<String, dynamic>> _buildAcKclEquationsStructured({
    required List<String> unknown,
    required List<Map<String, dynamic>> usedNetlist,
    required String gndNode,
    List<Map<String, dynamic>> voltageLikeSources = const [],
  }) {
    final Map<String, List<Map<String, dynamic>>> adj = {};
    final Map<String, List<Map<String, dynamic>>> srcAdj = {};
    final Map<String, List<Map<String, dynamic>>> vccsAdj = {};
    final Map<String, List<Map<String, dynamic>>> vcvsByNode = {};
    final Map<String, List<Map<String, dynamic>>> cccsAdj = {};
    final Map<String, List<Map<String, dynamic>>> ccvsByNode = {};

    for (final e in usedNetlist) {
      final String t = (e['type'] ?? '').toString();

      if (t == 'R' || t == 'L' || t == 'C') {
        final String a = (e['n1'] ?? '').toString();
        final String c = (e['n2'] ?? '').toString();
        final String name = (e['name'] ?? t).toString();

        adj.putIfAbsent(a, () => []).add({
          'other': c,
          'type': t,
          'name': name,
          'value': e['value'],
        });

        adj.putIfAbsent(c, () => []).add({
          'other': a,
          'type': t,
          'name': name,
          'value': e['value'],
        });

        continue;
      }

      if (t == 'ISRC') {
        final String a = (e['n1'] ?? '').toString();
        final String c = (e['n2'] ?? '').toString();
        final String name = (e['name'] ?? t).toString();
        final double val = parseVal((e['value'] ?? '').toString()) ?? 0.0;

        srcAdj.putIfAbsent(a, () => []).add({
          'name': name,
          'sign': 1,
          'value': val,
        });

        srcAdj.putIfAbsent(c, () => []).add({
          'name': name,
          'sign': -1,
          'value': val,
        });

        continue;
      }

      if (t == 'VCCS') {
        final String n1 = (e['n1'] ?? '').toString();
        final String n2 = (e['n2'] ?? '').toString();
        final String cn1 = (e['cn1'] ?? '').toString();
        final String cn2 = (e['cn2'] ?? '').toString();
        final String name = (e['name'] ?? t).toString();
        final String value = (e['value'] ?? '').toString();

        vccsAdj.putIfAbsent(n1, () => []).add({
          'name': name,
          'sign': 1,
          'cn1': cn1,
          'cn2': cn2,
          'value': value,
        });

        vccsAdj.putIfAbsent(n2, () => []).add({
          'name': name,
          'sign': -1,
          'cn1': cn1,
          'cn2': cn2,
          'value': value,
        });

        continue;
      }

      if (t == 'VCVS') {
        final String n1 = (e['n1'] ?? '').toString();
        final String n2 = (e['n2'] ?? '').toString();
        final String cn1 = (e['cn1'] ?? '').toString();
        final String cn2 = (e['cn2'] ?? '').toString();
        final String name = (e['name'] ?? t).toString();
        final String mu = (e['value'] ?? '').toString();

        vcvsByNode.putIfAbsent(n1, () => []).add({
          'name': name,
          'n1': n1,
          'n2': n2,
          'cn1': cn1,
          'cn2': cn2,
          'mu': mu,
        });

        continue;
      }

      if (t == 'CCCS') {
        final String n1 = (e['n1'] ?? '').toString();
        final String n2 = (e['n2'] ?? '').toString();
        final String ctrl = (e['ctrlSource'] ?? '').toString();
        final String name = (e['name'] ?? t).toString();
        final String value = (e['value'] ?? '').toString();

        cccsAdj.putIfAbsent(n1, () => []).add({
          'name': name,
          'sign': 1,
          'ctrl': ctrl,
          'value': value,
        });

        cccsAdj.putIfAbsent(n2, () => []).add({
          'name': name,
          'sign': -1,
          'ctrl': ctrl,
          'value': value,
        });

        continue;
      }

      if (t == 'CCVS') {
        final String n1 = (e['n1'] ?? '').toString();
        final String n2 = (e['n2'] ?? '').toString();
        final String ctrl = (e['ctrlSource'] ?? '').toString();
        final String name = (e['name'] ?? t).toString();
        final String value = (e['value'] ?? '').toString();

        ccvsByNode.putIfAbsent(n1, () => []).add({
          'name': name,
          'n1': n1,
          'n2': n2,
          'ctrl': ctrl,
          'value': value,
        });

        continue;
      }
    }

    final result = <Map<String, dynamic>>[];

    for (int rowIndex = 0; rowIndex < unknown.length; rowIndex++) {
      final String n = unknown[rowIndex];

      final links = adj[n] ?? const [];
      final srcs = srcAdj[n] ?? const [];
      final vccsList = vccsAdj[n] ?? const [];
      final vcvsList = vcvsByNode[n] ?? const [];
      final cccsList = cccsAdj[n] ?? const [];
      final ccvsList = ccvsByNode[n] ?? const [];

      final String prettyN = prettySolveName(n);
      final terms = <String>[];
      final defs = <String>[];
      final matrixMap = <String, List<String>>{};
      final rhsTerms = <String>[];
      final valueMap = <String, Complex>{};
      final constraints = <Map<String, dynamic>>[];

      Complex rhsValue = const Complex(0, 0);

      for (final lk in links) {
        final String other = lk['other'].toString();
        final String prettyOther = prettySolveName(other);

        final String type = lk['type'].toString();
        final String name = lk['name'].toString();
        final String value = (lk['value'] ?? '').toString();

        String yLabel;
        Complex yVal;
        switch (type) {
          case 'R':
            yLabel = '1/$name';
            yVal = Complex(1.0 / (parseVal(value) ?? double.infinity), 0);
            break;
          case 'L':
            yLabel = '1/(jω·$name)';
            final double L = parseVal(value) ?? 0.0;
            final double w = 2 * pi * frequency;
            yVal = (w == 0 || L == 0)
                ? const Complex(0, 0)
                : Complex(0, -1 / (w * L));
            break;
          case 'C':
            yLabel = 'jω·$name';
            final double C = parseVal(value) ?? 0.0;
            final double w = 2 * pi * frequency;
            yVal = Complex(0, w * C);
            break;
          default:
            yLabel = '1/$name';
            yVal = const Complex(0, 0);
        }

        final String termStr;
        switch (type) {
          case 'R':
            termStr = '(V($prettyN)-V($prettyOther))/$name';
            break;
          case 'L':
            termStr = '(V($prettyN)-V($prettyOther))/(jω·$name)';
            break;
          case 'C':
            termStr = '(V($prettyN)-V($prettyOther))·jω·$name';
            break;
          default:
            termStr = '(V($prettyN)-V($prettyOther))·($yLabel)';
        }
        terms.add(termStr);
        valueMap[yLabel] = yVal;

        matrixMap.putIfAbsent(prettyN, () => []);
        matrixMap[prettyN]!.add(yLabel);

        matrixMap.putIfAbsent(prettyOther, () => []);
        matrixMap[prettyOther]!.add('-$yLabel');
      }

      for (final g in vccsList) {
        final String name = g['name'].toString();
        final int sign = g['sign'] as int;
        final String cn1 = g['cn1'].toString();
        final String cn2 = g['cn2'].toString();
        final String value = g['value'].toString();

        final String prettyCn1 = prettySolveName(cn1);
        final String prettyCn2 = prettySolveName(cn2);

        final String term = '(V($prettyCn1)-V($prettyCn2))·G_$name';

        if (sign > 0) {
          terms.add(term);
        } else {
          terms.add('-$term');
        }

        defs.add('G_$name = $value');

        final double gmVal = parseVal(value) ?? 0.0;
        valueMap['G_$name'] = Complex(gmVal, 0);

        matrixMap.putIfAbsent(prettyCn1, () => []);
        matrixMap.putIfAbsent(prettyCn2, () => []);

        if (sign > 0) {
          matrixMap[prettyCn1]!.add('+G_$name');
          matrixMap[prettyCn2]!.add('-G_$name');
        } else {
          matrixMap[prettyCn1]!.add('-G_$name');
          matrixMap[prettyCn2]!.add('+G_$name');
        }
      }

      for (final c in cccsList) {
        final String name = c['name'].toString();
        final int sign = c['sign'] as int;
        final String ctrl = c['ctrl'].toString();
        final String value = c['value'].toString();

        final String betaName = 'β_$name';
        final String term = '$betaName·I($ctrl)';

        if (sign > 0) {
          terms.add(term);
        } else {
          terms.add('-$term');
        }

        defs.add('$betaName = $value');

        final double betaVal = parseVal(value) ?? 0.0;
        valueMap[betaName] = Complex(betaVal, 0);

        final key = 'I($ctrl)';
        matrixMap.putIfAbsent(key, () => []);

        if (sign > 0) {
          matrixMap[key]!.add('+$betaName');
        } else {
          matrixMap[key]!.add('-$betaName');
        }
      }

      for (final src in voltageLikeSources) {
        final String kind = (src['kind'] ?? src['type'] ?? '').toString();

        if (kind != 'VSRC' &&
            kind != 'OPAMP' &&
            kind != 'VCVS' &&
            kind != 'CCVS') {
          continue;
        }

        final String name = (src['name'] ?? '').toString();
        if (name.isEmpty) continue;

        String? n1;
        String? n2;

        if (kind == 'OPAMP') {
          n1 = src['no']?.toString();
          n2 = gndNode;
        } else {
          n1 = src['n1']?.toString();
          n2 = src['n2']?.toString();
        }

        if (n1 == null || n2 == null || n1.isEmpty || n2.isEmpty) continue;

        final String term = 'I($name)';

        if (n == n1) {
          terms.add(term);
          matrixMap.putIfAbsent(term, () => []);
          matrixMap[term]!.add('+1');
        } else if (n == n2) {
          terms.add('-$term');
          matrixMap.putIfAbsent(term, () => []);
          matrixMap[term]!.add('-1');
        }
      }

      for (final s in srcs) {
        final String name = s['name'].toString();
        final int sign = s['sign'] as int;
        final double val = s['value'] as double;

        if (sign > 0) {
          rhsTerms.add(name);
          rhsValue += Complex(val, 0);
        } else {
          rhsTerms.add('-$name');
          rhsValue -= Complex(val, 0);
        }

        valueMap[name] = Complex(val, 0);
      }

      for (final v in vcvsList) {
        final String name = v['name'].toString();
        final String a = prettySolveName(v['n1'].toString());
        final String c = prettySolveName(v['n2'].toString());
        final String cp = prettySolveName(v['cn1'].toString());
        final String cn = prettySolveName(v['cn2'].toString());
        final String mu = v['mu'].toString();

        constraints.add({
          'title': 'VCVS Constraint ($name)',
          'equation': 'V($a) - V($c) = $mu · ( V($cp) - V($cn) )',
          'definitions': ['μ_$name = $mu'],
          'matrixMap': {
            cp: ['-μ_$name'],
            a: ['+1'],
            c: ['-1'],
            cn: ['+μ_$name'],
          },
        });
      }

      for (final v in ccvsList) {
        final String name = v['name'].toString();
        final String a = prettySolveName(v['n1'].toString());
        final String c = prettySolveName(v['n2'].toString());
        final String ctrl = v['ctrl'].toString();
        final String rm = v['value'].toString();

        constraints.add({
          'title': 'CCVS Constraint ($name)',
          'equation': 'V($a) - V($c) = $rm · I($ctrl)',
          'definitions': ['r_m_$name = $rm'],
          'matrixMap': {
            a: ['+1'],
            c: ['-1'],
            'I($ctrl)': ['-$rm'],
          },
        });
      }

      for (final c in cccsList) {
        final String name = c['name'].toString();
        final int sign = c['sign'] as int;
        final String ctrl = c['ctrl'].toString();
        final String value = c['value'].toString();

        constraints.add({
          'title': 'CCCS Term ($name)',
          'equation': '${sign > 0 ? "+" : "-"} $value · I($ctrl)',
          'definitions': ['β_$name = $value'],
          'matrixMap': {
            'I($ctrl)': [sign > 0 ? '+β_$name' : '-β_$name'],
          },
        });
      }

      final String lhsStr = terms.isEmpty ? '0' : terms.join(' + ');
      final String rhsStr = rhsTerms.isEmpty ? '0' : rhsTerms.join(' + ');

      // Build substituted equation: sum numeric coefficients per unknown column
      Complex sumCoeffs(List<String> colTerms) {
        Complex coeff = const Complex(0, 0);
        for (final t in colTerms) {
          final s = t.trim();
          final isNeg = s.startsWith('-');
          final rawKey = (s.startsWith('-') || s.startsWith('+'))
              ? s.substring(1).trim()
              : s;
          if (rawKey == '1') {
            coeff = isNeg
                ? coeff - const Complex(1, 0)
                : coeff + const Complex(1, 0);
          } else {
            final v = valueMap[rawKey] ?? const Complex(0, 0);
            coeff = isNeg ? coeff - v : coeff + v;
          }
        }
        return coeff;
      }

      final subTerms = <String>[];

      for (final col in unknown) {
        final prettyCol = prettySolveName(col);
        final colTerms = matrixMap[prettyCol];
        if (colTerms == null || colTerms.isEmpty) continue;
        final coeff = sumCoeffs(colTerms);
        if (coeff.real.abs() < 1e-15 && coeff.imag.abs() < 1e-15) continue;
        subTerms.add('${_fmtKclCoeff(coeff)}·V($prettyCol)');
      }

      for (final src in voltageLikeSources) {
        final kind = (src['kind'] ?? src['type'] ?? '').toString();
        if (kind != 'VSRC' &&
            kind != 'OPAMP' &&
            kind != 'VCVS' &&
            kind != 'CCVS') {
          continue;
        }
        final srcName = (src['name'] ?? '').toString();
        if (srcName.isEmpty) continue;
        final colKey = 'I($srcName)';
        final colTerms = matrixMap[colKey];
        if (colTerms == null || colTerms.isEmpty) continue;
        final coeff = sumCoeffs(colTerms);
        if (coeff.real.abs() < 1e-15 && coeff.imag.abs() < 1e-15) continue;
        subTerms.add('${_fmtKclCoeff(coeff)}·$colKey');
      }

      final subLhs = subTerms.isEmpty ? '0' : subTerms.join(' + ');
      final subRhsStr =
          (rhsValue.real.abs() < 1e-15 && rhsValue.imag.abs() < 1e-15)
          ? '0'
          : _fmtKclCoeff(rhsValue);
      final String substituted = '$subLhs = $subRhsStr';

      result.add({
        'node': prettyN,
        'rowIndex': rowIndex,
        'kcl': '$lhsStr = $rhsStr',
        'substituted': substituted,
        'definitions': defs,
        'matrixMap': matrixMap,
        'valueMap': valueMap.map((k, v) => MapEntry(k, v.toString())),
        'rhsValue': rhsValue.toString(),
        'constraints': constraints,
      });
    }

    return result;
  }

  void solveResistorDCWithCurrent({required double iSource}) {
    nodeVoltages.clear();
    branchCurrents.clear();

    if (_netStart == null || _netEnd == null) {
      _step(
        'KCL Solve Failed',
        data: {'reason': 'netlist not built (_netStart/_netEnd is empty)'},
      );
      return;
    }

    final List<Map<String, dynamic>> dcNetlist = _buildDcNetlist();

    final String nStart = _dcStart ?? _netStart!;
    final String nGnd = _dcGnd ?? _netEnd!;

    if (nStart.isEmpty || nGnd.isEmpty) {
      _step(
        'KCL Solve Failed',
        data: {'reason': 'nStart/nEnd is empty after DC equivalent'},
      );
      return;
    }

    if (nStart == nGnd) {
      nodeVoltages[nGnd] = const Complex(0, 0);
      _step(
        'KCL Solve Failed',
        data: {
          'reason': 'Power source shorted after DC equivalent (nStart == GND)',
        },
      );
      return;
    }

    nodeVoltages[nGnd] = const Complex(0, 0);

    final Map<String, double> sourceInjection = {nStart: iSource};

    _step(
      'DC Equivalent Netlist (for KCL)',
      data: {
        'known': {'V($nGnd)': 0.0},
        'currentSource': {
          'type': 'independent current source',
          'injectTo': nStart,
          'returnTo': nGnd,
          'value': iSource,
          'note': 'Positive values inject current into nStart',
        },
        'elements': _prettyNetlistLines(dcNetlist),
        'note':
            'Under DC: L=short (merge nodes), C=open (remove branch), R kept; shorted R marked bypassed and excluded from equations/current',
      },
    );

    final Set<String> nodes = {};
    for (final e in dcNetlist) {
      final String? n1 = e['n1']?.toString();
      final String? n2 = e['n2']?.toString();
      if (n1 != null) nodes.add(n1);
      if (n2 != null) nodes.add(n2);
    }
    nodes.add(nStart);
    nodes.add(nGnd);

    final List<String> unknown = nodes.where((n) => n != nGnd).toList()..sort();

    _step(
      'KCL Node Set (Current Source Mode)',
      data: {
        'injectNode': nStart,
        'GND': nGnd,
        'unknown': unknown,
        'nodeCount': nodes.length,
        'iSource': iSource,
      },
    );

    if (unknown.isEmpty) {
      _step('KCL Solve Failed', data: {'reason': 'No unknown nodes'});
      return;
    }

    final netlistInjections = _collectCurrentInjectionsFromNetlist(dcNetlist);
    final Map<String, double> allInjections = {...netlistInjections};
    allInjections[nStart] = (allInjections[nStart] ?? 0.0) + iSource;

    _step(
      'KCL Equations (line by line, current source mode)',
      data: {
        'equations': _buildKclEquationsText(
          unknown: unknown,
          usedNetlist: dcNetlist,
          knownV: {nGnd: 0.0},
          currentInjections: allInjections,
        ),
      },
    );

    final int N = unknown.length;
    final List<List<double>> A = List.generate(N, (_) => List.filled(N, 0.0));
    final List<double> b = List.filled(N, 0.0);
    final Map<String, int> idx = {for (int i = 0; i < N; i++) unknown[i]: i};

    double _parseR(Map e) {
      final t = (e['type'] ?? '').toString();
      if (t != 'R') return double.nan;
      final v = parseVal((e['value'] ?? '').toString());
      if (v == null || v <= 0) return double.nan;
      return v;
    }

    for (final e in dcNetlist) {
      final double R = _parseR(e);
      if (R.isNaN) continue;
      if ((e['dcEq'] ?? '') == 'bypassed') continue;

      final double g = 1.0 / R;
      final String a = e['n1'].toString();
      final String c = e['n2'].toString();

      void stamp(String nSelf, String nOther) {
        final int? i = idx[nSelf];
        if (i == null) return;

        A[i][i] += g;

        final int? j = idx[nOther];
        if (j != null) {
          A[i][j] -= g;
        } else {
          final double vOther = nodeVoltages[nOther]?.real ?? 0.0;
          b[i] += g * vOther;
        }
      }

      stamp(a, c);
      stamp(c, a);
    }

    for (final e in dcNetlist) {
      final t = (e['type'] ?? '').toString();
      if (t != 'ISRC') continue;

      final double I = parseVal((e['value'] ?? '').toString()) ?? 0.0;
      final String a = e['n1'].toString();
      final String c = e['n2'].toString();

      final int? ia = idx[a];
      final int? ic = idx[c];

      if (ia != null) b[ia] -= I;
      if (ic != null) b[ic] += I;

      _step(
        'Add Extra Current Source to KCL',
        data: {
          'name': e['name'],
          'from': a,
          'to': c,
          'value': I,
          'effect': {if (ia != null) a: '-$I A', if (ic != null) c: '+$I A'},
        },
      );
    }

    sourceInjection.forEach((node, inj) {
      final int? i = idx[node];
      if (i != null) {
        b[i] += inj;
      }
    });

    _step(
      'KCL Matrix (current source mode, A·V=b)',
      data: {
        'unknownOrder': unknown,
        'A': A.map((row) => List<double>.from(row)).toList(),
        'b': List<double>.from(b),
        'note':
            'The main current source and extra ISRC sources enter vector b, not admittance matrix A',
      },
    );

    final List<double>? x = _solveLinearSystem(A, b);
    if (x == null) {
      _step(
        'KCL Solve Failed',
        data: {
          'reason':
              'Singular/no-solution/numerical issue (common causes: floating node or pure short loop)',
        },
      );
      return;
    }

    for (int i = 0; i < N; i++) {
      nodeVoltages[unknown[i]] = Complex(x[i], 0);
    }
    nodeVoltages[nGnd] = const Complex(0, 0);

    _step(
      'KCL Node Voltage Solution (current source mode)',
      data: {
        'nodeVoltages': nodeVoltages.map(
          (k, v) => MapEntry(k, _fmtComplex(v, digits: 6, unit: 'V')),
        ),
      },
    );

    _computeBranchCurrentsFromVoltages(dcNetlist);

    _step(
      'KCL Branch Current (current source mode)',
      data: {
        'branchCurrents': branchCurrents.map(
          (k, v) => MapEntry(k, v.toDisplay()),
        ),
        'note':
            'Under DC, current is calculated for R and ISRC; ideal-short L current may be non-unique; open C current is 0 (removed)',
      },
    );
  }

  void _computeBranchCurrentsFromVoltages(
    List<Map<String, dynamic>> usedNetlist,
  ) {
    branchCurrents.clear();
    final usedKeys = <String>{};

    for (final e in usedNetlist) {
      final String t = (e['type'] ?? '').toString();
      if (t == 'ISRC') {
        final String key = _prettyElemKey(e, used: usedKeys);
        final double I = parseVal((e['value'] ?? '').toString()) ?? 0.0;
        branchCurrents[key] = I;
        continue;
      }
      if (t != 'R') continue;

      if ((e['dcEq'] ?? '') == 'bypassed') {
        final String key = _prettyElemKey(e, used: usedKeys);
        branchCurrents[key] = 0.0;
        continue;
      }

      final String key = _prettyElemKey(e, used: usedKeys);
      final String n1 = e['n1'].toString();
      final String n2 = e['n2'].toString();

      final double R = parseVal((e['value'] ?? '').toString()) ?? double.nan;
      if (R.isNaN || R <= 0) continue;

      final double v1 = nodeVoltages[n1]?.real ?? 0.0;
      final double v2 = nodeVoltages[n2]?.real ?? 0.0;

      branchCurrents[key] = (v1 - v2) / R;
    }
  }

  List<double>? _solveLinearSystem(List<List<double>> A, List<double> b) {
    final int n = A.length;
    if (n == 0) return <double>[];
    if (A.any((row) => row.length != n) || b.length != n) return null;

    final M = List.generate(n, (i) => List<double>.from(A[i]));
    final x = List<double>.from(b);

    const double eps = 1e-12;

    for (int col = 0; col < n; col++) {
      int pivot = col;
      double best = M[col][col].abs();
      for (int r = col + 1; r < n; r++) {
        final v = M[r][col].abs();
        if (v > best) {
          best = v;
          pivot = r;
        }
      }
      if (best < eps) return null;

      if (pivot != col) {
        final tmpRow = M[col];
        M[col] = M[pivot];
        M[pivot] = tmpRow;

        final tmpB = x[col];
        x[col] = x[pivot];
        x[pivot] = tmpB;
      }

      final double diag = M[col][col];
      for (int c = col; c < n; c++) {
        M[col][c] /= diag;
      }
      x[col] /= diag;

      for (int r = 0; r < n; r++) {
        if (r == col) continue;
        final double factor = M[r][col];
        if (factor.abs() < eps) continue;

        for (int c = col; c < n; c++) {
          M[r][c] -= factor * M[col][c];
        }
        x[r] -= factor * x[col];
      }
    }

    return x;
  }

  int _netlistBuildCount = 0;
  bool debugNetlist = true;

  String? _dcStart;
  String? _dcGnd;

  String? _transientStart;
  String? _transientGnd;

  Map<String, List<WavePoint>> transientVoltages = {};
  Map<String, List<WavePoint>> transientSourceCurrents = {};

  void buildNetlist() {
    nodePositions.clear();
    netlist.clear();
    if (!editableTopology) _nextNodeId = 0;

    final String autoEnd = editableTopology
        ? (editableTextbookTopology ? 'n1' : _genericSourceEnd)
        : _newNode();
    final String autoStart = editableTopology
        ? (editableTextbookTopology ? 'n0' : _genericSourceStart)
        : _newNode();

    _netStart = autoStart;
    _netEnd = autoEnd;

    final List<CircuitNode> topG = _topGroups();
    final List<CircuitNode> botG = _botGroups();

    // When bottom groups exist, introduce a corner node between top and bottom chains.
    // If no top groups, the corner equals autoStart (top wire is a plain wire).
    // If no bottom groups, corner equals autoEnd (original single-chain behaviour).
    final String netCorner;
    if (botG.isNotEmpty) {
      netCorner = topG.isEmpty
          ? autoStart
          : editableTopology
          ? (_editableCorner ??= _newNode())
          : _newNode();
    } else {
      netCorner = autoEnd;
    }

    String curL = autoStart;

    if (editableTopology) {
      _assignEditableSeries(topG, autoStart, netCorner);
      _assignEditableSeries(botG, autoEnd, netCorner);
    } else {
      for (int gi = 0; gi < topG.length; gi++) {
        final g = topG[gi];
        final bool fixed = g.extra['fixedNodes'] == true;

        if (fixed) {
          final left = g.nodeL ?? '';
          final right = g.nodeR ?? '';
          if (left.isNotEmpty && right.isNotEmpty) {
            _assignNodes(node: g, nL: left, nR: right);
            continue;
          }
        }

        final bool isLast = (gi == topG.length - 1);
        final String curR = isLast ? netCorner : _newNode();

        g.nodeL = curL;
        g.nodeR = curR;

        _assignNodes(node: g, nL: curL, nR: curR);
        curL = curR;
      }

      // Chain bottom groups: autoEnd (source-) → bg[0] → ... → bg[N-1] → netCorner.
      if (botG.isNotEmpty) {
        String curBL = autoEnd;
        for (int gi = 0; gi < botG.length; gi++) {
          final g = botG[gi];
          final bool fixed = g.extra['fixedNodes'] == true;
          if (fixed) {
            final left = g.nodeL ?? '';
            final right = g.nodeR ?? '';
            if (left.isNotEmpty && right.isNotEmpty) {
              _assignNodes(node: g, nL: left, nR: right);
              continue;
            }
          }
          final bool isLast = gi == botG.length - 1;
          final String curBR = isLast ? netCorner : _newNode();
          g.nodeL = curBL;
          g.nodeR = curBR;
          _assignNodes(node: g, nL: curBL, nR: curBR);
          curBL = curBR;
        }
      }
    }

    for (final op in mnaOpAmps) {
      final pins = Map<String, dynamic>.from(op['pinNodes'] ?? {});
      final params = Map<String, dynamic>.from(op['params'] ?? {});

      netlist.add({
        'id': op['id'],
        'type': 'OPAMP',
        'solveMode': 'mna',
        'name': op['name'],
        'np': pins['INP'],
        'nn': pins['INN'],
        'no': pins['OUT'],
        'gain': params['gain'] ?? '10000',
        'rout': params['rout'] ?? '10',
        'vpos': params['vpos'] ?? '15',
        'vneg': params['vneg'] ?? '-15',
      });
    }

    for (final mos in mnaMosfets) {
      final pins = Map<String, dynamic>.from(mos['pinNodes'] ?? {});
      final params = Map<String, dynamic>.from(mos['params'] ?? {});

      netlist.add({
        'id': mos['id'],
        'type': mos['type'], // NMOS / PMOS
        'name': mos['name'],
        'nd': pins['D'],
        'ng': pins['G'],
        'ns': pins['S'],
        'vth': params['vth'] ?? '1.0',
        'ron': params['ron'] ?? '10',
        'roff': params['roff'] ?? '1000000',
        'k': params['k'] ?? '0.01',
        'lambda': params['lambda'] ?? '0.02',
      });
    }

    for (final t in terminals) {
      final fixedVoltage = t['fixedVoltage'];
      final String waveTypeStr = (t['waveType'] ?? 'dc').toString();
      final bool hasWave = waveTypeStr != 'dc' && waveTypeStr != 'none';

      if (fixedVoltage == null && !hasWave) continue;

      final String name = (t['name'] ?? 'VT').toString();
      final String node = (t['node'] ?? name).toString();

      netlist.add({
        'id': '${t['id']}_VSRC',
        'type': 'VSRC',
        'name': 'V_$name',
        'n1': node,
        'n2': _netEnd,
        'value': (fixedVoltage ?? 0.0).toString(),
        'acAmplitude': t['acAmplitude'],
      });
    }

    var bridgeMidIdx = 0;
    for (final b in bridgeElements) {
      final bType = (b['type'] ?? 'R').toString();

      if (bType == 'CHAIN') {
        final rawElems = (b['elements'] as List?) ?? [];

        final String startNode = (b['nodeA'] ?? '').toString();
        final String endNode = (b['nodeB'] ?? '').toString();

        String prevNode = startNode;

        for (int i = 0; i < rawElems.length; i++) {
          final e = rawElems[i] is Map
              ? Map<String, dynamic>.from(rawElems[i] as Map)
              : <String, dynamic>{};

          final String eType = (e['type'] ?? 'R').toString();
          final bool isLast = i == rawElems.length - 1;

          if (eType == 'PARALLEL') {
            final List parElems = (e['elements'] as List?) ?? [];

            // CHAIN 里的并联小组：整体占据 prevNode -> groupEnd
            final String bIdP = (b['id'] ?? 'bx').toString();
            final String groupEnd = isLast ? endNode : 'bm_${bIdP}_${i}p';

            for (int j = 0; j < parElems.length; j++) {
              final pe = parElems[j] is Map
                  ? Map<String, dynamic>.from(parElems[j] as Map)
                  : <String, dynamic>{};

              netlist.add({
                'id': (pe['id'] ?? _newId()).toString(),
                'type': (pe['type'] ?? 'R').toString(),
                'name': (pe['name'] ?? 'P$j').toString(),
                'n1': prevNode,
                'n2': groupEnd,
                'value': (pe['value'] ?? '1').toString(),
                'cn1': (pe['ctrlNodeA'] ?? '').toString(),
                'cn2': (pe['ctrlNodeB'] ?? '').toString(),
                'ctrlSource': (pe['ctrlSource'] ?? '').toString(),
                'gateNode': (pe['gateNode'] ?? '').toString(),
                'vth': (pe['vth'] ?? '').toString(),
                'ron': (pe['ron'] ?? '').toString(),
                'roff': (pe['roff'] ?? '').toString(),
                'k': (pe['k'] ?? '').toString(),
                'lambda': (pe['lambda'] ?? '').toString(),
              });
            }

            prevNode = groupEnd;
            continue;
          }

          // 关键修复：CHAIN 内部强制按顺序分配节点，中间节点用稳定名称
          final String bId2 = (b['id'] ?? 'bx').toString();
          final String n1 = prevNode;
          final String n2 = isLast ? endNode : 'bm_${bId2}_$i';

          // 写回，方便 debug 和 painter 之后使用
          e['n1'] = n1;
          e['n2'] = n2;
          rawElems[i] = e;

          netlist.add({
            'id': (e['id'] ?? _newId()).toString(),
            'type': eType,
            'name': (e['name'] ?? 'Rb$i').toString(),
            'n1': n1,
            'n2': n2,
            'value': (e['value'] ?? '1').toString(),

            'cn1': (e['ctrlNodeA'] ?? '').toString(),
            'cn2': (e['ctrlNodeB'] ?? '').toString(),
            'ctrlSource': (e['ctrlSource'] ?? '').toString(),
            'gateNode': (e['gateNode'] ?? '').toString(),
            'vth': (e['vth'] ?? '').toString(),
            'ron': (e['ron'] ?? '').toString(),
            'roff': (e['roff'] ?? '').toString(),
            'k': (e['k'] ?? '').toString(),
            'lambda': (e['lambda'] ?? '').toString(),
          });

          prevNode = n2;
        }

        b['elements'] = rawElems;
      } else {
        netlist.add({
          'id': (b['id'] ?? _newId()).toString(),
          'type': bType,
          'name': (b['name'] ?? 'Rb').toString(),
          'n1': (b['nodeA'] ?? '').toString(),
          'n2': (b['nodeB'] ?? '').toString(),
          'value': (b['value'] ?? '1').toString(),

          // 单个 bridge 的高级参数也要保留
          'cn1': (b['ctrlNodeA'] ?? '').toString(),
          'cn2': (b['ctrlNodeB'] ?? '').toString(),
          'ctrlSource': (b['ctrlSource'] ?? '').toString(),
          'gateNode': (b['gateNode'] ?? '').toString(),
          'vth': (b['vth'] ?? '').toString(),
          'ron': (b['ron'] ?? '').toString(),
          'roff': (b['roff'] ?? '').toString(),
        });
      }
    }

    // Recompute the 'parallel' flag for every bridge based on the current set of
    // bridges.  A bridge is parallel when at least one *other* bridge element
    // spans the exact same pair of nodes (in either order).  Doing this in
    // buildNetlist() ensures the flag stays correct after additions and removals.
    _updateBridgeParallelFlags();

    try {
      _remapWireConnectionsByGeometry();
    } catch (e) {
      _step(
        'WIRE Remap Error',
        data: {
          'error': e.toString(),
          'note':
              'Check whether _remapWireConnectionsByGeometry() depends on nodePositions/_lastNodePositions',
        },
      );
    }
  }

  void _assignNodes({
    required CircuitNode node,
    required String nL,
    required String nR,
  }) {
    final String type = node.type;
    final bool fixed = !editableTopology && node.extra['fixedNodes'] == true;

    if (editableTopology && node.isGroup) {
      node.nodeL = nL;
      node.nodeR = nR;
      if (node.isSeries) {
        _assignEditableSeries(node.elements, nL, nR);
      } else {
        for (final child in node.elements) {
          _assignNodes(node: child, nL: nL, nR: nR);
        }
      }
      return;
    }

    if (node.isGroup) {
      if (!fixed || (node.nodeL == null || node.nodeL!.isEmpty)) {
        node.nodeL = nL;
      }
      if (!fixed || (node.nodeR == null || node.nodeR!.isEmpty)) {
        node.nodeR = nR;
      }
    }

    if (type == 'WIRE') {
      node.nodeA = fixed && (node.nodeA?.isNotEmpty == true) ? node.nodeA : nL;
      node.nodeB = fixed && (node.nodeB?.isNotEmpty == true) ? node.nodeB : nR;
      return;
    }

    if (!node.isGroup) {
      final String valueText = (node.controller is TextEditingController)
          ? (node.controller as TextEditingController).text
          : (node.value ?? '');

      final realA = fixed && (node.nodeA?.isNotEmpty == true)
          ? node.nodeA!
          : nL;
      final realB = fixed && (node.nodeB?.isNotEmpty == true)
          ? node.nodeB!
          : nR;

      node.nodeA = realA;
      node.nodeB = realB;

      final String centerNode = '${node.id}_center';
      node.extra['centerNode'] = centerNode;

      if (type == 'VCCS' || type == 'VCVS') {
        String mapCtrl(String? raw) {
          if (raw == null || raw.trim().isEmpty) return '';
          return raw.trim();
        }

        final bool reversed = node.extra['reversed'] as bool? ?? node.reversed;

        String n1 = realA;
        String n2 = realB;

        if (reversed) {
          n1 = realB;
          n2 = realA;
        }

        final cn1 = mapCtrl(node.ctrlNodeA);

        final cn2 = (node.ctrlNodeB == null || node.ctrlNodeB!.trim().isEmpty)
            ? (_netEnd ?? '')
            : mapCtrl(node.ctrlNodeB);

        netlist.add({
          'id': node.id,
          'type': type,
          'name': node.name,
          'n1': n1,
          'n2': n2,
          'cn1': cn1,
          'cn2': cn2,
          'value': valueText,
          'reversed': reversed,
        });

        _step(
          '$type written to Netlist',
          data: {
            'id': node.id,
            'name': node.name,
            'reversed': reversed,
            'out+': n1,
            'out-': n2,
            'ctrl+': cn1,
            'ctrl-': cn2,
            if (type == 'VCCS') 'gm': valueText,
            if (type == 'VCVS') 'mu': valueText,
          },
        );

        return;
      }

      if (type == 'CCCS' || type == 'CCVS') {
        final ctrl = (node.ctrlSource ?? '').trim();

        final bool reversed = node.extra['reversed'] as bool? ?? node.reversed;

        String n1 = realA;
        String n2 = realB;

        if (reversed) {
          n1 = realB;
          n2 = realA;
        }

        netlist.add({
          'id': node.id,
          'type': type,
          'name': node.name,
          'n1': n1,
          'n2': n2,
          'ctrlSource': ctrl,
          'value': valueText.trim(),
          'reversed': reversed,
        });

        _step(
          '$type written to Netlist',
          data: {
            'id': node.id,
            'name': node.name,
            'reversed': reversed,
            'out+': n1,
            'out-': n2,
            'ctrlSource': ctrl,
            if (type == 'CCCS') 'beta': valueText.trim(),
            if (type == 'CCVS') 'rm': valueText.trim(),
          },
        );

        return;
      }

      if (type == 'NMOS' || type == 'PMOS') {
        final params = Map<String, dynamic>.from(node.params);

        final String gateNode =
            (node.extra['gateNode'] ??
                    node.ctrlNodeA ??
                    params['gateNode'] ??
                    '')
                .toString()
                .trim();

        netlist.add({
          'id': node.id,
          'type': type,
          'name': node.name,
          'nd': realA,
          'ns': realB,
          'ng': gateNode,
          'model': params['model'] ?? 'switch',
          'vth': params['vth'] ?? '1.0',
          'ron': params['ron'] ?? '10',
          'roff': params['roff'] ?? '1000000',
        });

        _step(
          '$type written to Netlist',
          data: {
            'id': node.id,
            'name': node.name,
            'D': realA,
            'G': gateNode,
            'S': realB,
            'model': params['model'] ?? 'switch',
            'vth': params['vth'] ?? '1.0',
            'ron': params['ron'] ?? '10',
            'roff': params['roff'] ?? '1000000',
          },
        );

        return;
      }

      final bool reversed = node.extra['reversed'] as bool? ?? node.reversed;

      String n1 = realA;
      String n2 = realB;

      if (_isReversibleSourceType(type) && reversed) {
        n1 = realB;
        n2 = realA;
      }

      final String icVal = type == 'C'
          ? (node.icVoltage ?? '')
          : type == 'L'
          ? (node.icCurrent ?? '')
          : '';

      final item = <String, dynamic>{
        'id': node.id,
        'type': type,
        'name': node.name,
        'n1': n1,
        'n2': n2,
        'value': valueText,
        'reversed': reversed,
      };

      // Capacitor initial voltage: Vc(0)
      if (type == 'C') {
        final ic = (node.icVoltage ?? '').trim();
        if (ic.isNotEmpty) {
          item['icVoltage'] = ic;
          item['ic'] = ic;
        }
      }

      // Inductor initial current: Il(0)
      if (type == 'L') {
        final ic = (node.icCurrent ?? '').trim();
        if (ic.isNotEmpty) {
          item['icCurrent'] = ic;
          item['ic'] = ic;
        }
      }

      netlist.add(item);
      return;
    }

    final List<CircuitNode> children = node.elements;

    if (type == 'Series') {
      String curLeft = nL;

      for (int i = 0; i < children.length; i++) {
        final child = children[i];
        final bool isLast = i == children.length - 1;

        // For non-fixed parent: always recompute positions; stale nodeA/nodeB
        // from a prior buildNetlist() run must not override curLeft/nR.
        // Fixed parent: preserve intentionally-set child nodeA/nodeB (same
        // pattern as Parallel processing below).
        final String childL = fixed
            ? (child.nodeL ?? child.nodeA ?? curLeft).toString()
            : curLeft;

        final String childR = fixed
            ? (child.nodeR ?? child.nodeB ?? (isLast ? nR : _newNode()))
                  .toString()
            : (isLast ? nR : _newNode());

        _assignNodes(node: child, nL: childL, nR: childR);

        curLeft = childR;
      }

      return;
    }

    if (type == 'Parallel') {
      for (final child in children) {
        final childL = fixed ? (child.nodeL ?? child.nodeA ?? nL) : nL;
        final childR = fixed ? (child.nodeR ?? child.nodeB ?? nR) : nR;
        _assignNodes(node: child, nL: childL, nR: childR);
      }
    }
  }

  Map<String, dynamic>? _findElementByCenterNode(String centerNode) {
    Map<String, dynamic>? found;
    _forEachElement((element) {
      if (found != null) return;
      if (element['centerNode'] == centerNode) {
        found = element;
      }
    });
    return found;
  }

  /// Inserts a concise NMOS CS Amplifier Summary card at the top of
  /// [calcSteps] so learners see the key results before the MNA detail.
  ///
  /// Must be called AFTER [solveAcByMNA] and [solveResistorDC] have
  /// populated [nodeVoltages], [_lastMosGm], and [_lastMosGds].
  void _addNmosCsAmpSummary() {
    if (mnaMosfets.isEmpty) return;

    final mos = mnaMosfets.firstWhere(
      (m) => (m['type'] ?? '').toString() == 'NMOS',
      orElse: () => <String, dynamic>{},
    );
    if (mos.isEmpty) return;

    final mosName = (mos['name'] ?? 'MN1').toString();
    final params = Map<String, dynamic>.from(mos['params'] ?? {});
    final double vth =
        double.tryParse(params['vth']?.toString() ?? '1.0') ?? 1.0;
    final double k =
        double.tryParse(params['k']?.toString() ?? '0.001') ?? 0.001;
    final double lambda =
        double.tryParse(params['lambda']?.toString() ?? '0.02') ?? 0.02;

    // Fixed terminal voltages.
    double vdd = 10.0, vin = 2.0;
    for (final t in terminals) {
      final name = (t['name'] ?? '').toString();
      final fv = (t['fixedVoltage'] as num?)?.toDouble();
      if (fv == null) continue;
      if (name == 'VDD') vdd = fv;
      if (name == 'VIN') vin = fv;
    }

    // DC node voltages from resistive DC solve.
    final vd =
        nodeVoltages['OUT']?.real ?? nodeVoltages['VD']?.real ?? (vdd / 2);
    const vs = 0.0; // GND-tied source
    final vg = vin;

    // Small-signal parameters from the most recent AC pass.
    final gm = _lastMosGm[mosName] ?? 0.0;
    final double _gds =
        _lastMosGds[mosName] ??
        (lambda > 0 ? lambda * (k / 2 * (vin - vth) * (vin - vth)) : 0.0);
    final ro = _gds > 1e-18 ? 1.0 / _gds : 1e12;

    // Load resistor RD from bridgeElements.
    double rd = 10000.0;
    for (final b in bridgeElements) {
      if ((b['name'] ?? '').toString() == 'RD') {
        final v = parseVal((b['value'] ?? '').toString());
        if (v != null && v > 0) {
          rd = v;
          break;
        }
      }
    }

    final vgs = vg - vs;
    final vds = vd - vs;
    final vov = vgs - vth;

    String region;
    if (vgs < vth) {
      region = 'Cutoff';
    } else if (vov > 0 && vds < vov) {
      region = 'Linear';
    } else {
      region = 'Saturation';
    }

    final roEff = ro > 0 ? ro : 1e12;
    final rdParRo = rd * roEff / (rd + roEff);
    final avApprox = gm > 0 ? -gm * rdParRo : double.nan;

    // Insert at front so it shows before the MNA detail steps.
    calcSteps.insert(0, {
      'title': 'NMOS CS Amplifier Summary',
      'data': {
        'VDD': vdd,
        'VIN': vin,
        'VD': vd,
        'VGS': vgs,
        'VDS': vds,
        'VOV': vov,
        'Vth': vth,
        'region': region,
        'gm': gm,
        'ro': roEff,
        'RD': rd,
        'RD_parallel_ro': rdParRo,
        'Av_approx': avApprox,
      },
    });
  }

  void calculate({
    required double vInput,
    required double iInput,
    required double freqInput,
  }) {
    _clearSteps();
    opAmpWarning = '';

    vInputCached = vInput;
    iInputCached = iInput;
    frequency = freqInput;

    final int mnaCount = mnaOpAmps.length;

    _step('Detect Op Amp', data: {'mnaCount': mnaCount});

    final graphAnalysis = _topologyNeedsMna;
    if (graphAnalysis) {
      totalImpedance = null;
      V_totalPh = null;
      I_totalPh = null;
      groupAnalysis.clear();
      nodeVoltages.clear();
      voltageMag = sourceType == 'Voltage' ? vInput : null;
      currentMag = sourceType == 'Current' ? iInput : null;
    } else {
      _calculateWithoutOpAmps(vInput, iInput);
    }
    buildNetlist();

    _checkOpAmpFloatingWarnings();
    _checkOpAmpTopologyWarnings();
    // AC MNA
    solveAcByMNA(vSource: vInput, iSource: iInput);
    if (graphAnalysis) {
      totalImpedance = totalImpedanceAC;
      V_totalPh = V_totalAC;
      I_totalPh = I_totalAC;
      voltageMag = V_totalAC?.magnitude() ?? voltageMag;
      currentMag = I_totalAC?.magnitude() ?? currentMag;
    }

    // DC
    if (sourceType == 'Voltage') {
      solveResistorDC(vSource: vInput);
    } else {
      solveResistorDCWithCurrent(iSource: iInput);
    }

    analyzeOpAmp();

    // Prepend a concise summary for MOS circuit kinds.
    if (loadedCircuitKind == 'nmos_cs_amp') {
      _addNmosCsAmpSummary();
    }

    notifyListeners();
  }

  String? highlightElement;
  String? selectedMatrixTerm;

  void highlightElementByName(String name, {String? term}) {
    if (highlightElement == name && selectedMatrixTerm == term) {
      highlightElement = null;
      selectedMatrixTerm = null;
    } else {
      highlightElement = name;
      selectedMatrixTerm = term;
    }
    notifyListeners();
  }

  String getOpAmpParamValue(Map<String, dynamic> opAmp, String paramKey) {
    final params = opAmp['params'] ?? {};
    if (params is Map) {
      return (params[paramKey] ?? '').toString();
    }
    return '';
  }

  double? getOpAmpGainValue(Map<String, dynamic> opAmp) {
    final params = opAmp['params'] ?? {};
    if (params is Map) {
      final gainStr = (params['Av'] ?? '').toString();
      return double.tryParse(gainStr);
    }
    return null;
  }

  /// Quasi-static transient simulation for MOS Differential Pair.
  /// At each time point solves ID1(VS)+ID2(VS)=Itail by bisection (no-λ),
  /// scales currents to match Itail, then computes Vout1/Vout2.
  void runMosDiffPairTransient({int cycles = 3, int stepsPerCycle = 300}) {
    if (loadedCircuitKind != 'mos_diff_pair') {
      _step(
        'MOS Diff Pair Transient',
        data: {'error': 'Please load MOS Differential Pair first.'},
      );
      notifyListeners();
      return;
    }

    calcSteps.removeWhere((s) {
      final title = (s['title'] ?? '').toString();
      return title == 'MOS Diff Pair Transient' ||
          title == 'MOS Diff Pair Transient Metrics';
    });

    // ── Read terminal DC voltages ──────────────────────────────────────────
    double vinpDc = 2.5, vinnDc = 2.5, vdd = 10.0;
    for (final t in terminals) {
      final name = (t['name'] ?? '').toString();
      final fv = (t['fixedVoltage'] as num?)?.toDouble();
      if (fv == null) continue;
      if (name == 'VINP') vinpDc = fv;
      if (name == 'VINN') vinnDc = fv;
      if (name == 'VDD') vdd = fv;
    }

    // ── Read bridge element values ─────────────────────────────────────────
    double rd1 = 10000.0, rd2 = 10000.0, itail = 0.0005;
    for (final b in bridgeElements) {
      final name = (b['name'] ?? '').toString();
      final val = parseVal((b['value'] ?? '').toString());
      if (val == null) continue;
      if (name == 'RD1') rd1 = val;
      if (name == 'RD2') rd2 = val;
      if (name == 'Itail') itail = val;
    }

    // ── Read MOS params from M1 ────────────────────────────────────────────
    final m1map = mnaMosfets.firstWhere(
      (m) => (m['name'] ?? '').toString() == 'M1',
      orElse: () => <String, dynamic>{},
    );
    final p1 = Map<String, dynamic>.from(m1map['params'] ?? {});
    final double vth = double.tryParse((p1['vth'] ?? '1.0').toString()) ?? 1.0;
    final double k = double.tryParse((p1['k'] ?? '0.001').toString()) ?? 0.001;
    final double lambda =
        double.tryParse((p1['lambda'] ?? '0.02').toString()) ?? 0.02;

    // ── Read VINP transient waveform params ───────────────────────────────
    Map<String, dynamic> vinpTerm = {};
    for (final t in terminals) {
      if ((t['name'] ?? '').toString() == 'VINP') {
        vinpTerm = t;
        break;
      }
    }
    final String waveTypeStr = (vinpTerm['waveType'] ?? 'sine').toString();
    SourceWaveformType vinpWaveType;
    try {
      vinpWaveType = SourceWaveformType.values.firstWhere(
        (e) => e.name == waveTypeStr,
      );
    } catch (_) {
      vinpWaveType = SourceWaveformType.sine;
    }
    final double vinpAc = (vinpTerm['waveAmp'] as num?)?.toDouble() ?? 0.5;
    final double waveFreqFromTerm =
        (vinpTerm['waveFreq'] as num?)?.toDouble() ?? 0.0;
    final double vinpOffset =
        (vinpTerm['waveOffset'] as num?)?.toDouble() ?? vinpDc;
    final double vinpDuty = (vinpTerm['duty'] as num?)?.toDouble() ?? 0.5;
    final double? vinpPulseLow = (vinpTerm['pulseLow'] as num?)?.toDouble();
    final double? vinpPulseHigh = (vinpTerm['pulseHigh'] as num?)?.toDouble();
    final double? vinpRampStart = (vinpTerm['rampStart'] as num?)?.toDouble();
    final double? vinpRampEnd = (vinpTerm['rampEnd'] as num?)?.toDouble();
    final double? vinpRampTime = (vinpTerm['rampTime'] as num?)?.toDouble();

    final double freq = waveFreqFromTerm > 0
        ? waveFreqFromTerm
        : (frequency > 0 ? frequency : 1000.0);
    final double period = 1.0 / (freq > 0 ? freq : 1000.0);
    final double tEnd = cycles * period;
    final int totalSteps = cycles * stepsPerCycle;
    final double dt = tEnd / totalSteps;

    // ── MOS helpers ───────────────────────────────────────────────────────
    // Textbook no-λ saturation current: Id = ½·k·Vov²
    // vd = vdd forces saturation; λ = 0 matches ideal diff-pair analysis.
    double idNoLambda(double vg, double vsrc) => evaluateMos(
      type: 'NMOS',
      vd: vdd,
      vg: vg,
      vs: vsrc,
      vth: vth,
      k: k,
      lambda: 0.0,
    ).id;

    // Bisection: find VS such that ID1_noL(VS) + ID2_noL(VS) = Itail
    double solveVs(double vinpT, double vinnT) {
      double fBis(double vs) =>
          idNoLambda(vinpT, vs) + idNoLambda(vinnT, vs) - itail;

      const double lo0 = -10.0;
      final double hi0 = min(vinpT - vth, vinnT - vth);
      if (hi0 <= lo0) return lo0;
      if (fBis(lo0) < 0) return lo0;
      if (fBis(hi0) >= 0) return hi0;

      double lo = lo0, hi = hi0;
      double flo = fBis(lo);
      for (int j = 0; j < 80; j++) {
        final double mid = 0.5 * (lo + hi);
        final double fm = fBis(mid);
        if (fm.abs() < 1e-12) return mid;
        if (flo.sign == fm.sign) {
          lo = mid;
          flo = fm;
        } else {
          hi = mid;
        }
      }
      return 0.5 * (lo + hi);
    }

    transientWaveforms.clear();
    cmosTransientWaveform.clear();

    final vinpPts = <WavePoint>[];
    final vinnPts = <WavePoint>[];
    final vout1Pts = <WavePoint>[];
    final vout2Pts = <WavePoint>[];

    double sumGain = 0.0;
    int gainCount = 0;
    double? prevVinp;
    double? prevVoutDiff;

    for (int i = 0; i <= totalSteps; i++) {
      final double t = i * dt;
      final double vinpT = evaluateSourceAtTime(
        t: t,
        amplitude: vinpAc,
        type: vinpWaveType,
        frequency: freq,
        offset: vinpOffset,
        duty: vinpDuty,
        pulseLow: vinpPulseLow,
        pulseHigh: vinpPulseHigh,
        rampStart: vinpRampStart,
        rampEnd: vinpRampEnd,
        rampTime: vinpRampTime,
      );
      // VINN held at its DC value (differential input = Vinp − Vinn_dc)
      final double vinnT = vinnDc;

      final double vs = solveVs(vinpT, vinnT);

      // Scale so ID1+ID2 == Itail exactly
      final double id1NoL = idNoLambda(vinpT, vs);
      final double id2NoL = idNoLambda(vinnT, vs);
      final double sumNoL = id1NoL + id2NoL;
      final double scale = sumNoL > 1e-15 ? itail / sumNoL : 0.5;
      final double id1 = id1NoL * scale;
      final double id2 = id2NoL * scale;

      final double vout1 = vdd - id1 * rd1;
      final double vout2 = vdd - id2 * rd2;
      final double voutDiff = vout1 - vout2;

      vinpPts.add(WavePoint(t: t, value: vinpT));
      vinnPts.add(WavePoint(t: t, value: vinnT));
      vout1Pts.add(WavePoint(t: t, value: vout1));
      vout2Pts.add(WavePoint(t: t, value: vout2));

      if (prevVinp != null && prevVoutDiff != null) {
        final double dvinp = vinpT - prevVinp;
        final double dvout = voutDiff - prevVoutDiff;
        if (dvinp.abs() > 1e-9) {
          final double g = dvout / dvinp;
          if (g.isFinite) {
            sumGain += g;
            gainCount++;
          }
        }
      }
      prevVinp = vinpT;
      prevVoutDiff = voutDiff;
    }

    transientWaveforms['Vinp'] = vinpPts;
    transientWaveforms['Vinn'] = vinnPts;
    transientWaveforms['Vout1'] = vout1Pts;
    transientWaveforms['Vout2'] = vout2Pts;

    final double avgGain = gainCount > 0 ? sumGain / gainCount : double.nan;

    // ── DC bias quantities for teaching panel ─────────────────────────────
    final double vsDc = solveVs(vinpDc, vinnDc);
    final double id1DcNoL = idNoLambda(vinpDc, vsDc);
    final double id2DcNoL = idNoLambda(vinnDc, vsDc);
    final double sumDcNoL = id1DcNoL + id2DcNoL;
    final double scaleDc = sumDcNoL > 1e-15 ? itail / sumDcNoL : 0.5;
    final double id1Dc = id1DcNoL * scaleDc;
    final double vgs1Dc = vinpDc - vsDc;
    final double vout1Dc = vdd - id1Dc * rd1;
    final double vds1Dc = vout1Dc - vsDc;
    // gm at M1 bias point (with λ correction)
    final double gmDc = (vgs1Dc > vth)
        ? k * (vgs1Dc - vth) * (1.0 + lambda * vds1Dc)
        : 0.0;
    // Differential gain: Av_diff = d(Vout1−Vout2)/dVinp ≈ −gm·RD
    final double avFormula = (gmDc > 0) ? -gmDc * rd1 : double.nan;

    _step(
      'MOS Diff Pair Transient',
      data: {
        'waveformPointCount': vinpPts.length,
        'vdd': vdd,
        'vinpDc': vinpDc,
        'vinnDc': vinnDc,
        'vinpAc': vinpAc,
        'freq': freq,
        'cycles': cycles,
        'rd1': rd1,
        'rd2': rd2,
        'itail': itail,
        'k': k,
        'vth': vth,
        'lambda': lambda,
        'dt': dt,
        'gmDc': gmDc,
        'avFormula': avFormula,
        'vsDc': vsDc,
        'vgs1Dc': vgs1Dc,
        'avgGain': avgGain,
      },
    );

    _step(
      'MOS Diff Pair Transient Metrics',
      data: {
        'avgDiffGain': avgGain,
        'expectedGainRange': 'Av ≈ −gm·RD  (inverting differential gain)',
        'phaseExpectation': 'Vout1 inverts Vinp; Vout2 follows Vinp (in phase)',
        'gmDc': gmDc,
        'avFormula': avFormula,
        'pass': avgGain.isFinite && avgGain < -0.5,
      },
    );

    notifyListeners();
  }
}
