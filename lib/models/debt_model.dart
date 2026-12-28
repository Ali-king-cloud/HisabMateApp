import 'package:cloud_firestore/cloud_firestore.dart';

class DebtModel {
  const DebtModel({
    this.debtId,
    required this.direction,
    required this.personName,
    required this.title,
    required this.totalAmount,
    this.paidAmount = 0,
    this.remainingAmount,
    this.currency = 'PKR',
    this.status = 'pending',
    this.personContact,
    this.issuedDate,
    this.dueDate,
    this.reminderEnabled = false,
    this.notes,
    this.createdAt,
    this.updatedAt,
    this.settledAt,
    this.isPendingSync = false,
    this.paymentPending = false,
  });

  final String? debtId;
  final String direction;
  final String personName;
  final String title;
  final double totalAmount;
  final double paidAmount;
  final double? remainingAmount;
  final String currency;
  final String status;
  final String? personContact;
  final DateTime? issuedDate;
  final DateTime? dueDate;
  final bool reminderEnabled;
  final String? notes;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? settledAt;
  final bool isPendingSync, paymentPending;
  DebtModel withPaymentPending() => DebtModel.fromMap(
    {
      ...toMap(),
      'createdAt': createdAt,
      'updatedAt': updatedAt,
      'settledAt': settledAt,
    },
    isPendingSync: isPendingSync,
    paymentPending: true,
  );

  factory DebtModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) => DebtModel.fromMap(
    snapshot.data() ?? <String, dynamic>{},
    id: snapshot.id,
  );

  factory DebtModel.fromMap(
    Map<String, dynamic> map, {
    String? id,
    bool isPendingSync = false,
    bool paymentPending = false,
  }) {
    double? amount(String key) => map['${key}Minor'] is int
        ? (map['${key}Minor'] as int) / 100
        : (map[key] as num?)?.toDouble();
    final total = amount('totalAmount') ?? 0;
    final paid = amount('paidAmount') ?? 0;
    return DebtModel(
      debtId: id ?? map['debtId'] as String?,
      direction: map['direction'] as String? ?? 'lent',
      personName: map['personName'] as String? ?? '',
      title: map['title'] as String? ?? '',
      totalAmount: total,
      paidAmount: paid,
      remainingAmount: amount('remainingAmount') ?? total - paid,
      currency: map['currency'] as String? ?? 'PKR',
      status: map['status'] as String? ?? (paid > 0 ? 'partial' : 'pending'),
      personContact: map['personContact'] as String?,
      issuedDate: _readDate(map['issuedDate']),
      dueDate: _readDate(map['dueDate']),
      reminderEnabled: map['reminderEnabled'] as bool? ?? false,
      notes: map['notes'] as String?,
      createdAt: _readDate(map['createdAt']),
      updatedAt: _readDate(map['updatedAt']),
      settledAt: _readDate(map['settledAt']),
      isPendingSync: isPendingSync,
      paymentPending: paymentPending,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    if (debtId != null) 'debtId': debtId,
    'direction': direction,
    'personName': personName,
    'title': title,
    'totalAmount': totalAmount,
    'paidAmount': paidAmount,
    if (remainingAmount != null) 'remainingAmount': remainingAmount,
    'currency': currency,
    'status': status,
    if (personContact != null) 'personContact': personContact,
    if (issuedDate != null) 'issuedDate': issuedDate,
    if (dueDate != null) 'dueDate': dueDate,
    'reminderEnabled': reminderEnabled,
    if (notes != null) 'notes': notes,
  };
}

DateTime? _readDate(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}
