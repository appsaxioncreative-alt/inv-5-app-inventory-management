import 'package:cloud_firestore/cloud_firestore.dart';

class Customer {
  const Customer({
    this.id,
    required this.name,
    this.businessName = '',
    this.phone = '',
    this.gstNo = '',
    this.email = '',
    this.address = '',
    this.notes = '',
    this.active = true,
  });

  final String? id;
  final String name;
  final String businessName;
  final String phone;
  final String gstNo;
  final String email;
  final String address;
  final String notes;
  final bool active;

  factory Customer.fromDoc(
      DocumentSnapshot<Map<String, dynamic>> doc,
      ) {
    final d = doc.data() ?? {};

    return Customer(
      id: doc.id,
      name: d['name'] as String? ?? '',
      businessName: d['businessName'] as String? ?? '',
      phone: d['phone'] as String? ?? '',
      gstNo: d['gstNo'] as String? ?? '',
      email: d['email'] as String? ?? '',
      address: d['address'] as String? ?? '',
      notes: d['notes'] as String? ?? '',
      active: d['active'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toMap() => {
    'name': name.trim(),
    'businessName': businessName.trim(),
    'phone': phone.trim(),
    'gstNo': gstNo.trim().toUpperCase(),
    'email': email.trim(),
    'address': address.trim(),
    'notes': notes.trim(),
    'active': active,
  };
}