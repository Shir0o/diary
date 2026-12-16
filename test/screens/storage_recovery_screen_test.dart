import 'package:diary/screens/storage_recovery_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(home: child);

  testWidgets('key unavailable offers only a retry', (tester) async {
    var retries = 0;
    await tester.pumpWidget(
      wrap(
        StorageRecoveryScreen(
          problem: StorageProblem.keyUnavailable,
          onRetry: () async => retries++,
          onStartFresh: () async => fail('must not start fresh'),
        ),
      ),
    );

    expect(find.text('Start fresh'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(retries, 1);
  });

  testWidgets('key lost starts fresh only after confirmation', (tester) async {
    var startedFresh = 0;
    await tester.pumpWidget(
      wrap(
        StorageRecoveryScreen(
          problem: StorageProblem.keyLost,
          onRetry: () async {},
          onStartFresh: () async => startedFresh++,
        ),
      ),
    );

    expect(find.textContaining('keeps the unreadable file'), findsOneWidget);

    await tester.tap(find.text('Start fresh'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(startedFresh, 0);

    await tester.tap(find.text('Start fresh'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Start fresh').last);
    await tester.pumpAndSettle();
    expect(startedFresh, 1);
  });

  testWidgets('reset is offered only after repeated failures and confirmed', (
    tester,
  ) async {
    var resets = 0;
    Widget screen(int attempts) => wrap(
      StorageRecoveryScreen(
        key: ValueKey(attempts),
        problem: StorageProblem.keyUnavailable,
        failedAttempts: attempts,
        onRetry: () async {},
        onResetStorage: () async => resets++,
      ),
    );
    const reset = 'Reset secure storage and start fresh';

    await tester.pumpWidget(screen(2));
    expect(find.text(reset), findsNothing);

    await tester.pumpWidget(screen(3));
    await tester.tap(find.text(reset));
    await tester.pumpAndSettle();
    expect(find.text('Reset secure storage?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(resets, 0);

    await tester.tap(find.text(reset));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(resets, 1);
  });

  testWidgets('unreadable database offers Start fresh', (tester) async {
    await tester.pumpWidget(
      wrap(
        StorageRecoveryScreen(
          problem: StorageProblem.databaseUnreadable,
          onRetry: () async {},
          onStartFresh: () async {},
        ),
      ),
    );

    expect(find.text("Your diary can't be opened"), findsOneWidget);
    expect(find.text('Start fresh'), findsOneWidget);
  });

  testWidgets('a generic open failure offers only a retry', (tester) async {
    await tester.pumpWidget(
      wrap(
        StorageRecoveryScreen(
          problem: StorageProblem.openFailed,
          failedAttempts: 5,
          onRetry: () async {},
          onStartFresh: () async {},
          onResetStorage: () async {},
        ),
      ),
    );

    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Start fresh'), findsNothing);
    expect(find.textContaining('Reset'), findsNothing);
  });

  testWidgets('Start fresh mentions an older copy when one exists', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        StorageRecoveryScreen(
          problem: StorageProblem.keyLost,
          olderCopyAvailable: true,
          onRetry: () async {},
          onStartFresh: () async {},
        ),
      ),
    );

    await tester.tap(find.text('Start fresh'));
    await tester.pumpAndSettle();
    expect(find.textContaining('older, unencrypted copy'), findsOneWidget);
    expect(find.textContaining('missing key'), findsOneWidget);
  });

  testWidgets('a failing action shows an error and re-enables buttons', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        StorageRecoveryScreen(
          problem: StorageProblem.keyUnavailable,
          onRetry: () async => throw StateError('still broken'),
        ),
      ),
    );

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text("That didn't work. Please try again."), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });
}
