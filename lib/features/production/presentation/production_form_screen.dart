import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/date_format.dart';
import '../../../core/utils/error_message.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/posting_guard.dart';
import '../../../core/utils/quantity.dart';
import '../../auth/data/auth_repository.dart';
import '../../business/data/business_repository.dart';
import '../../items/data/item_repository.dart';
import '../../items/domain/item.dart';
import '../../recipes/data/recipe_repository.dart';
import '../../recipes/domain/recipe.dart';
import '../../staff/domain/staff.dart';
import '../../staff/presentation/staff_select_screen.dart';
import '../../stock/data/stock_ops.dart';
import '../../stock/data/stock_repository.dart';
import '../../stock/presentation/batch_picker_dialog.dart';
import '../data/production_repository.dart';
import '../domain/production.dart';
import 'production_ui.dart';

/// One raw-material row on the production form.
class _Row {
  _Row(this.itemId, this.itemName, this.unit, {this.isOil = false, this.isGas = false});
  final String itemId;
  final String itemName;
  final String unit;
  final bool isOil;
  final bool isGas;
  final qty = TextEditingController();

  /// null = take from the oldest batches first; otherwise the user's picks.
  Map<String, int>? manual;
}

class ProductionFormScreen extends ConsumerStatefulWidget {
  const ProductionFormScreen({super.key});

  @override
  ConsumerState<ProductionFormScreen> createState() => _ProductionFormScreenState();
}

class _ProductionFormScreenState extends ConsumerState<ProductionFormScreen> {
  Recipe? _recipe;
  List<_Row> _rows = [];
  _Row? _oil;
  _Row? _gas;
  List<ProductionStaff> _staff = [];
  final _outputKg = TextEditingController();
  final _outputPcs = TextEditingController();
  final _waste = TextEditingController();
  String _wasteUnit = 'kg';
  final _notes = TextEditingController();
  DateTime _date = DateTime.now();
  bool _busy = false;
  String? _error;

  /// Rows removed from the form. Their controllers are disposed with the
  /// screen, not immediately, because their text fields are still on screen
  /// for the frame in which they are removed.
  final List<_Row> _retired = [];

  List<_Row> get _allRows => [
    ..._rows,
    if (_oil != null) _oil!,
    if (_gas != null) _gas!,
  ];

