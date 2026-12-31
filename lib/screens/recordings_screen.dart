import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../config/app_strings.dart';
import '../config/app_theme.dart';
import '../helpers/font_helper.dart';
import '../models/diary_entry.dart';
import '../services/theme_service.dart';
import '../widgets/recording_tile.dart';

/// "Today", a weekday within the last week, or a date such as "Dec 24".
String recordingDayLabel(DateTime date, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final hours = DateTime(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime(date.year, date.month, date.day)).inHours;
  // Midnights are 23 or 25 hours apart when the clocks change.
  if (hours < 12) return 'Today';
  if (hours < 36) return 'Yesterday';
  if (hours < 7 * 24 - 12) return DateFormat('EEEE').format(date);
  return DateFormat('MMM d').format(date);
}

/// Every voice recording, newest first.
class RecordingsScreen extends StatelessWidget {
  final List<DiaryEntry> entries;
  final ThemeService? themeService;
  final VoidCallback? onMenuPressed;
  final VoidCallback? onSearchEntries;
  final ValueChanged<DiaryEntry> onOpenEntry;

  const RecordingsScreen({
    super.key,
    required this.entries,
    required this.onOpenEntry,
    this.themeService,
    this.onMenuPressed,
    this.onSearchEntries,
  });

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final background = AppTheme.getScreenBackground(
      brightness,
      themeService?.themePalette ?? 'lilac',
    );
    return Scaffold(
      backgroundColor: background.colors.first,
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: background),
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          AppStrings.recordingsTitle,
                          style: safeGoogleFont(
                            'Quicksand',
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.getHeadingColor(brightness),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.menu),
                      tooltip: 'Menu',
                      onPressed: onMenuPressed,
                    ),
                    IconButton(
                      icon: const Icon(Icons.search),
                      tooltip: 'Search entries',
                      onPressed: onSearchEntries,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: entries.isEmpty
                    ? _buildEmptyState(brightness)
                    : ListView.separated(
                        padding: EdgeInsets.fromLTRB(
                          24,
                          12,
                          24,
                          24 + MediaQuery.paddingOf(context).bottom,
                        ),
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 14),
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          return RecordingTile(
                            key: ValueKey(entry.id),
                            recording: entry.recordings.first,
                            title: entry.title,
                            caption: recordingDayLabel(entry.date),
                            onTap: () => onOpenEntry(entry),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(Brightness brightness) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            Text(
              AppStrings.noRecordings,
              textAlign: TextAlign.center,
              style: safeGoogleFont(
                'Quicksand',
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: AppTheme.getHeadingColor(brightness),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              AppStrings.noRecordingsHint,
              textAlign: TextAlign.center,
              style: safeGoogleFont(
                'Quicksand',
                fontSize: 14,
                color: AppTheme.getBodyColor(brightness),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
