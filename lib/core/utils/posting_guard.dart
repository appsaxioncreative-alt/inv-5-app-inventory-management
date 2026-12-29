import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/connectivity_provider.dart';

class OfflineException implements Exception {
  const OfflineException();

  @override
  String toString() =>
      'You are offline. Posting needs an internet connection. '
      'You can still view saved data.';
}

/// Call before ANY action that posts or writes financial data.
///
/// Firestore silently queues writes made offline and sends them later, which
/// is unsafe for stock and ledger postings (they could commit against stale
/// data). So:
///   1. block the action here when offline, and
///   2. post with `runTransaction`, which fails offline instead of queueing.
void requireOnline(WidgetRef ref) {
  final online = ref.read(isOnlineProvider).valueOrNull ?? true;
  if (!online) throw const OfflineException();
}
