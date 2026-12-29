import '../models/app_user.dart';
import '../utils/helpers.dart';
import 'firestore_service.dart';

/// Finds a SaadChat user from a @username (with or without the @).
/// Returns null if nobody has it. There is no search by phone number or email:
/// the @username is the identity.
Future<AppUser?> lookupUser(FirestoreService fs, String raw) async {
  final username = raw.trim().replaceFirst('@', '').toLowerCase();
  if (validateUsername(username) != null) return null;
  return fs.findUserByUsername(username);
}
