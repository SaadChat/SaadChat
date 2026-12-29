import '../utils/helpers.dart';

/// "Someone is trying to log in to your account": the server wrote a 6-digit
/// code here for the device that is ALREADY logged in (WhatsApp style).
class LoginRequest {
  const LoginRequest({required this.id, required this.code, required this.createdAt, required this.status});

  final String id;
  final String code;
  final DateTime? createdAt;
  final String status; // pending | seen | denied | used | replaced

  /// The code works for 10 minutes.
  bool get isFresh {
    final t = createdAt;
    if (t == null) return true;
    return DateTime.now().difference(t) < const Duration(minutes: 10);
  }

  factory LoginRequest.fromMap(String id, Map<String, dynamic> data) {
    return LoginRequest(
      id: id,
      code: (data['code'] ?? '') as String,
      createdAt: timestampToDate(data['createdAt']),
      status: (data['status'] ?? 'pending') as String,
    );
  }
}
