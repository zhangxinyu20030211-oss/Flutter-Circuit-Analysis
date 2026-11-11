import 'package:flutter/material.dart';

class CircuitNode {
  String id;
  String type;


  String? name;
  String? value;


  String? nodeA;
  String? nodeB;
  String? nodeL;
  String? nodeR;


  String? np;
  String? nn;
  String? no;
  String? solveMode;


  bool reversed;
  Offset? position;
  TextEditingController? controller;
  //VCCS
  String? ctrlNodeA;
  String? ctrlNodeB;
  String? ctrlSource;

  // Initial conditions for transient simulation
  String? icVoltage; // C: initial voltage (V)
  String? icCurrent; // L: initial current (A)


  Map<String, dynamic> params;
  Map<String, dynamic> extra;


  List<CircuitNode> elements;

  CircuitNode({
    required this.id,
    required this.type,
    this.name,
    this.value,
    this.nodeA,
    this.nodeB,
    this.nodeL,
    this.nodeR,
    this.np,
    this.nn,
    this.no,
    this.solveMode,
    this.reversed = false,
    this.position,
    this.controller,
    this.ctrlNodeA,
    this.ctrlNodeB,
    this.ctrlSource,
    this.icVoltage,
    this.icCurrent,
    Map<String, dynamic>? params,
    Map<String, dynamic>? extra,
    List<CircuitNode>? elements,
  }) : params = params ?? {},
       extra = extra ?? {},
       elements = elements ?? [];

  bool get isSeries => type == 'Series';
  bool get isParallel => type == 'Parallel';
  bool get isGroup => isSeries || isParallel;
  bool get isLeaf => !isGroup;

  String? get config => extra['config']?.toString();
  String? get model => extra['model']?.toString();

  List<String> get pins {
    final raw = extra['pins'];
    if (raw is List) {
      return raw.map((e) => e.toString()).toList();
    }
    return const [];
  }

  factory CircuitNode.fromMap(Map<String, dynamic> map) {
    final rawChildren = map['elements'] as List?;
    return CircuitNode(
      id: (map['id'] ?? '').toString(),
      type: (map['type'] ?? '').toString(),
      name: map['name']?.toString(),
      value: map['value']?.toString(),
      nodeA: map['nodeA']?.toString(),
      nodeB: map['nodeB']?.toString(),
      nodeL: map['nodeL']?.toString(),
      nodeR: map['nodeR']?.toString(),
      ctrlNodeA: map['ctrlNodeA']?.toString(),
      ctrlNodeB: map['ctrlNodeB']?.toString(),
      ctrlSource: map['ctrlSource']?.toString(),
      icVoltage: map['icVoltage']?.toString(),
      icCurrent: map['icCurrent']?.toString(),
      np: map['np']?.toString(),
      nn: map['nn']?.toString(),
      no: map['no']?.toString(),
      solveMode: map['solveMode']?.toString(),
      reversed: map['reversed'] == true,
      position: map['position'] is Offset ? map['position'] as Offset : null,
      controller: map['controller'] is TextEditingController
          ? map['controller'] as TextEditingController
          : null,
      params: map['params'] is Map
          ? Map<String, dynamic>.from(map['params'] as Map)
          : {},
      extra: _extractExtraFields(map),
      elements: rawChildren == null
          ? []
          : rawChildren
                .whereType<Map>()
                .map((e) => CircuitNode.fromMap(Map<String, dynamic>.from(e)))
                .toList(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'type': type,
      if (name != null) 'name': name,
      if (value != null) 'value': value,
      if (nodeA != null) 'nodeA': nodeA,
      if (nodeB != null) 'nodeB': nodeB,
      if (ctrlNodeA != null) 'ctrlNodeA': ctrlNodeA,
      if (ctrlNodeB != null) 'ctrlNodeB': ctrlNodeB,
      if (ctrlSource != null) 'ctrlSource': ctrlSource,
      if (icVoltage != null && icVoltage!.isNotEmpty) 'icVoltage': icVoltage,
      if (icCurrent != null && icCurrent!.isNotEmpty) 'icCurrent': icCurrent,
      if (nodeL != null) 'nodeL': nodeL,
      if (nodeR != null) 'nodeR': nodeR,
      if (np != null) 'np': np,
      if (nn != null) 'nn': nn,
      if (no != null) 'no': no,
      if (solveMode != null) 'solveMode': solveMode,
      if (reversed) 'reversed': reversed,
      if (position != null) 'position': position,
      if (controller != null) 'controller': controller,
      if (params.isNotEmpty) 'params': params,
      if (elements.isNotEmpty)
        'elements': elements.map((e) => e.toMap()).toList(),
      ...extra,
    };
  }

  CircuitNode copyWith({
    String? id,
    String? type,
    String? name,
    String? value,
    String? nodeA,
    String? nodeB,
    String? nodeL,
    String? nodeR,
    String? ctrlNodeA,
    String? ctrlNodeB,
    String? ctrlSource,
    String? icVoltage,
    String? icCurrent,
    String? np,
    String? nn,
    String? no,
    String? solveMode,
    bool? reversed,
    Offset? position,
    TextEditingController? controller,
    Map<String, dynamic>? params,
    Map<String, dynamic>? extra,
    List<CircuitNode>? elements,
  }) {
    return CircuitNode(
      id: id ?? this.id,
      type: type ?? this.type,
      name: name ?? this.name,
      value: value ?? this.value,
      nodeA: nodeA ?? this.nodeA,
      nodeB: nodeB ?? this.nodeB,
      ctrlNodeA: ctrlNodeA ?? this.ctrlNodeA,
      ctrlNodeB: ctrlNodeB ?? this.ctrlNodeB,
      ctrlSource: ctrlSource ?? this.ctrlSource,
      icVoltage: icVoltage ?? this.icVoltage,
      icCurrent: icCurrent ?? this.icCurrent,
      nodeL: nodeL ?? this.nodeL,
      nodeR: nodeR ?? this.nodeR,
      np: np ?? this.np,
      nn: nn ?? this.nn,
      no: no ?? this.no,
      solveMode: solveMode ?? this.solveMode,
      reversed: reversed ?? this.reversed,
      position: position ?? this.position,
      controller: controller ?? this.controller,
      params: params ?? Map<String, dynamic>.from(this.params),
      extra: extra ?? Map<String, dynamic>.from(this.extra),
      elements: elements ?? this.elements.map((e) => e.copyWith()).toList(),
    );
  }

  static Map<String, dynamic> _extractExtraFields(Map<String, dynamic> map) {
    const knownKeys = {
      'id',
      'type',
      'name',
      'value',
      'nodeA',
      'nodeB',
      'nodeL',
      'nodeR',
      'ctrlNodeA',
      'ctrlNodeB',
      'ctrlSource',
      'icVoltage',
      'icCurrent',
      'np',
      'nn',
      'no',
      'solveMode',
      'reversed',
      'position',
      'controller',
      'params',
      'elements',
    };

    final result = <String, dynamic>{};
    for (final entry in map.entries) {
      if (!knownKeys.contains(entry.key)) {
        result[entry.key] = entry.value;
      }
    }
    return result;
  }
}



