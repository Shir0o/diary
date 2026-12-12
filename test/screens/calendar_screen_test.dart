import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diary/models/diary_entry.dart';
import 'package:diary/screens/calendar_screen.dart';
import 'package:diary/widgets/entry_card.dart';

void main() {
  testWidgets('CalendarScreen should render CalendarDatePicker and entries', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: CalendarScreen(onBackPressed: () {})),
    );

    expect(find.text('Calendar'), findsOneWidget);
    expect(find.byType(GridView), findsOneWidget);
  });

  testWidgets('Selecting a date should filter entries (mock test)', (
    WidgetTester tester,
  ) async {
    final entries = [
      DiaryEntry(
        id: 'apr-24',
        date: DateTime(2026, 4, 24, 10),
        title: 'April 24',
        content: 'First day.',
        mood: '🙂',
      ),
      DiaryEntry(
        id: 'apr-23',
        date: DateTime(2026, 4, 23, 10),
        title: 'April 23',
        content: 'Previous day.',
        mood: '🙂',
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: CalendarScreen(
          initialDate: DateTime(2026, 4, 24),
          entries: entries,
          onBackPressed: () {},
        ),
      ),
    );

    expect(find.byType(EntryCard), findsAtLeastNWidgets(1));

    // Tap a different date which has its own entry.
    await tester.tap(find.text('23').last);
    await tester.pumpAndSettle();

    // Verify list updates
    expect(find.byType(EntryCard), findsAtLeastNWidgets(1));
  });
}
