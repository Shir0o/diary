# Diary Privacy Policy and Notice at Collection

**Last updated:** January 1, 2027

Diary is a personal journaling app that keeps your entries on your device by
default. This policy explains what data the app handles, why, how long it is
kept, and the choices available to you.

## Notice at Collection

**Categories of personal information collected or processed**

- Diary content you create: entry text, dates, moods, tags, location labels,
  photo attachments, and voice recordings you add.
- Address or place text you type or request through the optional location
  picker, and device coordinates used to look up a place name.
- Speech audio when you choose to use dictation, handled through your device
  operating system's speech-recognition service (such as Google on Android or
  Apple on iOS), which may process the audio on its cloud servers unless
  on-device recognition is configured or supported on your device.
- Google account profile details (name, email address, profile photo) when you
  choose to sign in with Google for optional Drive sync.
- App settings such as theme, display name, biometric-lock preference, trash
  retention period, and sync preferences.

On first launch, the app asks a neutral age question before collecting personal
information and does not continue if you are under 13. Before asking for your
display name, it shows a Notice at Collection summarizing these categories and
purposes, the retention and no-sale/no-sharing statements, and a direct link to
this full Privacy Policy.

**Purposes**

- Store and display your diary entries, and play your voice recordings,
  locally.
- Look up location names when you request them.
- Transcribe speech when you request dictation.
- Back up and sync entries, encrypted with a passphrase only you know, to the
  hidden app-data folder of your own Google Drive when you opt in.
- Export or delete your data when you ask the app to do so.

**Retention**

- **Entries, photo attachments and voice recordings:** remain on your device
  until you delete them, empty Trash, or auto-delete removes trashed entries
  after the retention period you select (7, 30, or 90 days). Permanently
  deleted entries and their local photos and voice recordings are removed from
  the device.
- **Display name:** stored only in this device's local preferences and kept
  until you change it or delete all data in Settings.
- **Google account profile details:** read from Google when you sign in and
  used only while signed in to show your account and authorize Drive sync.
  The developer does not store them; they are cleared from the app when you
  sign out.
- **Typed location and search text:** sent to OpenStreetMap's Nominatim service
  only for the lookup you request and not kept by the developer. A returned
  place label is stored with that entry until you change or delete the entry.
- **Speech audio:** dictation audio is handled by your device operating
  system's speech-recognition service (such as Google on Android or Apple on
  iOS), which may process the audio on its cloud servers unless on-device
  recognition is configured or supported on your device. The developer does
  not receive or store the audio.
- **Cloud backups:** remain in the hidden app-data folder of your Google Drive
  until you delete all data in Settings while signed in, or disconnect Diary
  from your Google account (Drive settings → Manage apps), which removes its
  hidden app data.

**How to exercise your rights**

You can export all entries, correct your display name and entries, and delete
all local and Google Drive data from Settings.

For other requests or questions, email the maintainer at
**yilongwang05@gmail.com** with "Diary privacy request" in the subject line.
This is a private channel; please do not include diary entries or other
sensitive content in your message. Issues at
https://github.com/Shir0o/diary/issues are public, so do not use them for
sensitive requests or personal information. See `SECURITY.md` for GitHub's
private vulnerability reporting for security issues. We do not sell personal
information and do not use third-party advertising or analytics trackers.

If you are a California resident, you have the right to:

- **Know and access** the categories and specific pieces of personal
  information we have collected, their sources, purposes, and the categories
  of recipients we disclose them to.
- **Delete** personal information we hold about you (most of it is on your
  device; delete all data in Settings).
- **Correct** inaccurate personal information (edit entries or change your
  display name in Settings).
- **Portability** — export a copy of your data (Settings → Privacy & data →
  Export data).
- **Opt out of the sale or sharing** of personal information and **limit the
  use and disclosure of sensitive personal information**. Diary does not sell
  or share personal information, does not use sensitive personal information
  to infer characteristics, and has no third-party advertising, analytics, or
  cross-site trackers. Because no sale, sharing, or such use occurs, no
  opt-out or limit request is needed, though you may still submit one.
- **Non-discrimination** — we will not deny you service, charge you a
  different price, or provide a different level or quality of service for
  exercising your privacy rights.
