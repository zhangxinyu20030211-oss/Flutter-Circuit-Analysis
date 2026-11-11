import 'package:flutter/material.dart';
import 'circuit_shell.dart';

class CircuitApp extends StatelessWidget {
  const CircuitApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: CircuitShell(),
    );
  }
}



