import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../../core/utils/error_message.dart';
import '../../business/data/business_repository.dart';
import '../domain/purchase.dart';

class PurchaseRepository {
  PurchaseRepository(this._db);
  final FirebaseFirestore _db;

  /// Firestore allows 500 writes per transaction. Each line needs 2 writes
  /// (batch + stock movement) plus a handful of fixed ones.
  static const maxLines = 100;

  CollectionReference<Map<String, dynamic>> _col(String bid) =>
      _db.collection(FirestorePaths.purchases);

  Stream<List<Purchase>> watchAll(String bid) => _col(bid)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((s) => [for (final d in s.docs) Purchase.fromDoc(d)]);

  Stream<Purchase?> watchOne(String bid, String id) => _col(bid)
      .doc(id)
      .snapshots()
      .map((s) => s.exists ? Purchase.fromDoc(s) : null);

  /// Saves (or updates) a draft. A draft touches no stock and no balances.
  Future<String> saveDraft(String bid, Purchase p, String uid) async {
    final ref = p.id == null ? _col(bid).doc() : _col(bid).doc(p.id);
    final data = <String, dynamic>{
      ...p.toMap(),
      'status': PurchaseStatus.draft,
      'updatedBy': uid,
      'updatedAt': FieldValue.serverTimestamp(),
      if (p.id == null) ...{
        'createdBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
      },
    };
    await ref.set(data, SetOptions(merge: true));
    return ref.id;
  }

  Future<void> deleteDraft(String bid, String id) => _col(bid).doc(id).delete();

  static void validateForPosting(Purchase p) {
    if (p.supplierId.isEmpty) {
      throw const PostingException('Select a supplier.');
    }
    if (p.billNumber.trim().isEmpty) {
      throw const PostingException('Enter the supplier bill number.');
    }
    if (p.lines.isEmpty) {
      throw const PostingException('Add at least one item.');
    }
    if (p.lines.length > maxLines) {
      throw const PostingException('A purchase can have at most $maxLines items.');
    }
    for (final l in p.lines) {
      if (l.qtyMilli <= 0) {
        throw PostingException('Quantity for ${l.itemName} must be more than zero.');
      }
      if (l.unitPricePaise < 0 || l.taxablePaise < 0) {
        throw PostingException('Check the rate and discount for ${l.itemName}.');
      }
    }
    if (p.otherChargesPaise < 0) {
      throw const PostingException('Other charges cannot be negative.');
    }
    if (p.paidPaise < 0 || p.paidPaise > p.grandTotalPaise) {
      throw const PostingException('Amount paid must be between zero and the bill total.');
    }
    if (p.paidById.isNotEmpty && p.paidPaise == 0) {
      throw const PostingException('Enter the amount this person paid.');
    }
  }

