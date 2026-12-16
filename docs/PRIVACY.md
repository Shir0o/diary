# Diary Privacy Policy and Notice at Collection

**Last updated:** December 16, 2026

Diary is a personal journaling app that keeps your entries on your device by
default. This policy explains what data the app handles, why, how long it is
kept, and the choices available to you.

## Notice at Collection

**Categories of personal information collected or processed**

- Diary content you create: entry text, dates, moods, tags, location labels,
  and photo attachments you add.
- Address or place text you type or request through the optional location
  picker, and device coordinates used to look up a place name.
- Speech audio when you choose to use dictation, handled through your device
  operating system's speech-recognition service.
- Google account profile details (name, email address, profile photo) when you
  choose to sign in with Google for optional Drive sync.
- App settings such as theme, display name, biometric-lock preference, trash
  retention period, and sync preferences.

**Purposes**

- Store and display your diary entries locally.
- Look up location names when you request them.
- Transcribe speech when you request dictation.
- Back up and sync entries, encrypted with a passphrase only you know, to the
  hidden app-data folder of your own Google Drive when you opt in.
- Export or delete your data when you ask the app to do so.

**Retention**

Entries remain on your device until you delete them, empty Trash, or
auto-delete removes trashed entries after the retention period you select
(7, 30, or 90 days). Cloud backups remain in the hidden app-data folder of your
Google Drive until you delete all data in Settings, replace the cloud backup,
or disconnect Diary from your Google account (Drive settings → Manage apps),
which removes its hidden app data.

**How to exercise your rights**

You can export all entries and delete all local and Google Drive data from
Settings. For other requests or questions, open an issue at
https://github.com/Shir0o/diary/issues (see `SECURITY.md` for sensitive
reports). We do not sell personal information and do not use third-party
advertising or analytics trackers.

## What the app stores locally

- All diary entries (including archived and trashed entries) and their
  metadata, stored in a local SQLite database.
- Photo attachments you add, copied into the app's local documents directory.
- App settings in local preferences.
- A random 256-bit encryption key stored in platform secure storage
  (Android Keystore / iOS Keychain), protected by your device lock and the
  app's optional biometric lock.
- If you turn on Drive backup: a separate random 256-bit backup key, kept in
  platform secure storage, plus that key in wrapped (encrypted) form.

On supported mobile platforms the local SQLite database is encrypted at rest
with SQLCipher using the device key. That key never leaves the device.

While the biometric lock is on, Android hides Diary's screen from the recent
apps view and blocks screenshots, screen recording and casting.

## Encrypted Drive backup

- **Opt-in:** the backup starts only after you sign in, turn on Auto-sync and
  set a backup passphrase of at least 12 characters.
- **Encryption:** entries are compressed and encrypted on your device with
  AES-256-GCM under the random backup key. That key is stored in the backup
  only in wrapped form: once with a key derived from your passphrase
  (Argon2id), and once with a key derived from a one-time recovery code shown
  at setup.
- **What is never stored or sent:** your passphrase and your recovery code.
  The developer cannot decrypt your backup.
- **Restoring on a new phone** needs your passphrase or your recovery code. If
  you forget both and lose every device that holds the backup key, nobody can
  recover the backup.
- **Where it lives:** one file, `diary-backup.v2.bin`, in the hidden
  app-data folder of your Google Drive. Other apps and the Drive file list do
  not show it.
- **Older backups:** Diary 0.5.0 and earlier kept `diary.jsonl` or
  `diary_backup.db` in visible My Drive. After the encrypted backup is
  uploaded and checked, Diary merges and permanently deletes those files,
  including their old revisions. A `diary.jsonl` encrypted by another phone
  on 0.5.0 can't be read by this phone, so it is left in place until you
  choose Replace cloud backup or Delete all data.

## Processing that can leave your device

- **Address and reverse geocoding (optional):** When you ask the app to find
  your current location or search for an address, the app sends the relevant
  coordinates or search text to OpenStreetMap's Nominatim service at
  `https://nominatim.openstreetmap.org`. The developer does not operate a
  server for this request and does not receive the response.
- **Speech-to-text (optional):** Dictation uses your device operating
  system's speech-recognition service through the `speech_to_text` plugin.
  Processing behavior depends on your platform and device speech settings;
  the developer does not store dictation audio.
- **Google Sign-In and Google Drive sync (optional):** You can choose to sign
  in and enable auto-sync. Silent sign-in at launch is skipped unless you have
  opted into cloud sync. The app requests Google Drive `drive.appdata` access
  for its hidden app-data folder, and `drive.file` access, used only to read
  and remove the backup files older versions created in visible My Drive. It
  cannot see your other Drive files. Backups are encrypted with your
  passphrase before upload. You can sign out at any time in Settings.

The developer has no backend server and does not receive your diary entries,
attachments, or location requests.

## Data export and deletion

- **Export:** Settings → Privacy & data → Export data writes a zip containing
  `diary_export.jsonl` (all entries, including archived and trashed) and your
  local photo attachments, then opens the system share sheet so you can save
  or send it.
- **Delete all data:** Settings → Privacy & data → Delete all data
  permanently deletes all local entries and copied attachment files. If you
  are signed in, it also deletes the encrypted backup from your Drive's hidden
  app-data folder, any older `diary.jsonl` and `diary_backup.db` backup files
  from My Drive, and this device's copy of the backup key.
- **Replace cloud backup:** Settings → Cloud sync → Replace cloud backup with
  this device overwrites a cloud backup this device can't open with the
  entries on this device, then deletes older backups it can't read.

## Children's privacy

Diary is not directed at children under 13 and does not knowingly collect
personal information from children.

## Changes

If this policy changes, the updated version will be published in this
repository and in the app's Privacy Policy screen.
