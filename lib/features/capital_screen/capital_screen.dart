import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/utils/error_message.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/posting_guard.dart';

import '../auth/data/auth_repository.dart';
import '../business/data/business_repository.dart';
import '../business/domain/permissions.dart';
import '../purchases/presentation/purchases_ui.dart';

/// All capital entries. Contributions are positive, withdrawals negative.
final _capitalEntriesProvider =
StreamProvider.autoDispose<List<_Entry>>((ref) {
  return FirebaseFirestore.instance
      .collection(FirestorePaths.capitalEntries)
      .snapshots()
      .map((s) {
    final list = [for (final d in s.docs) _Entry.fromMap(d.data())];
    list.sort((a, b) => b.date.compareTo(a.date));
    return list;
  });
});

class _Entry {
  _Entry.fromMap(Map<String, dynamic> d)
      : partnerId = d['partnerId'] as String? ?? '',
        partnerName = d['partnerName'] as String? ?? '',
        amountPaise = (d['amountPaise'] as num?)?.toInt() ?? 0,
        date = (d['date'] as Timestamp?)?.toDate() ?? DateTime.now(),
        refNumber = d['refNumber'] as String? ?? '',
        note = d['note'] as String? ?? '',
        active = d['status'] == 'active';

  final String partnerId;
  final String partnerName;
  final int amountPaise;
  final DateTime date;
  final String refNumber;
  final String note;
  final bool active;

  bool get isWithdrawal => amountPaise < 0;
}

/// Money the logged-in user can withdraw.
typedef _Source = ({String id, String name, int availablePaise});

typedef _Request = ({_Source source, int amountPaise, String note});

Color _green(BuildContext c) => Theme.of(c).brightness == Brightness.dark
    ? Colors.green.shade300
    : Colors.green.shade700;

Color _red(BuildContext c) => Theme.of(c).brightness == Brightness.dark
    ? Colors.red.shade300
    : Colors.red.shade700;

/// Saves a withdrawal in one transaction, so the same money cannot be taken
/// twice. A user can withdraw only their own capital.
Future<void> _withdraw(_Request r, String uid) async {
  if (r.source.id != uid) {
    throw const PostingException('You can withdraw only your own capital.');
  }
  final db = FirebaseFirestore.instance;
  final partnerRef = db.collection(FirestorePaths.partners).doc(uid);
  final entryRef = db.collection(FirestorePaths.capitalEntries).doc();

  await db.runTransaction((tx) async {
    final snap = await tx.get(partnerRef);
    final available = (snap.data()?['capitalPaise'] as num?)?.toInt() ?? 0;
    if (r.amountPaise > available) {
      throw PostingException('Only ${Money.format(available)} is available.');
    }

    final now = FieldValue.serverTimestamp();
    tx.update(partnerRef, {'capitalPaise': available - r.amountPaise});
    tx.set(entryRef, {
      'partnerId': uid,
      'partnerName': r.source.name,
      'amountPaise': -r.amountPaise,
      'date': Timestamp.now(),
      'refType': 'withdrawal',
      'refId': entryRef.id,
      'refNumber': '',
      'note': r.note,
      'status': 'active',
      'createdAt': now,
      'createdBy': uid,
    });
    tx.set(db.collection(FirestorePaths.auditLogs).doc(), {
      'action': 'capital.withdraw',
      'refType': 'withdrawal',
      'refId': entryRef.id,
      'amountPaise': r.amountPaise,
      'by': uid,
      'at': now,
    });
  });
}

class CapitalScreen extends ConsumerWidget {
  const CapitalScreen({super.key});

