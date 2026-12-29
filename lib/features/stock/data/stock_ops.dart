import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../../core/utils/error_message.dart';
import '../../../core/utils/quantity.dart';
import 'stock_repository.dart';

typedef Snap = DocumentSnapshot<Map<String, dynamic>>;

/// Part of one batch taken for a production input or a sale line.
/// The cost is frozen here, so profit never changes later.
class Allocation {
  const Allocation({
    required this.batchId,
    required this.qtyMilli,
    required this.unitCostPaise,
    required this.costPaise,
  });

  final String batchId;
  final int qtyMilli;
  final int unitCostPaise;
  final int costPaise;

  Map<String, dynamic> toMap() => {
        'batchId': batchId,
        'qtyMilli': qtyMilli,
        'unitCostPaise': unitCostPaise,
        'costPaise': costPaise,
      };

  factory Allocation.fromMap(Map<String, dynamic> m) => Allocation(
        batchId: m['batchId'] as String? ?? '',
        qtyMilli: (m['qtyMilli'] as num?)?.toInt() ?? 0,
        unitCostPaise: (m['unitCostPaise'] as num?)?.toInt() ?? 0,
        costPaise: (m['costPaise'] as num?)?.toInt() ?? 0,
      );
}

int allocationsCost(List<Allocation> a) => a.fold(0, (s, x) => s + x.costPaise);
int allocationsQty(List<Allocation> a) => a.fold(0, (s, x) => s + x.qtyMilli);

/// Quantity already taken from each batch by other lines of the same document.
Map<String, int> reservedOf(Iterable<List<Allocation>> groups) {
  final out = <String, int>{};
  for (final g in groups) {
    for (final a in g) {
      out[a.batchId] = (out[a.batchId] ?? 0) + a.qtyMilli;
    }
  }
  return out;
}

/// Oldest received first; ties broken by creation time, then id.
int compareBatchAge(StockBatch a, StockBatch b) {
  final epoch = DateTime(1970);
  final d = (a.receivedDate ?? epoch).compareTo(b.receivedDate ?? epoch);
  if (d != 0) return d;
  final c = (a.createdAt ?? epoch).compareTo(b.createdAt ?? epoch);
  if (c != 0) return c;
  return a.id.compareTo(b.id);
}

Allocation _take(StockBatch b, int qty) => Allocation(
      batchId: b.id,
      qtyMilli: qty,
      unitCostPaise: b.unitCostPaise,
      // Proportional share of the batch's original total cost.
      costPaise: b.qtyMilli == 0
          ? 0
          : (b.totalCostPaise * qty + b.qtyMilli ~/ 2) ~/ b.qtyMilli,
    );

int _free(StockBatch b, Map<String, int> reserved) =>
    b.remainingQtyMilli - (reserved[b.id] ?? 0);

/// Takes [qtyMilli] from the oldest batches first.
/// Throws [PostingException] if there is not enough stock.
List<Allocation> allocateFifo(
  List<StockBatch> batches,
  int qtyMilli, {
  Map<String, int> reserved = const {},
  String itemName = 'this item',
}) {
  final sorted = [...batches]..sort(compareBatchAge);
  var need = qtyMilli;
  final out = <Allocation>[];
  for (final b in sorted) {
    if (need <= 0) break;
    final free = _free(b, reserved);
    if (free <= 0) continue;
    final take = free < need ? free : need;
    out.add(_take(b, take));
    need -= take;
  }
  if (need > 0) {
    final unit = batches.isEmpty ? '' : ' ${batches.first.unit}';
    throw PostingException(
        'Not enough stock of $itemName. Short by ${Quantity.format(need)}$unit.');
  }
  return out;
}

/// Uses exactly the quantities the user picked per batch.
List<Allocation> allocateManual(
  List<StockBatch> batches,
  Map<String, int> picks,
  int qtyMilli, {
  Map<String, int> reserved = const {},
  String itemName = 'this item',
}) {
  final byId = {for (final b in batches) b.id: b};
  final out = <Allocation>[];
  var total = 0;
  for (final e in picks.entries) {
    if (e.value <= 0) continue;
    final b = byId[e.key];
    if (b == null || _free(b, reserved) < e.value) {
      throw PostingException(
          'A chosen batch of $itemName no longer has enough stock. Choose the batches again.');
    }
    out.add(_take(b, e.value));
    total += e.value;
  }
  if (total != qtyMilli) {
    throw PostingException(
        'The chosen batches of $itemName do not add up to the quantity. Choose the batches again.');
  }
  return out;
}

