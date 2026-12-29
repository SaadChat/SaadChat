import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Plays the call sounds (bundled in assets/sounds, no internet needed):
///  - incoming ring: loops until you answer or decline
///  - ringback ("tuuu... tuuu..."): the caller hears it until the other side answers
///
/// Nothing in here is allowed to crash a call: every error is caught and logged.
class RingtoneService {
  RingtoneService._();

  static final RingtoneService instance = RingtoneService._();

  AudioPlayer? _player;

  /// The phone RINGS. It follows the phone's silent / vibrate mode
  /// (respectSilence), as the Android ringer does.
  Future<void> playIncoming() {
    return _play(
      'sounds/incoming_ring.wav',
      AudioContextConfig(respectSilence: true).build(),
    );
  }

  /// The caller hears the telephone ringing tone while waiting.
  /// "mixWithOthers" = do not take the audio focus away from the call itself.
  Future<void> playRingback() {
    return _play(
      'sounds/ringback.wav',
      AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build(),
    );
  }

  Future<void> _play(String asset, AudioContext context) async {
    await stop();
    try {
      final player = AudioPlayer();
      _player = player;
      await player.setAudioContext(context);
      await player.setReleaseMode(ReleaseMode.loop);
      await player.play(AssetSource(asset));
    } catch (e) {
      debugPrint('Ringtone could not play: $e');
    }
  }

  /// Stops the sound right now. Safe to call many times.
  Future<void> stop() async {
    final player = _player;
    _player = null;
    if (player == null) return;
    try {
      await player.stop();
      await player.dispose();
    } catch (e) {
      debugPrint('Ringtone stop: $e');
    }
  }
}