  Future<void> _openWithdraw(
      BuildContext context, WidgetRef ref, List<_Source> sources) async {
    final request = await showDialog<_Request>(
      context: context,
      builder: (_) => _WithdrawDialog(sources: sources),
    );
    if (request == null || !context.mounted) return;
    final user = ref.read(authRepositoryProvider).currentUser;
    if (user == null) return;
    try {
      requireOnline(ref);
      await _withdraw(request, user.uid);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final business = ref.watch(activeBusinessProvider).valueOrNull;
    final entries = ref.watch(_capitalEntriesProvider);
    final role = ref.watch(currentRoleProvider).valueOrNull;
    final uid = ref.watch(authRepositoryProvider).currentUser?.uid;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onHero = scheme.onPrimaryContainer;

    if (business == null || !entries.hasValue) {
      return Scaffold(
        appBar: AppBar(title: const Text('Capital')),
        body: Center(
          child: entries.hasError
              ? Text('Could not load capital.\n${entries.error}')
              : const CircularProgressIndicator(),
        ),
      );
    }

    final list = entries.requireValue;
    final active = list.where((e) => e.active).toList();
    final opening = business.openingCapitalPaise;
    final added = active
        .where((e) => !e.isWithdrawal)
        .fold<int>(0, (s, e) => s + e.amountPaise);
    final withdrawn = active
        .where((e) => e.isWithdrawal)
        .fold<int>(0, (s, e) => s - e.amountPaise);

    final names = <String, String>{};
    final balances = <String, int>{};
    for (final e in active.where((e) => e.partnerId.isNotEmpty)) {
      names[e.partnerId] = e.partnerName;
      balances[e.partnerId] = (balances[e.partnerId] ?? 0) + e.amountPaise;
    }
    // Only the logged-in user's own balance.
    final myBalance = balances[uid] ?? 0;
    final sources = <_Source>[
      if (uid != null && myBalance > 0)
        (id: uid, name: names[uid]!, availablePaise: myBalance),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Capital')),
      floatingActionButton: role.isAccountant && sources.isNotEmpty
          ? FloatingActionButton.extended(
        backgroundColor: _red(context),
        foregroundColor: scheme.surface,
        onPressed: () => _openWithdraw(context, ref, sources),
        icon: const Icon(Icons.arrow_upward),
        label: const Text('Withdraw'),
      )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Total capital', style: TextStyle(color: onHero)),
                FittedBox(
                  child: Text(
                    Money.format(opening + added - withdrawn),
                    style: theme.textTheme.displaySmall?.copyWith(
                        color: onHero, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
          PurchasePanel(
            title: 'How it is made up',
            icon: Icons.account_balance_wallet_outlined,
            children: [
              _amountRow(context, 'Initial capital', opening, null),
              _amountRow(context, 'Added later', added, _green(context)),
              _amountRow(context, 'Withdrawn', withdrawn, _red(context)),
            ],
          ),
          if (balances.isNotEmpty)
            PurchasePanel(
              title: 'By person',
              icon: Icons.people_outline,
              children: [
                for (final b in balances.entries)
                  _amountRow(context, names[b.key]!, b.value,
                      b.value < 0 ? _red(context) : null),
              ],
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
            child: Text('History', style: theme.textTheme.titleMedium),
          ),
          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.all(4),
              child: Text('No contributions or withdrawals yet.'),
            ),
          for (final e in list) _card(context, e),
        ],
      ),
    );
  }

  Widget _amountRow(
      BuildContext context, String label, int paise, Color? color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(
            Money.format(paise),
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(color: color, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _card(BuildContext context, _Entry e) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = !e.active
        ? scheme.outline
        : e.isWithdrawal
        ? _red(context)
        : _green(context);
    final kind = e.isWithdrawal ? 'Withdrawal' : 'Contribution';

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.14),
              foregroundColor: color,
              child: Icon(
                  e.isWithdrawal ? Icons.arrow_upward : Icons.arrow_downward),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.partnerName,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  Text(
                    '${formatDate(e.date)}'
                        '${e.refNumber.isEmpty ? '' : ', ${e.refNumber}'}'
                        '${e.note.isEmpty ? '' : ', ${e.note}'}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${e.isWithdrawal ? '−' : '+'} '
                      '${Money.format(e.amountPaise.abs())}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w800,
                    decoration: e.active ? null : TextDecoration.lineThrough,
                  ),
                ),
                Text(e.active ? kind : 'Cancelled',
                    style:
                    theme.textTheme.labelMedium?.copyWith(color: color)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WithdrawDialog extends StatefulWidget {
  const _WithdrawDialog({required this.sources});
  final List<_Source> sources;

  @override
  State<_WithdrawDialog> createState() => _WithdrawDialogState();
}

class _WithdrawDialogState extends State<_WithdrawDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  late _Source _source = widget.sources.first;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Withdraw capital'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<_Source>(
                initialValue: _source,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'From'),
                items: [
                  for (final s in widget.sources)
                    DropdownMenuItem(value: s, child: Text(s.name)),
                ],
                onChanged: (v) => setState(() => _source = v ?? _source),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amount,
                keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Amount',
                  prefixText: '₹ ',
                  helperText:
                  'Available ${Money.format(_source.availablePaise)}',
                ),
                validator: (v) {
                  final paise = Money.parseToPaise(v ?? '');
                  if (paise == null || paise <= 0) return 'Enter an amount';
                  if (paise > _source.availablePaise) {
                    return 'More than available';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _note,
                decoration:
                const InputDecoration(labelText: 'Reason (optional)'),
              ),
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
          style: FilledButton.styleFrom(
            backgroundColor: _red(context),
            foregroundColor: Theme.of(context).colorScheme.surface,
          ),
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop<_Request>(context, (
            source: _source,
            amountPaise: Money.parseToPaise(_amount.text)!,
            note: _note.text.trim(),
            ));
          },
          child: const Text('Withdraw'),
        ),
      ],
    );
  }
}