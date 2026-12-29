import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../providers/providers.dart';
import 'e2ee_service.dart';
import 'libsignal_engine.dart';
import 'secure_kv.dart';

/// null when nobody is logged in, or encryption is switched off in AppConfig.e2eeEnabled.
final e2eeServiceProvider = Provider<E2eeService?>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null || !AppConfig.e2eeEnabled) return null;
  final kv = SecureKv(namespace: uid);
  return E2eeService(
    engine: LibsignalEngine(myUid: uid, kv: kv),
    db: FirebaseFirestore.instance,
    myUid: uid,
    kv: kv,
  );
});
