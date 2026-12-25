import 'package:flutter/material.dart';

import '../services/sync_service.dart';

// Cloud icon in the app bar. It shows whether this device is connected to
// the shared database, and opens a dialog to set the server address.
class SyncButton extends StatefulWidget {
  const SyncButton({super.key});

  @override
  State<SyncButton> createState() => _SyncButtonState();
}

class _SyncButtonState extends State<SyncButton> {
  @override
  void initState() {
    super.initState();
    SyncService.instance.start();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SyncStatus>(
      valueListenable: SyncService.instance.status,
      builder: (context, status, _) => IconButton(
        tooltip: switch (status.state) {
          SyncState.connected => 'Shared database: connected',
          SyncState.connecting => 'Shared database: connecting',
          SyncState.offline => 'Shared database: offline',
          SyncState.notSet => 'Shared database: not set',
        },
        icon: Icon(switch (status.state) {
          SyncState.connected => Icons.cloud_done,
          SyncState.connecting => Icons.cloud_sync,
          SyncState.offline || SyncState.notSet => Icons.cloud_off,
        }),
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => const _SyncDialog(),
        ),
      ),
    );
  }
}

class _SyncDialog extends StatefulWidget {
  const _SyncDialog();

  @override
  State<_SyncDialog> createState() => _SyncDialogState();
}

class _SyncDialogState extends State<_SyncDialog> {
  final _controller =
      TextEditingController(text: SyncService.instance.serverUrl);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Shared database'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ValueListenableBuilder<SyncStatus>(
            valueListenable: SyncService.instance.status,
            builder: (context, status, _) => Text(status.message),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Laptop IP address',
              hintText: '192.168.0.5',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: () => SyncService.instance.setServer(_controller.text),
          child: const Text('Connect'),
        ),
      ],
    );
  }
}
// END OF FILE
