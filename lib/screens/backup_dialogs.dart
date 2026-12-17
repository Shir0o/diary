import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/backup_codec.dart';

/// Asks for a new backup passphrase, typed twice. Returns null on cancel.
Future<String?> showNewPassphraseDialog(
  BuildContext context, {
  String title = 'Set a backup passphrase',
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _NewPassphraseDialog(title: title),
  );
}

class _NewPassphraseDialog extends StatefulWidget {
  final String title;

  const _NewPassphraseDialog({required this.title});

  @override
  State<_NewPassphraseDialog> createState() => _NewPassphraseDialogState();
}

class _NewPassphraseDialogState extends State<_NewPassphraseDialog> {
  final _first = TextEditingController();
  final _second = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  void _submit() {
    final passphrase = _first.text;
    setState(() {
      if (!BackupCodec.isAcceptablePassphrase(passphrase)) {
        _error = 'Use at least ${BackupCodec.minPassphraseLength} characters.';
      } else if (passphrase != _second.text) {
        _error = "The passphrases don't match.";
      } else {
        _error = null;
      }
    });
    if (_error == null) Navigator.of(context).pop(passphrase);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Your Drive backup is encrypted with this passphrase. You need '
              'it, or your recovery code, to restore on a new phone. '
              'If you forget both and lose this phone, nobody can recover '
              'your backup.',
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('backup-passphrase'),
              controller: _first,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Passphrase',
                helperText:
                    'At least ${BackupCodec.minPassphraseLength} characters',
              ),
            ),
            TextField(
              key: const Key('backup-passphrase-confirm'),
              controller: _second,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Type it again',
                errorText: _error,
              ),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(onPressed: _submit, child: const Text('Continue')),
      ],
    );
  }
}

/// Shows a new recovery code once. Returns true only after the user confirms
/// they saved it. With [canCancel] false the dialog can only be closed after
/// saving, for a rotation that has already happened.
Future<bool> showRecoveryCodeDialog(
  BuildContext context,
  String code, {
  bool canCancel = true,
}) async {
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => PopScope(
      canPop: canCancel,
      child: _RecoveryCodeDialog(code: code, canCancel: canCancel),
    ),
  );
  return saved ?? false;
}

class _RecoveryCodeDialog extends StatefulWidget {
  final String code;
  final bool canCancel;

  const _RecoveryCodeDialog({required this.code, this.canCancel = true});

  @override
  State<_RecoveryCodeDialog> createState() => _RecoveryCodeDialogState();
}

class _RecoveryCodeDialogState extends State<_RecoveryCodeDialog> {
  /// How long a copied recovery code may stay on the clipboard.
  static const clipboardLifetime = Duration(seconds: 60);

  bool _saved = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    // Flutter can't mark clipboard data as sensitive, so clear it after a
    // minute if it still holds the code. The timer outlives the dialog.
    Timer(clipboardLifetime, clearRecoveryCodeFromClipboard(widget.code));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Save your recovery code'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'If you forget your passphrase, this code also unlocks your '
              'backup. Keep it somewhere safe, such as a password manager. '
              'It is shown only once.',
            ),
            const SizedBox(height: 16),
            SelectableText(
              widget.code,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            TextButton.icon(
              onPressed: _copy,
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Copy'),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _saved,
              onChanged: (value) => setState(() => _saved = value ?? false),
              title: const Text("I've saved my recovery code"),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.canCancel)
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
        TextButton(
          onPressed: _saved ? () => Navigator.of(context).pop(true) : null,
          child: const Text('Done'),
        ),
      ],
    );
  }
}

/// What the unlock dialog returned.
class UnlockResult {
  final BackupKeyMaterial? material;
  final bool usedRecoveryCode;

  /// The user can't unlock it and asked to replace the cloud backup.
  final bool replaceRequested;

  const UnlockResult.unlocked(this.material, {required this.usedRecoveryCode})
    : replaceRequested = false;

  const UnlockResult.replace()
    : material = null,
      usedRecoveryCode = false,
      replaceRequested = true;
}

/// Unlocks a downloaded cloud backup with its passphrase or recovery code.
/// The whole file is decrypted before the key is returned, so tampered
/// wrapped keys are never stored. Returns null on cancel. A wrong secret
/// writes nothing anywhere.
Future<UnlockResult?> showUnlockBackupDialog(
  BuildContext context,
  Uint8List backup,
) {
  return showDialog<UnlockResult>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _UnlockDialog(backup: backup),
  );
}

class _UnlockDialog extends StatefulWidget {
  final Uint8List backup;

  const _UnlockDialog({required this.backup});

  @override
  State<_UnlockDialog> createState() => _UnlockDialogState();
}

class _UnlockDialogState extends State<_UnlockDialog> {
  final _secret = TextEditingController();
  bool _useRecoveryCode = false;
  bool _working = false;
  String? _error;

  @override
  void dispose() {
    _secret.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final material = await BackupCodec.unlockAndVerify(
        widget.backup,
        _secret.text,
        recoveryCode: _useRecoveryCode,
      );
      if (!mounted) return;
      Navigator.of(context).pop(
        UnlockResult.unlocked(material, usedRecoveryCode: _useRecoveryCode),
      );
    } on WrongPassphraseException {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = _useRecoveryCode
            ? 'Incorrect recovery code.'
            : 'Incorrect passphrase.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = "This backup can't be read.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Unlock your cloud backup'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _useRecoveryCode
                  ? 'Enter the recovery code you saved when you set up the '
                        'backup.'
                  : 'Enter the backup passphrase you set on your other phone.',
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('backup-unlock-secret'),
              controller: _secret,
              obscureText: !_useRecoveryCode,
              enableSuggestions: false,
              autocorrect: false,
              enabled: !_working,
              decoration: InputDecoration(
                labelText: _useRecoveryCode ? 'Recovery code' : 'Passphrase',
                errorText: _error,
              ),
              onSubmitted: (_) => _working ? null : _unlock(),
            ),
            if (_working)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: LinearProgressIndicator(),
              ),
            TextButton(
              onPressed: _working
                  ? null
                  : () => setState(() {
                      _useRecoveryCode = !_useRecoveryCode;
                      _error = null;
                      _secret.clear();
                    }),
              child: Text(
                _useRecoveryCode
                    ? 'Use the passphrase instead'
                    : 'Use a recovery code instead',
              ),
            ),
            TextButton(
              onPressed: _working
                  ? null
                  : () =>
                        Navigator.of(context).pop(const UnlockResult.replace()),
              child: const Text('Forgot both? Replace the cloud backup'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _working ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _working ? null : _unlock,
          child: const Text('Unlock'),
        ),
      ],
    );
  }
}

/// Runs [task] behind a modal progress dialog (for the key derivation).
Future<T> runWithProgress<T>(
  BuildContext context,
  String message,
  Future<T> task,
) async {
  final navigator = Navigator.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 20),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    ),
  );
  try {
    return await task;
  } finally {
    navigator.pop();
  }
}

/// Returns a callback that clears the clipboard if it still holds [code].
@visibleForTesting
Future<void> Function() clearRecoveryCodeFromClipboard(String code) =>
    () async {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (data?.text == code) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    };
