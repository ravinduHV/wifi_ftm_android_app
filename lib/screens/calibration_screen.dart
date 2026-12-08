import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/rtt_controller.dart';

class CalibrationScreen extends ConsumerStatefulWidget {
  const CalibrationScreen({super.key});

  @override
  ConsumerState<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState extends ConsumerState<CalibrationScreen> {
  String? _selectedBssid;
  final _trueDistCtrl = TextEditingController(text: '2.0');
  final _samplesCtrl = TextEditingController(text: '20');

  @override
  void dispose() {
    _trueDistCtrl.dispose();
    _samplesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(rttControllerProvider);
    final controller = ref.read(rttControllerProvider.notifier);
    final cal = appState.calibration;

    if (_selectedBssid == null && appState.anchors.isNotEmpty) {
      _selectedBssid = appState.anchors.first.bssid;
    } else if (_selectedBssid != null &&
        !appState.anchors.any((a) => a.bssid == _selectedBssid)) {
      _selectedBssid =
          appState.anchors.isNotEmpty ? appState.anchors.first.bssid : null;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Anchor Offset Calibration')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Place the phone at a known true distance from one anchor, ensure '
            'ranging is running, and collect N samples. The mean error '
            '(measured - true) is stored as that anchor\'s calibration offset.',
          ),
          const SizedBox(height: 16),
          if (appState.anchors.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('Add at least one anchor in the Anchors tab first.'),
              ),
            )
          else ...[
            DropdownButtonFormField<String>(
              value: _selectedBssid,
              decoration: const InputDecoration(
                labelText: 'Target Anchor',
                border: OutlineInputBorder(),
              ),
              items: appState.anchors
                  .map(
                    (a) => DropdownMenuItem(
                      value: a.bssid,
                      child: Text(
                        '${a.name.isNotEmpty ? a.name : a.bssid} '
                        '(offset: ${a.offsetMeters.toStringAsFixed(3)} m)',
                      ),
                    ),
                  )
                  .toList(),
              onChanged: cal.isRunning
                  ? null
                  : (val) => setState(() => _selectedBssid = val),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _trueDistCtrl,
                    enabled: !cal.isRunning,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'True Distance (m)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _samplesCtrl,
                    enabled: !cal.isRunning,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Samples (N)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _selectedBssid == null
                  ? null
                  : () async {
                      if (cal.isRunning) {
                        controller.cancelCalibration();
                        return;
                      }
                      final trueDist =
                          double.tryParse(_trueDistCtrl.text.trim()) ?? 2.0;
                      final n =
                          (int.tryParse(_samplesCtrl.text.trim()) ?? 20).clamp(3, 500);
                      if (!appState.isRanging) {
                        await controller.startRanging();
                      }
                      controller.startCalibration(
                        anchorBssid: _selectedBssid!,
                        trueDistanceMeters: trueDist,
                        targetSamples: n,
                      );
                    },
              icon: Icon(cal.isRunning ? Icons.stop : Icons.play_arrow),
              label: Text(
                cal.isRunning
                    ? 'Cancel Calibration (${cal.samplesMeters.length}/${cal.targetSamples})'
                    : 'Start Calibration',
              ),
            ),
            if (cal.isRunning) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(
                value: cal.targetSamples > 0
                    ? cal.samplesMeters.length / cal.targetSamples
                    : null,
              ),
              const SizedBox(height: 8),
              Text(
                'Collecting samples: ${cal.samplesMeters.length} / ${cal.targetSamples}',
              ),
            ],
            if (cal.computedOffsetMeters != null &&
                cal.computedStdDevMeters != null) ...[
              const SizedBox(height: 16),
              Card(
                color: Theme.of(context).colorScheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Last Calibration Result (Saved)',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Mean Error (Offset): '
                        '${cal.computedOffsetMeters!.toStringAsFixed(3)} m',
                      ),
                      Text(
                        'Sample Std Dev: '
                        '${cal.computedStdDevMeters!.toStringAsFixed(3)} m',
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
