import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/call_model.dart';
import 'firestore_service.dart';

/// Watches my calls. When somebody starts calling me, [onIncoming] runs once.
class CallWatcher {
  CallWatcher({required FirestoreService fs, required this.onIncoming}) : _fs = fs;

  final FirestoreService _fs;
  final void Function(CallModel call) onIncoming;

  StreamSubscription<List<CallModel>>? _sub;
  final Set<String> _announced = {};

  void start(String me) {
    stop();
    _sub = _fs.myCallsStream(me).listen(
      (calls) {
        for (final call in calls) {
          if (call.isRingingFor(me) && _announced.add(call.id)) {
            onIncoming(call);
          }
        }
      },
      onError: (Object e) => debugPrint('CallWatcher error: $e'),
    );
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _announced.clear();
  }
}