/// What one document line takes from stock.
class StockUse {
  const StockUse(this.itemId, this.itemName, this.allocations);
  final String itemId;
  final String itemName;
  final List<Allocation> allocations;
}

/// Firestore transaction helpers shared by production and sales.
/// Call [read] first (all reads before any write), then [consume] or [restore].
class StockTx {
  StockTx._();

  static Future<Map<String, Snap>> read(
      Transaction tx, FirebaseFirestore db, Iterable<StockUse> uses) async {
    final ids = {
      for (final u in uses)
        for (final a in u.allocations) a.batchId,
    };
    final out = <String, Snap>{};
    for (final id in ids) {
      out[id] = await tx.get(db.collection(FirestorePaths.batches).doc(id));
    }
    return out;
  }

  static Map<String, dynamic> _movement({
    required String type,
    required String itemId,
    required String itemName,
    required String batchId,
    required int qtyMilli,
    required int valuePaise,
    required String refType,
    required String refId,
    required String refNumber,
    required String uid,
    required FieldValue now,
    String? reversalOf,
  }) =>
      {
        'type': type,
        'itemId': itemId,
        'itemName': itemName,
        'batchId': batchId,
        'qtyMilli': qtyMilli,
        'valuePaise': valuePaise,
        'refType': refType,
        'refId': refId,
        'refNumber': refNumber,
        if (reversalOf != null) 'reversalOf': reversalOf,
        'createdAt': now,
        'createdBy': uid,
      };

  /// Takes stock out of the batches. Re-checks everything inside the
  /// transaction, so two people can never take the same stock twice.
  static void consume({
    required Transaction tx,
    required FirebaseFirestore db,
    required Map<String, Snap> snaps,
    required List<StockUse> uses,
    required String movementType,
    required String refType,
    required String refId,
    required String refNumber,
    required String uid,
    required FieldValue now,
  }) {
    const changed =
        'Stock changed while you were working. Go back and choose the quantities or batches again.';
    final totals = <String, int>{};
    for (final u in uses) {
      for (final a in u.allocations) {
        final d = snaps[a.batchId]?.data();
        if (d == null || d['itemId'] != u.itemId) {
          throw const PostingException(changed);
        }
        totals[a.batchId] = (totals[a.batchId] ?? 0) + a.qtyMilli;
      }
    }
    for (final e in totals.entries) {
      final d = snaps[e.key]!.data()!;
      if (d['status'] != 'active' ||
          (d['remainingQtyMilli'] as num).toInt() < e.value) {
        throw const PostingException(changed);
      }
    }
    final batches = db.collection(FirestorePaths.batches);
    for (final e in totals.entries) {
      tx.update(batches.doc(e.key),
          {'remainingQtyMilli': FieldValue.increment(-e.value)});
    }
    for (final u in uses) {
      for (final a in u.allocations) {
        tx.set(
          db.collection(FirestorePaths.stockMovements).doc(),
          _movement(
            type: movementType,
            itemId: u.itemId,
            itemName: u.itemName,
            batchId: a.batchId,
            qtyMilli: -a.qtyMilli,
            valuePaise: -a.costPaise,
            refType: refType,
            refId: refId,
            refNumber: refNumber,
            uid: uid,
            now: now,
          ),
        );
      }
    }
  }

  /// Puts previously consumed stock back into the SAME batches (used when a
  /// production or sale is cancelled).
  static void restore({
    required Transaction tx,
    required FirebaseFirestore db,
    required List<StockUse> uses,
    required String movementType,
    required String refType,
    required String refId,
    required String refNumber,
    required String reversalOf,
    required String uid,
    required FieldValue now,
  }) {
    final totals = <String, int>{};
    for (final u in uses) {
      for (final a in u.allocations) {
        totals[a.batchId] = (totals[a.batchId] ?? 0) + a.qtyMilli;
      }
    }
    final batches = db.collection(FirestorePaths.batches);
    for (final e in totals.entries) {
      tx.update(batches.doc(e.key),
          {'remainingQtyMilli': FieldValue.increment(e.value)});
    }
    for (final u in uses) {
      for (final a in u.allocations) {
        tx.set(
          db.collection(FirestorePaths.stockMovements).doc(),
          _movement(
            type: movementType,
            itemId: u.itemId,
            itemName: u.itemName,
            batchId: a.batchId,
            qtyMilli: a.qtyMilli,
            valuePaise: a.costPaise,
            refType: refType,
            refId: refId,
            refNumber: refNumber,
            reversalOf: reversalOf,
            uid: uid,
            now: now,
          ),
        );
      }
    }
  }
}
