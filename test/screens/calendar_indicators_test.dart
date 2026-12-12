import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diary/screens/calendar_screen.dart';
import 'package:diary/models/diary_entry.dart';

void main() {
  /// The dot `_buildDayCell` paints under a marked day's numeral.
  Finder indicatorFor(DateTime date) => find.byKey(
    Key('calendar-entry-indicator-${date.year}-${date.month}-${date.day}'),
  );

  DiaryEntry entryOn(
    String id,
    DateTime date, {
    bool isArchived = false,
    bool isDeleted = false,
  }) {
    return DiaryEntry(
      id: id,
      date: date,
      title: 'Entry $id',
      content: 'Written on ${date.day}.',
      mood: '🙂',
      isArchived: isArchived,
      isDeleted: isDeleted,
    );
  }

  // The 10th is selected by default; markers are asserted on other days so the
  // selected day's gradient treatment never masks the indicator under test.
  Future<void> pumpCalendar(
    WidgetTester tester,
    List<DiaryEntry> entries, {
    DateTime? initialDate,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: CalendarScreen(
          entries: entries,
          initialDate: initialDate ?? DateTime(2026, 4, 10),
          onBackPressed: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('marks a day that has entries and leaves the rest unmarked', (
    tester,
  ) async {
    await pumpCalendar(tester, [entryOn('a', DateTime(2026, 4, 24, 9))]);

    expect(indicatorFor(DateTime(2026, 4, 24)), findsOneWidget);
    expect(indicatorFor(DateTime(2026, 4, 23)), findsNothing);
    expect(indicatorFor(DateTime(2026, 4, 25)), findsNothing);
  });

  testWidgets('collapses several entries on one day into a single dot', (
    tester,
  ) async {
    await pumpCalendar(tester, [
      entryOn('morning', DateTime(2026, 4, 24, 8)),
      entryOn('noon', DateTime(2026, 4, 24, 12)),
      entryOn('night', DateTime(2026, 4, 24, 22)),
    ]);

    expect(find.text('24'), findsOneWidget);
    expect(indicatorFor(DateTime(2026, 4, 24)), findsOneWidget);
  });

  testWidgets('keeps indicators accurate when stepping between months', (
    tester,
  ) async {
    await pumpCalendar(tester, [
      entryOn('april', DateTime(2026, 4, 24, 9)),
      entryOn('may', DateTime(2026, 5, 3, 9)),
    ]);

    expect(indicatorFor(DateTime(2026, 4, 24)), findsOneWidget);

    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();

    expect(indicatorFor(DateTime(2026, 5, 3)), findsOneWidget);
    expect(indicatorFor(DateTime(2026, 5, 4)), findsNothing);

    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();

    expect(indicatorFor(DateTime(2026, 4, 24)), findsOneWidget);
  });

  testWidgets('does not mark days whose entries are archived or deleted', (
    tester,
  ) async {
    await pumpCalendar(tester, [
      entryOn('live', DateTime(2026, 4, 26, 9)),
      entryOn('archived', DateTime(2026, 4, 24, 9), isArchived: true),
      entryOn('deleted', DateTime(2026, 4, 25, 9), isDeleted: true),
    ]);

    expect(indicatorFor(DateTime(2026, 4, 24)), findsNothing);
    expect(indicatorFor(DateTime(2026, 4, 25)), findsNothing);
    expect(indicatorFor(DateTime(2026, 4, 26)), findsOneWidget);
  });
}