- Use an **authorized agent** to submit a request on your behalf; we may ask
  for written proof of authorization.

**Verification and response timing:** Diary has no account and the developer
operates no server that stores your information, so most requests are
fulfilled on your device through the export and delete tools in Settings. For
requests sent by email, we may ask for the information needed to confirm your
identity or authority (for example, confirmation that you control the email
address you wrote from) before acting. We will acknowledge your request within
10 business days and respond within 45 calendar days of receiving it; we may
extend that period once by up to 45 additional days and will tell you if we
do.

**California Shine the Light:** California residents may request information
about personal information disclosed to third parties for direct marketing.
Diary does not disclose personal information to third parties for direct
marketing.

## What the app stores locally

- All diary entries (including archived and trashed entries) and their
  metadata, stored in a local SQLite database.
- Photo attachments you add, stored in the app's local documents directory
  as AES-256-GCM encrypted files.
- Voice recordings you add, stored in the app's local documents directory as
  AES-256-GCM encrypted audio files (.m4a). They are not transcribed.
- App settings (including your display name and sync preferences) in local
  preferences.
- A random 256-bit encryption key stored in platform secure storage
  (Android Keystore / iOS Keychain), protected by your device lock. A
  separate attachment file key is derived from it with HKDF-SHA256.
- If you turn on Drive backup: a separate random 256-bit backup key, kept in
  platform secure storage, plus that key in wrapped (encrypted) form.

On Android, iOS, and macOS the local SQLite database is encrypted at rest
with SQLCipher using that key. On Linux, Windows, and web the local SQLite
database is stored unencrypted. If SQLCipher setup or migration fails on
Android, iOS, or macOS, Diary warns you at launch and stores the database
unencrypted for that session, then retries encryption on the next launch.
Photo attachments and voice recordings are encrypted at rest on all platforms
with AES-256-GCM under the derived attachment key; legacy plaintext
attachments are encrypted and their plaintext originals are removed when the
app launches. Images are decrypted in memory while displayed. Recordings are
decrypted to a temporary file for playback that is deleted when the player
closes or you leave the entry, and stale playback copies are removed on the
next launch. Sharing a recording or exporting your data
creates a plaintext copy you choose to send. The database key never
leaves the device. The optional biometric lock gates the app's UI; it does not
separately encrypt the database or key, which remain protected by your device
lock and the operating system's secure storage. While the lock is on, Android
also blocks screenshots, screen recording and casting of the app.

On Android, the local database, `entry_images` and `entry_recordings` folders,
and app preferences are excluded from cloud backup and device transfer. On
iOS, the database, `entry_images` and `entry_recordings` folders, and app
preferences (including your display name and deleted-entry IDs) are excluded
from device backups (iCloud and computer backups). The database key and backup key are stored in the iOS Keychain with
this-device-only Keychain accessibility, so they do not migrate to a new device
and are not included in backups.

## Encrypted Drive backup

- **Opt-in:** the backup starts only after you sign in and set a backup
  passphrase of at least 12 characters. Turning on Auto-sync or tapping Sync
  now in Settings starts this setup.
- **Encryption:** entries are compressed and encrypted on your device with
  AES-256-GCM under the random backup key. That key is stored in the backup
  only in wrapped form: once with a key derived from your passphrase
  (Argon2id, after Unicode NFC normalisation), and once with a key derived
  from a one-time recovery code shown at setup or when the key is rotated.
- **What is not backed up:** photo attachments and voice recordings stay on
  the device. Use Export data to keep a copy of them.
- **What is never stored or sent:** your passphrase and your recovery code.
  The developer cannot decrypt your backup.
- **Restoring on a new phone** needs your passphrase or your recovery code. If
  you forget both and lose every device that holds the backup key, nobody can
  recover the backup.
- **Changing the passphrase** (Settings → Cloud sync) creates a new backup key
  and a new recovery code, then uploads a backup encrypted under the new key.
  Your old passphrase and old recovery code no longer unlock new uploads, and
  other devices will ask for the new passphrase or recovery code on their
  next sync. Copies of earlier backups remain readable with the old passphrase
  or recovery code.
