import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/error_message.dart';
import '../../../core/utils/money.dart';
import '../data/staff_repository.dart';
import '../domain/staff.dart';

/// Pick who worked on a production. Returns a `List<ProductionStaff>`.
class StaffSelectScreen extends ConsumerStatefulWidget {
  const StaffSelectScreen({super.key, this.initial = const []});
  final List<ProductionStaff> initial;

  @override
  ConsumerState<StaffSelectScreen> createState() => _StaffSelectScreenState();
}

class _StaffSelectScreenState extends ConsumerState<StaffSelectScreen> {
  late final Map<String, ProductionStaff> _picked = {
    for (final s in widget.initial) s.staffId: s,
  };

  /// Text typed in the wage fields, by staff id.
  late final Map<String, String> _wages = {
    for (final s in widget.initial)
      s.staffId: Money.format(s.wagePaise, symbol: false),
  };
  String? _error;

  void _done() {
    final result = <ProductionStaff>[];
    for (final s in _picked.values) {
      final text = _wages[s.staffId];
      final wage = text == null ? s.wagePaise : Money.parseToPaise(text);
      if (wage == null || wage < 0) {
        setState(() => _error = 'Check the wage for ${s.name}.');
        return;
      }
      result.add(ProductionStaff(
          staffId: s.staffId, name: s.name, wagePaise: wage));
    }
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Select staff')),
      body: ref.watch(staffProvider).when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(errorMessage(e))),
        data: (all) {
          final list = all
              .where((s) => s.active || _picked.containsKey(s.id))
              .toList();
          if (list.isEmpty) {
            return const Center(
                child: Text('Add staff from the Staff page first.'));
          }
          return ListView(
            children: [
              for (final s in list) ...[
                CheckboxListTile(
                  title: Text(s.name),
                  subtitle: Text(s.phone),
                  value: _picked.containsKey(s.id),
                  onChanged: (v) => setState(() {
                    if (v == true) {
                      _picked[s.id!] = ProductionStaff(
                          staffId: s.id!,
                          name: s.name,
                          wagePaise: s.wagePaise);
                    } else {
                      _picked.remove(s.id);
                      _wages.remove(s.id);
                    }
                  }),
                ),
                if (_picked.containsKey(s.id))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: TextFormField(
                      key: ValueKey(s.id),
                      initialValue: _wages[s.id] ??
                          Money.format(_picked[s.id]!.wagePaise,
                              symbol: false),
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Wage for this production',
                        prefixText: '₹ ',
                      ),
                      onChanged: (v) => _wages[s.id!] = v,
                    ),
                  ),
              ],
            ],
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_error != null)
                Text(_error!,
                    style:
                    TextStyle(color: Theme.of(context).colorScheme.error)),
              FilledButton(onPressed: _done, child: const Text('Done')),
            ],
          ),
        ),
      ),
    );
  }
}