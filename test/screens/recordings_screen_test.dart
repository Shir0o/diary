import 'package:diary/config/app_strings.dart';
import 'package:diary/models/diary_entry.dart';
import 'package:diary/screens/entry_detail_screen.dart';
import 'package:diary/screens/new_entry_screen.dart';
import 'package:diary/screens/recordings_screen.dart';
import 'package:diary/services/theme_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final entry = DiaryEntry(
    id: 'spoken',
    date: DateTime(2026, 5, 1, 9),
    title: 'El mercado',
    content: '',
    mood: '🎙️',
    recordings: const [VoiceRecording(path: 'missing.m4a', seconds: 65)],
  );

  test('names the day a recording was made', () {
    final now = DateTime(2026, 12, 31, 8);
    String label(int month, int day) =>
        recordingDayLabel(DateTime(2026, month, day, 23), now: now);
    expect(label(12, 31), 'Today');
    expect(label(12, 30), 'Yesterday');
    expect(label(12, 25), 'Friday');
    expect(label(12, 24), 'Dec 24');
    // The day the clocks go back is 25 hours long.
    expect(
      recordingDayLabel(DateTime(2026, 11), now: DateTime(2026, 11, 2)),
      'Yesterday',
    );
  });

  testWidgets('opens a recording', (tester) async {
    DiaryEntry? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: RecordingsScreen(
          entries: [entry],
          onOpenEntry: (entry) => opened = entry,
        ),
      ),
    );
    await tester.tap(find.text('El mercado'));
    expect(opened, entry);
  });

  testWidgets('says how to start when there are none', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: RecordingsScreen(entries: const [], onOpenEntry: (_) {}),
      ),
    );
    expect(find.text(AppStrings.noRecordings), findsOneWidget);
  });

  testWidgets('a recording shows on its entry', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EntryDetailScreen(
          entry: entry,
          themeService: ThemeService(),
          onEdit: () {},
          onDelete: () {},
          onArchive: () {},
        ),
      ),
    );
    expect(find.text(AppStrings.recordingUnavailable), findsOneWidget);
  });

  testWidgets('editing an entry keeps its recording and name', (tester) async {
    DiaryEntry? edited;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => edited = await Navigator.of(
              context,
            ).push<DiaryEntry>(NewEntryScreen.route(entry: entry)),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('😊').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(edited!.recordings, entry.recordings);
    expect(edited!.title, 'El mercado');
  });
}
