import 'package:flutter/material.dart';

import '../models/supplier.dart';
import '../services/db_helper.dart';

class SuppliersScreen extends StatefulWidget {
  const SuppliersScreen({super.key});

  @override
  State<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends State<SuppliersScreen> {
  List<Supplier> _suppliers = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadSuppliers();
  }

  Future<void> _loadSuppliers() async {
    final suppliers = await DBHelper.getSuppliers();
    if (!mounted) return;
    setState(() {
      _suppliers = suppliers;
      _loading = false;
    });
  }

  Future<void> _editSupplier([Supplier? supplier]) async {
    final name = TextEditingController(text: supplier?.name ?? '');
    final phone = TextEditingController(text: supplier?.phone ?? '');
    final address = TextEditingController(text: supplier?.address ?? '');
    final formKey = GlobalKey<FormState>();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(supplier == null ? 'Add Supplier' : 'Edit Supplier'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Supplier name'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Name is required'
                      : null,
                ),
                TextFormField(
                  controller: phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Phone'),
                ),
                TextFormField(
                  controller: address,
                  decoration: const InputDecoration(labelText: 'Address'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              if (!formKey.currentState!.validate()) return;
              try {
                await DBHelper.saveSupplier(
                  Supplier(
                    id: supplier?.id,
                    name: name.text.trim(),
                    phone: phone.text.trim(),
                    address: address.text.trim(),
                  ),
                );
                if (!dialogContext.mounted) return;
                Navigator.pop(dialogContext);
                await _loadSuppliers();
              } catch (error) {
                if (dialogContext.mounted) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(content: Text('Could not save supplier: $error')),
                  );
                }
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    name.dispose();
    phone.dispose();
    address.dispose();
  }

  Future<void> _receivePurchase(Supplier supplier) async {
    final products = await DBHelper.getAllProducts();
    if (!mounted) return;
    if (products.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add a product before receiving stock.')),
      );
      return;
    }
    final quantity = TextEditingController();
    final cost = TextEditingController(
      text: products.first.costPrice.toStringAsFixed(2),
    );
    final note = TextEditingController();
    var selectedBarcode = products.first.barcode;
    final messenger = ScaffoldMessenger.of(context);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Receive Stock - ${supplier.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedBarcode,
                  decoration: const InputDecoration(labelText: 'Product'),
                  items: products
                      .map(
                        (product) => DropdownMenuItem(
                          value: product.barcode,
                          child: Text(product.name),
                        ),
                      )
                      .toList(),
                  onChanged: (barcode) {
                    if (barcode == null) return;
                    final product = products.firstWhere(
                      (item) => item.barcode == barcode,
                    );
                    setDialogState(() {
                      selectedBarcode = barcode;
                      cost.text = product.costPrice.toStringAsFixed(2);
                    });
                  },
                ),
                TextField(
                  controller: quantity,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Quantity'),
                ),
                TextField(
                  controller: cost,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Purchase cost per unit (Rs.)',
                  ),
                ),
                TextField(
                  controller: note,
                  decoration: const InputDecoration(labelText: 'Note'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final qty = int.tryParse(quantity.text.trim());
                final unitCost = double.tryParse(cost.text.trim());
                if (qty == null ||
                    qty <= 0 ||
                    unitCost == null ||
                    !unitCost.isFinite ||
                    unitCost < 0) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    const SnackBar(
                      content: Text('Enter a valid quantity and cost.'),
                    ),
                  );
                  return;
                }
                try {
                  await DBHelper.recordSupplierPurchase(
                    supplierId: supplier.id!,
                    barcode: selectedBarcode,
                    quantity: qty,
                    unitCost: unitCost,
                    note: note.text,
                  );
                  if (!dialogContext.mounted) return;
                  Navigator.pop(dialogContext);
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('Stock received and cost price updated.'),
                    ),
                  );
                } catch (error) {
                  if (dialogContext.mounted) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      SnackBar(
                        content: Text('Could not receive stock: $error'),
                      ),
                    );
                  }
                }
              },
              child: const Text('Receive'),
            ),
          ],
        ),
      ),
    );
    quantity.dispose();
    cost.dispose();
    note.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Suppliers')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _editSupplier,
        icon: const Icon(Icons.add_business),
        label: const Text('Add Supplier'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _suppliers.isEmpty
          ? const Center(child: Text('No suppliers yet.'))
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
              itemCount: _suppliers.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final supplier = _suppliers[index];
                return Card(
                  child: ListTile(
                    leading: const CircleAvatar(
                      child: Icon(Icons.local_shipping_outlined),
                    ),
                    title: Text(supplier.name),
                    subtitle: Text(
                      [
                        if (supplier.phone.isNotEmpty) supplier.phone,
                        if (supplier.address.isNotEmpty) supplier.address,
                      ].join(' • '),
                    ),
                    trailing: PopupMenuButton<String>(
                      onSelected: (action) {
                        if (action == 'purchase') _receivePurchase(supplier);
                        if (action == 'edit') _editSupplier(supplier);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'purchase',
                          child: Text('Receive Stock'),
                        ),
                        PopupMenuItem(value: 'edit', child: Text('Edit')),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
