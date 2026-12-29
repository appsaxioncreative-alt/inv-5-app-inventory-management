class Staff {
  const Staff({
    this.id,
    required this.name,
    required this.phone,
    required this.wagePaise,
    this.active = true,
  });

  final String? id;
  final String name;
  final String phone;

  /// Wage for one day.
  final int wagePaise;
  final bool active;

  Map<String, dynamic> toMap() => {
    'name': name,
    'phone': phone,
    'wagePaise': wagePaise,
    'active': active,
  };

  factory Staff.fromMap(String id, Map<String, dynamic> m) => Staff(
    id: id,
    name: m['name'] as String? ?? '',
    phone: m['phone'] as String? ?? '',
    wagePaise: (m['wagePaise'] as num?)?.toInt() ?? 0,
    active: m['active'] as bool? ?? true,
  );
}

/// A staff member's wage charged to one production. Name and amount are copied
/// so later wage changes do not alter old records.
class ProductionStaff {
  const ProductionStaff({
    required this.staffId,
    required this.name,
    required this.wagePaise,
  });

  final String staffId;
  final String name;
  final int wagePaise;

  Map<String, dynamic> toMap() =>
      {'staffId': staffId, 'name': name, 'wagePaise': wagePaise};

  factory ProductionStaff.fromMap(Map<String, dynamic> m) => ProductionStaff(
    staffId: m['staffId'] as String? ?? '',
    name: m['name'] as String? ?? '',
    wagePaise: (m['wagePaise'] as num?)?.toInt() ?? 0,
  );
}