  @override
  void dispose() {
    for (final r in [..._allRows, ..._retired]) {
      r.qty.dispose();
    }
    _outputKg.dispose();
    _outputPcs.dispose();
    _waste.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _selectRecipe(Recipe r) {
    _retired.addAll(_rows);
    setState(() {
      _recipe = r;
      _wasteUnit = r.outputUnit == 'pcs' ? 'pcs' : 'kg';
      _rows = [
        for (final i in r.ingredients)
          if (i.itemId != _oil?.itemId && i.itemId != _gas?.itemId)
            _Row(i.itemId, i.itemName, i.unit),
      ];
      _error = null;
    });
  }

  /// If the item is already under "Used today", moves it out of that list and
  /// keeps the typed quantity, so it is never counted twice.
  _Row _takeRow(Item item, {bool isOil = false, bool isGas = false}) {
    final row =
    _Row(item.id!, item.name, item.unit, isOil: isOil, isGas: isGas);
    for (final old in _rows.where((x) => x.itemId == item.id)) {
      row.qty.text = old.qty.text;
      row.manual = old.manual;
      _retired.add(old);
    }
    _rows = _rows.where((x) => x.itemId != item.id).toList();
    return row;
  }

  void _selectOil(Item item) {
    setState(() {
      if (_oil != null) _retired.add(_oil!);
      _oil = _takeRow(item, isOil: true);
      _error = null;
    });
  }

  void _selectGas(Item item) {
    setState(() {
      if (_gas != null) _retired.add(_gas!);
      _gas = _takeRow(item, isGas: true);
      _error = null;
    });
  }

  Future<void> _chooseStaff() async {
    final picked = await Navigator.push<List<ProductionStaff>>(
      context,
      MaterialPageRoute(builder: (_) => StaffSelectScreen(initial: _staff)),
    );
    if (picked != null && mounted) setState(() => _staff = picked);
  }

  /// Works out which batches each typed quantity will come from.
  ({List<ProductionInput> inputs, Map<String, String> errors}) _plan(
      List<StockBatch> all) {
    final inputs = <ProductionInput>[];
    final errors = <String, String>{};
    final reserved = <String, int>{};

    for (final r in _allRows) {
      final text = r.qty.text.trim();
      if (text.isEmpty) continue; // not used today
      final q = Quantity.parseToMilli(text);
      if (q == null || q <= 0) {
        errors[r.itemId] = 'Enter a valid quantity';
        continue;
      }
      final batches = all.where((b) => b.itemId == r.itemId).toList();
      try {
        final allocs = r.manual != null
            ? allocateManual(batches, r.manual!, q,
            reserved: reserved, itemName: r.itemName)
            : allocateFifo(batches, q, reserved: reserved, itemName: r.itemName);
        reserved.addAll({
          for (final a in allocs) a.batchId: (reserved[a.batchId] ?? 0) + a.qtyMilli,
        });
        inputs.add(ProductionInput(
          itemId: r.itemId,
          itemName: r.itemName,
          unit: r.unit,
          qtyMilli: q,
          allocations: allocs,
          isOil: r.isOil,
          isGas: r.isGas,
        ));
      } on PostingException catch (e) {
        errors[r.itemId] = e.message;
      }
    }
    return (inputs: inputs, errors: errors);
  }

  Future<void> _chooseBatches(_Row row, List<StockBatch> all) async {
    final q = Quantity.parseToMilli(row.qty.text);
    if (q == null || q <= 0) {
      setState(() => _error = 'Enter the quantity of ${row.itemName} first.');
      return;
    }
    // Quantities already planned for OTHER rows that use the same batches.
    final others = <List<Allocation>>[];
    final plan = _plan(all);
    for (final i in plan.inputs) {
      if (i.itemId != row.itemId) others.add(i.allocations);
    }
    final picked = await showBatchPicker(
      context,
      itemName: row.itemName,
      unit: row.unit,
      batches: all.where((b) => b.itemId == row.itemId).toList(),
      requiredMilli: q,
      reserved: reservedOf(others),
      initial: row.manual,
    );
    if (picked != null) setState(() => row.manual = picked);
  }

  Future<void> _post(List<StockBatch> all) async {
    final bid = ref.read(businessIdProvider);
    final user = ref.read(authRepositoryProvider).currentUser;
    final recipe = _recipe;
    if (bid == null || user == null || recipe == null) return;

    final plan = _plan(all);
    final outKg = Quantity.parseToMilli(_outputKg.text);
    final outPcs = Quantity.parseToMilli(_outputPcs.text);
    final wasteQty = _waste.text.trim().isEmpty
        ? 0
        : Quantity.parseToMilli(_waste.text);

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      requireOnline(ref);
      if (plan.errors.isNotEmpty) {
        throw const PostingException('Fix the items marked in red.');
      }
      if (outKg == null || outKg <= 0 || outPcs == null || outPcs <= 0) {
        throw PostingException(
            'Enter ${recipe.outputItemName} made in both kg and pieces.');
      }
      if (wasteQty == null) {
        throw const PostingException('Enter a valid waste quantity.');
      }
      await ref.read(productionRepositoryProvider).post(
        bid,
        Production(
          recipeId: recipe.id!,
          recipeName: recipe.name,
          date: _date,
          inputs: plan.inputs,
          outputItemId: recipe.outputItemId,
          outputItemName: recipe.outputItemName,
          outputUnit: recipe.outputUnit,
          // Stock is counted in the product's own unit.
          outputQtyMilli: recipe.outputUnit == 'pcs' ? outPcs : outKg,
          outputKgMilli: outKg,
          outputPcsMilli: outPcs,
          wasteQtyMilli: wasteQty,
          wasteUnit: _wasteUnit,
          staff: _staff,
          notes: _notes.text.trim(),
        ),
        user.uid,
      );
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recipes = (ref.watch(recipesProvider).valueOrNull ?? const <Recipe>[])
        .where((r) => r.active)
        .toList();
    final items = ref.watch(itemsProvider).valueOrNull ?? const <Item>[];
    // Any active item except the product being made.
    final choices = items
        .where((i) => i.active && i.id != _recipe?.outputItemId)
        .toList();
    final oilChoices = choices.where((i) => i.id != _gas?.itemId).toList();
    final gasChoices = choices.where((i) => i.id != _oil?.itemId).toList();
    final all = ref.watch(stockBatchesProvider).valueOrNull ?? const <StockBatch>[];
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final plan = _plan(all);
    int sum(bool Function(ProductionInput) test) =>
        plan.inputs.where(test).fold(0, (s, i) => s + i.costPaise);
    final wages = _staff.fold(0, (s, x) => s + x.wagePaise);
    final parts = costPartsOf(
      context,
      materials: sum((i) => !i.isOil && !i.isGas),
      oil: sum((i) => i.isOil),
      gas: sum((i) => i.isGas),
      wages: wages,
    );
    final total = parts.fold(0, (s, c) => s + c.paise);
    final outQty = Quantity.parseToMilli(
        _recipe?.outputUnit == 'pcs' ? _outputPcs.text : _outputKg.text) ??
        0;

    return Scaffold(
      appBar: AppBar(title: const Text('New production')),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            _section(
              icon: Icons.receipt_long_outlined,
              color: parts[0].color,
              title: 'What are you making?',
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _recipe?.id,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Recipe'),
                  items: [
                    for (final r in recipes)
                      DropdownMenuItem(value: r.id, child: Text(r.name)),
                  ],
                  onChanged: (id) =>
                      _selectRecipe(recipes.firstWhere((r) => r.id == id)),
                ),
                if (recipes.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('Create a recipe first (More > Recipes).'),
                  ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today, size: 18),
                  label: Text(formatDate(_date)),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _date,
                      firstDate: DateTime(2000),
                      lastDate: DateTime.now().add(const Duration(days: 1)),
                    );
                    if (picked != null) setState(() => _date = picked);
                  },
                ),
              ],
            ),
            if (_recipe != null) ...[
              _section(
                icon: parts[0].icon,
                color: parts[0].color,
                title: 'Used today',
                children: [
                  const Text('Leave the quantity blank if an item was not used.'),
                  for (final r in _rows)
                    _rowCard(r, all, plan.errors[r.itemId], theme),
                ],
              ),
              _section(
                icon: parts[1].icon,
                color: parts[1].color,
                title: 'Oil used',
                children: [
                  _itemPicker('Oil item', _oil, oilChoices, _selectOil),
                  if (_oil != null)
                    _rowCard(_oil!, all, plan.errors[_oil!.itemId], theme),
                  if (choices.isEmpty)
                    const Text('No active items found. Add them in Profile > Items.'),
                ],
              ),
              _section(
                icon: parts[2].icon,
                color: parts[2].color,
                title: 'Gas used',
                children: [
                  _itemPicker('Gas item', _gas, gasChoices, _selectGas),
                  if (_gas != null)
                    _rowCard(_gas!, all, plan.errors[_gas!.itemId], theme),
                ],
              ),
              _section(
                icon: parts[3].icon,
                color: parts[3].color,
                title: 'Staff',
                children: [
                  for (final s in _staff)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: parts[3].color.withValues(alpha: 0.15),
                        foregroundColor: parts[3].color,
                        child: Text(s.name.isEmpty
                            ? '?'
                            : s.name.characters.first.toUpperCase()),
                      ),
                      title: Text(s.name),
                      trailing: Text(Money.format(s.wagePaise)),
                    ),
                  OutlinedButton.icon(
                    onPressed: _chooseStaff,
                    icon: const Icon(Icons.person_add_alt),
                    label: Text(_staff.isEmpty ? 'Select staff' : 'Change staff'),
                  ),
                ],
              ),
              _section(
                icon: Icons.check_circle_outline,
                color: parts[0].color,
                title: 'Produced',
                children: [
                  Text('${_recipe!.outputItemName} made'),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _outputKg,
                          onChanged: (_) => setState(() {}),
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                              labelText: 'Weight', suffixText: 'kg'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _outputPcs,
                          onChanged: (_) => setState(() {}),
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Pieces', suffixText: 'pcs'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _qtyWithUnit(
                    _waste,
                    'Waste (optional)',
                    _wasteUnit,
                        (u) => setState(() => _wasteUnit = u),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _notes,
                    decoration:
                    const InputDecoration(labelText: 'Notes (optional)'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      // Running total stays visible while filling the form.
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
                Row(
                  children: [
                    Text('Production cost', style: theme.textTheme.titleMedium),
                    const Spacer(),
                    Text(Money.format(total),
                        style: theme.textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800)),
                  ],
                ),
                if (outQty > 0)
                  Text(
                    '${Money.format((total * 1000 + outQty ~/ 2) ~/ outQty)} per ${_recipe?.outputUnit ?? ''}',
                    textAlign: TextAlign.end,
                  ),
                const SizedBox(height: 8),
                CostBar(parts: parts),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 14,
                  runSpacing: 4,
                  children: [
                    for (final c in parts)
                      if (c.paise > 0) CostTag(part: c),
                  ],
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed:
                  (_busy || _recipe == null) ? null : () => _post(all),
                  child: _busy
                      ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                      : const Text('Post production'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _section({
    required IconData icon,
    required Color color,
    required String title,
    required List<Widget> children,
  }) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: color.withValues(alpha: 0.15),
                child: Icon(icon, size: 20, color: color),
              ),
              const SizedBox(width: 12),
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
    );
  }

  Widget _qtyWithUnit(TextEditingController controller, String label,
      String unit, void Function(String) onUnit) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            onChanged: (_) => setState(() {}),
            keyboardType:
            TextInputType.numberWithOptions(decimal: unit == 'kg'),
            decoration: InputDecoration(labelText: label, suffixText: unit),
          ),
        ),
        const SizedBox(width: 12),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'kg', label: Text('kg')),
            ButtonSegment(value: 'pcs', label: Text('pcs')),
          ],
          selected: {unit},
          onSelectionChanged: (s) => onUnit(s.first),
        ),
      ],
    );
  }

  Widget _itemPicker(String label, _Row? selected, List<Item> choices,
      void Function(Item) onPick) {
    return DropdownButtonFormField<String>(
      key: ValueKey('$label-${selected?.itemId}'),
      initialValue: choices.any((i) => i.id == selected?.itemId)
          ? selected?.itemId
          : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final i in choices)
          DropdownMenuItem(value: i.id, child: Text(i.name)),
      ],
      onChanged: (id) => onPick(choices.firstWhere((i) => i.id == id)),
    );
  }

  Widget _rowCard(_Row r, List<StockBatch> all, String? error, ThemeData theme) {
    final batches = all.where((b) => b.itemId == r.itemId);
    final available = batches.fold(0, (s, b) => s + b.remainingQtyMilli);
    return Card(
      key: ValueKey(r),
      elevation: 0,
      margin: const EdgeInsets.only(top: 10),
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.itemName, style: theme.textTheme.titleSmall),
                      Text('In stock: ${Quantity.format(available)} ${r.unit}',
                          style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Not used today',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => setState(() {
                    _retired.add(r);
                    if (r.isOil) {
                      _oil = null;
                    } else if (r.isGas) {
                      _gas = null;
                    } else {
                      _rows = _rows.where((x) => x != r).toList();
                    }
                  }),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: r.qty,
                    onChanged: (_) => setState(() => r.manual = null),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Quantity used',
                      suffixText: r.unit,
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton(
                  onPressed: () => _chooseBatches(r, all),
                  child: Text(r.manual == null
                      ? 'Oldest first'
                      : 'Custom (${r.manual!.length} batch${r.manual!.length == 1 ? '' : 'es'})'),
                ),
              ],
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(error, style: TextStyle(color: theme.colorScheme.error)),
              ),
          ],
        ),
      ),
    );
  }
}