import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diary/screens/analytics_screen.dart';
import 'package:diary/models/diary_entry.dart';

void main() {
  final mockEntries = [
    DiaryEntry(
      id: '1',
      date: DateTime(2026, 4, 24),
      title: 'T1',
      content: 'C1',
      mood: '🚀',
    ),
    DiaryEntry(
      id: '2',
      date: DateTime(2026, 4, 23),
      title: 'T2',
      content: 'C2',
      mood: '🚀',
    ),
    DiaryEntry(
      id: '3',
      date: DateTime(2026, 4, 22),
      title: 'T3',
      content: 'C3',
      mood: '☕',
    ),
  ];

  testWidgets('AnalyticsScreen renders correctly with data', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AnalyticsScreen(
          entries: mockEntries,
          referenceDate: DateTime(2026, 4, 24),
          onBackPressed: () {},
        ),
      ),
    );

    expect(find.text('Analytics'), findsOneWidget);
    expect(find.text('Total Entries'), findsOneWidget);
    expect(find.text('3'), findsOneWidget); // Total count
    expect(find.text('Current Streak'), findsOneWidget);
    expect(find.text('3 days'), findsOneWidget); // Streak
    expect(find.text('Mood Distribution'), findsOneWidget);
    expect(find.text('🚀'), findsNWidgets(2)); // Average mood + mood bar
    expect(find.text('☕'), findsOneWidget);
  });

  testWidgets('does not invent a label for moods outside the catalog', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AnalyticsScreen(
          entries: mockEntries,
          referenceDate: DateTime(2026, 4, 24),
          onBackPressed: () {},
        ),
      ),
    );

    expect(find.text('🚀'), findsNWidgets(2)); // Shown as its emoji only
    expect(find.text('Good 🚀'), findsNothing);
    expect(find.text('Good'), findsNothing);
  });

  testWidgets('AnalyticsScreen handles empty state', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AnalyticsScreen(entries: const [], onBackPressed: () {}),
      ),
    );

    expect(find.text('0'), findsOneWidget);
    expect(find.text('0 days'), findsOneWidget);
    expect(find.text('No moods logged yet.'), findsOneWidget);
  });
}
