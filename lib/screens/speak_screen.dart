import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../config/app_strings.dart';
import '../config/app_theme.dart';
import '../helpers/font_helper.dart';
import '../models/diary_entry.dart';
import '../services/attachment_cleanup.dart';
import '../services/attachment_vault.dart';
import '../services/theme_service.dart';
import '../services/voice_recorder.dart';
import '../widgets/recording_tile.dart';
import 'recordings_screen.dart';

/// The home screen: one button that records your voice.
class SpeakScreen extends StatefulWidget {
  final ThemeService? themeService;
  final VoidCallback? onMenuPressed;

  /// The newest entry with a recording, if any.
  final DiaryEntry? lastRecording;
  final ValueChanged<DiaryEntry> onOpenEntry;

  /// Saves a new recording, and saves it again when it gets a name.
  final Future<void> Function(DiaryEntry entry) onSaveEntry;
  final VoiceRecorder? voiceRecorder;

  /// Where recordings are kept. Defaults to the app's documents.
  final Future<Directory> Function() recordingsParent;

  const SpeakScreen({
    super.key,
    required this.onOpenEntry,
    required this.onSaveEntry,
    this.themeService,
    this.onMenuPressed,
    this.lastRecording,
    this.voiceRecorder,
    this.recordingsParent = getApplicationDocumentsDirectory,
  });

  @override
  State<SpeakScreen> createState() => _SpeakScreenState();
}

class _SpeakScreenState extends State<SpeakScreen> {
  static const _recordingColor = Color(0xFFB3305A);

  late final VoiceRecorder _recorder;
  late final AppLifecycleListener _lifecycleListener;
  Timer? _timer;
  String? _activePath;
  Future<DiaryEntry?>? _saving;
  bool _isStarting = false;
  int _seconds = 0;

  bool get _isRecording => _activePath != null;

  @override
  void initState() {
    super.initState();
    _recorder = widget.voiceRecorder ?? DeviceVoiceRecorder();
    // The microphone goes silent in the background, so save what was recorded.
    _lifecycleListener = AppLifecycleListener(onPause: _finish);
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    // Leaving the tab, or the lock screen appearing, saves the recording too.
    unawaited(_finish().whenComplete(_recorder.dispose));
    super.dispose();
  }

  Future<void> _start() async {
    if (_isStarting || _isRecording) return;
    _isStarting = true;
    try {
      final parent = await widget.recordingsParent();
      final directory = Directory(p.join(parent.path, recordingsDirectoryName));
      await directory.create(recursive: true);
      final stamp = DateFormat('yyyy-MM-dd-HHmmss').format(DateTime.now());
      final path = p.join(directory.path, 'diary-recording-$stamp.m4a');
      final started = await _recorder.start(path);
      if (!mounted) {
        // Closed while the microphone was starting.
        await _recorder.stop();
        await deleteLocalImageFiles([path]);
        return;
      }
      if (!started) return _showError(AppStrings.recordingNoAccess);
      setState(() {
        _activePath = path;
        _seconds = 0;
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        setState(() => _seconds = timer.tick);
      });
    } catch (e) {
      debugPrint('Could not start recording (${e.runtimeType}).');
      if (mounted) _showError(AppStrings.recordingFailed);
    } finally {
      _isStarting = false;
    }
  }

  /// Ends the current recording and saves it as an entry. Returns the entry,
  /// or null when nothing was recorded.
  Future<DiaryEntry?> _finish() =>
      _saving ??= _saveRecording().whenComplete(() => _saving = null);

  Future<DiaryEntry?> _saveRecording() async {
    final path = _activePath;
    if (path == null) return null;
    _activePath = null;
    _timer?.cancel();
    try {
      await _recorder.stop();
      if (!File(path).existsSync()) throw FileSystemException('No file', path);
      await AttachmentVault.shared.encryptFileInPlace(path);
      final entry = DiaryEntry(
        id: const Uuid().v4(),
        date: DateTime.now(),
        title: AppStrings.recordingDefaultTitle,
        content: '',
        mood: '🎙️',
        recordings: [VoiceRecording(path: path, seconds: _seconds)],
      );
      await widget.onSaveEntry(entry);
      if (mounted) setState(() {});
      return entry;
    } catch (e) {
      debugPrint('Could not save a recording (${e.runtimeType}).');
      if (mounted) {
        setState(() {});
        _showError(AppStrings.recordingFailed);
      }
      return null;
    }
  }

