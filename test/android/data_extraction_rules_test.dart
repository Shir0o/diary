import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Keystore keys never leave the device, so a database or secure-storage
/// prefs copied to a new phone would only arrive unreadable. Android 12+
/// ignores allowBackup="false" for device-to-device transfer.
void main() {
  final manifest = File(
    'android/app/src/main/AndroidManifest.xml',
  ).readAsStringSync();
  final rules = File(
    'android/app/src/main/res/xml/data_extraction_rules.xml',
  ).readAsStringSync();

  test('manifest points at the data extraction rules', () {
    expect(
      manifest,
      contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
    );
    expect(manifest, contains('android:allowBackup="false"'));
  });

  for (final section in ['cloud-backup', 'device-transfer']) {
    test('$section excludes the database and secure storage', () {
      final match = RegExp(
        '<$section>(.*?)</$section>',
        dotAll: true,
      ).firstMatch(rules);
      expect(match, isNotNull);
      final body = match!.group(1)!;

      expect(body, contains('<exclude domain="database" path="." />'));
      expect(
        body,
        contains('<exclude domain="root" path="app_flutter/entry_images" />'),
      );
      expect(
        body,
        contains(
          '<exclude domain="root" path="app_flutter/entry_recordings" />',
        ),
      );
      expect(
        body,
        contains(
          '<exclude domain="sharedpref" path="FlutterSharedPreferences.xml" />',
        ),
      );
      for (final prefs in [
        'FlutterSecureStorage.xml',
        'FlutterSecureKeyStorage.xml',
        'FlutterSecureStorageConfiguration.xml',
        'FlutterSecureStorageConfiguration:FlutterSecureStorage.xml',
      ]) {
        expect(body, contains('<exclude domain="sharedpref" path="$prefs" />'));
      }
    });
  }
}
