import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../business/data/business_repository.dart';
import '../domain/recipe.dart';

class RecipeRepository {
  RecipeRepository(this._db);
  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _col(String bid) => _db.collection(FirestorePaths.recipes);

  Stream<List<Recipe>> watchAll(String bid) =>
      _col(bid).orderBy('name').snapshots().map(
            (s) => [for (final d in s.docs) Recipe.fromDoc(d)],
      );

  Future<void> create(String bid, Recipe r, String uid) => _col(bid).doc().set({
    ...r.toMap(),
    'createdBy': uid,
    'createdAt': FieldValue.serverTimestamp(),
  });

  Future<void> update(String bid, Recipe r) =>
      _col(bid).doc(r.id).update(r.toMap());
}

final recipeRepositoryProvider = Provider<RecipeRepository>(
      (ref) => RecipeRepository(FirebaseFirestore.instance),
);

final recipesProvider = StreamProvider<List<Recipe>>((ref) {
  final bid = ref.watch(businessIdProvider);
  if (bid == null) return Stream.value(const []);
  return ref.watch(recipeRepositoryProvider).watchAll(bid);
});
