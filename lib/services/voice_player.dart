import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// One shared player for voice messages, so only one plays at a time.
/// Every voice bubble listens to these notifiers.
class VoicePlayer {
  VoicePlayer._();

  static final VoicePlayer instance = VoicePlayer._();

  final AudioPlayer _player = AudioPlayer();
  bool _wired = false;

  /// The message that is loaded in the player (playing or paused), or null.
  final ValueNotifier<String?> currentId = ValueNotifier<String?>(null);
  final ValueNotifier<bool> isPlaying = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isLoading = ValueNotifier<bool>(false);
  final ValueNotifier<Duration> position = ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<Duration> total = ValueNotifier<Duration>(Duration.zero);

  void _wire() {
    if (_wired) return;
    _wired = true;
    _player.onPlayerStateChanged.listen((state) {
      isPlaying.value = state == PlayerState.playing;
      if (state == PlayerState.playing) isLoading.value = false;
    });
    _player.onPositionChanged.listen((p) => position.value = p);
    _player.onDurationChanged.listen((d) => total.value = d);
    _player.onPlayerComplete.listen((_) {
      isPlaying.value = false;
      position.value = Duration.zero;
    });
  }

  /// Play, pause or resume the voice message [id]. Returns an error text, or null if fine.
  Future<String?> toggle(String id, String url) async {
    _wire();
    try {
      if (currentId.value == id) {
        if (isPlaying.value) {
          await _player.pause();
        } else {
          await _player.resume();
        }
        return null;
      }
      await _player.stop();
      currentId.value = id;
      position.value = Duration.zero;
      total.value = Duration.zero;
      isLoading.value = true;
      // A path that starts with / is a decrypted temporary file (end-to-end encrypted voice message).
      await _player.play(url.startsWith('/') ? DeviceFileSource(url) : UrlSource(url));
      return null;
    } catch (e) {
      debugPrint('Voice message could not play: $e');
      isLoading.value = false;
      isPlaying.value = false;
      currentId.value = null;
      return 'Could not play this voice message.';
    }
  }

  Future<void> seek(Duration to) async {
    try {
      await _player.seek(to);
    } catch (e) {
      debugPrint('Voice seek: $e');
    }
  }

  Future<void> stop() async {
    if (!_wired && currentId.value == null) return;
    try {
      await _player.stop();
    } catch (e) {
      debugPrint('Voice stop: $e');
    }
    currentId.value = null;
    isPlaying.value = false;
    isLoading.value = false;
    position.value = Duration.zero;
  }
}
