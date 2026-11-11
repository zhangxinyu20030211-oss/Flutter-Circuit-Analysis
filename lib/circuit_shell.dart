import 'package:flutter/material.dart';
import 'circuit_controller.dart';
import 'circuit_home_page.dart';
import 'calculation_circuit_detail.dart';

class CircuitShell extends StatefulWidget {
  const CircuitShell({super.key});

  @override
  State<CircuitShell> createState() => _CircuitShellState();
}

class _CircuitShellState extends State<CircuitShell> {
  int selectedIndex = 0;
  late final CircuitController controller;

  @override
  void initState() {
    super.initState();
    controller = CircuitController();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget page;
    switch (selectedIndex) {
      case 0:
        page = CircuitHomePage(controller: controller);
        break;
      case 1:
        page = CalcStepsPage(controller: controller);
        break;
      default:
        page = const SizedBox();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        return Scaffold(
          body: Row(
            children: [

              Container(
                width: 50,
                child: SafeArea(
                  child: NavigationRail(
                    minWidth: 50,
                    extended: false,
                    selectedIndex: selectedIndex,
                    onDestinationSelected: (i) =>
                        setState(() => selectedIndex = i),
                    destinations: const [
                      NavigationRailDestination(
                        icon: Icon(Icons.edit),
                        label: Text('Edit'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.fullscreen),
                        label: Text('Circuit Diagram'),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(child: page),
            ],
          ),
        );
      },
    );
  }
}



