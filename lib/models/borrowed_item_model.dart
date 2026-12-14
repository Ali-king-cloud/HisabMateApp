import 'package:cloud_firestore/cloud_firestore.dart';

class BorrowedItemModel {
  const BorrowedItemModel({
    this.itemId,
    required this.itemName,
    required this.personName,
    required this.direction,
    this.category,
    this.personContact,
    this.quantity = 1,
    this.conditionNotes,
    this.photoUrl,
    this.borrowedDate,
    this.expectedReturnDate,
    this.returnedDate,
    this.status = 'active',
    this.reminderEnabled = false,
    this.reminderAt,
    this.createdAt,
    this.updatedAt,
  });

  final String? itemId;
  final String itemName;
  final String personName;
  final String direction;
  final String? category;
  final String? personContact;
  final int quantity;
  final String? conditionNotes;
  final String? photoUrl;
  final DateTime? borrowedDate;
  final DateTime? expectedReturnDate;
  final DateTime? returnedDate;
  final String status;
  final bool reminderEnabled;
  final DateTime? reminderAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory BorrowedItemModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) => BorrowedItemModel.fromMap(
    snapshot.data() ?? <String, dynamic>{},
    id: snapshot.id,
  );

  factory BorrowedItemModel.fromMap(Map<String, dynamic> map, {String? id}) {
    return BorrowedItemModel(
      itemId: id ?? map['itemId'] as String?,
      itemName: map['itemName'] as String? ?? '',
      personName: map['personName'] as String? ?? '',
      direction: map['direction'] as String? ?? 'lent',
      category: map['category'] as String?,
      personContact: map['personContact'] as String?,
      quantity: (map['quantity'] as num?)?.toInt() ?? 1,
      conditionNotes: map['conditionNotes'] as String?,
      photoUrl: map['photoUrl'] as String?,
      borrowedDate: _readDate(map['borrowedDate']),
      expectedReturnDate: _readDate(map['expectedReturnDate']),
      returnedDate: _readDate(map['returnedDate']),
      status: map['status'] as String? ?? 'active',
      reminderEnabled: map['reminderEnabled'] as bool? ?? false,
      reminderAt: _readDate(map['reminderAt']),
      createdAt: _readDate(map['createdAt']),
      updatedAt: _readDate(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    if (itemId != null) 'itemId': itemId,
    'itemName': itemName,
    'personName': personName,
    'direction': direction,
    if (category != null) 'category': category,
    if (personContact != null) 'personContact': personContact,
    'quantity': quantity,
    if (conditionNotes != null) 'conditionNotes': conditionNotes,
    if (photoUrl != null) 'photoUrl': photoUrl,
    if (borrowedDate != null) 'borrowedDate': borrowedDate,
    if (expectedReturnDate != null) 'expectedReturnDate': expectedReturnDate,
    if (returnedDate != null) 'returnedDate': returnedDate,
    'status': status,
    'reminderEnabled': reminderEnabled,
    if (reminderAt != null) 'reminderAt': reminderAt,
  };
}

DateTime? _readDate(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}
