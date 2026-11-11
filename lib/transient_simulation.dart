import 'dart:math';
import 'complex.dart';

enum SourceWaveformType { dc, step, sine, square, pulse, ramp }

class WavePoint {
  final double t;
  final double value;

  const WavePoint({required this.t, required this.value});
}

class TransientState {
  final Map<String, double> capacitorVoltage = {};
  final Map<String, double> inductorCurrent = {};

  void reset() {
    capacitorVoltage.clear();
    inductorCurrent.clear();
  }
}

double evaluateSourceAtTime({
  required double t,
  required double amplitude,
  required SourceWaveformType type,
  double frequency = 0.0,
  double offset = 0.0,
  double phase = 0.0,
  double duty = 0.5,
  double? pulseLow,
  double? pulseHigh,
  double? rampStart,
  double? rampEnd,
  double? rampTime,
}) {
  switch (type) {
    case SourceWaveformType.dc:
      return offset + amplitude;

    case SourceWaveformType.step:
      return t >= 0 ? offset + amplitude : offset;

    case SourceWaveformType.sine:
      return offset + amplitude * sin(2 * pi * frequency * t + phase);

    case SourceWaveformType.square:
      if (frequency <= 0) return offset;

      final period = 1.0 / frequency;
      final eps = period * 1e-9;

      double tau = t % period;

      // Period boundary: 1T, 2T, 3T ... should start a new HIGH interval.
      if (tau.abs() < eps || (period - tau).abs() < eps) {
        tau = 0.0;
      }

      final half = 0.5 * period;

      // Falling edge: tau == 0.5T belongs to LOW.
      if ((tau - half).abs() < eps) {
        tau = half;
      }

      return offset + (tau < half ? amplitude : -amplitude);

    case SourceWaveformType.pulse:
      final lo = pulseLow ?? offset;
      final hi = pulseHigh ?? (offset + amplitude);
      if (frequency <= 0) return lo;

      final period = 1.0 / frequency;
      final highTime = duty.clamp(0.0, 1.0) * period;

      // Avoid floating-point boundary errors at t = D*T, T, 2T, ...
      final eps = period * 1e-9;

      double tau = t % period;

      // Treat values extremely close to 0 or T as the beginning of a new cycle.
      if (tau.abs() < eps || (period - tau).abs() < eps) {
        tau = 0.0;
      }

      // Boundary tau == highTime belongs to LOW interval.
      return tau < highTime - eps ? hi : lo;

    case SourceWaveformType.ramp:
      final vStart = rampStart ?? offset;
      final vEnd = rampEnd ?? (offset + amplitude);
      final tRise = (rampTime != null && rampTime > 0) ? rampTime : 1.0;
      if (t <= 0) return vStart;
      if (t >= tRise) return vEnd;
      return vStart + (vEnd - vStart) * (t / tRise);
  }
}

/// Waveform configuration for a single source in transient simulation.
class TransientSource {
  final SourceWaveformType type;
  final double amplitude;
  final double offset;
  final double frequency;
  final double phase;
  final double duty;

  /// Pulse-specific low and high levels.
  /// When non-null these override the offset/amplitude-derived values for
  /// the [SourceWaveformType.pulse] waveform.
  final double? low;
  final double? high;

  /// Ramp-specific parameters.
  /// [rampStart] and [rampEnd] are the start/end voltage levels;
  /// [rampTime] is the rise duration in seconds.
  final double? rampStart;
  final double? rampEnd;
  final double? rampTime;

  const TransientSource({
    this.type = SourceWaveformType.dc,
    required this.amplitude,
    this.offset = 0.0,
    this.frequency = 0.0,
    this.phase = 0.0,
    this.duty = 0.5,
    this.low,
    this.high,
    this.rampStart,
    this.rampEnd,
    this.rampTime,
  });

  double evaluate(double t) => evaluateSourceAtTime(
    t: t,
    amplitude: amplitude,
    type: type,
    frequency: frequency,
    offset: offset,
    phase: phase,
    duty: duty,
    pulseLow: low,
    pulseHigh: high,
    rampStart: rampStart,
    rampEnd: rampEnd,
    rampTime: rampTime,
  );
}

