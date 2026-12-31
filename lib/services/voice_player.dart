import 'dart:async';

import 'package:just_audio/just_audio.dart';

/// Plays one local recording. An interface so tests can fake it.
abstract class VoicePlayer {
  /// Opens the file at [path] and returns its length, if known.
  Future<Duration?> load(String path);

  Stream<Duration> get position;

  /// Whether sound is playing. Turns false when the recording ends.
  Stream<bool> get playing;

  /// Plays from the current position, or from the start after the end.
  Future<void> play();

  Future<void> pause();

  Future<void> dispose();
}

class JustAudioVoicePlayer implements VoicePlayer {
  final AudioPlayer _player = AudioPlayer();

  @override
  Future<Duration?> load(String path) => _player.setFilePath(path);

  @override
  Stream<Duration> get position => _player.positionStream;

  @override
  Stream<bool> get playing => _player.playerStateStream.map(
    (state) =>
        state.playing && state.processingState != ProcessingState.completed,
  );

  @override
  Future<void> play() async {
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero);
    }
    // Completes only when playback stops, so it isn't awaited.
    unawaited(_player.play());
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> dispose() => _player.dispose();
}
