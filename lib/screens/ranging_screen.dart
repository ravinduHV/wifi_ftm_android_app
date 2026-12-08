import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/anchor.dart';
import '../models/ranging_measurement.dart';
import '../state/rtt_controller.dart';

class RangingScreen extends ConsumerStatefulWidget {
  const RangingScreen({super.key});

  @override
  ConsumerState<RangingScreen> createState() => _RangingScreenState();
}

class _RangingScreenState extends ConsumerState<RangingScreen> {
  final _labelCtrl = TextEditingController();
  final _gtXCtrl = TextEditingController();
  final _gtYCtrl = TextEditingController();
  Timer? _ageRefreshTimer;

  @override
  void initState() {
    super.initState();
    // Refresh measurement ages every second while visible.
    _ageRefreshTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ageRefreshTimer?.cancel();
    _labelCtrl.dispose();
    _gtXCtrl.dispose();
    _gtYCtrl.dispose();
    super.dispose();
  }

  void _syncGroundTruth() {
    final x = double.tryParse(_gtXCtrl.text.trim());
    final y = double.tryParse(_gtYCtrl.text.trim());
    ref.read(rttControllerProvider.notifier).setGroundTruth(
          label: _labelCtrl.text.trim(),
          x: x,
          y: y,
        );
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(rttControllerProvider);
    final controller = ref.read(rttControllerProvider.notifier);
    final caps = appState.capabilities;
    final now = DateTime.now();

    final anchorByBssid = {for (final a in appState.anchors) a.bssid: a};
    final allBssids = <String>{
      ...appState.anchors.map((a) => a.bssid),
      ...appState.latestMeasurements.keys,
    }.toList()
      ..sort();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Live Wi-Fi RTT Ranging'),
        actions: [
          IconButton(
            tooltip: 'Scan 802.11mc APs',
            icon: const Icon(Icons.wifi_find),
            onPressed: controller.scanResponders,
          ),
          IconButton(
            tooltip: 'Refresh Status',
            icon: const Icon(Icons.refresh),
            onPressed: () async {
              await controller.refreshCapabilities();
              await controller.checkPermissions();
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _buildStatusCard(context, appState, caps, controller),
          const SizedBox(height: 10),
          _buildControlsRow(appState, controller),
          const SizedBox(height: 10),
          _buildCsvCard(context, appState, controller),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Per-Anchor Measurements (${allBssids.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  if (allBssids.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'No anchors or ranging results yet. Add anchors in the Anchors tab or tap Scan.',
                      ),
                    )
                  else
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columnSpacing: 14,
                        columns: const [
                          DataColumn(label: Text('Anchor')),
                          DataColumn(label: Text('Dist (m)')),
                          DataColumn(label: Text('StdDev (m)')),
                          DataColumn(label: Text('RSSI')),
                          DataColumn(label: Text('Succ/Att')),
                          DataColumn(label: Text('Age')),
                        ],
                        rows: allBssids.map((bssid) {
                          final anchor = anchorByBssid[bssid];
                          final m = appState.latestMeasurements[bssid];
                          return _buildRow(bssid, anchor, m, now);
                        }).toList(),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusCard(
    BuildContext context,
    RttAppState appState,
    RttCapabilities caps,
    RttController controller,
  ) {
    final locationWarning = !caps.isLocationEnabled;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _statusChip('RTT HW', caps.hasRttFeature),
                _statusChip('RTT Ready', caps.isAvailable),
                _statusChip('Location', caps.isLocationEnabled),
                _statusChip('Perms', appState.permissionsGranted),
                Chip(label: Text('MaxPeers: ${caps.maxPeers}')),
              ],
            ),
            if (!appState.permissionsGranted) ...[
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: controller.requestPermissions,
                icon: const Icon(Icons.security),
                label: const Text('Grant Location & Nearby Wi-Fi Permissions'),
              ),
            ],
            if (locationWarning) ...[
              const SizedBox(height: 8),
              const Text(
                'Location Services are OFF. Android requires Location to be ON for Wi-Fi RTT scanning and ranging.',
                style: TextStyle(color: Colors.red, fontWeight: FontWeight.w600),
              ),
            ],
            if (appState.lastError != null) ...[
              const SizedBox(height: 6),
              Text(
                appState.lastError!,
                style: const TextStyle(color: Colors.red),
              ),
            ] else if (appState.statusMessage != null) ...[
              const SizedBox(height: 6),
              Text(
                appState.statusMessage!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statusChip(String label, bool ok) {
    return Chip(
      avatar: Icon(
        ok ? Icons.check_circle : Icons.cancel,
        size: 18,
        color: ok ? Colors.green : Colors.red,
      ),
      label: Text(label),
    );
  }

  Widget _buildControlsRow(RttAppState appState, RttController controller) {
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: appState.isRanging
                ? controller.stopRanging
                : controller.startRanging,
            icon: Icon(appState.isRanging ? Icons.stop : Icons.play_arrow),
            label: Text(appState.isRanging ? 'Stop Ranging' : 'Start Ranging'),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          onPressed: controller.scanResponders,
          icon: const Icon(Icons.search),
          label: Text('Scan (${appState.scannedResponders.length})'),
        ),
      ],
    );
  }

  Widget _buildCsvCard(
    BuildContext context,
    RttAppState appState,
    RttController controller,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'CSV Data Logging',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _labelCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Ground Truth Label',
                      hintText: 'e.g. P1',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => _syncGroundTruth(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _gtXCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'GT X (m)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => _syncGroundTruth(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _gtYCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'GT Y (m)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => _syncGroundTruth(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                FilledButton.tonalIcon(
                  onPressed: controller.toggleRecording,
                  icon: Icon(
                    appState.isRecording
                        ? Icons.stop_circle_outlined
                        : Icons.fiber_manual_record,
                    color: appState.isRecording ? Colors.red : null,
                  ),
                  label: Text(
                    appState.isRecording ? 'Stop CSV' : 'Record CSV',
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed:
                      controller.hasShareableLogs ? controller.shareLogs : null,
                  icon: const Icon(Icons.share),
                  label: const Text('Share'),
                ),
                const Spacer(),
                Text(
                  'Raw: ${appState.rawLogRows} | Pos: ${appState.posLogRows}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  DataRow _buildRow(
    String bssid,
    Anchor? anchor,
    RangingMeasurement? m,
    DateTime now,
  ) {
    final title = anchor != null && anchor.name.isNotEmpty
        ? '${anchor.name}\n$bssid'
        : bssid;

    if (m == null) {
      return DataRow(
        cells: [
          DataCell(Text(title, style: const TextStyle(fontSize: 12))),
          const DataCell(Text('—')),
          const DataCell(Text('—')),
          const DataCell(Text('—')),
          const DataCell(Text('—')),
          const DataCell(Text('—')),
        ],
      );
    }

    final ageSec = now.difference(m.receivedAt).inMilliseconds / 1000.0;
    final calDist = (m.isSuccess && anchor != null)
        ? (m.distanceMeters! - anchor.offsetMeters)
        : m.distanceMeters;

    final distText = m.isSuccess
        ? '${calDist!.toStringAsFixed(2)}m'
        : 'ERR(${m.status})';
    final stdText =
        m.isSuccess ? '${m.stdDevMeters!.toStringAsFixed(2)}m' : '—';
    final rssiText = m.rssi != null ? '${m.rssi} dBm' : '—';
    final ratioText = '${m.numSuccessful}/${m.numAttempted}';

    return DataRow(
      cells: [
        DataCell(Text(title, style: const TextStyle(fontSize: 12))),
        DataCell(
          Text(
            distText,
            style: TextStyle(
              color: m.isSuccess ? null : Colors.red,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        DataCell(Text(stdText)),
        DataCell(Text(rssiText)),
        DataCell(Text(ratioText)),
        DataCell(Text('${ageSec.toStringAsFixed(1)}s')),
      ],
    );
  }
}
