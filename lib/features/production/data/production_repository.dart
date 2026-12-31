import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../../core/utils/error_message.dart';
import '../../business/data/business_repository.dart';
import '../../stock/data/stock_ops.dart';
import '../domain/production.dart';

class ProductionRepository {
  ProductionRepository(this._db);
  final FirebaseFirestore _db;

  /// Keeps one transaction under Firestore's 500-write limit.
  static const maxBatchesUsed = 150;

  CollectionReference<Map<String, dynamic>> _col(String bid) =>
      _db.collection(FirestorePaths.productions);

  Stream<List<Production>> watchAll(String bid) => _col(bid)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((s) => [for (final d in s.docs) Production.fromDoc(d)]);

  Stream<Production?> watchOne(String bid, String id) => _col(bid)
      .doc(id)
      .snapshots()
      .map((s) => s.exists ? Production.fromDoc(s) : null);

  static void validate(Production p) {
    if (p.recipeId.isEmpty) {
      throw const PostingException('Choose a recipe.');
    }
    if (p.inputs.isEmpty) {
      throw const PostingException('Enter the quantity used for at least one item.');
    }
    if (p.outputKgMilli <= 0 || p.outputPcsMilli <= 0) {
      throw const PostingException('Enter the output in both kg and pieces.');
    }
    if (!productionUnits.contains(p.outputUnit) ||
        !productionUnits.contains(p.wasteUnit)) {
      throw const PostingException('The product and waste units must be kg or pcs.');
    }
    if (p.wasteQtyMilli < 0) {
      throw const PostingException('Waste cannot be negative.');
    }
    if (p.outputPcsMilli % 1000 != 0 ||
        (p.wasteUnit == 'pcs' && p.wasteQtyMilli % 1000 != 0)) {
      throw const PostingException('Pieces must be a whole number.');
    }
    if (p.staff.any((s) => s.wagePaise < 0)) {
      throw const PostingException('Wages cannot be negative.');
    }
    var batchesUsed = 0;
    for (final i in p.inputs) {
      if (i.qtyMilli <= 0 || allocationsQty(i.allocations) != i.qtyMilli) {
        throw PostingException('Check the quantity or batches for ${i.itemName}.');
      }
      batchesUsed += i.allocations.length;
    }
    if (batchesUsed > maxBatchesUsed) {
      throw const PostingException('Too many batches in one production. Split it into two.');
    }
  }

  /// Posts a production run in ONE transaction:
  ///   takes the raw materials and oil from the chosen batches,
  ///   creates a finished-goods batch costed from those plus staff wages,
  ///   writes stock movements, a numbered record and an audit entry.
  /// Offline, or if stock changed meanwhile, nothing is written.
  Future<void> post(String bid, Production p, String uid) async {
    validate(p);

    final ref = _col(bid).doc();
    final counterRef = _db.collection(FirestorePaths.counters).doc('production');
    final finishedRef = _db.collection(FirestorePaths.batches).doc();
    final uses = [for (final i in p.inputs) i.toUse()];

    await _db.runTransaction((tx) async {
      // All reads first.
      final counterSnap = await tx.get(counterRef);
      final snaps = await StockTx.read(tx, _db, uses);

      final next = ((counterSnap.data()?['value'] as num?)?.toInt() ?? 0) + 1;
      final number = 'PRD-${next.toString().padLeft(4, '0')}';
      final now = FieldValue.serverTimestamp();

      tx.set(counterRef, {'value': next});

      StockTx.consume(
        tx: tx,
        db: _db,
        snaps: snaps,
        uses: uses,
        movementType: 'production_consume',
        refType: 'production',
        refId: ref.id,
        refNumber: number,
        uid: uid,
        now: now,
      );

      tx.set(ref, {
        ...p.toMap(),
        'number': number,
        'status': 'posted',
        'finishedBatchId': finishedRef.id,
        'createdAt': now,
        'createdBy': uid,
        'postedAt': now,
        'postedBy': uid,
      });

      // Finished goods batch. Its cost is materials + oil + wages, frozen now.
      // (purchaseNumber / supplierName are the generic "source" labels the
      // stock screens show.)
      tx.set(finishedRef, {
        'itemId': p.outputItemId,
        'itemName': p.outputItemName,
        'unit': p.outputUnit,
        'source': 'production',
        'productionId': ref.id,
        'purchaseNumber': number,
        'supplierName': 'Produced in-house',
        'receivedDate': Timestamp.fromDate(p.date),
        'qtyMilli': p.outputQtyMilli,
        'remainingQtyMilli': p.outputQtyMilli,
        'unitCostPaise': p.unitCostPaise,
        'totalCostPaise': p.totalCostPaise,
        'status': 'active',
        'createdAt': now,
        'createdBy': uid,
      });

      tx.set(_db.collection(FirestorePaths.stockMovements).doc(), {
        'type': 'production_output',
        'itemId': p.outputItemId,
        'itemName': p.outputItemName,
        'batchId': finishedRef.id,
        'qtyMilli': p.outputQtyMilli,
        'valuePaise': p.totalCostPaise,
        'refType': 'production',
        'refId': ref.id,
        'refNumber': number,
        'createdAt': now,
        'createdBy': uid,
      });

      tx.set(_db.collection(FirestorePaths.auditLogs).doc(), {
        'action': 'production.post',
        'refType': 'production',
        'refId': ref.id,
        'refNumber': number,
        'amountPaise': p.totalCostPaise,
        'by': uid,
        'at': now,
      });
    });
  }

