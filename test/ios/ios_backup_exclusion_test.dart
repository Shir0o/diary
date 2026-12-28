import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// On iOS the SQLCipher database and plaintext `entry_images` live in the
/// app's Documents directory, which is included in iCloud and computer backups
/// by default. Mirror Android's data extraction rules by excluding Documents
/// from backup.
void main() {
  final appDelegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();

  test('AppDelegate excludes Documents from device backups', () {
    expect(appDelegate, contains('isExcludedFromBackup = true'));
    expect(appDelegate, contains('.documentDirectory'));
    expect(appDelegate, contains('FileManager.default.urls'));
    expect(appDelegate, contains('setResourceValues'));
  });

  test('AppDelegate applies the backup exclusion at launch', () {
    final launchIndex = appDelegate.indexOf('didFinishLaunchingWithOptions');
    final excludeIndex = appDelegate.indexOf('excludeDocumentsFromBackup()');
    expect(launchIndex, greaterThanOrEqualTo(0));
    expect(excludeIndex, greaterThan(launchIndex));
  });

  test('AppDelegate excludes the preferences plist from device backups', () {
    expect(appDelegate, contains('excludePreferencesFromBackup()'));
    expect(appDelegate, contains('.libraryDirectory'));
    expect(appDelegate, contains('Preferences'));
    expect(appDelegate, contains('isExcludedFromBackup = true'));
    final launchIndex = appDelegate.indexOf('didFinishLaunchingWithOptions');
    final excludeIndex = appDelegate.indexOf('excludePreferencesFromBackup()');
    expect(launchIndex, greaterThanOrEqualTo(0));
    expect(excludeIndex, greaterThan(launchIndex));
  });
}
