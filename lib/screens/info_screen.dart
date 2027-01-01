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
          title: 'Recording yourself',
          body:
              'Tap the microphone on Speak, talk, and tap again to save. Recordings keeps your voice as you spoke it; nothing is transcribed. Open a recording to share or delete it.',
        ),
        InfoSection(
          title: 'Writing entries',
          body:
              'Use the add button on Written to write a new entry. Tap an existing entry to edit its text.',
        ),
        InfoSection(
          title: 'Reviewing your diary',
          body:
              'Written shows your written entries by date. Calendar filters entries by the selected day. Analytics summarizes entry count, streaks, mood, and weekly activity.',
        ),
        InfoSection(
          title: 'Backup and privacy',
          body:
              'Diary stores entries in a local SQLite database. On Android, iOS, and macOS that database is encrypted at rest with SQLCipher; on Linux, Windows, and web it is stored unencrypted. If SQLCipher setup or migration fails, Diary warns you at launch and uses an unencrypted database for that session until setup succeeds. Photo attachments and voice recordings are encrypted at rest with AES-256-GCM, while exported ZIP archives are plaintext. The developers have no server backend and no access to your database or files. Optional location lookup, dictation, and Google Drive sync contact those services only when you choose them. Full Privacy Policy and data export/deletion tools are in Settings.',
        ),
        InfoSection(
          title: 'Security and biometrics',
          body:
              'The biometric lock is an optional app-level gate on the app UI using your operating system\'s biometric API. It does not encrypt the database or protect the encryption key: on Android, iOS, and macOS the key is kept in platform secure storage and protected by your device lock, while Linux, Windows, and web use an unencrypted database; photo attachments and voice recordings are encrypted on all platforms with a key derived from the device key.',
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
              '• The local SQLite database is encrypted at rest with SQLCipher on Android, iOS, and macOS; Linux, Windows, and web store an unencrypted database. Photo attachments and voice recordings are encrypted at rest with AES-256-GCM; exported ZIPs are plaintext. The optional biometric lock gates the app UI and does not separately protect the encryption key.\n'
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
              'Last updated: January 1, 2027. This policy explains what Diary handles, why, how long it is kept, and the choices available to you. We do not sell personal information and do not use third-party advertising or analytics trackers. Diary also does not track you across websites, so browser Do Not Track and Global Privacy Control signals require no additional action; no cross-site tracking occurs.',
        ),
        InfoSection(
          title: 'Data stored on your device',
          body:
              'Diary stores your entry text, dates, moods, tags, location labels, photo attachments, and voice recordings in a local SQLite database and local documents directory, including archived and trashed entries. On Android, iOS, and macOS the database is encrypted at rest with SQLCipher using a random 256-bit key kept in platform secure storage (Android Keystore / iOS Keychain), protected by your device lock. The database key never leaves the device. On Linux, Windows, and web the database is stored unencrypted. If SQLCipher setup or migration fails, Diary warns you at launch and stores the database unencrypted for that session, then retries encryption on the next launch. Photo attachments and voice recordings are stored as AES-256-GCM encrypted files under an attachment key derived from the device key with HKDF-SHA256; legacy plaintext files are encrypted and removed at launch, and recordings are not transcribed. Images are decrypted in memory for display, and recordings are decrypted to a temporary playback file that is deleted when the player closes or you leave the entry, and stale playback copies are removed on the next launch; sharing a recording or exporting data creates a plaintext copy you choose to send. The optional biometric lock gates the app UI; it does not separately encrypt the database or key. While the lock is on, Android also blocks screenshots, screen recording and casting of the app. On Android, the local database, photo attachments and voice recordings folders, and app preferences are excluded from cloud backup and device transfer. On iOS, the database, photo attachments and voice recordings folders, and app preferences (including display name and deleted-entry IDs) are excluded from device backups (iCloud and computer backups), and the database and backup keys use this-device-only Keychain accessibility so they do not migrate to a new device or restore from backups. App settings are stored in local preferences.',
        ),
        InfoSection(
          title: 'Requests that can leave your device',
          body:
              '• Address and reverse geocoding (optional): when you request a location name or search for an address, the app sends the relevant coordinates or search text to OpenStreetMap\'s Nominatim service at nominatim.openstreetmap.org. The developer does not operate that service or receive the response. Raw coordinates are not stored when the lookup fails.\n'
              '• Speech-to-text (optional): dictation uses your device operating system\'s speech-recognition service. The developer does not receive or store dictation audio.\n'
              '• Sharing a voice recording (optional): a recording leaves the app only when you tap Share recording and pick an app, or export your data. The app you pick then handles the file under its own policy.\n'
              '• Google Sign-In (optional): when you choose to sign in with Google for optional Drive sync, the app handles your Google account profile details (name, email address, profile photo). Silent sign-in at launch is skipped unless you opt into cloud sync. The app requests Google Drive drive.appdata access for its hidden app-data folder and, while older backups remain, drive.file access to read and remove the files older versions created in visible My Drive. It cannot see your other Drive files. You can sign out at any time in Settings. See "Encrypted Drive backup" below for what happens to your backups.\n'
              'The developer has no backend server and does not receive your diary entries, attachments, or location requests.',
        ),
        InfoSection(
          title: 'Encrypted Drive backup',
          body:
              '• Opt-in and encryption: the backup starts only after you sign in and set a backup passphrase (at least 12 characters). Entries are encrypted on your device with AES-256-GCM under a random 256-bit backup key. That key is kept in platform secure storage on devices you set up and stored in the backup only in wrapped form: once with a key derived from your passphrase (Argon2id, after Unicode NFC normalisation), and once with a key derived from a one-time recovery code. Neither the passphrase nor the recovery code is stored or sent anywhere. The developer cannot decrypt your backup. Photo attachments and voice recordings are not part of it.\n'
              '• Restoring and changing the passphrase: restoring on a new phone needs your passphrase or recovery code. If you forget both and lose every device that holds the backup key, nobody, including the developer, can recover the backup. Changing the passphrase creates a new backup key and recovery code and uploads a backup under it; old secrets no longer unlock new uploads, other devices must enter the new passphrase or recovery code on their next sync, and copies of earlier backups remain readable with the old secrets.\n'
              '• Where it lives: the encrypted backup is kept in the hidden app-data folder of your Google Drive (drive.appdata access), which other apps and the Drive file list do not show.\n'
              '• Older backups: Diary 0.5.0 and earlier kept diary.jsonl or diary_backup.db in visible My Drive. The app uses drive.file access only to read and remove them: after the encrypted backup is uploaded and checked, Diary merges and permanently deletes those files, including their old revisions. A diary.jsonl encrypted by another phone on 0.5.0 can\'t be read by this phone, so it is left in place until you choose Replace cloud backup or Delete all data while signed in.\n'
              '• Replace cloud backup (Settings → Cloud sync): this is for a cloud backup this phone can\'t open because you forgot the passphrase and the recovery code, or this phone lost its key. It overwrites that backup with the entries on this phone, then deletes older backups this phone can\'t read. If this phone can read the cloud backup, it is merged instead and nothing is lost. A backup made by a newer version of Diary is never replaced.',
        ),
        InfoSection(
          title: 'Retention and your rights',
          body:
              'Entries and their photo attachments and voice recordings stay on your device until you delete them, empty Trash, or auto-delete removes trashed entries after the retention period you choose (7, 30, or 90 days). Permanently deleted entries and their local photos and voice recordings are removed from the device. Display name stays in local preferences on this device until you change it or delete all data. Google account profile details are read from Google only while you sign in to show your account and authorize Drive sync and are not stored by the developer. Typed location or search text is sent to OpenStreetMap\'s Nominatim service only for the lookup you request and is not kept by the developer; a returned place label stays with that entry until you change or delete it. Speech audio is handled by your device\'s speech-recognition service and is not stored by the developer. Cloud backups stay in your Google Drive\'s hidden app-data folder until you delete all data in Settings while signed in, or disconnect Diary from your Google account (Drive settings → Manage apps), which removes its hidden app data. If you are signed out, Delete all data keeps the cloud backup and warns you before and after; sign in and run Delete all data again to remove it. If you are signed in but Drive deletion fails because you are offline or your access expired or was revoked, Diary warns you before deleting anything and lets you either retry later or explicitly delete local data only; the cloud backup then stays until you sign in and delete all data again or revoke Diary\'s access in your Google Account settings. You can export all entries (including archived and trashed), photo attachments, and voice recordings as a plaintext ZIP that the app deletes after the share sheet closes, and delete all data—entries, photos, voice recordings, display name, local sync preferences and this device\'s backup key, plus your Google Drive backup and older diary.jsonl and diary_backup.db files when signed in—from Settings → Privacy & data.',
        ),
        InfoSection(
          title: 'Your privacy rights',
          body:
              'If you are a California resident, you have the right to know/access, delete, correct, and get a portable copy of your personal information; to opt out of the sale or sharing of personal information and limit the use of sensitive personal information; to be free from discrimination for exercising these rights; and to use an authorized agent. Diary does not sell or share personal information, does not use sensitive personal information to infer characteristics, and has no third-party advertising, analytics, or cross-site trackers.\n'
              'To exercise these rights, export or delete data in Settings → Privacy & data. For other requests or questions, email yilongwang05@gmail.com with "Diary privacy request" in the subject line. That is a private channel; do not include diary entries or other sensitive content. Issues at github.com/Shir0o/diary/issues are public, so do not use them for sensitive requests; SECURITY.md explains GitHub private vulnerability reporting for security issues.\n'
              'Verification and response timing: we may ask for information needed to confirm your identity or authority, will acknowledge requests within 10 business days, and will respond within 45 calendar days of receiving them (extendable once by up to 45 additional days with notice).\n'
              'California Shine the Light: Diary does not disclose personal information to third parties for direct marketing.',
        ),
        InfoSection(
          title: 'Children\'s privacy',
          body:
              'Diary is not directed at children under 13 and does not knowingly collect personal information from children. A neutral age screen on first launch asks your age before any personal information is collected, and users under 13 cannot continue. Users who have not yet passed the age screen cannot start Google Sign-In.',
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
