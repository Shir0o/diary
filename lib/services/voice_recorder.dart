import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';

import 'security_service.dart';

/// The folder in the app's documents directory that holds voice recordings.
const String recordingsDirectoryName = 'entry_recordings';

/// Records the microphone to a file. An interface so tests can fake it.
abstract class VoiceRecorder {
  /// Starts recording to [path]. Returns false when microphone access is
  /// refused.
  Future<bool> start(String path);

  /// Finishes the file. Does nothing when not recording.
  Future<void> stop();

  Future<void> dispose();
}

/// Records with the device microphone and keeps the screen on meanwhile:
/// Android silences the microphone once the app is in the background.
class DeviceVoiceRecorder implements VoiceRecorder {
  /// Mono AAC in an .m4a file, about half a megabyte a minute. Noise
  /// suppression and gain stay off (the defaults), so the voice is kept as
  /// spoken.
  static const RecordConfig config = RecordConfig(
    encoder: AudioEncoder.aacLc,
    bitRate: 64000,
    sampleRate: 44100,
    numChannels: 1,
  );

  AudioRecorder? _recorder;

  DeviceVoiceRecorder({@visibleForTesting AudioRecorder? recorder})
    : _recorder = recorder;

  @override
  Future<bool> start(String path) async {
    final recorder = _recorder ??= AudioRecorder();
    if (!await recorder.hasPermission()) return false;
    await recorder.start(config, path: path);
    await _keepScreenOn(true);
    return true;
  }

  @override
  Future<void> stop() async {
    try {
      await _recorder?.stop();
    } finally {
      await _keepScreenOn(false);
    }
  }

  @override
  Future<void> dispose() async => _recorder?.dispose();

  Future<void> _keepScreenOn(bool on) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await SecurityService.windowChannel.invokeMethod<void>(
        'setKeepScreenOn',
        {'on': on},
      );
    } on PlatformException catch (e) {
      debugPrint('Could not keep the screen on: ${e.code}');
    } on MissingPluginException {
      debugPrint('Window channel unavailable.');
    }
  }
}
