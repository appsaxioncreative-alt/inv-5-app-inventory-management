import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/error_message.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/posting_guard.dart';
import '../../auth/data/auth_repository.dart';
import '../../business/data/business_repository.dart';
import '../data/staff_repository.dart';
import '../domain/staff.dart';

class StaffListScreen extends ConsumerWidget {
  const StaffListScreen({super.key});

  void _openForm(BuildContext context, [Staff? staff]) => showDialog<void>(
    context: context,
    builder: (_) => _StaffDialog(staff: staff),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Staff')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(context),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add staff'),
      ),
      body: ref.watch(staffProvider).when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(errorMessage(e))),
        data: (list) {
          if (list.isEmpty) {
            return const Center(
                child: Text('No staff yet. Tap Add staff.'));
          }
          final active = list.where((s) => s.active).toList();
          final dailyWage =
          active.fold<int>(0, (sum, s) => sum + s.wagePaise);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              _Hero(
                icon: Icons.engineering_rounded,
                value: '${active.length}',
                label: 'active staff · '
                    '${Money.format(dailyWage)} total wages per day',
              ),
              for (final s in list)
                _PersonCard(
                  title: s.name,
                  subtitle: s.phone,
                  chips: [
                    _Chip('${Money.format(s.wagePaise)} / day',
                        scheme.primary),
                    _Chip(s.active ? 'Active' : 'Inactive',
                        s.active ? scheme.tertiary : scheme.error),
                  ],
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _openForm(context, s),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _StaffDialog extends ConsumerStatefulWidget {
  const _StaffDialog({this.staff});
  final Staff? staff;

  @override
  ConsumerState<_StaffDialog> createState() => _StaffDialogState();
}

class _StaffDialogState extends ConsumerState<_StaffDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.staff?.name);
  late final _phone = TextEditingController(text: widget.staff?.phone);
  late final _wage = TextEditingController(
    text: widget.staff == null
        ? ''
        : Money.format(widget.staff!.wagePaise, symbol: false),
  );
  late bool _active = widget.staff?.active ?? true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _wage.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final bid = ref.read(businessIdProvider);
    final user = ref.read(authRepositoryProvider).currentUser;
    if (bid == null || user == null) return;

    final staff = Staff(
      id: widget.staff?.id,
      name: _name.text.trim(),
      phone: _phone.text.trim(),
      wagePaise: Money.parseToPaise(_wage.text)!,
      active: _active,
    );

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      requireOnline(ref);
      final repo = ref.read(staffRepositoryProvider);
      if (staff.id == null) {
        await repo.create(bid, staff, user.uid);
      } else {
        await repo.update(bid, staff);
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  InputDecoration _field(String label, IconData icon) => InputDecoration(
    labelText: label,
    prefixIcon: Icon(icon),
    filled: true,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
  );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Icons.badge_outlined),
      title: Text(widget.staff == null ? 'New staff' : 'Edit staff'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: _field('Name', Icons.person_outline),
                validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: _field('Phone number', Icons.phone_outlined),
                validator: (v) =>
                RegExp(r'^\d{10}$').hasMatch((v ?? '').trim())
                    ? null
                    : 'Enter a 10-digit number',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _wage,
                keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
                decoration: _field('Wage per day', Icons.payments_outlined)
                    .copyWith(prefixText: '₹ '),
                validator: (v) {
                  final w = Money.parseToPaise(v ?? '');
                  return (w == null || w <= 0) ? 'Enter a valid wage' : null;
                },
              ),
              if (widget.staff != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Active'),
                  value: _active,
                  onChanged: (v) => setState(() => _active = v),
                ),
              if (_error != null)
                Text(_error!,
                    style:
                    TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Summary card at the top of the screen.
class _Hero extends StatelessWidget {
  const _Hero({required this.icon, required this.value, required this.label});
  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final on = scheme.onPrimaryContainer;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [scheme.primaryContainer, scheme.tertiaryContainer],
        ),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value,
                    style: theme.textTheme.displaySmall
                        ?.copyWith(color: on, fontWeight: FontWeight.w800)),
                Text(label, style: TextStyle(color: on)),
              ],
            ),
          ),
          Icon(icon, size: 48, color: on),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, this.color);
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: Theme.of(context)
            .textTheme
            .labelSmall
            ?.copyWith(color: color, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.title,
    required this.subtitle,
    required this.chips,
    this.trailing,
    this.onTap,
  });
  final String title;
  final String subtitle;
  final List<Widget> chips;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: scheme.secondaryContainer,
                foregroundColor: scheme.onSecondaryContainer,
                child: Text(
                  title.isEmpty ? '?' : title[0].toUpperCase(),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    Text(subtitle, style: theme.textTheme.bodySmall),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 4, children: chips),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      ),
    );
  }
}