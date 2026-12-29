import 'package:cloud_firestore/cloud_firestore.dart';

class ItemKind {
  ItemKind._();
  static const raw = 'raw';
  static const finished = 'finished';
  static String label(String kind) =>
      kind == finished ? 'Finished product' : 'Raw material';
}

const itemUnits = ['kg', 'g', 'litre', 'ml', 'pcs', 'packet', 'box', 'dozen'];

/// GST slabs in basis points (18% = 1800).
const gstSlabsBp = [0, 500, 1200, 1800, 2800, 4000];

String gstRateLabel(int bp) =>
    bp % 100 == 0 ? '${bp ~/ 100}%' : '${(bp / 100).toStringAsFixed(2)}%';

class Item {
  const Item({
    this.id,
    required this.name,
    this.kind = ItemKind.raw,
    this.unit = 'kg',
    this.hsnCode = '',
    this.gstRateBp = 0,
    this.sellingPricePaise = 0,
    this.active = true,
    this.taxType = 'taxable',
  });

  /// Default selling price per unit (finished products). Editable on each bill.
  final int sellingPricePaise;
  final String? id;
  final String name;
  final String kind;
  final String unit;

  /// HSN/SAC code, kept from day one because GST returns need it.
  final String hsnCode;
  final int gstRateBp;
  final bool active;
  /// taxable | exempt | nil | nongst
  final String taxType;

  factory Item.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data()!;
    return Item(
      id: doc.id,
      name: d['name'] as String? ?? '',
      kind: d['kind'] as String? ?? ItemKind.raw,
      unit: d['unit'] as String? ?? 'kg',
      hsnCode: d['hsnCode'] as String? ?? '',
      gstRateBp: (d['gstRateBp'] as num?)?.toInt() ?? 0,
      sellingPricePaise: (d['sellingPricePaise'] as num?)?.toInt() ?? 0,
      active: d['active'] as bool? ?? true,
      taxType: d['taxType'] as String? ?? 'taxable',
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'kind': kind,
        'unit': unit,
        'hsnCode': hsnCode,
        'gstRateBp': gstRateBp,
        'sellingPricePaise': sellingPricePaise,
        'active': active,
        'taxType': taxType,
      };
}
