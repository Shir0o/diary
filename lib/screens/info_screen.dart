import 'package:flutter/material.dart';

import '../helpers/font_helper.dart';
import '../widgets/skeleton_loader.dart';

class InfoScreen extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<InfoSection> sections;
  final VoidCallback onBackPressed;
  final bool isLoading;

  const InfoScreen({
    super.key,
    required this.title,
    required this.icon,
    required this.sections,
    required this.onBackPressed,
    this.isLoading = false,
  });

  factory InfoScreen.help({
    required VoidCallback onBackPressed,
    bool isLoading = false,
  }) {
    return InfoScreen(
      title: 'Help',
      icon: Icons.help_outline,
      onBackPressed: onBackPressed,
      isLoading: isLoading,
      sections: const [
        InfoSection(
          title: 'Writing entries',
          body:
              'Use the add button to write a new entry. Tap an existing entry to edit its text.',
        ),
        InfoSection(
          title: 'Reviewing your diary',
          body:
              'Timeline shows entries by date. Calendar filters entries by the selected day. Analytics summarizes entry count, streaks, mood, and weekly activity.',
        ),
        InfoSection(
          title: 'Backup and privacy',
          body:
              'All diary entries are stored locally on this device in an encrypted SQLite database on supported mobile platforms. The developers have no server backend and zero access to your database or files. Cloud backup controls and Google Drive sync options can be managed in Settings, including the full Privacy Policy and data export/deletion tools.',
        ),
        InfoSection(
          title: 'Security and biometrics',
          body:
              'To prevent unauthorized access, you can enable Biometric Lock in Settings. Authentication is handled entirely on-device by your operating system\'s secure biometric API (Face ID, Touch ID, or fingerprint lock), ensuring your data remains private and local.',
        ),
      ],
    );
  }

  factory InfoScreen.about({
    required VoidCallback onBackPressed,
    bool isLoading = false,
  }) {
    return InfoScreen(
      title: 'About',
      icon: Icons.info_outline,
      onBackPressed: onBackPressed,
      isLoading: isLoading,
      sections: const [
        InfoSection(
          title: 'Diary',
          body:
              'A private journal for writing, reviewing, and reflecting on personal entries.',
        ),
        InfoSection(title: 'Version', body: '0.1.0'),
        InfoSection(
          title: 'Privacy Declaration',
          body:
              'We believe your thoughts should remain yours. The Diary app is built on privacy-first principles:\n\n'
              '• No tracking, analytics, or external ads.\n'
              '• Full offline functionality: no account is required and no remote servers are used.\n'
              '• Google Drive synchronization is entirely optional, secure, and direct—meaning data is transferred directly between your device and your personal Google Drive app directory.\n'
              '• The full Privacy Policy and Notice at Collection are available in Settings → Privacy Policy.',
        ),
      ],
    );
  }

  factory InfoScreen.privacy({
    required VoidCallback onBackPressed,
    bool isLoading = false,
  }) {
    return InfoScreen(
      title: 'Privacy Policy',
      icon: Icons.privacy_tip_outlined,
      onBackPressed: onBackPressed,
      isLoading: isLoading,
      sections: const [
        InfoSection(
          title: 'Privacy Policy & Notice at Collection',
          body:
              'Last updated: December 16, 2026. This policy explains what Diary handles, why, how long it is kept, and the choices available to you. We do not sell personal information and do not use third-party advertising or analytics trackers.',
        ),
        InfoSection(
          title: 'Data stored on your device',
          body:
              'Diary stores your entry text, dates, moods, tags, location labels, and photo attachments in a local SQLite database and local documents directory. On supported mobile platforms the database is encrypted at rest with SQLCipher using a random 256-bit key kept in platform secure storage (Android Keystore / iOS Keychain), protected by your device lock and the app\'s optional biometric lock. App settings are stored in local preferences.',
        ),
        InfoSection(
          title: 'Requests that can leave your device',
          body:
              '• Address and reverse geocoding (optional): when you request a location name or search for an address, the app sends the relevant coordinates or search text to OpenStreetMap\'s Nominatim service at nominatim.openstreetmap.org. The developer does not operate that service or receive the response.\n'
              '• Speech-to-text (optional): dictation uses your device operating system\'s speech-recognition service. The developer does not store dictation audio.\n'
              '• Google Sign-In and Drive backup (optional): silent sign-in at launch is skipped unless you opt into cloud sync. The backup starts only after you set a backup passphrase (at least 12 characters). It is encrypted on your device with AES-256-GCM under a random backup key; that key is protected by your passphrase (Argon2id) and by a one-time recovery code. Neither the passphrase nor the recovery code is stored or sent anywhere; the backup key is kept in platform secure storage on devices you set up. The encrypted backup is kept in the hidden app-data folder of your Google Drive (drive.appdata access), which other apps and the Drive file list do not show. The app also requests drive.file access, used only to read and then remove backups that older versions kept in visible My Drive. If you forget your passphrase and lose your recovery code and every device, nobody, including the developer, can recover the backup. This policy applies only if you enable sync.',
        ),
        InfoSection(
          title: 'Retention and your rights',
          body:
              'Entries stay on your device until you delete them, empty Trash, or auto-delete removes trashed entries after the retention period you choose (7, 30, or 90 days). Cloud backups stay in your Google Drive\'s hidden app-data folder until you delete all data in Settings, replace the cloud backup, or disconnect Diary from your Google account (Drive settings → Manage apps), which removes its hidden app data. You can export all entries (including archived and trashed) with photo attachments and delete all local and Google Drive data from Settings → Privacy & data. For other requests or questions, open an issue at https://github.com/Shir0o/diary/issues (see SECURITY.md for sensitive reports).',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: Text(
          title,
          style: safeGoogleFont(
            'Inter',
            fontWeight: FontWeight.bold,
            color: colorScheme.onSurface,
          ),
        ),
        centerTitle: true,
        backgroundColor: colorScheme.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: colorScheme.onSurface),
          tooltip: 'Back',
          onPressed: onBackPressed,
        ),
      ),
      body: isLoading
          ? const InfoScreenSkeleton()
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Icon(icon, size: 48, color: colorScheme.primary),
                const SizedBox(height: 16),
                for (final section in sections)
                  Card(
                    elevation: 0,
                    color: colorScheme.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                      side: BorderSide(
                        color: colorScheme.outline.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            section.title,
                            style: safeGoogleFont(
                              'Inter',
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            section.body,
                            style: safeGoogleFont(
                              'Inter',
                              fontSize: 14,
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.75,
                              ),
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class InfoSection {
  final String title;
  final String body;

  const InfoSection({required this.title, required this.body});
}
