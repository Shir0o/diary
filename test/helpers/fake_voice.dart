import 'dart:async';
import 'dart:io';

import 'package:diary/services/voice_player.dart';
import 'package:diary/services/voice_recorder.dart';

class FakeVoiceRecorder implements VoiceRecorder {
  bool allowed = true;
  bool fails = false;
  bool isRecording = false;
  String? path;

  @override
  Future<bool> start(String path) async {
    if (fails) throw Exception('microphone busy');
    if (!allowed) return false;
    this.path = path;
    isRecording = true;
    return true;
  }

  @override
  Future<void> stop() async {
    if (isRecording) File(path!).writeAsBytesSync([1, 2, 3]);
    isRecording = false;
  }

  @override
  Future<void> dispose() async {}
}

class FakeVoicePlayer implements VoicePlayer {
  final _playing = StreamController<bool>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  bool fails = false;
  String? loadedPath;

  @override
  Future<Duration?> load(String path) async {
    loadedPath = path;
    if (fails) throw Exception('not audio');
    return const Duration(minutes: 1, seconds: 5);
  }

  @override
  Stream<bool> get playing => _playing.stream;

  @override
  Stream<Duration> get position => _position.stream;

  @override
  Future<void> play() async {
    _playing.add(true);
    _position.add(const Duration(seconds: 7));
  }

  @override
  Future<void> pause() async => _playing.add(false);

  @override
  Future<void> dispose() async {}
}
