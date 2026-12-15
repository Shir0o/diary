import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diary/models/diary_entry.dart';
import 'package:diary/screens/archive_screen.dart';
import 'package:diary/screens/info_screen.dart';
import 'package:diary/screens/media_screen.dart';
import 'package:diary/screens/trash_screen.dart';

void main() {
  final entry = DiaryEntry(
    id: 'entry',
    date: DateTime(2026, 1, 1),
    title: 'Entry',
    content: 'Content',
    mood: '🙂',
    updatedAt: DateTime(2026, 1, 1),
  );

  final deletedEntry = DiaryEntry(
    id: 'deleted',
    date: DateTime(2026, 1, 1),
    title: 'Deleted Entry',
    content: 'Content',
    mood: '🗑️',
    isDeleted: true,
    updatedAt: DateTime(2026, 1, 1),
  );

  // Every icon-only button on a main screen must have a label, and every
  // tap target must be at least 48x48 so TalkBack users can find and activate
  // it.
  testWidgets('ArchiveScreen controls meet labeled tap target guideline', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: ArchiveScreen(
          archivedEntries: [entry],
          onBackPressed: () {},
          onUnarchiveEntry: (_) {},
          onDeleteEntry: (_) {},
          isLoading: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('TrashScreen controls meet labeled tap target guideline', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: TrashScreen(
          deletedEntries: [deletedEntry],
          onBackPressed: () {},
          onRestoreEntry: (_) {},
          onPermanentlyDeleteEntry: (_) {},
          onEmptyTrash: () {},
          autoDeleteEnabled: true,
          retentionDays: 30,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('MediaScreen controls meet labeled tap target guideline', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: MediaScreen(
          entries: [entry],
          onBackPressed: () {},
          onEntryTap: (_) {},
          isLoading: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('InfoScreen controls meet labeled tap target guideline', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: InfoScreen(
          title: 'About',
          icon: Icons.info_outline,
          sections: const [
            InfoSection(title: 'Privacy', body: 'Stored on this device.'),
          ],
          onBackPressed: () {},
          isLoading: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });
}
