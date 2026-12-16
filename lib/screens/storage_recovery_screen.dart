import 'package:flutter/material.dart';

import '../config/app_theme.dart';

enum StorageProblem {
  /// Secure storage failed to answer. The key may still be there.
  keyUnavailable,

  /// The key is gone but an encrypted diary database still exists.
  keyLost,
}

/// Shown instead of the diary when the database key cannot be used. Nothing
/// here deletes data: "Start fresh" only moves the unreadable file aside.
class StorageRecoveryApp extends StatelessWidget {
  final StorageProblem problem;
  final Future<void> Function() onRetry;
  final Future<void> Function()? onStartFresh;

  const StorageRecoveryApp({
    super.key,
    required this.problem,
    required this.onRetry,
    this.onStartFresh,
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
        onRetry: onRetry,
        onStartFresh: onStartFresh,
      ),
    );
  }
}

class StorageRecoveryScreen extends StatefulWidget {
  final StorageProblem problem;
  final Future<void> Function() onRetry;
  final Future<void> Function()? onStartFresh;

  const StorageRecoveryScreen({
    super.key,
    required this.problem,
    required this.onRetry,
    this.onStartFresh,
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
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmStartFresh() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start fresh?'),
        content: const Text(
          'Diary will open with no entries. The unreadable diary file stays '
          'on this device under a new name; it is not deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Start fresh'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _run(widget.onStartFresh!);
  }

  @override
  Widget build(BuildContext context) {
    final keyLost = widget.problem == StorageProblem.keyLost;
    final title = keyLost
        ? "Your diary can't be unlocked"
        : "Can't unlock your diary right now";
    final message = keyLost
        ? "The encryption key for this diary is missing from this device, so "
              "the saved entries can't be opened. Diary has not changed or "
              "deleted anything.\n\nStart fresh keeps the unreadable file on "
              "this device and opens an empty diary."
        : "Diary couldn't read its encryption key from this device's secure "
              "storage. Your entries have not been changed.\n\nTry again. If "
              "this keeps happening, restart your phone.";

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
                  if (keyLost && widget.onStartFresh != null) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _confirmStartFresh,
                      child: const Text('Start fresh'),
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
