import 'display_number_format.dart';
import 'dart:math';

import 'package:flutter/material.dart';
import 'complex.dart';
import 'component_value_format.dart';

class ComponentInfoDialog extends StatelessWidget {
  final Map<String, dynamic> element;
  final Complex? voltage;
  final Complex? current;
  final Complex? impedance;
  final String? circuitWarning;
  final double? opAmpGain;
  final Complex? opAmpOutput;

  const ComponentInfoDialog({
    Key? key,
    required this.element,
    this.voltage,
    this.current,
    this.impedance,
    this.circuitWarning,
    this.opAmpGain,
    this.opAmpOutput,
  }) : super(key: key);

  String _phasorString(Complex? c, {int m = 3, int a = 2}) {
    if (c == null) return 'Not calculated';
    final mag = c.magnitude();
    final ang = c.angleDeg();
    final magStr = mag.isInfinite ? '∞' : mag.toDisplay();
    final angStr = ang.isNaN ? '—' : ang.toDisplay();
    return '|$magStr| ∠ $angStr°';
  }

  bool _isPassive(String t) => t == 'R' || t == 'L' || t == 'C';
  bool _isOpAmp(String t) => t == 'OPAMP';

  String? _readValueText(Map<String, dynamic> el) {
    if (el['value'] != null) {
      return el['value'].toString();
    }
    final ctrl = el['controller'];
    if (ctrl is TextEditingController) {
      final txt = ctrl.text.trim();
      return txt.isEmpty ? null : txt;
    }
    return null;
  }

  String _getOpAmpConfigName(String config) {
    switch (config) {
      case 'inverting':
        return 'Inverting Amplifier';
      case 'noninverting':
        return 'Non-inverting Amplifier';
      case 'voltage_follower':
        return 'Voltage Follower';
      case 'summing':
        return 'Summing Amplifier';
      case 'difference':
        return 'Differential Amplifier';
      default:
        return config;
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = (element['type'] ?? 'R').toString();
    final name = (element['name'] ?? 'Unknown').toString();
    final id = element['id']?.toString();
    final config = element['config']?.toString();

    final params = element['params'] is Map
        ? Map<String, String>.from(element['params'])
        : <String, String>{};

    final valueText = _readValueText(element);
    final bool isOpAmp = _isOpAmp(type);

    return AlertDialog(
      title: Row(
        children: [
          Icon(
            isOpAmp ? Icons.linear_scale : Icons.electrical_services,
            color: isOpAmp ? Colors.orange : Colors.blue,
          ),
          const SizedBox(width: 8),
          Text('$name (${_getComponentTypeName(type)})'),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildInfoRow('Type', _getComponentTypeName(type)),
            _buildInfoRow('Name', name),
            if (id != null)
              _buildInfoRow('ID', id.substring(0, min(id.length, 12))),

            if (isOpAmp && config != null)
              _buildInfoRow('Configuration', _getOpAmpConfigName(config)),

            if (valueText != null && valueText.isNotEmpty && _isPassive(type))
              _buildInfoRow('Value', '${_fmtNum(valueText)} ${_unitFor(type)}'),

            if (isOpAmp && params.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Divider(),
              const Text(
                'Op Amp Parameters',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.orange,
                ),
              ),
              const SizedBox(height: 8),

              if (params['gain'] != null)
                _buildParamRow('Open-loop Gain', '${_fmtNum(params['gain']!)}'),

              if (params['rin'] != null)
                _buildParamRow(
                  'InputImpedance',
                  '${_fmtNum(params['rin']!)} Ω',
                ),

              if (params['rout'] != null)
                _buildParamRow(
                  'Output Impedance',
                  '${_fmtNum(params['rout']!)} Ω',
                ),

              if (params['vpos'] != null && params['vneg'] != null)
                _buildParamRow(
                  'Supply Voltage',
                  '${_fmtNum(params['vpos']!)} V / ${_fmtNum(params['vneg']!)} V',
                ),

              if (config == 'inverting') _buildInvertingParams(params),
              if (config == 'noninverting') _buildNonInvertingParams(params),

              if (params['Av'] != null)
                _buildParamRow('Closed-loop Gain', '${_fmtNum(params['Av']!)}'),
            ],

            const SizedBox(height: 12),
            const Divider(),
            const Text(
              'Calculation Result',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Colors.blue,
              ),
            ),
            const SizedBox(height: 8),

            if (isOpAmp) ...[
              if (opAmpGain != null)
                _buildInfoRow('Voltage Gain', '${opAmpGain!.toDisplay()}'),

              if (opAmpOutput != null)
                _buildInfoRow('Output Voltage', _phasorString(opAmpOutput)),

              if (impedance != null)
                _buildInfoRow(
                  'Equivalent Impedance',
                  _phasorString(impedance, m: 6),
                ),

              if (voltage != null)
                _buildInfoRow('Voltage', _phasorString(voltage)),

              if (current != null)
                _buildInfoRow('Current', _phasorString(current, m: 6)),
            ] else if (impedance != null ||
                voltage != null ||
                current != null) ...[
              if (impedance != null)
                _buildInfoRow('Impedance', _phasorString(impedance, m: 6)),
              if (voltage != null)
                _buildInfoRow('Voltage', _phasorString(voltage)),
              if (current != null)
                _buildInfoRow('Current', _phasorString(current, m: 6)),
            ] else ...[
              _buildInfoRow(
                'Calculation Result',
                'Not calculated or unavailable',
              ),
            ],

            if (circuitWarning != null && circuitWarning!.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Divider(),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.orange.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.orange),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.warning, color: Colors.orange, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        circuitWarning!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.orange,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else if (isOpAmp) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.grey.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Note: op amp results use a simplified model; real circuits may differ.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(
              '$label:',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(value, style: const TextStyle(fontFamily: 'monospace')),
          ),
        ],
      ),
    );
  }

  Widget _buildParamRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(label, style: const TextStyle(fontSize: 13)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInvertingParams(Map<String, String> params) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (params['Rin'] != null)
          _buildParamRow('InputResistor', '${_fmtNum(params['Rin']!)} Ω'),
        if (params['Rf'] != null)
          _buildParamRow('Feedback Resistance', '${_fmtNum(params['Rf']!)} Ω'),
      ],
    );
  }

  Widget _buildNonInvertingParams(Map<String, String> params) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (params['Rg'] != null)
          _buildParamRow('Ground Resistance', '${_fmtNum(params['Rg']!)} Ω'),
        if (params['Rf'] != null)
          _buildParamRow('Feedback Resistance', '${_fmtNum(params['Rf']!)} Ω'),
      ],
    );
  }

  String _getComponentTypeName(String type) {
    switch (type) {
      case 'R':
        return 'Resistor';
      case 'L':
        return 'Inductor';
      case 'C':
        return 'Capacitor';
      case 'OPAMP':
        return 'Operational Amplifier';
      default:
        return type;
    }
  }

  String _unitFor(String t) {
    switch (t) {
      case 'R':
        return 'Ω';
      case 'L':
        return 'H';
      case 'C':
        return 'F';
      default:
        return '';
    }
  }

  String _fmtNum(String s) {
    final v = parseVal(s);
    if (v == null) return s.trim();
    if (v.isInfinite) return '∞';
    if (v.isNaN) return 'NaN';
    return formatComponentLabel(s);
  }
}
