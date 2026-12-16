import 'dart:io';

import 'package:diary/services/security_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    calls.clear();
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(SecurityService.windowChannel, (
      call,
    ) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(SecurityService.windowChannel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('toggling the lock sets and clears FLAG_SECURE on Android', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final service = SecurityService();

    await service.setBiometricLockEnabled(true);
    await service.setBiometricLockEnabled(false);

    expect(calls.map((c) => c.method), ['setSecure', 'setSecure']);
    expect(calls.map((c) => c.arguments), [
      {'secure': true},
      {'secure': false},
    ]);
  });

  test('startup applies the stored setting', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({'biometric_lock_enabled': true});

    await SecurityService().applyStoredSecureWindow();

    expect(calls.single.arguments, {'secure': true});
  });

  test('other platforms never call the channel', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

    await SecurityService().setBiometricLockEnabled(true);

    expect(calls, isEmpty);
  });

  test('a missing channel does not break the toggle', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(SecurityService.windowChannel, null);

    await SecurityService().setBiometricLockEnabled(true);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('biometric_lock_enabled'), isTrue);
  });

  test('MainActivity handles setSecure with FLAG_SECURE', () {
    final activity = File(
      'android/app/src/main/kotlin/com/shir0o/diary/MainActivity.kt',
    ).readAsStringSync();
    expect(activity, contains('"${SecurityService.windowChannel.name}"'));
    expect(activity, contains('"setSecure"'));
    expect(
      activity,
      contains('addFlags(WindowManager.LayoutParams.FLAG_SECURE)'),
    );
    expect(
      activity,
      contains('clearFlags(WindowManager.LayoutParams.FLAG_SECURE)'),
    );
  });
}
