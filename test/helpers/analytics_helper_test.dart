import 'package:flutter_test/flutter_test.dart';
import 'package:diary/models/diary_entry.dart';
import 'package:diary/helpers/analytics_helper.dart';

void main() {
  final entries = [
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
    DiaryEntry(
      id: '4',
      date: DateTime(2026, 4, 20),
      title: 'T4',
      content: 'C4',
      mood: '📝',
    ),
  ];

  test('calculateTotalEntries returns correct count', () {
    expect(AnalyticsHelper.calculateTotalEntries(entries), equals(4));
  });

  test('calculateCurrentStreak returns correct streak', () {
    // 24, 23, 22 is a 3-day streak. 21 is missing.
    // Assuming "today" is 2026-04-24
    final today = DateTime(2026, 4, 24);
    expect(
      AnalyticsHelper.calculateCurrentStreak(entries, relativeTo: today),
      equals(3),
    );
  });

  test('calculateMoodDistribution returns correct frequencies', () {
    final dist = AnalyticsHelper.calculateMoodDistribution(entries);
    expect(dist['🚀'], equals(2));
    expect(dist['☕'], equals(1));
    expect(dist['📝'], equals(1));
  });

  test('calculateMoodDistribution skips blank moods', () {
    final dist = AnalyticsHelper.calculateMoodDistribution([
      _entry('a', DateTime(2026, 4, 24), ''),
      _entry('b', DateTime(2026, 4, 24), '  '),
    ]);

    expect(dist, isEmpty);
  });

  test('getWeeklyActivity returns entry counts for last 7 days', () {
    final today = DateTime(2026, 4, 24);
    final activity = AnalyticsHelper.getWeeklyActivity(
      entries,
      relativeTo: today,
    );

    expect(activity.length, equals(7));
    expect(activity[6].count, equals(1)); // Today (24)
    expect(activity[5].count, equals(1)); // Yesterday (23)
    expect(activity[4].count, equals(1)); // 22
    expect(activity[3].count, equals(0)); // 21
    expect(activity[2].count, equals(1)); // 20
  });

  group('AnalyticsRange filtering', () {
    final today = DateTime(2026, 4, 24);
    final ranged = [
      _entry('today', DateTime(2026, 4, 24), '😊'),
      _entry('six-days-ago', DateTime(2026, 4, 18), '😌'),
      _entry('seven-days-ago', DateTime(2026, 4, 17), '😔'),
      _entry('twenty-nine-days-ago', DateTime(2026, 3, 26), '😊'),
      _entry('thirty-days-ago', DateTime(2026, 3, 25), '🥳'),
      _entry('just-over-a-year-ago', DateTime(2025, 4, 24), '😴'),
    ];

    List<String> idsFor(AnalyticsRange range) =>
        range.filter(ranged, relativeTo: today).map((e) => e.id).toList();

    test('week keeps the last 7 calendar days including today', () {
      expect(idsFor(AnalyticsRange.week), ['today', 'six-days-ago']);
    });

    test('month keeps the last 30 calendar days including today', () {
      expect(idsFor(AnalyticsRange.month), [
        'today',
        'six-days-ago',
        'seven-days-ago',
        'twenty-nine-days-ago',
      ]);
    });

    test('year keeps the last 365 calendar days including today', () {
      expect(idsFor(AnalyticsRange.year), [
        'today',
        'six-days-ago',
        'seven-days-ago',
        'twenty-nine-days-ago',
        'thirty-days-ago',
      ]);
    });

    test('all time keeps everything', () {
      expect(idsFor(AnalyticsRange.allTime), hasLength(ranged.length));
    });
  });

  group('describeInsight', () {
    final today = DateTime(2026, 4, 24);

    test('explains an empty all-time range', () {
      final insight = AnalyticsHelper.describeInsight(
        const [],
        range: AnalyticsRange.allTime,
        relativeTo: today,
      );

      expect(insight, contains('No entries yet'));
    });

    test('names the period when a bounded range is empty', () {
      final insight = AnalyticsHelper.describeInsight(
        [_entry('old', DateTime(2025, 1, 1), '😊')],
        range: AnalyticsRange.week,
        relativeTo: today,
      );

      expect(insight, contains('No entries in the last 7 days'));
    });

    test('describes a single entry with its catalog mood label', () {
      final insight = AnalyticsHelper.describeInsight(
        [_entry('one', DateTime(2026, 4, 23), '😊')],
        range: AnalyticsRange.week,
        relativeTo: today,
      );

      expect(insight, contains('1 entry'));
      expect(insight, contains('Happy 😊'));
    });

    test('summarises several entries over several days', () {
      final insight = AnalyticsHelper.describeInsight(
        [
          _entry('a', DateTime(2026, 4, 24), '😊'),
          _entry('b', DateTime(2026, 4, 24), '😊'),
          _entry('c', DateTime(2026, 4, 22), '😔'),
        ],
        range: AnalyticsRange.week,
        relativeTo: today,
      );

      expect(insight, contains('3 entries over 2 days'));
      expect(insight, contains('Most of them felt Happy 😊'));
    });

    test('ignores entries outside the selected range', () {
      final insight = AnalyticsHelper.describeInsight(
        [
          _entry('in-range', DateTime(2026, 4, 24), '😊'),
          _entry('out-of-range', DateTime(2025, 1, 1), '😔'),
        ],
        range: AnalyticsRange.week,
        relativeTo: today,
      );

      expect(insight, contains('1 entry'));
      expect(insight, isNot(contains('2 entries')));
    });

    test('never invents a label for a mood outside the catalog', () {
      final insight = AnalyticsHelper.describeInsight(
        [_entry('one', DateTime(2026, 4, 24), '🚀')],
        range: AnalyticsRange.week,
        relativeTo: today,
      );

      expect(insight, contains('🚀'));
      expect(insight, isNot(contains('Good')));
      expect(insight, isNot(contains('Happy')));
    });

    test('omits the mood sentence when the stored mood is blank', () {
      final insight = AnalyticsHelper.describeInsight(
        [_entry('one', DateTime(2026, 4, 24), '')],
        range: AnalyticsRange.week,
        relativeTo: today,
      );

      expect(insight, contains('1 entry'));
      expect(insight, isNot(contains('felt')));
      expect(insight, isNot(contains('mood')));
    });

    test('names the busiest weekday once three days are covered', () {
      final insight = AnalyticsHelper.describeInsight(
        [
          _entry('a', DateTime(2026, 4, 20), '😊'), // Monday
          _entry('b', DateTime(2026, 4, 21), '😊'), // Tuesday
          _entry('c', DateTime(2026, 4, 21), '😊'), // Tuesday
          _entry('d', DateTime(2026, 4, 22), '😔'), // Wednesday
        ],
        range: AnalyticsRange.week,
        relativeTo: today,
      );

      expect(insight, contains('Tuesday'));
    });
  });
}

DiaryEntry _entry(String id, DateTime date, String mood) {
  return DiaryEntry(
    id: id,
    date: date,
    title: id,
    content: 'content for $id',
    mood: mood,
  );
}
