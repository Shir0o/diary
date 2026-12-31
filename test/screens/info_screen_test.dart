import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diary/screens/info_screen.dart';
import 'package:diary/config/app_config.dart';

void main() {
  group('InfoScreen Widget Tests', () {
    testWidgets('Help screen renders all expected sections', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());
      bool backPressed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: InfoScreen.help(onBackPressed: () => backPressed = true),
        ),
      );

      // Verify basic app bar and title
      expect(find.text('Help'), findsOneWidget);
      expect(find.byIcon(Icons.help_outline), findsOneWidget);

      // Verify specific section titles and contents
      expect(find.text('Writing entries'), findsOneWidget);
      expect(find.text('Reviewing your diary'), findsOneWidget);
      expect(find.text('Backup and privacy'), findsOneWidget);
      expect(find.text('Security and biometrics'), findsOneWidget);

      expect(find.textContaining('SQLCipher'), findsOneWidget);
      expect(find.textContaining('biometric API'), findsOneWidget);
      expect(
        find.textContaining('does not encrypt the database'),
        findsOneWidget,
      );

      // Test back button
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(backPressed, isTrue);
    });

    testWidgets('About screen renders all expected sections', (
      WidgetTester tester,
    ) async {
      bool backPressed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: InfoScreen.about(onBackPressed: () => backPressed = true),
        ),
      );

      // Verify basic app bar and title
      expect(find.text('About'), findsOneWidget);
      expect(find.byIcon(Icons.info_outline), findsOneWidget);

      // Verify specific section titles
      expect(find.text('Diary'), findsOneWidget);
      expect(find.text('Version'), findsOneWidget);
      expect(find.text('Privacy Declaration'), findsOneWidget);

      expect(find.text(AppConfig.appVersion), findsOneWidget);
      expect(find.textContaining('privacy-first principles'), findsOneWidget);
      expect(
        find.textContaining('Google Drive synchronization'),
        findsOneWidget,
      );
      expect(find.textContaining('no remote servers'), findsNothing);
      expect(find.textContaining('Linux, Windows, and web'), findsOneWidget);

      // Test back button
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(backPressed, isTrue);
    });

    testWidgets('Privacy Policy screen renders policy and notice sections', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(800, 6000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(home: InfoScreen.privacy(onBackPressed: () {})),
      );

      expect(find.text('Privacy Policy'), findsOneWidget);
      expect(
        find.text('Privacy Policy & Notice at Collection'),
        findsOneWidget,
      );
      expect(find.text('Data stored on your device'), findsOneWidget);
      expect(find.text('Requests that can leave your device'), findsOneWidget);
      expect(find.text('Encrypted Drive backup'), findsOneWidget);
      expect(find.text('Retention and your rights'), findsOneWidget);
      expect(find.textContaining('December 31, 2026'), findsOneWidget);
      expect(find.textContaining('SQLCipher'), findsOneWidget);
      expect(
        find.textContaining('stores the database unencrypted for that session'),
        findsOneWidget,
      );
      expect(
        find.textContaining('The database key never leaves the device'),
        findsOneWidget,
      );
      expect(
        find.textContaining('excluded from device backups'),
        findsOneWidget,
      );
      expect(find.textContaining('Nominatim'), findsWidgets);
      expect(find.textContaining('export all entries'), findsOneWidget);
      expect(find.textContaining('Do Not Track'), findsOneWidget);
      expect(find.textContaining('plaintext ZIP'), findsOneWidget);
      expect(
        find.textContaining('Raw coordinates are not stored'),
        findsOneWidget,
      );
      expect(find.textContaining('Older backups'), findsOneWidget);
      expect(find.textContaining('diary.jsonl'), findsWidgets);
      expect(find.textContaining('diary_backup.db'), findsWidgets);
      expect(
        find.textContaining('including their old revisions'),
        findsOneWidget,
      );
      expect(find.textContaining('Replace cloud backup'), findsOneWidget);
      expect(
        find.textContaining(
          'overwrites that backup with the entries on this phone',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'A backup made by a newer version of Diary is never replaced',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Display name stays in local preferences'),
        findsOneWidget,
      );
      expect(find.textContaining('Speech audio is handled'), findsOneWidget);
      expect(
        find.textContaining(
          'signed out, Delete all data keeps the cloud backup',
        ),
        findsOneWidget,
      );
      expect(find.text('Your privacy rights'), findsOneWidget);
      expect(find.textContaining('yilongwang05@gmail.com'), findsOneWidget);
      expect(find.textContaining('private channel'), findsOneWidget);
      expect(find.textContaining('authorized agent'), findsOneWidget);
      expect(find.textContaining('10 business days'), findsOneWidget);
      expect(find.textContaining('45 calendar days'), findsOneWidget);
      expect(find.textContaining('Shine the Light'), findsOneWidget);
      expect(
        find.textContaining('including display name and deleted-entry IDs'),
        findsOneWidget,
      );
      expect(find.textContaining('this-device-only'), findsOneWidget);
    });
  });
}
