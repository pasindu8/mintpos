class ExpenseRecord {
  final int? id;
  final String category;
  final double amount;
  final String note;
  final String dateIso;

  const ExpenseRecord({
    this.id,
    required this.category,
    required this.amount,
    this.note = '',
    required this.dateIso,
  });

  Map<String, Object?> toMap() => {
    'id': id,
    'category': category,
    'amount': amount,
    'note': note,
    'date_iso': dateIso,
  };

  factory ExpenseRecord.fromMap(Map<String, Object?> map) => ExpenseRecord(
    id: (map['id'] as num?)?.toInt(),
    category: map['category'] as String,
    amount: (map['amount'] as num).toDouble(),
    note: map['note'] as String? ?? '',
    dateIso: map['date_iso'] as String,
  );
}
