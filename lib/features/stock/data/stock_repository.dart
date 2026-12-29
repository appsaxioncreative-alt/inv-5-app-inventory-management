import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../business/data/business_repository.dart';

class StockBatch {
  const StockBatch({
    required this.id,
    required this.itemId,
    required this.itemName,
    required this.unit,
    required this.purchaseNumber,
    required this.supplierName,
    required this.receivedDate,
    required this.qtyMilli,
    required this.remainingQtyMilli,
    required this.unitCostPaise,
    required this.totalCostPaise,
    this.createdAt,
  });

  final DateTime? createdAt;
  final String id;
  final String itemId;
  final String itemName;
  final String unit;
  final String purchaseNumber;
  final String supplierName;
  final DateTime? receivedDate;
  final int qtyMilli;
  final int remainingQtyMilli;
  final int unitCostPaise;
  final int totalCostPaise;

  /// Value of what is still in stock, based on the batch's original cost.
  int get remainingValuePaise => qtyMilli == 0
      ? 0
      : (totalCostPaise * remainingQtyMilli + qtyMilli ~/ 2) ~/ qtyMilli;

  factory StockBatch.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data()!;
    int n(String k) => (d[k] as num?)?.toInt() ?? 0;
    return StockBatch(
      id: doc.id,
      itemId: d['itemId'] as String? ?? '',
      itemName: d['itemName'] as String? ?? '',
      unit: d['unit'] as String? ?? '',
      purchaseNumber: d['purchaseNumber'] as String? ?? '',
      supplierName: d['supplierName'] as String? ?? '',
      receivedDate: (d['receivedDate'] as Timestamp?)?.toDate(),
      qtyMilli: n('qtyMilli'),
      remainingQtyMilli: n('remainingQtyMilli'),
      unitCostPaise: n('unitCostPaise'),
      totalCostPaise: n('totalCostPaise'),
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// Stock of one item: all its batches that still have quantity left.
class ItemStock {
  const ItemStock(this.itemId, this.itemName, this.unit, this.batches);
  final String itemId;
  final String itemName;
  final String unit;
  final List<StockBatch> batches; // oldest first

  int get qtyMilli => batches.fold(0, (a, b) => a + b.remainingQtyMilli);
  int get valuePaise => batches.fold(0, (a, b) => a + b.remainingValuePaise);
}

/// Groups batches by item. Pure function so it can be unit tested.
List<ItemStock> groupStock(List<StockBatch> batches) {
  final byItem = <String, List<StockBatch>>{};
  for (final b in batches) {
    if (b.remainingQtyMilli > 0) byItem.putIfAbsent(b.itemId, () => []).add(b);
  }
  final result = [
    for (final e in byItem.entries)
      ItemStock(
        e.key,
        e.value.first.itemName,
        e.value.first.unit,
        e.value
          ..sort((a, b) => (a.receivedDate ?? DateTime(0))
              .compareTo(b.receivedDate ?? DateTime(0))),
      ),
  ]..sort((a, b) => a.itemName.compareTo(b.itemName));
  return result;
}

final stockBatchesProvider = StreamProvider<List<StockBatch>>((ref) {
  final bid = ref.watch(businessIdProvider);
  if (bid == null) return Stream.value(const []);
  return FirebaseFirestore.instance
      .collection(FirestorePaths.batches)
      .where('remainingQtyMilli', isGreaterThan: 0)
      .snapshots()
      .map((s) => [for (final d in s.docs) StockBatch.fromDoc(d)]);
});

final itemStockProvider = Provider<List<ItemStock>>((ref) =>
    groupStock(ref.watch(stockBatchesProvider).valueOrNull ?? const []));

/// Total value of all stock on hand.
final inventoryValueProvider = Provider<int>((ref) => ref
    .watch(itemStockProvider)
    .fold(0, (sum, s) => sum + s.valuePaise));
