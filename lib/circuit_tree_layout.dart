import 'dart:math' as math;

class CircuitVerticalBounds {
  final double above;
  final double below;

  const CircuitVerticalBounds(this.above, this.below);
}

class CircuitHorizontalSpan {
  final double left;
  final double right;

  const CircuitHorizontalSpan(this.left, this.right);
}

/// Shared geometry for painting, insertion points and selection.
class CircuitTreeLayout {
  static const double branchGap = 16;
  static const double busClearance = 10;
  static const double parallelPadding = 10;

  static double minWidth(Map<String, dynamic> node) {
    final type = node['type'];
    final children = _children(node);
    if (type == 'Series' && children.isNotEmpty) {
      return children.map(minWidth).reduce((a, b) => a + b) +
          (children.length - 1) * 18;
    }
    if (type == 'Parallel' && children.isNotEmpty) {
      return children.map(minWidth).reduce(math.max) + 36;
    }
    if (type == 'VSRC' || type == 'ISRC') return 70;
    if (type == 'OPAMP') return 90;
    return 60;
  }

  /// The exact child intervals used to draw a series group, including padding.
  static List<CircuitHorizontalSpan> seriesSlots(
    Map<String, dynamic> node,
    double left,
    double right,
  ) {
    final children = _children(node);
    if (children.isEmpty) return const [];
    final widths = children.map(minWidth).toList();
    final needed = widths.reduce((a, b) => a + b) + (children.length - 1) * 18;
    final available = math.max(right - left, needed);
    final extra = (available - needed) / (children.length + 1);
    double cursor = (left + right - available) / 2 + extra;
    final slots = <CircuitHorizontalSpan>[];
    for (final width in widths) {
      slots.add(CircuitHorizontalSpan(cursor + 6, cursor + width - 6));
      cursor += width + 18 + extra;
    }
    return slots;
  }

  /// Content edges leave the surrounding wire available for insertion.
  static CircuitHorizontalSpan contentSpan(
    Map<String, dynamic> node,
    double left,
    double right,
  ) {
    final children = _children(node);
    if (node['type'] == 'Series' && children.isNotEmpty) {
      final slots = seriesSlots(node, left, right);
      return CircuitHorizontalSpan(
        contentSpan(children.first, slots.first.left, slots.first.right).left,
        contentSpan(children.last, slots.last.left, slots.last.right).right,
      );
    }
    if (node['type'] == 'Parallel' ||
        node['type'] == 'WIRE' ||
        node['type'] == 'Series') {
      return CircuitHorizontalSpan(left, right);
    }
    final type = node['type'];
    final diamond = const ['VCCS', 'VCVS', 'CCCS', 'CCVS'].contains(type);
    final width = math.min(diamond ? 44.0 : 30.0, math.max(0.0, right - left));
    final center = (left + right) / 2;
    // Conservatively include protruding op-amp pins as part of the symbol.
    final extent = type == 'OPAMP' ? width * .7 : width / 2;
    return CircuitHorizontalSpan(center - extent, center + extent);
  }

  static List<Map<String, dynamic>> _children(Map<String, dynamic> node) =>
      ((node['elements'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();

  static CircuitVerticalBounds bounds(Map<String, dynamic> node) {
    final type = node['type'];
    final children = _children(node);
    if ((type != 'Series' && type != 'Parallel') || children.isEmpty) {
      // Include the name, value and connection labels around each symbol.
      if (type == 'OPAMP' || type == 'NMOS' || type == 'PMOS') {
        return const CircuitVerticalBounds(68, 68);
      }
      if (type == 'VCCS' ||
          type == 'VCVS' ||
          type == 'CCCS' ||
          type == 'CCVS' ||
          type == 'VSRC' ||
          type == 'ISRC') {
        return const CircuitVerticalBounds(40, 32);
      }
      return const CircuitVerticalBounds(32, 26);
    }

    final childBounds = children.map(bounds).toList();
    final offsets = type == 'Parallel'
        ? _offsets(childBounds)
        : List<double>.filled(children.length, 0);
    double above = 0;
    double below = 0;
    for (int i = 0; i < children.length; i++) {
      above = math.max(above, childBounds[i].above - offsets[i]);
      below = math.max(below, childBounds[i].below + offsets[i]);
    }
    return CircuitVerticalBounds(above, below);
  }

  static List<double> parallelOffsets(Map<String, dynamic> node) =>
      _offsets(_children(node).map(bounds).toList());

  static List<double> _offsets(List<CircuitVerticalBounds> branches) {
    final result = List<double>.filled(branches.length, 0);
    final topCount = (branches.length + 1) ~/ 2;
    double topEdge = -busClearance;
    double bottomEdge = busClearance;
    for (int i = 0; i < branches.length; i++) {
      final branch = branches[i];
      if (i < topCount) {
        result[i] = topEdge - branch.below;
        topEdge = result[i] - branch.above - branchGap;
      } else {
        result[i] = bottomEdge + branch.above;
        bottomEdge = result[i] + branch.below + branchGap;
      }
    }
    return result;
  }
}
