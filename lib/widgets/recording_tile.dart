import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../config/app_strings.dart';
import '../config/app_theme.dart';
import '../helpers/font_helper.dart';
import '../services/voice_player.dart';

/// Formats [duration] as m:ss.
String formatRecordingTime(Duration duration) {
  final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
  return '${duration.inMinutes}:$seconds';
}

Future<void> _shareRecording(String path) async {
  await SharePlus.instance.share(
    ShareParams(files: [XFile(path, mimeType: 'audio/mp4')]),
  );
}

/// Plays one voice recording, with share and, when [onRemove] is set, remove.
class RecordingTile extends StatefulWidget {
  final String path;
  final VoicePlayer Function() createPlayer;
  final Future<void> Function(String path) onShare;
  final VoidCallback? onRemove;

  const RecordingTile({
    super.key,
    required this.path,
    this.createPlayer = JustAudioVoicePlayer.new,
    this.onShare = _shareRecording,
    this.onRemove,
  });

  @override
  State<RecordingTile> createState() => _RecordingTileState();
}

class _RecordingTileState extends State<RecordingTile> {
  VoicePlayer? _player;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  Duration? _length;
  Duration _position = Duration.zero;
  bool _isPlaying = false;

  /// The file isn't on this device (a synced entry) or can't be played.
  bool _isUnavailable = false;

  @override
  void initState() {
    super.initState();
    if (File(widget.path).existsSync()) {
      _load();
    } else {
      _isUnavailable = true;
    }
  }

  Future<void> _load() async {
    final player = _player = widget.createPlayer();
    _subscriptions.addAll([
      player.playing.listen((playing) => setState(() => _isPlaying = playing)),
      player.position.listen(
        (position) => setState(() => _position = position),
      ),
    ]);
    try {
      final length = await player.load(widget.path);
      if (mounted) setState(() => _length = length);
    } catch (e) {
      debugPrint('Could not open a recording (${e.runtimeType}).');
      if (mounted) setState(() => _isUnavailable = true);
    }
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _player?.dispose();
    super.dispose();
  }

  String get _label {
    if (_isUnavailable) return AppStrings.recordingUnavailable;
    final length = _length;
    if (length == null) return AppStrings.recordingTitle;
    final showPosition = _isPlaying || _position > Duration.zero;
    return showPosition
        ? '${formatRecordingTime(_position)} / ${formatRecordingTime(length)}'
        : formatRecordingTime(length);
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final iconColor = AppTheme.getMutedColor(brightness);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.getCardBackground(brightness, 'lilac'),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.getHairlineColor(brightness)),
      ),
      child: Row(
        children: [
          IconButton(
            icon: Icon(_isPlaying ? Icons.pause : Icons.play_arrow),
            color: iconColor,
            tooltip: _isPlaying ? 'Pause recording' : 'Play recording',
            onPressed: _isUnavailable
                ? null
                : () => _isPlaying ? _player?.pause() : _player?.play(),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              _label,
              style: safeGoogleFont(
                'Quicksand',
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.getHeadingColor(brightness),
              ),
            ),
          ),
          if (!_isUnavailable)
            IconButton(
              icon: const Icon(Icons.share_outlined),
              color: iconColor,
              tooltip: 'Share recording',
              onPressed: () => widget.onShare(widget.path),
            ),
          if (widget.onRemove != null)
            IconButton(
              icon: const Icon(Icons.close),
              color: iconColor,
              tooltip: 'Remove recording',
              onPressed: widget.onRemove,
            ),
        ],
      ),
    );
  }
}