  /// Posts the purchase in ONE transaction:
  ///   purchase document (posted, numbered)
  ///   + one stock batch per line (original cost frozen)
  ///   + one stock movement per line
  ///   + supplier balance increase for the unpaid amount
  ///   + capital entry, if a person paid
  ///   + audit log entry.
  /// Everything commits or nothing does. Offline, the transaction fails.
  ///
  /// NOTE: accounting journal entries and cash/bank account updates arrive
  /// with the accounting engine (Phase 7).
  Future<void> post(String bid, Purchase p, String uid) async {
    validateForPosting(p);

    final ref = p.id == null ? _col(bid).doc() : _col(bid).doc(p.id);
    final counterRef = _db.collection(FirestorePaths.counters).doc('purchase');
    final memberRef = _db.collection('members').doc(uid);
    final supplierRef =
    _db.collection(FirestorePaths.suppliers).doc(p.supplierId);
    final partnerRef = p.paidById.isEmpty
        ? null
        : _db.collection(FirestorePaths.partners).doc(p.paidById);
    final batchRefs = [
      for (var i = 0; i < p.lines.length; i++)
        _db.collection(FirestorePaths.batches).doc(),
    ];

    await _db.runTransaction((tx) async {
      // All reads first.
      final counterSnap = await tx.get(counterRef);
      final memberSnap = await tx.get(memberRef);
      final member = memberSnap.data();
      if (member == null) {
        throw const PostingException('Your user is not added as a member.');
      }
      final userName =
          (member['name'] as String?) ?? (member['email'] as String? ?? '');
      final supplierSnap = await tx.get(supplierRef);
      if (!supplierSnap.exists || supplierSnap.data()?['active'] == false) {
        throw const PostingException('This supplier is missing or inactive.');
      }
      if (p.id != null) {
        final existing = await tx.get(ref);
        if (!existing.exists ||
            existing.data()?['status'] != PurchaseStatus.draft) {
          throw const PostingException(
              'This purchase was already posted or deleted.');
        }
      }

      final next = ((counterSnap.data()?['value'] as num?)?.toInt() ?? 0) + 1;
      final number = 'PUR-${next.toString().padLeft(4, '0')}';
      final now = FieldValue.serverTimestamp();

      tx.set(counterRef, {'value': next});

      tx.set(
        ref,
        {
          ...p.toMap(),
          'number': number,
          'status': PurchaseStatus.posted,
          'batchIds': [for (final r in batchRefs) r.id],
          'postedAt': now,
          'postedBy': uid,
          'postedByName': userName,
          'postedByRole': member['role'],
          if (p.id == null) ...{'createdAt': now, 'createdBy': uid},
        },
        SetOptions(merge: true),
      );

      for (var i = 0; i < p.lines.length; i++) {
        final l = p.lines[i];
        // Unit cost is rounded to the nearest paisa; totalCostPaise keeps the
        // exact landed cost for valuation.
        final unitCost = (l.costPaise * 1000 + l.qtyMilli ~/ 2) ~/ l.qtyMilli;

        tx.set(batchRefs[i], {
          'itemId': l.itemId,
          'itemName': l.itemName,
          'unit': l.unit,
          'purchaseId': ref.id,
          'purchaseNumber': number,
          'supplierId': p.supplierId,
          'supplierName': p.supplierName,
          'receivedDate': Timestamp.fromDate(p.billDate),
          'qtyMilli': l.qtyMilli,
          'remainingQtyMilli': l.qtyMilli,
          'unitCostPaise': unitCost,
          'totalCostPaise': l.costPaise,
          'status': 'active',
          'createdAt': now,
          'createdBy': uid,
        });

        tx.set(_db.collection(FirestorePaths.stockMovements).doc(), {
          'type': 'purchase',
          'itemId': l.itemId,
          'itemName': l.itemName,
          'batchId': batchRefs[i].id,
          'qtyMilli': l.qtyMilli,
          'valuePaise': l.costPaise,
          'refType': 'purchase',
          'refId': ref.id,
          'refNumber': number,
          'createdAt': now,
          'createdBy': uid,
        });
      }

      if (p.duePaise != 0) {
        tx.update(supplierRef, {'balancePaise': FieldValue.increment(p.duePaise)});
      }

      if (partnerRef != null) {
        // Same ID as the purchase, so one purchase has only one entry.
        tx.set(_db.collection(FirestorePaths.capitalEntries).doc(ref.id), {
          'partnerId': p.paidById,
          'partnerName': p.paidByName,
          'amountPaise': p.paidPaise,
          'date': Timestamp.fromDate(p.billDate),
          'refType': 'purchase',
          'refId': ref.id,
          'refNumber': number,
          'status': 'active',
          'createdAt': now,
          'createdBy': uid,
        });
        // Creates the capital account the first time a worker pays.
        tx.set(
          partnerRef,
          {
            'name': p.paidByName,
            'capitalPaise': FieldValue.increment(p.paidPaise),
          },
          SetOptions(merge: true),
        );
      }

      tx.set(_db.collection(FirestorePaths.auditLogs).doc(), {
        'action': 'purchase.post',
        'refType': 'purchase',
        'refId': ref.id,
        'refNumber': number,
        'amountPaise': p.grandTotalPaise,
        'by': uid,
        'at': now,
      });
    });
  }

