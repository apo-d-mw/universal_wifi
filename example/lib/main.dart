import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:universal_wifi/universal_wifi.dart';

void main() {
  runApp(const ExampleApp());
}

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'universal_wifi example',
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _bluetoothBaseUuidSuffix = '-0000-1000-8000-00805f9b34fb';

  final _wifi = UniversalWifi();
  final _manufacturerIdController = TextEditingController();
  final _serviceUuidController = TextEditingController();
  List<DiscoveredNetwork> _networks = [];
  String? _currentNetwork;
  bool _isScanning = false;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _refreshCurrentNetwork();
  }

  @override
  void dispose() {
    _wifi.stopScan();
    _manufacturerIdController.dispose();
    _serviceUuidController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final capabilities = UniversalWifi.capabilities;
    return Scaffold(
      appBar: AppBar(title: const Text('universal_wifi')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Wi-Fi scan: ${capabilities.canScanWifi}  BLE scan: ${capabilities.canScanBle}  '
            'Connect: ${capabilities.canConnect}',
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: Text('Current network: ${_currentNetwork ?? '-'}')),
              IconButton(icon: const Icon(Icons.refresh), onPressed: _refreshCurrentNetwork),
              TextButton(onPressed: _isBusy ? null : _disconnect, child: const Text('Disconnect')),
            ],
          ),
          const Divider(),
          if (capabilities.canScanBle) ...[
            TextField(
              controller: _manufacturerIdController,
              enabled: !_isScanning,
              decoration: const InputDecoration(labelText: 'BLE manufacturer id (hex, e.g. FFFF)'),
            ),
            TextField(
              controller: _serviceUuidController,
              enabled: !_isScanning,
              decoration: const InputDecoration(labelText: 'BLE service UUID (16-bit or 128-bit)'),
            ),
            const SizedBox(height: 8),
          ],
          FilledButton(
            onPressed: _isScanning ? _stopScan : _startScan,
            child: Text(_isScanning ? 'Stop scan' : 'Start scan'),
          ),
          const SizedBox(height: 8),
          for (final network in _networks)
            ListTile(
              title: Text(network.ssid),
              trailing: Chip(label: Text(network.source.name)),
              onTap: _isBusy ? null : () => _connect(network.ssid),
            ),
        ],
      ),
    );
  }

  Future<void> _startScan() async {
    final result = await _wifi.startScan((networks) {
      if (mounted) setState(() => _networks = networks);
    }, ble: _bleScanOptions());
    if (!mounted) return;
    setState(() => _isScanning = result.isSuccess);
    _showResult('Scan', result);
  }

  Future<void> _stopScan() async {
    await _wifi.stopScan();
    if (!mounted) return;
    setState(() {
      _isScanning = false;
      _networks = [];
    });
  }

  Future<void> _connect(String ssid) async {
    final password = await showDialog<String>(
      context: context,
      builder: (context) => _PasswordDialog(ssid: ssid),
    );
    if (password == null || !mounted) return;
    setState(() => _isBusy = true);
    final result = await _wifi.connect(ssid, password);
    if (!mounted) return;
    setState(() => _isBusy = false);
    _showResult('Connect to $ssid', result);
    await _refreshCurrentNetwork();
  }

  Future<void> _disconnect() async {
    setState(() => _isBusy = true);
    final result = await _wifi.disconnect();
    if (!mounted) return;
    setState(() => _isBusy = false);
    _showResult('Disconnect', result);
    await _refreshCurrentNetwork();
  }

  Future<void> _refreshCurrentNetwork() async {
    final result = await _wifi.currentNetwork();
    if (!mounted) return;
    setState(() {
      _currentNetwork = switch (result) {
        WifiSuccess(:final value) => value,
        WifiFailure(:final reason) => 'unavailable (${reason.name})',
      };
    });
  }

  BleScanOptions? _bleScanOptions() {
    final manufacturerId = int.tryParse(_manufacturerIdController.text.trim(), radix: 16);
    final serviceUuid = _serviceUuidController.text.trim().toLowerCase();
    if (manufacturerId == null && serviceUuid.isEmpty) return null;
    return BleScanOptions(
      manufacturerId: manufacturerId,
      serviceUuids: [if (serviceUuid.isNotEmpty) serviceUuid],
      ssidFromAdvertisement: (advertisement) => _ssidFromAdvertisement(advertisement, manufacturerId, serviceUuid),
    );
  }

  String? _ssidFromAdvertisement(BleAdvertisement advertisement, int? manufacturerId, String serviceUuid) {
    final manufacturerPayload = manufacturerId == null ? null : advertisement.manufacturerData[manufacturerId];
    final servicePayload = advertisement.serviceData.entries
        .where((entry) => _isSameUuid(entry.key, serviceUuid))
        .map((entry) => entry.value)
        .firstOrNull;
    final decoded = _printableAscii(manufacturerPayload) ?? _printableAscii(servicePayload);
    return decoded ?? advertisement.name;
  }

  bool _isSameUuid(String advertised, String configured) {
    if (configured.isEmpty) return false;
    final key = advertised.toLowerCase();
    return switch (configured.length) {
      4 => key == '0000$configured$_bluetoothBaseUuidSuffix',
      8 => key == '$configured$_bluetoothBaseUuidSuffix',
      _ => key == configured,
    };
  }

  String? _printableAscii(Uint8List? payload) {
    if (payload == null) return null;
    final text = String.fromCharCodes(payload.where((byte) => byte >= 0x20 && byte < 0x7f)).trim();
    return text.isEmpty ? null : text;
  }

  void _showResult(String action, WifiResult<void> result) {
    final message = switch (result) {
      WifiSuccess() => '$action: OK',
      WifiFailure(:final reason, :final cause) => '$action failed: ${reason.name}${cause == null ? '' : ' ($cause)'}',
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _PasswordDialog extends StatefulWidget {
  final String ssid;

  const _PasswordDialog({required this.ssid});

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Join ${widget.ssid}'),
      content: TextField(
        controller: _controller,
        obscureText: true,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Password'),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.of(context).pop(_controller.text), child: const Text('Join')),
      ],
    );
  }
}