/// Companion-model and MNA detail captured at one time step.
///
/// All fields hold the values AFTER stamp but BEFORE Gaussian elimination,
/// so [A] and [b] are the "raw" MNA system for this step.
class TransientStepDetail {
  /// Evaluated waveform value for each named source (VSRC / ISRC) at time t.
  final Map<String, double> sourceValues;

  /// Equivalent conductance G_eq = C / Δt for each capacitor.
  final Map<String, double> geqForC;

  /// History-current injection I_hist = G_eq × V_C[k−1] into the KCL RHS
  /// for each capacitor.  Positive direction: current enters node n1.
  final Map<String, double> iHistForC;

  /// Equivalent conductance G_eq = Δt / L for each inductor.
  final Map<String, double> geqForL;

  /// Previous inductor current I_L[k−1] used as history source injection.
  final Map<String, double> iHistForL;

  /// Names of the MNA unknowns in row/column order.
  /// Node voltages come first (same order as [A] rows 0..n−1), then
  /// branch-current unknowns "I(VSRC_name)" for every VSRC / VCVS.
  final List<String> unknownNames;

  /// MNA conductance / augmented matrix A  (size × size), captured before
  /// Gaussian elimination so it still represents the physical system.
  final List<List<double>> A;

  /// RHS vector b (length = size), captured before Gaussian elimination.
  final List<double> b;

  /// Solution vector x = A⁻¹b returned by Gaussian elimination.
  final List<double> x;

  const TransientStepDetail({
    required this.sourceValues,
    required this.geqForC,
    required this.iHistForC,
    required this.geqForL,
    required this.iHistForL,
    required this.unknownNames,
    required this.A,
    required this.b,
    required this.x,
  });
}

/// Full snapshot of the simulator state at one recorded time step.
class TransientStepSnapshot {
  /// True for the t=0 constraint solve, before any integration step.
  final bool isInitialState;

  /// Step index k (0-based).
  final int k;

  /// Total number of time steps in the simulation.
  final int totalSteps;

  /// Simulation time t = k × Δt (seconds).
  final double t;

  /// Capacitor voltages before this step's solve (V_C[k−1]).
  final Map<String, double> capVoltageBefore;

  /// Inductor currents before this step's solve (I_L[k−1]).
  final Map<String, double> indCurrentBefore;

  /// Capacitor voltages after updating history (V_C[k]).
  final Map<String, double> capVoltageAfter;

  /// Inductor currents after updating history (I_L[k]).
  final Map<String, double> indCurrentAfter;

  /// MNA detail (matrices, companion values, solution).
  final TransientStepDetail detail;

  /// Node voltage results from the solution (includes GND = 0).
  final Map<String, double> nodeVoltages;

  const TransientStepSnapshot({
    this.isInitialState = false,
    required this.k,
    required this.totalSteps,
    required this.t,
    required this.capVoltageBefore,
    required this.indCurrentBefore,
    required this.capVoltageAfter,
    required this.indCurrentAfter,
    required this.detail,
    required this.nodeVoltages,
  });
}

/// Backward-Euler MNA transient simulator for RC/RL/RLC circuits.
///
/// Netlist format: List of maps with keys:
///   type ('R'|'C'|'L'|'VSRC'|'ISRC'|'VCCS'|'VCVS'), name, n1, n2, value
///   VCCS/VCVS also use cn1, cn2 as the controlling voltage nodes.
///
/// Ground node is [gndNode]. Source waveforms override static netlist values.
///
/// VSRC convention: V(n1) - V(n2) = value (n1 is + terminal).
/// ISRC convention: positive current exits n1 externally (enters n2 externally).
class TransientSimulator {
  final List<Map<String, dynamic>> netlist;
  final String gndNode;
  final double stopTime;
  final double timeStep;

  /// Key: source name (e.g. 'V1', 'VMAIN'). Overrides static netlist value.
  final Map<String, TransientSource> sourceConfig;

  final Map<String, double> _capVoltage = {};
  final Map<String, double> _indCurrent = {};

  /// Branch currents for voltage-like sources (VSRC/VCVS), keyed by name.
  ///
  /// Positive current follows the source output direction n1 -> n2.
  final Map<String, List<WavePoint>> sourceCurrents = {};

  /// Per-step snapshots populated during [run] when [captureStep] returns true.
  final List<TransientStepSnapshot> stepSnapshots = [];

  /// Set when ideal initial constraints cannot determine a consistent t=0
  /// solution. Positive-time steps still start from the specified ICs.
  String? initializationWarning;

