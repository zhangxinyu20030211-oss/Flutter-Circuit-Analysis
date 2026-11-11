// lib/circuit_element.dart
import 'dart:math';

import 'package:flutter/material.dart';
import 'complex.dart';

/// 电路元素基类
abstract class CircuitElement {
  String id;
  String name;
  String type; // 'COMPONENT', 'SERIES', 'PARALLEL'

  CircuitElement({required this.id, required this.name, required this.type});

  /// 转换为JSON以便序列化
  Map<String, dynamic> toJson();

  /// 从JSON创建
  static CircuitElement fromJson(Map<String, dynamic> json) {
    final type = json['type'] as String;

    if (type == 'COMPONENT') {
      return Component.fromJson(json);
    } else if (type == 'SERIES' || type == 'PARALLEL') {
      return CircuitGroup.fromJson(json);
    }

    throw Exception('Unknown circuit element type: $type');
  }

  /// 获取显示名称
  String get displayName => name;
}

/// basic component: R, L, C
class Component extends CircuitElement {
  String componentType; // 'R', 'L', 'C', 'OPAMP'
  Map<String, String>? params; // 参数（用于OPAMP等）
  TextEditingController? controller; // 值控制器（R/L/C用）
  String? config; // 运放配置

  Component({
    required String id,
    required String name,
    required this.componentType,
    this.params,
    this.controller,
    this.config,
  }) : super(id: id, name: name, type: 'COMPONENT');

  /// 获取参数值
  String? getParam(String key) => params?[key];

  /// 设置参数值
  void setParam(String key, String value) {
    params ??= {};
    params![key] = value;
  }

  /// 获取数值（从controller或params）
  double? get value {
    if (controller != null && controller!.text.isNotEmpty) {
      return double.tryParse(controller!.text);
    }

    // 尝试从params获取
    if (componentType == 'OPAMP') {
      // OPAMP没有单一值
      return null;
    }

    return 0.0;
  }

  /// 设置数值
  set value(double? val) {
    if (controller != null && val != null) {
      controller!.text = val.toString();
    }
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'type': 'COMPONENT',
      'id': id,
      'name': name,
      'componentType': componentType,
      'params': params,
      'config': config,
      'value': controller?.text,
    };
  }

  /// 从JSON创建Component
  static Component fromJson(Map<String, dynamic> json) {
    final controller = json['value'] != null
        ? TextEditingController(text: json['value'].toString())
        : null;

    return Component(
      id: json['id'] as String,
      name: json['name'] as String,
      componentType: json['componentType'] as String,
      params: json['params'] != null
          ? Map<String, String>.from(json['params'])
          : null,
      controller: controller,
      config: json['config'] as String?,
    );
  }

  @override
  String get displayName {
    if (componentType == 'OPAMP') {
      final configName = _getConfigDisplayName(config ?? 'inverting');
      return '$name ($configName)';
    }
    return '$name ($componentType)';
  }

  String _getConfigDisplayName(String config) {
    switch (config) {
      case 'inverting':
        return '反相';
      case 'noninverting':
        return '同相';
      case 'voltage_follower':
        return '跟随器';
      default:
        return config;
    }
  }

  /// 释放资源
  void dispose() {
    controller?.dispose();
  }
}

/// 电路组：可以是串联或并联
class CircuitGroup extends CircuitElement {
  String groupType; // 'SERIES' 或 'PARALLEL'
  List<CircuitElement> elements;

  CircuitGroup({
    required String id,
    required String name,
    required this.groupType,
    required this.elements,
  }) : super(id: id, name: name, type: groupType);

  /// 添加元素
  void addElement(CircuitElement element) {
    elements.add(element);
  }

  /// 在指定位置插入元素
  void insertElement(int index, CircuitElement element) {
    if (index >= 0 && index <= elements.length) {
      elements.insert(index, element);
    }
  }

  /// 移除元素
  bool removeElement(String elementId) {
    final index = elements.indexWhere((element) => element.id == elementId);
    if (index != -1) {
      final element = elements[index];

      // 递归释放资源
      _disposeElement(element);

      elements.removeAt(index);
      return true;
    }
    return false;
  }

  /// 递归释放元素资源
  void _disposeElement(CircuitElement element) {
    if (element is Component) {
      element.dispose();
    } else if (element is CircuitGroup) {
      for (final child in element.elements) {
        _disposeElement(child);
      }
    }
  }

