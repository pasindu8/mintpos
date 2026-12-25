import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/product.dart';
import '../services/db_helper.dart';

class CartProvider extends ChangeNotifier {
  final List<CartItem> _items = [];
  double _discount = 0.0;

  List<CartItem> get items => List.unmodifiable(_items);
  double get discount => _discount;

  int get totalItemCount => _items.fold(0, (sum, item) => sum + item.quantity);

  double get subtotal => _items.fold(0.0, (sum, item) => sum + item.lineTotal);

  double get total {
    final val = subtotal - _discount;
    return val < 0 ? 0.0 : val;
  }

  void addProduct(Product product) {
    final index = _items.indexWhere(
      (i) => i.product.barcode == product.barcode,
    );
    if (index >= 0) {
      _items[index].quantity += 1;
    } else {
      _items.add(CartItem(product: product, quantity: 1));
    }
    notifyListeners();
  }

  void increment(String barcode) {
    final index = _items.indexWhere((i) => i.product.barcode == barcode);
    if (index >= 0) {
      _items[index].quantity += 1;
      notifyListeners();
    }
  }

  void decrement(String barcode) {
    final index = _items.indexWhere((i) => i.product.barcode == barcode);
    if (index >= 0) {
      if (_items[index].quantity > 1) {
        _items[index].quantity -= 1;
      } else {
        _items.removeAt(index);
      }
      notifyListeners();
    }
  }

  void removeItem(String barcode) {
    _items.removeWhere((i) => i.product.barcode == barcode);
    notifyListeners();
  }

  void setDiscount(double value) {
    if (!value.isFinite || value < 0 || value > subtotal) {
      throw ArgumentError('Discount must be between zero and the subtotal.');
    }
    _discount = value;
    notifyListeners();
  }

  void clearCart() {
    _items.clear();
    _discount = 0.0;
    notifyListeners();
  }

  Future<int> checkout({
    required List<PaymentEntry> payments,
    required double cashReceived,
    int? customerId,
    int pointsEarned = 0,
    int pointsRedeemed = 0,
    double loyaltyDiscount = 0,
  }) async {
    final billTotal = total;
    final cashAllocated = payments
        .where((payment) => payment.method == 'Cash')
        .fold<double>(0, (sum, payment) => sum + payment.amount);
    final balance = cashReceived >= cashAllocated
        ? cashReceived - cashAllocated
        : 0.0;
    final billId = await DBHelper.saveBillAndUpdateStock(
      items: _items,
      subtotal: subtotal,
      discount: _discount,
      total: billTotal,
      cashReceived: cashReceived,
      balance: balance,
      payments: payments,
      customerId: customerId,
      pointsEarned: pointsEarned,
      pointsRedeemed: pointsRedeemed,
      loyaltyDiscount: loyaltyDiscount,
    );
    clearCart();
    return billId;
  }

  Future<int> holdBill({String name = 'Held bill'}) async {
    final id = await DBHelper.saveHeldBill(
      name: name,
      items: _items,
      discount: _discount,
    );
    clearCart();
    return id;
  }

  Future<void> resumeBill(Map<String, Object?> heldBill) async {
    if (_items.isNotEmpty) {
      throw StateError(
        'Hold or clear the current bill before resuming another.',
      );
    }
    final decoded = jsonDecode(heldBill['items_json'] as String) as List;
    _items
      ..clear()
      ..addAll(
        decoded.map((raw) {
          final item = Map<String, dynamic>.from(raw as Map);
          return CartItem(
            product: Product(
              barcode: item['barcode'] as String,
              name: item['name'] as String,
              price: (item['price'] as num).toDouble(),
              costPrice: (item['costPrice'] as num?)?.toDouble() ?? 0,
            ),
            quantity: (item['qty'] as num).toInt(),
          );
        }),
      );
    _discount = (heldBill['discount'] as num).toDouble();
    await DBHelper.deleteHeldBill((heldBill['id'] as num).toInt());
    notifyListeners();
  }
}
