import 'dart:io';

import 'package:diary/services/security_service.dart';
import 'package:diary/services/voice_recorder.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:record/record.dart';

class MockAudioRecorder extends Mock implements AudioRecorder {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  late MockAudioRecorder device;
  late DeviceVoiceRecorder recorder;

  setUp(() {
    calls.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(SecurityService.windowChannel, (
      call,
    ) async {
      calls.add(call);
      return null;
    });
    device = MockAudioRecorder();
    recorder = DeviceVoiceRecorder(recorder: device);
    when(
      () => device.start(DeviceVoiceRecorder.config, path: 'voice.m4a'),
    ).thenAnswer((_) async {});
    when(() => device.stop()).thenAnswer((_) async => 'voice.m4a');
    when(() => device.dispose()).thenAnswer((_) async {});
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(SecurityService.windowChannel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('keeps the screen on only while recording', () async {
    when(() => device.hasPermission()).thenAnswer((_) async => true);

    expect(await recorder.start('voice.m4a'), isTrue);
    expect(calls.single.method, 'setKeepScreenOn');
    expect(calls.single.arguments, {'on': true});

    await recorder.stop();
    expect(calls.last.arguments, {'on': false});

    await recorder.dispose();
    verify(() => device.dispose()).called(1);
  });

  test('does not record without microphone access', () async {
    when(() => device.hasPermission()).thenAnswer((_) async => false);

    expect(await recorder.start('voice.m4a'), isFalse);

    verifyNever(
      () => device.start(DeviceVoiceRecorder.config, path: 'voice.m4a'),
    );
    expect(calls, isEmpty);
  });

  test('a missing channel does not stop a recording', () async {
    messenger.setMockMethodCallHandler(SecurityService.windowChannel, null);
    when(() => device.hasPermission()).thenAnswer((_) async => true);

    expect(await recorder.start('voice.m4a'), isTrue);
  });

  test('MainActivity handles setKeepScreenOn', () {
    final activity = File(
      'android/app/src/main/kotlin/com/shir0o/diary/MainActivity.kt',
    ).readAsStringSync();
    expect(activity, contains('"setKeepScreenOn"'));
    expect(
      activity,
      contains('addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)'),
    );
    expect(
      activity,
      contains('clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)'),
    );
  });
}
