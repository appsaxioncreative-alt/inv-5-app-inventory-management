import 'package:cloud_firestore/cloud_firestore.dart';

import 'posting_guard.dart';

/// A business-rule failure the user can fix (bad input, stale data, etc.).
class PostingException implements Exception {
  const PostingException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Turns any error into one short sentence for a SnackBar or error label.
String errorMessage(Object error) {
  if (error is PostingException) return error.message;
  if (error is OfflineException) return error.toString();
  if (error is FirebaseException) {
    switch (error.code) {
      case 'permission-denied':
        return "You don't have permission to do that.";
      case 'unavailable':
        return 'Cannot reach the server. Check your connection and try again.';
      case 'not-found':
        return 'That record no longer exists.';
    }
    return error.message ?? 'Server error (${error.code}).';
  }
  return 'Something went wrong. Please try again.';
}
