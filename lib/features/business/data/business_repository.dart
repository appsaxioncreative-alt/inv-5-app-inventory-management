import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../../core/utils/error_message.dart';
import '../../auth/data/auth_repository.dart';
import '../domain/business.dart';

/// An invitation for the signed-in user to join someone else's business.
class Invite {
  const Invite({
    required this.businessId,
    required this.businessName,
    required this.email,
    required this.role,
  });
  final String businessId;
  final String businessName;
  final String email;
  final String role;
}

class BusinessRepository {
  BusinessRepository(this._db);
  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> get _business => _db
      .collection(FirestorePaths.business)
      .doc(FirestorePaths.businessId);

  DocumentReference<Map<String, dynamic>> _member(String uid) =>
      _db.collection(FirestorePaths.members).doc(uid);

  /// The business id once this user is a member, otherwise null.
  Stream<String?> activeBusinessId(String uid) => _member(uid)
      .snapshots()
      .map((s) => s.exists ? FirestorePaths.businessId : null);

  Stream<Business?> watchBusiness(String businessId) => _business
      .snapshots()
      .map((s) => s.exists ? Business.fromDoc(s) : null);

  Stream<String?> watchRole(String businessId, String uid) =>
      _member(uid).snapshots().map((s) => s.data()?['role'] as String?);

  /// Creates the business, the owner membership, the opening capital entry
  /// and the user's active-business pointer in ONE atomic batch.
  /// Callers must check connectivity first (see requireOnline).
  Future<String> createBusiness({
    required String uid,
    required String email,
    required String name,
    required String address,
    required String gstin,
    required int financialYearStartMonth,
    required int openingCapitalPaise,
  }) async {
    // There is only one business: never let a second setup overwrite it.
    const taken = PostingException(
        'This firm is already set up. Ask the admin to add you in Team.');
    try {
      if ((await _business.get()).exists) throw taken;
    } on FirebaseException catch (e) {
      // The rules hide the business from people who are not members.
      if (e.code == 'permission-denied') throw taken;
      rethrow;
    }

    final businessRef = _business;
    final memberRef = _member(uid);
    final capitalRef = _db.collection(FirestorePaths.capitalEntries).doc();
    final now = FieldValue.serverTimestamp();

    final batch = _db.batch()
      ..set(businessRef, {
        'name': name,
        'ownerUid': uid,
        'address': address,
        'gstin': gstin,
        'stateCode': gstin.length >= 2 ? gstin.substring(0, 2) : '',
        'financialYearStartMonth': financialYearStartMonth,
        'currency': 'INR',
        'openingCapitalPaise': openingCapitalPaise,
        'createdAt': now,
      })
      ..set(memberRef, {
        'role': Roles.owner,
        'email': email.toLowerCase(),
        'addedAt': now,
      });

    if (openingCapitalPaise > 0) {
      batch.set(capitalRef, {
        'type': 'investment',
        'amountPaise': openingCapitalPaise,
        'note': 'Opening capital',
        'createdBy': uid,
        'createdAt': now,
      });
    }

    await batch.commit();
    return businessRef.id;
  }
  Future<void> saveUpiId({
    required String upiId,
  }) async {
    await _business.update({
      'upiId': upiId.trim(),
    });
  }

  Stream<String?> watchUpiId(String businessId) {
    final businessRef = _db
        .collection(FirestorePaths.business)
        .doc(businessId);

    return businessRef.snapshots().map(
          (snapshot) => snapshot.data()?['upiId'] as String?,
    );
  }
  /// Invites addressed to [email] (needs a verified email, see rules).
  Stream<List<Invite>> watchInvitesFor(String email) => _db
      .collection(FirestorePaths.invites)
      .where('email', isEqualTo: email.toLowerCase())
      .snapshots()
      .map((s) => [
    for (final d in s.docs)
      Invite(
        businessId: FirestorePaths.businessId,
        businessName: d.data()['businessName'] as String? ?? 'A business',
        email: d.data()['email'] as String? ?? '',
        role: d.data()['role'] as String? ?? Roles.viewer,
      ),
  ]);
  /// Saves or updates the business UPI ID.

  /// Joins a business through an invite: creates the membership, removes the
  /// invite and points the user at the business, all in one atomic batch.
  Future<void> acceptInvite({
    required String uid,
    required String email,
    required Invite invite,
  }) async {
    final batch = _db.batch()
      ..set(_member(uid), {
        'role': invite.role,
        'email': email.toLowerCase(),
        'addedAt': FieldValue.serverTimestamp(),
      })
      ..delete(
          _db.collection(FirestorePaths.invites).doc(email.toLowerCase()));
    await batch.commit();
  }
}

final businessRepositoryProvider = Provider<BusinessRepository>(
      (ref) => BusinessRepository(FirebaseFirestore.instance),
);

/// The signed-in user's business id. Null means "not a member".
/// A member goes straight in; an invited user joins automatically.
final activeBusinessIdProvider = StreamProvider<String?>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value(null);
  final repo = ref.watch(businessRepositoryProvider);

  return repo.activeBusinessId(user.uid).asyncMap((id) async {
    if (id != null) return id;

    final email = user.email;
    if (email == null || !user.emailVerified) return null;

    try {
      await user.getIdToken(true); // so the rules see the verified email
      final invites = await repo.watchInvitesFor(email).first;
      if (invites.isEmpty) return null;

      await repo.acceptInvite(
        uid: user.uid,
        email: email,
        invite: invites.first,
      );
      return invites.first.businessId;
    } catch (e) {
      debugPrint('JOIN failed: $e');
      rethrow;
    }
  });
});
final businessUpiIdProvider = StreamProvider<String?>((ref) {
  final businessId = ref.watch(businessIdProvider);

  if (businessId == null) {
    return Stream.value(null);
  }

  return ref
      .watch(businessRepositoryProvider)
      .watchUpiId(businessId);
});



/// Plain String? for repositories/screens (null while signed out or loading).
final businessIdProvider = Provider<String?>(
      (ref) => ref.watch(activeBusinessIdProvider).valueOrNull,
);

final activeBusinessProvider = StreamProvider<Business?>((ref) {
  final id = ref.watch(businessIdProvider);
  if (id == null) return Stream.value(null);
  return ref.watch(businessRepositoryProvider).watchBusiness(id);
});

/// The signed-in user's role in the active business.
final currentRoleProvider = StreamProvider<String?>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  final id = ref.watch(businessIdProvider);
  if (user == null || id == null) return Stream.value(null);
  return ref.watch(businessRepositoryProvider).watchRole(id, user.uid);
});

final myInvitesProvider = StreamProvider<List<Invite>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  final email = user?.email;
  if (user == null || email == null || !user.emailVerified) {
    return Stream.value(const []);
  }
  return ref.watch(businessRepositoryProvider).watchInvitesFor(email);
});