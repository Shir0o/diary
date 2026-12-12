import '../models/diary_entry.dart';
import '../models/mood.dart';

class DayActivity {
  final DateTime date;
  final int count;

  DayActivity(this.date, this.count);
}

/// Time window for the analytics screen. Each range is a rolling window that
/// includes the reference day, so "Week" means today plus the six days before.
enum AnalyticsRange {
  week('Week', 7, 'in the last 7 days'),
  month('Month', 30, 'in the last 30 days'),
  year('Year', 365, 'in the last year'),
  allTime('All Time', null, null);

  const AnalyticsRange(this.label, this.windowInDays, this.periodLabel);

  final String label;
  final int? windowInDays;

  /// Reads as a sentence fragment, e.g. "No moods logged in the last 7 days".
  /// Null for [allTime], where entries are not limited to a period.
  final String? periodLabel;

  List<DiaryEntry> filter(List<DiaryEntry> entries, {DateTime? relativeTo}) {
    final days = windowInDays;
    if (days == null) return entries;

    final start = _dayOf(
      relativeTo ?? DateTime.now(),
    ).subtract(Duration(days: days - 1));
    return entries
        .where((entry) => !_dayOf(entry.date).isBefore(start))
        .toList();
  }
}

DateTime _dayOf(DateTime date) => DateTime(date.year, date.month, date.day);

const List<String> weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

class AnalyticsHelper {
  static int calculateTotalEntries(List<DiaryEntry> entries) {
    return entries.length;
  }

  static int calculateCurrentStreak(
    List<DiaryEntry> entries, {
    DateTime? relativeTo,
  }) {
    if (entries.isEmpty) return 0;

    final referenceDate = relativeTo ?? DateTime.now();
    final dates =
        entries
            .map((e) => DateTime(e.date.year, e.date.month, e.date.day))
            .toSet()
            .toList()
          ..sort((a, b) => b.compareTo(a));

    int streak = 0;
    DateTime currentDay = DateTime(
      referenceDate.year,
      referenceDate.month,
      referenceDate.day,
    );

    // If no entry today, check if there was one yesterday to continue a streak
    if (!dates.contains(currentDay)) {
      currentDay = currentDay.subtract(const Duration(days: 1));
      if (!dates.contains(currentDay)) return 0;
    }

    while (dates.contains(currentDay)) {
      streak++;
      currentDay = currentDay.subtract(const Duration(days: 1));
    }

    return streak;
  }

  static Map<String, int> calculateMoodDistribution(List<DiaryEntry> entries) {
    final Map<String, int> distribution = {};
    for (final entry in entries) {
      final mood = entry.mood.trim();
      if (mood.isEmpty) continue;
      distribution[mood] = (distribution[mood] ?? 0) + 1;
    }
    return distribution;
  }

  static List<DayActivity> getWeeklyActivity(
    List<DiaryEntry> entries, {
    DateTime? relativeTo,
  }) {
    final referenceDate = relativeTo ?? DateTime.now();
    final List<DayActivity> activity = [];

    for (int i = 6; i >= 0; i--) {
      final date = referenceDate.subtract(Duration(days: i));
      final dayStart = DateTime(date.year, date.month, date.day);

      final count = entries.where((e) {
        final eDate = DateTime(e.date.year, e.date.month, e.date.day);
        return eDate.isAtSameMomentAs(dayStart);
      }).length;

      activity.add(DayActivity(dayStart, count));
    }

    return activity;
  }

  static Map<String, int> calculateTagDistribution(List<DiaryEntry> entries) {
    final Map<String, int> distribution = {};
    for (final entry in entries) {
      for (final tag in entry.tags) {
        distribution[tag] = (distribution[tag] ?? 0) + 1;
      }
    }
    return distribution;
  }

  /// One or two sentences derived from the entries inside [range], so the card
  /// stays truthful when there is nothing (or very little) to summarise.
  ///
  /// Mood ties go to the most recent entry's mood; weekday ties go to the
  /// earliest day of the week, keeping the sentence deterministic.
  static String describeInsight(
    List<DiaryEntry> entries, {
    required AnalyticsRange range,
    DateTime? relativeTo,
  }) {
    final referenceDate = relativeTo ?? DateTime.now();
    final filtered = range.filter(entries, relativeTo: referenceDate);

    if (filtered.isEmpty) {
      if (range == AnalyticsRange.allTime) {
        return 'No entries yet. Write your first entry and insights will '
            'appear here.';
      }
      return 'No entries ${range.periodLabel}. Try a wider range or write a '
          'new entry.';
    }

    final days = filtered.map((entry) => _dayOf(entry.date)).toSet();
    final period = range.periodLabel == null ? '' : ' ${range.periodLabel}';
    final sentences = <String>[];

    if (filtered.length == 1) {
      sentences.add('You wrote 1 entry$period.');
    } else {
      final dayCount = days.length;
      sentences.add(
        'You wrote ${filtered.length} entries over $dayCount '
        '${dayCount == 1 ? 'day' : 'days'}$period.',
      );
    }

    final mood = _dominantMood(filtered);
    if (mood.isNotEmpty) {
      final label = MoodCatalog.labelFor(mood);
      if (label != null) {
        sentences.add(
          filtered.length == 1
              ? 'You felt $label $mood.'
              : 'Most of them felt $label $mood.',
        );
      } else {
        sentences.add(
          filtered.length == 1
              ? 'The mood was $mood.'
              : 'Most common mood was $mood.',
        );
      }
    }

    if (days.length >= 3) {
      sentences.add('Your busiest day was ${_busiestWeekday(filtered)}.');
    }

    return sentences.join(' ');
  }
}

/// Most frequent non-blank mood; ties resolve to the most recent entry.
String _dominantMood(List<DiaryEntry> entries) {
  final newestFirst = [...entries]..sort((a, b) => b.date.compareTo(a.date));
  final counts = <String, int>{};
  for (final entry in newestFirst) {
    final mood = entry.mood.trim();
    if (mood.isEmpty) continue;
    counts[mood] = (counts[mood] ?? 0) + 1;
  }

  var bestMood = '';
  var bestCount = 0;
  for (final entry in counts.entries) {
    if (entry.value > bestCount) {
      bestMood = entry.key;
      bestCount = entry.value;
    }
  }
  return bestMood;
}

/// Weekday with the most entries; ties resolve to the earliest weekday.
String _busiestWeekday(List<DiaryEntry> entries) {
  final counts = List<int>.filled(8, 0);
  for (final entry in entries) {
    counts[entry.date.weekday]++;
  }

  var busiest = 1;
  for (var weekday = 2; weekday <= 7; weekday++) {
    if (counts[weekday] > counts[busiest]) busiest = weekday;
  }
  return weekdayNames[busiest - 1];
}
