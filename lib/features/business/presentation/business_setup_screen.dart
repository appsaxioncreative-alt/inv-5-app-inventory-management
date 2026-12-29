import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/error_message.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/posting_guard.dart';
import '../../auth/data/auth_repository.dart';
import '../data/business_repository.dart';
import '../domain/business.dart';

class BusinessSetupScreen extends ConsumerStatefulWidget {
  const BusinessSetupScreen({super.key});

  @override
  ConsumerState<BusinessSetupScreen> createState() =>
      _BusinessSetupScreenState();
}

class _BusinessSetupScreenState extends ConsumerState<BusinessSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _gstin = TextEditingController();
  final _capital = TextEditingController(text: '0');
  int _fyStartMonth = 4; // April
  bool _busy = false;
  String? _error;

  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _gstin.dispose();
    _capital.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final user = ref.read(authRepositoryProvider).currentUser;
    if (user == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      requireOnline(ref);
      await ref.read(businessRepositoryProvider).createBusiness(
            uid: user.uid,
            email: user.email ?? '',
            name: _name.text.trim(),
            address: _address.text.trim(),
            gstin: _gstin.text.trim().toUpperCase(),
            financialYearStartMonth: _fyStartMonth,
            openingCapitalPaise: Money.parseToPaise(_capital.text) ?? 0,
          );
      // The router moves to /home once activeBusinessId is set.
    } on OfflineException catch (e) {
      setState(() => _error = e.toString());
    } catch (e) {
      setState(() => _error = 'Could not create the business: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _accept(Invite invite) async {
    final user = ref.read(authRepositoryProvider).currentUser;
    if (user == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      requireOnline(ref);
      await ref.read(businessRepositoryProvider).acceptInvite(
            uid: user.uid,
            email: user.email ?? '',
            invite: invite,
          );
      // The router moves to /home once activeBusinessId is set.
    } catch (e) {
      setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Cards for any invites sent to this (verified) email address.
  List<Widget> _inviteCards() {
    final invites = ref.watch(myInvitesProvider).valueOrNull ?? const [];
    if (invites.isEmpty) return const [];
    return [
      for (final i in invites)
        Card(
          child: ListTile(
            leading: const Icon(Icons.mail_outline),
            title: Text('Join ${i.businessName}'),
            subtitle: Text('Role: ${i.role}'),
            trailing: FilledButton(
              onPressed: _busy ? null : () => _accept(i),
              child: const Text('Join'),
            ),
          ),
        ),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text('Or set up a new business of your own:'),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Set up your business'),
        actions: [
          TextButton(
            onPressed: () => ref.read(authRepositoryProvider).signOut(),
            child: const Text('Sign out'),
          ),
        ],
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              ..._inviteCards(),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Business name'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _address,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Address'),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _gstin,
                textCapitalization: TextCapitalization.characters,
                maxLength: 15,
                decoration: const InputDecoration(
                  labelText: 'GSTIN (leave empty if not registered)',
                ),
                validator: (v) {
                  final value = (v ?? '').trim().toUpperCase();
                  if (value.isEmpty) return null;
                  return isValidGstinFormat(value)
                      ? null
                      : 'Invalid GSTIN format';
                },
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<int>(
                initialValue: _fyStartMonth,
                decoration:
                    const InputDecoration(labelText: 'Financial year starts in'),
                items: [
                  for (var i = 0; i < 12; i++)
                    DropdownMenuItem(value: i + 1, child: Text(_months[i])),
                ],
                onChanged: (v) => setState(() => _fyStartMonth = v ?? 4),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _capital,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Opening capital',
                  prefixText: '₹ ',
                ),
                validator: (v) =>
                    Money.parseToPaise(v ?? '') == null ? 'Enter a valid amount' : null,
              ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: _busy
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Create business'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