  /// Cancels a production by reversal: raw materials go back into the batches
  /// they came from and the finished batch is closed. Only allowed while none
  /// of the finished goods has been sold or delivered.
  Future<void> cancel(String bid, String productionId, String uid) async {
    final ref = _col(bid).doc(productionId);

    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists || snap.data()!['status'] != 'posted') {
        throw const PostingException('Only a posted production can be cancelled.');
      }
      final p = Production.fromDoc(snap);
      final finishedRef =
      _db.collection(FirestorePaths.batches).doc(p.finishedBatchId);
      final finished = await tx.get(finishedRef);
      final fd = finished.data();
      if (fd == null ||
          (fd['remainingQtyMilli'] as num) != (fd['qtyMilli'] as num)) {
        throw const PostingException(
          'Some of this production has already been sold or delivered, so it '
              'cannot be cancelled.',
        );
      }

      final now = FieldValue.serverTimestamp();
      final reversalId = _db.collection(FirestorePaths.stockMovements).doc().id;

      StockTx.restore(
        tx: tx,
        db: _db,
        uses: [for (final i in p.inputs) i.toUse()],
        movementType: 'production_consume_reversal',
        refType: 'production',
        refId: productionId,
        refNumber: p.number,
        reversalOf: reversalId,
        uid: uid,
        now: now,
      );

      tx.update(finishedRef, {'remainingQtyMilli': 0, 'status': 'reversed'});
      tx.set(_db.collection(FirestorePaths.stockMovements).doc(), {
        'type': 'production_output_reversal',
        'itemId': p.outputItemId,
        'itemName': p.outputItemName,
        'batchId': finishedRef.id,
        'qtyMilli': -p.outputQtyMilli,
        'valuePaise': -p.totalCostPaise,
        'refType': 'production',
        'refId': productionId,
        'refNumber': p.number,
        'reversalOf': reversalId,
        'createdAt': now,
        'createdBy': uid,
      });

      // Only these keys may change on a posted document (see firestore.rules).
      tx.update(ref, {
        'status': 'reversed',
        'reversedAt': now,
        'reversedBy': uid,
        'reversalEntryId': reversalId,
      });

      tx.set(_db.collection(FirestorePaths.auditLogs).doc(), {
        'action': 'production.cancel',
        'refType': 'production',
        'refId': productionId,
        'refNumber': p.number,
        'by': uid,
        'at': now,
      });
    });
  }
}

final productionRepositoryProvider = Provider<ProductionRepository>(
      (ref) => ProductionRepository(FirebaseFirestore.instance),
);

final productionsProvider = StreamProvider<List<Production>>((ref) {
  final bid = ref.watch(businessIdProvider);
  if (bid == null) return Stream.value(const []);
  return ref.watch(productionRepositoryProvider).watchAll(bid);
});

final productionProvider =
StreamProvider.family<Production?, String>((ref, id) {
  final bid = ref.watch(businessIdProvider);
  if (bid == null) return Stream.value(null);
  return ref.watch(productionRepositoryProvider).watchOne(bid, id);
});