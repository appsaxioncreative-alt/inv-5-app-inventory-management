import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../../core/utils/error_message.dart';
import '../../../core/utils/posting_guard.dart';
import '../../business/data/business_repository.dart';
import '../domain/customer.dart';

class CustomerRepository {
  CustomerRepository(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _collection =>
      _db.collection(FirestorePaths.customers);

  Stream<List<Customer>> watchAll() {
    return _collection.orderBy('name').snapshots().map(
          (snapshot) => snapshot.docs
          .map(Customer.fromDoc)
          .where((customer) => customer.active)
          .toList(),
    );
  }

  static void validate(Customer customer) {
    if (customer.name.trim().isEmpty) {
      throw const PostingException('Enter the customer name.');
    }

    if (customer.phone.trim().isNotEmpty &&
        !RegExp(r'^\+?[0-9 ]{10,15}$')
            .hasMatch(customer.phone.trim())) {
      throw const PostingException('Enter a valid phone number.');
    }

    final gstin = customer.gstNo.trim().toUpperCase();

    if (gstin.isNotEmpty &&
        !RegExp(
          r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][0-9A-Z]Z[0-9A-Z]$',
        ).hasMatch(gstin)) {
      throw const PostingException(
        'Enter a valid 15-character GST number.',
      );
    }
  }

  /// Creates a customer or updates the selected existing customer.
  ///
  /// When no customer ID is selected, it checks GSTIN and phone
  /// before creating a new record to reduce duplicate customers.
  Future<String> saveOrFind(
      Customer customer,
      String uid,
      ) async {
    validate(customer);

    final gstin = customer.gstNo.trim().toUpperCase();
    final phone = customer.phone.trim();

    DocumentReference<Map<String, dynamic>>? existing;

    if (customer.id != null && customer.id!.isNotEmpty) {
      existing = _collection.doc(customer.id);
    } else {
      if (gstin.isNotEmpty) {
        final result = await _collection
            .where('gstNo', isEqualTo: gstin)
            .limit(1)
            .get();

        if (result.docs.isNotEmpty) {
          existing = result.docs.first.reference;
        }
      }

      if (existing == null && phone.isNotEmpty) {
        final result = await _collection
            .where('phone', isEqualTo: phone)
            .limit(1)
            .get();

        if (result.docs.isNotEmpty) {
          existing = result.docs.first.reference;
        }
      }
    }

    final ref = existing ?? _collection.doc();
    final now = FieldValue.serverTimestamp();

    await ref.set(
      {
        ...customer.toMap(),
        'updatedAt': now,
        'updatedBy': uid,
        if (existing == null) 'createdAt': now,
        if (existing == null) 'createdBy': uid,
      },
      SetOptions(merge: true),
    );

    return ref.id;
  }
}

final customerRepositoryProvider = Provider<CustomerRepository>((ref) {
  return CustomerRepository(FirebaseFirestore.instance);
});

final customersProvider = StreamProvider<List<Customer>>((ref) {
  if (ref.watch(businessIdProvider) == null) {
    return Stream.value(const []);
  }

  return ref.watch(customerRepositoryProvider).watchAll();
});