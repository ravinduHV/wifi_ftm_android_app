import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/anchor.dart';
import '../state/rtt_controller.dart';

class AnchorsScreen extends ConsumerWidget {
  const AnchorsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(rttControllerProvider);
    final controller = ref.read(rttControllerProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: const Text('FTM Anchors'),
        actions: [
          IconButton(
            tooltip: 'Pick from 802.11mc Scan',
            icon: const Icon(Icons.wifi_find),
            onPressed: () async {
              await controller.scanResponders();
              if (context.mounted) {
                _showScanPicker(context, ref);
              }
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAnchorDialog(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Add Anchor'),
      ),
      body: appState.anchors.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No anchors configured.\nTap "Add Anchor" or use the Scan icon to import discovered ESP32-S3 FTM responders.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: appState.anchors.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final anchor = appState.anchors[index];
                return Card(
                  child: ListTile(
                    title: Text(
                      anchor.name.isNotEmpty ? anchor.name : anchor.bssid,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      'BSSID: ${anchor.bssid}\n'
                      'Pos: (${anchor.x.toStringAsFixed(2)}, ${anchor.y.toStringAsFixed(2)}) m | '
                      'Offset: ${anchor.offsetMeters.toStringAsFixed(3)} m',
                    ),
                    isThreeLine: true,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () =>
                              _showAnchorDialog(context, ref, existing: anchor),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => controller.deleteAnchor(anchor.bssid),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  Future<void> _showScanPicker(BuildContext context, WidgetRef ref) async {
    final responders = ref.read(rttControllerProvider).scannedResponders;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        if (responders.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'No 802.11mc responders found matching the SSID prefix in Settings.',
            ),
          );
        }
        return ListView.builder(
          itemCount: responders.length,
          itemBuilder: (_, idx) {
            final r = responders[idx];
            return ListTile(
              leading: const Icon(Icons.router),
              title: Text(r.ssid.isNotEmpty ? r.ssid : '(hidden SSID)'),
              subtitle: Text('${r.bssid}  |  ${r.rssi} dBm  |  ${r.frequency} MHz'),
              onTap: () {
                Navigator.of(ctx).pop();
                _showAnchorDialog(
                  context,
                  ref,
                  prefillBssid: r.bssid,
                  prefillName: r.ssid,
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _showAnchorDialog(
    BuildContext context,
    WidgetRef ref, {
    Anchor? existing,
    String? prefillBssid,
    String? prefillName,
  }) async {
    final bssidCtrl = TextEditingController(
      text: existing?.bssid ?? prefillBssid ?? '',
    );
    final nameCtrl = TextEditingController(
      text: existing?.name ?? prefillName ?? '',
    );
    final xCtrl = TextEditingController(
      text: existing != null ? existing.x.toString() : '0.0',
    );
    final yCtrl = TextEditingController(
      text: existing != null ? existing.y.toString() : '0.0',
    );
    final offsetCtrl = TextEditingController(
      text: existing != null ? existing.offsetMeters.toStringAsFixed(3) : '0.0',
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Anchor' : 'Edit Anchor'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: bssidCtrl,
                decoration: const InputDecoration(
                  labelText: 'BSSID (MAC)',
                  hintText: 'aa:bb:cc:dd:ee:ff',
                ),
                enabled: existing == null,
              ),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Anchor Name',
                  hintText: 'FTM_AP_1',
                ),
              ),
              TextField(
                controller: xCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: const InputDecoration(labelText: 'X Coordinate (m)'),
              ),
              TextField(
                controller: yCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: const InputDecoration(labelText: 'Y Coordinate (m)'),
              ),
              TextField(
                controller: offsetCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Calibration Offset (m)',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final bssid = Anchor.normalizeBssid(bssidCtrl.text);
              if (bssid.isEmpty) return;
              final anchor = Anchor(
                bssid: bssid,
                name: nameCtrl.text.trim(),
                x: double.tryParse(xCtrl.text.trim()) ?? 0.0,
                y: double.tryParse(yCtrl.text.trim()) ?? 0.0,
                offsetMeters: double.tryParse(offsetCtrl.text.trim()) ?? 0.0,
              );
              ref.read(rttControllerProvider.notifier).upsertAnchor(anchor);
              Navigator.of(ctx).pop();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
