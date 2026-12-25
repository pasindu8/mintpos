import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
// ignore: depend_on_referenced_packages
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../models/product.dart';
import '../models/customer.dart';
import '../providers/cart_provider.dart';
import '../providers/settings_provider.dart';
import '../services/db_helper.dart';
import '../services/printer_service.dart';

class _PaymentInput {
  String method;
  final TextEditingController amount;

  _PaymentInput({required this.method, required String initialAmount})
    : amount = TextEditingController(text: initialAmount);

  void dispose() => amount.dispose();
}

class BillingScreen extends StatefulWidget {
  final bool isActive;

  const BillingScreen({super.key, this.isActive = true});

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  final MobileScannerController _scannerController = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
  );

  bool _scannerOpen = true;
  bool _torchOn = false;
  DateTime _lastScanTime = DateTime.fromMillisecondsSinceEpoch(0);
  String? _lastScannedCode;

  @override
  void dispose() {
    _scannerController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant BillingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive) {
      if (!widget.isActive) {
        _scannerController.stop();
      } else if (_scannerOpen) {
        _scannerController.start();
      }
    }
  }

  Future<void> _onBarcodeDetect(BarcodeCapture capture) async {
    final code = capture.barcodes.firstOrNull?.rawValue?.trim();
    if (code == null || code.isEmpty) return;

    final now = DateTime.now();
    // 1.5s cooldown to avoid reading the same barcode repeatedly
    if (code == _lastScannedCode &&
        now.difference(_lastScanTime).inMilliseconds < 1500) {
      return;
    }
    _lastScannedCode = code;
    _lastScanTime = now;

    final product = await DBHelper.getProductByBarcode(code);
    if (!mounted) return;

    if (product != null) {
      HapticFeedback.mediumImpact();
      context.read<CartProvider>().addProduct(product);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Added: ${product.name} (Rs. ${product.price.toStringAsFixed(2)})',
          ),
          duration: const Duration(milliseconds: 900),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      HapticFeedback.vibrate();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Barcode not found: $code'),
          backgroundColor: Colors.orange.shade800,
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _openManualSearchSheet() async {
    final searchCtrl = TextEditingController();
    List<Product> results = await DBHelper.getAllProducts();
    if (!mounted) return;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 16,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
              ),
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.65,
                child: Column(
                  children: [
                    TextField(
                      controller: searchCtrl,
                      autofocus: true,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search product name or barcode...',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (q) async {
                        final list = await DBHelper.getAllProducts(query: q);
                        setModalState(() => results = list);
                      },
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: results.isEmpty
                          ? const Center(child: Text('No products found'))
                          : ListView.separated(
                              itemCount: results.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, idx) {
                                final p = results[idx];
                                return ListTile(
                                  title: Text(
                                    p.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${p.barcode}  |  Stock: ${p.stock}',
                                  ),
                                  trailing: Text(
                                    'Rs. ${p.price.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  onTap: () {
                                    context.read<CartProvider>().addProduct(p);
                                    Navigator.pop(ctx);
                                  },
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showCheckoutDialog() async {
    final cart = context.read<CartProvider>();
    if (cart.items.isEmpty) return;

    final settings = context.read<SettingsProvider>();
    final customers = settings.loyaltyEnabled
        ? await DBHelper.getCustomers()
        : <Customer>[];
    if (!mounted) return;
    Customer? selectedCustomer;
    final discountCtrl = TextEditingController(
      text: cart.discount > 0 ? cart.discount.toStringAsFixed(2) : '',
    );
    final pointsCtrl = TextEditingController(text: '0');
    final cashReceivedCtrl = TextEditingController(
      text: cart.total.toStringAsFixed(2),
    );
    final messenger = ScaffoldMessenger.of(context);
    final paymentInputs = <_PaymentInput>[
      _PaymentInput(
        method: 'Cash',
        initialAmount: cart.total.toStringAsFixed(2),
      ),
    ];
    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final subtotal = cart.subtotal;
            final enteredDiscount =
                double.tryParse(discountCtrl.text.trim()) ?? 0.0;
            final pointsRedeemed = int.tryParse(pointsCtrl.text.trim()) ?? 0;
            final loyaltyDiscount = selectedCustomer == null
                ? 0.0
                : pointsRedeemed * settings.loyaltyPointValue;
            final discountVal = enteredDiscount + loyaltyDiscount;
            final finalTotal = (subtotal - discountVal).clamp(
              0.0,
              double.infinity,
            );
            final paymentSum = paymentInputs.fold<double>(
              0,
              (sum, payment) =>
                  sum + (double.tryParse(payment.amount.text.trim()) ?? 0),
            );
            final cashAllocated = paymentInputs
                .where((payment) => payment.method == 'Cash')
                .fold<double>(
                  0,
                  (sum, payment) =>
                      sum + (double.tryParse(payment.amount.text.trim()) ?? 0),
                );
            final cashReceived =
                double.tryParse(cashReceivedCtrl.text.trim()) ?? 0;
            final balance = cashAllocated > 0 && cashReceived >= cashAllocated
                ? cashReceived - cashAllocated
                : 0.0;

            Future<void> completeSale({required bool printReceipt}) async {
              if (!discountVal.isFinite ||
                  enteredDiscount < 0 ||
                  pointsRedeemed < 0 ||
                  (selectedCustomer != null &&
                      pointsRedeemed > selectedCustomer!.points) ||
                  discountVal > subtotal) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(
                    content: Text('Enter a valid discount and points amount.'),
                  ),
                );
                return;
              }
              final payments = <PaymentEntry>[];
              for (final input in paymentInputs) {
                final amount = double.tryParse(input.amount.text.trim());
                if (amount == null || !amount.isFinite || amount <= 0) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(
                      content: Text('Every payment amount must be above zero.'),
                    ),
                  );
                  return;
                }
                payments.add(
                  PaymentEntry(method: input.method, amount: amount),
                );
              }
              if ((paymentSum - finalTotal).abs() > 0.01) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(
                    content: Text('Payment amounts must equal the bill total.'),
                  ),
                );
                return;
              }
              if (cashAllocated > 0 &&
                  (!cashReceived.isFinite || cashReceived < cashAllocated)) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Cash received cannot be less than cash payment.',
                    ),
                  ),
                );
                return;
              }
              final itemsCopy = cart.items.map((e) => e.toJson()).toList();
              try {
                cart.setDiscount(discountVal);
                final pointsEarned =
                    settings.loyaltyEnabled && selectedCustomer != null
                    ? (finalTotal / settings.loyaltyEarnEvery).floor()
                    : 0;
                final billId = await cart.checkout(
                  payments: payments,
                  cashReceived: cashAllocated == 0 ? 0 : cashReceived,
                  customerId: selectedCustomer?.id,
                  pointsEarned: pointsEarned,
                  pointsRedeemed: pointsRedeemed,
                  loyaltyDiscount: loyaltyDiscount,
                );

                if (!ctx.mounted) return;
                Navigator.pop(ctx);

                if (printReceipt) {
                  final ok = await PrinterService.printBill(
                    shopName: settings.shopName,
                    shopAddress: settings.shopAddress,
                    shopPhone: settings.shopPhone,
                    footerNote: settings.footerNote,
                    paperMm: settings.paperMm,
                    billId: billId,
                    date: DateTime.now(),
                    items: itemsCopy,
                    subtotal: subtotal,
                    discount: discountVal,
                    total: finalTotal,
                    cashReceived: cashAllocated == 0 ? 0 : cashReceived,
                    balance: balance,
                    paymentDetails: payments,
                  );

                  if (!mounted) return;
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        ok
                            ? 'Bill #$billId saved & printed!'
                            : 'Bill #$billId saved. Printer not connected!',
                      ),
                      backgroundColor: ok
                          ? Colors.green.shade700
                          : Colors.orange.shade800,
                    ),
                  );
                } else {
                  messenger.showSnackBar(
                    SnackBar(content: Text('Bill #$billId saved offline!')),
                  );
                }
              } catch (error) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(content: Text('Could not complete bill: $error')),
                  );
                }
              }
            }

            return AlertDialog(
              title: const Text('Checkout'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (settings.loyaltyEnabled) ...[
                      DropdownButtonFormField<Customer?>(
                        initialValue: selectedCustomer,
                        decoration: const InputDecoration(
                          labelText: 'Customer (optional)',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem<Customer?>(
                            value: null,
                            child: Text('No customer'),
                          ),
                          ...customers.map(
                            (customer) => DropdownMenuItem<Customer?>(
                              value: customer,
                              child: Text(
                                '${customer.name} (${customer.points} points)',
                              ),
                            ),
                          ),
                        ],
                        onChanged: (customer) {
                          setDialogState(() {
                            selectedCustomer = customer;
                            pointsCtrl.text = '0';
                            if (paymentInputs.length == 1) {
                              final total =
                                  (subtotal -
                                          (double.tryParse(discountCtrl.text) ??
                                              0))
                                      .clamp(0.0, double.infinity);
                              paymentInputs.first.amount.text = total
                                  .toStringAsFixed(2);
                              if (paymentInputs.first.method == 'Cash') {
                                cashReceivedCtrl.text = total.toStringAsFixed(
                                  2,
                                );
                              }
                            }
                          });
                        },
                      ),
                      if (selectedCustomer != null) ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: pointsCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText:
                                'Redeem points (available: ${selectedCustomer!.points})',
                            helperText:
                                'Rs. ${settings.loyaltyPointValue.toStringAsFixed(2)} per point',
                            border: const OutlineInputBorder(),
                          ),
                          onChanged: (_) {
                            if (paymentInputs.length == 1) {
                              final value =
                                  int.tryParse(pointsCtrl.text.trim()) ?? 0;
                              final total =
                                  (subtotal -
                                          enteredDiscount -
                                          value * settings.loyaltyPointValue)
                                      .clamp(0.0, double.infinity);
                              paymentInputs.first.amount.text = total
                                  .toStringAsFixed(2);
                              if (paymentInputs.first.method == 'Cash') {
                                cashReceivedCtrl.text = total.toStringAsFixed(
                                  2,
                                );
                              }
                            }
                            setDialogState(() {});
                          },
                        ),
                      ],
                    ],
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Subtotal:'),
                        Text('Rs. ${subtotal.toStringAsFixed(2)}'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: discountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Discount (Rs.)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (_) {
                        if (paymentInputs.length == 1) {
                          final updatedDiscount =
                              double.tryParse(discountCtrl.text.trim()) ?? 0;
                          final redeemed = int.tryParse(pointsCtrl.text) ?? 0;
                          final updatedTotal =
                              (subtotal -
                                      updatedDiscount -
                                      redeemed * settings.loyaltyPointValue)
                                  .clamp(0.0, double.infinity);
                          paymentInputs.first.amount.text = updatedTotal
                              .toStringAsFixed(2);
                          if (paymentInputs.first.method == 'Cash') {
                            cashReceivedCtrl.text = updatedTotal
                                .toStringAsFixed(2);
                          }
                        }
                        setDialogState(() {});
                      },
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'TOTAL:',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            'Rs. ${finalTotal.toStringAsFixed(2)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Payment methods',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...paymentInputs.asMap().entries.map((entry) {
                      final index = entry.key;
                      final input = entry.value;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: DropdownButtonFormField<String>(
                                initialValue: input.method,
                                decoration: const InputDecoration(
                                  labelText: 'Method',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'Cash',
                                    child: Text('Cash'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'Card',
                                    child: Text('Card'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'Bank Transfer',
                                    child: Text('Bank Transfer'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'QR Payment',
                                    child: Text('QR Payment'),
                                  ),
                                ],
                                onChanged: (value) {
                                  if (value == null) return;
                                  setDialogState(() => input.method = value);
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: input.amount,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: const InputDecoration(
                                  labelText: 'Amount',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                onChanged: (_) => setDialogState(() {}),
                              ),
                            ),
                            if (paymentInputs.length > 1)
                              IconButton(
                                onPressed: () {
                                  setDialogState(() {
                                    paymentInputs.removeAt(index).dispose();
                                  });
                                },
                                icon: const Icon(Icons.remove_circle_outline),
                              ),
                          ],
                        ),
                      );
                    }),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () {
                          final remaining = (finalTotal - paymentSum).clamp(
                            0.0,
                            double.infinity,
                          );
                          setDialogState(() {
                            paymentInputs.add(
                              _PaymentInput(
                                method: 'Card',
                                initialAmount: remaining.toStringAsFixed(2),
                              ),
                            );
                          });
                        },
                        icon: const Icon(Icons.add),
                        label: const Text('Split payment'),
                      ),
                    ),
                    if (cashAllocated > 0) ...[
                      TextField(
                        controller: cashReceivedCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Cash Received (Rs.)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (_) => setDialogState(() {}),
                      ),
                      const SizedBox(height: 8),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Balance:',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          'Rs. ${balance.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.green.shade700,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                OutlinedButton(
                  onPressed: () => completeSale(printReceipt: false),
                  child: const Text('Save Only'),
                ),
                FilledButton.icon(
                  onPressed: () => completeSale(printReceipt: true),
                  icon: const Icon(Icons.print),
                  label: const Text('Save & Print'),
                ),
              ],
            );
          },
        );
      },
    );
    discountCtrl.dispose();
    cashReceivedCtrl.dispose();
    for (final input in paymentInputs) {
      input.dispose();
    }
  }

  Future<void> _holdCurrentBill() async {
    final cart = context.read<CartProvider>();
    try {
      await cart.holdBill();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Bill placed on hold.')));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not hold bill: $error')));
      }
    }
  }

  Future<void> _showHeldBills() async {
    final cart = context.read<CartProvider>();
    final heldBills = await DBHelper.getHeldBills();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: 360,
          child: heldBills.isEmpty
              ? const Center(child: Text('No bills on hold.'))
              : ListView(
                  children: [
                    const ListTile(
                      title: Text(
                        'Held Bills',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    ...heldBills.map((bill) {
                      final date = DateTime.tryParse(
                        bill['date_iso'] as String,
                      );
                      return ListTile(
                        title: Text(bill['name'] as String),
                        subtitle: Text(
                          date == null ? '' : date.toLocal().toString(),
                        ),
                        trailing: const Icon(Icons.play_arrow),
                        onTap: () async {
                          try {
                            await cart.resumeBill(bill);
                            if (sheetContext.mounted) {
                              Navigator.pop(sheetContext);
                            }
                          } catch (error) {
                            if (sheetContext.mounted) {
                              ScaffoldMessenger.of(sheetContext).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Could not resume bill: $error',
                                  ),
                                ),
                              );
                            }
                          }
                        },
                      );
                    }),
                  ],
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartProvider>();
    final settings = context.watch<SettingsProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('New Bill'),
        actions: [
          if (cart.items.isNotEmpty)
            IconButton(
              tooltip: 'Hold Bill',
              icon: const Icon(Icons.pause_circle_outline),
              onPressed: _holdCurrentBill,
            ),
          IconButton(
            tooltip: 'Resume Held Bill',
            icon: const Icon(Icons.play_circle_outline),
            onPressed: _showHeldBills,
          ),
          IconButton(
            tooltip: _torchOn ? 'Flash Off' : 'Flash On',
            icon: Icon(_torchOn ? Icons.flash_on : Icons.flash_off),
            onPressed: () {
              _scannerController.toggleTorch();
              setState(() => _torchOn = !_torchOn);
            },
          ),
          IconButton(
            tooltip: _scannerOpen ? 'Hide Camera' : 'Show Camera',
            icon: Icon(_scannerOpen ? Icons.videocam : Icons.videocam_off),
            onPressed: () => setState(() => _scannerOpen = !_scannerOpen),
          ),
          IconButton(
            tooltip: 'Search Product',
            icon: const Icon(Icons.search),
            onPressed: _openManualSearchSheet,
          ),
          if (cart.items.isNotEmpty)
            IconButton(
              tooltip: 'Clear Cart',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () => cart.clearCart(),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_scannerOpen && widget.isActive)
            SizedBox(
              height: settings.compactBillingLayout ? 130 : 190,
              width: double.infinity,
              child: Stack(
                children: [
                  MobileScanner(
                    controller: _scannerController,
                    onDetect: _onBarcodeDetect,
                  ),
                  Center(
                    child: Container(
                      width: 240,
                      height: 100,
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.greenAccent, width: 2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Chip(
                      backgroundColor: Colors.black54,
                      side: BorderSide.none,
                      avatar: Icon(
                        Icons.print,
                        size: 16,
                        color: settings.isPrinterConnected
                            ? Colors.greenAccent
                            : Colors.orangeAccent,
                      ),
                      label: Text(
                        settings.isPrinterConnected
                            ? 'Printer Ready'
                            : 'No Printer',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: cart.items.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.shopping_cart_outlined,
                          size: 56,
                          color: Colors.grey.shade400,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Scan a barcode or tap Search to add items',
                          style: TextStyle(color: Colors.grey.shade600),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: EdgeInsets.all(
                      settings.compactBillingLayout ? 8 : 12,
                    ),
                    itemCount: cart.items.length,
                    separatorBuilder: (_, _) =>
                        SizedBox(height: settings.compactBillingLayout ? 4 : 8),
                    itemBuilder: (_, idx) {
                      final item = cart.items[idx];
                      return Card(
                        child: ListTile(
                          dense: settings.compactBillingLayout,
                          title: Text(
                            item.product.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            'Rs. ${item.product.price.toStringAsFixed(2)}  x  ${item.quantity} = Rs. ${item.lineTotal.toStringAsFixed(2)}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline),
                                onPressed: () =>
                                    cart.decrement(item.product.barcode),
                              ),
                              Text(
                                '${item.quantity}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.add_circle_outline),
                                onPressed: () =>
                                    cart.increment(item.product.barcode),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 8,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${cart.totalItemCount} item(s)',
                        style: TextStyle(
                          color: Colors.grey.shade600,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        'Rs. ${cart.total.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: cart.items.isEmpty ? null : _showCheckoutDialog,
                  icon: const Icon(Icons.print),
                  label: const Text('Bill & Print'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