  /// 查找元素
  CircuitElement? findElement(String elementId) {
    for (final element in elements) {
      if (element.id == elementId) {
        return element;
      }

      if (element is CircuitGroup) {
        final found = element.findElement(elementId);
        if (found != null) {
          return found;
        }
      }
    }
    return null;
  }

  /// 获取元素索引
  int? getElementIndex(String elementId) {
    for (int i = 0; i < elements.length; i++) {
      if (elements[i].id == elementId) {
        return i;
      }
    }
    return null;
  }

  /// 是否为叶子节点（只包含基本元件）
  bool get isLeaf {
    for (final element in elements) {
      if (element is CircuitGroup) {
        return false;
      }
    }
    return true;
  }

  /// 获取所有基本元件
  List<Component> getAllComponents() {
    final List<Component> components = [];

    for (final element in elements) {
      if (element is Component) {
        components.add(element);
      } else if (element is CircuitGroup) {
        components.addAll(element.getAllComponents());
      }
    }

    return components;
  }

  /// 获取组深度（嵌套层数）
  int get depth {
    if (elements.isEmpty) return 1;

    int maxChildDepth = 0;
    for (final element in elements) {
      if (element is CircuitGroup) {
        maxChildDepth = max(maxChildDepth, element.depth);
      }
    }

    return maxChildDepth + 1;
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'type': groupType,
      'id': id,
      'name': name,
      'elements': elements.map((e) => e.toJson()).toList(),
    };
  }

  /// 从JSON创建CircuitGroup
  static CircuitGroup fromJson(Map<String, dynamic> json) {
    final elementsJson = json['elements'] as List<dynamic>;
    final elements = elementsJson
        .map((e) => CircuitElement.fromJson(e as Map<String, dynamic>))
        .toList();

    return CircuitGroup(
      id: json['id'] as String,
      name: json['name'] as String,
      groupType: json['type'] as String,
      elements: elements,
    );
  }

  @override
  String get displayName {
    final count = elements.length;
    final typeName = groupType == 'SERIES' ? '串联' : '并联';
    return '$name ($typeName, $count个元素)';
  }
}

/// 电路分析结果
class CircuitAnalysis {
  final Complex totalImpedance;
  final Complex? totalVoltage;
  final Complex? totalCurrent;
  final List<ElementAnalysis> elementAnalyses;

  CircuitAnalysis({
    required this.totalImpedance,
    this.totalVoltage,
    this.totalCurrent,
    required this.elementAnalyses,
  });
}

/// 单个元件分析结果
class ElementAnalysis {
  final String elementId;
  final Complex? voltage;
  final Complex? current;
  final Complex? impedance;
  final String? note; // 额外说明

  ElementAnalysis({
    required this.elementId,
    this.voltage,
    this.current,
    this.impedance,
    this.note,
  });
}

/// 辅助工具类
class CircuitUtils {
  /// 生成默认元件名称
  static String generateDefaultName(String type, int count) {
    switch (type) {
      case 'R':
        return 'R${count + 1}';
      case 'L':
        return 'L${count + 1}';
      case 'C':
        return 'C${count + 1}';
      case 'OPAMP':
        return 'U${count + 1}';
      case 'SERIES':
        return '串联组${count + 1}';
      case 'PARALLEL':
        return '并联组${count + 1}';
      default:
        return '元件${count + 1}';
    }
  }

  /// 获取元件默认值
  static String getDefaultValue(String type) {
    switch (type) {
      case 'R':
        return '1000';
      case 'L':
        return '0.01';
      case 'C':
        return '0.000001';
      case 'OPAMP':
        return '100000';
      default:
        return '1000';
    }
  }

  /// 获取元件单位
  static String getUnit(String type) {
    switch (type) {
      case 'R':
        return 'Ω';
      case 'L':
        return 'H';
      case 'C':
        return 'F';
      case 'OPAMP':
        return '增益';
      default:
        return '';
    }
  }

  /// 检查是否为主动元件（不参与简单阻抗计算）
  static bool isActiveElement(String type) {
    return type == 'OPAMP';
  }

  /// 检查是否为无源元件
  static bool isPassiveElement(String type) {
    return type == 'R' || type == 'L' || type == 'C';
  }
}