  TransientSimulator({
    required this.netlist,
    required this.gndNode,
    required this.stopTime,
    required this.timeStep,
    this.sourceConfig = const {},
  });

  /// Runs the simulation and returns node voltage waveforms.
  ///
  /// Returns `Map<nodeName, List<WavePoint>>` for every node (including ground).
  ///
  /// [captureStep] — optional predicate `(k, totalSteps) → bool`.  When it
  /// returns `true` for step `k`, full MNA detail is captured and appended to
  /// [stepSnapshots].  Pass `null` (default) to skip all capture.
  Map<String, List<WavePoint>> run({
    bool Function(int k, int totalSteps)? captureStep,
  }) {
    _capVoltage.clear();
    _indCurrent.clear();
    sourceCurrents.clear();
    stepSnapshots.clear();
    initializationWarning = null;

    // Apply initial conditions from 'ic' field, defaulting to 0.
    for (final e in netlist) {
      final type = (e['type'] ?? '').toString();
      final name = (e['name'] ?? '').toString();
      if (type == 'C') {
        _capVoltage[name] = parseVal((e['ic'] ?? '').toString()) ?? 0.0;
      } else if (type == 'L') {
        _indCurrent[name] = parseVal((e['ic'] ?? '').toString()) ?? 0.0;
      }
    }

    final results = <String, List<WavePoint>>{};
    // Use the last index admitted by the time loop's half-step tolerance.
    // ceil() alone can point one step past the last sample, including when
    // floating-point division lands just above an integer. Snapshot selection
    // must use the actual final index so its last-step capture is reachable.
    var totalSteps = (stopTime / timeStep).ceil();
    if (totalSteps > 0 && totalSteps * timeStep > stopTime + timeStep * 0.5) {
      totalSteps--;
    }

    for (int i = 0; i <= totalSteps; i++) {
      final t = i * timeStep;
      if (t > stopTime + timeStep * 0.5) break;

      final bool doCapture = captureStep != null && captureStep(i, totalSteps);

      // Save reactive state BEFORE this step (needed for snapshot).
      final capBefore = doCapture
          ? Map<String, double>.from(_capVoltage)
          : const <String, double>{};
      final indBefore = doCapture
          ? Map<String, double>.from(_indCurrent)
          : const <String, double>{};

      final solution = _solveStep(
        t,
        initialState: i == 0,
        captureDetail: doCapture,
      );
      if (solution == null) {
        if (i == 0) {
          initializationWarning =
              'The initial conditions do not determine a '
              'unique, consistent solution at t=0. The first plotted point '
              'is at t=Δt; integration starts from the specified initial states.';
          continue;
        }
        break;
      }

      for (final entry in solution.nodeVoltages.entries) {
        results
            .putIfAbsent(entry.key, () => [])
            .add(WavePoint(t: t, value: entry.value));
      }

      for (final entry in solution.sourceCurrents.entries) {
        sourceCurrents
            .putIfAbsent(entry.key, () => [])
            .add(WavePoint(t: t, value: entry.value));
      }

      if (doCapture && solution.detail != null) {
        stepSnapshots.add(
          TransientStepSnapshot(
            isInitialState: i == 0,
            k: i,
            totalSteps: totalSteps,
            t: t,
            capVoltageBefore: capBefore,
            indCurrentBefore: indBefore,
            // Initialization keeps ICs unchanged; later solves update history.
            capVoltageAfter: Map<String, double>.from(_capVoltage),
            indCurrentAfter: Map<String, double>.from(_indCurrent),
            detail: solution.detail!,
            nodeVoltages: solution.nodeVoltages,
          ),
        );
      }
    }

    return results;
  }

