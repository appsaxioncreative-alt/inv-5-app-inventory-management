import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../business/data/business_repository.dart';

class Member {
  const Member({
    required this.uid,
    required this.name,
    required this.email,
    required this.role,
  });
  final String uid;
  final String name;
  final String email;
  final String role;
}

class PendingInvite {
  const PendingInvite({required this.email, required this.role});
  final String email;
  final String role;
}

class TeamRepository {
  TeamRepository(this._db);
  final FirebaseFirestore _db;

  /// Access record the web app reads: users/{uid}
  DocumentReference<Map<String, dynamic>> _access(String uid) =>
      _db.collection(FirestorePaths.users).doc(uid);

  Stream<List<Member>> watchMembers(String bid) =>
      _db.collection(FirestorePaths.members).snapshots().map((s) {
        final list = [
          for (final d in s.docs)
            Member(
              uid: d.id,
              name: d.data()['name'] as String? ?? '',
              email: d.data()['email'] as String? ?? '(no email)',
              role: d.data()['role'] as String? ?? Roles.viewer,
            ),
        ]..sort((a, b) => a.email.compareTo(b.email));
        return list;
      });

  Stream<List<PendingInvite>> watchInvites(String bid) =>
      _db.collection(FirestorePaths.invites).snapshots().map((s) => [
        for (final d in s.docs)
          PendingInvite(
            email: d.data()['email'] as String? ?? d.id,
            role: d.data()['role'] as String? ?? Roles.viewer,
          ),
      ]);

  /// Creates an email/password account and adds it to the business.
  ///
  /// A temporary second Firebase app is used because creating a user also
  /// signs that user in. On the main app this would sign the admin out.
  Future<void> createMember({
    required String bid,
    required String name,
    required String email,
    required String password,
    required String role,
  }) async {
    final clean = email.trim().toLowerCase();
    final app = await Firebase.initializeApp(
      name: 'createMember-${DateTime.now().microsecondsSinceEpoch}',
      options: Firebase.app().options,
    );

    try {
      final auth = FirebaseAuth.instanceFor(app: app);
      final credential = await auth.createUserWithEmailAndPassword(
        email: clean,
        password: password,
      );
      final user = credential.user!;

      try {
        // Written with the main app, so it runs as the signed-in admin.
        final batch = _db.batch();
        batch.set(_db.collection(FirestorePaths.members).doc(user.uid), {
          'name': name.trim(),
          'email': clean,
          'role': role,
          'createdAt': FieldValue.serverTimestamp(),
        });
        batch.set(_access(user.uid), {
          'role': role,
          'status': 'active',
          'active': true,
          'createdAt': FieldValue.serverTimestamp(),
        });
        await batch.commit();
      } catch (_) {
        // Don't leave behind an account that belongs to no business.
        await user.delete();
        rethrow;
      }
    } finally {
      await app.delete();
    }
  }

  /// The invite id is the lowercase email, so inviting the same person twice
  /// just updates the role.
  Future<void> invite({
    required String bid,
    required String businessName,
    required String email,
    required String role,
    required String invitedBy,
  }) {
    final clean = email.trim().toLowerCase();
    return _db.collection(FirestorePaths.invites).doc(clean).set({
      'email': clean,
      'role': role,
      'businessName': businessName,
      'invitedBy': invitedBy,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> revokeInvite(String bid, String email) => _db.collection(FirestorePaths.invites)
      .doc(email.toLowerCase())
      .delete();

  Future<void> setRole(String bid, String uid, String role) {
    final batch = _db.batch();
    batch.update(
      _db.collection(FirestorePaths.members).doc(uid),
      {'role': role},
    );
    batch.set(_access(uid), {'role': role}, SetOptions(merge: true));
    return batch.commit();
  }

  Future<void> removeMember(String bid, String uid) {
    final batch = _db.batch();
    batch.delete(_db.collection(FirestorePaths.members).doc(uid));
    batch.delete(_access(uid));
    return batch.commit();
  }
}

final teamRepositoryProvider = Provider<TeamRepository>(
      (ref) => TeamRepository(FirebaseFirestore.instance),
);

final membersProvider = StreamProvider<List<Member>>((ref) {
  final bid = ref.watch(businessIdProvider);
  if (bid == null) return Stream.value(const []);
  return ref.watch(teamRepositoryProvider).watchMembers(bid);
});

final pendingInvitesProvider = StreamProvider<List<PendingInvite>>((ref) {
  final bid = ref.watch(businessIdProvider);
  if (bid == null) return Stream.value(const []);
  return ref.watch(teamRepositoryProvider).watchInvites(bid);
});