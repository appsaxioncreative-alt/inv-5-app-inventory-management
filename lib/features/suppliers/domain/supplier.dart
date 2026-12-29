import 'package:cloud_firestore/cloud_firestore.dart';

class Supplier {
  const Supplier({
    this.id,
    required this.name,
    this.gstin = '',
    this.stateCode = '',
    this.phone = '',
    this.address = '',
    this.balancePaise = 0,
    this.active = true,
  });

  final String? id;
  final String name;
  final String gstin;

  /// Two-digit GST state code; decides CGST+SGST vs IGST on purchases.
  final String stateCode;
  final String phone;
  final String address;

  /// Amount we owe this supplier (positive) or they owe us (negative).
  /// Maintained by purchase posting; never edited by hand.
  final int balancePaise;
  final bool active;

  factory Supplier.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data()!;
    return Supplier(
      id: doc.id,
      name: d['name'] as String? ?? '',
      gstin: d['gstin'] as String? ?? '',
      stateCode: d['stateCode'] as String? ?? '',
      phone: d['phone'] as String? ?? '',
      address: d['address'] as String? ?? '',
      balancePaise: (d['balancePaise'] as num?)?.toInt() ?? 0,
      active: d['active'] as bool? ?? true,
    );
  }

  /// Editable fields only (balance is excluded on purpose).
  Map<String, dynamic> toEditableMap() => {
        'name': name,
        'gstin': gstin,
        'stateCode': stateCode,
        'phone': phone,
        'address': address,
        'active': active,
      };
}
