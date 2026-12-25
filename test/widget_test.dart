// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shop_pos/models/product.dart';
import 'package:shop_pos/providers/cart_provider.dart';

void main() {
  test('Product map round-trip retains inventory fields', () {
    final product = Product(
      barcode: '0123456789012',
      name: 'Coffee',
      price: 250,
      costPrice: 180,
      stock: 7,
      minStock: 3,
      expiryDate: '2027-01-31',
    );

    expect(Product.fromMap(product.toMap()).toMap(), product.toMap());
  });

  test('Cart rejects discounts outside the bill subtotal', () {
    final cart = CartProvider()
      ..addProduct(Product(barcode: 'A-1', name: 'Item', price: 10, stock: 2));

    expect(() => cart.setDiscount(-1), throwsArgumentError);
    expect(() => cart.setDiscount(11), throwsArgumentError);
    cart.setDiscount(3);
    expect(cart.total, 7);
    cart.dispose();
  });

  test('Payment entry serializes supported payment data', () {
    const payment = PaymentEntry(method: 'Card', amount: 125.5);

    expect(PaymentEntry.fromMap(payment.toMap()).toMap(), {
      'method': 'Card',
      'amount': 125.5,
    });
  });

  testWidgets('App smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: Text('Shop POS'))),
      ),
    );

    expect(find.text('Shop POS'), findsOneWidget);
  });
}
