import 'package:cloud_firestore/cloud_firestore.dart';

import '../../staff/domain/staff.dart';
import '../../stock/data/stock_ops.dart';

/// The only units allowed for stock output and waste.
const productionUnits = ['kg', 'pcs'];

/// One raw material used in a production run, with the exact batches taken.
class ProductionInput {
  const ProductionInput({
    required this.itemId,
    required this.itemName,
    required this.unit,
    required this.qtyMilli,
    required this.allocations,
    this.isOil = false,
    this.isGas = false,
  });

  final String itemId;
  final String itemName;
  final String unit;
  final int qtyMilli;
  final List<Allocation> allocations;

  /// Entered in the "Oil used" section.
  final bool isOil;

  /// Entered in the "Gas used" section.
  final bool isGas;

  int get costPaise => allocationsCost(allocations);

  Map<String, dynamic> toMap() => {
    'itemId': itemId,
    'itemName': itemName,
    'unit': unit,
    'qtyMilli': qtyMilli,
    'costPaise': costPaise,
    'isOil': isOil,
    'isGas': isGas,
    'allocations': [for (final a in allocations) a.toMap()],
  };

  factory ProductionInput.fromMap(Map<String, dynamic> m) => ProductionInput(
    itemId: m['itemId'] as String? ?? '',
    itemName: m['itemName'] as String? ?? '',
    unit: m['unit'] as String? ?? '',
    qtyMilli: (m['qtyMilli'] as num?)?.toInt() ?? 0,
    isOil: m['isOil'] as bool? ?? false,
    isGas: m['isGas'] as bool? ?? false,
    allocations: [
      for (final a in (m['allocations'] as List? ?? const []))
        Allocation.fromMap(Map<String, dynamic>.from(a as Map)),
    ],
  );

  StockUse toUse() => StockUse(itemId, itemName, allocations);
}

class Production {
  const Production({
    this.id,
    this.number = '',
    this.status = 'posted',
    required this.recipeId,
    required this.recipeName,
    required this.date,
    required this.inputs,
    required this.outputItemId,
    required this.outputItemName,
    required this.outputUnit,
    required this.outputQtyMilli,
    required this.outputKgMilli,
    required this.outputPcsMilli,
    this.wasteQtyMilli = 0,
    this.wasteUnit = 'kg',
    this.staff = const [],
    this.finishedBatchId = '',
    this.notes = '',
    this.createdAt,
  });

  final String? id;
  final String number;
  final String status;
  final String recipeId;

  /// Copied at production time, so later recipe edits never change history.
  final String recipeName;
  final DateTime date;
  final List<ProductionInput> inputs;
  final String outputItemId;
  final String outputItemName;
  final String outputUnit;
  /// Stock quantity, in [outputUnit] (the kg or pieces figure below).
  final int outputQtyMilli;

  /// The same output measured both ways, e.g. 10 kg and 40 pieces.
  final int outputKgMilli;
  final int outputPcsMilli;

  /// Recorded only; waste is never added to stock.
  final int wasteQtyMilli;
  final String wasteUnit;

  /// Who worked, and the wage charged to this run.
  final List<ProductionStaff> staff;
  final String finishedBatchId;
  final String notes;
  final DateTime? createdAt;

  bool get isPosted => status == 'posted';
  bool get isReversed => status == 'reversed';

  /// Cost of all stock batches used, including oil and gas.
  int get materialCostPaise => inputs.fold(0, (s, i) => s + i.costPaise);

  /// Part of [materialCostPaise] that is oil.
  int get oilCostPaise =>
      inputs.where((i) => i.isOil).fold(0, (s, i) => s + i.costPaise);

  /// Part of [materialCostPaise] that is gas.
  int get gasCostPaise =>
      inputs.where((i) => i.isGas).fold(0, (s, i) => s + i.costPaise);

  int get labourCostPaise => staff.fold(0, (s, x) => s + x.wagePaise);

  /// Full production cost: materials (with oil and gas) + wages.
  int get totalCostPaise => materialCostPaise + labourCostPaise;

  /// Cost per unit of the finished product (becomes the finished batch cost).
  int get unitCostPaise => outputQtyMilli == 0
      ? 0
      : (totalCostPaise * 1000 + outputQtyMilli ~/ 2) ~/ outputQtyMilli;

  Map<String, dynamic> toMap() => {
    'recipeId': recipeId,
    'recipeName': recipeName,
    'date': Timestamp.fromDate(date),
    'inputs': [for (final i in inputs) i.toMap()],
    'outputItemId': outputItemId,
    'outputItemName': outputItemName,
    'outputUnit': outputUnit,
    'outputQtyMilli': outputQtyMilli,
    'outputKgMilli': outputKgMilli,
    'outputPcsMilli': outputPcsMilli,
    'wasteQtyMilli': wasteQtyMilli,
    'wasteUnit': wasteUnit,
    'staff': [for (final s in staff) s.toMap()],
    'materialCostPaise': materialCostPaise,
    'oilCostPaise': oilCostPaise,
    'gasCostPaise': gasCostPaise,
    'labourCostPaise': labourCostPaise,
    'totalCostPaise': totalCostPaise,
    'notes': notes,
  };

  factory Production.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data()!;
    return Production(
      id: doc.id,
      number: d['number'] as String? ?? '',
      status: d['status'] as String? ?? 'posted',
      recipeId: d['recipeId'] as String? ?? '',
      recipeName: d['recipeName'] as String? ?? '',
      date: (d['date'] as Timestamp?)?.toDate() ?? DateTime.now(),
      inputs: [
        for (final i in (d['inputs'] as List? ?? const []))
          ProductionInput.fromMap(Map<String, dynamic>.from(i as Map)),
      ],
      outputItemId: d['outputItemId'] as String? ?? '',
      outputItemName: d['outputItemName'] as String? ?? '',
      outputUnit: d['outputUnit'] as String? ?? '',
      outputQtyMilli: (d['outputQtyMilli'] as num?)?.toInt() ?? 0,
      // Older records have only one figure, in their own unit.
      outputKgMilli: (d['outputKgMilli'] as num?)?.toInt() ??
          (d['outputUnit'] == 'kg'
              ? (d['outputQtyMilli'] as num?)?.toInt() ?? 0
              : 0),
      outputPcsMilli: (d['outputPcsMilli'] as num?)?.toInt() ??
          (d['outputUnit'] == 'pcs'
              ? (d['outputQtyMilli'] as num?)?.toInt() ?? 0
              : 0),
      wasteQtyMilli: (d['wasteQtyMilli'] as num?)?.toInt() ?? 0,
      wasteUnit: d['wasteUnit'] as String? ?? 'kg',
      staff: [
        for (final s in (d['staff'] as List? ?? const []))
          ProductionStaff.fromMap(Map<String, dynamic>.from(s as Map)),
      ],
      finishedBatchId: d['finishedBatchId'] as String? ?? '',
      notes: d['notes'] as String? ?? '',
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}