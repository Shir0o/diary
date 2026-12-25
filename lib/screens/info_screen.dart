import 'package:flutter/material.dart';

import '../config/app_config.dart';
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
              'Diary stores entries in a local SQLite database. On Android, iOS, and macOS that database is encrypted at rest with SQLCipher; on Linux, Windows, and web it is stored unencrypted. If SQLCipher setup or migration fails, Diary warns you at launch and uses an unencrypted database for that session until setup succeeds. Photo attachments and exported ZIP archives are plaintext files in app storage and are not encrypted. The developers have no server backend and no access to your database or files. Optional location lookup, dictation, and Google Drive sync contact those services only when you choose them. Full Privacy Policy and data export/deletion tools are in Settings.',
        ),
        InfoSection(
          title: 'Security and biometrics',
          body:
              'The biometric lock is an optional app-level gate on the app UI using your operating system\'s biometric API. It does not encrypt the database or protect the encryption key: on Android, iOS, and macOS the key is kept in platform secure storage and protected by your device lock, while Linux, Windows, and web use an unencrypted database and attachments are never encrypted.',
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
      sections: [
        const InfoSection(
          title: 'Diary',
          body:
              'A private journal for writing, reviewing, and reflecting on personal entries.',
        ),
        InfoSection(title: 'Version', body: AppConfig.appVersion),
        const InfoSection(
          title: 'Privacy Declaration',
          body:
              'We believe your thoughts should remain yours. The Diary app is built on privacy-first principles:\n\n'
              '• No tracking, analytics, or external ads.\n'
              '• No account is required and the developer operates no backend server. Optional location lookup (OpenStreetMap Nominatim), device speech recognition, and Google Drive sync contact those services only when you choose them.\n'
              '• Google Drive synchronization is optional and direct—data is transferred between your device and your personal Google Drive app directory, with backup payloads encrypted with AES-256-GCM before upload.\n'
              '• The local SQLite database is encrypted at rest with SQLCipher on Android, iOS, and macOS; Linux, Windows, and web store an unencrypted database. Photo attachments and exported ZIPs are plaintext. The optional biometric lock gates the app UI and does not separately protect the encryption key.\n'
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
              'Last updated: December 22, 2026. This policy explains what Diary handles, why, how long it is kept, and the choices available to you. We do not sell personal information and do not use third-party advertising or analytics trackers. Diary also does not track you across websites, so browser Do Not Track and Global Privacy Control signals require no additional action; no cross-site tracking occurs.',
        ),
        InfoSection(
          title: 'Data stored on your device',
          body:
              'Diary stores your entry text, dates, moods, tags, location labels, and photo attachments in a local SQLite database and local documents directory. On Android, iOS, and macOS the database is encrypted at rest with SQLCipher using a random 256-bit key kept in platform secure storage (Android Keystore / iOS Keychain), protected by your device lock. On Linux, Windows, and web the database is stored unencrypted. If SQLCipher setup or migration fails, Diary warns you at launch and stores the database unencrypted for that session, then retries encryption on the next launch. Photo attachments are stored as ordinary image files and are not encrypted. The optional biometric lock gates the app UI; it does not separately encrypt the database or key. App settings are stored in local preferences.',
        ),
        InfoSection(
          title: 'Requests that can leave your device',
          body:
              '• Address and reverse geocoding (optional): when you request a location name or search for an address, the app sends the relevant coordinates or search text to OpenStreetMap\'s Nominatim service at nominatim.openstreetmap.org. The developer does not operate that service or receive the response. Raw coordinates are not stored when the lookup fails.\n'
              '• Speech-to-text (optional): dictation uses your device operating system\'s speech-recognition service. The developer does not store dictation audio.\n'
              '• Google Sign-In and Drive backup (optional): when you choose to sign in with Google for optional Drive sync, the app handles your Google account profile details (name, email address, profile photo). Silent sign-in at launch is skipped unless you opt into cloud sync. The backup starts only after you set a backup passphrase (at least 12 characters). It is encrypted on your device with AES-256-GCM under a random backup key; that key is protected by your passphrase (Argon2id) and by a one-time recovery code. Neither the passphrase nor the recovery code is stored or sent anywhere; the backup key is kept in platform secure storage on devices you set up. The encrypted backup is kept in the hidden app-data folder of your Google Drive (drive.appdata access), which other apps and the Drive file list do not show. While older backups remain in visible My Drive, the app also requests drive.file access, used only to read and then remove them. Passphrases are Unicode-normalised (NFC) before key derivation. Changing the passphrase in Settings creates a new backup key and a new recovery code and uploads a backup under it; the old passphrase and old recovery code no longer unlock new uploads, other devices must enter the new passphrase or recovery code on their next sync, and copies of earlier backups remain readable with the old secrets. If you forget your passphrase and lose your recovery code and every device, nobody, including the developer, can recover the backup. This policy applies only if you enable sync.',
        ),
        InfoSection(
          title: 'Retention and your rights',
          body:
              'Entries stay on your device until you delete them, empty Trash, or auto-delete removes trashed entries after the retention period you choose (7, 30, or 90 days). Permanently deleted entries and their local photos are removed from the device. Cloud backups stay in your Google Drive\'s hidden app-data folder until you delete all data in Settings while signed in, or disconnect Diary from your Google account (Drive settings → Manage apps), which removes its hidden app data. You can export all entries (including archived and trashed) and photo attachments as a plaintext ZIP that the app deletes after the share sheet closes, and delete all data—entries, photos, display name, local sync preferences and this device\'s backup key, plus your Google Drive backup when signed in—from Settings → Privacy & data. For other requests or questions, open an issue at https://github.com/Shir0o/diary/issues (see SECURITY.md for sensitive reports).',
        ),
        InfoSection(
          title: 'Children\'s privacy',
          body:
              'Diary is not directed at children under 13 and does not knowingly collect personal information from children.',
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
