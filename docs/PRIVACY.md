# Diary Privacy Policy and Notice at Collection

**Last updated:** December 17, 2026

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

On first launch, before asking for your display name, the app shows a
Notice at Collection summarizing these categories and purposes.

**Purposes**

- Store and display your diary entries locally.
- Look up location names when you request them.
- Transcribe speech when you request dictation.
- Back up and sync entries to your own Google Drive app folder when you opt in.
- Export or delete your data when you ask the app to do so.

**Retention**

Entries remain on your device until you delete them, empty Trash, or
auto-delete removes trashed entries after the retention period you select
(7, 30, or 90 days). Cloud backups remain in your Google Drive app folder
until you delete all data in Settings or remove them from Drive.

**How to exercise your rights**

You can export all entries and delete all local and Google Drive data from
Settings. For other requests or questions, open an issue at
https://github.com/Shir0o/diary/issues (see `SECURITY.md` for sensitive
reports). We do not sell personal information and do not use third-party
advertising or analytics trackers.

## What the app stores locally

- All diary entries (including archived and trashed entries) and their
  metadata, stored in a local SQLite database.
- Photo attachments you add, copied into the app's local documents directory
  as ordinary image files.
- App settings (including your display name and sync preferences) in local
  preferences.
- A random 256-bit encryption key stored in platform secure storage
  (Android Keystore / iOS Keychain), protected by your device lock.

On Android, iOS, and macOS the local SQLite database is encrypted at rest
with SQLCipher using that key. On Linux, Windows, and web the local SQLite
database is stored unencrypted. Photo attachments are not encrypted on any
platform. Drive backup payloads are encrypted with AES-256-GCM before upload.
The optional biometric lock gates the app's UI; it does not separately
encrypt the database or key, which remain protected by your device lock and
the operating system's secure storage.

## Processing that can leave your device

- **Address and reverse geocoding (optional):** When you ask the app to find
  your current location or search for an address, the app sends the relevant
  coordinates or search text to OpenStreetMap's Nominatim service at
  `https://nominatim.openstreetmap.org`. The developer does not operate a
  server for this request and does not receive the response. If the lookup
  fails, the app leaves the location blank instead of storing raw
  coordinates.
- **Speech-to-text (optional):** Dictation uses your device operating
  system's speech-recognition service through the `speech_to_text` plugin.
  Processing behavior depends on your platform and device speech settings;
  the developer does not store dictation audio.
- **Google Sign-In and Google Drive sync (optional):** You can choose to sign
  in and enable auto-sync. Silent sign-in at launch is skipped unless you have
  opted into cloud sync. The app requests Google Drive `drive.file` access and
  reads/writes only its own backup files in your Drive. Backups are encrypted
  before upload. You can sign out at any time in Settings.

The developer has no backend server and does not receive your diary entries,
attachments, or location requests.

## Data export and deletion

- **Export:** Settings → Privacy & data → Export data writes a plaintext zip
  containing `diary_export.jsonl` (all entries, including archived and
  trashed) and your local photo attachments, then opens the system share
  sheet so you can save or send it. The app deletes the temporary zip after
  the share sheet closes.
- **Delete all data:** Settings → Privacy & data → Delete all data
  permanently deletes all local entries, their copied attachment files, any
  other files in the app's attachment directory, your display name, and
  local sync preferences. If you are signed in, it also deletes the
  `diary.jsonl` and legacy `diary_backup.db` backup files from your Google
  Drive app folder. If you are signed out, the app warns that your Google
  Drive backup is kept until you sign in and delete it.

## Do Not Track and Global Privacy Control

Diary does not track you across websites, does not use cookies or
third-party advertising or analytics trackers, and does not sell personal
information. Because the app collects no cross-site browsing data, browser
Do Not Track and Global Privacy Control signals require no additional action:
no cross-site tracking occurs.

## Children's privacy

Diary is not directed at children under 13 and does not knowingly collect
personal information from children.

## Changes

If this policy changes, the updated version will be published in this
repository and in the app's Privacy Policy screen.
