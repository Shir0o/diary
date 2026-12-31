import 'dart:io';

import 'package:diary/config/app_strings.dart';
import 'package:diary/widgets/recording_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_voice.dart';

void main() {
  late Directory dir;
  late File recording;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('recording_tile');
    recording = File('${dir.path}/voice.m4a')..writeAsBytesSync([1, 2, 3]);
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> pumpTile(WidgetTester tester, RecordingTile tile) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: tile)));
    await tester.pump();
  }

  testWidgets('plays, pauses and shares a recording', (tester) async {
    final shared = <String>[];
    await pumpTile(
      tester,
      RecordingTile(
        path: recording.path,
        createPlayer: FakeVoicePlayer.new,
        onShare: (path) async => shared.add(path),
      ),
    );
    expect(find.text('1:05'), findsOneWidget);
    expect(find.byTooltip('Remove recording'), findsNothing);

    await tester.tap(find.byTooltip('Play recording'));
    await tester.pumpAndSettle();
    expect(find.text('0:07 / 1:05'), findsOneWidget);

    await tester.tap(find.byTooltip('Pause recording'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Play recording'), findsOneWidget);

    await tester.tap(find.byTooltip('Share recording'));
    expect(shared, [recording.path]);
  });

  testWidgets('says when the file is not on this device', (tester) async {
    await pumpTile(
      tester,
      RecordingTile(
        path: '${dir.path}/missing.m4a',
        createPlayer: FakeVoicePlayer.new,
      ),
    );

    expect(find.text(AppStrings.recordingUnavailable), findsOneWidget);
    expect(find.byTooltip('Share recording'), findsNothing);
  });

  testWidgets('says when the file cannot be played', (tester) async {
    await pumpTile(
      tester,
      RecordingTile(
        path: recording.path,
        createPlayer: () => FakeVoicePlayer()..fails = true,
      ),
    );

    expect(find.text(AppStrings.recordingUnavailable), findsOneWidget);
  });
}