- **Where it lives:** in the hidden app-data folder of your Google Drive
  (`drive.appdata` access). Other apps and the Drive file list do not show it.
- **Older backups:** Diary 0.5.0 and earlier kept `diary.jsonl` or
  `diary_backup.db` in visible My Drive. The app uses `drive.file` access only
  to read and remove them: after the encrypted backup is uploaded and checked,
  Diary merges and permanently deletes those files, including their old
  revisions. A `diary.jsonl` encrypted by another phone on 0.5.0 can't be read
  by this phone, so it is left in place until you choose Replace cloud backup
  or Delete all data while signed in.
- **Replace cloud backup** (Settings → Cloud sync) is for a cloud backup this
  phone can't open: you forgot the passphrase and the recovery code, or this
  phone lost its key. It overwrites that backup with the entries on this
  phone, then deletes older backups this phone can't read. If this phone can
  read the cloud backup, it is merged instead and nothing is lost. A backup
  made by a newer version of Diary is never replaced.

## Processing that can leave your device

- **Address and reverse geocoding (optional):** When you ask the app to find
  your current location or search for an address, the app sends the relevant
  coordinates or search text to OpenStreetMap's Nominatim service at
  `https://nominatim.openstreetmap.org`. The developer does not operate a
  server for this request and does not receive the response. If the lookup
  fails, the app leaves the location blank instead of storing raw
  coordinates.
- **Speech-to-text (optional):** Dictation uses your device operating
  system's speech-recognition service through the `speech_to_text` plugin
  (such as Google on Android or Apple on iOS). That service may process the
  audio on its cloud servers unless on-device recognition is configured or
  supported on your device; the developer does not receive or store dictation
  audio.
- **Sharing a voice recording (optional):** A recording leaves the app only
  when you tap Share recording and pick an app, or export your data. The app
  you pick then handles the file under its own policy.
- **Google Sign-In and Google Drive backup (optional):** You can choose to
  sign in and enable auto-sync. Silent sign-in at launch is skipped unless you
  have opted into cloud sync. The app requests Google Drive `drive.appdata`
  access for its hidden app-data folder and, while older backups remain,
  `drive.file` access to read and remove the files older versions created in
  visible My Drive. It cannot see your other Drive files. Backups are
  encrypted with your passphrase before upload (see "Encrypted Drive backup").
  You can sign out at any time in Settings.

The developer has no backend server and does not receive your diary entries,
attachments, or location requests.

## Data export and deletion

- **Export:** Settings → Privacy & data → Export data writes a plaintext zip
  containing `diary_export.jsonl` (all entries, including archived and
  trashed), decrypted copies of your local photo attachments and voice
  recordings, then opens the system share sheet so you can save or send it.
  The app deletes the temporary zip after the share sheet closes.
- **Delete all data:** Settings → Privacy & data → Delete all data
  permanently deletes all local entries, their copied attachment files, any
  other files in the app's attachment directory, your display name, and
  local sync preferences, and this device's copy of the backup key. If you
  are signed in, it first deletes the encrypted backup from your Drive's
  hidden app-data folder and any older `diary.jsonl` and `diary_backup.db`
  files from My Drive. If that cloud deletion fails because you are offline
  or your access expired or was revoked, Diary warns you before deleting
  anything and lets you either retry later or explicitly delete local data
  only; the cloud backup then remains until you sign in and delete all data
  again or revoke Diary's access at Google Account → Security → Third-party
  apps with account access (myaccount.google.com/permissions), which removes
  its hidden Drive data. If you are signed out, the cloud backup is not
  removed: the app warns before deleting and tells you afterwards. Sign in
  and run Delete all data again to remove it.

## Do Not Track and Global Privacy Control

Diary does not track you across websites, does not use cookies or
third-party advertising or analytics trackers, and does not sell personal
information. Because the app collects no cross-site browsing data, browser
Do Not Track and Global Privacy Control signals require no additional action:
no cross-site tracking occurs.

## Children's privacy

Diary is not directed at children under 13 and does not knowingly collect
personal information from children. A neutral age screen on first launch asks
your age before any personal information is collected, and users under 13
cannot continue.

## Changes

If this policy changes, the updated version will be published in this
repository and in the app's Privacy Policy screen.
