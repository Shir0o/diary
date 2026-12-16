import 'package:flutter/material.dart';

/// Opaque full-screen cover shown while the app is inactive with the biometric
/// lock on, so the OS app-switcher snapshot never shows diary content.
class PrivacyCover extends StatelessWidget {
  const PrivacyCover({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colorScheme.surface,
      child: Center(
        child: Icon(
          Icons.lock_outline_rounded,
          size: 48,
          color: colorScheme.primary,
          semanticLabel: 'Diary content hidden',
        ),
      ),
    );
  }
}
