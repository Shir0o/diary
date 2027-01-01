import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final policy = File(
    'docs/PRIVACY.md',
  ).readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');

  test('policy keeps the same Last updated date as the in-app policy', () {
    expect(policy, contains('**Last updated:** January 1, 2027'));
  });

  test('policy discloses older Drive backups and Replace cloud backup', () {
    expect(policy, contains('**Older backups:**'));
    expect(policy, contains('diary.jsonl'));
    expect(policy, contains('diary_backup.db'));
    expect(policy, contains('including their old revisions'));
    expect(policy, contains('**Replace cloud backup**'));
    expect(policy, contains('overwrites that backup with the entries on this'));
    expect(
      policy,
      contains('A backup made by a newer version of Diary is never replaced'),
    );
  });

  test('Notice at Collection gives retention for every data category', () {
    expect(policy, contains('**Display name:**'));
    expect(policy, contains('**Google account profile details:**'));
    expect(policy, contains('**Typed location and search text:**'));
    expect(policy, contains('**Speech audio:**'));
  });

  test('policy discloses Android and iOS backup exclusions', () {
    expect(policy, contains('excluded from cloud backup and device transfer'));
    expect(policy, contains('excluded from device backups'));
  });

  test('policy discloses encrypted attachments and recordings', () {
    expect(policy, contains('voice recordings are encrypted at rest'));
    expect(policy, contains('AES-256-GCM encrypted files'));
    expect(policy, contains('`entry_recordings`'));
    expect(policy, contains('legacy plaintext attachments are encrypted'));
    expect(policy, contains('**What is not backed up:**'));
    expect(policy, contains('**Sharing a voice recording (optional):**'));
  });

  test('policy discloses local-only deletion when Drive deletion fails', () {
    expect(policy, contains('explicitly delete local data only'));
    expect(policy, contains('myaccount.google.com/permissions'));
  });

  test('policy discloses the neutral age screen and under-13 stop', () {
    expect(policy, contains('neutral age question'));
    expect(policy, contains('neutral age screen on first launch'));
    expect(policy, contains('users under 13 cannot continue'));
  });

  test('policy names a private rights channel and CPRA/CalOPPA rights', () {
    expect(policy, contains('yilongwang05@gmail.com'));
    expect(policy, contains('private channel'));
    expect(policy, contains('**Know and access**'));
    expect(policy, contains('**Correct**'));
    expect(policy, contains('**Opt out of the sale or sharing**'));
    expect(policy, contains('limit the use and disclosure of sensitive'));
    expect(policy, contains('**Non-discrimination**'));
    expect(policy, contains('**authorized agent**'));
    expect(policy, contains('10 business days'));
    expect(policy, contains('45 calendar days'));
    expect(policy, contains('45 additional days'));
    expect(policy, contains('California Shine the Light'));
  });

  test(
    'policy states iOS preferences and Keychain keys are excluded from backups',
    () {
      expect(policy, contains('app preferences'));
      expect(policy, contains('including your display name'));
      expect(policy, contains('this-device-only'));
      expect(policy, contains('Keychain accessibility'));
    },
  );
}
