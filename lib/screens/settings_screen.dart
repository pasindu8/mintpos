import 'package:flutter/material.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:provider/provider.dart';

import '../providers/settings_provider.dart';
import 'backup_screen.dart';
import 'customers_screen.dart';
import 'expenses_screen.dart';
import 'reports_screen.dart';
import 'suppliers_screen.dart';
import '../services/printer_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _nameCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _footerCtrl = TextEditingController();
  final _earnEveryCtrl = TextEditingController();
  final _pointValueCtrl = TextEditingController();
  int _paperMm = 58;
  ThemeMode _themeMode = ThemeMode.light;
  double _fontScale = 1;
  bool _compactBilling = false;
  bool _loyaltyEnabled = true;

  List<BluetoothInfo> _pairedPrinters = [];
  bool _scanning = false;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      final s = context.read<SettingsProvider>();
      _nameCtrl.text = s.shopName;
      _addressCtrl.text = s.shopAddress;
      _phoneCtrl.text = s.shopPhone;
      _footerCtrl.text = s.footerNote;
      _paperMm = s.paperMm;
      _themeMode = s.themeMode;
      _fontScale = s.fontScale;
      _compactBilling = s.compactBillingLayout;
      _loyaltyEnabled = s.loyaltyEnabled;
      _earnEveryCtrl.text = s.loyaltyEarnEvery.toString();
      _pointValueCtrl.text = s.loyaltyPointValue.toString();
      _initialized = true;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _addressCtrl.dispose();
    _phoneCtrl.dispose();
    _footerCtrl.dispose();
    _earnEveryCtrl.dispose();
    _pointValueCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPrinters() async {
    final settings = context.read<SettingsProvider>();
    setState(() => _scanning = true);
    final list = await PrinterService.getPairedPrinters();
    await settings.refreshConnectionStatus();
    if (!mounted) return;
    setState(() {
      _pairedPrinters = list;
      _scanning = false;
    });
  }

  Future<void> _saveShopDetails() async {
    await context.read<SettingsProvider>().saveShopInfo(
      name: _nameCtrl.text,
      address: _addressCtrl.text,
      phone: _phoneCtrl.text,
      footer: _footerCtrl.text,
      paperSizeMm: _paperMm,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Shop settings saved offline!')),
    );
  }

  Future<void> _savePreferences() async {
    final earnEvery = double.tryParse(_earnEveryCtrl.text.trim());
    final pointValue = double.tryParse(_pointValueCtrl.text.trim());
    if (earnEvery == null ||
        pointValue == null ||
        !earnEvery.isFinite ||
        !pointValue.isFinite ||
        earnEvery <= 0 ||
        pointValue <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter valid loyalty point rates.')),
      );
      return;
    }
    try {
      await context.read<SettingsProvider>().savePreferences(
        newThemeMode: _themeMode,
        newFontScale: _fontScale,
        compactBilling: _compactBilling,
        newLoyaltyEnabled: _loyaltyEnabled,
        earnEveryAmount: earnEvery,
        pointValue: pointValue,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Preferences saved.')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save preferences: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final messenger = ScaffoldMessenger.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Shop & Printer Settings')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Bluetooth Thermal Printer',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        settings.isPrinterConnected
                            ? Icons.check_circle
                            : Icons.error_outline,
                        color: settings.isPrinterConnected
                            ? Colors.green
                            : Colors.orange,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          settings.isPrinterConnected
                              ? 'Connected: ${settings.savedPrinterName}'
                              : 'Not connected',
                        ),
                      ),
                      if (settings.isPrinterConnected)
                        TextButton(
                          onPressed: () => settings.disconnectPrinter(),
                          child: const Text('Disconnect'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _scanning ? null : _loadPrinters,
                          icon: _scanning
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.bluetooth_searching),
                          label: const Text('Load Paired Printers'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: settings.isPrinterConnected
                            ? () async {
                                final ok = await PrinterService.printTestPage(
                                  shopName: settings.shopName,
                                  paperMm: settings.paperMm,
                                );
                                if (!mounted) return;
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      ok
                                          ? 'Test page printed!'
                                          : 'Print failed!',
                                    ),
                                  ),
                                );
                              }
                            : null,
                        icon: const Icon(Icons.print),
                        label: const Text('Test'),
                      ),
                    ],
                  ),
                  if (_pairedPrinters.isNotEmpty) ...[
                    const Divider(height: 20),
                    ..._pairedPrinters.map(
                      (p) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.print_outlined),
                        title: Text(p.name),
                        subtitle: Text(p.macAdress),
                        trailing: ElevatedButton(
                          onPressed: () async {
                            final ok = await settings.connectPrinter(
                              p.name,
                              p.macAdress,
                            );
                            if (!mounted) return;
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  ok
                                      ? 'Connected to ${p.name}'
                                      : 'Could not connect to ${p.name}',
                                ),
                              ),
                            );
                          },
                          child: const Text('Connect'),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Receipt Details',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Shop Name',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _addressCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Address',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _phoneCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Phone Number',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _footerCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Footer Note',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 58, label: Text('58mm Paper')),
                      ButtonSegment(value: 80, label: Text('80mm Paper')),
                    ],
                    selected: {_paperMm},
                    onSelectionChanged: (val) =>
                        setState(() => _paperMm = val.first),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _saveShopDetails,
                      child: const Text('Save Receipt Settings'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'App Preferences & Loyalty',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 12),
                          SegmentedButton<ThemeMode>(
                            segments: const [
                              ButtonSegment(
                                value: ThemeMode.light,
                                icon: Icon(Icons.light_mode),
                                label: Text('Light'),
                              ),
                              ButtonSegment(
                                value: ThemeMode.dark,
                                icon: Icon(Icons.dark_mode),
                                label: Text('Dark'),
                              ),
                              ButtonSegment(
                                value: ThemeMode.system,
                                icon: Icon(Icons.settings_suggest),
                                label: Text('System'),
                              ),
                            ],
                            selected: {_themeMode},
                            onSelectionChanged: (value) =>
                                setState(() => _themeMode = value.first),
                          ),
                          const SizedBox(height: 12),
                          Text('Font size: ${(_fontScale * 100).round()}%'),
                          Slider(
                            value: _fontScale,
                            min: 0.8,
                            max: 1.4,
                            divisions: 6,
                            label: '${(_fontScale * 100).round()}%',
                            onChanged: (value) =>
                                setState(() => _fontScale = value),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Compact billing layout'),
                            value: _compactBilling,
                            onChanged: (value) =>
                                setState(() => _compactBilling = value),
                          ),
                          const Divider(),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Enable loyalty points'),
                            value: _loyaltyEnabled,
                            onChanged: (value) =>
                                setState(() => _loyaltyEnabled = value),
                          ),
                          if (_loyaltyEnabled) ...[
                            TextField(
                              controller: _earnEveryCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Earn 1 point per spend (Rs.)',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _pointValueCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Redeem value per point (Rs.)',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: _savePreferences,
                              child: const Text('Save Preferences'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.people_outline),
                  title: const Text('Customers & Loyalty'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const CustomersScreen(),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.local_shipping_outlined),
                  title: const Text('Suppliers & Stock Receiving'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const SuppliersScreen(),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.bar_chart),
                  title: const Text('Sales Reports & Exports'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const ReportsScreen(),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.receipt_long),
                  title: const Text('Daily Expenses'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const ExpensesScreen(),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.cloud_sync_outlined),
                  title: const Text('Encrypted Cloud Backups'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const BackupScreen(),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Card(
            child: ListTile(
              leading: Icon(Icons.info_outline),
              title: Text(
                'MintPOS',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text('Version 1.0.0 • Developed by Dulshan Labs'),
            ),
          ),
        ],
      ),
    );
  }
}
