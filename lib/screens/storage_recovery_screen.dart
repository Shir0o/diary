import 'package:flutter/material.dart';

import '../config/app_theme.dart';

enum StorageProblem {
  /// Secure storage failed to answer. The key may still be there.
  keyUnavailable,

  /// The key is gone but an encrypted diary database still exists.
  keyLost,

  /// A key exists but the database file can't be opened with it.
  databaseUnreadable,

  /// Opening the diary failed for another reason.
  openFailed,
}

/// Shown instead of the diary when its storage can't be used. Nothing here
/// deletes data: every "start fresh" only moves the unreadable file aside.
class StorageRecoveryApp extends StatelessWidget {
  final StorageProblem problem;
  final int failedAttempts;
  final bool olderCopyAvailable;
  final Future<void> Function() onRetry;
  final Future<void> Function()? onStartFresh;
  final Future<void> Function()? onResetStorage;

  const StorageRecoveryApp({
    super.key,
    required this.problem,
    required this.onRetry,
    this.failedAttempts = 0,
    this.olderCopyAvailable = false,
    this.onStartFresh,
    this.onResetStorage,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Diary',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      home: StorageRecoveryScreen(
        problem: problem,
        failedAttempts: failedAttempts,
        olderCopyAvailable: olderCopyAvailable,
        onRetry: onRetry,
        onStartFresh: onStartFresh,
        onResetStorage: onResetStorage,
      ),
    );
  }
}

class StorageRecoveryScreen extends StatefulWidget {
  /// Failed unlock attempts before "Reset secure storage" is offered.
  static const resetAfterAttempts = 3;

  final StorageProblem problem;
  final int failedAttempts;
  final bool olderCopyAvailable;
  final Future<void> Function() onRetry;
  final Future<void> Function()? onStartFresh;
  final Future<void> Function()? onResetStorage;

  const StorageRecoveryScreen({
    super.key,
    required this.problem,
    required this.onRetry,
    this.failedAttempts = 0,
    this.olderCopyAvailable = false,
    this.onStartFresh,
    this.onResetStorage,
  });

  @override
  State<StorageRecoveryScreen> createState() => _StorageRecoveryScreenState();
}

class _StorageRecoveryScreenState extends State<StorageRecoveryScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      debugPrint('Storage recovery action failed: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("That didn't work. Please try again.")),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm({
    required String title,
    required String message,
    required String action,
    required Future<void> Function() onConfirmed,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _run(onConfirmed);
  }

  String get _startFreshMessage {
    final restore = widget.olderCopyAvailable
        ? 'Diary will open with the older, unencrypted copy of your diary '
              'that it found on this device.'
        : 'Diary will open with no entries.';
    // Start fresh keeps the backup key, so a passphrase-protected Drive
    // backup still syncs back in. A v0.5.0 backup used the lost device key.
    const drive =
        'If you use Google Drive backup, sync brings your entries back once '
        'the backup is unlocked with your passphrase or recovery code. A '
        'backup made by Diary 0.5.0 used the missing key and stays in Drive '
        'untouched; Settings → Replace cloud backup removes it.';
    return '$restore The unreadable diary file stays on this device under a '
        'new name; it is not deleted.\n\n$drive';
  }

  @override
  Widget build(BuildContext context) {
    final (title, message) = switch (widget.problem) {
      StorageProblem.keyLost => (
        "Your diary can't be unlocked",
        "The encryption key for this diary is missing from this device, so "
            "the saved entries can't be opened. Diary has not changed or "
            "deleted anything.\n\nStart fresh keeps the unreadable file on "
            "this device.",
      ),
      StorageProblem.databaseUnreadable => (
        "Your diary can't be opened",
        "The diary file on this device can't be read with this device's "
            "key. Diary has not changed or deleted anything.\n\nStart fresh "
            "keeps the unreadable file on this device.",
      ),
      StorageProblem.keyUnavailable => (
        "Can't unlock your diary right now",
        "Diary couldn't read its encryption key from this device's secure "
            "storage. Your entries have not been changed.\n\nTry again. If "
            "this keeps happening, restart your phone.",
      ),
      StorageProblem.openFailed => (
        "Can't open your diary right now",
        "Something went wrong while opening your diary. Your entries have "
            "not been changed.\n\nTry again. If this keeps happening, "
            "restart your phone.",
      ),
    };
    final canStartFresh =
        widget.onStartFresh != null &&
        (widget.problem == StorageProblem.keyLost ||
            widget.problem == StorageProblem.databaseUnreadable);
    final canReset =
        widget.onResetStorage != null &&
        widget.problem == StorageProblem.keyUnavailable &&
        widget.failedAttempts >= StorageRecoveryScreen.resetAfterAttempts;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: 48,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 24),
                if (_busy)
                  const CircularProgressIndicator()
                else ...[
                  FilledButton(
                    onPressed: () => _run(widget.onRetry),
                    child: const Text('Try again'),
                  ),
                  if (canStartFresh) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => _confirm(
                        title: 'Start fresh?',
                        message: _startFreshMessage,
                        action: 'Start fresh',
                        onConfirmed: widget.onStartFresh!,
                      ),
                      child: const Text('Start fresh'),
                    ),
                  ],
                  if (canReset) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => _confirm(
                        title: 'Reset secure storage?',
                        message:
                            "Do this only if trying again keeps failing, for "
                            "example after moving to a new phone. Diary "
                            "forgets its encryption key and opens an empty "
                            "diary. An encrypted diary file stays on this "
                            "device under a new name; it is not deleted, but "
                            "it can't be opened without the old key.",
                        action: 'Reset',
                        onConfirmed: widget.onResetStorage!,
                      ),
                      child: const Text('Reset secure storage and start fresh'),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
