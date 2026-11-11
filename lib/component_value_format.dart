import 'package:flutter/material.dart';

import 'complex.dart';
import 'display_number_format.dart';

/// Rounded canvas/detail label; editable inputs retain their original precision.
String formatComponentLabel(String raw) {
  final compact = formatComponentValue(raw);
  final match = RegExp(r'^([-+\d.eE]+)([GkKMuµmnp]?)$').firstMatch(compact);
  if (match == null) return compact;
  final value = double.tryParse(match[1]!);
  if (value == null) return compact;
  return '${formatDisplayNumber(value)}${match[2]}';
}

/// Uses SI prefixes without rounding the entered digits. Shift the original
/// decimal string, so changing units never introduces floating-point artifacts.
String formatComponentValue(String raw) {
  final value = parseVal(raw);
  if (value == null || !value.isFinite) {
    return raw.trim();
  }
  if (value == 0) return '0';
  final magnitude = value.abs();
  if (magnitude < 1e-12) return raw.trim();

  const powers = {
    '': 0,
    'G': 9,
    'g': 9,
    'M': 6,
    'k': 3,
    'K': 3,
    'm': -3,
    'u': -6,
    'U': -6,
    'µ': -6,
    'μ': -6,
    'n': -9,
    'N': -9,
    'p': -12,
    'P': -12,
  };
  final match = RegExp(
    r'^([+-]?)(\d*\.?\d+)(?:[eE]([+-]?\d+))?\s*([GgMkKmuUµμnNpP]?)$',
  ).firstMatch(raw.trim());
  if (match == null) return raw.trim();

  final power = magnitude >= 1e9
      ? 9
      : magnitude >= 1e6
      ? 6
      : magnitude >= 1e3
      ? 3
      : magnitude >= 1
      ? 0
      : magnitude >= 1e-3
      ? -3
      : magnitude >= 1e-6
      ? -6
      : magnitude >= 1e-9
      ? -9
      : -12;
  final suffix = {
    9: 'G',
    6: 'M',
    3: 'k',
    0: '',
    -3: 'm',
    -6: 'u',
    -9: 'n',
    -12: 'p',
  }[power]!;
  final mantissa = match[2]!;
  final exponent = int.parse(match[3] ?? '0') + powers[match[4]]!;
  final dot = mantissa.indexOf('.');
  final decimalPosition = (dot < 0 ? mantissa.length : dot) + exponent - power;
  final digits = mantissa.replaceAll('.', '');
  String scaled;
  if (decimalPosition <= 0) {
    scaled = '0.${'0' * -decimalPosition}$digits';
  } else if (decimalPosition >= digits.length) {
    scaled = '$digits${'0' * (decimalPosition - digits.length)}';
  } else {
    scaled =
        '${digits.substring(0, decimalPosition)}.${digits.substring(decimalPosition)}';
  }
  if (scaled.contains('.')) {
    scaled = scaled
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }
  scaled = scaled.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  return '${value < 0 ? '-' : ''}$scaled$suffix';
}

void compactComponentInput(TextEditingController controller) {
  final formatted = formatComponentValue(controller.text);
  if (formatted == controller.text) return;
  controller.value = TextEditingValue(
    text: formatted,
    selection: TextSelection.collapsed(offset: formatted.length),
  );
}

/// Normalizes after editing so typing additional digits remains predictable.
class CompactComponentInput extends StatelessWidget {
  final TextEditingController controller;
  final Widget child;

  const CompactComponentInput({
    super.key,
    required this.controller,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Focus(
    onFocusChange: (focused) {
      if (!focused) compactComponentInput(controller);
    },
    child: child,
  );
}
