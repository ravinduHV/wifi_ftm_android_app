import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/rtt_controller.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _intervalCtrl = TextEditingController();
  final _stdDevCtrl = TextEditingController();
  final _prefixCtrl = TextEditingController();
  bool _initialized = false;

  @override
  void dispose() {
    _intervalCtrl.dispose();
    _stdDevCtrl.dispose();
    _prefixCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(rttControllerProvider).settings;
    final controller = ref.read(rttControllerProvider.notifier);

    if (!_initialized) {
      _intervalCtrl.text = settings.rangingIntervalMs.toString();
      _stdDevCtrl.text = settings.stdDevThresholdMeters.toString();
      _prefixCtrl.text = settings.ssidPrefix;
      _initialized = true;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _intervalCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Ranging Interval (ms)',
              helperText:
                  'Android throttles foreground RTT (~few requests / 10 s); 1500-2500 ms recommended.',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _stdDevCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Max Std Dev Threshold (m)',
              helperText:
                  'Measurements with distanceStdDev > threshold are dropped from positioning.',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _prefixCtrl,
            decoration: const InputDecoration(
              labelText: 'SSID Prefix Filter',
              helperText:
                  'Only range against 802.11mc APs starting with this prefix (leave blank for all).',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            title: const Text('2D Kalman Smoothing'),
            subtitle: const Text(
              'Smooth trilateration output with a lightweight 2D constant-position Kalman filter.',
            ),
            value: settings.smoothingEnabled,
            onChanged: (val) => controller.updateSettings(
              settings.copyWith(smoothingEnabled: val),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () {
              final interval =
                  (int.tryParse(_intervalCtrl.text.trim()) ?? 2000)
                      .clamp(500, 30000);
              final stdDev =
                  (double.tryParse(_stdDevCtrl.text.trim()) ?? 2.5)
                      .clamp(0.1, 20.0);
              final prefix = _prefixCtrl.text.trim();

              controller.updateSettings(
                settings.copyWith(
                  rangingIntervalMs: interval,
                  stdDevThresholdMeters: stdDev,
                  ssidPrefix: prefix,
                ),
              );
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Settings saved.')),
              );
            },
            icon: const Icon(Icons.save),
            label: const Text('Save Settings'),
          ),
        ],
      ),
    );
  }
}
