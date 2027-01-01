import 'dart:convert';
import 'dart:io';

import 'package:diary/config/app_strings.dart';
import 'package:diary/models/diary_entry.dart';
import 'package:diary/services/attachment_vault.dart';
import 'package:diary/widgets/recording_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_voice.dart';

void main() {
  late Directory dir;
  late VoiceRecording recording;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('recording_tile');
    final file = File('${dir.path}/voice.m4a')..writeAsBytesSync([1, 2, 3]);
    recording = VoiceRecording(path: file.path, seconds: 65);
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> pumpTiles(WidgetTester tester, List<Widget> tiles) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: Column(children: tiles)),
        ),
      );

  testWidgets('plays, pauses and shares a recording', (tester) async {
    final shared = <String>[];
    await pumpTiles(tester, [
      RecordingTile(
        recording: recording,
        title: 'El mercado',
        caption: 'Today',
        createPlayer: FakeVoicePlayer.new,
        onShare: (path) async => shared.add(path),
      ),
    ]);
    expect(find.text('El mercado'), findsOneWidget);
    expect(find.text('Today · 1:05'), findsOneWidget);

    await tester.tap(find.byTooltip('Play recording'));
    await tester.pumpAndSettle();
    expect(find.text('Today · 0:07 / 1:05'), findsOneWidget);

    await tester.tap(find.byTooltip('Pause recording'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Play recording'), findsOneWidget);

    await tester.tap(find.byTooltip('Share recording'));
    expect(shared, [recording.path]);
  });

  testWidgets('starting one recording pauses the other', (tester) async {
    await pumpTiles(tester, [
      for (final id in [1, 2])
        RecordingTile(
          key: ValueKey(id),
          recording: recording,
          createPlayer: FakeVoicePlayer.new,
        ),
    ]);
    await tester.tap(find.byTooltip('Play recording').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Play recording'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Pause recording'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey(2)),
        matching: find.byTooltip('Pause recording'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('says when the file is not on this device', (tester) async {
    await pumpTiles(tester, [
      RecordingTile(
        recording: VoiceRecording(path: '${dir.path}/missing.m4a', seconds: 5),
        onShare: (_) async {},
      ),
    ]);

    expect(find.text(AppStrings.recordingUnavailable), findsOneWidget);
    expect(find.byTooltip('Share recording'), findsNothing);
  });

  testWidgets('plays an encrypted recording via a temporary decrypted copy', (
    tester,
  ) async {
    AttachmentVault.configuredKey = base64.encode(
      List<int>.generate(32, (i) => i + 1),
    );
    addTearDown(() => AttachmentVault.configuredKey = null);
    final vault = AttachmentVault(
      documentsDirectory: () async => dir,
      temporaryDirectory: () async => dir,
    );
    final encrypted = File('${dir.path}/entry_recordings/secure.m4a');
    await vault.writeEncrypted(encrypted.path, [1, 2, 3]);
    final player = FakeVoicePlayer();
    await pumpTiles(tester, [
      RecordingTile(
        recording: VoiceRecording(path: encrypted.path, seconds: 5),
        createPlayer: () => player,
        vault: vault,
      ),
    ]);

    await tester.tap(find.byTooltip('Play recording'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Pause recording'), findsOneWidget);
    expect(player.loadedPath, isNotNull);
    expect(player.loadedPath, isNot(encrypted.path));
    expect(File(player.loadedPath!).readAsBytesSync(), [1, 2, 3]);

    final tempPath = player.loadedPath!;
    await tester.pumpWidget(const SizedBox());
    expect(File(tempPath).existsSync(), isFalse);
    expect(
      AttachmentCipher.isEncryptedPayload(
        File(encrypted.path).readAsBytesSync(),
      ),
      isTrue,
    );
  });

  testWidgets('says when the file cannot be played', (tester) async {
    await pumpTiles(tester, [
      RecordingTile(
        recording: recording,
        createPlayer: () => FakeVoicePlayer()..fails = true,
      ),
    ]);
    await tester.tap(find.byTooltip('Play recording'));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.recordingUnavailable), findsOneWidget);
  });
}
