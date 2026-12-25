import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/product.dart';
import '../providers/settings_provider.dart';
import '../services/db_helper.dart';
import '../services/printer_service.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<BillRecord> _bills = [];
  int _todayCount = 0;
  double _todaySales = 0.0;
  double _todayGrossProfit = 0.0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final bills = await DBHelper.getAllBills();
    final summary = await DBHelper.getTodaySummary();
    if (!mounted) return;
    setState(() {
      _bills = bills;
      _todayCount = (summary['count'] as int?) ?? 0;
      _todaySales = (summary['sales'] as double?) ?? 0.0;
      _todayGrossProfit = (summary['gross_profit'] as double?) ?? 0.0;
      _loading = false;
    });
  }

  Future<void> _showBillDetails(BillRecord bill) async {
    final decoded = (jsonDecode(bill.itemsJson) as List<dynamic>)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final date = DateTime.tryParse(bill.dateIso) ?? DateTime.now();
    final paymentDetails = (jsonDecode(bill.paymentDetailsJson) as List)
        .map(
          (item) =>
              PaymentEntry.fromMap(Map<String, dynamic>.from(item as Map)),
        )
        .toList();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Bill #${bill.id}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(DateFormat('dd MMM yyyy, hh:mm a').format(date)),
                ],
              ),
              const Divider(),
              ...decoded.map(
                (item) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(child: Text('${item['name']} x${item['qty']}')),
                      Text(
                        'Rs. ${((item['price'] as num) * (item['qty'] as num)).toStringAsFixed(2)}',
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'TOTAL',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  Text(
                    'Rs. ${bill.total.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
              if (bill.returnedTotal > 0) ...[
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Refunded'),
                    Text('Rs. ${bill.returnedTotal.toStringAsFixed(2)}'),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  if (bill.returnedTotal < bill.total)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _showReturnDialog(bill);
                        },
                        icon: const Icon(Icons.assignment_return),
                        label: const Text('Return Items'),
                      ),
                    ),
                  if (bill.returnedTotal < bill.total) const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () async {
                        final settings = context.read<SettingsProvider>();
                        final messenger = ScaffoldMessenger.of(context);
                        final ok = await PrinterService.printBill(
                          shopName: settings.shopName,
                          shopAddress: settings.shopAddress,
                          shopPhone: settings.shopPhone,
                          footerNote: settings.footerNote,
                          paperMm: settings.paperMm,
                          billId: bill.id ?? 0,
                          date: date,
                          items: decoded,
                          subtotal: bill.subtotal,
                          discount: bill.discount,
                          total: bill.total,
                          cashReceived: bill.cashReceived,
                          balance: bill.balance,
                          paymentDetails: paymentDetails,
                        );
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              ok
                                  ? 'Reprinted Bill #${bill.id}'
                                  : 'Printer not connected!',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.print),
                      label: const Text('Reprint'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showReturnDialog(BillRecord bill) async {
    final billId = bill.id;
    if (billId == null) return;
    final items = await DBHelper.getReturnableItems(billId);
    if (!mounted) return;
    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('All bill items have already been returned.'),
        ),
      );
      return;
    }
    final selected = <String, int>{
      for (final item in items) item['barcode'] as String: 0,
    };
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Return from Bill #$billId'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: items.map((item) {
                final barcode = item['barcode'] as String;
                final remaining = item['remainingQty'] as int;
                final qty = selected[barcode] ?? 0;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(item['name'] as String),
                  subtitle: Text('Returnable: $remaining'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        onPressed: qty == 0
                            ? null
                            : () => setDialogState(
                                () => selected[barcode] = qty - 1,
                              ),
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      Text('$qty'),
                      IconButton(
                        onPressed: qty >= remaining
                            ? null
                            : () => setDialogState(
                                () => selected[barcode] = qty + 1,
                              ),
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: selected.values.every((qty) => qty == 0)
                  ? null
                  : () async {
                      final quantities = Map<String, int>.fromEntries(
                        selected.entries.where((entry) => entry.value > 0),
                      );
                      try {
                        await DBHelper.processReturn(
                          billId: billId,
                          quantities: quantities,
                        );
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        await _loadData();
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Return processed and stock restored.',
                            ),
                          ),
                        );
                      } catch (error) {
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(
                              content: Text('Could not process return: $error'),
                            ),
                          );
                        }
                      }
                    },
              child: const Text('Process Refund'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bill History'),
        actions: [
          IconButton(onPressed: _loadData, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Container(
                  margin: const EdgeInsets.all(12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            "Today's Sales",
                            style: TextStyle(fontSize: 13),
                          ),
                          Text(
                            'Rs. ${_todaySales.toStringAsFixed(2)}',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'Gross profit: Rs. ${_todayGrossProfit.toStringAsFixed(2)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                      Chip(label: Text('$_todayCount bills')),
                    ],
                  ),
                ),
                Expanded(
                  child: _bills.isEmpty
                      ? const Center(child: Text('No bills saved yet.'))
                      : RefreshIndicator(
                          onRefresh: _loadData,
                          child: ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            itemCount: _bills.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, idx) {
                              final bill = _bills[idx];
                              final date =
                                  DateTime.tryParse(bill.dateIso) ??
                                  DateTime.now();
                              return Card(
                                child: ListTile(
                                  leading: CircleAvatar(
                                    child: Text('#${bill.id}'),
                                  ),
                                  title: Text(
                                    'Rs. ${bill.total.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  subtitle: Text(
                                    DateFormat('dd MMM yyyy • hh:mm a')
                                        .format(date),
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => _showBillDetails(bill),
                                ),
                              );
                            },
                          ),
                        ),
                ),
              ],
            ),
    );
  }
}