  Future<void> _stopAndName() async {
    if (!_isRecording) return;
    final entry = await _finish();
    if (entry == null || !mounted) return;
    final name = await showDialog<String>(
      context: context,
      builder: (context) => const _NameRecordingDialog(),
    );
    if (name == null || name.isEmpty) return;
    await widget.onSaveEntry(
      entry.copyWith(title: name, updatedAt: DateTime.now().toUtc()),
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final palette = widget.themeService?.themePalette ?? 'lilac';
    final background = AppTheme.getScreenBackground(brightness, palette);
    final last = widget.lastRecording;

    return Scaffold(
      backgroundColor: background.colors.first,
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: background),
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildHeader(brightness),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      24,
                      24,
                      24,
                      24 + MediaQuery.paddingOf(context).bottom,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight:
                            (constraints.maxHeight -
                                    48 -
                                    MediaQuery.paddingOf(context).bottom)
                                .clamp(0, double.infinity),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const SizedBox.shrink(),
                          _buildRecorder(brightness, palette),
                          if (last == null || _isRecording)
                            const SizedBox(height: 32)
                          else
                            _buildLastRecording(brightness, last),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(Brightness brightness) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 12, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hi, ${widget.themeService?.userName ?? 'User'} 👋',
                  style: safeGoogleFont(
                    'Quicksand',
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.getMutedColor(brightness),
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    AppStrings.speakTitle,
                    style: safeGoogleFont(
                      'Quicksand',
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.getHeadingColor(brightness),
                    ),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.menu),
            tooltip: 'Menu',
            onPressed: widget.onMenuPressed,
          ),
        ],
      ),
    );
  }

  Widget _buildRecorder(Brightness brightness, String palette) {
    final color = _isRecording
        ? _recordingColor
        : AppTheme.getPrimaryColor(palette);
    return Column(
      children: [
        Semantics(
          button: true,
          label: _isRecording
              ? AppStrings.recordStopButton
              : AppStrings.recordButton,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.1),
                  spreadRadius: 16,
                ),
                BoxShadow(
                  color: color.withValues(alpha: 0.35),
                  blurRadius: 36,
                  offset: const Offset(0, 16),
                ),
              ],
            ),
            child: Material(
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              color: Colors.transparent,
              child: Ink(
                width: 168,
                height: 168,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _isRecording ? color : null,
                  gradient: _isRecording
                      ? null
                      : AppTheme.getAccentGradient(palette),
                ),
                child: InkWell(
                  onTap: _isRecording ? _stopAndName : _start,
                  child: Icon(
                    _isRecording ? Icons.stop_rounded : Icons.mic_none_rounded,
                    size: 72,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 40),
        Text(
          _isRecording
              ? formatRecordingTime(_seconds)
              : AppStrings.recordPrompt,
          textAlign: TextAlign.center,
          style: safeGoogleFont(
            'Quicksand',
            fontSize: _isRecording ? 32 : 20,
            fontWeight: FontWeight.bold,
            color: AppTheme.getHeadingColor(brightness),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _isRecording ? AppStrings.recordStopHint : AppStrings.recordHint,
          textAlign: TextAlign.center,
          style: safeGoogleFont(
            'Quicksand',
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: AppTheme.getMutedColor(brightness),
          ),
        ),
      ],
    );
  }

  Widget _buildLastRecording(Brightness brightness, DiaryEntry entry) {
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 10),
            child: Text(
              AppStrings.lastRecording,
              style: safeGoogleFont(
                'Quicksand',
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: AppTheme.getFaintColor(brightness),
              ),
            ),
          ),
          RecordingTile(
            key: ValueKey(entry.id),
            recording: entry.recordings.first,
            title: entry.title,
            caption: recordingDayLabel(entry.date),
            onTap: () => widget.onOpenEntry(entry),
          ),
        ],
      ),
    );
  }
}

/// Asks for a name after the recording is already saved, so skipping it or
/// closing the app loses nothing.
class _NameRecordingDialog extends StatefulWidget {
  const _NameRecordingDialog();

  @override
  State<_NameRecordingDialog> createState() => _NameRecordingDialogState();
}

class _NameRecordingDialogState extends State<_NameRecordingDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(AppStrings.nameRecording),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          hintText: AppStrings.nameRecordingHint,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Skip'),
        ),
        TextButton(onPressed: _submit, child: const Text('Save name')),
      ],
    );
  }
}
