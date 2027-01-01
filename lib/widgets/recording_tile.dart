import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../config/app_strings.dart';
import '../config/app_theme.dart';
import '../helpers/font_helper.dart';
import '../models/diary_entry.dart';
import '../services/attachment_vault.dart';
import '../services/voice_player.dart';

/// Formats [seconds] as m:ss.
String formatRecordingTime(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

/// Opens the system share sheet with the decoded recording file.
Future<void> shareRecording(String path) async {
  final bytes = await AttachmentVault.shared.readBytes(path);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, mimeType: 'audio/mp4')],
      fileNameOverrides: [p.basename(path)],
    ),
  );
}

/// Plays one voice recording. Shows [title] when given, and a share button
/// when [onShare] is set.
class RecordingTile extends StatefulWidget {
  final VoiceRecording recording;
  final String? title;

  /// Shown before the length, such as the day.
  final String? caption;
  final VoidCallback? onTap;
  final Future<void> Function(String path)? onShare;
  final VoicePlayer Function() createPlayer;
  final AttachmentVault? vault;

  const RecordingTile({
    super.key,
    required this.recording,
    this.title,
    this.caption,
    this.onTap,
    this.onShare,
    this.createPlayer = JustAudioVoicePlayer.new,
    this.vault,
  });

  @override
  State<RecordingTile> createState() => _RecordingTileState();
}

class _RecordingTileState extends State<RecordingTile> {
  /// The tile that is playing. Starting another one pauses it.
  static _RecordingTileState? _playingTile;

  VoicePlayer? _player;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  int _position = 0;
  bool _isPlaying = false;
  String? _temporaryPlaybackPath;

  /// The file isn't on this device (a synced entry) or can't be played.
  late bool _isUnavailable;

  AttachmentVault get _vault => widget.vault ?? AttachmentVault.shared;

  @override
  void initState() {
    super.initState();
    _isUnavailable = !File(widget.recording.path).existsSync();
  }

  Future<void> _togglePlaying() async {
    if (_isPlaying) return _player?.pause();
    final previous = _playingTile;
    if (previous != this) await previous?._player?.pause();
    _playingTile = this;
    try {
      final player = _player ?? await _openPlayer();
      if (mounted) await player.play();
    } catch (e) {
      debugPrint('Could not play a recording (${e.runtimeType}).');
      if (mounted) setState(() => _isUnavailable = true);
    }
  }

  Future<VoicePlayer> _openPlayer() async {
    final playbackPath = await _vault.materializeForPlayback(
      widget.recording.path,
    );
    if (playbackPath != widget.recording.path) {
      _temporaryPlaybackPath = playbackPath;
    }
    final player = _player = widget.createPlayer();
    _subscriptions.addAll([
      player.playing.listen((playing) => setState(() => _isPlaying = playing)),
      player.position.listen(
        (position) => setState(() => _position = position.inSeconds),
      ),
    ]);
    try {
      await player.load(playbackPath);
    } catch (_) {
      _deleteTemporaryPlaybackFile();
      rethrow;
    }
    return player;
  }

  void _deleteTemporaryPlaybackFile() {
    final path = _temporaryPlaybackPath;
    _temporaryPlaybackPath = null;
    if (path == null) return;
    try {
      final file = File(path);
      if (file.existsSync()) file.deleteSync();
    } catch (_) {
      // Best-effort cleanup of the temporary playback copy.
    }
  }

  @override
  void dispose() {
    if (_playingTile == this) _playingTile = null;
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _player?.dispose();
    _deleteTemporaryPlaybackFile();
    super.dispose();
  }

  String get _details {
    if (_isUnavailable) return AppStrings.recordingUnavailable;
    final length = formatRecordingTime(widget.recording.seconds);
    final time = _isPlaying || _position > 0
        ? '${formatRecordingTime(_position)} / $length'
        : length;
    return [?widget.caption, time].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final title = widget.title;
    return Material(
      color: AppTheme.getCardBackground(brightness, 'lilac'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: AppTheme.getHairlineColor(brightness)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              IconButton(
                icon: Icon(
                  _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                ),
                style: IconButton.styleFrom(
                  fixedSize: const Size.square(48),
                  backgroundColor: AppTheme.getChipColor(brightness),
                  foregroundColor: AppTheme.getHeadingColor(brightness),
                ),
                tooltip: _isPlaying ? 'Pause recording' : 'Play recording',
                onPressed: _isUnavailable ? null : _togglePlaying,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null)
                      Text(
                        title,
                        style: safeGoogleFont(
                          'Quicksand',
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.getHeadingColor(brightness),
                        ),
                      ),
                    Text(
                      _details,
                      style: safeGoogleFont(
                        'Quicksand',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.getMutedColor(brightness),
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.onShare != null && !_isUnavailable)
                IconButton(
                  icon: const Icon(Icons.share_outlined),
                  color: AppTheme.getMutedColor(brightness),
                  tooltip: 'Share recording',
                  onPressed: () => widget.onShare!(widget.recording.path),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
