import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:get/get.dart';

import '../database/firestore_database.dart';
import '../database/local_database.dart';
import '../models/debt_model.dart';

class DebtController extends GetxController {
  DebtController({FirestoreDatabase? database})
    : _database = database ?? FirestoreDatabase();

  final FirestoreDatabase _database;

  Future<void> queueRepayment(
    DebtModel debt,
    int minor,
    DateTime date, {
    WriteIdentity? identity,
    String paymentMethod = 'unspecified',
    String? note,
  }) => _database.queueRepayment(
    debt,
    minor,
    date,
    identity: identity,
    paymentMethod: paymentMethod,
    note: note,
  );
  Future<String> addDebt(
    DebtModel debt, {
    bool background = false,
    WriteIdentity? identity,
  }) {
    return _database.addDebt(debt, background: background, identity: identity);
  }

  Future<bool> isPendingSync(String debtId) {
    return _database.isPendingWrite('debt_$debtId');
  }

  Future<void> recordRepayment({
    required String debtId,
    required num amount,
    required String paymentMethod,
    String? note,
    Timestamp? paidAt,
  }) {
    return _database.recordRepayment(
      debtId: debtId,
      amount: amount,
      paymentMethod: paymentMethod,
      note: note,
      paidAt: paidAt,
    );
  }

  Future<void> deleteDebt(String debtId) {
    return _database.deleteDebt(debtId);
  }

  Stream<List<DebtModel>> watchDebts({String? direction}) {
    return _database.watchDebts(direction: direction);
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchRepayments(String debtId) {
    return _database.watchRepayments(debtId);
  }
}
