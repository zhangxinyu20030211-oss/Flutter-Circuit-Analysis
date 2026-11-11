// ignore_for_file: non_constant_identifier_names

/// Unified MOSFET operating-point and small-signal parameter computation.
///
/// All sign conventions follow the standard active-device direction:
///   NMOS: Vgs = Vg − Vs,  Vds = Vd − Vs,  Id flows D → S
///   PMOS: Vsg = Vs − Vg,  Vsd = Vs − Vd,  Id flows S → D
///
/// [vth] is always passed as a positive magnitude.
/// [k]   is the process transconductance (A/V²), always positive.
/// [lambda] is channel-length modulation (1/V), ≥ 0.
library;

import 'display_number_format.dart';

enum MosRegion { cutoff, linear, saturation }

class MosOpPoint {
  final String type; // 'NMOS' or 'PMOS'
  final MosRegion region;

  final double vd;
  final double vg;
  final double vs;

  /// NMOS: Vgs = Vg − Vs.  PMOS: Vsg = Vs − Vg.
  final double vctrl;

  /// NMOS: Vds = Vd − Vs.  PMOS: Vsd = Vs − Vd.
  final double vdsLike;

  final double vov;
  final double id;

  /// ∂Id/∂Vgs (NMOS) or ∂Id/∂Vsg (PMOS) at operating point.
  final double gm;

  /// ∂Id/∂Vds (NMOS) or ∂Id/∂Vsd (PMOS) at operating point.
  ///   Linear:     gds = k · (Vov − Vds)
  ///   Saturation: gds = ½ · k · λ · Vov²
  final double gds;

  /// rds = 1 / gds  (double.infinity when gds ≈ 0).
  final double rds;

  bool get isOn => region != MosRegion.cutoff;

  /// Short label suitable for table cells and step data (no " Region" suffix).
  String get regionLabel {
    switch (region) {
      case MosRegion.cutoff:
        return 'Cutoff';
      case MosRegion.linear:
        return 'Linear';
      case MosRegion.saturation:
        return 'Saturation';
    }
  }

  /// Long label for display headings.
  String get regionName {
    switch (region) {
      case MosRegion.cutoff:
        return 'Cutoff Region';
      case MosRegion.linear:
        return 'Linear Region';
      case MosRegion.saturation:
        return 'Saturation Region';
    }
  }

  const MosOpPoint({
    required this.type,
    required this.region,
    required this.vd,
    required this.vg,
    required this.vs,
    required this.vctrl,
    required this.vdsLike,
    required this.vov,
    required this.id,
    required this.gm,
    required this.gds,
    required this.rds,
  });
}

/// Evaluate the large-signal operating point and small-signal parameters
/// for a MOSFET.
///
/// Returns a [MosOpPoint] with per-region-correct gm, gds, rds.
MosOpPoint evaluateMos({
  required String type,
  required double vd,
  required double vg,
  required double vs,
  required double vth, // positive magnitude
  required double k,
  required double lambda,
}) {
  final bool isPmos = type.toUpperCase() == 'PMOS';

  final double vctrl = isPmos ? (vs - vg) : (vg - vs); // VSG or VGS
  final double vdsLike = isPmos ? (vs - vd) : (vd - vs); // VSD or VDS
  final double vthAbs = vth.abs();
  final double vov = vctrl - vthAbs;

  // ── Cutoff ────────────────────────────────────────────────────────────
  if (vov <= 0) {
    return MosOpPoint(
      type: type,
      region: MosRegion.cutoff,
      vd: vd,
      vg: vg,
      vs: vs,
      vctrl: vctrl,
      vdsLike: vdsLike,
      vov: vov,
      id: 0.0,
      gm: 0.0,
      gds: 0.0,
      rds: double.infinity,
    );
  }

  // ── Linear (Triode) ───────────────────────────────────────────────────
  if (vdsLike < vov) {
    final double lf = 1.0 + lambda * vdsLike;
    final double body = k * (vov * vdsLike - 0.5 * vdsLike * vdsLike);
    final double id = body * lf;
    final double gm = k * vdsLike * lf; // ∂Id/∂Vgs = k·Vds·(1+λ·Vds)
    final double gds =
        k * (vov - vdsLike) * lf +
        body * lambda; // ∂Id/∂Vds (full product rule)
    final double rds = gds > 1e-18 ? 1.0 / gds : double.infinity;

    return MosOpPoint(
      type: type,
      region: MosRegion.linear,
      vd: vd,
      vg: vg,
      vs: vs,
      vctrl: vctrl,
      vdsLike: vdsLike,
      vov: vov,
      id: id,
      gm: gm,
      gds: gds,
      rds: rds,
    );
  }

  // ── Saturation ────────────────────────────────────────────────────────
  final double id = 0.5 * k * vov * vov * (1.0 + lambda * vdsLike);
  final double gm = k * vov * (1.0 + lambda * vdsLike);
  final double gds = 0.5 * k * lambda * vov * vov;
  // Fallback: if lambda == 0, gds == 0, so rds = ro ≈ 1/(λ·Id) = ∞
  final double rds = gds > 1e-18
      ? 1.0 / gds
      : (lambda > 0 && id.abs() > 1e-18
            ? 1.0 / (lambda * id.abs())
            : double.infinity);

  return MosOpPoint(
    type: type,
    region: MosRegion.saturation,
    vd: vd,
    vg: vg,
    vs: vs,
    vctrl: vctrl,
    vdsLike: vdsLike,
    vov: vov,
    id: id,
    gm: gm,
    gds: gds,
    rds: rds,
  );
}

