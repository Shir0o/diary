import 'dart:io';

import 'package:diary/config/app_strings.dart';
import 'package:diary/models/diary_entry.dart';
import 'package:diary/screens/entry_detail_screen.dart';
import 'package:diary/screens/new_entry_screen.dart';
import 'package:diary/services/theme_service.dart';
import 'package:diary/widgets/recording_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_voice.dart';

void main() {
  late Directory dir;
  late FakeVoiceRecorder recorder;
  DiaryEntry? saved;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('voice_recording');
    recorder = FakeVoiceRecorder();
    saved = null;
  });

  tearDown(() => dir.deleteSync(recursive: true));

  final recordButton = find.byKey(const Key('record-button'));

  Future<void> openEditor(WidgetTester tester, {DiaryEntry? entry}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              saved = await Navigator.of(context).push<DiaryEntry>(
                MaterialPageRoute(
                  builder: (_) => NewEntryScreen(
                    entry: entry,
                    voiceRecorder: recorder,
                    createVoicePlayer: FakeVoicePlayer.new,
                    recordingsParent: () async => dir,
                  ),
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  // Creating the folder is real file work, which a widget test's clock doesn't
  // wait for.
  Future<void> tapRecord(WidgetTester tester) async {
    await tester.ensureVisible(recordButton);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(recordButton);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
  }

  testWidgets('records, then saves the recording with the entry', (
    tester,
  ) async {
    await openEditor(tester);
    await tapRecord(tester);
    expect(find.text(AppStrings.recordingStop), findsOneWidget);
    expect(recorder.path, startsWith('${dir.path}/entry_recordings/'));
    expect(recorder.path, endsWith('.m4a'));

    await tapRecord(tester);
    expect(find.byType(RecordingTile), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(saved!.recordings, [recorder.path]);
    expect(saved!.title, AppStrings.recordingTitle);
    expect(File(recorder.path!).existsSync(), isTrue);
  });

  testWidgets('saving while recording keeps the recording', (tester) async {
    await openEditor(tester);
    await tapRecord(tester);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(recorder.isRecording, isFalse);
    expect(saved!.recordings, [recorder.path]);
  });

  testWidgets('leaving the app stops and keeps the recording', (tester) async {
    await openEditor(tester);
    await tapRecord(tester);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();

    expect(recorder.isRecording, isFalse);
    expect(find.byType(RecordingTile), findsOneWidget);
  });

  testWidgets('discarding deletes the new recording', (tester) async {
    await openEditor(tester);
    await tapRecord(tester);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    expect(find.byType(NewEntryScreen), findsNothing);
    expect(File(recorder.path!).existsSync(), isFalse);
  });

  testWidgets('removing a saved recording deletes it on save', (tester) async {
    final old = File('${dir.path}/old.m4a')..writeAsBytesSync([1]);
    await openEditor(
      tester,
      entry: DiaryEntry(
        id: 'entry-1',
        date: DateTime(2026, 5, 1, 9),
        title: 'Title',
        content: 'Content',
        mood: '📝',
        recordings: [old.path],
      ),
    );
    await tester.ensureVisible(find.byTooltip('Remove recording'));
    await tester.tap(find.byTooltip('Remove recording'));
    await tester.pumpAndSettle();
    expect(old.existsSync(), isTrue);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(saved!.recordings, isEmpty);
    expect(old.existsSync(), isFalse);
  });

  testWidgets('explains a refused microphone', (tester) async {
    recorder.allowed = false;
    await openEditor(tester);
    await tapRecord(tester);

    expect(find.text(AppStrings.recordingNoAccess), findsOneWidget);
    expect(find.text(AppStrings.recordingPrompt), findsOneWidget);
  });

  testWidgets('explains a recording that could not start', (tester) async {
    recorder.fails = true;
    await openEditor(tester);
    await tapRecord(tester);

    expect(find.text(AppStrings.recordingFailed), findsOneWidget);
    expect(find.text(AppStrings.recordingPrompt), findsOneWidget);
  });

  testWidgets('an entry shows its recordings', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EntryDetailScreen(
          entry: DiaryEntry(
            id: 'entry-1',
            date: DateTime(2026, 5, 1, 9),
            title: 'Title',
            content: 'Content',
            mood: '📝',
            recordings: ['${dir.path}/missing.m4a'],
          ),
          themeService: ThemeService(),
          onEdit: () {},
          onDelete: () {},
          onArchive: () {},
        ),
      ),
    );

    expect(find.byType(RecordingTile), findsOneWidget);
    expect(find.text(AppStrings.recordingUnavailable), findsOneWidget);
  });
}
