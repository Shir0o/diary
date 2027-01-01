import 'dart:convert';
import 'dart:io';

import 'package:diary/config/app_strings.dart';
import 'package:diary/models/diary_entry.dart';
import 'package:diary/screens/speak_screen.dart';
import 'package:diary/services/attachment_vault.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_voice.dart';

void main() {
  late Directory dir;
  late FakeVoiceRecorder recorder;
  late List<DiaryEntry> saved;

  setUp(() {
    AttachmentVault.configuredKey = base64.encode(
      List<int>.generate(32, (i) => i + 1),
    );
    dir = Directory.systemTemp.createTempSync('speak_screen');
    recorder = FakeVoiceRecorder();
    saved = [];
  });

  tearDown(() {
    AttachmentVault.configuredKey = null;
    dir.deleteSync(recursive: true);
  });

  Future<void> openScreen(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: SpeakScreen(
        onOpenEntry: (_) {},
        onSaveEntry: (entry) async => saved.add(entry),
        voiceRecorder: recorder,
        recordingsParent: () async => dir,
      ),
    ),
  );

  final recordButton = find.byIcon(Icons.mic_none_rounded);
  final stopButton = find.byIcon(Icons.stop_rounded);

  // Creating the folder is real file work, which a widget test's clock doesn't
  // wait for.
  Future<void> startRecording(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.tap(recordButton);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
  }

  testWidgets('records, saves right away, then takes a name', (tester) async {
    await openScreen(tester);
    await startRecording(tester);
    expect(recorder.path, startsWith('${dir.path}/entry_recordings/'));
    expect(recorder.path, endsWith('.m4a'));
    // The recording started on the real clock, so its timer runs on it too.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1200)),
    );
    await tester.pump();
    expect(find.text('0:01'), findsOneWidget);

    await tester.tap(stopButton);
    await tester.pumpAndSettle();
    expect(
      AttachmentCipher.isEncryptedPayload(
        File(recorder.path!).readAsBytesSync(),
      ),
      isTrue,
    );
    expect(saved.single.title, AppStrings.recordingDefaultTitle);
    expect(saved.single.content, isEmpty);
    expect(saved.single.recordings.single.path, recorder.path);
    expect(saved.single.recordings.single.seconds, 1);

    await tester.enterText(find.byType(TextField), 'El mercado');
    await tester.tap(find.text('Save name'));
    await tester.pumpAndSettle();
    expect(saved, hasLength(2));
    expect(saved.last.id, saved.first.id);
    expect(saved.last.title, 'El mercado');
    expect(saved.last.content, isEmpty);
  });

  testWidgets('skipping the name keeps the recording', (tester) async {
    await openScreen(tester);
    await startRecording(tester);
    await tester.tap(stopButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(saved, hasLength(1));
    expect(recordButton, findsOneWidget);
  });

  testWidgets('leaving the app stops and saves the recording', (tester) async {
    await openScreen(tester);
    await startRecording(tester);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();

    expect(recorder.isRecording, isFalse);
    expect(saved, hasLength(1));
  });

  testWidgets('leaving the tab stops and saves the recording', (tester) async {
    await openScreen(tester);
    await startRecording(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();

    expect(recorder.isRecording, isFalse);
    expect(saved, hasLength(1));
  });

  testWidgets('explains a refused microphone', (tester) async {
    recorder.allowed = false;
    await openScreen(tester);
    await startRecording(tester);

    expect(find.text(AppStrings.recordingNoAccess), findsOneWidget);
    expect(recordButton, findsOneWidget);
  });

  testWidgets('explains a recording that could not start', (tester) async {
    recorder.fails = true;
    await openScreen(tester);
    await startRecording(tester);

    expect(find.text(AppStrings.recordingFailed), findsOneWidget);
    expect(recordButton, findsOneWidget);
  });
}
