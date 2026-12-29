import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../business/data/business_repository.dart';
import '../domain/item.dart';

class ItemRepository {
  ItemRepository(this._db);
  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _col(String bid) => _db.collection(FirestorePaths.items);

  Stream<List<Item>> watchAll(String bid) =>
      _col(bid).orderBy('name').snapshots().map(
            (s) => [for (final d in s.docs) Item.fromDoc(d)],
      );

  Future<void> create(String bid, Item item, String uid) =>
      _col(bid).doc().set({
        ...item.toMap(),
        'createdBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
      });

  Future<void> update(String bid, Item item) =>
      _col(bid).doc(item.id).update(item.toMap());
}

final itemRepositoryProvider = Provider<ItemRepository>(
      (ref) => ItemRepository(FirebaseFirestore.instance),
);

final itemsProvider = StreamProvider<List<Item>>((ref) {
  final bid = ref.watch(businessIdProvider);
  if (bid == null) return Stream.value(const []);
  return ref.watch(itemRepositoryProvider).watchAll(bid);
});
