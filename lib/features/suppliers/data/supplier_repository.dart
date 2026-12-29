import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../business/data/business_repository.dart';
import '../domain/supplier.dart';

class SupplierRepository {
  SupplierRepository(this._db);
  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _col(String bid) => _db.collection(FirestorePaths.suppliers);

  Stream<List<Supplier>> watchAll(String bid) =>
      _col(bid).orderBy('name').snapshots().map(
            (s) => [for (final d in s.docs) Supplier.fromDoc(d)],
      );

  /// [openingBalancePaise] is what we already owe the supplier on day one.
  Future<void> create(
      String bid,
      Supplier s, {
        required String uid,
        int openingBalancePaise = 0,
      }) =>
      _col(bid).doc().set({
        ...s.toEditableMap(),
        'balancePaise': openingBalancePaise,
        'createdBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
      });

  Future<void> update(String bid, Supplier s) =>
      _col(bid).doc(s.id).update(s.toEditableMap());
}

final supplierRepositoryProvider = Provider<SupplierRepository>(
      (ref) => SupplierRepository(FirebaseFirestore.instance),
);

final suppliersProvider = StreamProvider<List<Supplier>>((ref) {
  final bid = ref.watch(businessIdProvider);
  if (bid == null) return Stream.value(const []);
  return ref.watch(supplierRepositoryProvider).watchAll(bid);
});