/// Returns human-readable display strings for one operating-point result.
///
/// [kMos]   — raw k parameter value (for equation substitution display).
/// [lambda] — raw lambda value.
MosDisplayStrings mosDisplayStrings({
  required MosOpPoint op,
  required double kMos,
  required double lambda,
}) {
  final String ctrlLabel = op.type == 'NMOS' ? 'Vgs' : 'Vsg';
  final String dsLabel = op.type == 'NMOS' ? 'Vds' : 'Vsd';
  final double vthAbs = op.vctrl - op.vov; // vth = vctrl - vov

  switch (op.region) {
    case MosRegion.cutoff:
      return MosDisplayStrings(
        idsFormula: 'Cutoff Region: Ids ≈ 0',
        idsValue: 'Ids = 0 A',
        gmText: 'gm = 0 S',
        gdsText: 'gds = 0 S',
        rdsText: 'rds = ∞ Ω',
        judgeText:
            '$ctrlLabel = ${op.vctrl.toDisplay()} V'
            ' < Vth = ${vthAbs.toDisplay()} V  →  MOS cut off',
      );

    case MosRegion.linear:
      final double vds = op.vdsLike;
      final String lfStr = lambda != 0.0
          ? '·(1 + $lambda·${vds.toDisplay()})'
          : '';
      return MosDisplayStrings(
        idsFormula:
            'Linear Region: Ids = k·(Vov·$dsLabel − ½·$dsLabel²)·(1 + λ·$dsLabel)',
        idsValue:
            'Ids = $kMos × (${op.vov.toDisplay()} × ${vds.toDisplay()}'
            ' − 0.5 × ${vds.toDisplay()}²)$lfStr'
            ' = ${op.id.toDisplayScientific()} A',
        gmText:
            'gm = k·$dsLabel·(1 + λ·$dsLabel) = $kMos × ${vds.toDisplay()}$lfStr'
            ' = ${op.gm.toDisplayScientific()} S',
        gdsText:
            'gds = k·(Vov − $dsLabel)·(1 + λ·$dsLabel) + k·(Vov·$dsLabel − ½·$dsLabel²)·λ'
            ' = ${op.gds.toDisplayScientific()} S',
        rdsText: op.rds.isInfinite
            ? 'rds = 1/gds = ∞ Ω'
            : 'rds = 1/gds = ${op.rds.toDisplay()} Ω',
        judgeText:
            '$ctrlLabel ≥ Vth,  |$dsLabel| = ${vds.toDisplay()} V'
            ' < Vov = ${op.vov.toDisplay()} V  →  Linear Region',
      );

    case MosRegion.saturation:
      final double vds = op.vdsLike;
      return MosDisplayStrings(
        idsFormula: 'Saturation Region: Ids = ½·k·Vov²·(1 + λ·$dsLabel)',
        idsValue:
            'Ids = 0.5 × $kMos × ${op.vov.toDisplay()}²'
            ' × (1 + $lambda × ${vds.toDisplay()})'
            ' = ${op.id.toDisplayScientific()} A',
        gmText:
            'gm = k·Vov·(1 + λ·$dsLabel) = $kMos × ${op.vov.toDisplay()}'
            ' × (1 + $lambda × ${vds.toDisplay()})'
            ' = ${op.gm.toDisplayScientific()} S',
        gdsText:
            'gds = ½·k·λ·Vov² = 0.5 × $kMos × $lambda'
            ' × ${op.vov.toDisplay()}² = ${op.gds.toDisplayScientific()} S',
        rdsText: op.rds.isInfinite
            ? 'ro = 1/gds = ∞ Ω'
            : 'ro = 1/gds ≈ 1/(λ·Ids) = ${op.rds.toDisplay()} Ω',
        judgeText:
            '$ctrlLabel ≥ Vth,  |$dsLabel| = ${vds.toDisplay()} V'
            ' ≥ Vov = ${op.vov.toDisplay()} V  →  Saturation Region',
      );
  }
}

