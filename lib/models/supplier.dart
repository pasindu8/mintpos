class Supplier {
  final int? id;
  final String name;
  final String phone;
  final String address;

  const Supplier({
    this.id,
    required this.name,
    this.phone = '',
    this.address = '',
  });

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name.trim(),
    'phone': phone.trim(),
    'address': address.trim(),
  };

  factory Supplier.fromMap(Map<String, Object?> map) => Supplier(
    id: (map['id'] as num?)?.toInt(),
    name: map['name'] as String,
    phone: map['phone'] as String? ?? '',
    address: map['address'] as String? ?? '',
  );
}
