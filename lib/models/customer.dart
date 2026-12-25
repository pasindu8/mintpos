class Customer {
  final int? id;
  final String name;
  final String phone;
  final int points;

  const Customer({
    this.id,
    required this.name,
    this.phone = '',
    this.points = 0,
  });

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name.trim(),
    'phone': phone.trim(),
    'points': points,
  };

  factory Customer.fromMap(Map<String, Object?> map) => Customer(
    id: (map['id'] as num?)?.toInt(),
    name: map['name'] as String,
    phone: map['phone'] as String? ?? '',
    points: (map['points'] as num?)?.toInt() ?? 0,
  );
}