/// MNA small-signal stamp description for one MOSFET.
///
/// Both NMOS and PMOS produce the same combined stamp pattern when expressed
/// in terms of gm and gds.  The node labels differ (D/G/S for NMOS, S/G/D for
/// PMOS in the current-source direction), but the matrix entries are identical:
///
///   D row:  A[D,D] += gds;  A[D,G] += gm;  A[D,S] −= (gm + gds)
///   S row:  A[S,D] −= gds;  A[S,G] −= gm;  A[S,S] += (gm + gds)
///
/// [nd], [ng], [ns] — display-friendly node names.
String mosMnaStampText({
  required String type,
  required String nd,
  required String ng,
  required String ns,
  required double gm,
  required double gds,
}) {
  final String ctrlLabel = type == 'NMOS' ? 'vgs' : 'vsg';
  final String dsLabel = type == 'NMOS' ? 'vds' : 'vsd';
  final String gmFmt = gm.toDisplayScientific();
  final String gdsFmt = gds.toDisplayScientific();
  final String sumFmt = (gm + gds).toDisplayScientific();

  return 'id = gm·$ctrlLabel + gds·$dsLabel\n'
      '   = $gmFmt·(V$ng − V$ns) + $gdsFmt·(V$nd − V$ns)\n'
      '\n'
      'Drain ($nd) row:\n'
      '  A[$nd,$nd] += gds = $gdsFmt\n'
      '  A[$nd,$ng] += gm  = $gmFmt\n'
      '  A[$nd,$ns] −= (gm + gds) = $sumFmt\n'
      '\n'
      'Source ($ns) row:\n'
      '  A[$ns,$nd] −= gds = $gdsFmt\n'
      '  A[$ns,$ng] −= gm  = $gmFmt\n'
      '  A[$ns,$ns] += (gm + gds) = $sumFmt';
}

class MosDisplayStrings {
  final String idsFormula;
  final String idsValue;
  final String gmText;
  final String gdsText;
  final String rdsText;
  final String judgeText;

  const MosDisplayStrings({
    required this.idsFormula,
    required this.idsValue,
    required this.gmText,
    required this.gdsText,
    required this.rdsText,
    required this.judgeText,
  });
}

// ── High-frequency MOS capacitances ──────────────────────────────────────────

/// Parsed MOS parasitic capacitances for the complete small-signal model
/// (Razavi Fig. 2.39).  Any value ≤ 0 means "not specified / omitted".
class MosCapacitances {
  final double cgs; // gate-source (F)
  final double cgd; // gate-drain  (F)
  final double cdb; // drain-bulk  (F)
  final double csb; // source-bulk (F)

  const MosCapacitances({
    required this.cgs,
    required this.cgd,
    required this.cdb,
    required this.csb,
  });

  bool get hasAny => cgs > 0 || cgd > 0 || cdb > 0 || csb > 0;
}

/// Parse MOS capacitances from a device parameter map.
/// Missing or non-positive entries return 0 (disabled).
MosCapacitances mosCapsFromParams(Map<String, dynamic> params) {
  double parse(String key) {
    final v = double.tryParse((params[key] ?? '0').toString()) ?? 0.0;
    return v > 0 ? v : 0.0;
  }

  return MosCapacitances(
    cgs: parse('cgs'),
    cgd: parse('cgd'),
    cdb: parse('cdb'),
    csb: parse('csb'),
  );
}

/// Educational MNA stamp description for one MOS parasitic capacitor at ω.
String mosCapMnaStampText({
  required String capName,
  required String na,
  required String nb,
  required double cap,
  required double omega,
}) {
  final double y = omega * cap;
  return '$capName (${cap.toDisplayScientific()} F) between $na and $nb:\n'
      '  Y = jω·C = j × ${omega.toDisplayScientific()} × ${cap.toDisplayScientific()}'
      ' = j·${y.toDisplayScientific()} S\n'
      '  A[$na,$na] += jY,  A[$nb,$nb] += jY\n'
      '  A[$na,$nb] −= jY,  A[$nb,$na] −= jY';
}