  /// Pays everything still due on a posted purchase, from company money.
  /// [mode] is PaymentMode.cash or PaymentMode.bank.
  Future<void> markPaid(
      String bid, String purchaseId, String mode, String uid) async {
    final ref = _col(bid).doc(purchaseId);

    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final d = snap.data();
      if (d == null || d['status'] != PurchaseStatus.posted) {
        throw const PostingException('Only a posted purchase can be paid.');
      }
      final total = (d['grandTotalPaise'] as num).toInt();
      final due = total - (d['paidPaise'] as num).toInt();
      if (due <= 0) {
        throw const PostingException('This purchase is already paid.');
      }

      final now = FieldValue.serverTimestamp();
      tx.update(ref, {
        'paidPaise': total,
        // Paid after posting. This part is never anyone's capital.
        'settledPaise': due,
        'paymentMode': mode,
        'settledAt': now,
        'settledBy': uid,
      });
      tx.update(
        _db.collection(FirestorePaths.suppliers).doc(d['supplierId'] as String),
        {'balancePaise': FieldValue.increment(-due)},
      );
      tx.set(_db.collection(FirestorePaths.auditLogs).doc(), {
        'action': 'purchase.pay',
        'refType': 'purchase',
        'refId': purchaseId,
        'refNumber': d['number'],
        'amountPaise': due,
        'by': uid,
        'at': now,
      });
    });
  }

  /// Cancels a posted purchase by REVERSAL (nothing is deleted).
  /// Only allowed while none of its stock has been used.
  Future<void> cancel(String bid, String purchaseId, String uid) async {
    final ref = _col(bid).doc(purchaseId);

    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final d = snap.data();
      if (d == null || d['status'] != PurchaseStatus.posted) {
        throw const PostingException('Only a posted purchase can be cancelled.');
      }

      final batchRefs = [
        for (final id in List<String>.from(d['batchIds'] as List? ?? const []))
          _db.collection(FirestorePaths.batches).doc(id),
      ];
      final batchSnaps = [for (final r in batchRefs) await tx.get(r)];

      for (final b in batchSnaps) {
        final bd = b.data();
        if (bd == null ||
            (bd['remainingQtyMilli'] as num) != (bd['qtyMilli'] as num)) {
          throw const PostingException(
            'Stock from this purchase has already been used, so it cannot be '
                'cancelled. A purchase return will be needed instead.',
          );
        }
      }

      final now = FieldValue.serverTimestamp();
      final reversalId = _db.collection(FirestorePaths.stockMovements).doc().id;

      for (var i = 0; i < batchRefs.length; i++) {
        final bd = batchSnaps[i].data()!;
        tx.update(batchRefs[i], {'remainingQtyMilli': 0, 'status': 'reversed'});
        tx.set(_db.collection(FirestorePaths.stockMovements).doc(), {
          'type': 'purchase_reversal',
          'itemId': bd['itemId'],
          'itemName': bd['itemName'],
          'batchId': batchRefs[i].id,
          'qtyMilli': -(bd['qtyMilli'] as num).toInt(),
          'valuePaise': -(bd['totalCostPaise'] as num).toInt(),
          'refType': 'purchase',
          'refId': purchaseId,
          'refNumber': d['number'],
          'reversalOf': reversalId,
          'createdAt': now,
          'createdBy': uid,
        });
      }

      final paid = (d['paidPaise'] as num).toInt();
      final due = (d['grandTotalPaise'] as num).toInt() - paid;
      if (due != 0) {
        tx.update(
          _db.collection(FirestorePaths.suppliers).doc(d['supplierId'] as String),
          {'balancePaise': FieldValue.increment(-due)},
        );
      }

      final paidById = d['paidById'] as String? ?? '';
      // Only what the person paid at posting was added to their capital.
      final contributed = paid - ((d['settledPaise'] as num?)?.toInt() ?? 0);
      if (paidById.isNotEmpty && contributed > 0) {
        tx.update(
          _db.collection(FirestorePaths.capitalEntries).doc(purchaseId),
          {'status': 'reversed', 'reversedAt': now, 'reversedBy': uid},
        );
        tx.update(
          _db.collection(FirestorePaths.partners).doc(paidById),
          {'capitalPaise': FieldValue.increment(-contributed)},
        );
      }

      // Only these keys may change on a posted document (see firestore.rules).
      tx.update(ref, {
        'status': PurchaseStatus.reversed,
        'reversedAt': now,
        'reversedBy': uid,
        'reversalEntryId': reversalId,
      });

      tx.set(_db.collection(FirestorePaths.auditLogs).doc(), {
        'action': 'purchase.cancel',
        'refType': 'purchase',
        'refId': purchaseId,
        'refNumber': d['number'],
        'amountPaise': d['grandTotalPaise'],
        'by': uid,
        'at': now,
      });
    });
  }
}

final purchaseRepositoryProvider = Provider<PurchaseRepository>(
      (ref) => PurchaseRepository(FirebaseFirestore.instance),
);

final purchasesProvider = StreamProvider<List<Purchase>>((ref) {
  final bid = ref.watch(businessIdProvider);
  if (bid == null) return Stream.value(const []);
  return ref.watch(purchaseRepositoryProvider).watchAll(bid);
});

final purchaseProvider =
StreamProvider.family<Purchase?, String>((ref, id) {
  final bid = ref.watch(businessIdProvider);
  if (bid == null) return Stream.value(null);
  return ref.watch(purchaseRepositoryProvider).watchOne(bid, id);
});