  /// Choose independent initial capacitor-voltage constraints. Parallel
  /// capacitors with the same IC share one constraint rather than producing
  /// duplicate MNA rows. Conflicting ideal voltage constraints have no solution.
  List<Map<String, dynamic>>? _initialCapacitorConstraints(double t) {
    final edges = <String, Map<String, double>>{};
    bool? addConstraint(String a, String b, double voltage) {
      final pending = <(String, double)>[(a, 0)];
      final visited = <String>{};
      while (pending.isNotEmpty) {
        final (node, difference) = pending.removeLast();
        if (!visited.add(node)) continue;
        if (node == b) {
          final tolerance =
              1e-9 * max(1.0, max(voltage.abs(), difference.abs()));
          return (difference - voltage).abs() <= tolerance ? false : null;
        }
        for (final edge in (edges[node] ?? <String, double>{}).entries) {
          pending.add((edge.key, difference + edge.value));
        }
      }
      edges.putIfAbsent(a, () => {})[b] = voltage;
      edges.putIfAbsent(b, () => {})[a] = -voltage;
      return true;
    }

    for (final e in netlist.where((e) => e['type'] == 'VSRC')) {
      if (addConstraint(
            e['n1'].toString(),
            e['n2'].toString(),
            _evalSource(e, t),
          ) ==
          null) {
        return null;
      }
    }
    final constraints = <Map<String, dynamic>>[];
    for (final e in netlist.where((e) => e['type'] == 'C')) {
      if ((parseVal((e['value'] ?? '').toString()) ?? 0) <= 0) continue;
      final added = addConstraint(
        e['n1'].toString(),
        e['n2'].toString(),
        _capVoltage[(e['name'] ?? '').toString()] ?? 0,
      );
      if (added == null) return null;
      if (added) constraints.add(e);
    }
    return constraints;
  }

