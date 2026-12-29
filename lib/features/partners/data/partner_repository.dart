import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../business/data/business_repository.dart';

class Partner {
  const Partner({required this.id, required this.name, this.capitalPaise = 0});
  final String id;
  final String name;
  final int capitalPaise;
}

class PartnerRepository {
  PartnerRepository(this._db);
  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _col(String bid) => _db.collection(FirestorePaths.partners);

  Stream<List<Partner>> watchAll(String bid) =>
      _col(bid).orderBy('name').snapshots().map((s) => [
        for (final d in s.docs)
          Partner(
            id: d.id,
            name: d.data()['name'] as String? ?? '',
            capitalPaise: (d.data()['capitalPaise'] as num?)?.toInt() ?? 0,
          ),
      ]);

  Future<String> add(String bid, String name, String uid) async {
    final ref = _col(bid).doc();
    await ref.set({
      'name': name,
      'capitalPaise': 0,
      'createdBy': uid,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }
}

final partnerRepositoryProvider = Provider<PartnerRepository>(
      (ref) => PartnerRepository(FirebaseFirestore.instance),
);

final partnersProvider = StreamProvider<List<Partner>>((ref) {
  final bid = ref.watch(businessIdProvider);
  if (bid == null) return Stream.value(const []);
  return ref.watch(partnerRepositoryProvider).watchAll(bid);
});