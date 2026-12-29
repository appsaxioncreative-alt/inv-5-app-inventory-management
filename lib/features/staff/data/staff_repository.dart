import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../business/data/business_repository.dart';
import '../domain/staff.dart';

class StaffRepository {
  StaffRepository(this._db);
  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _col(String bid) => _db.collection(FirestorePaths.staff);

  Stream<List<Staff>> watchAll(String bid) => _col(bid)
      .orderBy('name')
      .snapshots()
      .map((s) => [for (final d in s.docs) Staff.fromMap(d.id, d.data())]);

  Future<void> create(String bid, Staff s, String uid) => _col(bid).add({
    ...s.toMap(),
    'createdBy': uid,
    'createdAt': FieldValue.serverTimestamp(),
  });

  Future<void> update(String bid, Staff s) => _col(bid).doc(s.id).update({
    ...s.toMap(),
    'updatedAt': FieldValue.serverTimestamp(),
  });
}

final staffRepositoryProvider = Provider<StaffRepository>(
      (ref) => StaffRepository(FirebaseFirestore.instance),
);

final staffProvider = StreamProvider<List<Staff>>((ref) {
  final bid = ref.watch(businessIdProvider);
  if (bid == null) return Stream.value(const []);
  return ref.watch(staffRepositoryProvider).watchAll(bid);
});