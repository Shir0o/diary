import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diary/screens/analytics_screen.dart';
import 'package:diary/models/diary_entry.dart';

void main() {
  final referenceDate = DateTime(2026, 4, 24);

  DiaryEntry entry(String id, DateTime date, String mood) {
    return DiaryEntry(
      id: id,
      date: date,
      title: id,
      content: 'content for $id',
      mood: mood,
    );
  }

  final entries = [
    entry('today', DateTime(2026, 4, 24), '😊'),
    entry('ten-days-ago', DateTime(2026, 4, 14), '😔'),
    entry('hundred-days-ago', DateTime(2026, 1, 14), '🥳'),
  ];

  testWidgets('offers week, month, year and all time ranges only', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AnalyticsScreen(
          entries: entries,
          referenceDate: referenceDate,
          onBackPressed: () {},
        ),
      ),
    );

    expect(find.text('Week'), findsOneWidget);
    expect(find.text('Month'), findsOneWidget);
    expect(find.text('Year'), findsOneWidget);
    expect(find.text('All Time'), findsOneWidget);
    expect(find.text('7 Days'), findsNothing);
    expect(find.text('30 Days'), findsNothing);
    expect(find.text('90 Days'), findsNothing);
  });

  testWidgets('each range re-filters the entries behind the cards', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AnalyticsScreen(
          entries: entries,
          referenceDate: referenceDate,
          onBackPressed: () {},
        ),
      ),
    );

    // All Time is the default: everything counts.
    expect(find.text('3'), findsOneWidget);

    await tester.tap(find.text('Week'));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('renders weekly activity and a data-derived insight', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: AnalyticsScreen(
          entries: entries,
          referenceDate: referenceDate,
          onBackPressed: () {},
        ),
      ),
    );

    expect(find.text('Weekly Activity'), findsOneWidget);
    expect(find.text('Insight'), findsOneWidget);
    expect(find.textContaining('You wrote 3 entries'), findsOneWidget);
  });

  testWidgets('empty cards name the selected period', (tester) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: AnalyticsScreen(
          entries: [entry('old', DateTime(2025, 1, 1), '😊')],
          referenceDate: referenceDate,
          onBackPressed: () {},
        ),
      ),
    );

    await tester.tap(find.text('Week'));
    await tester.pumpAndSettle();

    expect(find.text('No moods logged in the last 7 days.'), findsOneWidget);
    expect(find.text('No tags on entries in the last 7 days.'), findsOneWidget);
    expect(find.text('No entries in the last 7 days.'), findsOneWidget);
  });
}
