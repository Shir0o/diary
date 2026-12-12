import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diary/screens/timeline_screen.dart';
import 'package:diary/models/diary_entry.dart';

void main() {
  testWidgets('TimelineScreen should render entries and FAB', (
    WidgetTester tester,
  ) async {
    final entry = DiaryEntry(
      id: 'today',
      date: DateTime.now(),
      title: 'A test entry',
      content: 'A test entry.',
      mood: '🙂',
    );
    await tester.pumpWidget(
      MaterialApp(home: TimelineScreen(entries: [entry])),
    );

    expect(find.text('Diary'), findsOneWidget);
    expect(find.text('A test entry'), findsOneWidget);
  });

  testWidgets('TimelineScreen shows the empty state without demo entries', (
    WidgetTester tester,
  ) async {
    var addTapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: TimelineScreen(
          entries: const [],
          onAddEntry: () => addTapped = true,
        ),
      ),
    );

    expect(find.text('Your Diary is Empty'), findsOneWidget);
    expect(find.text('Write First Entry'), findsOneWidget);
    await tester.tap(find.text('Write First Entry'));
    expect(addTapped, isTrue);
  });

  testWidgets('TimelineScreen should support swipe-to-delete', (
    WidgetTester tester,
  ) async {
    final entry = DiaryEntry(
      id: '1',
      date: DateTime.now(),
      title: 'Title',
      content: 'Content',
      mood: '🚀',
    );
    String? deletedId;

    await tester.pumpWidget(
      MaterialApp(
        home: TimelineScreen(
          entries: [entry],
          onDeleteEntry: (id) => deletedId = id,
        ),
      ),
    );

    expect(find.text('Title'), findsOneWidget);

    // Swipe left (end to start) to delete
    await tester.drag(find.text('Title'), const Offset(-500, 0));
    await tester.pumpAndSettle();

    expect(deletedId, '1');
  });

  testWidgets('TimelineScreen should support swipe-to-archive', (
    WidgetTester tester,
  ) async {
    final entry = DiaryEntry(
      id: '1',
      date: DateTime.now(),
      title: 'Title',
      content: 'Content',
      mood: '🚀',
    );
    String? archivedId;

    await tester.pumpWidget(
      MaterialApp(
        home: TimelineScreen(
          entries: [entry],
          onArchiveEntry: (id) => archivedId = id,
        ),
      ),
    );

    expect(find.text('Title'), findsOneWidget);

    // Swipe right (start to end) to archive
    await tester.drag(find.text('Title'), const Offset(500, 0));
    await tester.pumpAndSettle();

    expect(archivedId, '1');
  });
}
