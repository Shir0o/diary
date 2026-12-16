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
}
