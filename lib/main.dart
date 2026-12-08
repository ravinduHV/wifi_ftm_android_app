import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'screens/anchors_screen.dart';
import 'screens/calibration_screen.dart';
import 'screens/map_screen.dart';
import 'screens/ranging_screen.dart';
import 'screens/settings_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: WifiRttApp()));
}

class WifiRttApp extends StatelessWidget {
  const WifiRttApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Wi-Fi RTT Positioning',
      theme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
      ),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;

  static const _screens = <Widget>[
    RangingScreen(),
    MapScreen(),
    AnchorsScreen(),
    CalibrationScreen(),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: _screens,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.radar),
            label: 'Ranging',
          ),
          NavigationDestination(
            icon: Icon(Icons.map_outlined),
            label: '2D Map',
          ),
          NavigationDestination(
            icon: Icon(Icons.router_outlined),
            label: 'Anchors',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune),
            label: 'Calibrate',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
