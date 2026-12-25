import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../models/product.dart';
import '../services/db_helper.dart';

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<Product> _products = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProducts() async {
    final list = await DBHelper.getAllProducts(query: _searchCtrl.text);
    if (!mounted) return;
    setState(() {
      _products = list;
      _loading = false;
    });
  }

  Future<String?> _scanBarcodeModal() async {
    String? scanned;
    await showModalBottomSheet(
      context: context,
      builder: (ctx) {
        return SizedBox(
          height: 280,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  'Point camera at product barcode',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              Expanded(
                child: MobileScanner(
                  onDetect: (capture) {
                    final code = capture.barcodes.firstOrNull?.rawValue?.trim();
                    if (code != null && code.isNotEmpty && scanned == null) {
                      scanned = code;
                      Navigator.pop(ctx);
                    }
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
    return scanned;
  }

  Future<void> _showProductForm({Product? existing}) async {
    final barcodeCtrl = TextEditingController(text: existing?.barcode ?? '');
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final priceCtrl = TextEditingController(
      text: existing != null ? existing.price.toStringAsFixed(2) : '',
    );
    final costCtrl = TextEditingController(
      text: existing != null ? existing.costPrice.toStringAsFixed(2) : '',
    );
    final stockCtrl = TextEditingController(
      text: existing != null ? existing.stock.toString() : '0',
    );
    final minStockCtrl = TextEditingController(
      text: existing != null ? existing.minStock.toString() : '5',
    );
    final expiryCtrl = TextEditingController(text: existing?.expiryDate ?? '');
    final formKey = GlobalKey<FormState>();

    await showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text(existing == null ? 'Add Product' : 'Edit Product'),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: barcodeCtrl,
                          enabled: existing == null,
                          decoration: const InputDecoration(
                            labelText: 'Barcode',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Required'
                              : null,
                        ),
                      ),
                      if (existing == null) ...[
                        const SizedBox(width: 8),
                        IconButton.filled(
                          onPressed: () async {
                            final code = await _scanBarcodeModal();
                            if (code != null) barcodeCtrl.text = code;
                          },
                          icon: const Icon(Icons.qr_code_scanner),
                          tooltip: 'Scan Barcode',
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Product Name (English for thermal print)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: priceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Price (Rs.)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    validator: (v) {
                      final val = double.tryParse(v ?? '');
                      if (val == null || val < 0) return 'Enter valid price';
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: costCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Cost Price (Rs.)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    validator: (v) {
                      final val = double.tryParse(v ?? '');
                      if (val == null || !val.isFinite || val < 0) {
                        return 'Enter a valid cost price';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: stockCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Initial Stock Qty',
                      border: OutlineInputBorder(),
                      isDense: true,
                      helperText: 'Use Stock In/Out to change existing stock',
                    ),
                    enabled: existing == null,
                    validator: (v) {
                      final val = int.tryParse(v ?? '');
                      if (val == null || val < 0) {
                        return 'Enter a valid quantity';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: minStockCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Low Stock Alert At',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    validator: (v) {
                      final val = int.tryParse(v ?? '');
                      if (val == null || val < 0) {
                        return 'Enter a valid threshold';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: expiryCtrl,
                    readOnly: true,
                    decoration: InputDecoration(
                      labelText: 'Expiry Date (optional)',
                      hintText: 'YYYY-MM-DD',
                      border: const OutlineInputBorder(),
                      isDense: true,
                      suffixIcon: expiryCtrl.text.isEmpty
                          ? const Icon(Icons.calendar_today)
                          : IconButton(
                              onPressed: () => expiryCtrl.clear(),
                              icon: const Icon(Icons.clear),
                              tooltip: 'Clear expiry date',
                            ),
                    ),
                    onTap: () async {
                      final initial =
                          DateTime.tryParse(expiryCtrl.text) ?? DateTime.now();
                      final date = await showDatePicker(
                        context: ctx,
                        initialDate: initial,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (date != null) {
                        expiryCtrl.text =
                            '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                final product = Product(
                  barcode: barcodeCtrl.text.trim(),
                  name: nameCtrl.text.trim(),
                  price: double.parse(priceCtrl.text.trim()),
                  costPrice: double.parse(costCtrl.text.trim()),
                  stock: int.tryParse(stockCtrl.text.trim()) ?? 0,
                  minStock: int.parse(minStockCtrl.text.trim()),
                  expiryDate: expiryCtrl.text.trim().isEmpty
                      ? null
                      : expiryCtrl.text,
                );
                try {
                  await DBHelper.upsertProduct(product);
                } catch (error) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text('Could not save product: $error')),
                    );
                  }
                  return;
                }
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                _loadProducts();
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _adjustStock(Product product) async {
    final quantityCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    var movementType = 'stock_in';
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Adjust Stock - ${product.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Current stock: ${product.stock}'),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'stock_in', label: Text('Stock In')),
                  ButtonSegment(value: 'stock_out', label: Text('Stock Out')),
                ],
                selected: {movementType},
                onSelectionChanged: (value) =>
                    setDialogState(() => movementType = value.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: quantityCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Quantity',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Reason / note',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final quantity = int.tryParse(quantityCtrl.text.trim());
                if (quantity == null || quantity <= 0) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(
                      content: Text('Enter a quantity above zero.'),
                    ),
                  );
                  return;
                }
                try {
                  await DBHelper.adjustStock(
                    barcode: product.barcode,
                    change: movementType == 'stock_in' ? quantity : -quantity,
                    type: movementType,
                    note: noteCtrl.text,
                  );
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  await _loadProducts();
                } catch (error) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text('Could not adjust stock: $error')),
                    );
                  }
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    quantityCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _showStockHistory(Product product) async {
    final movements = await DBHelper.getStockMovements(
      barcode: product.barcode,
    );
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: 360,
          child: movements.isEmpty
              ? const Center(child: Text('No stock movements recorded.'))
              : ListView(
                  children: [
                    const ListTile(
                      title: Text(
                        'Stock Movement History',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    ...movements.map((movement) {
                      final type = movement['movement_type'] as String;
                      final date = DateTime.tryParse(
                        movement['date_iso'] as String,
                      );
                      return ListTile(
                        title: Text(
                          '${type.replaceAll('_', ' ').toUpperCase()}  ${movement['quantity']}',
                        ),
                        subtitle: Text(
                          '${movement['note']}${date == null ? '' : ' • ${date.toLocal()}'}',
                        ),
                      );
                    }),
                  ],
                ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(Product p) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Product?'),
        content: Text('Remove "${p.name}" from offline database?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes == true) {
      try {
        await DBHelper.deleteProduct(p.barcode);
        _loadProducts();
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not delete product: $error')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Products (Inventory)')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showProductForm(),
        icon: const Icon(Icons.add),
        label: const Text('Add Product'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Search by name or barcode...',
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchCtrl.clear();
                          _loadProducts();
                        },
                      )
                    : null,
              ),
              onChanged: (_) => _loadProducts(),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _products.isEmpty
                ? const Center(
                    child: Text('No products yet. Tap "Add Product".'),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 80),
                    itemCount: _products.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final p = _products[idx];
                      final lowStock = p.stock <= p.minStock;
                      final expiryDate = p.expiryDate == null
                          ? null
                          : DateTime.tryParse(p.expiryDate!);
                      final expiryWarning =
                          expiryDate != null &&
                          !expiryDate.isAfter(
                            DateTime.now().add(const Duration(days: 30)),
                          );
                      return Card(
                        child: ListTile(
                          title: Text(
                            p.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            [
                              p.barcode,
                              'Stock: ${p.stock}',
                              if (lowStock) 'LOW STOCK',
                              if (expiryWarning)
                                expiryDate.isBefore(DateTime.now())
                                    ? 'EXPIRED'
                                    : 'Expires: ${p.expiryDate}',
                            ].join('  •  '),
                            style: TextStyle(
                              color: lowStock || expiryWarning
                                  ? Colors.red.shade700
                                  : Colors.grey.shade700,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Rs. ${p.price.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              PopupMenuButton<String>(
                                onSelected: (action) {
                                  switch (action) {
                                    case 'stock':
                                      _adjustStock(p);
                                    case 'history':
                                      _showStockHistory(p);
                                    case 'edit':
                                      _showProductForm(existing: p);
                                    case 'delete':
                                      _confirmDelete(p);
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'stock',
                                    child: Text('Stock In / Out'),
                                  ),
                                  PopupMenuItem(
                                    value: 'history',
                                    child: Text('Stock History'),
                                  ),
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Edit Product'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Delete Product'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
