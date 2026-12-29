import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../../core/utils/error_message.dart';
import '../../../core/utils/posting_guard.dart';
import '../../auth/data/auth_repository.dart';
import '../../business/data/business_repository.dart';
import '../../business/domain/permissions.dart';
import '../data/team_repository.dart';

class TeamScreen extends ConsumerWidget {
  const TeamScreen({super.key});

  Future<void> _run(
      BuildContext context,
      WidgetRef ref,
      Future<void> Function() action,
      ) async {
    try {
      requireOnline(ref);
      await action();

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Completed successfully')),
        );
      }
    } catch (e, stack) {
      debugPrint('Team action failed: $e\n$stack');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(errorMessage(e))),
        );
      }
    }
  }

  Future<void> _createMember(BuildContext context, WidgetRef ref) async {
    final member = await showDialog<_NewMember>(
      context: context,
      builder: (_) => const _MemberDialog(),
    );
    if (member == null || !context.mounted) return;

    final bid = ref.read(businessIdProvider);
    if (bid == null) return;

    await _run(
      context,
      ref,
          () => ref.read(teamRepositoryProvider).createMember(
        bid: bid,
        name: member.name,
        email: member.email,
        password: member.password,
        role: member.role,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(currentRoleProvider).valueOrNull;
    final bid = ref.watch(businessIdProvider);
    final me = ref.watch(authStateProvider).valueOrNull;
    final members = ref.watch(membersProvider);
    final scheme = Theme.of(context).colorScheme;

    final isAdmin = role.isAdmin;

    return Scaffold(
      appBar: AppBar(title: const Text('Team')),
      floatingActionButton: isAdmin
          ? FloatingActionButton.extended(
        onPressed: () => _createMember(context, ref),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add member'),
      )
          : null,
      body: bid == null
          ? const Center(child: Text('No business selected'))
          : members.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) =>
            Center(child: Text(errorMessage(error))),
        data: (list) {
          if (list.isEmpty) {
            return const Center(child: Text('No team members found'));
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              _Hero(
                icon: Icons.groups_rounded,
                value: '${list.length}',
                label: list.length == 1 ? 'team member' : 'team members',
              ),
              for (final member in list)
                _PersonCard(
                  title: member.name.isEmpty ? member.email : member.name,
                  subtitle: member.email,
                  chips: [
                    _Chip(_roleLabel(member.role), scheme.primary),
                    if (member.uid == me?.uid)
                      _Chip('You', scheme.tertiary),
                  ],
                  trailing: isAdmin &&
                      member.role != Roles.owner &&
                      member.uid != me?.uid
                      ? PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == '_remove') {
                        _run(
                          context,
                          ref,
                              () => ref
                              .read(teamRepositoryProvider)
                              .removeMember(bid, member.uid),
                        );
                      } else {
                        _run(
                          context,
                          ref,
                              () => ref
                              .read(teamRepositoryProvider)
                              .setRole(bid, member.uid, value),
                        );
                      }
                    },
                    itemBuilder: (context) => [
                      for (final item in Roles.assignable)
                        if (item != member.role)
                          PopupMenuItem(
                            value: item,
                            child:
                            Text('Make ${_roleLabel(item)}'),
                          ),
                      PopupMenuItem(
                        value: '_remove',
                        child: Text('Remove from team',
                            style: TextStyle(color: scheme.error)),
                      ),
                    ],
                  )
                      : null,
                ),
            ],
          );
        },
      ),
    );
  }
}

typedef _NewMember = ({
String name,
String email,
String password,
String role
});

/// Owns its text controllers, so they are disposed only after the dialog has
/// fully closed.
class _MemberDialog extends StatefulWidget {
  const _MemberDialog();

  @override
  State<_MemberDialog> createState() => _MemberDialogState();
}

class _MemberDialogState extends State<_MemberDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  var _role = Roles.staff;
  var _obscure = true;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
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
      icon: const Icon(Icons.person_add_alt_1),
      title: const Text('Create team member'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 4),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: _field('Full name', Icons.person_outline),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Enter member name'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: _field('Email address', Icons.email_outlined),
                validator: (v) => (v == null ||
                    !RegExp(r'^[^@]+@[^@]+\.[^@]+$').hasMatch(v.trim()))
                    ? 'Enter a valid email'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _password,
                obscureText: _obscure,
                decoration: _field('Password', Icons.lock_outline).copyWith(
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(
                        _obscure ? Icons.visibility : Icons.visibility_off),
                  ),
                ),
                validator: (v) => (v == null || v.length < 6)
                    ? 'Password must contain at least 6 characters'
                    : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _role,
                decoration: _field(
                    'Member role', Icons.admin_panel_settings_outlined),
                items: [
                  for (final item in Roles.assignable)
                    DropdownMenuItem(value: item, child: Text(_roleLabel(item))),
                ],
                onChanged: (v) => setState(() => _role = v ?? Roles.staff),
              ),
              const SizedBox(height: 12),
              const Text(
                'This creates a Firebase account and adds the user '
                    'directly to this business.',
                style: TextStyle(fontSize: 12),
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
        FilledButton.icon(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop<_NewMember>(context, (
            name: _name.text,
            email: _email.text,
            password: _password.text,
            role: _role,
            ));
          },
          icon: const Icon(Icons.check),
          label: const Text('Create account'),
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

String _roleLabel(String role) {
  if (role.isEmpty) return role;
  return role[0].toUpperCase() + role.substring(1);
}