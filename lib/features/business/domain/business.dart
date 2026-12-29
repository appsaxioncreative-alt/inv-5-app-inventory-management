import 'package:cloud_firestore/cloud_firestore.dart';

class Business {
  const Business({
    required this.id,
    required this.name,
    required this.ownerUid,
    required this.address,
    required this.gstin,
    required this.stateCode,
    required this.financialYearStartMonth,
    required this.currency,
    required this.openingCapitalPaise,
    this.createdAt,
  });

  final String id;
  final String name;
  final String ownerUid;
  final String address;

  /// Empty string when the business is not GST registered.
  final String gstin;

  /// Two-digit GST state code (first two digits of GSTIN), used for
  /// CGST/SGST vs IGST decisions. Empty if not registered.
  final String stateCode;

  /// 4 = April (Indian financial year, April to March).
  final int financialYearStartMonth;
  final String currency;
  final int openingCapitalPaise;
  final DateTime? createdAt;

  bool get isGstRegistered => gstin.isNotEmpty;

  factory Business.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data()!;
    return Business(
      id: doc.id,
      name: d['name'] as String? ?? '',
      ownerUid: d['ownerUid'] as String? ?? '',
      address: d['address'] as String? ?? '',
      gstin: d['gstin'] as String? ?? '',
      stateCode: d['stateCode'] as String? ?? '',
      financialYearStartMonth: (d['financialYearStartMonth'] as num?)?.toInt() ?? 4,
      currency: d['currency'] as String? ?? 'INR',
      openingCapitalPaise: (d['openingCapitalPaise'] as num?)?.toInt() ?? 0,
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}

final _gstinPattern =
    RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$');

/// Format check only. It does not verify the GSTIN with the GST portal or
/// the checksum character.
bool isValidGstinFormat(String gstin) => _gstinPattern.hasMatch(gstin);
