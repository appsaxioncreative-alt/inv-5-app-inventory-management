import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../../core/utils/error_message.dart';
import '../../business/data/business_repository.dart';
import '../../stock/data/stock_ops.dart';
import '../domain/sale.dart';

class SaleRepository {
  SaleRepository(this._db);
  final FirebaseFirestore _db;

  /// Keeps one transaction under Firestore's 500-write limit.
  static const maxLines = 100;

  CollectionReference<Map<String, dynamic>> _col(String bid) =>
      _db.collection(FirestorePaths.sales);

  Stream<List<Sale>> watchAll(String bid) => _col(bid)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((s) => [for (final d in s.docs) Sale.fromDoc(d)]);

  Stream<Sale?> watchOne(String bid, String id) => _col(bid)
      .doc(id)
      .snapshots()
      .map((s) => s.exists ? Sale.fromDoc(s) : null);

  static void validate(Sale s) {
    if (s.lines.isEmpty) {
      throw const PostingException('Add at least one item.');
    }
    if (s.lines.length > maxLines) {
      throw const PostingException('A bill can have at most $maxLines items.');
    }
    for (final l in s.lines) {
      if (l.qtyMilli <= 0 || allocationsQty(l.allocations) != l.qtyMilli) {
        throw PostingException('Check the quantity or batches for ${l.itemName}.');
      }
      if (l.unitPricePaise < 0 || l.taxablePaise < 0) {
        throw PostingException('Check the price and discount for ${l.itemName}.');
      }
    }
    if (s.paidPaise < 0 || s.paidPaise > s.grandTotalPaise) {
      throw const PostingException('Amount received must be between zero and the bill total.');
    }
  }

  /// Posts a bill or delivery in ONE transaction: takes the finished goods out
  /// of the chosen batches, saves the numbered bill with its cost and profit,
  /// writes stock movements and an audit entry.
  ///
  /// NOTE: customer balances and cash/bank updates arrive with the customer
  /// master and the accounting engine.
  Future<void> post(String bid, Sale s, String uid) async {
    validate(s);

    final ref = _col(bid).doc();
    final counterRef = _db.collection(FirestorePaths.counters).doc(s.channel);
    final uses = [for (final l in s.lines) l.toUse()];

    await _db.runTransaction((tx) async {
      final counterSnap = await tx.get(counterRef);
      final snaps = await StockTx.read(tx, _db, uses);

      final next = ((counterSnap.data()?['value'] as num?)?.toInt() ?? 0) + 1;
      final number = '${SaleChannel.prefix(s.channel)}-${next.toString().padLeft(4, '0')}';
      final now = FieldValue.serverTimestamp();

      tx.set(counterRef, {'value': next});

      StockTx.consume(
        tx: tx,
        db: _db,
        snaps: snaps,
        uses: uses,
        movementType: s.channel,
        refType: 'sale',
        refId: ref.id,
        refNumber: number,
        uid: uid,
        now: now,
      );

      tx.set(ref, {
        ...s.toMap(),
        'number': number,
        'status': 'posted',
        'createdAt': now,
        'createdBy': uid,
        'postedAt': now,
        'postedBy': uid,
      });

      tx.set(_db.collection(FirestorePaths.auditLogs).doc(), {
        'action': '${s.channel}.post',
        'refType': 'sale',
        'refId': ref.id,
        'refNumber': number,
        'amountPaise': s.grandTotalPaise,
        'by': uid,
        'at': now,
      });
    });
  }

  /// Cancels by reversal: the goods go back into the batches they came from.
  Future<void> cancel(String bid, String saleId, String uid) async {
    final ref = _col(bid).doc(saleId);

    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists || snap.data()!['status'] != 'posted') {
        throw const PostingException('Only a posted bill can be cancelled.');
      }
      final s = Sale.fromDoc(snap);
      final now = FieldValue.serverTimestamp();
      final reversalId = _db.collection(FirestorePaths.stockMovements).doc().id;

      StockTx.restore(
        tx: tx,
        db: _db,
        uses: [for (final l in s.lines) l.toUse()],
        movementType: '${s.channel}_reversal',
        refType: 'sale',
        refId: saleId,
        refNumber: s.number,
        reversalOf: reversalId,
        uid: uid,
        now: now,
      );

      // Only these keys may change on a posted document (see firestore.rules).
      tx.update(ref, {
        'status': 'reversed',
        'reversedAt': now,
        'reversedBy': uid,
        'reversalEntryId': reversalId,
      });

      tx.set(_db.collection(FirestorePaths.auditLogs).doc(), {
        'action': '${s.channel}.cancel',
        'refType': 'sale',
        'refId': saleId,
        'refNumber': s.number,
        'amountPaise': s.grandTotalPaise,
        'by': uid,
        'at': now,
      });
    });
  }
}

final saleRepositoryProvider = Provider<SaleRepository>(
      (ref) => SaleRepository(FirebaseFirestore.instance),
);

final salesProvider = StreamProvider<List<Sale>>((ref) {
  final bid = ref.watch(businessIdProvider);
  if (bid == null) return Stream.value(const []);
  return ref.watch(saleRepositoryProvider).watchAll(bid);
});

/// Unpaid amount across a customer's posted (not cancelled) bills,
/// less any old due collected on later bills.
final customerDueProvider =
Provider.family<AsyncValue<int>, String>((ref, customerId) {
  return ref.watch(salesProvider).whenData(
        (sales) => sales
        .where((s) => s.isPosted && s.customerId == customerId)
        .fold<int>(
      0,
          (sum, s) => sum + s.duePaise - s.oldDuePaidPaise,
    ),
  ).whenData((due) => due > 0 ? due : 0);
});

final saleProvider = StreamProvider.family<Sale?, String>((ref, id) {
  final bid = ref.watch(businessIdProvider);
  if (bid == null) return Stream.value(null);
  return ref.watch(saleRepositoryProvider).watchOne(bid, id);
});

/// Sales and profit for today and this month (cancelled bills excluded).
class SalesOverview {
  const SalesOverview(this.today, this.month);
  final SalesSummary today;
  final SalesSummary month;
}

final salesOverviewProvider = Provider<SalesOverview>((ref) {
  final sales = ref.watch(salesProvider).valueOrNull ?? const <Sale>[];
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final monthStart = DateTime(now.year, now.month, 1);
  final nextMonth = DateTime(now.year, now.month + 1, 1);
  return SalesOverview(
    SalesSummary.compute(sales, today, today.add(const Duration(days: 1))),
    SalesSummary.compute(sales, monthStart, nextMonth),
  );
});