  _TransientStepSolution? _solveStep(
    double t, {
    bool initialState = false,
    bool captureDetail = false,
  }) {
    final dt = timeStep;

    // Collect all non-ground nodes that appear in supported elements.
    final nodeSet = <String>{};
    for (final e in netlist) {
      final type = (e['type'] ?? '').toString();
      if (type != 'R' &&
          type != 'C' &&
          type != 'L' &&
          type != 'VSRC' &&
          type != 'ISRC' &&
          type != 'VCCS' &&
          type != 'VCVS') {
        continue;
      }
      final n1 = (e['n1'] ?? '').toString();
      final n2 = (e['n2'] ?? '').toString();
      if (n1.isNotEmpty && n1 != gndNode) nodeSet.add(n1);
      if (n2.isNotEmpty && n2 != gndNode) nodeSet.add(n2);
      if (type == 'VCCS' || type == 'VCVS') {
        final cn1 = (e['cn1'] ?? '').toString();
        final cn2 = (e['cn2'] ?? '').toString();
        if (cn1.isNotEmpty && cn1 != gndNode) nodeSet.add(cn1);
        if (cn2.isNotEmpty && cn2 != gndNode) nodeSet.add(cn2);
      }
    }

    final nodes = nodeSet.toList()..sort();
    final nodeIdx = <String, int>{
      for (int i = 0; i < nodes.length; i++) nodes[i]: i,
    };

    // Voltage-like sources each add one extra unknown (branch current).
    final voltageSources = netlist.where((e) {
      final type = (e['type'] ?? '').toString();
      return type == 'VSRC' || type == 'VCVS';
    }).toList();

    final initialCapacitors = initialState
        ? _initialCapacitorConstraints(t)
        : <Map<String, dynamic>>[];
    if (initialCapacitors == null) return null;

    final n = nodes.length;
    final m = voltageSources.length + initialCapacitors.length;
    final size = n + m;

    if (size == 0) {
      return _TransientStepSolution(
        nodeVoltages: {gndNode: 0.0},
        sourceCurrents: const {},
      );
    }

    final A = List.generate(size, (_) => List.filled(size, 0.0));
    final b = List.filled(size, 0.0);

    // Optional capture maps — allocated only when needed.
    final Map<String, double>? capturedSourceValues = captureDetail ? {} : null;
    final Map<String, double>? capturedGeqC = captureDetail ? {} : null;
    final Map<String, double>? capturedIHistC = captureDetail ? {} : null;
    final Map<String, double>? capturedGeqL = captureDetail ? {} : null;
    final Map<String, double>? capturedIHistL = captureDetail ? {} : null;

    int vsrcIdx = 0;
    for (final e in netlist) {
      final type = (e['type'] ?? '').toString();
      final name = (e['name'] ?? '').toString();
      final i1 = nodeIdx[(e['n1'] ?? '').toString()];
      final i2 = nodeIdx[(e['n2'] ?? '').toString()];

      if (type == 'R') {
        final r = parseVal((e['value'] ?? '').toString()) ?? 0.0;
        if (r > 0) _stampG(A, 1.0 / r, i1, i2);
      } else if (type == 'C') {
        if (initialState) continue;
        // Backward Euler companion: G_eq = C/dt, I_eq = G_eq * V_C_prev (into n1).
        final c = parseVal((e['value'] ?? '').toString()) ?? 0.0;
        if (c > 0) {
          final gEq = c / dt;
          final vPrev = _capVoltage[name] ?? 0.0;
          final iEq = gEq * vPrev;
          _stampG(A, gEq, i1, i2);
          if (i1 != null) b[i1] += iEq;
          if (i2 != null) b[i2] -= iEq;
          if (captureDetail) {
            capturedGeqC![name] = gEq;
            capturedIHistC![name] = iEq;
          }
        }
      } else if (type == 'L') {
        // Backward Euler companion: G_eq = dt/L, I_prev flows n1→n2 (leaves n1).
        final l = parseVal((e['value'] ?? '').toString()) ?? 0.0;
        if (l > 0) {
          final gEq = initialState ? 0.0 : dt / l;
          final iPrev = _indCurrent[name] ?? 0.0;
          _stampG(A, gEq, i1, i2);
          if (i1 != null) b[i1] -= iPrev;
          if (i2 != null) b[i2] += iPrev;
          if (captureDetail && !initialState) {
            capturedGeqL![name] = gEq;
            capturedIHistL![name] = iPrev;
          }
        }
      } else if (type == 'VSRC') {
        // Constraint: V(n1) - V(n2) = value. Branch current k is extra unknown.
        final v = _evalSource(e, t);
        if (captureDetail) capturedSourceValues![name] = v;
        final k = n + vsrcIdx++;
        if (i1 != null) {
          A[i1][k] += 1.0;
          A[k][i1] += 1.0;
        }
        if (i2 != null) {
          A[i2][k] -= 1.0;
          A[k][i2] -= 1.0;
        }
        b[k] = v;
      } else if (type == 'VCVS') {
        // Constraint: V(n1) - V(n2) = mu * (V(cn1) - V(cn2)).
        final mu = parseVal((e['value'] ?? '').toString()) ?? 0.0;
        final ic1 = nodeIdx[(e['cn1'] ?? '').toString()];
        final ic2 = nodeIdx[(e['cn2'] ?? '').toString()];
        final k = n + vsrcIdx++;

        if (i1 != null) {
          A[i1][k] += 1.0;
          A[k][i1] += 1.0;
        }
        if (i2 != null) {
          A[i2][k] -= 1.0;
          A[k][i2] -= 1.0;
        }
        if (ic1 != null) A[k][ic1] -= mu;
        if (ic2 != null) A[k][ic2] += mu;
      } else if (type == 'ISRC') {
        // Positive current: exits n1 externally, enters n2 externally.
        final curr = _evalSource(e, t);
        if (captureDetail) capturedSourceValues![name] = curr;
        if (i1 != null) b[i1] -= curr;
        if (i2 != null) b[i2] += curr;
      } else if (type == 'VCCS') {
        // I(n1 -> n2) = gm * (V(cn1) - V(cn2)).
        final gm = parseVal((e['value'] ?? '').toString()) ?? 0.0;
        if (gm == 0.0) continue;
        final ic1 = nodeIdx[(e['cn1'] ?? '').toString()];
        final ic2 = nodeIdx[(e['cn2'] ?? '').toString()];

        if (i1 != null && ic1 != null) A[i1][ic1] += gm;
        if (i1 != null && ic2 != null) A[i1][ic2] -= gm;
        if (i2 != null && ic1 != null) A[i2][ic1] -= gm;
        if (i2 != null && ic2 != null) A[i2][ic2] += gm;
      }
    }

    // At t=0, capacitors constrain voltage and inductors constrain current.
    // No C/dt or dt/L companion advances their initial conditions here.
    for (int j = 0; j < initialCapacitors.length; j++) {
      final e = initialCapacitors[j];
      final i1 = nodeIdx[e['n1'].toString()];
      final i2 = nodeIdx[e['n2'].toString()];
      final k = n + voltageSources.length + j;
      if (i1 != null) {
        A[i1][k] += 1;
        A[k][i1] += 1;
      }
      if (i2 != null) {
        A[i2][k] -= 1;
        A[k][i2] -= 1;
      }
      b[k] = _capVoltage[(e['name'] ?? '').toString()] ?? 0;
    }

    // Capture A and b snapshots BEFORE Gaussian elimination.
    // (_gaussianElim operates on its own augmented copy so A/b are unchanged.)
    final List<List<double>>? capturedA = captureDetail
        ? List.generate(size, (i) => List<double>.from(A[i]))
        : null;
    final List<double>? capturedB = captureDetail ? List<double>.from(b) : null;

    final x = _gaussianElim(A, b);
    if (x == null) return null;

    final v = <String, double>{gndNode: 0.0};
    for (int i = 0; i < n; i++) {
      v[nodes[i]] = x[i];
    }

    // Update reactive element state for next step.
    for (final e in initialState ? <Map<String, dynamic>>[] : netlist) {
      final type = (e['type'] ?? '').toString();
      final name = (e['name'] ?? '').toString();
      final v1 = v[(e['n1'] ?? '').toString()] ?? 0.0;
      final v2 = v[(e['n2'] ?? '').toString()] ?? 0.0;
      if (type == 'C') {
        _capVoltage[name] = v1 - v2;
      } else if (type == 'L') {
        final l = parseVal((e['value'] ?? '').toString()) ?? 1.0;
        _indCurrent[name] = (_indCurrent[name] ?? 0.0) + (dt / l) * (v1 - v2);
      }
    }

    final sourceCurrents = <String, double>{};
    for (int k = 0; k < voltageSources.length; k++) {
      final e = voltageSources[k];
      final name = (e['name'] ?? e['id'] ?? '').toString();
      if (name.isEmpty) continue;
      sourceCurrents[name] = x[n + k];
    }

    TransientStepDetail? detail;
    if (captureDetail) {
      final unknownNames = <String>[
        ...nodes,
        for (int k = 0; k < voltageSources.length; k++)
          'I(${(voltageSources[k]['name'] ?? voltageSources[k]['id'] ?? 'VS${k + 1}')})',
        for (final capacitor in initialCapacitors) 'I(${capacitor['name']})',
      ];
      detail = TransientStepDetail(
        sourceValues: capturedSourceValues ?? {},
        geqForC: capturedGeqC ?? {},
        iHistForC: capturedIHistC ?? {},
        geqForL: capturedGeqL ?? {},
        iHistForL: capturedIHistL ?? {},
        unknownNames: unknownNames,
        A: capturedA!,
        b: capturedB!,
        x: x,
      );
    }

    return _TransientStepSolution(
      nodeVoltages: v,
      sourceCurrents: sourceCurrents,
      detail: detail,
    );
  }

