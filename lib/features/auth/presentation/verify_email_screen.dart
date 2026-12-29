import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/error_message.dart';
import '../data/auth_repository.dart';

/// Shown until the user's email is verified. Verification is required so a
/// team invite can only be claimed by the real owner of that email address.
class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  bool _busy = false;
  String? _info;

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _info = null;
    });
    try {
      final verified = await ref.read(authRepositoryProvider).refreshVerified();
      if (!verified && mounted) {
        setState(() => _info = 'Not verified yet. Open the link in the email, then try again.');
      }
      // When verified, the router moves on automatically.
    } catch (e) {
      if (mounted) setState(() => _info = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    try {
      await ref.read(authRepositoryProvider).resendVerification();
      if (mounted) setState(() => _info = 'Verification email sent again.');
    } catch (e) {
      if (mounted) setState(() => _info = AuthRepository.message(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final email = ref.watch(authStateProvider).valueOrNull?.email ?? '';
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Verify your email'),
        actions: [
          TextButton(
            onPressed: () => ref.read(authRepositoryProvider).signOut(),
            child: const Text('Sign out'),
          ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.mark_email_read_outlined,
                    size: 56, color: theme.colorScheme.primary),
                const SizedBox(height: 16),
                Text(
                  'We sent a verification link to\n$email',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Open the link, then come back and tap the button below.',
                  textAlign: TextAlign.center,
                ),
                if (_info != null) ...[
                  const SizedBox(height: 12),
                  Text(_info!, textAlign: TextAlign.center),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _busy ? null : _check,
                  child: _busy
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text("I've verified my email"),
                ),
                TextButton(
                  onPressed: _busy ? null : _resend,
                  child: const Text('Resend email'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
