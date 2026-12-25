import 'dart:io';

import 'package:excel/excel.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../services/db_helper.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  int _days = 7;
  bool _loading = true;
  Map<String, num> _summary = const {};
  List<Map<String, Object?>> _products = const [];
  List<Map<String, Object?>> _daily = const [];

  DateTime get _from => DateTime.now().subtract(Duration(days: _days - 1));

  DateTime get _to => DateTime.now();

  @override
  void initState() {
    super.initState();
    _loadReport();
  }

  Future<void> _loadReport() async {
    setState(() => _loading = true);
    try {
      final values = await Future.wait([
        DBHelper.getFinancialSummary(from: _from, to: _to),
        DBHelper.getProductSalesReport(from: _from, to: _to),
        DBHelper.getDailySales(days: _days),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = values[0] as Map<String, num>;
        _products = values[1] as List<Map<String, Object?>>;
        _daily = values[2] as List<Map<String, Object?>>;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not load reports: $error')));
    }
  }

  String _money(num value) => 'Rs. ${value.toStringAsFixed(2)}';

  Future<void> _sharePdf() async {
    try {
      final document = pw.Document();
      document.addPage(
        pw.MultiPage(
          build: (context) => [
            pw.Text(
              'Shop POS Sales Report',
              style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 8),
            pw.Text(
              '${DateFormat.yMMMd().format(_from)} - ${DateFormat.yMMMd().format(_to)}',
            ),
            pw.SizedBox(height: 16),
            pw.TableHelper.fromTextArray(
              headers: const ['Metric', 'Value'],
              data: [
                ['Sales', _money(_summary['sales'] ?? 0)],
                ['Bills', '${_summary['count'] ?? 0}'],
                ['Gross Profit', _money(_summary['gross_profit'] ?? 0)],
                ['Expenses', _money(_summary['expenses'] ?? 0)],
                ['Net Profit', _money(_summary['net_profit'] ?? 0)],
              ],
            ),
            pw.SizedBox(height: 20),
            pw.Text(
              'Product Sales',
              style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 8),
            pw.TableHelper.fromTextArray(
              headers: const ['Product', 'Barcode', 'Qty', 'Sales'],
              data: _products
                  .map(
                    (product) => [
                      product['name'] as String,
                      product['barcode'] as String,
                      '${product['quantity']}',
                      _money(product['sales'] as num),
                    ],
                  )
                  .toList(),
            ),
          ],
        ),
      );
      final directory = await getTemporaryDirectory();
      final file = File(
        '${directory.path}\\sales-report-${DateTime.now().millisecondsSinceEpoch}.pdf',
      );
      await file.writeAsBytes(await document.save());
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          subject: 'Shop POS sales report',
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not export PDF: $error')));
      }
    }
  }

  Future<void> _shareExcel() async {
    try {
      final workbook = Excel.createExcel();
      final sheet = workbook['Sales Report'];
      sheet.appendRow([TextCellValue('Shop POS Sales Report')]);
      sheet.appendRow([
        TextCellValue(
          '${DateFormat.yMMMd().format(_from)} - ${DateFormat.yMMMd().format(_to)}',
        ),
      ]);
      sheet.appendRow([TextCellValue('Metric'), TextCellValue('Value')]);
      for (final entry in [
        ('Sales', _summary['sales'] ?? 0),
        ('Bills', _summary['count'] ?? 0),
        ('Gross Profit', _summary['gross_profit'] ?? 0),
        ('Expenses', _summary['expenses'] ?? 0),
        ('Net Profit', _summary['net_profit'] ?? 0),
      ]) {
        sheet.appendRow([
          TextCellValue(entry.$1),
          DoubleCellValue(entry.$2.toDouble()),
        ]);
      }
      sheet.appendRow([TextCellValue('')]);
      sheet.appendRow([
        TextCellValue('Product'),
        TextCellValue('Barcode'),
        TextCellValue('Quantity'),
        TextCellValue('Sales'),
      ]);
      for (final product in _products) {
        sheet.appendRow([
          TextCellValue(product['name'] as String),
          TextCellValue(product['barcode'] as String),
          IntCellValue(product['quantity'] as int),
          DoubleCellValue((product['sales'] as num).toDouble()),
        ]);
      }
      final bytes = workbook.encode();
      if (bytes == null) throw StateError('Excel workbook encoding failed.');
      final directory = await getTemporaryDirectory();
      final file = File(
        '${directory.path}\\sales-report-${DateTime.now().millisecondsSinceEpoch}.xlsx',
      );
      await file.writeAsBytes(bytes);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          subject: 'Shop POS sales report',
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not export Excel: $error')),
        );
      }
    }
  }

  Widget _metric(String title, num value, {bool currency = true}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Text(
              currency ? _money(value) : value.toString(),
              style: Theme.of(context).textTheme.titleMedium,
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
        title: const Text('Reports'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Export report',
            onSelected: (value) => value == 'pdf' ? _sharePdf() : _shareExcel(),
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'pdf', child: Text('Export PDF')),
              PopupMenuItem(value: 'excel', child: Text('Export Excel')),
            ],
            icon: const Icon(Icons.ios_share),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadReport,
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 7, label: Text('7 days')),
                      ButtonSegment(value: 30, label: Text('30 days')),
                      ButtonSegment(value: 90, label: Text('90 days')),
                    ],
                    selected: {_days},
                    onSelectionChanged: (value) {
                      setState(() => _days = value.first);
                      _loadReport();
                    },
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    children: [
                      _metric('Sales', _summary['sales'] ?? 0),
                      _metric('Bills', _summary['count'] ?? 0, currency: false),
                      _metric('Gross Profit', _summary['gross_profit'] ?? 0),
                      _metric('Expenses', _summary['expenses'] ?? 0),
                      _metric('Net Profit', _summary['net_profit'] ?? 0),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Daily Sales',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 20),
                          SizedBox(
                            height: 220,
                            child: BarChart(
                              BarChartData(
                                barGroups: [
                                  for (
                                    var index = 0;
                                    index < _daily.length;
                                    index++
                                  )
                                    BarChartGroupData(
                                      x: index,
                                      barRods: [
                                        BarChartRodData(
                                          toY: (_daily[index]['sales'] as num)
                                              .toDouble(),
                                          width: _days > 30 ? 4 : 12,
                                          borderRadius: BorderRadius.circular(
                                            3,
                                          ),
                                        ),
                                      ],
                                    ),
                                ],
                                titlesData: const FlTitlesData(
                                  topTitles: AxisTitles(
                                    sideTitles: SideTitles(showTitles: false),
                                  ),
                                  rightTitles: AxisTitles(
                                    sideTitles: SideTitles(showTitles: false),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Product Sales',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (_products.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No product sales in this period.'),
                    )
                  else
                    ..._products.map(
                      (product) => Card(
                        child: ListTile(
                          title: Text(product['name'] as String),
                          subtitle: Text(
                            '${product['barcode']} • ${product['quantity']} sold',
                          ),
                          trailing: Text(_money(product['sales'] as num)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
