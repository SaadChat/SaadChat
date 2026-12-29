import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../e2ee/e2ee_media.dart';
import 'firestore_service.dart';

/// One running live-location share (one message).
class LiveShare {
  LiveShare({
    required this.chatId,
    required this.isGroup,
    required this.messageId,
    required this.until,
    this.key,
  });

  final String chatId;
  final bool isGroup;
  final String messageId;
  final DateTime until;

  /// Encrypted chats: the places are sealed with this key before they are written.
  final Uint8List? key;
  DateTime lastSent = DateTime.fromMillisecondsSinceEpoch(0);
}

/// Keeps sending my place to the chats where I started "live location" until the time is over or I stop it.
/// A foreground notification keeps it alive while the app is in the background. It stops by itself when
/// the app process is killed (then the other person sees "Live location ended" at the end time).
class LiveLocationService {
  LiveLocationService._();

  static final LiveLocationService instance = LiveLocationService._();

  final Map<String, LiveShare> _shares = {};
  StreamSubscription<Position>? _subscription;
  Timer? _expiryTimer;
  FirestoreService? _fs;

  /// How many shares are running (the UI shows a "sharing" hint when > 0).
  final ValueNotifier<int> active = ValueNotifier<int>(0);

  bool isSharing(String messageId) => _shares.containsKey(messageId);

  Future<void> start(FirestoreService fs, LiveShare share) async {
    _fs = fs;
    _shares[share.messageId] = share;
    active.value = _shares.length;
    _expiryTimer ??= Timer.periodic(const Duration(seconds: 30), (_) => _stopExpired());
    await _ensureStream();
  }

  Future<void> stop(String messageId) async {
    final share = _shares.remove(messageId);
    active.value = _shares.length;
    if (share != null) {
      try {
        await _fs?.updateLiveLocation(share.chatId, share.messageId, {'liveEnded': true}, isGroup: share.isGroup);
      } catch (e) {
        debugPrint('Could not mark the live location as ended: $e');
      }
    }
    if (_shares.isEmpty) await _close();
  }

  Future<void> stopAll() async {
    for (final id in _shares.keys.toList()) {
      await stop(id);
    }
  }

  Future<void> _stopExpired() async {
    final now = DateTime.now();
    for (final share in _shares.values.toList()) {
      if (now.isAfter(share.until)) await stop(share.messageId);
    }
  }

  Future<void> _ensureStream() async {
    if (_subscription != null) return;
    final settings = AndroidSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10,
      intervalDuration: const Duration(seconds: 15),
      foregroundNotificationConfig: const ForegroundNotificationConfig(
        notificationTitle: 'SaadChat',
        notificationText: 'Sharing your live location',
        enableWakeLock: true,
        setOngoing: true,
      ),
    );
    _subscription = Geolocator.getPositionStream(locationSettings: settings).listen(
      _onPosition,
      onError: (Object e) => debugPrint('Live location error: $e'),
    );
  }

  Future<void> _close() async {
    await _subscription?.cancel();
    _subscription = null;
    _expiryTimer?.cancel();
    _expiryTimer = null;
  }

  Future<void> _onPosition(Position position) async {
    final fs = _fs;
    if (fs == null) return;
    final now = DateTime.now();
    for (final share in _shares.values.toList()) {
      if (now.isAfter(share.until)) {
        await stop(share.messageId);
        continue;
      }
      if (now.difference(share.lastSent) < const Duration(seconds: 10)) continue;
      share.lastSent = now;
      try {
        final coords = {'lat': position.latitude, 'lng': position.longitude};
        final key = share.key;
        final data = key == null ? coords : {'locEnc': await E2eeMedia.sealJson(coords, key)};
        await fs.updateLiveLocation(share.chatId, share.messageId, data, isGroup: share.isGroup);
      } catch (e) {
        debugPrint('Could not send the live location: $e');
      }
    }
  }
}
