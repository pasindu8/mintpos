class Product {
  final String barcode;
  final String name;
  final double price;
  final double costPrice;
  final int stock;
  final int minStock;
  final String? expiryDate;

  Product({
    required this.barcode,
    required this.name,
    required this.price,
    this.stock = 0,
    this.costPrice = 0,
    this.minStock = 5,
    this.expiryDate,
  });

  Map<String, dynamic> toMap() {
    return {
      'barcode': barcode,
      'name': name,
      'price': price,
      'cost_price': costPrice,
      'stock': stock,
      'min_stock': minStock,
      'expiry_date': expiryDate,
    };
  }

  factory Product.fromMap(Map<String, dynamic> map) {
    return Product(
      barcode: map['barcode'] as String,
      name: map['name'] as String,
      price: (map['price'] as num).toDouble(),
      costPrice: (map['cost_price'] as num?)?.toDouble() ?? 0,
      stock: (map['stock'] as num?)?.toInt() ?? 0,
      minStock: (map['min_stock'] as num?)?.toInt() ?? 5,
      expiryDate: map['expiry_date'] as String?,
    );
  }

  Product copyWith({
    String? barcode,
    String? name,
    double? price,
    double? costPrice,
    int? stock,
    int? minStock,
    String? expiryDate,
  }) {
    return Product(
      barcode: barcode ?? this.barcode,
      name: name ?? this.name,
      price: price ?? this.price,
      costPrice: costPrice ?? this.costPrice,
      stock: stock ?? this.stock,
      minStock: minStock ?? this.minStock,
      expiryDate: expiryDate ?? this.expiryDate,
    );
  }
}

class CartItem {
  final Product product;
  int quantity;

  CartItem({required this.product, this.quantity = 1});

  double get lineTotal => product.price * quantity;

  Map<String, dynamic> toJson() {
    return {
      'barcode': product.barcode,
      'name': product.name,
      'price': product.price,
      'costPrice': product.costPrice,
      'qty': quantity,
      'lineTotal': lineTotal,
    };
  }
}

class PaymentEntry {
  final String method;
  final double amount;

  const PaymentEntry({required this.method, required this.amount});

  Map<String, dynamic> toMap() => {'method': method, 'amount': amount};

  factory PaymentEntry.fromMap(Map<String, dynamic> map) => PaymentEntry(
    method: map['method'] as String,
    amount: (map['amount'] as num).toDouble(),
  );
}

class BillRecord {
  final int? id;
  final String dateIso;
  final double subtotal;
  final double discount;
  final double total;
  final double cashReceived;
  final double balance;
  final String itemsJson;
  final String paymentDetailsJson;
  final double grossProfit;
  final double returnedTotal;
  final int? customerId;
  final int pointsEarned;
  final int pointsRedeemed;
  final double loyaltyDiscount;

  BillRecord({
    this.id,
    required this.dateIso,
    required this.subtotal,
    required this.discount,
    required this.total,
    required this.cashReceived,
    required this.balance,
    required this.itemsJson,
    this.paymentDetailsJson = '[]',
    this.grossProfit = 0,
    this.returnedTotal = 0,
    this.customerId,
    this.pointsEarned = 0,
    this.pointsRedeemed = 0,
    this.loyaltyDiscount = 0,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'date_iso': dateIso,
      'subtotal': subtotal,
      'discount': discount,
      'total': total,
      'cash_received': cashReceived,
      'balance': balance,
      'items_json': itemsJson,
      'payment_details_json': paymentDetailsJson,
      'gross_profit': grossProfit,
      'returned_total': returnedTotal,
      'customer_id': customerId,
      'points_earned': pointsEarned,
      'points_redeemed': pointsRedeemed,
      'loyalty_discount': loyaltyDiscount,
    };
  }

  factory BillRecord.fromMap(Map<String, dynamic> map) {
    return BillRecord(
      id: map['id'] as int?,
      dateIso: map['date_iso'] as String,
      subtotal: (map['subtotal'] as num).toDouble(),
      discount: (map['discount'] as num).toDouble(),
      total: (map['total'] as num).toDouble(),
      cashReceived: (map['cash_received'] as num).toDouble(),
      balance: (map['balance'] as num).toDouble(),
      itemsJson: map['items_json'] as String,
      paymentDetailsJson: map['payment_details_json'] as String? ?? '[]',
      grossProfit: (map['gross_profit'] as num?)?.toDouble() ?? 0,
      returnedTotal: (map['returned_total'] as num?)?.toDouble() ?? 0,
      customerId: (map['customer_id'] as num?)?.toInt(),
      pointsEarned: (map['points_earned'] as num?)?.toInt() ?? 0,
      pointsRedeemed: (map['points_redeemed'] as num?)?.toInt() ?? 0,
      loyaltyDiscount: (map['loyalty_discount'] as num?)?.toDouble() ?? 0,
    );
  }
}