  void _stampG(List<List<double>> A, double g, int? i1, int? i2) {
    if (i1 != null) A[i1][i1] += g;
    if (i2 != null) A[i2][i2] += g;
    if (i1 != null && i2 != null) {
      A[i1][i2] -= g;
      A[i2][i1] -= g;
    }
  }

  double _evalSource(Map<String, dynamic> e, double t) {
    final name = (e['name'] ?? '').toString();
    final cfg = sourceConfig[name];
    if (cfg != null) return cfg.evaluate(t);
    return parseVal((e['value'] ?? '').toString()) ?? 0.0;
  }

  /// Gaussian elimination with partial pivoting. Returns null if singular.
  List<double>? _gaussianElim(List<List<double>> A, List<double> b) {
    final n = b.length;
    final M = List.generate(n, (i) => [...A[i], b[i]]);

    for (int col = 0; col < n; col++) {
      int pivot = col;
      for (int row = col + 1; row < n; row++) {
        if (M[row][col].abs() > M[pivot][col].abs()) pivot = row;
      }
      if (M[pivot][col].abs() < 1e-12) return null;

      final tmp = M[col];
      M[col] = M[pivot];
      M[pivot] = tmp;

      for (int row = 0; row < n; row++) {
        if (row == col) continue;
        final f = M[row][col] / M[col][col];
        for (int j = col; j <= n; j++) {
          M[row][j] -= f * M[col][j];
        }
      }
    }

    return List.generate(n, (i) => M[i][n] / M[i][i]);
  }
}

class _TransientStepSolution {
  final Map<String, double> nodeVoltages;
  final Map<String, double> sourceCurrents;
  final TransientStepDetail? detail;

  const _TransientStepSolution({
    required this.nodeVoltages,
    required this.sourceCurrents,
    this.detail,
  });
}
