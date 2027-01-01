import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diary/screens/new_entry_screen.dart';
import 'package:diary/models/diary_entry.dart';
import 'package:diary/widgets/attachment_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('NewEntryScreen can render attached images', (tester) async {
    final entry = DiaryEntry(
      id: '1',
      date: DateTime.now(),
      title: 'Title',
      content: 'Content',
      mood: '🚀',
      imageUrls: const ['path/to/local/image.png'],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: NewEntryScreen(entry: entry)),
      ),
    );

    // Verify it builds, text field and images layout render
    expect(find.text('Content'), findsOneWidget);
    expect(find.byType(AttachmentImage), findsOneWidget);
  });

  testWidgets('removing an existing photo and saving deletes the file', (
    WidgetTester tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('diary_photo_save');
    addTearDown(() => dir.deleteSync(recursive: true));
    final photo = File('${dir.path}/photo.jpg');
    photo.writeAsBytesSync([1, 2, 3]);
    final entry = DiaryEntry(
      id: 'entry-1',
      date: DateTime(2026, 5, 1, 9),
      title: 'Title',
      content: 'Content',
      mood: '🚀',
      imageUrls: [photo.path],
    );
    DiaryEntry? saved;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              saved = await Navigator.of(
                context,
              ).push<DiaryEntry>(NewEntryScreen.route(entry: entry));
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('✕'));
    await tester.tap(find.text('✕'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.imageUrls, isEmpty);
    expect(photo.existsSync(), isFalse);
  });

  testWidgets('discarding after removing a photo keeps the original file', (
    WidgetTester tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('diary_photo_discard');
    addTearDown(() => dir.deleteSync(recursive: true));
    final photo = File('${dir.path}/photo.jpg');
    photo.writeAsBytesSync([1, 2, 3]);
    final entry = DiaryEntry(
      id: 'entry-1',
      date: DateTime(2026, 5, 1, 9),
      title: 'Title',
      content: 'Content',
      mood: '🚀',
      imageUrls: [photo.path],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(
              context,
            ).push<DiaryEntry>(NewEntryScreen.route(entry: entry)),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('✕'));
    await tester.tap(find.text('✕'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    expect(photo.existsSync(), isTrue);
  });
}
