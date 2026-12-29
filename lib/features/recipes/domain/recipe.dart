import 'package:cloud_firestore/cloud_firestore.dart';

class RecipeIngredient {
  const RecipeIngredient({
    required this.itemId,
    required this.itemName,
    required this.unit,
  });

  final String itemId;
  final String itemName;
  final String unit;

  Map<String, dynamic> toMap() =>
      {'itemId': itemId, 'itemName': itemName, 'unit': unit};

  factory RecipeIngredient.fromMap(Map<String, dynamic> m) => RecipeIngredient(
        itemId: m['itemId'] as String? ?? '',
        itemName: m['itemName'] as String? ?? '',
        unit: m['unit'] as String? ?? '',
      );
}

/// A recipe is only a list of the items used and the product it makes.
/// Quantities are NOT stored: they are typed in on each production run,
/// because they differ from day to day.
class Recipe {
  const Recipe({
    this.id,
    required this.name,
    required this.outputItemId,
    required this.outputItemName,
    required this.outputUnit,
    required this.ingredients,
    this.active = true,
  });

  final String? id;
  final String name;
  final String outputItemId;
  final String outputItemName;
  final String outputUnit;
  final List<RecipeIngredient> ingredients;
  final bool active;

  factory Recipe.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data()!;
    return Recipe(
      id: doc.id,
      name: d['name'] as String? ?? '',
      outputItemId: d['outputItemId'] as String? ?? '',
      outputItemName: d['outputItemName'] as String? ?? '',
      outputUnit: d['outputUnit'] as String? ?? '',
      ingredients: [
        for (final i in (d['ingredients'] as List? ?? const []))
          RecipeIngredient.fromMap(Map<String, dynamic>.from(i as Map)),
      ],
      active: d['active'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'outputItemId': outputItemId,
        'outputItemName': outputItemName,
        'outputUnit': outputUnit,
        'ingredients': [for (final i in ingredients) i.toMap()],
        'active': active,
      };
}
