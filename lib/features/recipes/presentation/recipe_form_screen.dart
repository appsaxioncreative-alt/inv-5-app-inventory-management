import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/error_message.dart';
import '../../../core/utils/posting_guard.dart';
import '../../auth/data/auth_repository.dart';
import '../../business/data/business_repository.dart';
import '../../items/data/item_repository.dart';
import '../../items/domain/item.dart';
import '../data/recipe_repository.dart';
import '../domain/recipe.dart';

/// Create or edit a recipe: a name, the product it makes, and which items
/// it uses. Quantities are entered later, on the production page.
class RecipeFormScreen extends ConsumerStatefulWidget {
  const RecipeFormScreen({super.key, this.recipe});
  final Recipe? recipe;

  @override
  ConsumerState<RecipeFormScreen> createState() => _RecipeFormScreenState();
}

class _RecipeFormScreenState extends ConsumerState<RecipeFormScreen> {
  late final _name = TextEditingController(text: widget.recipe?.name);
  late String? _outputId = widget.recipe?.outputItemId;
  late final Set<String> _picked = {
    for (final i in widget.recipe?.ingredients ?? const <RecipeIngredient>[]) i.itemId,
  };
  late bool _active = widget.recipe?.active ?? true;
  bool _busy = false;
  String? _error;

  bool get _isEdit => widget.recipe != null;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save(List<Item> items) async {
    final bid = ref.read(businessIdProvider);
    final user = ref.read(authRepositoryProvider).currentUser;
    if (bid == null || user == null) return;

    final output = items.where((i) => i.id == _outputId).firstOrNull;
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Enter a recipe name.');
      return;
    }
    if (output == null) {
      setState(() => _error = 'Choose the product this recipe makes.');
      return;
    }
    final ingredients = [
      for (final i in items)
        if (_picked.contains(i.id))
          RecipeIngredient(itemId: i.id!, itemName: i.name, unit: i.unit),
    ];
    if (ingredients.isEmpty) {
      setState(() => _error = 'Select at least one ingredient.');
      return;
    }

    final recipe = Recipe(
      id: widget.recipe?.id,
      name: _name.text.trim(),
      outputItemId: output.id!,
      outputItemName: output.name,
      outputUnit: output.unit,
      ingredients: ingredients,
      active: _active,
    );

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      requireOnline(ref);
      final repo = ref.read(recipeRepositoryProvider);
      if (_isEdit) {
        await repo.update(bid, recipe);
      } else {
        await repo.create(bid, recipe, user.uid);
      }
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(itemsProvider).valueOrNull ?? const <Item>[];
    final finished =
    items.where((i) => i.kind == ItemKind.finished && (i.active || i.id == _outputId)).toList();
    final raw = items.where((i) => i.kind == ItemKind.raw && (i.active || _picked.contains(i.id))).toList();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'Edit recipe' : 'New recipe')),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: [
            _panel(
              icon: Icons.menu_book_outlined,
              title: 'Recipe',
              children: [
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Recipe name (e.g. Samosa)'),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _outputId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Makes (finished product)'),
                  items: [
                    for (final i in finished)
                      DropdownMenuItem(value: i.id, child: Text('${i.name} (${i.unit})')),
                  ],
                  onChanged: (v) => setState(() => _outputId = v),
                ),
                if (finished.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('Add a finished product first (More > Items, type "Finished product").'),
                  ),
                if (_isEdit)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Active'),
                    value: _active,
                    onChanged: (v) => setState(() => _active = v),
                  ),
              ],
            ),
            _panel(
              icon: Icons.inventory_2_outlined,
              title: 'Items used (${_picked.length})',
              children: [
                const Text('Tap to select. Quantities are entered each time you produce.'),
                const SizedBox(height: 12),
                if (raw.isEmpty)
                  const Text('Add raw materials first (More > Items).'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final i in raw)
                      FilterChip(
                        label: Text('${i.name} (${i.unit})'),
                        selected: _picked.contains(i.id),
                        onSelected: (v) => setState(() {
                          if (v) {
                            _picked.add(i.id!);
                          } else {
                            _picked.remove(i.id);
                          }
                        }),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
      // The save button stays visible however long the item list is.
      bottomNavigationBar: Material(
        color: scheme.surfaceContainer,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null) ...[
                  Text(_error!, style: TextStyle(color: scheme.error)),
                  const SizedBox(height: 8),
                ],
                FilledButton(
                  onPressed: _busy ? null : () => _save(items),
                  child: Text(_isEdit ? 'Save changes' : 'Create recipe'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Rounded, bordered section with a title.
  Widget _panel({
    required IconData icon,
    required String title,
    required List<Widget> children,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: theme.colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(icon, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(title,
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}